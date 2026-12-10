// Foto IA de alta resolución con SANA-Sprint 0.6B (NVIDIA, Apache-2.0): un
// transformador de difusión (DiT) con atención lineal que genera a 1024 px en 1-2
// pasos. Latente DC-AE de 32 canales a 1/32 de la imagen, texto con Gemma-2-2B.
//
// El ONNX del generador ya lleva dentro el precondicionamiento sCM de diffusers
// (SanaSprintPipeline): recibe x_t en el espacio TrigFlow (con sigma_data) y el
// ángulo s, y devuelve x0. Aquí solo queda el planificador:
//   x_s = cos(s)·x0 + sin(s)·sigma_data·z
// Los niveles de la foto fiel (pasos de SD-Turbo 0..999) se pasan al mismo nivel de
// ruido: s = atan(sigma_SD(t)), así el flujo de photo_fidelity no cambia.
// Ver scripts/convert_sana_sprint.py (la misma cuenta en numpy, comprobada en CI).
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:onnxruntime/onnxruntime.dart';

import 'gemma_tokenizer.dart';
import 'ort_core.dart';
import 'sd_pipeline.dart';

/// Instrucción que SANA antepone al prompt (complex_human_instruction de diffusers).
const sanaChi = "Given a user prompt, generate an 'Enhanced prompt' that provides detailed visual descriptions "
    'suitable for image generation. Evaluate the level of detail in the user prompt:\n'
    '- If the prompt is simple, focus on adding specifics about colors, shapes, sizes, textures, and spatial '
    'relationships to create vivid and concrete scenes.\n'
    '- If the prompt is already detailed, refine and enhance the existing details slightly without overcomplicating.\n'
    'Here are examples of how to transform or refine prompts:\n'
    '- User Prompt: A cat sleeping -> Enhanced: A small, fluffy white cat curled up in a round shape, sleeping '
    'peacefully on a warm sunny windowsill, surrounded by pots of blooming red flowers.\n'
    '- User Prompt: A busy city street -> Enhanced: A bustling city street scene at dusk, featuring glowing street '
    'lamps, a diverse crowd of people in colorful clothing, and a double-decker bus passing by towering glass '
    'skyscrapers.\n'
    'Please generate only the enhanced description for the prompt below and avoid including any additional '
    'commentary or evaluations:\n'
    'User Prompt: ';

const sanaSigmaData = 0.5;
const sanaMaxSeq = 300;
const sanaChannels = 32;
const sanaHidden = 2304;

/// Ids que ve Gemma y posiciones que se pasan al DiT, como
/// SanaSprintPipeline._get_gemma_prompt_embeds: CHI + prompt (en minúsculas), sin
/// relleno (Gemma es causal y el relleno va a la derecha, así que los tokens reales
/// no cambian), cortado a nChi + 298 tokens; posiciones [0] + las 299 últimas de la
/// secuencia con relleno.
(List<int> ids, List<int> select) sanaTokens(GemmaTokenizer tok, String prompt, {int? chiTokens}) {
  final nChi = chiTokens ?? tok.encode(sanaChi).length;
  final maxAll = nChi + sanaMaxSeq - 2;
  var ids = tok.encode(sanaChi + prompt.toLowerCase().trim());
  if (ids.length > maxAll) ids = ids.sublist(0, maxAll);
  final sel = [0, for (var p = maxAll - sanaMaxSeq + 1; p < maxAll; p++) p];
  return (ids, sel);
}

/// Ángulo TrigFlow con el mismo nivel de ruido que el paso [t] de SD-Turbo.
double sanaAngle(List<double> sdSigmas, int t) => math.atan(sdSigmas[t.clamp(0, 999)]);

/// Ángulos para generar desde ruido puro con [steps] pasos (como diffusers: 1,5708 y
/// 1,3 con dos pasos).
List<double> sanaNoiseAngles(int steps) {
  if (steps <= 1) return const [1.5708];
  if (steps == 2) return const [1.5708, 1.3];
  return [for (var i = 0; i < steps; i++) 1.5708 * (1 - i / steps)];
}

/// Estado oculto exacto de `<bos>` (fp32) del manifest.json de la carpeta del modelo,
/// o una lista vacía si no está.
Float32List sanaBosHidden(String dir) {
  try {
    final f = File(pathIn(dir, 'manifest.json'));
    if (!f.existsSync()) return Float32List(0);
    final b64 = (json.decode(f.readAsStringSync()) as Map<String, dynamic>)['bos_hidden_b64'];
    if (b64 is! String) return Float32List(0);
    final bytes = base64.decode(b64);
    return Float32List.fromList(ByteData.sublistView(bytes).buffer.asFloat32List(bytes.offsetInBytes, bytes.length ~/ 4));
  } catch (_) {
    return Float32List(0);
  }
}

class SanaGen implements LatentGen {
  final SdRequest req;
  final OrtRunOptions ro;
  final void Function(double, String) progress;
  final Set<String> used;
  late final OrtModel te = OrtModel(pathIn(req.modelDir, req.textEncoderFile), req, quantized: true);
  late final OrtModel enc = OrtModel(pathIn(req.modelDir, req.vaeEncoderFile), req, quantized: false);
  late final OrtModel dec = OrtModel(pathIn(req.modelDir, req.vaeDecoderFile), req, quantized: false);
  late final OrtModel dit = OrtModel(pathIn(req.modelDir, req.unetFile), req, quantized: true);
  final sig = sigmasTable();
  late final Gauss g = Gauss(req.seed);
  GemmaTokenizer? _tok;
  int? _nChi;
  Float32List? _bos;
  SanaGen(this.req, this.ro, this.progress, this.used);

  @override
  int get factor => 32;
  @override
  OrtEp get textEp => te.ep;
  @override
  OrtEp get encEp => enc.ep;
  @override
  OrtEp get decEp => dec.ep;
  @override
  OrtEp get genEp => dit.ep;

  int get size => req.size;
  int get h => size ~/ 32;
  int get w => size ~/ 32;
  int get n => sanaChannels * h * w;
  int get plane => size * size;

  @override
  Future<Object> text(String prompt) async {
    final tok = _tok ??= await GemmaTokenizer.fromFile(pathIn(req.modelDir, req.tokenizerFile));
    _nChi ??= tok.encode(sanaChi).length;
    _bos ??= sanaBosHidden(req.modelDir);
    final (ids, sel) = sanaTokens(tok, prompt, chiTokens: _nChi);
    final idsT = OrtValueTensor.createTensorWithDataList(Int64List.fromList(ids), [1, ids.length]);
    final hid = te.runN(ro, {'input_ids': idsT}, ids.length * sanaHidden);
    idsT.release();
    used.add(te.ep.label);
    final emb = Float32List(sanaMaxSeq * sanaHidden);
    final mask = Float32List(sanaMaxSeq);
    for (var k = 0; k < sel.length; k++) {
      final p = sel[k];
      if (p >= ids.length) continue;
      mask[k] = 1;
      emb.setRange(k * sanaHidden, (k + 1) * sanaHidden, hid, p * sanaHidden);
    }
    // <bos> (posición 0) es igual para cualquier prompt: el valor exacto en fp32
    if (_bos != null && _bos!.length == sanaHidden) emb.setRange(0, sanaHidden, _bos!);
    return (emb, mask);
  }

  @override
  void releaseText() => te.release();

  @override
  Float32List encode(Float32List rgb) {
    final img = Float32List(3 * plane);
    for (var o = 0; o < plane; o++) {
      img[o] = rgb[o * 3] / 127.5 - 1;
      img[plane + o] = rgb[o * 3 + 1] / 127.5 - 1;
      img[2 * plane + o] = rgb[o * 3 + 2] / 127.5 - 1;
    }
    final t = OrtValueTensor.createTensorWithDataList(img, [1, 3, size, size]);
    final e = enc.runN(ro, {'sample': t}, n);
    t.release();
    used.add(enc.ep.label);
    final k = req.vaeScale * sanaSigmaData;
    for (var i = 0; i < n; i++) {
      e[i] *= k;
    }
    return e;
  }

  @override
  Float32List decode(Float32List lat) {
    final z = Float32List(n);
    final k = 1 / (req.vaeScale * sanaSigmaData);
    for (var j = 0; j < n; j++) {
      z[j] = lat[j] * k;
    }
    final zT = OrtValueTensor.createTensorWithDataList(z, [1, sanaChannels, h, w]);
    final out = dec.runN(ro, {'latent_sample': zT}, 3 * plane);
    zT.release();
    used.add(dec.ep.label);
    return planarToRgb(out, plane);
  }

  @override
  void load() => dit.session;

  @override
  Float32List denoise(Float32List? init, List<int> ts, Object cond,
      {Float32List? lmask, double keep = 0, double p0 = 0.35, double p1 = 0.75}) {
    final (emb, mask) = cond as (Float32List, Float32List);
    final angles = init == null ? sanaNoiseAngles(ts.length) : [for (final t in ts) sanaAngle(sig, t)];
    var x = Float32List(n);
    final a0 = angles.first;
    if (init != null) {
      final c = math.cos(a0), s = math.sin(a0) * sanaSigmaData;
      for (var i = 0; i < n; i++) {
        x[i] = c * init[i] + s * g.next();
      }
    } else {
      for (var i = 0; i < n; i++) {
        x[i] = g.next() * sanaSigmaData;
      }
    }
    final embT = OrtValueTensor.createTensorWithDataList(emb, [1, sanaMaxSeq, sanaHidden]);
    final maskT = OrtValueTensor.createTensorWithDataList(mask, [1, sanaMaxSeq]);
    final gT = OrtValueTensor.createTensorWithDataList(Float32List.fromList([req.guidance]), [1]);
    var x0 = x;
    for (var i = 0; i < angles.length; i++) {
      progress(p0 + (p1 - p0) * i / angles.length, 'Generando (paso ${i + 1} de ${angles.length})…');
      final xT = OrtValueTensor.createTensorWithDataList(x, [1, sanaChannels, h, w]);
      final sT = OrtValueTensor.createTensorWithDataList(Float32List.fromList([angles[i]]), [1]);
      x0 = dit.runN(ro, {'x': xT, 's': sT, 'emb': embT, 'mask': maskT, 'guidance': gT}, n);
      xT.release();
      sT.release();
      if (i + 1 < angles.length) {
        final c = math.cos(angles[i + 1]), s = math.sin(angles[i + 1]) * sanaSigmaData;
        final nx = Float32List(n);
        final pl = h * w;
        for (var j = 0; j < n; j++) {
          final z = g.next();
          var v = c * x0[j] + s * z;
          if (lmask != null && keep > 0 && init != null) {
            // la estructura vuelve al render (mismo ruido) entre pasos
            final m = lmask[j % pl] * keep;
            if (m > 0) v = v * (1 - m) + (c * init[j] + s * z) * m;
          }
          nx[j] = v;
        }
        x = nx;
      }
    }
    embT.release();
    maskT.release();
    gT.release();
    used.add(dit.ep.label);
    return x0;
  }

  @override
  void release() {
    te.release();
    dit.release();
    enc.release();
    dec.release();
  }
}
