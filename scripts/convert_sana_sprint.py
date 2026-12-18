"""Convierte SANA-Sprint 0.6B 1024 px (DiT de NVIDIA, Apache-2.0) a ONNX para la Foto IA de Herrero.

SANA-Sprint es un transformador de difusión (DiT) con atención lineal que genera a
1024 x 1024 px en 1-2 pasos (destilación sCM / TrigFlow). Piezas:
  - Codificador de texto: Gemma-2-2B-IT (condiciones de uso de Gemma), int4 por bloques
    (MatMulNBits) con la tabla de embeddings en int8 -> sana_text_encoder_int4.onnx
  - Generador: SanaTransformer2DModel 0.6B con el precondicionamiento sCM dentro del
    grafo (entra x_t y el ángulo TrigFlow, sale x0), pesos int8 por canal y cálculo en
    fp32 -> sana_transformer_int8.onnx
  - Autoencoder DC-AE f32c32 (MIT): dcae_encoder.onnx / dcae_decoder.onnx (fp32)
  - sana_tokenizer.json (tokenizador de Gemma) y manifest.json (tamaños, SHA-256,
    constantes, vectores de prueba del tokenizador y comparativas con PyTorch)

Todo se comprueba con ONNX Runtime 1.20.1 (el de la app) contra PyTorch y se generan
muestras a 1024 y 768 px con el mismo algoritmo que la app (lib/ai/sana_pipeline.dart).

Uso: python scripts/convert_sana_sprint.py
"""
import gc
import hashlib
import json
import math
import os
import shutil
import sys
import time

import numpy as np
import onnx
import onnxruntime as ort
from onnx import helper, numpy_helper, TensorProto
from PIL import Image

REPO = "Efficient-Large-Model/Sana_Sprint_0.6B_1024px_diffusers"
OUT = "out_sana"
RAW = "raw_sana"
OPSET = 17
SIGMA_DATA = 0.5
GUIDANCE = 4.5
MAX_SEQ = 300
CHI = [
    "Given a user prompt, generate an 'Enhanced prompt' that provides detailed visual descriptions suitable for image generation. Evaluate the level of detail in the user prompt:",
    "- If the prompt is simple, focus on adding specifics about colors, shapes, sizes, textures, and spatial relationships to create vivid and concrete scenes.",
    "- If the prompt is already detailed, refine and enhance the existing details slightly without overcomplicating.",
    "Here are examples of how to transform or refine prompts:",
    "- User Prompt: A cat sleeping -> Enhanced: A small, fluffy white cat curled up in a round shape, sleeping peacefully on a warm sunny windowsill, surrounded by pots of blooming red flowers.",
    "- User Prompt: A busy city street -> Enhanced: A bustling city street scene at dusk, featuring glowing street lamps, a diverse crowd of people in colorful clothing, and a double-decker bus passing by towering glass skyscrapers.",
    "Please generate only the enhanced description for the prompt below and avoid including any additional commentary or evaluations:",
    "User Prompt: ",
]
CHI_TEXT = "\n".join(CHI)
TOKENIZER_TESTS = [
    "photo of a galvanized steel carport for 2 cars, 5.5 x 5 m, sandwich panel roof, daylight",
    "a modern steel balcony railing, ral 7016 anthracite, on a concrete slab, sharp focus, 35mm",
    "IPE 300 L=6000 mm  HEB-200 S275JR ½\" Ø16 – pérgola en Vitoria, año 2026",
    "  dos  espacios\ty tabulador\nnueva línea  ",
    CHI_TEXT + "photo of a steel staircase",
    "émojis 🏗️ y 中文 字符",
]
os.makedirs(OUT, exist_ok=True)


def log(*a):
    print(*a, flush=True)


def sha(p):
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for b in iter(lambda: f.read(1 << 20), b""):
            h.update(b)
    return h.hexdigest()


def cos(a, b):
    a = a.astype(np.float64).ravel()
    b = b.astype(np.float64).ravel()
    return float(a @ b / (np.linalg.norm(a) * np.linalg.norm(b) + 1e-12))


def sess(path, threads=4):
    o = ort.SessionOptions()
    o.intra_op_num_threads = threads
    return ort.InferenceSession(path, o, providers=["CPUExecutionProvider"])


def model_bytes(path):
    total = os.path.getsize(path)
    d = os.path.dirname(path) or "."
    for f in os.listdir(d):
        fp = os.path.join(d, f)
        if fp != path and not f.endswith(".onnx"):
            total += os.path.getsize(fp)
    return total


# --------------------------------------------------------------------------- cuantización

def weight_only_int8(model, min_elems=4096):
    """Pesos de MatMul/Gemm/Conv en int8 simétrico por canal de salida + DequantizeLinear.

    El cálculo sigue en fp32 (ORT no pliega los DequantizeLinear de pesos), así que la
    calidad es casi la de fp32 y el fichero ocupa la cuarta parte."""
    g = model.graph
    inits = {i.name: i for i in g.initializer}
    users = {}
    for n in g.node:
        for i in n.input:
            users.setdefault(i, []).append(n)
    new_nodes = []
    done = 0
    for n in g.node:
        if n.op_type not in ("MatMul", "Gemm", "Conv"):
            continue
        idx = 1
        name = n.input[idx]
        if name not in inits or len(users.get(name, [])) != 1:
            continue
        w = numpy_helper.to_array(inits[name])
        if w.dtype != np.float32 or w.size < min_elems or w.ndim < 2:
            continue
        if n.op_type == "MatMul":
            if w.ndim != 2:
                continue
            axis = 1  # [in, out]
        elif n.op_type == "Gemm":
            tb = next((a.i for a in n.attribute if a.name == "transB"), 0)
            axis = 0 if tb else 1
        else:
            axis = 0  # Conv [out, in, kh, kw]
        red = tuple(i for i in range(w.ndim) if i != axis)
        scale = np.abs(w).max(axis=red) / 127.0
        scale[scale == 0] = 1.0
        shape = [1] * w.ndim
        shape[axis] = -1
        q = np.clip(np.round(w / scale.reshape(shape)), -127, 127).astype(np.int8)
        g.initializer.remove(inits[name])
        g.initializer.extend([
            numpy_helper.from_array(q, name + "_q"),
            numpy_helper.from_array(scale.astype(np.float32), name + "_s"),
            numpy_helper.from_array(np.zeros(scale.shape, np.int8), name + "_z"),
        ])
        new_nodes.append(helper.make_node("DequantizeLinear", [name + "_q", name + "_s", name + "_z"], [name],
                                          axis=axis, name=name + "_dq"))
        done += 1
    # los DequantizeLinear van al principio (sus entradas son constantes)
    nodes = new_nodes + list(g.node)
    del g.node[:]
    g.node.extend(nodes)
    log(f"  pesos int8 por canal: {done} capas")
    return model


def int8_embedding(model):
    """Tabla de embeddings (Gather sobre una constante grande) en int8 por fila."""
    g = model.graph
    inits = {i.name: i for i in g.initializer}
    for n in list(g.node):
        if n.op_type != "Gather" or n.input[0] not in inits:
            continue
        w = numpy_helper.to_array(inits[n.input[0]])
        if w.ndim != 2 or w.size < 10_000_000 or w.dtype != np.float32:
            continue
        name = n.input[0]
        scale = (np.abs(w).max(axis=1, keepdims=True) / 127.0).astype(np.float32)
        scale[scale == 0] = 1.0
        q = np.clip(np.round(w / scale), -127, 127).astype(np.int8)
        g.initializer.remove(inits[name])
        g.initializer.extend([numpy_helper.from_array(q, name + "_q"), numpy_helper.from_array(scale, name + "_s")])
        out = n.output[0]
        idx = list(g.node).index(n)
        g.node.remove(n)
        extra = [
            helper.make_node("Gather", [name + "_q", n.input[1]], [out + "_gq"], axis=0, name=out + "_gq"),
            helper.make_node("Gather", [name + "_s", n.input[1]], [out + "_gs"], axis=0, name=out + "_gs"),
            helper.make_node("Cast", [out + "_gq"], [out + "_gf"], to=TensorProto.FLOAT, name=out + "_cast"),
            helper.make_node("Mul", [out + "_gf", out + "_gs"], [out], name=out + "_mul"),
        ]
        for k, e in enumerate(extra):
            g.node.insert(idx + k, e)
        log(f"  embeddings {list(w.shape)} en int8 ({q.nbytes / 1e6:.0f} MB)")
        return model
    raise RuntimeError("No se encontró la tabla de embeddings")


def save_single(model, path):
    # algunos exportadores dejan permutaciones negativas en Transpose (ONNX no las admite)
    for n in model.graph.node:
        if n.op_type == "Transpose":
            for a in n.attribute:
                if a.name == "perm" and any(v < 0 for v in a.ints):
                    r = len(a.ints)
                    fixed = [v % r for v in a.ints]
                    del a.ints[:]
                    a.ints.extend(fixed)
    model.ir_version = min(model.ir_version, 9)
    onnx.save_model(model, path)
    log(f"{path}: {os.path.getsize(path) / 1e6:.0f} MB")


# --------------------------------------------------------------------------- descarga

def download():
    from huggingface_hub import snapshot_download
    p = snapshot_download(REPO, local_dir=RAW, allow_patterns=[
        "text_encoder/*", "tokenizer/*", "transformer/*", "vae/*", "scheduler/*", "model_index.json", "README.md"])
    log("descargado", p)
    return p


# --------------------------------------------------------------------------- tokenizador

def tokenizer_part(manifest):
    from transformers import AutoTokenizer
    tok = AutoTokenizer.from_pretrained(f"{RAW}/tokenizer")
    shutil.copy(f"{RAW}/tokenizer/tokenizer.json", f"{OUT}/sana_tokenizer.json")
    tj = json.load(open(f"{RAW}/tokenizer/tokenizer.json", encoding="utf-8"))
    log("tokenizador:", json.dumps({k: tj.get(k) for k in ("normalizer", "pre_tokenizer", "decoder")})[:800])
    log("modelo:", {k: v for k, v in tj["model"].items() if k not in ("vocab", "merges")},
        "vocab", len(tj["model"]["vocab"]), "merges", len(tj["model"]["merges"]))
    tests = []
    for t in TOKENIZER_TESTS:
        tests.append({"text": t, "ids": tok(t, add_special_tokens=True).input_ids})
    n_chi = len(tok.encode(CHI_TEXT))
    manifest["tokenizer_tests"] = tests
    manifest["chi"] = CHI_TEXT
    manifest["chi_tokens"] = n_chi
    manifest["bos_id"] = tok.bos_token_id
    manifest["pad_id"] = tok.pad_token_id
    log("CHI:", n_chi, "tokens · bos", tok.bos_token_id, "pad", tok.pad_token_id)
    return tok


def sana_ids(tok, prompt):
    """Igual que SanaSprintPipeline._get_gemma_prompt_embeds: ids reales (sin relleno),
    longitud total con relleno y las posiciones elegidas [0] + últimas 299."""
    text = CHI_TEXT + prompt.lower().strip()
    n_chi = len(tok.encode(CHI_TEXT))
    max_all = n_chi + MAX_SEQ - 2
    ids = tok(text, add_special_tokens=True, truncation=True, max_length=max_all).input_ids
    sel = [0] + list(range(max_all - MAX_SEQ + 1, max_all))
    return ids, max_all, sel


# --------------------------------------------------------------------------- texto (Gemma 2)

def export_text(tok, manifest):
    import torch
    from transformers import AutoModel
    torch.set_grad_enabled(False)
    path = f"{RAW}/te_onnx/te.onnx"
    os.makedirs(os.path.dirname(path), exist_ok=True)
    m = AutoModel.from_pretrained(f"{RAW}/text_encoder", torch_dtype=torch.float32, attn_implementation="eager")
    m.eval()
    log("Gemma:", type(m).__name__, sum(p.numel() for p in m.parameters()) / 1e9, "B parámetros")

    # Linear -> x @ W^T ya traspuesta, para que el MatMul tenga el peso como constante
    class LinT(torch.nn.Module):
        def __init__(self, lin):
            super().__init__()
            self.wt = torch.nn.Parameter(lin.weight.detach().t().contiguous(), requires_grad=False)
            self.b = None if lin.bias is None else torch.nn.Parameter(lin.bias.detach(), requires_grad=False)

        def forward(self, x):
            y = torch.matmul(x, self.wt)
            return y if self.b is None else y + self.b

    def swap(mod):
        for k, c in mod.named_children():
            if isinstance(c, torch.nn.Linear):
                setattr(mod, k, LinT(c))
                del c
            else:
                swap(c)
    swap(m)
    gc.collect()

    class Enc(torch.nn.Module):
        def __init__(self, m):
            super().__init__()
            self.m = m

        def forward(self, input_ids):
            mask = torch.ones_like(input_ids)
            return self.m(input_ids=input_ids, attention_mask=mask, use_cache=False).last_hidden_state

    enc = Enc(m).eval()
    # referencias de PyTorch antes de exportar
    refs = {}
    prompts = ["photo of a galvanized steel carport, sandwich panel roof, daylight, realistic",
               "a steel spiral staircase in a white loft"]
    for p in prompts:
        ids, _, _ = sana_ids(tok, p)
        refs[p] = (ids, enc(torch.tensor([ids])).numpy()[0])
    dummy = torch.tensor([sana_ids(tok, prompts[0])[0][:40]])
    t0 = time.time()
    torch.onnx.export(enc, (dummy,), path, input_names=["input_ids"], output_names=["last_hidden_state"],
                      dynamic_axes={"input_ids": {1: "seq"}, "last_hidden_state": {1: "seq"}},
                      opset_version=OPSET, do_constant_folding=False, dynamo=False)
    log(f"Gemma exportado en {time.time() - t0:.0f} s ({model_bytes(path) / 1e9:.1f} GB)")
    del enc, m
    gc.collect()

    from onnxruntime.quantization.matmul_4bits_quantizer import MatMul4BitsQuantizer
    import base64
    # el estado oculto de <bos> (posición 0) es el mismo para cualquier prompt (Gemma es
    # causal): se guarda exacto en fp32 y la app lo pone en lugar del cuantizado
    bos = next(iter(refs.values()))[1][0].astype("<f4")
    manifest["bos_hidden_b64"] = base64.b64encode(bos.tobytes()).decode()

    def evaluate(path):
        s = sess(path)
        res = {}
        for p, (ids, ref) in refs.items():
            t0 = time.time()
            out = s.run(None, {"input_ids": np.array([ids], np.int64)})[0][0]
            dt = time.time() - t0
            out[0] = ref[0]
            res[p] = {"tokens": len(ids), "cos_min": round(min(cos(out[i], ref[i]) for i in range(1, len(ids))), 5),
                      "cos_all": round(cos(out[1:], ref[1:]), 6), "s": round(dt, 1)}
        del s
        return res

    cands = []
    for block, acc in ((32, None), (32, 4), (16, None)):
        model = onnx.load(path, load_external_data=True)
        t0 = time.time()
        q = MatMul4BitsQuantizer(model, block_size=block, is_symmetric=True, accuracy_level=acc)
        q.process()
        model = int8_embedding(q.model.model)
        tmp = f"{RAW}/te_b{block}_a{acc}.onnx"
        save_single(model, tmp)
        del model, q
        gc.collect()
        res = evaluate(tmp)
        score = min(r["cos_all"] for r in res.values())
        log(f"Gemma int4 bloque {block} precisión {acc} ({time.time() - t0:.0f} s):", res)
        cands.append((score, block, acc, tmp, res))
    top = max(c[0] for c in cands)
    # el cálculo int8 (precisión 4) es más rápido: se queda si apenas pierde
    fast = [c for c in cands if c[2] == 4 and c[0] >= top - 0.002]
    best = fast[0] if fast else max(cands, key=lambda c: c[0])
    for c in cands:
        if c is not best:
            os.remove(c[3])
    shutil.rmtree(os.path.dirname(path))
    dst = f"{OUT}/sana_text_encoder_int4.onnx"
    shutil.move(best[3], dst)
    log(f"elegido: bloque {best[1]}, precisión {best[2]} (coseno {best[0]})")
    manifest["check_text"] = best[4]
    manifest["text_int4"] = {"block_size": best[1], "accuracy_level": best[2]}
    assert best[0] > 0.98, "el codificador de texto int4 se aparta demasiado"
    return refs


# --------------------------------------------------------------------------- generador (DiT)

def export_transformer(manifest, refs):
    import torch
    from diffusers import SanaTransformer2DModel
    torch.set_grad_enabled(False)
    tr = SanaTransformer2DModel.from_pretrained(f"{RAW}/transformer", torch_dtype=torch.float32).eval()
    gscale = float(tr.config.guidance_embeds_scale)
    log("DiT:", sum(p.numel() for p in tr.parameters()) / 1e9, "B parámetros · guidance_embeds_scale", gscale)

    class Step(torch.nn.Module):
        """x_t (latente TrigFlow, con sigma_data) y ángulo s -> x0 predicho."""

        def __init__(self, tr):
            super().__init__()
            self.tr = tr

        def forward(self, x, s, emb, mask, guidance):
            scm = torch.sin(s) / (torch.cos(s) + torch.sin(s))
            sv = scm.view(-1, 1, 1, 1)
            norm = torch.sqrt(sv ** 2 + (1 - sv) ** 2)
            inp = x / SIGMA_DATA * norm
            out = self.tr(inp, encoder_hidden_states=emb, encoder_attention_mask=mask, guidance=guidance * gscale,
                          timestep=scm, return_dict=False)[0]
            v = ((1 - 2 * sv) * inp + (1 - 2 * sv + 2 * sv ** 2) * out) / norm * SIGMA_DATA
            sc = s.view(-1, 1, 1, 1)
            return torch.cos(sc) * x - torch.sin(sc) * v

    step = Step(tr).eval()
    rng = np.random.default_rng(0)
    emb = torch.tensor(rng.standard_normal((1, MAX_SEQ, 2304)).astype(np.float32))
    mask = torch.zeros(1, MAX_SEQ)
    mask[0, :40] = 1
    x = torch.tensor(rng.standard_normal((1, 32, 24, 24)).astype(np.float32) * SIGMA_DATA)
    s = torch.tensor([1.3])
    g = torch.tensor([GUIDANCE])
    raw = f"{RAW}/tr_onnx/tr.onnx"
    os.makedirs(os.path.dirname(raw), exist_ok=True)
    torch.onnx.export(step, (x, s, emb, mask, g), raw, input_names=["x", "s", "emb", "mask", "guidance"],
                      output_names=["x0"], dynamic_axes={"x": {2: "h", 3: "w"}, "x0": {2: "h", 3: "w"}},
                      opset_version=OPSET, do_constant_folding=True, dynamo=False)
    model = onnx.load(raw, load_external_data=True)
    model = weight_only_int8(model)
    dst = f"{OUT}/sana_transformer_int8.onnx"
    save_single(model, dst)
    shutil.rmtree(os.path.dirname(raw))
    del model
    s_ = sess(dst)
    checks = {}
    for hw in (24, 32):
        xx = torch.tensor(rng.standard_normal((1, 32, hw, hw)).astype(np.float32) * SIGMA_DATA)
        ref = step(xx, s, emb, mask, g).numpy()
        t0 = time.time()
        got = s_.run(None, {"x": xx.numpy(), "s": s.numpy(), "emb": emb.numpy(), "mask": mask.numpy(),
                            "guidance": g.numpy()})[0]
        checks[f"{hw * 32}px"] = {"cos": round(cos(got, ref), 6), "max_abs": float(np.abs(got - ref).max()),
                                  "s": round(time.time() - t0, 1)}
        log("DiT ONNX int8 vs PyTorch:", checks[f"{hw * 32}px"])
    manifest["check_transformer"] = checks
    manifest["guidance"] = GUIDANCE
    assert all(c["cos"] > 0.995 for c in checks.values()), "el DiT int8 se aparta demasiado"
    del tr, step
    gc.collect()


# --------------------------------------------------------------------------- autoencoder (DC-AE)

def export_vae(manifest):
    import torch
    from diffusers import AutoencoderDC
    torch.set_grad_enabled(False)
    vae = AutoencoderDC.from_pretrained(f"{RAW}/vae", torch_dtype=torch.float32).eval()
    manifest["vae_scaling_factor"] = float(vae.config.scaling_factor)

    class E(torch.nn.Module):
        def __init__(self, v):
            super().__init__()
            self.v = v

        def forward(self, sample):
            return self.v.encode(sample).latent

    class D(torch.nn.Module):
        def __init__(self, v):
            super().__init__()
            self.v = v

        def forward(self, latent_sample):
            return self.v.decode(latent_sample).sample

    rng = np.random.default_rng(1)
    img = torch.tensor(rng.uniform(-1, 1, (1, 3, 256, 256)).astype(np.float32))
    lat = torch.tensor(rng.standard_normal((1, 32, 8, 8)).astype(np.float32))
    checks = {}
    for name, mod, arg, inn, outn in (("dcae_encoder", E(vae), img, "sample", "latent"),
                                      ("dcae_decoder", D(vae), lat, "latent_sample", "sample")):
        raw = f"{RAW}/{name}/{name}.onnx"
        os.makedirs(os.path.dirname(raw), exist_ok=True)
        torch.onnx.export(mod, (arg,), raw, input_names=[inn], output_names=[outn],
                          dynamic_axes={inn: {2: "h", 3: "w"}, outn: {2: "h", 3: "w"}},
                          opset_version=OPSET, do_constant_folding=True, dynamo=False)
        m = onnx.load(raw, load_external_data=True)
        dst = f"{OUT}/{name}.onnx"
        if model_bytes(raw) > 400e6:  # pesos de las convoluciones en int8 por canal
            m = weight_only_int8(m)
        save_single(m, dst)
        s = sess(dst)
        # otra resolución para comprobar que el tamaño es libre
        a2 = torch.tensor(rng.uniform(-1, 1, (1, 3, 384, 384)).astype(np.float32)) if inn == "sample" else \
            torch.tensor(rng.standard_normal((1, 32, 12, 12)).astype(np.float32))
        ref = mod(a2).numpy()
        got = s.run(None, {inn: a2.numpy()})[0]
        checks[name] = {"cos": round(cos(got, ref), 6), "max_abs": float(np.abs(got - ref).max())}
        log(name, checks[name])
    manifest["check_vae"] = checks
    return vae


# --------------------------------------------------------------------------- pipeline como la app

class Pipe:
    """Réplica en numpy de lib/ai/sana_pipeline.dart."""

    def __init__(self, tok, manifest):
        self.tok = tok
        self.m = manifest
        self.te = sess(f"{OUT}/sana_text_encoder_int4.onnx")
        self.tr = sess(f"{OUT}/sana_transformer_int8.onnx")
        self.enc = sess(f"{OUT}/dcae_encoder.onnx")
        self.dec = sess(f"{OUT}/dcae_decoder.onnx")
        self.sf = manifest["vae_scaling_factor"]

    def text(self, prompt):
        ids, max_all, sel = sana_ids(self.tok, prompt)
        h = self.te.run(None, {"input_ids": np.array([ids], np.int64)})[0][0]
        emb = np.zeros((MAX_SEQ, h.shape[1]), np.float32)
        mask = np.zeros(MAX_SEQ, np.float32)
        for k, p in enumerate(sel):
            if p < len(ids):
                emb[k] = h[p]
                mask[k] = 1
        return emb[None], mask[None]

    def encode(self, rgb):
        x = (rgb.astype(np.float32) / 127.5 - 1).transpose(2, 0, 1)[None]
        return self.enc.run(None, {"sample": x})[0] * self.sf * SIGMA_DATA

    def decode(self, x0):
        img = self.dec.run(None, {"latent_sample": x0 / SIGMA_DATA / self.sf})[0][0]
        return ((img.transpose(1, 2, 0) + 1) * 127.5).clip(0, 255).astype(np.uint8)

    def run(self, prompt, size=1024, angles=(1.5708, 1.3), init=None, seed=0):
        rng = np.random.default_rng(seed)
        emb, mask = self.text(prompt)
        hw = size // 32
        if init is None:
            x = rng.standard_normal((1, 32, hw, hw)).astype(np.float32) * SIGMA_DATA
        else:
            z = rng.standard_normal(init.shape).astype(np.float32) * SIGMA_DATA
            x = math.cos(angles[0]) * init + math.sin(angles[0]) * z
        x0 = None
        for i, a in enumerate(angles):
            x0 = self.tr.run(None, {"x": x, "s": np.array([a], np.float32), "emb": emb, "mask": mask,
                                    "guidance": np.array([GUIDANCE], np.float32)})[0]
            if i + 1 < len(angles):
                z = rng.standard_normal(x0.shape).astype(np.float32) * SIGMA_DATA
                x = math.cos(angles[i + 1]) * x0 + math.sin(angles[i + 1]) * z
        return self.decode(x0)


def samples(tok, manifest):
    p = Pipe(tok, manifest)
    times = {}
    prompt = ("photo of a galvanized steel carport for two cars, sandwich panel roof, "
              "on a paved driveway next to a house, daylight, blue sky, realistic, sharp focus, 35mm")
    for size in (1024, 768):
        t0 = time.time()
        img = p.run(prompt, size=size)
        times[f"t2i_{size}"] = round(time.time() - t0, 1)
        Image.fromarray(img).save(f"{OUT}/sample_t2i_{size}.png")
    # img2img desde el render de muestra (como la foto fiel: fondo y armonizado)
    r = Image.open("scripts/sample_render.png").convert("RGB").resize((1024, 1024), Image.LANCZOS)
    init = p.encode(np.asarray(r))
    for name, angles in (("i2i_fondo", (math.atan(2.9), math.atan(0.9))), ("i2i_suave", (math.atan(0.6),))):
        t0 = time.time()
        img = p.run(prompt, size=1024, angles=angles, init=init, seed=3)
        times[name] = round(time.time() - t0, 1)
        Image.fromarray(img).save(f"{OUT}/sample_{name}.png")
    manifest["timing_s_4cpu"] = times
    log("tiempos (4 CPU):", times)


def reference_diffusers(tok):
    """Imagen de referencia con el pipeline oficial de diffusers (PyTorch fp32)."""
    import torch
    from diffusers import SanaSprintPipeline
    pipe = SanaSprintPipeline.from_pretrained(RAW, torch_dtype=torch.float32)
    g = torch.Generator().manual_seed(0)
    img = pipe("photo of a galvanized steel carport for two cars, sandwich panel roof, on a paved driveway next to "
               "a house, daylight, blue sky, realistic, sharp focus, 35mm", num_inference_steps=2, generator=g,
               height=1024, width=1024).images[0]
    img.save(f"{OUT}/sample_diffusers_1024.png")
    del pipe
    gc.collect()


if __name__ == "__main__":
    t_all = time.time()
    manifest = {"model": REPO, "license": "Apache-2.0 (SANA-Sprint) · Gemma Terms of Use (codificador de texto) · MIT (DC-AE)",
                "sigma_data": SIGMA_DATA, "max_sequence_length": MAX_SEQ, "latent_channels": 32, "latent_factor": 32,
                "default_angles": [1.5708, 1.3]}
    download()
    tok = tokenizer_part(manifest)
    refs = export_text(tok, manifest)
    export_transformer(manifest, refs)
    export_vae(manifest)
    samples(tok, manifest)
    if "--no-reference" not in sys.argv:
        try:
            reference_diffusers(tok)
        except Exception as e:  # la referencia es solo para comparar a ojo
            log("referencia de diffusers no disponible:", e)
    files = {f: {"size": os.path.getsize(f"{OUT}/{f}"), "sha256": sha(f"{OUT}/{f}")}
             for f in sorted(os.listdir(OUT)) if not f.startswith("sample") and f != "manifest.json"}
    manifest["files"] = files
    with open(f"{OUT}/manifest.json", "w", encoding="utf-8") as f:
        json.dump(manifest, f, indent=1, ensure_ascii=False)
    log(json.dumps({k: v for k, v in manifest.items() if k not in ("tokenizer_tests", "chi")}, indent=1, ensure_ascii=False))
    log(f"total {time.time() - t_all:.0f} s")
