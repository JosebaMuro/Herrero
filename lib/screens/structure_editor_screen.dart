import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/designer.dart';
import '../engine/drawing.dart';
import '../engine/model.dart';
import '../engine/parser.dart';
import '../engine/profiles.dart';
import '../ui/touch.dart';
import 'project_screen.dart';

String _n(double v, [int d = 2]) => v.toStringAsFixed(d).replaceAll('.', ',');
double? _p(String t) => double.tryParse(t.trim().replaceAll(',', '.'));

/// Punto del dibujo en metros: u = ancho, v = altura, w = fondo.
class P3 {
  final double u, v, w;
  const P3(this.u, this.v, this.w);
  P3 operator +(P3 o) => P3(u + o.u, v + o.v, w + o.w);
  P3 operator -(P3 o) => P3(u - o.u, v - o.v, w - o.w);
  P3 operator *(double k) => P3(u * k, v * k, w * k);
  double dot(P3 o) => u * o.u + v * o.v + w * o.w;
  double get length => math.sqrt(dot(this));
  double at(int axis) => axis == 0 ? u : (axis == 1 ? v : w);
  P3 withAxis(int axis, double x) => axis == 0 ? P3(x, v, w) : (axis == 1 ? P3(u, x, w) : P3(u, v, x));
  static P3 of(DrawNode n) => P3(n.u, n.v, n.w);
  @override
  bool operator ==(Object other) => other is P3 && other.u == u && other.v == v && other.w == w;
  @override
  int get hashCode => Object.hash(u, v, w);
}

/// Herramientas del editor.
enum EditTool { select, bar, support, erase, orbit }

extension on EditTool {
  (IconData, String) get look => switch (this) {
        EditTool.select => (Icons.pan_tool_alt_outlined, 'Mover / elegir'),
        EditTool.bar => (Icons.timeline, 'Barra'),
        EditTool.support => (Icons.change_history, 'Apoyo'),
        EditTool.erase => (Icons.delete_outline, 'Borrar'),
        EditTool.orbit => (Icons.threed_rotation, 'Girar la vista 3D'),
      };
}

/// A qué se ajustó el último punto (se marca en el dibujo con un símbolo).
enum SnapKind { grid, node, mid, onBar }

/// Vistas del editor: alzado (ancho-altura), planta (ancho-fondo), lateral
/// (fondo-altura) y 3D (axonométrica que se gira con el ratón o el dedo).
enum EditView { front, plan, side, iso }

extension EditViewLook on EditView {
  String get label => switch (this) {
        EditView.front => 'Alzado',
        EditView.plan => 'Planta',
        EditView.side => 'Lateral',
        EditView.iso => '3D',
      };
}

/// Nombre del plano de trabajo según su eje fijo.
String planeName(int axis) => switch (axis) {
      0 => 'Lateral (ancho fijo)',
      1 => 'Planta (altura fija)',
      _ => 'Alzado (fondo fijo)',
    };

String axisName(int axis) => switch (axis) {
      0 => 'ancho',
      1 => 'altura',
      _ => 'fondo',
    };

/// Color de cada función de barra (también en la leyenda).
Color roleColor(MemberRole r) => switch (r) {
      MemberRole.column || MemberRole.post || MemberRole.gablePost => const Color(0xFF1565C0),
      MemberRole.beam || MemberRole.joist => const Color(0xFF2E7D32),
      MemberRole.rafter || MemberRole.chordTop => const Color(0xFFC62828),
      MemberRole.purlin => const Color(0xFF00838F),
      MemberRole.chordBottom => const Color(0xFFAD1457),
      MemberRole.diagonal || MemberRole.strut || MemberRole.brace || MemberRole.tie => const Color(0xFFEF6C00),
      MemberRole.handrail || MemberRole.rail || MemberRole.baluster => const Color(0xFF6A1B9A),
      _ => const Color(0xFF455A64),
    };

/// Editor gráfico de la estructura en 3D: se dibujan barras y nudos con cotas
/// reales en metros, en alzado, planta, lateral o en la vista 3D sobre un
/// plano de trabajo, y la app calcula el resto (perfiles, despiece,
/// soldaduras, planos, presupuesto, render y foto IA).
///
/// Ratón: arrastrar para dibujar o mover, rueda para ampliar, botón derecho
/// para desplazar (sin arrastrar abre el menú contextual) y botón central para
/// girar la vista 3D; atajos de una tecla para herramientas y medidas escritas.
/// Táctil: un dedo dibuja o mueve con lupa (o gira la vista 3D en vacío),
/// mantener pulsado abre el menú contextual, dos dedos desplazan y amplían.
class StructureEditorScreen extends StatefulWidget {
  /// Ficha de partida (tipología, cargas, cubierta, acabado…). Null = nueva.
  final StructureSpec? spec;

  /// Dibujo de partida. Null = plantilla de pórtico a dos aguas.
  final StructureDrawing? drawing;

  /// true: al calcular devuelve la ficha con el dibujo (Navigator.pop) en vez
  /// de abrir una ficha nueva. Se usa al editar desde la ficha del proyecto.
  final bool returnSpec;

  const StructureEditorScreen({super.key, this.spec, this.drawing, this.returnSpec = false});

  @override
  State<StructureEditorScreen> createState() => StructureEditorScreenState();
}

class StructureEditorScreenState extends State<StructureEditorScreen> {
  late StructureDrawing dr = widget.drawing?.copy() ?? StructureDrawing.gable(span: 10, eave: 4.5, frames: 4, spacing: 5);
  late StructureType type = widget.spec?.type ?? StructureType.nave;
  late String roofing = widget.spec?.roofing ?? 'chapa grecada';
  EditTool tool = EditTool.bar;
  double grid = 0.25; // paso de la rejilla (m)
  bool snapOrtho = true;

  // vista y plano de trabajo
  late EditView view = dr.is3d ? EditView.iso : EditView.front;
  double _yaw = -32, _pitch = 24; // grados (vista 3D)
  final List<double> _plane = [0, 0, 0]; // valor fijo del plano por eje (u, v, w)
  int _isoAxis = 2; // eje fijo del plano de trabajo en la vista 3D

  final _undo = <StructureDrawing>[];
  final _redo = <StructureDrawing>[];

  // selección
  DrawBar? _bar;
  int? _node;

  // selección múltiple (Mayús/Ctrl + clic, rectángulo o el botón de varios)
  final Set<DrawBar> _mBars = {};
  final Set<int> _mNodes = {};
  bool multi = false;

  /// Portapapeles del editor (se conserva entre dibujos mientras la app está abierta).
  static StructureDrawing? clipboard;

  // pegar: la copia sigue al ratón o al dedo hasta que se toca dónde va
  bool _pasting = false;
  P3? _pasteAt; // posición (m) del nudo de referencia de la copia
  bool _pasteDrag = false;

  // rectángulo de selección (pantalla)
  Offset? _rectA, _rectB;
  PointerDeviceKind? _downKind;

  // duplicar: desplazamiento de cada copia (null = el ancho de lo elegido),
  // número de copias y si se unen con la anterior (correas / vigas de atado)
  double? _dupU;
  double _dupV = 0;
  double _dupW = 0;
  int _dupN = 1;
  bool _dupJoin = false;

  // vista: píxeles por metro y origen (posición en pantalla del punto 0,0,0)
  double _scale = 40;
  Offset _origin = Offset.zero;
  Size _size = Size.zero;
  bool _fitted = false;

  // gestos
  P3? _dragStart; // en metros (ya ajustado)
  P3? _dragNow;
  int? _movingNode;
  bool _panning = false;
  bool _orbiting = false;
  double _startScale = 1;
  Offset _startFocal = Offset.zero;
  Offset _startOrigin = Offset.zero;
  int _pointers = 0;
  Offset? _down; // donde se apoyó el dedo o el ratón (antes del umbral de arrastre)
  P3? _tapStart; // primer punto de una barra «toque a toque»
  Offset? _mousePan;
  Offset? _mouseOrbit;
  Offset? _hover;

  /// Barras encadenadas: al tocar el final de una barra empieza la siguiente
  /// desde ahí (como una polilínea). Se termina tocando otra vez el último
  /// punto, con Intro, Esc o «Terminar».
  bool chain = true;

  /// Último ajuste del imán (nudo, punto medio, sobre barra o rejilla).
  SnapKind lastSnap = SnapKind.grid;

  // lupa táctil: dónde está el dedo mientras dibuja, mueve o pega
  Offset? _loupe;

  // mover varios: posiciones de partida, punto agarrado y nudo agarrado
  Map<int, P3>? _moveOrig;
  P3? _moveGrab;
  int? _moveGrabNode;

  // clic derecho sin arrastrar = menú contextual
  Offset? _rightDown;
  bool _rightMoved = false;

  // doble toque (encajar la vista o abrir las propiedades)
  DateTime? _lastTapAt;
  Offset? _lastTapPos;

  // medida escrita de la barra en curso (longitud, longitud<ángulo o Δ;Δ)
  final _measure = TextEditingController();
  final _measureFocus = FocusNode();
  final _canvasFocus = FocusNode();
  P3? _lastDir; // dirección de la última barra (para una medida sin ángulo)

  /// Panel de propiedades plegado en pantallas estrechas (móvil en vertical).
  bool panelOpen = false;

  @override
  void dispose() {
    _measure.dispose();
    _measureFocus.dispose();
    _canvasFocus.dispose();
    super.dispose();
  }

  StructureDrawing get drawing => dr;

  // -------------------------------------------------------------------------
  // Cámara y coordenadas
  // -------------------------------------------------------------------------

  /// Eje que el plano de trabajo deja fijo (0 = ancho, 1 = altura, 2 = fondo).
  int get workAxis => switch (view) {
        EditView.front => 2,
        EditView.plan => 1,
        EditView.side => 0,
        EditView.iso => _isoAxis,
      };

  double get planeValue => _plane[workAxis];

  (double, double) get _angles => switch (view) {
        EditView.front => (0.0, 0.0),
        EditView.plan => (0.0, 90.0),
        EditView.side => (-90.0, 0.0),
        EditView.iso => (_yaw, _pitch),
      };

  /// Ejes de la pantalla (derecha, arriba) y dirección de la mirada, en metros del dibujo.
  ({P3 right, P3 up, P3 fwd}) get camera {
    final (yd, pd) = _angles;
    final y = yd * math.pi / 180, p = pd * math.pi / 180;
    double c(double x) => x.abs() < 1e-12 ? 0 : x;
    final right = P3(c(math.cos(y)), 0, c(-math.sin(y)));
    final fh = P3(c(math.sin(y)), 0, c(math.cos(y)));
    final up = P3(0, c(math.cos(p)), 0) + fh * c(math.sin(p));
    final fwd = fh * c(math.cos(p)) - P3(0, c(math.sin(p)), 0);
    return (right: right, up: up, fwd: fwd);
  }

  Offset project(P3 p, [({P3 right, P3 up, P3 fwd})? cam]) {
    final k = cam ?? camera;
    return Offset(_origin.dx + p.dot(k.right) * _scale, _origin.dy - p.dot(k.up) * _scale);
  }

  /// Posición en pantalla de un punto del dibujo (fondo [w] = 0 por defecto).
  Offset toScreen(double u, double v, [double w = 0]) => project(P3(u, v, w));

  /// Punto del plano de trabajo bajo [s] (o del plano de eje [axis] y valor [value]).
  P3 toWorld(Offset s, {int? axis, double? value}) {
    final k = camera;
    final sx = (s.dx - _origin.dx) / _scale, sy = (_origin.dy - s.dy) / _scale;
    final p0 = k.right * sx + k.up * sy;
    final ax = axis ?? workAxis;
    final val = value ?? _plane[ax];
    final f = k.fwd.at(ax);
    final t = f.abs() < 0.05 ? 0.0 : (val - p0.at(ax)) / f;
    return (p0 + k.fwd * t).withAxis(ax, val);
  }

  double get _hitPx => touchActive(context) ? 22 : 12;

  /// En alzado, planta y lateral solo se editan los nudos del plano de
  /// trabajo; el resto se ve atenuado. En 3D se edita todo.
  bool inPlane(DrawNode n) => view == EditView.iso || (n.at(workAxis) - planeValue).abs() < 1e-3;
  bool barInPlane(DrawBar b) => inPlane(dr.nodes[b.a]) && inPlane(dr.nodes[b.b]);

  P3 get _center {
    if (dr.nodes.isEmpty) return const P3(5, 2.5, 0);
    return P3((dr.uMin + dr.uMax) / 2, (math.min(0.0, dr.vMin) + dr.vMax) / 2, (dr.wMin + dr.wMax) / 2);
  }

  void _fit() {
    if (_size.isEmpty) return;
    final k = camera;
    final pts = dr.nodes.isEmpty ? const [P3(0, 0, 0), P3(10, 5, 0)] : [for (final n in dr.nodes) P3.of(n), P3(dr.uMin, 0, dr.wMin)];
    var x0 = double.infinity, x1 = -double.infinity, y0 = double.infinity, y1 = -double.infinity;
    for (final p in pts) {
      final x = p.dot(k.right), y = p.dot(k.up);
      x0 = math.min(x0, x);
      x1 = math.max(x1, x);
      y0 = math.min(y0, y);
      y1 = math.max(y1, y);
    }
    final w = math.max(1.0, x1 - x0), h = math.max(1.0, y1 - y0);
    // margen para la barra de herramientas (izquierda) y las tarjetas de arriba
    _scale = math.min((_size.width - 170) / w, (_size.height - 150) / h).clamp(4.0, 600.0);
    final cx = (x0 + x1) / 2, cy = (y0 + y1) / 2;
    _origin = Offset(_size.width / 2 + 30 - cx * _scale, _size.height / 2 + 10 + cy * _scale);
  }

  /// Cambia de vista. Al pasar a alzado, planta o lateral, el plano de
  /// trabajo va al de lo elegido (si hay algo elegido).
  void setView(EditView v) {
    setState(() {
      if (v != EditView.iso) {
        final ax = switch (v) { EditView.front => 2, EditView.plan => 1, _ => 0 };
        final n = _node ?? (_bar?.a) ?? (selectedNodes.isNotEmpty ? selectedNodes.first : (selectedBars.isNotEmpty ? selectedBars.first.a : null));
        if (n != null && n < dr.nodes.length) _plane[ax] = dr.nodes[n].at(ax);
      }
      if (v == EditView.iso && view != EditView.iso) _isoAxis = workAxis;
      view = v;
      _tapStart = null;
      _fit();
    });
  }

  /// Gira la vista 3D (pasa a 3D si estaba en alzado, planta o lateral)
  /// manteniendo la estructura en su sitio de la pantalla.
  void orbitBy(Offset d) {
    setState(() {
      final c = _center;
      final before = project(c);
      if (view != EditView.iso) {
        final (y, p) = _angles;
        _isoAxis = workAxis;
        _yaw = y;
        _pitch = p;
        view = EditView.iso;
      }
      _yaw = (_yaw + d.dx * 0.45) % 360;
      if (_yaw > 180) _yaw -= 360;
      _pitch = (_pitch + d.dy * 0.45).clamp(-15.0, 90.0);
      _origin += before - project(c);
    });
  }

  /// Valores distintos de la coordenada [axis] en los nudos (para saltar de plano).
  List<double> _levels(int axis) {
    final out = <double>[];
    for (final n in dr.nodes) {
      final x = n.at(axis);
      if (!out.any((y) => (y - x).abs() < 1e-3)) out.add(x);
    }
    return out..sort();
  }

  void _stepPlane(int dir) {
    final ax = workAxis;
    final lv = _levels(ax);
    final cur = _plane[ax];
    double? next;
    if (dir > 0) {
      for (final x in lv) {
        if (x > cur + 1e-3) {
          next = x;
          break;
        }
      }
    } else {
      for (final x in lv.reversed) {
        if (x < cur - 1e-3) {
          next = x;
          break;
        }
      }
    }
    final step = ax == 2 && dr.frames > 1 ? dr.spacing : 1.0;
    setState(() {
      _plane[ax] = next ?? (cur + dir * step);
      _tapStart = null;
    });
  }

  Future<void> _askPlane() async {
    final ax = workAxis;
    final c = TextEditingController(text: _n(_plane[ax], 3));
    final v = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Plano de trabajo: ${axisName(ax)}'),
        content: TextField(
          controller: c,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
          decoration: InputDecoration(labelText: '${axisName(ax)[0].toUpperCase()}${axisName(ax).substring(1)} del plano', suffixText: 'm'),
          onSubmitted: (t) => Navigator.pop(ctx, _p(t)),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, _p(c.text)), child: const Text('Aceptar')),
        ],
      ),
    );
    if (v != null) setState(() => _plane[ax] = v);
  }

  /// Ajusta un punto: a un nudo cercano (en pantalla), al punto medio de una
  /// barra, a un punto de una barra (a distancias de la rejilla desde su
  /// extremo), a la rejilla del plano y (opcional) en ortogonal desde [from].
  /// Deja en [lastSnap] a qué se ajustó.
  P3 snap(P3 world, {P3? from, int? except, Set<int>? exceptNodes}) {
    final k = camera;
    final s = project(world, k);
    bool skip(int i) => i == except || (exceptNodes?.contains(i) ?? false);
    var best = -1;
    var bd = _hitPx;
    for (var i = 0; i < dr.nodes.length; i++) {
      if (skip(i) || !inPlane(dr.nodes[i])) continue;
      final d = (project(P3.of(dr.nodes[i]), k) - s).distance;
      if (d <= bd) {
        bd = d;
        best = i;
      }
    }
    if (best >= 0) {
      lastSnap = SnapKind.node;
      return P3.of(dr.nodes[best]);
    }
    // punto medio o un punto sobre una barra
    P3? mid;
    var bdMid = _hitPx;
    DrawBar? on;
    var bt = 0.0;
    var bdOn = _hitPx * 0.8;
    for (final b in dr.bars) {
      if (skip(b.a) || skip(b.b) || !barInPlane(b)) continue;
      final a = project(P3.of(dr.nodes[b.a]), k), c = project(P3.of(dr.nodes[b.b]), k);
      final ab = c - a;
      final l2 = ab.distanceSquared;
      if (l2 < 900) continue; // barras muy cortas en pantalla: solo sus nudos
      final dm = ((a + c) / 2 - s).distance;
      if (dm <= bdMid) {
        bdMid = dm;
        mid = (P3.of(dr.nodes[b.a]) + P3.of(dr.nodes[b.b])) * 0.5;
      }
      final t = (((s - a).dx * ab.dx + (s - a).dy * ab.dy) / l2).clamp(0.0, 1.0);
      final d = (a + ab * t - s).distance;
      if (d <= bdOn) {
        bdOn = d;
        on = b;
        bt = t;
      }
    }
    if (mid != null) {
      lastSnap = SnapKind.mid;
      return mid;
    }
    if (on != null) {
      final pa = P3.of(dr.nodes[on.a]), pb = P3.of(dr.nodes[on.b]);
      final l = (pb - pa).length;
      var dist = bt * l;
      if (l > 2 * grid) dist = ((dist / grid).roundToDouble() * grid).clamp(grid, l - grid);
      if (dist > 0.005 && dist < l - 0.005) {
        lastSnap = SnapKind.onBar;
        return pa + (pb - pa) * (dist / l);
      }
    }
    lastSnap = SnapKind.grid;
    final ax = workAxis;
    double g(double x) => (x / grid).roundToDouble() * grid;
    var p = P3(ax == 0 ? world.u : g(world.u), ax == 1 ? world.v : g(world.v), ax == 2 ? world.w : g(world.w));
    if (from != null && snapOrtho && (from.at(ax) - p.at(ax)).abs() < 1e-6) {
      final axes = [for (var i = 0; i < 3; i++) if (i != ax) i];
      final d0 = (p.at(axes[0]) - from.at(axes[0])).abs(), d1 = (p.at(axes[1]) - from.at(axes[1])).abs();
      final ang = math.atan2(d1, d0) * 180 / math.pi;
      if (ang < 5) p = p.withAxis(axes[1], from.at(axes[1]));
      if (ang > 85) p = p.withAxis(axes[0], from.at(axes[0]));
    }
    return p;
  }

  /// Ejes del plano de trabajo: (horizontal, vertical) tal como se ven en
  /// alzado (ancho, altura), planta (ancho, fondo) y lateral (fondo, altura).
  (int, int) get planeAxes => switch (workAxis) {
        2 => (0, 1),
        1 => (0, 2),
        _ => (2, 1),
      };

  /// Final de una barra que empieza en [start] según la medida escrita:
  /// «3,5» (longitud hacia el puntero o en la dirección de la última barra),
  /// «3,5<90» (longitud y ángulo en grados desde la horizontal del plano) o
  /// «2;1,5» (desplazamiento horizontal y vertical en el plano). Null si no
  /// se entiende.
  P3? measuredEnd(P3 start, String text, {P3? toward}) {
    final t = text.trim().replaceAll(' ', '').replaceAll('@', '').replaceAll('º', '').replaceAll('°', '');
    if (t.isEmpty) return null;
    final (h, vv) = planeAxes;
    P3 along(int axis, double x) => const P3(0, 0, 0).withAxis(axis, x);
    if (t.contains(';')) {
      final parts = t.split(';');
      if (parts.length != 2) return null;
      final dx = _p(parts[0]), dy = _p(parts[1]);
      if (dx == null || dy == null) return null;
      return start + along(h, dx) + along(vv, dy);
    }
    if (t.contains('<')) {
      final parts = t.split('<');
      if (parts.length != 2) return null;
      final l = _p(parts[0]), a = _p(parts[1]);
      if (l == null || a == null || l <= 0) return null;
      final r = a * math.pi / 180;
      double c(double x) => x.abs() < 1e-12 ? 0 : x;
      return start + along(h, c(l * math.cos(r))) + along(vv, c(l * math.sin(r)));
    }
    final l = _p(t);
    if (l == null || l <= 0) return null;
    var dir = toward != null && (toward - start).length > 1e-6 ? (toward - start) : (_lastDir ?? along(h, 1));
    dir = dir * (1 / dir.length);
    return start + dir * l;
  }

  /// Aplica la medida escrita a la barra en curso.
  bool applyMeasure([String? text]) {
    final a = _tapStart;
    if (a == null) return false;
    final toward = _hover != null ? snap(toWorld(_hover!), from: a) : null;
    final b = measuredEnd(a, text ?? _measure.text, toward: toward);
    if (b == null || (b - a).length < 0.01) {
      _say('Escribe la longitud (3,5), longitud<ángulo (3,5<90) o horizontal;vertical (2;1,5).');
      return false;
    }
    _measure.clear();
    _finishBar(a, b);
    if (_tapStart != null) _measureFocus.requestFocus();
    return true;
  }

  /// Termina la barra de [a] a [b] y, si se encadenan, empieza la siguiente.
  void _finishBar(P3 a, P3 b) {
    addBar(a, b);
    _lastDir = b - a;
    setState(() => _tapStart = chain ? b : null);
  }

  /// Termina de encadenar barras.
  void endChain() {
    if (_tapStart == null) return;
    setState(() {
      _tapStart = null;
      _measure.clear();
    });
    _canvasFocus.requestFocus();
  }

  /// true mientras se ve la lupa táctil (dibujando, moviendo o pegando con el dedo).
  bool get showingLoupe => _loupe != null;

  /// Primer punto de la barra en curso (null si no hay ninguna empezada).
  P3? get barStart => _tapStart;

  /// Nudos que se mueven con la selección (los sueltos y los extremos de las barras).
  Set<int> get _selNodeSet => {...selectedNodes, for (final b in selectedBars) ...[b.a, b.b]};

  List<Offset> _screenNodes() {
    final k = camera;
    return [for (final n in dr.nodes) project(P3.of(n), k)];
  }

  int? _nodeAtScreen(Offset s) {
    final ps = _screenNodes();
    int? best;
    var bd = _hitPx;
    for (var i = 0; i < ps.length; i++) {
      if (!inPlane(dr.nodes[i])) continue;
      final d = (ps[i] - s).distance;
      if (d <= bd) {
        bd = d;
        best = i;
      }
    }
    return best;
  }

  DrawBar? _barAtScreen(Offset s) {
    final ps = _screenNodes();
    DrawBar? best;
    var bd = _hitPx;
    for (final b in dr.bars) {
      if (!barInPlane(b)) continue;
      final a = ps[b.a], c = ps[b.b];
      final ab = c - a;
      final l2 = ab.distanceSquared;
      if (l2 < 1) continue;
      final t = (((s - a).dx * ab.dx + (s - a).dy * ab.dy) / l2).clamp(0.0, 1.0);
      final d = (a + ab * t - s).distance;
      if (d <= bd) {
        bd = d;
        best = b;
      }
    }
    return best;
  }

  // -------------------------------------------------------------------------
  // Edición con deshacer
  // -------------------------------------------------------------------------

  void edit(void Function() f) {
    _undo.add(dr.copy());
    if (_undo.length > 100) _undo.removeAt(0);
    _redo.clear();
    setState(f);
  }

  void undo() {
    if (_undo.isEmpty) return;
    _redo.add(dr.copy());
    setState(() {
      dr = _undo.removeLast();
      _clearSel();
    });
  }

  void redo() {
    if (_redo.isEmpty) return;
    _undo.add(dr.copy());
    setState(() {
      dr = _redo.removeLast();
      _clearSel();
    });
  }

  /// Añade una barra entre dos puntos del dibujo (metros).
  void addBar(P3 a, P3 b) {
    if ((a - b).length < 0.01) return;
    edit(() {
      final bar = dr.addBar(a.u, a.v, b.u, b.v, w1: a.w, w2: b.w, tol: 0.005);
      _clearSel();
      _bar = bar;
    });
  }

  /// Convierte el pórtico repetido en la estructura 3D completa.
  void convertTo3d() {
    if (dr.is3d || dr.frames <= 1) return;
    edit(() {
      dr.expandTo3d();
      _clearSel();
    });
    setView(EditView.iso);
  }

  // -------------------------------------------------------------------------
  // Selección, copiar, pegar y duplicar
  // -------------------------------------------------------------------------

  bool get _isMulti => _mBars.isNotEmpty || _mNodes.isNotEmpty;

  /// Barras elegidas (una o varias).
  List<DrawBar> get selectedBars => _isMulti ? [for (final b in dr.bars) if (_mBars.contains(b)) b] : [?_bar];

  /// Nudos elegidos sueltos (los extremos de las barras elegidas van con ellas).
  List<int> get selectedNodes => _isMulti
      ? (_mNodes.where((n) => n < dr.nodes.length).toList()..sort())
      : [if (_node != null && _node! < dr.nodes.length) _node!];

  bool get hasSelection => selectedBars.isNotEmpty || selectedNodes.isNotEmpty;

  void _clearSel() {
    _bar = null;
    _node = null;
    _mBars.clear();
    _mNodes.clear();
  }

  /// Elige [bs] y [ns]; una sola barra o un solo nudo se muestran en su ficha.
  void _setSel(Iterable<DrawBar> bs, Iterable<int> ns) {
    final bars = bs.toSet();
    final ends = {for (final b in bars) ...[b.a, b.b]};
    final loose = ns.where((n) => !ends.contains(n)).toSet();
    _clearSel();
    if (bars.length == 1 && loose.isEmpty) {
      _bar = bars.single;
    } else if (bars.isEmpty && loose.length == 1) {
      _node = loose.single;
    } else {
      _mBars.addAll(bars);
      _mNodes.addAll(loose);
    }
  }

  /// Añade o quita una barra o un nudo de la selección.
  void _toggle({DrawBar? bar, int? node}) {
    final bs = selectedBars.toSet(), ns = selectedNodes.toSet();
    if (bar != null && !bs.remove(bar)) bs.add(bar);
    if (node != null && !ns.remove(node)) ns.add(node);
    _setSel(bs, ns);
  }

  void selectAll() => setState(() => _setSel(
        [for (final b in dr.bars) if (barInPlane(b)) b],
        [for (var i = 0; i < dr.nodes.length; i++) if (inPlane(dr.nodes[i])) i],
      ));

  void _say(String t) {
    final m = ScaffoldMessenger.maybeOf(context);
    m?.hideCurrentSnackBar();
    m?.showSnackBar(SnackBar(content: Text(t), duration: const Duration(seconds: 2)));
  }

  String _count(StructureDrawing f) {
    final loose = f.nodes.length - {for (final b in f.bars) ...[b.a, b.b]}.length;
    return [
      if (f.bars.isNotEmpty) '${f.bars.length} barra${f.bars.length == 1 ? '' : 's'}',
      if (loose > 0) '$loose nudo${loose == 1 ? '' : 's'}',
    ].join(' y ');
  }

  /// Copia lo elegido al portapapeles del editor.
  void copySelection() {
    if (!hasSelection) {
      _say('Elige primero qué copiar (herramienta Mover / elegir).');
      return;
    }
    final f = dr.extract(selBars: selectedBars, selNodes: selectedNodes);
    setState(() => clipboard = f);
    _say('Copiado: ${_count(f)}. Ctrl+V o «Pegar» para colocar la copia.');
  }

  void cutSelection() {
    if (!hasSelection) return;
    copySelection();
    _deleteSelected();
  }

  /// Desplazamiento por defecto de una copia: el ancho de lo copiado (para
  /// poner la copia al lado) o 1 m si no tiene ancho (un pilar).
  double _autoShift(StructureDrawing f) {
    final w = f.nodes.isEmpty ? 0.0 : f.uMax - f.uMin;
    return w > 0.05 ? w : 1.0;
  }

  /// Empieza a pegar: la copia sigue al ratón o al dedo y se coloca al tocar
  /// (sobre el plano de trabajo).
  void startPaste() {
    final c = clipboard;
    if (c == null || c.nodes.isEmpty) {
      _say('No hay nada copiado.');
      return;
    }
    final a = c.nodes[c.anchorNode];
    setState(() {
      _pasting = true;
      _tapStart = null;
      var p = P3(a.u + (_dupU ?? (_dupW != 0 ? 0.0 : _autoShift(c))), a.v + _dupV, a.w + _dupW);
      if (view != EditView.iso) p = p.withAxis(workAxis, planeValue);
      _pasteAt = _hover != null ? snap(toWorld(_hover!)) : p;
    });
  }

  void cancelPaste() => setState(() {
        _pasting = false;
        _pasteAt = null;
        _pasteDrag = false;
      });

  /// Pega el portapapeles con su nudo de referencia en [at] (metros).
  void pasteAt(P3 at) {
    final c = clipboard;
    if (c == null || c.nodes.isEmpty) return;
    final a = c.nodes[c.anchorNode];
    _pasting = false;
    _pasteAt = null;
    _pasteDrag = false;
    edit(() {
      final r = dr.paste(c, at.u - a.u, at.v - a.v, dw: at.w - a.w);
      _setSel(r.bars, r.nodes);
    });
  }

  /// Duplica lo elegido [_dupN] veces con el desplazamiento indicado; queda
  /// elegida la última copia para seguir la serie (Ctrl+D otra vez).
  void duplicateSelection() {
    if (!hasSelection) {
      _say('Elige primero qué duplicar.');
      return;
    }
    final f = dr.extract(selBars: selectedBars, selNodes: selectedNodes);
    final du = _dupU ?? (_dupW != 0 ? 0.0 : _autoShift(f));
    final bs = selectedBars, ns = selectedNodes;
    edit(() {
      final r = dr.duplicate(selBars: bs, selNodes: ns, du: du, dv: _dupV, dw: _dupW, copies: _dupN, join: _dupJoin);
      _setSel(r.bars, r.nodes);
    });
    clipboard = f;
  }

  /// Parte la barra elegida (o la indicada) en [parts] tramos iguales.
  void splitBar(DrawBar b, [int parts = 2]) {
    edit(() {
      final r = dr.splitBar(b, parts);
      _setSel(r.bars, const []);
    });
    _say('Barra partida en $parts tramos de ${_n(dr.barLength(b), 3)} m.');
  }

  /// Mueve lo elegido un paso de la rejilla (o 10 con Mayús) en la dirección
  /// de la pantalla [dx], [dy] (-1, 0 o 1), sobre el plano de trabajo.
  void nudge(int dx, int dy, {bool big = false}) {
    final ns = _selNodeSet;
    if (ns.isEmpty) return;
    final k = camera;
    final step = grid * (big ? 10 : 1);
    // eje del dibujo que más se parece a la derecha / arriba de la pantalla
    P3 axisLike(P3 dir) {
      var best = 0;
      for (var i = 1; i < 3; i++) {
        if (i == workAxis && view != EditView.iso) continue;
        if (dir.at(i).abs() > dir.at(best).abs() || (best == workAxis && view != EditView.iso)) best = i;
      }
      return const P3(0, 0, 0).withAxis(best, dir.at(best).sign);
    }

    final d = axisLike(k.right) * (dx * step) + axisLike(k.up) * (dy * step);
    final keepBars = selectedBars, loose = selectedNodes;
    edit(() {
      final ids = dr.moveNodes(ns, d.u, d.v, dw: d.w);
      _setSel([for (final b in keepBars) if (dr.bars.any((x) => identical(x, b))) b], [for (final n in loose) ids[n] ?? n]);
    });
  }

  /// Menú contextual del punto [local] del lienzo: con el ratón (clic
  /// derecho) sale junto al puntero en [global]; con el dedo (pulsación
  /// larga) es una hoja inferior con botones grandes.
  Future<void> contextMenu(Offset local, {Offset? global, bool mouse = false}) async {
    _tapStart = null;
    _dragStart = null;
    _dragNow = null;
    final n = _nodeAtScreen(local);
    final b = n == null ? _barAtScreen(local) : null;
    final inSel = (b != null && selectedBars.contains(b)) || (n != null && _selNodeSet.contains(n));
    final many = inSel && (selectedBars.length + selectedNodes.length) > 1;
    if (!inSel) setState(() => _setSel([?b], [?n]));
    final at = snap(toWorld(local));
    final acts = <TouchAction>[];
    String title;
    if (many) {
      title = 'Selección: ${_count(dr.extract(selBars: selectedBars, selNodes: selectedNodes))}';
      acts.addAll([
        TouchAction(Icons.copy, 'Copiar', copySelection),
        TouchAction(Icons.content_cut, 'Cortar', cutSelection),
        TouchAction(Icons.control_point_duplicate, 'Duplicar', duplicateSelection),
        TouchAction(Icons.tune, 'Propiedades', () => setState(() => panelOpen = true)),
        TouchAction(Icons.delete_outline, 'Borrar lo elegido', _deleteSelected, destructive: true),
      ]);
    } else if (b != null) {
      title = '${b.role.label} · ${_n(dr.barLength(b))} m${b.profile.isEmpty ? '' : ' · ${b.profile}'}';
      acts.addAll([
        TouchAction(Icons.tune, 'Propiedades (función, perfil, longitud)', () => setState(() => panelOpen = true)),
        TouchAction(Icons.content_cut_outlined, 'Partir por la mitad', () => splitBar(b, 2)),
        TouchAction(Icons.more_horiz, 'Partir en 3 tramos', () => splitBar(b, 3)),
        TouchAction(b.hinged ? Icons.link : Icons.link_off, b.hinged ? 'Unión rígida en los extremos' : 'Articular los extremos (solo axil)',
            () => edit(() => b.hinged = !b.hinged)),
        TouchAction(Icons.select_all, 'Elegir todas las de función «${b.role.label}»',
            () => setState(() => _setSel([for (final x in dr.bars) if (x.role == b.role && barInPlane(x)) x], const []))),
        TouchAction(Icons.copy, 'Copiar', copySelection),
        TouchAction(Icons.control_point_duplicate, 'Duplicar', duplicateSelection),
        TouchAction(Icons.delete_outline, 'Borrar barra', _deleteSelected, destructive: true),
      ]);
    } else if (n != null) {
      final nd = dr.nodes[n];
      title = 'Nudo ${n + 1} · ${_pt(P3.of(nd))} m · ${nd.support.label.toLowerCase()}';
      acts.addAll([
        TouchAction(Icons.timeline, 'Dibujar una barra desde aquí', () => setState(() {
              tool = EditTool.bar;
              _tapStart = P3.of(nd);
            })),
        for (final (sp, ic) in const [(DrawSupport.fixed, Icons.vertical_align_bottom), (DrawSupport.pinned, Icons.change_history), (DrawSupport.none, Icons.radio_button_unchecked)])
          if (sp != nd.support) TouchAction(ic, sp.label, () => edit(() => nd.support = sp)),
        TouchAction(Icons.edit_location_alt_outlined, 'Coordenadas…', () => setState(() => panelOpen = true)),
        TouchAction(Icons.copy, 'Copiar', copySelection),
        TouchAction(Icons.delete_outline, 'Borrar nudo (y sus barras)', _deleteSelected, destructive: true),
      ]);
    } else {
      title = 'Punto ${_pt(at)} m';
      acts.addAll([
        if (clipboard != null && clipboard!.nodes.isNotEmpty) TouchAction(Icons.content_paste, 'Pegar aquí', () => pasteAt(at)),
        TouchAction(Icons.timeline, 'Empezar una barra aquí', () => setState(() {
              tool = EditTool.bar;
              _tapStart = at;
            })),
        TouchAction(Icons.select_all, 'Elegir todo', selectAll),
        TouchAction(Icons.fit_screen, 'Encajar el dibujo', () => setState(_fit)),
        if (_undo.isNotEmpty) TouchAction(Icons.undo, 'Deshacer', undo),
      ]);
    }
    if (mouse && global != null) {
      final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
      final picked = await showMenu<TouchAction>(
        context: context,
        position: RelativeRect.fromRect(global & const Size(1, 1), Offset.zero & overlay.size),
        items: [
          PopupMenuItem<TouchAction>(enabled: false, height: 32, child: Text(title, style: const TextStyle(fontWeight: FontWeight.w600))),
          for (final a in acts)
            PopupMenuItem<TouchAction>(
              value: a,
              height: 40,
              child: Row(children: [
                Icon(a.icon, size: 20, color: a.destructive ? Theme.of(context).colorScheme.error : null),
                const SizedBox(width: 12),
                Flexible(child: Text(a.label, style: TextStyle(color: a.destructive ? Theme.of(context).colorScheme.error : null))),
              ]),
            ),
        ],
      );
      picked?.onTap();
    } else {
      await showTouchActions(context, title: title, actions: acts);
    }
  }

  /// Fija el desplazamiento de duplicar (para pruebas y para el panel).
  void setDuplicateShift({double? du, double dv = 0, double dw = 0, int copies = 1, bool join = false}) => setState(() {
        _dupU = du;
        _dupV = dv;
        _dupW = dw;
        _dupN = copies;
        _dupJoin = join;
      });

  // -------------------------------------------------------------------------
  // Gestos
  // -------------------------------------------------------------------------

  bool get _additive => multi || HardwareKeyboard.instance.isShiftPressed || HardwareKeyboard.instance.isControlPressed;

  void _onTap(Offset s) {
    final w = toWorld(s);
    if (_pasting) {
      pasteAt(snap(w));
      return;
    }
    // doble toque
    final now = DateTime.now();
    final dbl = _lastTapAt != null && now.difference(_lastTapAt!).inMilliseconds < 350 && (_lastTapPos! - s).distance < 24;
    _lastTapAt = dbl ? null : now;
    _lastTapPos = s;
    switch (tool) {
      case EditTool.select:
      case EditTool.orbit:
        final n = _nodeAtScreen(s);
        final b = n == null ? _barAtScreen(s) : null;
        setState(() {
          if (_additive) {
            if (n != null || b != null) _toggle(bar: b, node: n);
          } else {
            _clearSel();
            _node = n;
            _bar = b;
          }
          if (dbl && (n != null || b != null)) panelOpen = true;
          if (dbl && n == null && b == null) _fit();
        });
      case EditTool.bar:
        final p = snap(w, from: _tapStart);
        if (_tapStart == null) {
          setState(() => _tapStart = p);
        } else if ((p - _tapStart!).length < 0.01) {
          endChain(); // tocar otra vez el último punto termina
        } else {
          _finishBar(_tapStart!, p);
        }
      case EditTool.support:
        final n = _nodeAtScreen(s);
        if (n == null) return;
        edit(() {
          final nd = dr.nodes[n];
          nd.support = switch (nd.support) {
            DrawSupport.none => DrawSupport.fixed,
            DrawSupport.fixed => DrawSupport.pinned,
            DrawSupport.pinned => DrawSupport.none,
          };
          _clearSel();
          _node = n;
        });
      case EditTool.erase:
        final n = _nodeAtScreen(s);
        if (n != null) {
          edit(() {
            dr.removeNode(n);
            _clearSel();
          });
          return;
        }
        final b = _barAtScreen(s);
        if (b != null) {
          edit(() {
            dr.removeBar(b);
            _clearSel();
          });
        }
    }
  }

  bool get _touchDrag => _downKind != null && _downKind != PointerDeviceKind.mouse && _downKind != PointerDeviceKind.trackpad;

  /// Empieza a mover a la vez los nudos [ns] agarrando en [at] (pantalla).
  void _startGroupMove(Set<int> ns, Offset at, {int? grabNode}) {
    _undo.add(dr.copy());
    if (_undo.length > 100) _undo.removeAt(0);
    _redo.clear();
    _moveOrig = {for (final n in ns) n: P3.of(dr.nodes[n])};
    _moveGrabNode = grabNode;
    _moveGrab = grabNode != null ? P3.of(dr.nodes[grabNode]) : snap(toWorld(at), exceptNodes: ns);
  }

  void _updateGroupMove(Offset at) {
    final orig = _moveOrig!, grab = _moveGrab!;
    final ax = workAxis;
    final cur = toWorld(at, axis: ax, value: grab.at(ax));
    P3 d;
    if (_moveGrabNode != null) {
      final target = snap(orig[_moveGrabNode]! + (cur - grab), exceptNodes: orig.keys.toSet());
      d = target - orig[_moveGrabNode]!;
    } else {
      final raw = cur - grab;
      double g(double x) => (x / grid).roundToDouble() * grid;
      d = P3(ax == 0 ? 0 : g(raw.u), ax == 1 ? 0 : g(raw.v), ax == 2 ? 0 : g(raw.w));
      lastSnap = SnapKind.grid;
    }
    setState(() {
      for (final e in orig.entries) {
        final p = e.value + d;
        dr.nodes[e.key]
          ..u = p.u
          ..v = p.v
          ..w = p.w;
      }
    });
  }

  void _endGroupMove() {
    final orig = _moveOrig!;
    _moveOrig = null;
    _moveGrab = null;
    final first = orig.keys.first;
    final d = P3.of(dr.nodes[first]) - orig[first]!;
    for (final e in orig.entries) {
      dr.nodes[e.key]
        ..u = e.value.u
        ..v = e.value.v
        ..w = e.value.w;
    }
    if (d.length < 1e-6) {
      if (_undo.isNotEmpty) _undo.removeLast(); // no se movió: no ensucia el deshacer
      setState(() {});
      return;
    }
    final keepBars = selectedBars;
    final loose = selectedNodes;
    setState(() {
      final ids = dr.moveNodes(orig.keys, d.u, d.v, dw: d.w);
      _setSel([for (final b in keepBars) if (dr.bars.any((x) => identical(x, b))) b], [for (final n in loose) ids[n] ?? n]);
    });
  }

  void _onScaleStart(ScaleStartDetails e) {
    _startScale = _scale;
    _startFocal = e.localFocalPoint;
    _startOrigin = _origin;
    _panning = e.pointerCount >= 2 || _pointers >= 2;
    _orbiting = false;
    if (_panning) return;
    final at = _down ?? e.localFocalPoint;
    final w = toWorld(at);
    if (_touchDrag) _loupe = at;
    if (_pasting) {
      _pasteDrag = true;
      setState(() => _pasteAt = snap(w));
      return;
    }
    if (tool == EditTool.orbit) {
      _orbiting = true;
      _loupe = null;
      return;
    }
    if (tool == EditTool.bar) {
      _dragStart = snap(w, from: _tapStart);
      _dragNow = _dragStart;
    } else if (tool == EditTool.select) {
      final n = _nodeAtScreen(at);
      final b = n == null ? _barAtScreen(at) : null;
      final group = _selNodeSet;
      if (n != null && group.length > 1 && group.contains(n)) {
        _startGroupMove(group, at, grabNode: n); // mueve todo lo elegido
      } else if (b != null) {
        // arrastrar una barra la mueve (con lo demás elegido si ya lo estaba)
        if (!selectedBars.contains(b)) setState(() => _setSel([b], const []));
        _startGroupMove(_selNodeSet, at);
      } else if (n != null) {
        _undo.add(dr.copy());
        _redo.clear();
        _movingNode = n;
        setState(() {
          if (!_isMulti) {
            _node = n;
            _bar = null;
          }
        });
      } else if (_downKind == PointerDeviceKind.mouse || multi) {
        // rectángulo de selección
        _loupe = null;
        setState(() {
          _rectA = at;
          _rectB = at;
        });
      } else if (view == EditView.iso) {
        _orbiting = true; // en 3D, un dedo en vacío gira la vista
        _loupe = null;
      } else {
        _panning = true;
        _loupe = null;
      }
    } else if (view == EditView.iso && _downKind != PointerDeviceKind.mouse) {
      _orbiting = true;
      _loupe = null;
    } else {
      _panning = true;
      _loupe = null;
    }
  }

  void _onScaleUpdate(ScaleUpdateDetails e) {
    if (e.pointerCount >= 2 && !_panning) {
      // pasa a desplazar/ampliar si entra un segundo dedo
      _panning = true;
      _orbiting = false;
      _loupe = null;
      _dragStart = null;
      _dragNow = null;
      _rectA = null;
      _rectB = null;
      _pasteDrag = false;
      if (_movingNode != null) {
        _movingNode = null;
        undo();
      }
      if (_moveOrig != null) {
        for (final en in _moveOrig!.entries) {
          dr.nodes[en.key]
            ..u = en.value.u
            ..v = en.value.v
            ..w = en.value.w;
        }
        _moveOrig = null;
        if (_undo.isNotEmpty) _undo.removeLast();
      }
      _startScale = _scale;
      _startFocal = e.localFocalPoint;
      _startOrigin = _origin;
    }
    if (_orbiting) {
      orbitBy(e.focalPointDelta);
      return;
    }
    if (_panning) {
      setState(() {
        final ns = (_startScale * e.scale).clamp(2.0, 2000.0);
        // mantiene fijo el punto bajo los dedos
        final w = Offset((_startFocal.dx - _startOrigin.dx) / _startScale, (_startOrigin.dy - _startFocal.dy) / _startScale);
        _scale = ns;
        _origin = Offset(e.localFocalPoint.dx - w.dx * ns, e.localFocalPoint.dy + w.dy * ns);
      });
      return;
    }
    if (_loupe != null) _loupe = e.localFocalPoint;
    if (_pasteDrag) {
      setState(() => _pasteAt = snap(toWorld(e.localFocalPoint)));
      return;
    }
    if (_rectA != null) {
      setState(() => _rectB = e.localFocalPoint);
      return;
    }
    if (_moveOrig != null) {
      _updateGroupMove(e.localFocalPoint);
      return;
    }
    if (_dragStart != null) {
      setState(() => _dragNow = snap(toWorld(e.localFocalPoint), from: _dragStart));
    } else if (_movingNode != null) {
      final nd = dr.nodes[_movingNode!];
      final ax = workAxis;
      final p = snap(toWorld(e.localFocalPoint, axis: ax, value: nd.at(ax)), except: _movingNode);
      setState(() {
        nd
          ..u = p.u
          ..v = p.v
          ..w = p.w;
      });
    }
  }

  void _onScaleEnd(ScaleEndDetails e) {
    _orbiting = false;
    _loupe = null;
    if (_pasteDrag && _pasteAt != null) {
      pasteAt(_pasteAt!);
      _panning = false;
      return;
    }
    if (_moveOrig != null) _endGroupMove();
    if (_rectA != null && _rectB != null) {
      final r = Rect.fromPoints(_rectA!, _rectB!);
      final big = (_rectA! - _rectB!).distance > 6;
      final k = camera;
      setState(() {
        _rectA = null;
        _rectB = null;
        if (big) {
          final got = dr.where((n) => inPlane(n) && r.contains(project(P3.of(n), k)));
          if (_additive) {
            _setSel({...selectedBars, ...got.bars}, {...selectedNodes, ...got.nodes});
          } else {
            _setSel(got.bars, got.nodes);
          }
        }
      });
    }
    if (_dragStart != null && _dragNow != null) {
      final a = _dragStart!, b = _dragNow!;
      _dragStart = null;
      _dragNow = null;
      if ((project(a) - project(b)).distance > 8) {
        // arrastrando se dibuja una barra suelta; si había una cadena en
        // curso que empieza donde se arrastró, sigue desde el final
        final cont = _tapStart != null && (a - _tapStart!).length < 0.01;
        addBar(a, b);
        _lastDir = b - a;
        setState(() => _tapStart = cont && chain ? b : null);
      } else {
        setState(() {});
      }
    }
    if (_movingNode != null) {
      final n = _movingNode!;
      _movingNode = null;
      // si cae encima de otro nudo, se funden
      final nd = dr.nodes[n];
      final dup = [
        for (var i = 0; i < dr.nodes.length; i++)
          if (i != n && dr.nodes[i].dist(nd.u, nd.v, nd.w) < 0.005) i
      ];
      setState(() {
        if (dup.isNotEmpty) _merge(dup.first, n);
      });
    }
    _panning = false;
    setState(() {});
  }

  /// Funde el nudo [from] en [into].
  void _merge(int into, int from) {
    for (final b in dr.bars) {
      if (b.a == from) b.a = into;
      if (b.b == from) b.b = into;
    }
    dr.bars.removeWhere((b) => b.a == b.b);
    final seen = <String>{};
    dr.bars.removeWhere((b) => !seen.add(b.a < b.b ? '${b.a}-${b.b}' : '${b.b}-${b.a}'));
    if (dr.nodes[from].support != DrawSupport.none && dr.nodes[into].support == DrawSupport.none) {
      dr.nodes[into].support = dr.nodes[from].support;
    }
    dr.removeNode(from);
    _mBars.clear();
    _mNodes.clear();
    _node = into > from ? into - 1 : into;
  }

  void _onWheel(PointerSignalEvent e) {
    if (e is! PointerScrollEvent) return;
    final f = e.scrollDelta.dy > 0 ? 1 / 1.15 : 1.15;
    final w = Offset((e.localPosition.dx - _origin.dx) / _scale, (_origin.dy - e.localPosition.dy) / _scale);
    setState(() {
      _scale = (_scale * f).clamp(2.0, 2000.0);
      _origin = Offset(e.localPosition.dx - w.dx * _scale, e.localPosition.dy + w.dy * _scale);
    });
  }

  // -------------------------------------------------------------------------
  // Calcular
  // -------------------------------------------------------------------------

  StructureSpec buildSpec() {
    final base = widget.spec ?? parsePrompt(type.label);
    final keepParams = widget.spec != null && widget.spec!.type == type;
    final b = keepParams ? base : parsePrompt(type.label);
    return StructureSpec(
      type: type,
      length: b.length,
      width: b.width,
      height: b.height,
      slopePct: b.slopePct,
      bay: dr.repeated ? dr.spacing : null,
      roofing: roofing,
      snow: b.snow,
      wind: b.wind,
      liveLoad: b.liveLoad,
      use: b.use,
      grade: base.grade,
      railing: b.railing,
      finish: base.finish,
      pointLoad: b.pointLoad,
      levels: b.levels,
      variant: b.variant,
      cladding: b.cladding,
      fab: base.fab,
      site: base.site,
      drawing: dr.copy(),
    );
  }

  Future<void> _calculate() async {
    final probs = dr.problems();
    if (probs.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(probs.join('\n'))));
      return;
    }
    final s = buildSpec();
    if (widget.returnSpec) {
      Navigator.pop(context, s);
      return;
    }
    final d = designFromSpec(s, 'Estructura dibujada a mano: ${type.label.toLowerCase()}');
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ProjectScreen(design: d)));
  }

  void _template(String t) {
    edit(() {
      dr = switch (t) {
        'nave' => StructureDrawing.gable(),
        'nave3d' => StructureDrawing.gable3d(),
        'marquesina' => StructureDrawing.canopy(),
        'entreplanta' => StructureDrawing.platform(),
        'cercha' => StructureDrawing.truss(),
        'barandilla' => StructureDrawing.railing(),
        _ => StructureDrawing(frames: dr.frames, spacing: dr.spacing),
      };
      type = switch (t) {
        'nave' || 'nave3d' => StructureType.nave,
        'marquesina' => StructureType.marquesina,
        'entreplanta' => StructureType.entreplanta,
        'cercha' => StructureType.cercha,
        'barandilla' => StructureType.barandilla,
        _ => type,
      };
      if (t == 'entreplanta') roofing = 'chapa lagrimada';
      _clearSel();
      _plane.setAll(0, [0, 0, 0]);
      view = dr.is3d ? EditView.iso : EditView.front;
      _fitted = false;
    });
  }

  void _help() => showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (_) => const SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Cómo dibujar', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
            SizedBox(height: 8),
            Text('• Dibuja en metros reales. En alzado, planta o lateral se dibuja sobre el plano de trabajo '
                '(fondo, altura o ancho fijo, con ◀ ▶ para saltar de plano); lo que no está en ese plano se ve atenuado.'),
            Text('• Vista 3D: gira con la herramienta de girar, con el botón central del ratón o con un dedo en vacío. '
                'Se dibuja sobre el plano de trabajo elegido y se puede unir cualquier nudo con otro (correas, atados, cruces).'),
            Text('• Con un pórtico repetido, «Pasar a 3D» crea la estructura completa con correas, vigas de atado y cruces.'),
            Text('• Barra: arrastra de un punto a otro, o toca el inicio y luego el final. Las barras se encadenan: cada una '
                'sigue desde el final de la anterior; toca otra vez el último punto, pulsa Intro o «Terminar» para acabar '
                '(el botón bajo las herramientas cambia a barras sueltas).'),
            Text('• Medida exacta: tras el primer punto escribe la medida y pulsa Intro: «3,5» (longitud hacia el puntero o '
                'siguiendo la última barra), «3,5<90» (longitud y ángulo desde la horizontal) o «2;1,5» (horizontal;vertical).'),
            Text('• Imán: se ajusta a los nudos (□), al punto medio de las barras (△), a un punto de una barra a pasos de la '
                'rejilla (✕, queda unida y la barra se parte) y a la rejilla, en horizontal/vertical con «Orto».'),
            Text('• Apoyo: toca un nudo para cambiar entre empotrado, articulado y libre.'),
            Text('• Mover / elegir: toca para elegir; arrastra un nudo, una barra o lo elegido para moverlo (se une a los nudos '
                'donde cae). Doble toque en una barra abre sus propiedades; en vacío encaja el dibujo.'),
            Text('• Menú contextual: clic derecho (ratón) o mantener pulsado (dedo) sobre una barra, un nudo o el vacío: '
                'propiedades, partir la barra en 2 o 3, articular, elegir todas las de esa función, apoyos, pegar aquí…'),
            Text('• Lo elegido tiene su barra de acciones abajo: copiar, cortar, duplicar, partir, propiedades y borrar.'),
            Text('• Copiar y pegar: elige una barra, un nudo o varios (Mayús/Ctrl + clic, arrastrar un rectángulo con el ratón '
                'o el botón «Elegir varios»). Al pegar, la copia sigue al ratón o al dedo sobre el plano de trabajo y se '
                'coloca al tocar; si cae sobre nudos existentes, queda unida a ellos.'),
            Text('• Duplicar repite lo elegido con el desplazamiento (ancho, altura y fondo) y el número de copias del panel, '
                'p. ej. un pilar cada 5 m o un pórtico cada 5 m de fondo; puede unir cada copia con la anterior.'),
            Text('• Táctil: un dedo dibuja o mueve, con una lupa encima del dedo para ver dónde se ajusta; dos dedos desplazan '
                'y amplían. En el móvil, las propiedades van plegadas abajo para dejar sitio al dibujo.'),
            Text('• Ratón: rueda para ampliar, botón derecho arrastrando para desplazar (sin arrastrar abre el menú), central para girar.'),
            Text('• Teclado: M elegir, B barra, A apoyo, E borrar, O girar; F encajar, R cambia la rejilla, P parte la barra, '
                'flechas mueven lo elegido (Mayús ×10), RePág/AvPág cambian de plano, + y − amplían; Ctrl+C / X / V / D, '
                'Ctrl+A, Ctrl+Z / Y, Supr borra, Esc cancela, Intro termina la barra, 1-4 cambian de vista.'),
            SizedBox(height: 8),
            Text('Al pulsar Calcular, la app elige los perfiles (o respeta los que fijes), y prepara despiece, '
                'soldaduras, planos, presupuesto, render y foto IA. En 3D calcula la estructura completa en el espacio.'),
          ]),
        ),
      );

  // -------------------------------------------------------------------------
  // Interfaz
  // -------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.of(context).size.width >= 900;
    final phone = MediaQuery.of(context).size.width < 600;
    final canvas = _canvas(context);
    final panel = _panel(context);
    return Focus(
      autofocus: true,
      focusNode: _canvasFocus,
      onKeyEvent: _onKey,
      child: Scaffold(
        appBar: AppBar(
          title: Text(phone ? 'Dibujar' : 'Dibujar la estructura'),
          actions: [
            IconButton(tooltip: 'Deshacer (Ctrl+Z)', icon: const Icon(Icons.undo), onPressed: _undo.isEmpty ? null : undo),
            IconButton(tooltip: 'Rehacer (Ctrl+Y)', icon: const Icon(Icons.redo), onPressed: _redo.isEmpty ? null : redo),
            if (!phone) IconButton(tooltip: 'Encajar el dibujo', icon: const Icon(Icons.fit_screen), onPressed: () => setState(_fit)),
            PopupMenuButton<String>(
              tooltip: phone ? 'Más' : 'Empezar desde…',
              icon: Icon(phone ? Icons.more_vert : Icons.auto_awesome_mosaic_outlined),
              onSelected: (v) => switch (v) {
                'encajar' => setState(_fit),
                'ayuda' => _help(),
                _ => _template(v),
              },
              itemBuilder: (_) => [
                if (phone) ...const [
                  PopupMenuItem(value: 'encajar', child: Text('Encajar el dibujo')),
                  PopupMenuItem(value: 'ayuda', child: Text('Ayuda')),
                  PopupMenuDivider(),
                  PopupMenuItem(enabled: false, child: Text('Empezar desde…')),
                ],
                ...const [
                PopupMenuItem(value: 'nave', child: Text('Pórtico a dos aguas (nave)')),
                PopupMenuItem(value: 'nave3d', child: Text('Nave completa en 3D')),
                PopupMenuItem(value: 'marquesina', child: Text('Marquesina a un agua')),
                PopupMenuItem(value: 'entreplanta', child: Text('Entreplanta / plataforma')),
                PopupMenuItem(value: 'cercha', child: Text('Cercha en celosía')),
                PopupMenuItem(value: 'barandilla', child: Text('Barandilla (alzado)')),
                PopupMenuDivider(),
                PopupMenuItem(value: 'vacio', child: Text('Hoja en blanco')),
                ],
              ],
            ),
            if (!phone) IconButton(tooltip: 'Ayuda', icon: const Icon(Icons.help_outline), onPressed: _help),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: FilledButton.icon(
                key: const ValueKey('calcular-dibujo'),
                onPressed: _calculate,
                icon: const Icon(Icons.calculate),
                label: Text(widget.returnSpec ? 'Aplicar' : 'Calcular'),
              ),
            ),
          ],
        ),
        body: SafeArea(
          child: wide
              ? Row(children: [
                  Expanded(child: canvas),
                  const VerticalDivider(width: 1),
                  SizedBox(width: 340, child: panel),
                ])
              : Column(children: [
                  Expanded(child: canvas),
                  const Divider(height: 1),
                  _foldHeader(context),
                  if (panelOpen) SizedBox(height: math.min(320, MediaQuery.of(context).size.height * 0.4), child: panel),
                ]),
        ),
      ),
    );
  }

  /// Atajos de teclado (no se aplican mientras se escribe en un campo).
  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final f = FocusManager.instance.primaryFocus?.context;
    if (f != null && (f.widget is EditableText || f.findAncestorWidgetOfExactType<EditableText>() != null)) {
      return KeyEventResult.ignored;
    }
    final kb = HardwareKeyboard.instance;
    final ctrl = kb.isControlPressed || kb.isMetaPressed;
    final k = e.logicalKey;
    // con una barra empezada, las cifras escriben su medida
    final ch = e.character;
    if (!ctrl && _tapStart != null && ch != null && RegExp(r'^[0-9,.\-<;]$').hasMatch(ch)) {
      _measure.text = ch == '.' ? ',' : ch;
      _measure.selection = TextSelection.collapsed(offset: _measure.text.length);
      _measureFocus.requestFocus();
      setState(() {});
      return KeyEventResult.handled;
    }
    void Function()? act;
    final repeatable = {
      LogicalKeyboardKey.keyD,
      LogicalKeyboardKey.keyZ,
      LogicalKeyboardKey.keyY,
      LogicalKeyboardKey.arrowLeft,
      LogicalKeyboardKey.arrowRight,
      LogicalKeyboardKey.arrowUp,
      LogicalKeyboardKey.arrowDown,
    };
    void pick(EditTool t) => setState(() {
          tool = t;
          _tapStart = null;
          _pasting = false;
        });
    if (ctrl) {
      act = switch (k) {
        LogicalKeyboardKey.keyZ => kb.isShiftPressed ? redo : undo,
        LogicalKeyboardKey.keyY => redo,
        LogicalKeyboardKey.keyC => copySelection,
        LogicalKeyboardKey.keyX => cutSelection,
        LogicalKeyboardKey.keyV => startPaste,
        LogicalKeyboardKey.keyD => duplicateSelection,
        LogicalKeyboardKey.keyA => selectAll,
        _ => null,
      };
    } else if (k == LogicalKeyboardKey.delete || k == LogicalKeyboardKey.backspace) {
      act = _deleteSelected;
    } else if (k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter) {
      act = endChain;
    } else if (k == LogicalKeyboardKey.escape) {
      act = () => setState(() {
            if (_tapStart == null && !_pasting) _clearSel();
            _tapStart = null;
            _pasting = false;
            _pasteAt = null;
            _rectA = null;
            _measure.clear();
          });
    } else if (k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.arrowRight || k == LogicalKeyboardKey.arrowUp || k == LogicalKeyboardKey.arrowDown) {
      final big = kb.isShiftPressed;
      act = switch (k) {
        LogicalKeyboardKey.arrowLeft => () => nudge(-1, 0, big: big),
        LogicalKeyboardKey.arrowRight => () => nudge(1, 0, big: big),
        LogicalKeyboardKey.arrowUp => () => nudge(0, 1, big: big),
        _ => () => nudge(0, -1, big: big),
      };
      if (!hasSelection) act = null;
    } else {
      final v = switch (k) {
        LogicalKeyboardKey.digit1 || LogicalKeyboardKey.numpad1 => EditView.front,
        LogicalKeyboardKey.digit2 || LogicalKeyboardKey.numpad2 => EditView.plan,
        LogicalKeyboardKey.digit3 || LogicalKeyboardKey.numpad3 => EditView.side,
        LogicalKeyboardKey.digit4 || LogicalKeyboardKey.numpad4 => EditView.iso,
        _ => null,
      };
      if (v != null) {
        act = () => setView(v);
      } else {
        act = switch (k) {
          LogicalKeyboardKey.keyM || LogicalKeyboardKey.keyV => () => pick(EditTool.select),
          LogicalKeyboardKey.keyB || LogicalKeyboardKey.keyL => () => pick(EditTool.bar),
          LogicalKeyboardKey.keyA => () => pick(EditTool.support),
          LogicalKeyboardKey.keyE => () => pick(EditTool.erase),
          LogicalKeyboardKey.keyO => () => pick(EditTool.orbit),
          LogicalKeyboardKey.keyF => () => setState(_fit),
          LogicalKeyboardKey.keyR => () => setState(() {
                const gs = [0.01, 0.05, 0.1, 0.25, 0.5, 1.0];
                grid = gs[(gs.indexOf(grid) + 1) % gs.length];
                _say('Rejilla ${_n(grid, grid < 1 ? 2 : 0)} m');
              }),
          LogicalKeyboardKey.keyP => () {
              if (_bar != null) splitBar(_bar!);
            },
          LogicalKeyboardKey.pageUp => () => _stepPlane(1),
          LogicalKeyboardKey.pageDown => () => _stepPlane(-1),
          LogicalKeyboardKey.add || LogicalKeyboardKey.numpadAdd || LogicalKeyboardKey.equal => () => _zoomBy(1.2),
          LogicalKeyboardKey.minus || LogicalKeyboardKey.numpadSubtract => () => _zoomBy(1 / 1.2),
          _ => null,
        };
      }
    }
    if (act == null) return KeyEventResult.ignored;
    if (e is KeyRepeatEvent && !repeatable.contains(k)) return KeyEventResult.handled;
    act();
    return KeyEventResult.handled;
  }

  /// Amplía o reduce la vista alrededor del centro del lienzo.
  void _zoomBy(double f) {
    final c = Offset(_size.width / 2, _size.height / 2);
    final w = Offset((c.dx - _origin.dx) / _scale, (_origin.dy - c.dy) / _scale);
    setState(() {
      _scale = (_scale * f).clamp(2.0, 2000.0);
      _origin = Offset(c.dx - w.dx * _scale, c.dy + w.dy * _scale);
    });
  }

  void _deleteSelected() {
    if (_isMulti) {
      final bs = selectedBars, ns = selectedNodes;
      edit(() {
        dr.removeSelection(selBars: bs, selNodes: ns);
        _clearSel();
      });
    } else if (_bar != null) {
      final b = _bar!;
      edit(() {
        dr.removeBar(b);
        _bar = null;
      });
    } else if (_node != null) {
      final n = _node!;
      edit(() {
        dr.removeNode(n);
        _node = null;
      });
    }
  }

  /// Cabecera del panel plegable en pantallas estrechas: dice qué hay
  /// elegido y abre o cierra las propiedades sin quitar sitio al dibujo.
  Widget _foldHeader(BuildContext context) {
    final bs = selectedBars, ns = selectedNodes;
    final probs = dr.problems().length;
    final what = _isMulti
        ? 'Selección: ${_count(dr.extract(selBars: bs, selNodes: ns))}'
        : _bar != null
            ? '${_bar!.role.label} · ${_n(dr.barLength(_bar!))} m${_bar!.profile.isEmpty ? '' : ' · ${_bar!.profile}'}'
            : _node != null && _node! < dr.nodes.length
                ? 'Nudo ${_node! + 1} · ${_pt(P3.of(dr.nodes[_node!]))} m'
                : '${dr.is3d ? 'Estructura 3D' : 'Estructura'} · ${dr.bars.length} barras${probs > 0 ? ' · $probs aviso${probs == 1 ? '' : 's'}' : ''}';
    return InkWell(
      key: const ValueKey('panel-plegar'),
      onTap: () => setState(() => panelOpen = !panelOpen),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
        child: Row(children: [
          if (probs > 0 && !hasSelection) ...[
            Icon(Icons.warning_amber, size: 18, color: Theme.of(context).colorScheme.error),
            const SizedBox(width: 6),
          ],
          Expanded(child: Text(what, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleSmall)),
          Text(panelOpen ? 'Ocultar' : 'Propiedades'),
          Icon(panelOpen ? Icons.expand_more : Icons.expand_less),
        ]),
      ),
    );
  }

  /// Texto de ayuda de la herramienta (abajo a la izquierda).
  String get _hint {
    if (_pasting) return 'Toca o arrastra dónde va la copia · Esc cancela';
    if (_tapStart != null) {
      return chain
          ? 'Toca el final (o escribe la medida). Sigue desde ahí; toca otra vez el último punto para terminar'
          : 'Toca el final de la barra o escribe la medida';
    }
    final touch = touchActive(context);
    return switch (tool) {
      EditTool.select => touch
          ? 'Toca para elegir · arrastra un nudo o una barra para moverlo · mantén pulsado para más opciones'
          : 'Clic elige (Mayús/Ctrl suma) · arrastra para mover o hacer un rectángulo · clic derecho: opciones',
      EditTool.bar => touch
          ? 'Arrastra de un punto a otro, o toca inicio y final; mantén pulsado para opciones'
          : 'Arrastra o haz clic en inicio y final · tras el primer punto escribe la medida (3,5 · 3,5<90 · 2;1,5)',
      EditTool.support => 'Toca un nudo: empotrado → articulado → libre',
      EditTool.erase => 'Toca una barra o un nudo para borrarlo',
      EditTool.orbit => 'Arrastra para girar la vista 3D',
    };
  }

  Widget _canvas(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final ax = workAxis;
    final touch = touchActive(context);
    final narrow = MediaQuery.of(context).size.width < 600;
    return Stack(children: [
      LayoutBuilder(builder: (context, c) {
        _size = Size(c.maxWidth, c.maxHeight);
        if (!_fitted && !_size.isEmpty) {
          _fitted = true;
          _fit();
        }
        final cam = camera;
        // qué hay bajo el ratón (resaltado) y a qué se ajusta
        final hv = _hover;
        final hoverNode = hv != null && tool != EditTool.bar && !_pasting ? _nodeAtScreen(hv) : null;
        final hoverBar = hv != null && hoverNode == null && tool != EditTool.bar && tool != EditTool.support && !_pasting ? _barAtScreen(hv) : null;
        final hoverPt = tool == EditTool.bar && !_pasting && hv != null && _dragStart == null ? snap(toWorld(hv), from: _tapStart) : null;
        final snapAt = _dragNow ?? hoverPt ?? (_movingNode != null ? P3.of(dr.nodes[_movingNode!]) : null) ?? (_pasting ? _pasteAt : null);
        final loupeAt = _loupe == null
            ? null
            : (_dragNow ?? (_movingNode != null ? P3.of(dr.nodes[_movingNode!]) : null) ?? (_pasteDrag ? _pasteAt : null) ??
                (_moveOrig != null && _moveGrabNode != null ? P3.of(dr.nodes[_moveGrabNode!]) : null));
        return Listener(
          onPointerDown: (e) {
            _pointers++;
            _down = _pointers == 1 ? e.localPosition : null;
            _downKind = e.kind;
            if (e.kind == PointerDeviceKind.mouse && (e.buttons & kSecondaryMouseButton) != 0) {
              _mousePan = e.localPosition;
              _rightDown = e.localPosition;
              _rightMoved = false;
            }
            if (e.kind == PointerDeviceKind.mouse && (e.buttons & kMiddleMouseButton) != 0) {
              _mouseOrbit = e.localPosition;
            }
          },
          onPointerMove: (e) {
            if (_mousePan != null) {
              if (_rightDown != null && (e.localPosition - _rightDown!).distance > 4) _rightMoved = true;
              setState(() => _origin += e.localPosition - _mousePan!);
              _mousePan = e.localPosition;
            }
            if (_mouseOrbit != null) {
              orbitBy(e.localPosition - _mouseOrbit!);
              _mouseOrbit = e.localPosition;
            }
          },
          onPointerUp: (e) {
            _pointers = math.max(0, _pointers - 1);
            final right = _rightDown;
            final clicked = right != null && !_rightMoved;
            _mousePan = null;
            _mouseOrbit = null;
            _rightDown = null;
            if (clicked) contextMenu(right, global: e.position, mouse: true);
          },
          onPointerCancel: (_) {
            _pointers = math.max(0, _pointers - 1);
            _mousePan = null;
            _mouseOrbit = null;
            _rightDown = null;
          },
          onPointerHover: (e) => setState(() {
            _hover = e.localPosition;
            if (_pasting) _pasteAt = snap(toWorld(e.localPosition));
          }),
          onPointerSignal: _onWheel,
          child: MouseRegion(
            onExit: (_) => setState(() => _hover = null),
            cursor: tool == EditTool.bar || _pasting
                ? SystemMouseCursors.precise
                : (hoverNode != null || hoverBar != null) && tool == EditTool.select
                    ? SystemMouseCursors.move
                    : tool == EditTool.orbit
                        ? SystemMouseCursors.grab
                        : SystemMouseCursors.basic,
            child: RawGestureDetector(
              key: const ValueKey('lienzo-estructura'),
              behavior: HitTestBehavior.opaque,
              gestures: {
                TapGestureRecognizer: GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
                  () => TapGestureRecognizer(),
                  (r) => r.onTapUp = (e) => _onTap(e.localPosition),
                ),
                ScaleGestureRecognizer: GestureRecognizerFactoryWithHandlers<ScaleGestureRecognizer>(
                  () => ScaleGestureRecognizer(),
                  (r) => r
                    ..onStart = _onScaleStart
                    ..onUpdate = _onScaleUpdate
                    ..onEnd = _onScaleEnd,
                ),
                // pulsación larga con el dedo o el lápiz: menú contextual
                LongPressGestureRecognizer: GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
                  () => LongPressGestureRecognizer(supportedDevices: {PointerDeviceKind.touch, PointerDeviceKind.stylus, PointerDeviceKind.invertedStylus}),
                  (r) => r.onLongPressStart = (e) => contextMenu(e.localPosition),
                ),
              },
              child: CustomPaint(
                size: Size.infinite,
                painter: _DrawingPainter(
                  dr: dr,
                  project: (p) => project(p, cam),
                  cam: cam,
                  view: view,
                  axis: ax,
                  planeValue: planeValue,
                  inPlane: inPlane,
                  scale: _scale,
                  origin: _origin,
                  grid: grid,
                  selBar: _bar,
                  selNode: _node,
                  selBars: _mBars,
                  selNodes: _mNodes,
                  ghost: _pasting && _pasteAt != null && clipboard != null ? (clipboard!, _pasteAt!) : null,
                  rect: _rectA != null && _rectB != null ? Rect.fromPoints(_rectA!, _rectB!) : null,
                  preview: _dragStart != null && _dragNow != null ? (_dragStart!, _dragNow!) : null,
                  tapStart: _tapStart,
                  hover: hoverPt,
                  hoverNode: hoverNode,
                  hoverBar: hoverBar,
                  erasing: tool == EditTool.erase,
                  snapAt: snapAt,
                  snapKind: lastSnap,
                  loupe: _loupe,
                  loupeAt: loupeAt,
                  colors: cs,
                  font: Theme.of(context).textTheme.bodySmall?.fontFamily,
                ),
              ),
            ),
          ),
        );
      }),
      Positioned(
        left: 8,
        top: 8,
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              for (final t in EditTool.values)
                IconButton(
                  key: ValueKey('herramienta-${t.name}'),
                  tooltip: '${t.look.$2} (${switch (t) {
                    EditTool.select => 'M',
                    EditTool.bar => 'B',
                    EditTool.support => 'A',
                    EditTool.erase => 'E',
                    EditTool.orbit => 'O',
                  }})',
                  isSelected: tool == t,
                  icon: Icon(t.look.$1),
                  style: tool == t ? IconButton.styleFrom(backgroundColor: cs.primaryContainer) : null,
                  onPressed: () => setState(() {
                    tool = t;
                    _tapStart = null;
                    _pasting = false;
                  }),
                ),
              if (tool == EditTool.bar)
                IconButton(
                  key: const ValueKey('encadenar'),
                  tooltip: chain ? 'Barras encadenadas (cada una sigue desde el final de la anterior)' : 'Barras sueltas',
                  isSelected: chain,
                  icon: Icon(chain ? Icons.polyline : Icons.horizontal_rule),
                  onPressed: () => setState(() {
                    chain = !chain;
                    if (!chain) _tapStart = null;
                  }),
                ),
            ]),
          ),
        ),
      ),
      Positioned(
        right: 8,
        top: 8,
        child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(2),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(
                  key: const ValueKey('editar-varios'),
                  tooltip: 'Elegir varios (o Mayús/Ctrl + clic, o arrastrar un rectángulo)',
                  isSelected: multi,
                  icon: const Icon(Icons.library_add_check_outlined),
                  style: multi ? IconButton.styleFrom(backgroundColor: cs.primaryContainer) : null,
                  onPressed: () => setState(() {
                    multi = !multi;
                    tool = EditTool.select;
                    _tapStart = null;
                  }),
                ),
                IconButton(
                    key: const ValueKey('editar-pegar'),
                    tooltip: 'Pegar (Ctrl+V)',
                    icon: const Icon(Icons.content_paste),
                    onPressed: clipboard != null && clipboard!.nodes.isNotEmpty ? startPaste : null),
                if (touch) IconButton(tooltip: 'Encajar', icon: const Icon(Icons.fit_screen), onPressed: () => setState(_fit)),
              ]),
            ),
          ),
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                PopupMenuButton<EditView>(
                  key: const ValueKey('vista'),
                  tooltip: 'Vista (1-4)',
                  initialValue: view,
                  onSelected: setView,
                  itemBuilder: (_) => [for (final v in EditView.values) PopupMenuItem(value: v, child: Text('${v.label}  (${v.index + 1})'))],
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(view == EditView.iso ? Icons.view_in_ar : Icons.crop_square, size: 18),
                      const SizedBox(width: 4),
                      Text(view.label, style: const TextStyle(fontWeight: FontWeight.w600)),
                      const Icon(Icons.arrow_drop_down, size: 18),
                    ]),
                  ),
                ),
                if (view == EditView.iso)
                  PopupMenuButton<int>(
                    key: const ValueKey('plano-eje'),
                    tooltip: 'Plano de trabajo',
                    initialValue: _isoAxis,
                    onSelected: (v) => setState(() {
                      _isoAxis = v;
                      _tapStart = null;
                    }),
                    itemBuilder: (_) => [for (final a in const [2, 1, 0]) PopupMenuItem(value: a, child: Text(planeName(a)))],
                    icon: const Icon(Icons.layers_outlined, size: 20),
                  ),
                IconButton(
                  key: const ValueKey('plano-anterior'),
                  tooltip: 'Plano anterior (AvPág)',
                  visualDensity: touch ? VisualDensity.standard : VisualDensity.compact,
                  icon: const Icon(Icons.chevron_left),
                  onPressed: () => _stepPlane(-1),
                ),
                InkWell(
                  key: const ValueKey('plano-valor'),
                  onTap: _askPlane,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Text('${axisName(ax)} ${_n(planeValue)} m'),
                  ),
                ),
                IconButton(
                  key: const ValueKey('plano-siguiente'),
                  tooltip: 'Plano siguiente (RePág)',
                  visualDensity: touch ? VisualDensity.standard : VisualDensity.compact,
                  icon: const Icon(Icons.chevron_right),
                  onPressed: () => _stepPlane(1),
                ),
              ]),
            ),
          ),
        ]),
      ),
      // abajo: acciones de lo elegido / barra en curso / pegar, ayuda y rejilla
      Positioned(
        left: 8,
        right: 8,
        bottom: 8,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (hasSelection && !_pasting && _tapStart == null) Center(child: _selectionBar(cs, narrow)),
          if (_pasting)
            InputChip(
              key: const ValueKey('pegando'),
              label: Text('Toca o arrastra dónde va la copia (${_count(clipboard!)})'),
              onDeleted: cancelPaste,
              deleteButtonTooltipMessage: 'Cancelar (Esc)',
            ),
          if (_tapStart != null) _measureBar(cs),
          const SizedBox(height: 4),
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            const SizedBox(width: 76), // ejes
            Expanded(
              child: Text(
                _hover != null && !touch ? '$_hint   ·   ${_pt(snap(toWorld(_hover!), from: _tapStart))} m' : _hint,
                key: const ValueKey('ayuda-herramienta'),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant, shadows: [Shadow(color: cs.surface, blurRadius: 4)]),
              ),
            ),
            Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (!narrow) const Text('Rejilla '),
                  DropdownButton<double>(
                    value: grid,
                    underline: const SizedBox(),
                    items: [for (final g in const [0.01, 0.05, 0.1, 0.25, 0.5, 1.0]) DropdownMenuItem(value: g, child: Text('${_n(g, g < 1 ? 2 : 0)} m'))],
                    onChanged: (v) => setState(() => grid = v ?? grid),
                  ),
                  const SizedBox(width: 6),
                  TextButton.icon(
                    key: const ValueKey('orto'),
                    onPressed: () => setState(() => snapOrtho = !snapOrtho),
                    icon: Icon(snapOrtho ? Icons.check_box : Icons.check_box_outline_blank, size: 20),
                    label: const Text('Orto'),
                  ),
                ]),
              ),
            ),
          ]),
        ]),
      ),
    ]);
  }

  /// Barra flotante con lo que se puede hacer con lo elegido.
  Widget _selectionBar(ColorScheme cs, bool narrow) {
    final one = !_isMulti && _bar != null ? _bar : null;
    return Card(
      elevation: 3,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(key: const ValueKey('editar-copiar'), tooltip: 'Copiar (Ctrl+C)', icon: const Icon(Icons.copy), onPressed: copySelection),
            IconButton(key: const ValueKey('editar-cortar'), tooltip: 'Cortar (Ctrl+X)', icon: const Icon(Icons.content_cut), onPressed: cutSelection),
            IconButton(
                key: const ValueKey('editar-duplicar'),
                tooltip: 'Duplicar (Ctrl+D)',
                icon: const Icon(Icons.control_point_duplicate),
                onPressed: duplicateSelection),
            if (one != null)
              IconButton(
                  key: const ValueKey('editar-partir'),
                  tooltip: 'Partir por la mitad (P)',
                  icon: const Icon(Icons.call_split),
                  onPressed: () => splitBar(one)),
            if (narrow || touchActive(context))
              IconButton(
                  key: const ValueKey('editar-propiedades'),
                  tooltip: 'Propiedades',
                  icon: const Icon(Icons.tune),
                  onPressed: () => setState(() => panelOpen = true)),
            IconButton(
                key: const ValueKey('editar-borrar'),
                tooltip: 'Borrar (Supr)',
                icon: Icon(Icons.delete_outline, color: cs.error),
                onPressed: _deleteSelected),
            IconButton(tooltip: 'Quitar la selección (Esc)', icon: const Icon(Icons.close), onPressed: () => setState(_clearSel)),
          ]),
        ),
      ),
    );
  }

  /// Barra en curso: inicio, medida escrita y terminar.
  Widget _measureBar(ColorScheme cs) => Card(
        key: const ValueKey('barra-en-curso'),
        elevation: 3,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
          child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 4, children: [
            Text('Desde ${_pt(_tapStart!)} m'),
            SizedBox(
              width: 170,
              child: Focus(
                onKeyEvent: (_, e) {
                  if (e is KeyDownEvent && e.logicalKey == LogicalKeyboardKey.escape) {
                    endChain();
                    return KeyEventResult.handled;
                  }
                  return KeyEventResult.ignored;
                },
                child: TextField(
                  key: const ValueKey('medida'),
                  controller: _measure,
                  focusNode: _measureFocus,
                  keyboardType: TextInputType.text,
                  textInputAction: TextInputAction.done,
                  decoration: const InputDecoration(isDense: true, hintText: 'Medida: 3,5 · 3,5<90 · 2;1,5', suffixText: 'm'),
                  onSubmitted: (t) => t.trim().isEmpty ? endChain() : applyMeasure(t),
                ),
              ),
            ),
            IconButton(tooltip: 'Aplicar la medida (Intro)', icon: const Icon(Icons.check), onPressed: () => applyMeasure()),
            TextButton(key: const ValueKey('terminar-barra'), onPressed: endChain, child: const Text('Terminar')),
          ]),
        ),
      );

  String _pt(P3 p) => dr.is3d || p.w != 0 ? '${_n(p.u)}; ${_n(p.v)}; ${_n(p.w)}' : '${_n(p.u)}; ${_n(p.v)}';

  Widget _panel(BuildContext context) {
    final children = _isMulti
        ? _selectionPanel()
        : _bar != null
            ? _barPanel(_bar!)
            : (_node != null && _node! < dr.nodes.length ? _nodePanel(_node!) : _structurePanel());
    return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 16), children: children);
  }

  List<Widget> _structurePanel() {
    final total = dr.bars.fold<double>(0, (s, b) => s + dr.barLength(b));
    final is3d = dr.is3d;
    return [
      Text(is3d ? 'Estructura 3D' : 'Estructura', style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 8),
      DropdownButtonFormField<StructureType>(
        initialValue: type,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Tipo (cargas, textos y foto IA)', isDense: true),
        items: [for (final t in StructureType.values) DropdownMenuItem(value: t, child: Text(t.label, overflow: TextOverflow.ellipsis))],
        onChanged: (v) => setState(() => type = v ?? type),
      ),
      const SizedBox(height: 8),
      if (!is3d) ...[
        Row(children: [
          Expanded(
            child: _NumField(
              key: ValueKey('porticos-${dr.frames}'),
              label: 'Pórticos (1 = un plano)',
              value: '${dr.frames}',
              onDone: (t) {
                final v = int.tryParse(t.trim());
                if (v != null && v >= 1 && v <= 200 && v != dr.frames) edit(() => dr.frames = v);
              },
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _NumField(
              key: ValueKey('separacion-${dr.spacing}'),
              label: 'Separación',
              suffix: 'm',
              enabled: dr.frames > 1,
              value: _n(dr.spacing),
              onDone: (t) {
                final v = _p(t);
                if (v != null && v > 0.1 && v <= 30 && v != dr.spacing) edit(() => dr.spacing = v);
              },
            ),
          ),
        ]),
        if (dr.frames > 1) ...[
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: const Text('Correas y vigas de atado entre pórticos'),
            value: dr.link,
            onChanged: (v) => edit(() => dr.link = v ?? dr.link),
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: const Text('Cruces de San Andrés en vanos extremos'),
            value: dr.bracing,
            onChanged: (v) => edit(() => dr.bracing = v ?? dr.bracing),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              key: const ValueKey('pasar-3d'),
              onPressed: convertTo3d,
              icon: const Icon(Icons.view_in_ar),
              label: const Text('Pasar a 3D (editar cada pórtico, correa y cruz)'),
            ),
          ),
          const SizedBox(height: 6),
        ],
      ],
      _NumField(
        key: ValueKey('cubierta-$roofing'),
        label: 'Cubierta / suelo',
        value: roofing,
        text: true,
        onDone: (t) => setState(() => roofing = t.trim().isEmpty ? roofing : t.trim()),
      ),
      const SizedBox(height: 10),
      Text(is3d
          ? '${dr.bars.length} barras · ${dr.nodes.length} nudos · ${_n(total)} m de perfil · '
              '${_n(dr.uMax - dr.uMin)} de ancho x ${_n(dr.wMax - dr.wMin)} de fondo x ${_n(dr.vMax)} m de alto'
          : '${dr.bars.length} barras · ${dr.nodes.length} nudos · ${_n(total)} m de perfil por pórtico'
              '${dr.nodes.isEmpty ? '' : ' · ${_n(dr.uMax - dr.uMin)} x ${_n(dr.vMax)} m'}'),
      for (final p in dr.problems())
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(children: [
            Icon(Icons.warning_amber, size: 18, color: Theme.of(context).colorScheme.error),
            const SizedBox(width: 6),
            Expanded(child: Text(p)),
          ]),
        ),
      const SizedBox(height: 10),
      Wrap(spacing: 10, runSpacing: 4, children: [
        for (final r in const [MemberRole.column, MemberRole.beam, MemberRole.rafter, MemberRole.purlin, MemberRole.diagonal, MemberRole.handrail])
          Row(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 14, height: 4, color: roleColor(r)),
            const SizedBox(width: 4),
            Text(r.label, style: const TextStyle(fontSize: 12)),
          ]),
      ]),
    ];
  }

  List<Widget> _selectionPanel() {
    final bs = selectedBars, ns = selectedNodes;
    final f = dr.extract(selBars: bs, selNodes: ns);
    final total = bs.fold<double>(0, (s, b) => s + dr.barLength(b));
    final roles = bs.map((b) => b.role).toSet();
    return [
      Row(children: [
        Expanded(child: Text('Selección: ${_count(f)}', style: Theme.of(context).textTheme.titleMedium)),
        IconButton(tooltip: 'Borrar lo elegido (Supr)', icon: const Icon(Icons.delete_outline), onPressed: _deleteSelected),
        IconButton(tooltip: 'Cerrar', icon: const Icon(Icons.close), onPressed: () => setState(_clearSel)),
      ]),
      if (bs.isNotEmpty) Text('${_n(total)} m de perfil'),
      if (bs.isNotEmpty) ...[
        const SizedBox(height: 8),
        DropdownButtonFormField<MemberRole?>(
          key: ValueKey('funcion-varias-${bs.length}-${roles.map((r) => r.name).join()}'),
          initialValue: roles.length == 1 && drawRoles.contains(roles.single) ? roles.single : null,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Función de todas', isDense: true),
          items: [for (final r in drawRoles) DropdownMenuItem(value: r, child: Text(r.label))],
          onChanged: (v) {
            if (v == null) return;
            edit(() {
              for (final b in bs) {
                b.role = v;
                b.hinged = DrawBar.hingedByDefault(v);
              }
            });
          },
        ),
      ],
      const SizedBox(height: 8),
      ..._dupSection(f),
    ];
  }

  /// Campos de duplicar: desplazamiento de cada copia y número de copias.
  List<Widget> _dupSection(StructureDrawing f) {
    final auto = _dupW != 0 ? 0.0 : _autoShift(f);
    return [
      Text('Duplicar', style: Theme.of(context).textTheme.titleSmall),
      const SizedBox(height: 6),
      Row(children: [
        Expanded(
          child: _NumField(
            key: ValueKey('dup-u-${_dupU ?? 'auto$auto'}'),
            label: 'Ancho',
            suffix: 'm',
            value: _n(_dupU ?? auto, 3),
            onDone: (t) {
              final v = _p(t);
              if (v != null && v != (_dupU ?? auto)) setState(() => _dupU = v);
            },
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: _NumField(
            key: ValueKey('dup-v-$_dupV'),
            label: 'Altura',
            suffix: 'm',
            value: _n(_dupV, 3),
            onDone: (t) {
              final v = _p(t);
              if (v != null && v != _dupV) setState(() => _dupV = v);
            },
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: _NumField(
            key: ValueKey('dup-w-$_dupW'),
            label: 'Fondo',
            suffix: 'm',
            value: _n(_dupW, 3),
            onDone: (t) {
              final v = _p(t);
              if (v != null && v != _dupW) setState(() => _dupW = v);
            },
          ),
        ),
      ]),
      const SizedBox(height: 6),
      Row(children: [
        SizedBox(
          width: 72,
          child: _NumField(
            key: ValueKey('dup-n-$_dupN'),
            label: 'Copias',
            value: '$_dupN',
            onDone: (t) {
              final v = int.tryParse(t.trim());
              if (v != null && v >= 1 && v <= 100 && v != _dupN) setState(() => _dupN = v);
            },
          ),
        ),
        Expanded(
          child: CheckboxListTile(
            contentPadding: const EdgeInsets.only(left: 8),
            dense: true,
            title: const Text('Unir con la anterior (correas / atado)'),
            value: _dupJoin,
            onChanged: (v) => setState(() => _dupJoin = v ?? _dupJoin),
          ),
        ),
      ]),
      const SizedBox(height: 4),
      Wrap(spacing: 8, runSpacing: 6, children: [
        FilledButton.tonalIcon(
          key: const ValueKey('boton-duplicar'),
          onPressed: duplicateSelection,
          icon: const Icon(Icons.control_point_duplicate),
          label: Text(_dupN > 1 ? 'Duplicar $_dupN veces' : 'Duplicar'),
        ),
        OutlinedButton.icon(onPressed: copySelection, icon: const Icon(Icons.copy), label: const Text('Copiar')),
        if (clipboard != null && clipboard!.nodes.isNotEmpty)
          OutlinedButton.icon(onPressed: startPaste, icon: const Icon(Icons.content_paste), label: const Text('Pegar')),
      ]),
    ];
  }

  List<Widget> _barPanel(DrawBar b) {
    final i = dr.bars.indexOf(b);
    if (i < 0) return _structurePanel();
    final l = dr.barLength(b);
    final pa = dr.nodes[b.a], pb = dr.nodes[b.b];
    final hz = math.sqrt(math.pow(pb.u - pa.u, 2) + math.pow(pb.w - pa.w, 2));
    final ang = dr.is3d ? math.atan2((pb.v - pa.v).abs(), hz) * 180 / math.pi : math.atan2(pb.v - pa.v, pb.u - pa.u) * 180 / math.pi;
    return [
      Row(children: [
        Expanded(child: Text('Barra ${i + 1}', style: Theme.of(context).textTheme.titleMedium)),
        IconButton(tooltip: 'Borrar barra', icon: const Icon(Icons.delete_outline), onPressed: _deleteSelected),
        IconButton(tooltip: 'Cerrar', icon: const Icon(Icons.close), onPressed: () => setState(() => _bar = null)),
      ]),
      DropdownButtonFormField<MemberRole>(
        key: ValueKey('funcion-$i-${b.role.name}'),
        initialValue: drawRoles.contains(b.role) ? b.role : MemberRole.beam,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Función', isDense: true),
        items: [for (final r in drawRoles) DropdownMenuItem(value: r, child: Text(r.label))],
        onChanged: (v) {
          if (v == null || v == b.role) return;
          edit(() {
            b.role = v;
            b.hinged = DrawBar.hingedByDefault(v);
          });
        },
      ),
      const SizedBox(height: 8),
      _ProfileField(
        key: ValueKey('perfil-$i-${b.profile}'),
        value: b.profile,
        onChanged: (v) => edit(() => b.profile = v),
      ),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(
          child: _NumField(
            key: ValueKey('largo-$i-${l.toStringAsFixed(3)}'),
            label: 'Longitud',
            suffix: 'm',
            value: _n(l, 3),
            onDone: (t) {
              final v = _p(t);
              if (v != null && v > 0.01 && (v - l).abs() > 1e-4) edit(() => dr.setBarLength(b, v));
            },
          ),
        ),
        const SizedBox(width: 8),
        Expanded(child: Text(dr.is3d ? 'Inclinación ${_n(ang, 1)}°' : 'Ángulo ${_n(ang, 1)}°')),
      ]),
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        title: const Text('Articulada en los extremos (solo axil)'),
        value: b.hinged,
        onChanged: (v) => edit(() => b.hinged = v ?? b.hinged),
      ),
      const SizedBox(height: 4),
      ..._dupSection(dr.extract(selBars: [b])),
    ];
  }

  List<Widget> _nodePanel(int n) {
    final nd = dr.nodes[n];
    Widget coord(String label, int axis) => Expanded(
          child: _NumField(
            key: ValueKey('c$axis-$n-${nd.at(axis)}'),
            label: label,
            suffix: 'm',
            value: _n(nd.at(axis), 3),
            onDone: (t) {
              final v = _p(t);
              if (v != null && v != nd.at(axis)) edit(() => nd.set(axis, v));
            },
          ),
        );
    return [
      Row(children: [
        Expanded(child: Text('Nudo ${n + 1}', style: Theme.of(context).textTheme.titleMedium)),
        IconButton(tooltip: 'Borrar nudo', icon: const Icon(Icons.delete_outline), onPressed: _deleteSelected),
        IconButton(tooltip: 'Cerrar', icon: const Icon(Icons.close), onPressed: () => setState(() => _node = null)),
      ]),
      Row(children: [
        coord('Horizontal', 0),
        const SizedBox(width: 6),
        coord('Altura', 1),
        const SizedBox(width: 6),
        coord('Fondo', 2),
      ]),
      const SizedBox(height: 10),
      SegmentedButton<DrawSupport>(
        segments: const [
          ButtonSegment(value: DrawSupport.none, label: Text('Libre')),
          ButtonSegment(value: DrawSupport.pinned, label: Text('Articulado')),
          ButtonSegment(value: DrawSupport.fixed, label: Text('Empotrado')),
        ],
        selected: {nd.support},
        onSelectionChanged: (v) => edit(() => nd.support = v.first),
      ),
      const SizedBox(height: 8),
      Text('${dr.barsAt(n).length} barra(s) llegan a este nudo.'),
      const SizedBox(height: 10),
      ..._dupSection(dr.extract(selNodes: [n])),
    ];
  }
}

class _NumField extends StatefulWidget {
  final String label;
  final String value;
  final String? suffix;
  final bool enabled;
  final bool text;
  final void Function(String) onDone;
  const _NumField({super.key, required this.label, required this.value, required this.onDone, this.suffix, this.enabled = true, this.text = false});
  @override
  State<_NumField> createState() => _NumFieldState();
}

class _NumFieldState extends State<_NumField> {
  late final _c = TextEditingController(text: widget.value);
  final _f = FocusNode();
  @override
  void initState() {
    super.initState();
    _f.addListener(() {
      if (!_f.hasFocus) widget.onDone(_c.text);
    });
  }

  @override
  void dispose() {
    _c.dispose();
    _f.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
        controller: _c,
        focusNode: _f,
        enabled: widget.enabled,
        keyboardType: widget.text ? TextInputType.text : const TextInputType.numberWithOptions(decimal: true, signed: true),
        decoration: InputDecoration(labelText: widget.label, suffixText: widget.suffix, isDense: true),
        onSubmitted: widget.onDone,
      );
}

/// Perfil de la barra: automático o uno del catálogo (con búsqueda).
class _ProfileField extends StatelessWidget {
  final String value;
  final void Function(String) onChanged;
  const _ProfileField({super.key, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final names = [for (final p in allProfiles) p.name];
    return Autocomplete<String>(
      initialValue: TextEditingValue(text: value.isEmpty ? 'Automático' : value),
      optionsBuilder: (t) {
        final q = t.text.toUpperCase().replaceAll(' ', '');
        if (q.isEmpty || q == 'AUTOMÁTICO') return ['Automático', ...names.take(40)];
        // primero los que empiezan así («HEA2» → HEA 200… antes que «Inox…»), luego los que lo contienen
        final hit = names.where((n) => n.toUpperCase().replaceAll(' ', '').contains(q)).toList();
        final first = hit.where((n) => n.toUpperCase().replaceAll(' ', '').startsWith(q));
        return ['Automático', ...{...first, ...hit}.take(40)];
      },
      onSelected: (v) => onChanged(v == 'Automático' ? '' : v),
      fieldViewBuilder: (context, c, f, submit) => TextField(
        controller: c,
        focusNode: f,
        decoration: const InputDecoration(labelText: 'Perfil (Automático = lo elige la app)', isDense: true),
        onSubmitted: (v) {
          final p = profileByName(v);
          onChanged(p?.name ?? '');
        },
        onTap: () => c.selection = TextSelection(baseOffset: 0, extentOffset: c.text.length),
      ),
    );
  }
}


class _DrawingPainter extends CustomPainter {
  final StructureDrawing dr;
  final Offset Function(P3) project;
  final ({P3 right, P3 up, P3 fwd}) cam;
  final EditView view;
  final int axis;
  final double planeValue;
  final bool Function(DrawNode) inPlane;
  final double scale;
  final Offset origin;
  final double grid;
  final DrawBar? selBar;
  final int? selNode;
  final Set<DrawBar> selBars;
  final Set<int> selNodes;
  final (StructureDrawing, P3)? ghost;
  final Rect? rect;
  final (P3, P3)? preview;
  final P3? tapStart;
  final P3? hover;
  final int? hoverNode;
  final DrawBar? hoverBar;
  final bool erasing;
  final P3? snapAt;
  final SnapKind snapKind;
  final Offset? loupe;
  final P3? loupeAt;
  final ColorScheme colors;
  final String? font;
  _DrawingPainter({
    this.hoverNode,
    this.hoverBar,
    this.erasing = false,
    this.snapAt,
    this.snapKind = SnapKind.grid,
    this.loupe,
    this.loupeAt,
    this.font,
    required this.dr,
    required this.project,
    required this.cam,
    required this.view,
    required this.axis,
    required this.planeValue,
    required this.inPlane,
    required this.scale,
    required this.origin,
    required this.grid,
    required this.selBar,
    required this.selNode,
    this.selBars = const {},
    this.selNodes = const {},
    this.ghost,
    this.rect,
    required this.preview,
    required this.tapStart,
    required this.hover,
    required this.colors,
  });

  Offset s(double u, double v, [double w = 0]) => project(P3(u, v, w));
  Offset sn(DrawNode n) => project(P3.of(n));
  bool get iso => view == EditView.iso;
  bool get show3 => dr.is3d || iso;

  /// Texto centrado en [at]; con [away] (vector unitario) se aparta de ese
  /// punto lo justo para no pisar la línea.
  void _text(Canvas c, String t, Offset at, {Color? color, double size = 11, bool center = true, Color? bg, Offset? away}) {
    final tp = TextPainter(
      text: TextSpan(text: t, style: TextStyle(color: color ?? colors.onSurface, fontSize: size, fontFamily: font)),
      textDirection: TextDirection.ltr,
    )..layout();
    if (away != null) at += away * (6 + away.dx.abs() * tp.width / 2 + away.dy.abs() * tp.height / 2);
    final o = center ? at - Offset(tp.width / 2, tp.height / 2) : at;
    if (bg != null) {
      c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(o.dx - 2, o.dy - 1, tp.width + 4, tp.height + 2), const Radius.circular(3)),
          Paint()..color = bg);
    }
    tp.paint(c, o);
  }

  /// Rejilla de pantalla en alzado, planta y lateral (los ejes de la pantalla
  /// son ejes del dibujo).
  void _screenGrid(Canvas canvas, Size size) {
    var step = grid;
    while (step * scale < 12) {
      step *= 2;
    }
    final x0 = (0 - origin.dx) / scale, x1 = (size.width - origin.dx) / scale;
    final y1 = origin.dy / scale, y0 = (origin.dy - size.height) / scale;
    Offset at(double x, double y) => Offset(origin.dx + x * scale, origin.dy - y * scale);
    final minor = Paint()
      ..color = colors.outlineVariant.withValues(alpha: 0.35)
      ..strokeWidth = 0.5;
    final major = Paint()
      ..color = colors.outlineVariant.withValues(alpha: 0.8)
      ..strokeWidth = 0.8;
    final majorStep = step >= 1 ? (step * 5) : 1.0;
    for (var x = (x0 / step).floor() * step; x <= x1; x += step) {
      final isMajor = (x / majorStep - (x / majorStep).round()).abs() < 1e-6;
      canvas.drawLine(at(x, y0), at(x, y1), isMajor ? major : minor);
      if (isMajor) _text(canvas, _n(x, x == x.roundToDouble() ? 0 : 1), at(x, y0) + const Offset(0, -10), size: 9, color: colors.outline);
    }
    for (var y = (y0 / step).floor() * step; y <= y1; y += step) {
      final isMajor = (y / majorStep - (y / majorStep).round()).abs() < 1e-6;
      canvas.drawLine(at(x0, y), at(x1, y), isMajor ? major : minor);
      if (isMajor) _text(canvas, _n(y, y == y.roundToDouble() ? 0 : 1), at(x0, y) + const Offset(14, 0), size: 9, color: colors.outline);
    }
    if (view != EditView.plan) {
      // suelo
      canvas.drawLine(at(x0, 0), at(x1, 0), Paint()
        ..color = colors.outline
        ..strokeWidth = 1.5);
    }
  }

  /// Rejilla finita sobre el plano de trabajo en la vista 3D.
  void _planeGrid(Canvas canvas) {
    final axes = [for (var i = 0; i < 3; i++) if (i != axis) i];
    double lo(int a) => dr.nodes.isEmpty ? 0 : dr.nodes.map((n) => n.at(a)).reduce(math.min);
    double hi(int a) => dr.nodes.isEmpty ? 6 : dr.nodes.map((n) => n.at(a)).reduce(math.max);
    final a0 = axes[0], a1 = axes[1];
    final r0 = (math.min(0.0, lo(a0)) - 1, hi(a0) + 1), r1 = (math.min(0.0, lo(a1)) - 1, hi(a1) + 1);
    var step = grid;
    while (step * scale < 10 || ((r0.$2 - r0.$1) / step) > 80 || ((r1.$2 - r1.$1) / step) > 80) {
      step *= 2;
    }
    P3 pt(double x, double y) => const P3(0, 0, 0).withAxis(axis, planeValue).withAxis(a0, x).withAxis(a1, y);
    final minor = Paint()
      ..color = colors.primary.withValues(alpha: 0.10)
      ..strokeWidth = 0.6;
    final major = Paint()
      ..color = colors.primary.withValues(alpha: 0.25)
      ..strokeWidth = 0.8;
    final majorStep = step >= 1 ? step * 5 : 1.0;
    bool isMajor(double x) => (x / majorStep - (x / majorStep).round()).abs() < 1e-6;
    for (var x = (r0.$1 / step).floor() * step; x <= r0.$2; x += step) {
      canvas.drawLine(project(pt(x, r1.$1)), project(pt(x, r1.$2)), isMajor(x) ? major : minor);
    }
    for (var y = (r1.$1 / step).floor() * step; y <= r1.$2; y += step) {
      canvas.drawLine(project(pt(r0.$1, y)), project(pt(r0.$2, y)), isMajor(y) ? major : minor);
    }
  }

  /// Ejes (ancho, altura, fondo) en la esquina inferior izquierda.
  void _gizmo(Canvas canvas, Size size) {
    final o = Offset(30, size.height - 34);
    for (final (a, name, col) in [
      (const P3(1, 0, 0), 'ancho', const Color(0xFFC62828)),
      (const P3(0, 1, 0), 'altura', const Color(0xFF2E7D32)),
      (const P3(0, 0, 1), 'fondo', const Color(0xFF1565C0)),
    ]) {
      final d = Offset(a.dot(cam.right), -a.dot(cam.up)) * 22;
      if (d.distance < 3) continue;
      canvas.drawLine(o, o + d, Paint()
        ..color = col
        ..strokeWidth = 2);
      _text(canvas, name, o + d * 1.35, size: 9, color: col);
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    _scene(canvas, size);
    _gizmo(canvas, size);
    if (loupe != null) _loupe(canvas, size);
  }

  /// Marca del imán: cuadrado = nudo, triángulo = punto medio, aspa = sobre
  /// una barra (queda unida a ella).
  void _snapMark(Canvas canvas, Offset p) {
    final pen = Paint()
      ..color = colors.tertiary
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    switch (snapKind) {
      case SnapKind.node:
        canvas.drawRect(Rect.fromCenter(center: p, width: 16, height: 16), pen);
      case SnapKind.mid:
        canvas.drawPath(
            Path()
              ..moveTo(p.dx, p.dy - 10)
              ..lineTo(p.dx - 9, p.dy + 6)
              ..lineTo(p.dx + 9, p.dy + 6)
              ..close(),
            pen);
      case SnapKind.onBar:
        canvas.drawLine(p + const Offset(-7, -7), p + const Offset(7, 7), pen);
        canvas.drawLine(p + const Offset(-7, 7), p + const Offset(7, -7), pen);
      case SnapKind.grid:
        break;
    }
  }

  /// Lupa táctil: el punto bajo el dedo, ampliado por encima de él, para ver
  /// a qué nudo o barra se va a ajustar sin que lo tape el dedo.
  void _loupe(Canvas canvas, Size size) {
    const r = 62.0, zoom = 2.2;
    final finger = loupe!;
    final target = loupeAt != null ? project(loupeAt!) : finger;
    var c = finger + const Offset(0, -120);
    if (c.dy < r + 8) c = finger + Offset(finger.dx > size.width / 2 ? -130 : 130, 0);
    c = Offset(c.dx.clamp(r + 4, math.max(r + 4, size.width - r - 4)), c.dy.clamp(r + 4, math.max(r + 4, size.height - r - 4)));
    canvas.save();
    canvas.clipPath(Path()..addOval(Rect.fromCircle(center: c, radius: r)));
    canvas.drawCircle(c, r, Paint()..color = colors.surface);
    canvas.translate(c.dx, c.dy);
    canvas.scale(zoom);
    canvas.translate(-target.dx, -target.dy);
    _scene(canvas, size, inLoupe: true);
    canvas.restore();
    final ring = Paint()
      ..color = colors.primary
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    canvas.drawCircle(c, r, ring);
    final cross = Paint()
      ..color = colors.primary.withValues(alpha: 0.6)
      ..strokeWidth = 1;
    canvas.drawLine(c + const Offset(-10, 0), c + const Offset(10, 0), cross);
    canvas.drawLine(c + const Offset(0, -10), c + const Offset(0, 10), cross);
  }

  void _scene(Canvas canvas, Size size, {bool inLoupe = false}) {
    if (iso) {
      _planeGrid(canvas);
    } else {
      _screenGrid(canvas, size);
    }

    // pórticos repetidos (dibujo plano con varios pórticos) vistos de lado, en planta o en 3D
    if (!dr.is3d && dr.frames > 1 && view != EditView.front) {
      final ghostPaint = Paint()
        ..color = colors.outline.withValues(alpha: 0.35)
        ..strokeWidth = 1.5;
      for (var k = 1; k < dr.frames; k++) {
        final w = k * dr.spacing;
        for (final b in dr.bars) {
          final a = dr.nodes[b.a], c = dr.nodes[b.b];
          canvas.drawLine(s(a.u, a.v, a.w + w), s(c.u, c.v, c.w + w), ghostPaint);
        }
      }
    }

    // barras (de la más lejana a la más cercana en 3D)
    final order = [for (var i = 0; i < dr.bars.length; i++) i];
    if (iso) {
      double depth(int i) {
        final b = dr.bars[i];
        final a = dr.nodes[b.a], c = dr.nodes[b.b];
        return P3((a.u + c.u) / 2, (a.v + c.v) / 2, (a.w + c.w) / 2).dot(cam.fwd);
      }

      order.sort((x, y) => depth(y).compareTo(depth(x)));
    }
    if (hoverBar != null && dr.bars.any((x) => identical(x, hoverBar))) {
      canvas.drawLine(sn(dr.nodes[hoverBar!.a]), sn(dr.nodes[hoverBar!.b]), Paint()
        ..color = (erasing ? colors.error : colors.primary).withValues(alpha: 0.22)
        ..strokeWidth = 14
        ..strokeCap = StrokeCap.round);
    }
    if (hoverNode != null && hoverNode! < dr.nodes.length) {
      canvas.drawCircle(sn(dr.nodes[hoverNode!]), 13, Paint()..color = (erasing ? colors.error : colors.primary).withValues(alpha: 0.22));
    }
    for (final i in order) {
      final b = dr.bars[i];
      final a = dr.nodes[b.a], c = dr.nodes[b.b];
      final pa = sn(a), pc = sn(c);
      final active = inPlane(a) && inPlane(c);
      final sel = identical(b, selBar) || selBars.contains(b);
      final col = active ? roleColor(b.role) : roleColor(b.role).withValues(alpha: 0.22);
      if (sel) {
        canvas.drawLine(pa, pc, Paint()
          ..color = colors.primary.withValues(alpha: 0.35)
          ..strokeWidth = 12
          ..strokeCap = StrokeCap.round);
      }
      canvas.drawLine(pa, pc, Paint()
        ..color = col
        ..strokeWidth = !active ? 1.5 : (b.role == MemberRole.baluster || b.role == MemberRole.brace && b.hinged && iso ? 2 : (iso ? 3 : 4))
        ..strokeCap = StrokeCap.round);
      if (!active) continue;
      if (b.hinged) {
        final d = (pc - pa);
        final l = d.distance;
        if (l > 20) {
          final dir = d / l;
          for (final p in [pa + dir * 8, pc - dir * 8]) {
            canvas.drawCircle(p, 3.5, Paint()..color = colors.surface);
            canvas.drawCircle(p, 3.5, Paint()
              ..color = col
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.5);
          }
        }
      }
      // cota de la barra (y perfil fijado)
      final len = dr.barLength(b);
      if (!inLoupe && ((pc - pa).distance > (iso ? 70 : 46) || sel)) {
        final mid = (pa + pc) / 2;
        final d = pc - pa;
        final nrm = d.distance < 1 ? const Offset(0, -1) : Offset(-d.dy, d.dx) / d.distance;
        final label = b.profile.isEmpty ? '${_n(len)} m' : '${_n(len)} m · ${b.profile}';
        _text(canvas, label, mid, away: nrm.dy > 0 ? -nrm : nrm, size: 10.5, color: col, bg: colors.surface.withValues(alpha: 0.85));
      }
    }
    // nudos y apoyos
    for (var i = 0; i < dr.nodes.length; i++) {
      final n = dr.nodes[i];
      final p = sn(n);
      final active = inPlane(n);
      final ink = active ? colors.onSurface : colors.onSurface.withValues(alpha: 0.25);
      final sel = i == selNode || selNodes.contains(i) || selBars.any((b) => b.a == i || b.b == i);
      switch (n.support) {
        case DrawSupport.fixed:
          final r = Rect.fromCenter(center: p + const Offset(0, 4), width: 26, height: 8);
          canvas.drawRect(r, Paint()..color = ink);
          for (var k = 0; k < 5; k++) {
            final x = r.left + k * 6.0;
            canvas.drawLine(Offset(x, r.bottom), Offset(x - 5, r.bottom + 6), Paint()
              ..color = ink
              ..strokeWidth = 1);
          }
        case DrawSupport.pinned:
          final path = Path()
            ..moveTo(p.dx, p.dy)
            ..lineTo(p.dx - 9, p.dy + 13)
            ..lineTo(p.dx + 9, p.dy + 13)
            ..close();
          canvas.drawPath(path, Paint()
            ..color = ink
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6);
          canvas.drawLine(Offset(p.dx - 12, p.dy + 15), Offset(p.dx + 12, p.dy + 15), Paint()
            ..color = ink
            ..strokeWidth = 1.5);
        case DrawSupport.none:
          break;
      }
      if (!active && !sel) continue;
      canvas.drawCircle(p, sel ? 7 : 4.5, Paint()..color = sel ? colors.primary : colors.onSurface);
      canvas.drawCircle(p, sel ? 4 : 2.5, Paint()..color = colors.surface);
      if (!inLoupe && sel && (i == selNode || selNodes.length == 1)) {
        final t = show3 ? '(${_n(n.u)}; ${_n(n.v)}; ${_n(n.w)})' : '(${_n(n.u)}; ${_n(n.v)})';
        _text(canvas, t, p + const Offset(0, -18), bg: colors.surface.withValues(alpha: 0.9));
      }
    }
    // cotas generales en alzado, planta y lateral (de lo que hay en el plano)
    final act = [for (final n in dr.nodes) if (inPlane(n)) n];
    if (!iso && !inLoupe && act.length >= 2) {
      double rx(DrawNode n) => P3.of(n).dot(cam.right);
      double ry(DrawNode n) => P3.of(n).dot(cam.up);
      final ua = act.map(rx).reduce(math.min), ub = act.map(rx).reduce(math.max);
      final top = act.map(ry).reduce(math.max);
      final low = view == EditView.plan ? act.map(ry).reduce(math.min) : math.min(0.0, act.map(ry).reduce(math.min));
      Offset at(double x, double y) => Offset(origin.dx + x * scale, origin.dy - y * scale);
      final y = at(0, low).dy + 34;
      final dim = Paint()
        ..color = colors.tertiary
        ..strokeWidth = 1;
      if (ub - ua > 0.01) {
        canvas.drawLine(Offset(at(ua, 0).dx, y), Offset(at(ub, 0).dx, y), dim);
        for (final u in [ua, ub]) {
          canvas.drawLine(Offset(at(u, 0).dx, y - 5), Offset(at(u, 0).dx, y + 5), dim);
        }
        _text(canvas, '${_n(ub - ua)} m', Offset((at(ua, 0).dx + at(ub, 0).dx) / 2, y + 10), color: colors.tertiary, size: 12);
      }
      if (top - low > 0.01) {
        final x = at(ua, 0).dx - 34;
        canvas.drawLine(Offset(x, at(0, low).dy), Offset(x, at(0, top).dy), dim);
        for (final v in [low, top]) {
          canvas.drawLine(Offset(x - 5, at(0, v).dy), Offset(x + 5, at(0, v).dy), dim);
        }
        _text(canvas, '${_n(top - low)} m', Offset(x, (at(0, low).dy + at(0, top).dy) / 2), color: colors.tertiary, size: 12,
            bg: colors.surface.withValues(alpha: 0.9));
      }
      if (dr.repeated && view == EditView.front) {
        _text(canvas, '× ${dr.frames} pórticos cada ${_n(dr.spacing)} m', Offset((at(ua, 0).dx + at(ub, 0).dx) / 2, y + 26),
            color: colors.tertiary, size: 11);
      }
    }
    // copia que se está pegando
    if (ghost != null) {
      final (f, at) = ghost!;
      final a = f.nodes[f.anchorNode];
      final d = at - P3.of(a);
      final gp = Paint()
        ..color = colors.primary.withValues(alpha: 0.55)
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round;
      for (final b in f.bars) {
        canvas.drawLine(project(P3.of(f.nodes[b.a]) + d), project(P3.of(f.nodes[b.b]) + d), gp);
      }
      for (final n in f.nodes) {
        canvas.drawCircle(project(P3.of(n) + d), 4, Paint()..color = colors.primary.withValues(alpha: 0.7));
      }
      final pa = project(at);
      canvas.drawCircle(pa, 7, Paint()
        ..color = colors.primary
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2);
      _text(canvas, show3 ? '(${_n(at.u)}; ${_n(at.v)}; ${_n(at.w)})' : '(${_n(at.u)}; ${_n(at.v)})', pa + const Offset(0, 20),
          color: colors.primary, bg: colors.surface.withValues(alpha: 0.9));
    }
    if (rect != null) {
      canvas.drawRect(rect!, Paint()..color = colors.primary.withValues(alpha: 0.08));
      canvas.drawRect(rect!, Paint()
        ..color = colors.primary
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1);
    }
    // barra en curso
    final pv = preview ?? (tapStart != null && hover != null ? (tapStart!, hover!) : null);
    if (pv != null) {
      final (a, b) = pv;
      final pa = project(a), pb = project(b);
      canvas.drawLine(pa, pb, Paint()
        ..color = colors.primary
        ..strokeWidth = 3);
      final l = (b - a).length;
      final hz = math.sqrt(math.pow(b.u - a.u, 2) + math.pow(b.w - a.w, 2));
      final ang = show3 ? math.atan2((b.v - a.v).abs(), hz) * 180 / math.pi : math.atan2(b.v - a.v, b.u - a.u) * 180 / math.pi;
      if (!inLoupe) {
        _text(canvas, '${_n(l)} m · ${_n(ang, 0)}°', pb + const Offset(18, -26), color: colors.primary, size: 12,
            bg: colors.surface.withValues(alpha: 0.9), center: false);
      }
    }
    if (tapStart != null) canvas.drawCircle(project(tapStart!), 6, Paint()..color = colors.primary);
    if (hover != null && preview == null) {
      canvas.drawCircle(project(hover!), 3, Paint()..color = colors.primary.withValues(alpha: 0.6));
    }
    if (snapAt != null) _snapMark(canvas, project(snapAt!));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}
