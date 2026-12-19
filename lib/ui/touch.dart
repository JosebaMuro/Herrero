import 'dart:ffi' as ffi;
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Preferencia de interfaz: automática (según la pantalla), táctil o ratón y teclado.
enum TouchPref {
  auto('Automática'),
  on('Táctil'),
  off('Ratón y teclado');

  final String label;
  const TouchPref(this.label);
}

/// Modo táctil de Efesto: objetivos más grandes, gestos y menús de pulsación larga.
///
/// En automático se activa en el móvil, en equipos con pantalla táctil (Windows:
/// digitalizador integrado o externo; Linux y Raspberry Pi: dispositivo de entrada
/// directo en /proc/bus/input/devices) y en cuanto se toca la pantalla con el dedo.
class TouchUi extends ChangeNotifier {
  TouchUi._();
  static final instance = TouchUi._();

  static const prefKey = 'ui.touch';

  TouchPref _pref = TouchPref.auto;
  TouchPref get pref => _pref;

  /// El equipo tiene pantalla táctil (detectado al arrancar).
  bool hardwareTouch = false;

  /// Se ha tocado la pantalla con el dedo en esta sesión.
  bool sawTouch = false;

  bool get active => switch (_pref) {
    TouchPref.on => true,
    TouchPref.off => false,
    TouchPref.auto => hardwareTouch || sawTouch,
  };

  /// Texto para Ajustes: qué ha detectado el modo automático.
  String get detection {
    if (Platform.isAndroid || Platform.isIOS) return 'Móvil o tableta: táctil';
    if (hardwareTouch) return 'Pantalla táctil detectada';
    if (sawTouch) return 'Se ha tocado la pantalla con el dedo';
    return 'Sin pantalla táctil detectada';
  }

  Future<void> load() async {
    hardwareTouch = detectTouchHardware();
    try {
      final sp = await SharedPreferences.getInstance();
      _pref = TouchPref.values.firstWhere((p) => p.name == sp.getString(prefKey), orElse: () => TouchPref.auto);
    } catch (_) {}
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
    notifyListeners();
  }

  Future<void> setPref(TouchPref p) async {
    if (p == _pref) return;
    _pref = p;
    notifyListeners();
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setString(prefKey, p.name);
    } catch (_) {}
  }

  void _onPointer(PointerEvent e) {
    if (e is PointerDownEvent) noteDown(e.kind);
  }

  /// Un toque con el dedo activa el modo en automático (y se queda activo en la sesión,
  /// para que la interfaz no salte al alternar ratón y dedo).
  void noteDown(PointerDeviceKind kind) {
    if (kind != PointerDeviceKind.touch || sawTouch) return;
    final was = active;
    sawTouch = true;
    if (active != was) notifyListeners();
  }

  /// Solo para pruebas.
  @visibleForTesting
  void reset({TouchPref pref = TouchPref.auto, bool hardware = false}) {
    _pref = pref;
    hardwareTouch = hardware;
    sawTouch = false;
    notifyListeners();
  }
}

/// ¿Hay pantalla táctil? Móvil siempre; Windows por GetSystemMetrics(SM_DIGITIZER);
/// Linux leyendo los dispositivos de entrada.
bool detectTouchHardware() {
  try {
    if (Platform.isAndroid || Platform.isIOS) return true;
    if (Platform.isWindows) return _windowsDigitizer();
    if (Platform.isLinux) {
      final f = File('/proc/bus/input/devices');
      if (f.existsSync()) return linuxHasTouchscreen(f.readAsStringSync());
    }
  } catch (_) {}
  return false;
}

typedef _GetSystemMetricsC = ffi.Int32 Function(ffi.Int32);
typedef _GetSystemMetricsDart = int Function(int);

bool _windowsDigitizer() {
  const smDigitizer = 94, nidIntegrated = 0x01, nidExternal = 0x02, nidReady = 0x80;
  final f = ffi.DynamicLibrary.open('user32.dll')
      .lookupFunction<_GetSystemMetricsC, _GetSystemMetricsDart>('GetSystemMetrics');
  final v = f(smDigitizer);
  return (v & (nidIntegrated | nidExternal)) != 0 && (v & nidReady) != 0;
}

/// Busca en /proc/bus/input/devices un dispositivo de entrada directa
/// (INPUT_PROP_DIRECT, bit 1 de «B: PROP») con ejes absolutos: pantallas táctiles
/// como la oficial de la Raspberry Pi (FT5406), Goodix, ILITEK o eGalax. Los
/// paneles táctiles de portátil son indirectos (INPUT_PROP_POINTER) y no cuentan.
bool linuxHasTouchscreen(String devices) {
  for (final block in devices.split(RegExp(r'\n\s*\n'))) {
    final name = RegExp(r'N: Name="([^"]*)"').firstMatch(block)?.group(1)?.toLowerCase() ?? '';
    final prop = RegExp(r'B: PROP=([0-9a-fA-F]+)').firstMatch(block)?.group(1);
    final hasAbs = RegExp(r'B: ABS=[0-9a-fA-F ]*[1-9a-fA-F]').hasMatch(block);
    if (!hasAbs) continue;
    final direct =
        prop != null && (int.parse(prop.substring(prop.length > 8 ? prop.length - 8 : 0), radix: 16) & 0x2) != 0;
    final pen = name.contains('pen') || name.contains('stylus');
    if (direct && !pen) return true;
    if (name.contains('touchscreen') || name.contains('touch screen')) return true;
  }
  return false;
}

/// ¿Modo táctil activo? Se reconstruye al cambiar (se lee del tema).
bool touchActive(BuildContext context) => Theme.of(context).extension<TouchTheme>()?.active ?? false;

/// Marca en el tema si la interfaz está en modo táctil.
class TouchTheme extends ThemeExtension<TouchTheme> {
  final bool active;
  const TouchTheme(this.active);
  @override
  TouchTheme copyWith({bool? active}) => TouchTheme(active ?? this.active);
  @override
  TouchTheme lerp(TouchTheme? other, double t) => t < 0.5 ? this : (other ?? this);
}

/// Tema táctil: controles y zonas de toque más grandes (mínimo 52 dp), deslizadores
/// gruesos, barras de desplazamiento anchas y menús con más aire.
ThemeData touchTheme(ThemeData base) {
  const big = Size(64, 52);
  const pad = EdgeInsets.symmetric(horizontal: 20, vertical: 14);
  return base.copyWith(
    visualDensity: const VisualDensity(horizontal: 1, vertical: 1),
    materialTapTargetSize: MaterialTapTargetSize.padded,
    extensions: [...base.extensions.values.where((e) => e is! TouchTheme), const TouchTheme(true)],
    iconTheme: base.iconTheme.copyWith(size: 26),
    iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(minimumSize: const Size(52, 52), iconSize: 26)),
    // se combina con el estilo del tema (colores) en vez de sustituirlo
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(minimumSize: big, padding: pad).merge(base.filledButtonTheme.style),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(minimumSize: big, padding: pad),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(minimumSize: const Size(52, 48), padding: pad),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(minimumSize: big, padding: pad),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(style: SegmentedButton.styleFrom(minimumSize: const Size(52, 52))),
    listTileTheme: base.listTileTheme.copyWith(minTileHeight: 60, minVerticalPadding: 10),
    chipTheme: base.chipTheme.copyWith(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      labelStyle: const TextStyle(fontSize: 15),
    ),
    sliderTheme: base.sliderTheme.copyWith(
      trackHeight: 6,
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 13),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 28),
    ),
    scrollbarTheme: const ScrollbarThemeData(
      thickness: WidgetStatePropertyAll(10),
      radius: Radius.circular(6),
      interactive: true,
    ),
    tabBarTheme: base.tabBarTheme.copyWith(labelPadding: const EdgeInsets.symmetric(horizontal: 20)),
    tooltipTheme: const TooltipThemeData(
      triggerMode: TooltipTriggerMode.longPress,
      waitDuration: Duration(milliseconds: 600),
    ),
    popupMenuTheme: base.popupMenuTheme.copyWith(labelTextStyle: const WidgetStatePropertyAll(TextStyle(fontSize: 16))),
    inputDecorationTheme: base.inputDecorationTheme.copyWith(
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
    ),
  );
}

/// Acción de un menú contextual táctil.
class TouchAction {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool destructive;
  const TouchAction(this.icon, this.label, this.onTap, {this.destructive = false});
}

/// Menú contextual de pulsación larga: hoja inferior con botones grandes, al
/// alcance del pulgar. Vibra un poco al abrirse.
Future<void> showTouchActions(BuildContext context, {required String title, required List<TouchAction> actions}) async {
  HapticFeedback.mediumImpact();
  final picked = await showModalBottomSheet<TouchAction>(
    context: context,
    showDragHandle: true,
    builder: (c) {
      final cs = Theme.of(c).colorScheme;
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                title,
                style: Theme.of(c).textTheme.titleMedium,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.only(bottom: 8),
                children: [
                  for (final a in actions)
                    ListTile(
                      minTileHeight: 56,
                      leading: Icon(a.icon, color: a.destructive ? cs.error : null),
                      title: Text(a.label, style: TextStyle(fontSize: 16, color: a.destructive ? cs.error : null)),
                      onTap: () => Navigator.pop(c, a),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
  picked?.onTap();
}

/// Gestos disponibles, para la ayuda (Ajustes y botón de la ficha).
const touchGestures = <(IconData, String, String)>[
  (
    Icons.swipe,
    'Deslizar a izquierda o derecha',
    'Cambiar de pestaña en la ficha (Resumen, Despiece, Soldadura…). En las vistas de dibujo, desliza desde el borde.',
  ),
  (Icons.pinch, 'Pellizcar', 'Acercar y alejar la isométrica, los planos y el render.'),
  (
    Icons.pan_tool_alt_outlined,
    'Arrastrar',
    'Moverse por un plano o una vista ampliada; en el render, girar la cámara.',
  ),
  (Icons.rotate_right, 'Girar con dos dedos', 'Girar la isométrica.'),
  (
    Icons.touch_app_outlined,
    'Doble toque',
    'Ampliar en ese punto; otro doble toque vuelve a encajar la vista. En el render, cámara inicial.',
  ),
  (
    Icons.view_carousel_outlined,
    'Deslizar sobre el plano',
    'Con el plano sin ampliar, pasar a la hoja siguiente o anterior.',
  ),
  (
    Icons.ads_click,
    'Pulsación larga',
    'Menú de acciones: en una pieza del despiece, un proyecto, una vista, un ejemplo o una búsqueda reciente.',
  ),
  (
    Icons.delete_sweep_outlined,
    'Deslizar un elemento de la lista',
    'Proyectos: hacia la izquierda para borrar (con deshacer) y hacia la derecha para duplicar. Recientes: borrar.',
  ),
  (Icons.refresh, 'Tirar hacia abajo', 'Recargar la lista de proyectos.'),
];

/// Hoja con la ayuda de gestos.
Future<void> showGestureHelp(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (c) => DraggableScrollableSheet(
    expand: false,
    initialChildSize: 0.7,
    maxChildSize: 0.95,
    builder: (c, sc) => ListView(
      controller: sc,
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Text('Gestos de la pantalla táctil', style: Theme.of(c).textTheme.titleLarge),
        ),
        for (final (icon, title, text) in touchGestures)
          ListTile(leading: Icon(icon, size: 30), title: Text(title), subtitle: Text(text)),
      ],
    ),
  ),
);

/// Vista ampliable para dibujos (isométrica, planos): pellizco y arrastre, doble
/// toque para ampliar en el punto o volver a encajar, giro con dos dedos
/// ([onRotate], en grados), deslizamiento rápido sin ampliar ([onSwipe]: -1
/// anterior, +1 siguiente) y pulsación larga ([onLongPress]).
class ZoomPanView extends StatefulWidget {
  final Widget child;
  final double maxScale;
  final ValueChanged<double>? onRotate;
  final ValueChanged<int>? onSwipe;
  final VoidCallback? onLongPress;
  final TransformationController? controller;
  const ZoomPanView({
    super.key,
    required this.child,
    this.maxScale = 8,
    this.onRotate,
    this.onSwipe,
    this.onLongPress,
    this.controller,
  });

  @override
  State<ZoomPanView> createState() => ZoomPanViewState();
}

class ZoomPanViewState extends State<ZoomPanView> with SingleTickerProviderStateMixin {
  late final TransformationController _tc = widget.controller ?? TransformationController();
  late final AnimationController _anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 220))
    ..addListener(() {
      final a = _tween;
      if (a != null) _tc.value = a.evaluate(CurvedAnimation(parent: _anim, curve: Curves.easeOut));
    });
  Matrix4Tween? _tween;
  Offset _tapAt = Offset.zero;
  double _lastRotation = 0;
  int _pointers = 0;

  double get scale => _tc.value.getMaxScaleOnAxis();
  bool get zoomed => scale > 1.02;

  @override
  void dispose() {
    _anim.dispose();
    if (widget.controller == null) _tc.dispose();
    super.dispose();
  }

  void _animateTo(Matrix4 m) {
    _tween = Matrix4Tween(begin: _tc.value.clone(), end: m);
    _anim.forward(from: 0);
  }

  /// Vuelve a encajar el dibujo entero.
  void fit() => _animateTo(Matrix4.identity());

  /// Amplía x2,5 centrando el punto tocado (o vuelve a encajar si ya estaba ampliado).
  void _doubleTap() {
    if (zoomed) return fit();
    const s = 2.5;
    final p = _tapAt;
    _animateTo(
      Matrix4.identity()
        ..translateByDouble(-p.dx * (s - 1), -p.dy * (s - 1), 0, 1)
        ..scaleByDouble(s, s, 1, 1),
    );
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onDoubleTapDown: (d) => _tapAt = d.localPosition,
      onDoubleTap: _doubleTap,
      onLongPress: widget.onLongPress == null
          ? null
          : () {
              HapticFeedback.mediumImpact();
              widget.onLongPress!();
            },
      child: InteractiveViewer(
        transformationController: _tc,
        maxScale: widget.maxScale,
        onInteractionStart: (d) {
          _anim.stop();
          _lastRotation = 0;
          _pointers = d.pointerCount;
        },
        onInteractionUpdate: (d) {
          _pointers = d.pointerCount > _pointers ? d.pointerCount : _pointers;
          final cb = widget.onRotate;
          if (cb != null && d.pointerCount >= 2) {
            final r = d.rotation - _lastRotation;
            _lastRotation = d.rotation;
            if (r.abs() > 0.0005) cb(r * 180 / 3.141592653589793);
          }
        },
        onInteractionEnd: (d) {
          final cb = widget.onSwipe;
          final v = d.velocity.pixelsPerSecond;
          if (cb != null && !zoomed && _pointers <= 1 && v.dx.abs() > 700 && v.dx.abs() > v.dy.abs() * 1.5) {
            HapticFeedback.selectionClick();
            cb(v.dx < 0 ? 1 : -1);
          }
          _pointers = 0;
        },
        child: widget.child,
      ),
    );
  }
}

/// Franjas en los bordes izquierdo y derecho que, al deslizar, pasan a la pestaña
/// anterior o siguiente. Sirven en las pestañas de dibujo, donde el arrastre
/// mueve el dibujo y no la pestaña.
class EdgeSwipe extends StatelessWidget {
  final Widget child;
  final ValueChanged<int> onSwipe;
  final double width;

  /// Sin franjas cuando es false (el árbol no cambia, así no se pierde el estado del hijo).
  final bool enabled;
  const EdgeSwipe({super.key, required this.child, required this.onSwipe, this.width = 22, this.enabled = true});

  Widget _strip(BuildContext context, bool left) {
    final cs = Theme.of(context).colorScheme;
    return Positioned(
      left: left ? 0 : null,
      right: left ? null : 0,
      top: 0,
      bottom: 0,
      width: width,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragEnd: (d) {
          final v = d.primaryVelocity ?? 0;
          if (left && v > 250) {
            HapticFeedback.selectionClick();
            onSwipe(-1);
          } else if (!left && v < -250) {
            HapticFeedback.selectionClick();
            onSwipe(1);
          }
        },
        child: Center(
          child: Container(
            width: 4,
            height: 48,
            decoration: BoxDecoration(
              color: cs.outlineVariant.withValues(alpha: 0.7),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(child: child),
        if (enabled) ...[_strip(context, true), _strip(context, false)],
      ],
    );
  }
}
