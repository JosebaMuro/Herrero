// Avatar animado de la IA en la app (paquetes de Infinito Avatares).
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../ai/remote_core.dart';
import 'avatar_activity.dart';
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
  const AnimatedAvatar({super.key, required this.pack, required this.state, this.size = 40, this.onOnceDone});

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
    if (old.state != widget.state) _restart();
  }

  void _restart() {
    if (!AnimatedAvatar.animate) {
      _c.value = motionOnce(widget.state) ? 1 : .25;
      return;
    }
    _c.duration = Duration(milliseconds: (motionSeconds(widget.state) * 1000).round());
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
    final cs = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final p = widget.pack;
    final clip = p?.clip(widget.state, darkMode: dark) ?? '';
    final s = widget.size;
    final radius = BorderRadius.circular(s * .22);
    if (clip.isNotEmpty && isAnimatedImageClip(clip)) {
      // el clip ya trae su movimiento
      return ClipRRect(borderRadius: radius, child: _image(p!.file(clip), cs));
    }
    final still = _image(p?.file(p.still), cs);
    return SizedBox(
      width: s,
      height: s,
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, _) {
          final t = _c.value;
          final pose = motionPose(widget.state, t);
          return CustomPaint(
            foregroundPainter: AvatarOverlayPainter(widget.state, t, cs.primary),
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
                      child: Transform.scale(scale: pose.scale, child: still),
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
  AvatarOverlayPainter(this.state, this.t, this.accent);
  final String state;
  final double t;
  final Color accent;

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
        const cols = [Color(0xFFFF6384), Color(0xFFFFCD56), Color(0xFF4BC0C0), Color(0xFF36A2EB), Color(0xFF9966FF)];
        for (var k = 0; k < 26; k++) {
          final x = (k * .381966 + .05) % 1;
          final y = ((t * 1.3 + k * .137) % 1.2) - .1;
          final c = k % 6 == 5 ? accent : cols[k % 5];
          canvas.drawRect(Rect.fromLTWH((x + .02 * math.sin(10 * t + k)) * n, y * n, .03 * n, .045 * n), p..color = c);
        }
        if (t < .45) ring(.5, .5, .2 + .6 * t, 1 - t / .45, gold);
      case 'connecting':
        ring(.5, .5, .44, .35 + .35 * math.sin(4 * math.pi * t).abs(), accent);
    }
  }

  @override
  bool shouldRepaint(AvatarOverlayPainter old) => old.t != t || old.state != state || old.accent != accent;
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
                message: '${pack?.name ?? 'Herrero'}: ${avatarStateLabel[_state] ?? _state}',
                child: InkWell(
                  key: const ValueKey('live-avatar'),
                  onTap: widget.onTap,
                  borderRadius: BorderRadius.circular(widget.size * .22),
                  child: AnimatedAvatar(
                    pack: pack,
                    state: _state,
                    size: widget.size,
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
