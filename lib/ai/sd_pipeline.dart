import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:onnxruntime/onnxruntime.dart';

import 'ort_core.dart';
import 'ort_util.dart';
import 'clip_tokenizer.dart';
import 'photo_fidelity.dart';
import 'sana_pipeline.dart';

export 'accel.dart' show AiEngine, AiEngineLabel, enginesForPlatform;
export 'photo_fidelity.dart' show FidelityReport;
export 'sana_pipeline.dart' show SanaGen;

/// Petición de generación (se envía al isolate de trabajo).
class SdRequest {
  final String modelDir;
  final String textEncoderFile;
  final String unetFile;
  final String vaeEncoderFile;
  final String vaeDecoderFile;
  final double vaeScale;
  final String prompt;
  final int size;
  final int steps;
  final double strength;

  /// Pasos de difusión explícitos (img2img): si se dan, sustituyen a steps/strength.
  final List<int>? timesteps;
  final Uint8List? initRgba; // size x size RGBA

  /// Máscara de la estructura (size x size, 0..255), del alfa del render para la IA.
  /// Entre pasos de difusión la estructura se devuelve hacia el render en la
  /// proporción [keep]: el fondo se genera libre y la estructura no se deforma ni
  /// aparecen piezas que no existen (otra barandilla, una puerta…). Con un solo
  /// paso no actúa.
  final Uint8List? initMask;

  /// El mismo render sin sombras proyectadas (RGBA, opcional): base limpia para el
  /// fondo de la foto fiel y medida exacta de las sombras, que se ponen después.
  final Uint8List? initUnshadowed;
  final double keep;

  /// Modo fiel (con [initRgba] e [initMask]): prompt del entorno SIN la
  /// estructura. La IA genera el fondo a partir del render sin la estructura, se
  /// pega encima la estructura exacta del render y un paso suave unifica la luz;
  /// la guarda de fidelidad devuelve los bordes del render (ver photo_fidelity.dart).
  final String? backgroundPrompt;

  /// Pasos del fondo (más altos, más fotográfico) y del armonizado final.
  final List<int> backgroundTimesteps;
  final List<int> harmonizeTimesteps;
  final int seed;
  final int threads;
  final AiEngine engine;

  /// Familia del generador: 'sdturbo' (UNet, 512 px) o 'sana' (DiT, hasta 1024 px).
  final String family;

  /// Tokenizador (SANA: tokenizer.json de Gemma) y escala de guía destilada.
  final String tokenizerFile;
  final double guidance;

  const SdRequest({
    required this.modelDir,
    this.textEncoderFile = 'sdturbo_text_encoder_int8.onnx',
    required this.unetFile,
    this.vaeEncoderFile = 'sdturbo_vae_encoder.onnx',
    this.vaeDecoderFile = 'sdturbo_vae_decoder.onnx',
    this.vaeScale = 0.18215,
    required this.prompt,
    this.size = 512,
    this.steps = 2,
    this.strength = 0.5,
    this.timesteps,
    this.initRgba,
    this.initMask,
    this.initUnshadowed,
    this.keep = 0.6,
    this.backgroundPrompt,
    this.backgroundTimesteps = const [666, 332],
    this.harmonizeTimesteps = const [249],
    this.seed = 0,
    this.threads = 4,
    this.engine = AiEngine.auto,
    this.family = 'sdturbo',
    this.tokenizerFile = 'sana_tokenizer.json',
    this.guidance = 4.5,
  });
}

class SdProgress {
  final double fraction;
  final String message;
  const SdProgress(this.fraction, this.message);
}

class SdResult {
  final Uint8List rgba;
  final int size;
  final Duration elapsed;
  final String engineUsed;

  /// Tiempo y motor de cada paso, p. ej. «Generar 31,2 s CPU · Revelar 0,6 s NNAPI».
  final String breakdown;

  /// Comprobación de fidelidad al render (solo en el modo fiel).
  final FidelityReport? fidelity;

  /// El fondo de la IA se apartaba del render y se ha rehecho más suave.
  final bool softened;
  SdResult(this.rgba, this.size, this.elapsed, this.engineUsed,
      [this.breakdown = '', this.fidelity, this.softened = false]);
}

class SdCancelled implements Exception {
  @override
  String toString() => 'Generación cancelada';
}

/// Trabajo de generación en curso (cancelable).
class SdJob {
  final Future<SdResult> future;
  final void Function() cancel;
  SdJob._(this.future, this.cancel);
}

/// Lanza la generación en un isolate para no bloquear la interfaz.
SdJob startGeneration(SdRequest req, void Function(SdProgress) onProgress) {
  final rp = ReceivePort();
  final completer = Completer<SdResult>();
  Isolate? iso;
  var cancelled = false;

  void finish() {
    rp.close();
    iso?.kill(priority: Isolate.immediate);
  }

  rp.listen((msg) {
    if (completer.isCompleted) return;
    if (msg is SdProgress) {
      onProgress(msg);
    } else if (msg is SdResult) {
      completer.complete(msg);
      finish();
    } else if (msg is String) {
      completer.completeError(Exception(msg));
      finish();
    } else if (msg is List) {
      // error no capturado dentro del isolate: [mensaje, pila]
      completer.completeError(Exception(_friendly(msg.isEmpty ? 'Error' : msg.first as Object)));
      finish();
    }
  });
  Isolate.spawn(_entry, [rp.sendPort, req], onError: rp.sendPort)
      .then((i) {
        iso = i;
        if (cancelled) i.kill(priority: Isolate.immediate);
      })
      .catchError((Object e) {
        if (!completer.isCompleted) completer.completeError(e);
        rp.close();
      });
  return SdJob._(completer.future, () {
    cancelled = true;
    if (!completer.isCompleted) completer.completeError(SdCancelled());
    finish();
  });
}

Future<SdResult> generateImage(SdRequest req, void Function(SdProgress) onProgress) =>
    startGeneration(req, onProgress).future;

Future<void> _entry(List<dynamic> args) async {
  final SendPort sp = args[0];
  final SdRequest req = args[1];
  try {
    final res = await _run(req, (f, m) => sp.send(SdProgress(f, m)));
    sp.send(res);
  } catch (e) {
    sp.send(_friendly(e));
  }
}

String _friendly(Object e) {
  final s = '$e';
  if (s.contains('bad_alloc') || s.toLowerCase().contains('out of memory') || s.contains('Failed to allocate')) {
    return 'Memoria insuficiente para generar la imagen. Prueba una resolución menor o un modelo más ligero (SD-Turbo "Ligero").';
  }
  if (s.contains('NO_SUCHFILE') || s.contains('PathNotFoundException') || s.contains('No such file')) {
    return 'Faltan ficheros del modelo. Vuelve a descargarlo desde el gestor de modelos.';
  }
  return s;
}

/// Máscara de la estructura a la resolución latente (1/[factor]: 8 en SD-Turbo, 32
/// en SANA): cada celda toma el máximo de sus píxeles, para que los barrotes de 1–2
/// píxeles no se pierdan.
Float32List latentMask(Uint8List mask, int size, [int factor = 8]) {
  final s = size ~/ factor;
  final out = Float32List(s * s);
  for (var y = 0; y < size; y++) {
    final row = (y ~/ factor) * s;
    for (var x = 0; x < size; x++) {
      final v = mask[y * size + x] / 255;
      final k = row + x ~/ factor;
      if (v > out[k]) out[k] = v;
    }
  }
  return out;
}

// ---------------------------------------------------------------------------
// Planificador Euler discreto (timestep_spacing = trailing), igual que diffusers
// ---------------------------------------------------------------------------

List<double> sigmasTable() {
  final b0 = math.sqrt(0.00085), b1 = math.sqrt(0.012);
  var acp = 1.0;
  final out = <double>[];
  for (var i = 0; i < 1000; i++) {
    final b = math.pow(b0 + (b1 - b0) * i / 999, 2).toDouble();
    acp *= (1 - b);
    out.add(math.sqrt((1 - acp) / acp));
  }
  return out;
}

List<int> timestepsFor(int n) => [for (var i = 0; i < n; i++) (1000 - i * 1000 / n).round() - 1];

class Gauss {
  final math.Random r;
  double? _spare;
  Gauss(int seed) : r = math.Random(seed);
  double next() {
    if (_spare != null) {
      final s = _spare!;
      _spare = null;
      return s;
    }
    double u, v, s;
    do {
      u = r.nextDouble() * 2 - 1;
      v = r.nextDouble() * 2 - 1;
      s = u * u + v * v;
    } while (s >= 1 || s == 0);
    final m = math.sqrt(-2 * math.log(s) / s);
    _spare = v * m;
    return u * m;
  }
}

Float32List _flat(dynamic v) {
  final out = <double>[];
  void walk(dynamic x) {
    if (x is List) {
      for (final e in x) {
        walk(e);
      }
    } else {
      out.add((x as num).toDouble());
    }
  }

  walk(v);
  return Float32List.fromList(out);
}

String pathIn(String dir, String f) => '$dir${Platform.pathSeparator}$f';

/// Modelo ONNX con selección de motor y vuelta a CPU si la aceleración falla.
class OrtModel {
  final String path;
  final SdRequest req;
  final bool quantized;
  AiEngine engine;
  OrtEp ep = OrtEp.cpu;
  OrtSession? _s;
  OrtModel(this.path, this.req, {required this.quantized}) : engine = req.engine;

  OrtSession get session {
    if (_s != null) return _s!;
    final o = ortOpenAccel(path, req.threads, engine, quantized: quantized);
    ep = o.ep;
    return _s = o.session;
  }

  Float32List run(OrtRunOptions ro, Map<String, OrtValue> inputs) {
    List<OrtValue?> outs;
    try {
      outs = session.run(ro, inputs);
    } catch (e) {
      if (ep == OrtEp.cpu) rethrow;
      // la aceleración ha fallado en ejecución: reintento en CPU
      release();
      engine = AiEngine.cpu;
      outs = session.run(ro, inputs);
    }
    final r = _flat(outs[0]!.value);
    for (final o in outs) {
      o?.release();
    }
    return r;
  }

  /// Como [run] pero lee la salida directamente ([count] floats), sin listas anidadas:
  /// para salidas grandes (Gemma, DC-AE a 1024 px).
  Float32List runN(OrtRunOptions ro, Map<String, OrtValue> inputs, int count) {
    List<OrtValue?> outs;
    try {
      outs = session.run(ro, inputs);
    } catch (e) {
      if (ep == OrtEp.cpu) rethrow;
      release();
      engine = AiEngine.cpu;
      outs = session.run(ro, inputs);
    }
    final r = ortFloats(outs[0]!, count);
    for (final o in outs) {
      o?.release();
    }
    return r;
  }

  void release() {
    _s?.release();
    _s = null;
  }
}

/// Generador latente: SD-Turbo (UNet, latente 1/8) o SANA-Sprint (DiT, latente 1/32).
/// El flujo de la foto (fiel o img2img) es el mismo para los dos.
abstract class LatentGen {
  /// Lado de una celda del latente en píxeles (8 o 32).
  int get factor;

  /// Etiquetas del motor usado en cada parte (para el desglose).
  OrtEp get textEp;
  OrtEp get encEp;
  OrtEp get decEp;
  OrtEp get genEp;

  /// Condición de texto (embeddings) para [prompt].
  Future<Object> text(String prompt);

  /// Suelta el codificador de texto (deja memoria para el generador).
  void releaseText();
  Float32List encode(Float32List rgb);
  Float32List decode(Float32List lat);

  /// Carga explícita del generador (lo más lento la primera vez).
  void load();

  /// Difusión desde [init] (o ruido) por los niveles [ts] (pasos de SD 0..999).
  Float32List denoise(Float32List? init, List<int> ts, Object cond,
      {Float32List? lmask, double keep = 0, double p0 = 0.35, double p1 = 0.75});
  void release();
}

/// SD-Turbo: CLIP + UNet + VAE/TAESD con el planificador Euler de diffusers.
class _SdGen implements LatentGen {
  final SdRequest req;
  final OrtRunOptions ro;
  final void Function(double, String) progress;
  final Set<String> used;
  late final OrtModel te = OrtModel(pathIn(req.modelDir, req.textEncoderFile), req, quantized: true);
  late final OrtModel enc = OrtModel(pathIn(req.modelDir, req.vaeEncoderFile), req, quantized: false);
  late final OrtModel dec = OrtModel(pathIn(req.modelDir, req.vaeDecoderFile), req, quantized: false);
  late final OrtModel unet = OrtModel(pathIn(req.modelDir, req.unetFile), req, quantized: true);
  final sig = sigmasTable();
  late final Gauss g = Gauss(req.seed);
  ClipTokenizer? _tok;
  _SdGen(this.req, this.ro, this.progress, this.used);

  @override
  int get factor => 8;
  @override
  OrtEp get textEp => te.ep;
  @override
  OrtEp get encEp => enc.ep;
  @override
  OrtEp get decEp => dec.ep;
  @override
  OrtEp get genEp => unet.ep;

  int get size => req.size;
  int get h => size ~/ 8;
  int get w => size ~/ 8;
  int get n => 4 * h * w;
  int get plane => size * size;

  @override
  Future<Object> text(String prompt) async {
    final tok = _tok ??= await ClipTokenizer.fromDir(req.modelDir);
    final ids = tok.encode(prompt);
    final idsT = OrtValueTensor.createTensorWithDataList(Int64List.fromList(ids), [1, 77]);
    final emb = te.run(ro, {'input_ids': idsT});
    idsT.release();
    used.add(te.ep.label);
    return emb;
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
    final e = enc.run(ro, {'sample': t});
    t.release();
    used.add(enc.ep.label);
    for (var i = 0; i < n; i++) {
      e[i] *= req.vaeScale;
    }
    return e;
  }

  @override
  Float32List decode(Float32List lat) {
    final z = Float32List(n);
    for (var j = 0; j < n; j++) {
      z[j] = lat[j] / req.vaeScale;
    }
    final zT = OrtValueTensor.createTensorWithDataList(z, [1, 4, h, w]);
    final out = dec.run(ro, {'latent_sample': zT});
    zT.release();
    used.add(dec.ep.label);
    return planarToRgb(out, plane);
  }

  @override
  void load() => unet.session;

  @override
  Float32List denoise(Float32List? init, List<int> ts, Object cond,
      {Float32List? lmask, double keep = 0, double p0 = 0.35, double p1 = 0.75}) {
    final embedding = cond as Float32List;
    final s0 = sig[ts.first];
    var lat = Float32List(n);
    Float32List? noise;
    if (init != null) {
      noise = Float32List(n);
      for (var i = 0; i < n; i++) {
        noise[i] = g.next();
        lat[i] = init[i] + noise[i] * s0;
      }
    } else {
      final k = math.sqrt(s0 * s0 + 1);
      for (var i = 0; i < n; i++) {
        lat[i] = g.next() * k;
      }
    }
    final embT = OrtValueTensor.createTensorWithDataList(embedding, [1, 77, embedding.length ~/ 77]);
    for (var i = 0; i < ts.length; i++) {
      progress(p0 + (p1 - p0) * i / ts.length, 'Generando (paso ${i + 1} de ${ts.length})…');
      final t = ts[i];
      final sc = sig[t];
      final nx = i + 1 < ts.length ? sig[ts[i + 1]] : 0.0;
      final inp = Float32List(n);
      final k = 1 / math.sqrt(sc * sc + 1);
      for (var j = 0; j < n; j++) {
        inp[j] = lat[j] * k;
      }
      final xT = OrtValueTensor.createTensorWithDataList(inp, [1, 4, h, w]);
      final tT = OrtValueTensor.createTensorWithDataList(Float32List.fromList([t.toDouble()]), [1]);
      final eps = unet.run(ro, {'sample': xT, 'timestep': tT, 'encoder_hidden_states': embT});
      xT.release();
      tT.release();
      final dt = nx - sc;
      final nl = Float32List(n);
      for (var j = 0; j < n; j++) {
        nl[j] = lat[j] + eps[j] * dt;
      }
      if (lmask != null && keep > 0 && init != null && i + 1 < ts.length) {
        // estructura = render codificado + el mismo ruido al nivel siguiente
        final pl = h * w;
        for (var j = 0; j < n; j++) {
          final m = lmask[j % pl] * keep;
          if (m > 0) nl[j] = nl[j] * (1 - m) + (init[j] + noise![j] * nx) * m;
        }
      }
      lat = nl;
    }
    embT.release();
    used.add(unet.ep.label);
    return lat;
  }

  @override
  void release() {
    te.release();
    unet.release();
    enc.release();
    dec.release();
  }
}

/// Imagen planar [-1, 1] (3 x plano) → RGB 0..255 entrelazado.
Float32List planarToRgb(Float32List out, int plane) {
  final rgb = Float32List(plane * 3);
  for (var o = 0; o < plane; o++) {
    rgb[o * 3] = ((out[o] + 1) * 127.5).clamp(0, 255);
    rgb[o * 3 + 1] = ((out[plane + o] + 1) * 127.5).clamp(0, 255);
    rgb[o * 3 + 2] = ((out[2 * plane + o] + 1) * 127.5).clamp(0, 255);
  }
  return rgb;
}

Future<SdResult> _run(SdRequest req, void Function(double, String) progress) async {
  final sw = Stopwatch()..start();
  OrtEnv.instance.init();
  // Política de motor (accelChain): los modelos int8 dinámicos (texto, UNet) no los
  // admite NNAPI, así que en Android "Automático" solo acelera el VAE (fp32). En PC la
  // GPU (DirectML, CUDA u OpenVINO) se usa para todos.
  final used = <String>{};
  final ro = OrtRunOptions();

  final steps = <String>[];
  var lap = sw.elapsedMilliseconds;
  void mark(String what, [OrtEp? ep]) {
    final now = sw.elapsedMilliseconds;
    final secs = ((now - lap) / 1000).toStringAsFixed(1).replaceAll('.', ',');
    steps.add('$what $secs s${ep == null ? '' : ' ${ep.label}'}');
    lap = now;
  }

  final faithful = req.backgroundPrompt != null && req.initRgba != null && req.initMask != null;
  final LatentGen gen = req.family == 'sana' ? SanaGen(req, ro, progress, used) : _SdGen(req, ro, progress, used);
  final size = req.size;

  // 1) Texto -> embeddings
  progress(0.03, 'Interpretando la descripción…');
  final emb = await gen.text(req.prompt);
  final embBg = faithful ? await gen.text(req.backgroundPrompt!) : null;
  mark('Texto', gen.textEp);
  gen.releaseText();

  Float32List rgb;
  FidelityReport? report;
  var softened = false;
  if (faithful) {
    final render = rgbOf(req.initRgba!);
    final mask = req.initMask!;
    // 2) Fondo: el render sin la estructura → entorno fotográfico
    progress(0.1, 'Preparando el fondo sin la estructura…');
    final lit = removeStructure(render, mask, size);
    final Float32List empty, shadow;
    if (req.initUnshadowed != null) {
      empty = removeStructure(rgbOf(req.initUnshadowed!), mask, size);
      shadow = shadowBetween(lit, empty);
    } else {
      empty = lit;
      shadow = shadowRatio(lit, size);
    }
    final eEmpty = gen.encode(seedTexture(empty, size, seed: req.seed));
    mark('Render', gen.encEp);
    progress(0.2, 'Cargando el modelo de imagen…');
    gen.load();
    mark('Cargar generador');
    var bg = gen.decode(gen.denoise(eEmpty, req.backgroundTimesteps, embBg!, p0: 0.25, p1: 0.5));
    var comp = composite(render, mask, bg, shadow);
    // si el suelo de debajo se ha movido, el fondo se rehace más cerca del render
    if (checkFidelity(render, mask, comp, size).contact > 45 && req.backgroundTimesteps.first > 374) {
      softened = true;
      progress(0.5, 'Ajustando el fondo al render…');
      bg = gen.decode(gen.denoise(eEmpty, const [374], embBg, p0: 0.5, p1: 0.6));
      comp = composite(render, mask, bg, shadow);
    }
    mark('Fondo', gen.genEp);
    // 3) Armonizado suave de luz y color sobre la composición
    progress(0.62, 'Integrando la estructura en la foto…');
    final eComp = gen.encode(comp);
    final harm = gen.decode(gen.denoise(eComp, req.harmonizeTimesteps, emb,
        lmask: latentMask(mask, size, gen.factor), keep: req.keep, p0: 0.65, p1: 0.85));
    mark('Integrar', gen.genEp);
    // 4) Guarda: la forma del render, la luz de la IA
    progress(0.9, 'Comprobando la fidelidad al render…');
    final (fin, rep) = finishFaithful(render, mask, comp, harm, size);
    rgb = fin;
    report = rep;
    mark('Comprobar');
  } else {
    var ts = timestepsFor(req.steps);
    Float32List? init;
    Float32List? lmask;
    if (req.initRgba != null) {
      final k = math.max(1, math.min((req.steps * req.strength).floor(), req.steps));
      ts = req.timesteps ?? ts.sublist(req.steps - k);
      progress(0.12, 'Codificando el render 3D…');
      init = gen.encode(rgbOf(req.initRgba!));
      mark('Render', gen.encEp);
      if (req.initMask != null) lmask = latentMask(req.initMask!, size, gen.factor);
    }
    progress(0.22, 'Cargando el modelo de imagen…');
    gen.load();
    mark('Cargar generador');
    final lat = gen.denoise(init, ts, emb, lmask: lmask, keep: req.keep);
    mark('Generar', gen.genEp);
    progress(0.8, 'Revelando la imagen…');
    rgb = gen.decode(lat);
    mark('Revelar', gen.decEp);
  }
  gen.release();
  ro.release();
  OrtEnv.instance.release();

  final rgba = rgbaOf(rgb);
  progress(1, 'Listo');
  final accel = used.where((u) => u != 'CPU').toList();
  final engine = accel.isEmpty ? 'CPU (${req.threads} hilos)' : '${accel.join(' + ')} + CPU (${req.threads} hilos)';
  return SdResult(rgba, size, sw.elapsed, engine, steps.join(' · '), report, softened);
}
