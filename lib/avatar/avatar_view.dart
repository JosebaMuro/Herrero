// Avatar animado de la IA en la app (paquetes de Infinito Avatares).
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../ai/remote_core.dart';
import 'avatar_activity.dart';
import 'avatar_face.dart';
import 'avatar_speaker.dart';
import 'avatar_motion.dart';
import 'avatar_pack.dart';

/// Avatares de la app y el elegido para la IA.
class AppAvatars {
  AppAvatars._();
  static final AppAvatars instance = AppAvatars._();

  /// Carpeta de pruebas (si no, la de la app).
  static String? dirOverride;

  /// Carpeta de Infinito para las pruebas (si no, la del equipo).
  static String? Function()? infinitoOverride;

  late final AvatarStore store = AvatarStore(
    () async => dirOverride ?? '${(await getApplicationSupportDirectory()).path}${Platform.pathSeparator}avatares',
    infinitoDir: () => infinitoOverride != null
        ? infinitoOverride!()
        : (Platform.isAndroid || Platform.isIOS ? null : infinitoAvatarsDirFrom(infinitoConfigPath())),
  );

  /// Avatar de la IA que se ve (null = el de serie de Herrero).
  final chosen = ValueNotifier<AvatarPack?>(null);

  /// Mostrar el avatar de la IA.
  final enabled = ValueNotifier<bool>(true);

  /// Clave guardada ('' = el de serie; 'infinito' = el que use Infinito).
  String key = '';

  static const _kKey = 'avatar.ia';
  static const _kOn = 'avatar.enabled';

  Future<void> load() async {
    // estados propios del avatar elegido cuando la conversación los nombra
    final act = AvatarActivity.instance;
    act.moodFor = (text) => moodState(chosen.value, text);
    await AvatarSpeech.instance.load();
    act.moodDuration = (state) {
      final c = chosen.value?.customState(state);
      final secs = motionSeconds(state, motion: c?.motion ?? '');
      return Duration(milliseconds: (math.max(2.4, secs) * 1000).round());
    };
    try {
      final sp = await SharedPreferences.getInstance();
      key = sp.getString(_kKey) ?? '';
      enabled.value = sp.getBool(_kOn) ?? true;
    } catch (_) {}
    await _resolve();
  }

  Future<void> _resolve() async {
    var k = key;
    if (k == 'infinito') {
      final id = Platform.isAndroid || Platform.isIOS ? null : infinitoChosenAvatar(infinitoConfigPath());
      k = id == null ? '' : 'infinito:$id';
    }
    try {
      chosen.value = await store.byKey(k);
    } catch (_) {
      chosen.value = null;
    }
  }

  Future<void> use(String k) async {
    key = k;
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setString(_kKey, k);
    } catch (_) {}
    await _resolve();
  }

  Future<void> setEnabled(bool on) async {
    enabled.value = on;
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setBool(_kOn, on);
    } catch (_) {}
  }

  /// Vuelve a leer el elegido (tras editarlo o borrarlo).
  Future<void> refresh() => _resolve();
}

/// Un avatar en un estado: el clip si Flutter lo anima (GIF o WebP animado) o,
/// si no hay clip o es un vídeo, la imagen fija con el movimiento de Infinito.
class AnimatedAvatar extends StatefulWidget {
  const AnimatedAvatar(
      {super.key, required this.pack, required this.state, this.size = 40, this.onOnceDone, this.voice = false});

  /// Mover los labios con la voz de la IA ([AvatarSpeech]).
  final bool voice;

  /// Animar en bucle. En `flutter test` va quieto (si no, pumpAndSettle no
  /// termina nunca); las pruebas del avatar lo encienden.
  static bool animate = !Platform.environment.containsKey('FLUTTER_TEST');

  /// null: el avatar de serie de Herrero (un herrero con casco).
  final AvatarPack? pack;
  final String state;
  final double size;

  /// Al acabar un estado de una vez (despertar, ¡hecho!).
  final VoidCallback? onOnceDone;

  @override
  State<AnimatedAvatar> createState() => _AnimatedAvatarState();
}

class _AnimatedAvatarState extends State<AnimatedAvatar> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this);

  @override
  void initState() {
    super.initState();
    _restart();
  }

  @override
  void didUpdateWidget(AnimatedAvatar old) {
    super.didUpdateWidget(old);
    if (old.state != widget.state || old.pack != widget.pack) _restart();
  }

  CustomState? get _custom => widget.pack?.customState(widget.state);

  /// Movimiento del estado propio ('' en los de Muse).
  String get _motion => widget.state.startsWith('x-') ? (_custom?.motion ?? 'calma') : '';

  double get _seconds => motionSeconds(widget.state, motion: _motion);

  void _restart() {
    if (!AnimatedAvatar.animate) {
      _c.value = motionOnce(widget.state) ? 1 : .25;
      return;
    }
    _c.duration = Duration(milliseconds: (_seconds * 1000).round());
    if (motionOnce(widget.state)) {
      _c.forward(from: 0).then((_) {
        if (mounted) widget.onOnceDone?.call();
      });
    } else {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Widget _image(String? path, ColorScheme cs) {
    final s = widget.size;
    if (path != null && File(path).existsSync()) {
      return Image.file(
        File(path),
        width: s,
        height: s,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => _default(cs),
      );
    }
    return _default(cs);
  }

  Widget _default(ColorScheme cs) => Container(
    width: widget.size,
    height: widget.size,
    color: cs.primaryContainer,
    alignment: Alignment.center,
    child: Icon(Icons.engineering, size: widget.size * .66, color: cs.onPrimaryContainer),
  );

  @override
  Widget build(BuildContext context) {
    if (!widget.voice) return _build(context, false);
    return ValueListenableBuilder<bool>(
      valueListenable: AvatarSpeech.instance.speaking,
      builder: (ctx, talking, _) => _build(ctx, talking),
    );
  }

  Widget _build(BuildContext context, bool talking) {
    final cs = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final p = widget.pack;
    final talkFace = talking && p?.face != null;
    // al hablar con cara, la imagen fija con los labios vivos (como Infinito)
    final clip = talkFace ? '' : (p?.clip(widget.state, darkMode: dark) ?? '');
    final s = widget.size;
    final radius = BorderRadius.circular(s * .22);
    if (clip.isNotEmpty && isAnimatedImageClip(clip)) {
      // el clip ya trae su movimiento
      return ClipRRect(borderRadius: radius, child: _image(p!.file(clip), cs));
    }
    // los estados propios con pose de la IA la animan a ella; si no, la fija
    final pose0 = _custom?.pose ?? '';
    final usePose = pose0.isNotEmpty && p!.file(pose0) != null && File(p.file(pose0)!).existsSync();
    final stillPath = usePose ? p.file(pose0) : p?.file(p.still);
    final face = usePose ? null : p?.face;
    final live = (AnimatedAvatar.animate || talkFace) && face != null && stillPath != null && File(stillPath).existsSync();
    final still = live ? null : _image(stillPath, cs);
    final motion = _motion;
    final secs = _seconds;
    return SizedBox(
      width: s,
      height: s,
      child: AnimatedBuilder(
        animation: talking ? Listenable.merge([_c, AvatarSpeech.instance.level]) : _c,
        builder: (_, _) {
          final t = _c.value;
          final lv = talking ? AvatarSpeech.instance.level.value : 0.0;
          var pose = motionPose(widget.state, t, motion: motion);
          if (talking) {
            // pequeños movimientos de cabeza, más vivos cuanto más alto habla
            final w = DateTime.now().millisecondsSinceEpoch / 1000;
            pose = AvatarPose(
              scale: pose.scale * (1 + (face == null ? .05 : .01) * lv),
              rot: pose.rot + .02 * math.sin(w * 2.3) * lv,
              dx: pose.dx,
              dy: pose.dy + .012 * lv,
              alpha: pose.alpha,
            );
          }
          Widget img = still ?? const SizedBox.shrink();
          if (live) {
            // ojos y boca vivos (Infinito Avatares 1.12.0.a)
            var (open, mouth) = motion.isEmpty
                ? expressionAt(widget.state, t * secs, secs)
                : customExpression(motion, t * secs, secs);
            if (talking) mouth = math.max(mouth * .3, lv * .85);
            img = FaceStill(path: stillPath, face: face, open: open, mouth: mouth, size: s, fallback: _default(cs));
          }
          return CustomPaint(
            foregroundPainter: AvatarOverlayPainter(widget.state, t, cs.primary, motion: motion),
            child: ClipRRect(
              borderRadius: radius,
              child: ColoredBox(
                color: cs.primaryContainer,
                child: Opacity(
                  opacity: pose.alpha.clamp(0.0, 1.0),
                  child: Transform.translate(
                    offset: Offset(pose.dx * s, pose.dy * s),
                    child: Transform.rotate(
                      angle: pose.rot,
                      child: Transform.scale(scale: pose.scale, child: img),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Adornos de cada estado (como los de Infinito): bocadillo con puntos,
/// satélites, chispas, confeti y anillo.
class AvatarOverlayPainter extends CustomPainter {
  AvatarOverlayPainter(this.state, this.t, this.accent, {this.motion = ''});
  final String state;
  final double t;
  final Color accent;

  /// Movimiento de un estado propio (`x-<id>`).
  final String motion;

  @override
  void paint(Canvas canvas, Size size) {
    final n = size.width;
    final p = Paint()..isAntiAlias = true;
    void disc(double fx, double fy, double fr, double a, Color c) =>
        canvas.drawCircle(Offset(fx * n, fy * n), fr * n, p..color = c.withValues(alpha: a.clamp(0.0, 1.0)));
    void ring(double fx, double fy, double fr, double a, Color c) => canvas.drawCircle(
      Offset(fx * n, fy * n),
      fr * n,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.5, n / 45)
        ..color = c.withValues(alpha: a.clamp(0.0, 1.0)),
    );
    void star(double fx, double fy, double fr, double a, Color c) {
      final cx = fx * n, cy = fy * n, r = fr * n;
      final path = Path()
        ..moveTo(cx, cy - r)
        ..quadraticBezierTo(cx, cy, cx + r, cy)
        ..quadraticBezierTo(cx, cy, cx, cy + r)
        ..quadraticBezierTo(cx, cy, cx - r, cy)
        ..quadraticBezierTo(cx, cy, cx, cy - r);
      canvas.drawPath(path, Paint()..color = c.withValues(alpha: a.clamp(0.0, 1.0)));
    }

    const gold = Color(0xFFFFD65A);
    void tint(Color c, double a) =>
        canvas.drawRect(Offset.zero & size, Paint()..color = c.withValues(alpha: a.clamp(0.0, 1.0)));
    void heart(double fx, double fy, double fr, double a, Color c) {
      final cx = fx * n, cy = fy * n, r = fr * n;
      final path = Path()
        ..moveTo(cx, cy + r)
        ..cubicTo(cx - 1.6 * r, cy - .1 * r, cx - .7 * r, cy - 1.3 * r, cx, cy - .45 * r)
        ..cubicTo(cx + .7 * r, cy - 1.3 * r, cx + 1.6 * r, cy - .1 * r, cx, cy + r)
        ..close();
      canvas.drawPath(path, Paint()..color = c.withValues(alpha: a.clamp(0.0, 1.0)));
    }

    void confetti() {
      const cols = [Color(0xFFFF6384), Color(0xFFFFCD56), Color(0xFF4BC0C0), Color(0xFF36A2EB), Color(0xFF9966FF)];
      for (var k = 0; k < 26; k++) {
        final x = (k * .381966 + .05) % 1;
        final y = ((t * 1.3 + k * .137) % 1.2) - .1;
        final c = k % 6 == 5 ? accent : cols[k % 5];
        canvas.drawRect(Rect.fromLTWH((x + .02 * math.sin(10 * t + k)) * n, y * n, .03 * n, .045 * n), p..color = c);
      }
    }

    if (state.startsWith('x-')) {
      // adornos de los estados propios (customMotions de Infinito)
      switch (motion) {
        case 'alegria':
          for (var k = 0; k < 4; k++) {
            final ph = (t + k / 4) % 1;
            star(.2 + .6 * (k % 2), .25 + .12 * (k ~/ 2), .04 * (1 - ph) + .01, 1 - ph, gold);
          }
        case 'tristeza':
          tint(const Color(0xFF28468C), .18);
          for (var k = 0; k < 14; k++) {
            final x = (k * .381966 + .03) % 1;
            final y = ((t * 1.6 + k * .173) % 1.1) - .1;
            canvas.drawRect(Rect.fromLTWH(x * n, y * n, .006 * n, .05 * n), p..color = const Color(0xFFAAC8FF));
          }
        case 'enfado':
          tint(const Color(0xFFC81E1E), .12 + .08 * math.sin(2 * math.pi * t).abs());
        case 'sorpresa':
          if (t < .5) ring(.5, .5, .25 + .5 * t, 1 - 2 * t, Colors.white);
        case 'calma':
          ring(.5, .5, .44 + .02 * math.sin(2 * math.pi * t), .35, const Color(0xFFBEE6FF));
        case 'amor':
          for (var k = 0; k < 5; k++) {
            final ph = (t + k / 5) % 1;
            heart(.15 + .7 * ((k * .618) % 1), .9 - .8 * ph, .045, 1 - ph, const Color(0xFFEB3C6E));
          }
        case 'miedo':
          tint(const Color(0xFF0A0A1E), .28);
        case 'orgullo':
          star(.78, .2, .07 * math.sin(math.pi * t).abs(), 1, const Color(0xFFFFF0A0));
        case 'cansancio':
          tint(const Color(0xFF141428), .15);
          for (var k = 0; k < 3; k++) {
            final ph = (t + k / 3) % 1;
            disc(.72 + .12 * ph, .3 - .2 * ph, .012 + .02 * ph, 1 - ph, const Color(0xFFE6E6FF));
          }
        case 'fiesta':
          confetti();
        case 'pensativo':
          disc(.80, .17, .085, .92, Colors.white);
          for (var k = 0; k < 3; k++) {
            final ph = math.max(0.0, math.sin(2 * math.pi * (t - k * .15)));
            disc(.745 + k * .055, .17 - .02 * ph, .018, .5 + .5 * ph, accent);
          }
      }
      return;
    }
    switch (state) {
      case 'waking':
        if (t < .5) ring(.5, .5, .30 + .25 * t, 1 - 2 * t, accent);
      case 'working':
        disc(.80, .17, .12, .92, Colors.white);
        for (var k = 0; k < 3; k++) {
          final ph = math.max(0.0, math.sin(2 * math.pi * (t - k * .15)));
          disc(.725 + k * .075, .17 - .025 * ph, .025, .5 + .5 * ph, accent);
        }
      case 'waiting_for_subagents':
        for (var k = 0; k < 3; k++) {
          final a = 2 * math.pi * t + k * 2 * math.pi / 3;
          disc(.5 + .42 * math.cos(a), .5 + .42 * math.sin(a) * .35 + .08, .05, 1, accent);
        }
      case 'making_something':
        for (var k = 0; k < 5; k++) {
          final ph = (t + k / 5) % 1;
          final a = k * 1.9 + ph * 1.2;
          final r = .25 + .22 * ph;
          star(.5 + r * math.cos(a), .55 - r * math.sin(a) * .9, .07 * (1 - ph) + .02, 1 - ph, gold);
        }
      case 'milestone_level_up':
        confetti();
        if (t < .45) ring(.5, .5, .2 + .6 * t, 1 - t / .45, gold);
      case 'connecting':
        ring(.5, .5, .44, .35 + .35 * math.sin(4 * math.pi * t).abs(), accent);
    }
  }

  @override
  bool shouldRepaint(AvatarOverlayPainter old) =>
      old.t != t || old.state != state || old.accent != accent || old.motion != motion;
}

/// El avatar de la IA, vivo: cambia de estado con lo que hace Herrero
/// (pensando al leer tu texto, creando algo al hacer la foto o leer un
/// plano, ¡hecho! al terminar…).
class LiveAvatar extends StatefulWidget {
  const LiveAvatar({super.key, this.size = 36, this.onTap});
  final double size;
  final VoidCallback? onTap;

  @override
  State<LiveAvatar> createState() => _LiveAvatarState();
}

class _LiveAvatarState extends State<LiveAvatar> {
  final _act = AvatarActivity.instance;
  late String _state = _act.state;
  StreamSubscription<String>? _sub;

  @override
  void initState() {
    super.initState();
    _sub = _act.changes.listen((s) {
      if (mounted) setState(() => _state = s);
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = AppAvatars.instance;
    return ValueListenableBuilder<bool>(
      valueListenable: app.enabled,
      builder: (_, on, _) => !on
          ? const SizedBox.shrink()
          : ValueListenableBuilder<AvatarPack?>(
              valueListenable: app.chosen,
              builder: (_, pack, _) => Tooltip(
                message: '${pack?.name ?? 'Herrero'}: '
                    '${avatarStateLabel[_state] ?? pack?.customState(_state)?.name ?? _state}',
                child: InkWell(
                  key: const ValueKey('live-avatar'),
                  onTap: widget.onTap,
                  borderRadius: BorderRadius.circular(widget.size * .22),
                  child: AnimatedAvatar(
                    pack: pack,
                    state: _state,
                    size: widget.size,
                    voice: true,
                    onOnceDone: () => Future<void>.delayed(_act.onceRemaining + const Duration(milliseconds: 30), () {
                      if (mounted) setState(() => _state = _act.state);
                    }),
                  ),
                ),
              ),
            ),
    );
  }
}

/// Imagen fija del avatar con los ojos y la boca vivos: la misma deformación
/// que Infinito Avatares 1.12.0.a, en un cuadrado de 256 px. Los fotogramas se
/// guardan por apertura (en pasos) para no rehacerlos a cada tic.
class FaceStill extends StatefulWidget {
  const FaceStill({
    super.key,
    required this.path,
    required this.face,
    required this.open,
    required this.mouth,
    required this.size,
    required this.fallback,
  });
  final String path;
  final FaceMarks face;
  final double open, mouth, size;
  final Widget fallback;

  @override
  State<FaceStill> createState() => _FaceStillState();
}

class _FaceBase {
  _FaceBase(this.rgba, this.image);
  final Uint8List rgba;
  final ui.Image image;
  final frames = <int, ui.Image>{};
  final pending = <int>{};
}

class _FaceStillState extends State<FaceStill> {
  static final _bases = <String, Future<_FaceBase?>>{};
  _FaceBase? _base;
  ui.Image? _last;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(FaceStill old) {
    super.didUpdateWidget(old);
    if (old.path != widget.path) _load();
  }

  String get _key {
    final f = File(widget.path);
    final m = f.existsSync() ? f.lastModifiedSync().millisecondsSinceEpoch : 0;
    return '${widget.path}|$m';
  }

  void _load() {
    _base = null;
    _last = null;
    _bases.putIfAbsent(_key, () => _decodeFace(widget.path)).then((b) {
      if (mounted) setState(() => _base = b);
    });
  }

  // 11 pasos de ojos × 21 de boca como mucho
  static int _q(double open, double mouth) => (open.clamp(0.0, 1.0) * 10).round() * 32 + (mouth.clamp(0.0, 1.0) * 20).round();

  ui.Image? _frame(_FaceBase b) {
    final k = _q(widget.open, widget.mouth);
    if (k == _q(1, 0)) return b.image;
    final f = b.frames[k];
    if (f != null) return f;
    if (b.pending.add(k)) {
      final open = (k ~/ 32) / 10, mouth = (k % 32) / 20;
      final px = faceFrame(b.rgba, faceSize, widget.face, open, mouth);
      ui.decodeImageFromPixels(px, faceSize, faceSize, ui.PixelFormat.rgba8888, (img) {
        b.frames[k] = img;
        b.pending.remove(k);
        if (mounted) setState(() {});
      });
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final b = _base;
    if (b == null) {
      return Image.file(File(widget.path), width: widget.size, height: widget.size, fit: BoxFit.cover,
          gaplessPlayback: true, errorBuilder: (_, _, _) => widget.fallback);
    }
    final img = _frame(b) ?? _last ?? b.image;
    _last = img;
    return RawImage(image: img, width: widget.size, height: widget.size, fit: BoxFit.cover, filterQuality: FilterQuality.medium);
  }
}

/// Recorta la imagen en cuadrado como Infinito (en retratos, algo arriba) y
/// la deja en RGBA de [faceSize] px.
Future<_FaceBase?> _decodeFace(String path) async {
  try {
    final codec = await ui.instantiateImageCodec(await File(path).readAsBytes());
    final img = (await codec.getNextFrame()).image;
    final w = img.width.toDouble(), h = img.height.toDouble();
    final side = math.min(w, h);
    final x0 = (w - side) / 2, y0 = h > w ? (h - side) / 5 : 0.0;
    final rec = ui.PictureRecorder();
    ui.Canvas(rec).drawImageRect(
      img,
      Rect.fromLTWH(x0, y0, side, side),
      Rect.fromLTWH(0, 0, faceSize.toDouble(), faceSize.toDouble()),
      Paint()..filterQuality = FilterQuality.high,
    );
    final sq = await rec.endRecording().toImage(faceSize, faceSize);
    img.dispose();
    final data = await sq.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
    if (data == null) return null;
    return _FaceBase(data.buffer.asUint8List(), sq);
  } catch (_) {
    return null;
  }
}


/// La imagen fija en el cuadrado en que se marcan los ojos y la boca.
Future<ui.Image?> faceSquareImage(String path) async => (await _decodeFace(path))?.image;
