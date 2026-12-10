import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../ai/model_gate.dart';
import '../ai/model_manager.dart';
import '../ai/photo_fidelity.dart';
import '../ai/photo_prompt.dart';
import '../ai/remote_steps.dart';
import '../ai/sd_pipeline.dart';
import '../engine/model.dart';
import '../services/export.dart';
import '../views/render_view.dart';
import 'models_screen.dart';

/// Abre la foto IA. Devuelve el PNG elegido para la portada del PDF (o null).
Future<Uint8List?> openAiPhoto(BuildContext context,
    {required Design d,
    required Finish finish,
    required OrbitCamera cam,
    required double sun,
    required bool roof}) async {
  final mgr = ModelManager.instance;
  await mgr.load();
  if (!context.mounted) return null;
  final remote = await remoteOn(AiStep.photo);
  if (!context.mounted) return null;
  if (!mgr.ready && !remote) {
    final rec = mgr.device?.recommended(ModelTask.photo);
    final go = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        icon: const Icon(Icons.auto_awesome),
        title: const Text('Descarga un modelo de IA'),
        content: Text('La foto realista se genera en tu dispositivo, sin internet. '
            'Antes hay que descargar un modelo una sola vez'
            '${rec != null ? ' (recomendado para ti: «${rec.name}», ≈ ${fmtBytes(rec.approxBytes)})' : ''}.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Ahora no')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Abrir gestor de modelos')),
        ],
      ),
    );
    if (go != true || !context.mounted) return null;
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ModelsScreen()));
    if (!mgr.ready || !context.mounted) return null;
  }
  return Navigator.of(context).push<Uint8List>(MaterialPageRoute(
      builder: (_) => AiPhotoScreen(d: d, finish: finish, cam: cam, sun: sun, roof: roof)));
}

class AiPhotoScreen extends StatefulWidget {
  final Design d;
  final Finish finish;
  final OrbitCamera cam;
  final double sun;
  final bool roof;
  const AiPhotoScreen(
      {super.key, required this.d, required this.finish, required this.cam, required this.sun, required this.roof});
  @override
  State<AiPhotoScreen> createState() => _AiPhotoScreenState();
}

class _AiPhotoScreenState extends State<AiPhotoScreen> {
  final mgr = ModelManager.instance;
  PhotoScene scene = PhotoScene.sunny;
  Uint8List? _renderPng;
  Uint8List? _renderRgba;
  Uint8List? _renderMask;
  Uint8List? _renderFlat; // el render sin sombras proyectadas
  PhotoScene? _renderScene; // ambiente con el que se pintó el fondo del render
  Uint8List? _photoPng;
  SdJob? _job;
  SdProgress? _progress;
  String? _error;
  String? _info;
  int _seed = 0;
  bool _remote = false; // la foto la genera el endpoint de Ajustes
  double _split = 0.5;
  final _clock = Stopwatch();
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    ModelGate.instance.enter(WorkflowStep.foto);
    _seed = DateTime.now().millisecondsSinceEpoch & 0x7fffffff;
    _prepare();
    remoteOn(AiStep.photo).then((v) {
      if (mounted) setState(() => _remote = v);
    });
  }

  @override
  void dispose() {
    _job?.cancel();
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _prepare() async {
    final size = mgr.effectiveSize;
    // Encuadre más cerrado que en el visor: cuanto más grande sale la estructura,
    // mejor conserva la IA los perfiles finos (a 384 px cada barrote son 1–2 píxeles).
    final c = widget.cam;
    final cam = OrbitCamera(yaw: c.yaw, pitch: c.pitch, distance: math.min(c.distance, 2.0));
    // Fondo pensado para la IA (cielo, césped o grava, losa en contraste con el
    // acabado) y no el del visor: el gris con niebla se confundía con el acero.
    final sc = scene;
    final bdrop = aiBackdrop(sc, widget.finish);
    final (rgba, img) = await renderHq(widget.d, widget.finish, cam,
        width: size, height: size, ss: 2, sun: widget.sun, roof: widget.roof, backdrop: bdrop);
    // el mismo encuadre sin sombras: la foto fiel mide con él cuánto oscurece cada sombra
    final (flat, flatImg) = await renderHq(widget.d, widget.finish, cam,
        width: size, height: size, ss: 2, sun: widget.sun, roof: widget.roof, backdrop: bdrop.withoutShadow());
    flatImg.dispose();
    final bd = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    // el alfa es la máscara de la estructura; el generador recibe el RGB opaco
    final mask = Uint8List(size * size);
    for (var i = 0; i < mask.length; i++) {
      mask[i] = rgba[i * 4 + 3];
      rgba[i * 4 + 3] = 255;
    }
    if (!mounted) return;
    setState(() {
      _renderRgba = rgba;
      _renderMask = mask;
      _renderFlat = flat;
      _renderScene = sc;
      _renderPng = bd!.buffer.asUint8List();
    });
  }

  Future<void> _generate() async {
    if (_renderRgba == null) return;
    if (_renderScene != scene) await _prepare();
    if (!mounted || _renderRgba == null) return;
    setState(() {
      _error = null;
      _photoPng = null;
      _progress = const SdProgress(0, 'Preparando…');
    });
    _clock
      ..reset()
      ..start();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
    var remoteNote = '';
    if (await remoteOn(AiStep.photo)) {
      try {
        final s = await remoteFor(AiStep.photo);
        if (mounted) setState(() => _progress = const SdProgress(0.1, 'Generando en el endpoint de IA…'));
        final png = await _remoteFaithful(s!);
        if (!mounted) return;
        setState(() {
          _photoPng = png.$1;
          _info = 'Endpoint de IA · ${(_clock.elapsedMilliseconds / 1000).toStringAsFixed(0)} s\n'
              '${fidelityNote(png.$2)}';
        });
        _tick?.cancel();
        _clock.stop();
        setState(() => _progress = null);
        return;
      } catch (e) {
        if (!await remoteFallsBack() || !mgr.ready) {
          _tick?.cancel();
          _clock.stop();
          if (mounted) {
            setState(() {
              _error = '$e'.replaceFirst('Exception: ', '');
              _progress = null;
            });
          }
          return;
        }
        remoteNote = 'El endpoint no ha podido (${'$e'.replaceFirst('Exception: ', '')}): con el modelo local.\n';
      }
    }
    try {
      final req = await mgr.buildRequest(
        prompt: photoPrompt(widget.d, widget.finish, scene, roof: widget.roof),
        initRgba: _renderRgba!,
        initMask: _renderMask,
        initUnshadowed: _renderFlat,
        backgroundPrompt: backgroundPrompt(widget.finish, scene),
        seed: _seed,
      );
      final job = startGeneration(req, (p) {
        if (mounted) setState(() => _progress = p);
      });
      _job = job;
      final release = ModelGate.instance.hold(ModelTask.photo, job.cancel);
      job.future.whenComplete(release).ignore();
      final res = await job.future;
      final png = await _rgbaToPng(res.rgba, res.size);
      if (!mounted) return;
      setState(() {
        _photoPng = png;
        _info = '$remoteNote${res.size} px · ${(res.elapsed.inMilliseconds / 1000).toStringAsFixed(0)} s · ${res.engineUsed}'
            ' · ${mgr.active?.name ?? ''}'
            '${res.fidelity == null ? '' : '\n${fidelityNote(res.fidelity!)}'}'
            '${res.softened ? ' Fondo rehecho más cerca del render.' : ''}'
            '${res.breakdown.isEmpty ? '' : '\n${res.breakdown}'}';
      });
    } on SdCancelled {
      // cancelado por el usuario
    } catch (e) {
      if (mounted) setState(() => _error = '$e'.replaceFirst('Exception: ', ''));
    } finally {
      _tick?.cancel();
      _clock.stop();
      _job = null;
      if (mounted) setState(() => _progress = null);
    }
  }

  /// Foto por el endpoint con `/images/edits` (render + máscara) y la guarda de
  /// fidelidad: la estructura sale la del render. Si el servicio no edita o cambia
  /// el encuadre, falla y se usa el modelo local.
  Future<(Uint8List, FidelityReport)> _remoteFaithful(RemoteLlmSettings s) async {
    final size = mgr.effectiveSize;
    final render = _renderRgba!, mask = _renderMask!;
    final maskRgba = Uint8List(size * size * 4);
    for (var i = 0; i < mask.length; i++) {
      maskRgba[i * 4 + 3] = mask[i] > 127 ? 255 : 0; // transparente = editable (fondo)
    }
    final edited = await remoteImageEdit(s, await _rgbaToPng(render, size), await _rgbaToPng(maskRgba, size),
        photoPrompt(widget.d, widget.finish, scene, roof: widget.roof),
        size: '${size}x$size');
    final codec = await ui.instantiateImageCodec(edited, targetWidth: size, targetHeight: size);
    final frame = await codec.getNextFrame();
    final bd = await frame.image.toByteData(format: ui.ImageByteFormat.rawRgba);
    frame.image.dispose();
    final res = await Isolate.run(() => faithfulFromEdit(rgbOf(render), mask, rgbOf(bd!.buffer.asUint8List()), size));
    if (res == null) throw Exception('el endpoint ha cambiado el encuadre del render');
    return (await _rgbaToPng(rgbaOf(res.$1), size), res.$2);
  }

  Future<Uint8List> _rgbaToPng(Uint8List rgba, int size) async {
    final c = Completer<ui.Image>();
    ui.decodeImageFromPixels(rgba, size, size, ui.PixelFormat.rgba8888, c.complete);
    final img = await c.future;
    final bd = await img.toByteData(format: ui.ImageByteFormat.png);
    return bd!.buffer.asUint8List();
  }

  Future<void> _save() async {
    if (_photoPng == null) return;
    try {
      final path = await exportPng(_photoPng!, widget.d, 'foto_ia');
      _snack('Foto guardada en $path');
    } catch (e) {
      _snack('No se pudo guardar: $e');
    }
  }

  void _snack(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  @override
  Widget build(BuildContext context) {
    final busy = _progress != null;
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Foto realista (IA local)'),
        actions: [
          IconButton(
            tooltip: 'Modelos y ajustes',
            icon: const Icon(Icons.tune),
            onPressed: busy
                ? null
                : () async {
                    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ModelsScreen()));
                    _prepare();
                  },
          ),
        ],
      ),
      body: LayoutBuilder(builder: (context, box) {
        final wide = box.maxWidth > 820;
        final viewer = _viewer(context);
        final controls = _controls(context, busy, cs);
        if (wide) {
          return Row(children: [
            Expanded(flex: 3, child: Padding(padding: const EdgeInsets.all(12), child: viewer)),
            SizedBox(width: 360, child: SingleChildScrollView(padding: const EdgeInsets.all(12), child: controls)),
          ]);
        }
        return ListView(padding: const EdgeInsets.all(12), children: [viewer, const SizedBox(height: 12), controls]);
      }),
    );
  }

  Widget _viewer(BuildContext context) {
    final before = _renderPng;
    final after = _photoPng;
    return AspectRatio(
      aspectRatio: 1,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Container(
          color: Colors.black12,
          child: before == null
              ? const Center(child: CircularProgressIndicator())
              : LayoutBuilder(builder: (context, b) {
                  final w = b.maxWidth;
                  return GestureDetector(
                    onHorizontalDragUpdate:
                        after == null ? null : (e) => setState(() => _split = (e.localPosition.dx / w).clamp(0.0, 1.0)),
                    onTapDown: after == null ? null : (e) => setState(() => _split = (e.localPosition.dx / w).clamp(0.0, 1.0)),
                    child: Stack(fit: StackFit.expand, children: [
                      Image.memory(before, fit: BoxFit.cover, gaplessPlayback: true, filterQuality: FilterQuality.medium),
                      if (after != null)
                        ClipRect(
                          clipper: _SplitClipper(_split),
                          child: Image.memory(after, fit: BoxFit.cover, gaplessPlayback: true, filterQuality: FilterQuality.medium),
                        ),
                      if (after != null)
                        Positioned(
                          left: w * _split - 1,
                          top: 0,
                          bottom: 0,
                          child: Container(width: 2, color: Colors.white),
                        ),
                      if (after != null) ...[
                        _badge('Foto IA', Alignment.topLeft),
                        _badge('Render 3D', Alignment.topRight),
                      ],
                      if (_progress != null) _progressOverlay(),
                    ]),
                  );
                }),
        ),
      ),
    );
  }

  Widget _badge(String t, Alignment a) => Align(
        alignment: a,
        child: Container(
          margin: const EdgeInsets.all(8),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(6)),
          child: Text(t, style: const TextStyle(color: Colors.white, fontSize: 12)),
        ),
      );

  Widget _progressOverlay() {
    final p = _progress!;
    final secs = _clock.elapsed.inSeconds;
    return Container(
      color: Colors.black45,
      alignment: Alignment.center,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(
          width: 72,
          height: 72,
          child: CircularProgressIndicator(value: math.max(0.02, p.fraction), strokeWidth: 6, color: Colors.white),
        ),
        const SizedBox(height: 14),
        Text(p.message, style: const TextStyle(color: Colors.white, fontSize: 15)),
        const SizedBox(height: 4),
        Text('${secs ~/ 60}:${(secs % 60).toString().padLeft(2, '0')}',
            style: const TextStyle(color: Colors.white70, fontSize: 12)),
      ]),
    );
  }

  Widget _controls(BuildContext context, bool busy, ColorScheme cs) {
    final t = Theme.of(context).textTheme;
    final m = mgr.active;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Ambiente', style: t.labelLarge),
      const SizedBox(height: 6),
      Wrap(spacing: 6, runSpacing: 4, children: [
        for (final s in PhotoScene.values)
          ChoiceChip(
            label: Text(s.label),
            selected: scene == s,
            onSelected: busy
                ? null
                : (_) {
                    setState(() => scene = s);
                    _prepare(); // el fondo del render cambia con el ambiente
                  },
          ),
      ]),
      const SizedBox(height: 12),
      Text('Realismo del entorno', style: t.labelLarge),
      const SizedBox(height: 6),
      SegmentedButton<int>(
        segments: [for (var i = 0; i < 3; i++) ButtonSegment(value: i, label: Text(fidelityLabels[i]))],
        selected: {mgr.fidelity},
        onSelectionChanged: busy
            ? null
            : (v) {
                mgr.fidelity = v.first;
                mgr.savePrefs();
                setState(() {});
              },
      ),
      const SizedBox(height: 4),
      Text(fidelityHelp[mgr.fidelity], style: t.bodySmall),
      const SizedBox(height: 16),
      if (busy)
        OutlinedButton.icon(
          onPressed: () => _job?.cancel(),
          icon: const Icon(Icons.stop),
          label: const Text('Cancelar'),
        )
      else
        FilledButton.icon(
          onPressed: _renderRgba == null ? null : _generate,
          icon: const Icon(Icons.auto_awesome),
          label: Text(_photoPng == null ? 'Generar foto' : 'Generar de nuevo'),
        ),
      if (_photoPng != null && !busy) ...[
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () {
            setState(() => _seed = (_seed * 1103515245 + 12345) & 0x7fffffff);
            _generate();
          },
          icon: const Icon(Icons.casino_outlined),
          label: const Text('Otra variante'),
        ),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: OutlinedButton.icon(onPressed: _save, icon: const Icon(Icons.download), label: const Text('Guardar')),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: FilledButton.tonalIcon(
              onPressed: () => Navigator.of(context).pop(_photoPng),
              icon: const Icon(Icons.picture_as_pdf),
              label: const Text('Usar en el PDF'),
            ),
          ),
        ]),
      ],
      if (_error != null) ...[
        const SizedBox(height: 12),
        Card(
          color: cs.errorContainer,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Text(_error!, style: TextStyle(color: cs.onErrorContainer)),
          ),
        ),
      ],
      const SizedBox(height: 12),
      if (_info != null) Text(_info!, style: t.bodySmall),
      if (_remote)
        Text(
          'Endpoint de IA activado para la foto (Ajustes): el fondo se edita fuera del dispositivo y la '
          'estructura se queda la del render.'
          '${mgr.ready ? ' Si falla, se usa el modelo local.' : ''}',
          style: t.bodySmall,
        ),
      Text(
        'Modelo: ${m?.name ?? '—'} · ${mgr.effectiveSize} px · ${mgr.decision(ModelTask.photo).runsOn}. '
        'La IA genera el entorno, la luz y los materiales; la estructura (geometría, piezas, medidas y '
        'posición) es siempre la del render 3D y se comprueba al terminar. Las medidas y perfiles válidos '
        'son los de los planos.',
        style: t.bodySmall,
      ),
    ]);
  }
}

/// Nota de fidelidad para el usuario.
String fidelityNote(FidelityReport r) => r.ok
    ? 'Estructura idéntica al render (bordes coincidentes al ${(r.structure * 100).toStringAsFixed(0)} %).'
    : 'Aviso: la foto se aparta del render (${r.structure < 0.9 ? 'bordes al ${(r.structure * 100).toStringAsFixed(0)} %' : 'el suelo bajo la estructura ha cambiado'}).';

class _SplitClipper extends CustomClipper<Rect> {
  final double f;
  _SplitClipper(this.f);
  @override
  Rect getClip(Size size) => Rect.fromLTWH(0, 0, size.width * f, size.height);
  @override
  bool shouldReclip(covariant _SplitClipper old) => old.f != f;
}
