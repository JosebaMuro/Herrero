import 'dart:math' as math;

import 'model.dart';
import 'profiles.dart';

/// Apoyo de un nudo del dibujo.
enum DrawSupport { none, pinned, fixed }

extension DrawSupportLabel on DrawSupport {
  String get label => switch (this) {
        DrawSupport.none => 'Libre',
        DrawSupport.pinned => 'Apoyo articulado',
        DrawSupport.fixed => 'Empotramiento',
      };
}

/// Nudo del dibujo (metros): u = ancho (horizontal en el alzado), v = altura
/// y w = fondo (perpendicular al alzado). Un dibujo plano tiene w = 0 en
/// todos los nudos; con fondo distinto el dibujo es una estructura 3D.
class DrawNode {
  double u, v, w;
  DrawSupport support;
  DrawNode(this.u, this.v, {this.w = 0, this.support = DrawSupport.none});
  DrawNode copy() => DrawNode(u, v, w: w, support: support);
  Map<String, Object?> toJson() => {'u': _r(u), 'v': _r(v), if (w != 0) 'w': _r(w), if (support != DrawSupport.none) 's': support.name};
  static DrawNode fromJson(Map<String, Object?> j) => DrawNode(
        (j['u'] as num?)?.toDouble() ?? 0,
        (j['v'] as num?)?.toDouble() ?? 0,
        w: (j['w'] as num?)?.toDouble() ?? 0,
        support: DrawSupport.values.firstWhere((s) => s.name == j['s'], orElse: () => DrawSupport.none),
      );

  /// Coordenada según el eje (0 = u, 1 = v, 2 = w).
  double at(int axis) => axis == 0 ? u : (axis == 1 ? v : w);
  void set(int axis, double x) {
    if (axis == 0) {
      u = x;
    } else if (axis == 1) {
      v = x;
    } else {
      w = x;
    }
  }

  double dist(double u2, double v2, double w2) => math.sqrt((u - u2) * (u - u2) + (v - v2) * (v - v2) + (w - w2) * (w - w2));
}

/// Barra del dibujo entre dos nudos.
class DrawBar {
  int a, b;
  MemberRole role;

  /// Perfil fijado a mano ('' = lo elige la app).
  String profile;

  /// Articulada en los extremos (solo axil): diagonales, tirantes, barrotes.
  bool hinged;
  DrawBar(this.a, this.b, {required this.role, this.profile = '', bool? hinged}) : hinged = hinged ?? hingedByDefault(role);
  DrawBar copy() => DrawBar(a, b, role: role, profile: profile, hinged: hinged);
  Map<String, Object?> toJson() => {
        'a': a,
        'b': b,
        'r': role.name,
        if (profile.isNotEmpty) 'p': profile,
        if (hinged != hingedByDefault(role)) 'h': hinged,
      };
  static DrawBar fromJson(Map<String, Object?> j) {
    final role = MemberRole.values.firstWhere((r) => r.name == j['r'], orElse: () => MemberRole.beam);
    return DrawBar((j['a'] as num).toInt(), (j['b'] as num).toInt(),
        role: role, profile: j['p'] as String? ?? '', hinged: j['h'] is bool ? j['h'] as bool : null);
  }

  static bool hingedByDefault(MemberRole r) => const {
        MemberRole.brace,
        MemberRole.diagonal,
        MemberRole.strut,
        MemberRole.tie,
        MemberRole.baluster,
      }.contains(r);
}

/// Funciones que puede tener una barra dibujada (en el orden del selector).
const drawRoles = <MemberRole>[
  MemberRole.column,
  MemberRole.beam,
  MemberRole.purlin,
  MemberRole.rafter,
  MemberRole.joist,
  MemberRole.chordTop,
  MemberRole.chordBottom,
  MemberRole.diagonal,
  MemberRole.strut,
  MemberRole.brace,
  MemberRole.tie,
  MemberRole.post,
  MemberRole.handrail,
  MemberRole.rail,
  MemberRole.baluster,
  MemberRole.stringer,
  MemberRole.frame,
  MemberRole.bracket,
];

/// Barras que reciben la carga de cubierta / suelo repartida.
const loadedRoles = {MemberRole.beam, MemberRole.rafter, MemberRole.joist, MemberRole.chordTop, MemberRole.stringer};

/// Estructura dibujada a mano: un pórtico (o plano) en alzado que se repite
/// [frames] veces cada [spacing] metros. Con un solo plano (barandilla, valla,
/// cancela, cartel…) el dibujo es la propia estructura.
class StructureDrawing {
  final List<DrawNode> nodes;
  final List<DrawBar> bars;
  int frames;
  double spacing;

  /// Unir los nudos altos de pórticos consecutivos (correas y vigas de atado).
  bool link;

  /// Cruces de arriostramiento en los vanos extremos.
  bool bracing;

  StructureDrawing({
    List<DrawNode>? nodes,
    List<DrawBar>? bars,
    this.frames = 1,
    this.spacing = 5,
    this.link = true,
    this.bracing = true,
  })  : nodes = nodes ?? [],
        bars = bars ?? [];

  bool get isEmpty => bars.isEmpty;

  /// Estructura 3D: hay nudos a distinto fondo. Entonces el dibujo es la
  /// estructura entera (no se repiten pórticos) y se calcula en el espacio.
  bool get is3d {
    if (nodes.length < 2) return false;
    final w0 = nodes.first.w;
    return nodes.any((n) => (n.w - w0).abs() > 1e-3);
  }

  bool get repeated => frames > 1 && !is3d;

  StructureDrawing copy() => StructureDrawing(
        nodes: [for (final n in nodes) n.copy()],
        bars: [for (final b in bars) b.copy()],
        frames: frames,
        spacing: spacing,
        link: link,
        bracing: bracing,
      );

  Map<String, Object?> toJson() => {
        'nodes': [for (final n in nodes) n.toJson()],
        'bars': [for (final b in bars) b.toJson()],
        'frames': frames,
        'spacing': _r(spacing),
        'link': link,
        'bracing': bracing,
      };

  static StructureDrawing fromJson(Map<String, Object?> j) {
    final d = StructureDrawing(
      nodes: [for (final n in (j['nodes'] as List?) ?? const []) DrawNode.fromJson((n as Map).cast<String, Object?>())],
      bars: [for (final b in (j['bars'] as List?) ?? const []) DrawBar.fromJson((b as Map).cast<String, Object?>())],
      frames: (j['frames'] as num?)?.toInt() ?? 1,
      spacing: (j['spacing'] as num?)?.toDouble() ?? 5,
      link: j['link'] != false,
      bracing: j['bracing'] != false,
    );
    d.bars.removeWhere((b) => b.a < 0 || b.b < 0 || b.a >= d.nodes.length || b.b >= d.nodes.length || b.a == b.b);
    return d;
  }

  double get uMin => nodes.isEmpty ? 0 : nodes.map((n) => n.u).reduce(math.min);
  double get uMax => nodes.isEmpty ? 0 : nodes.map((n) => n.u).reduce(math.max);
  double get vMin => nodes.isEmpty ? 0 : nodes.map((n) => n.v).reduce(math.min);
  double get vMax => nodes.isEmpty ? 0 : nodes.map((n) => n.v).reduce(math.max);
  double get wMin => nodes.isEmpty ? 0 : nodes.map((n) => n.w).reduce(math.min);
  double get wMax => nodes.isEmpty ? 0 : nodes.map((n) => n.w).reduce(math.max);

  double barLength(DrawBar b) {
    final p = nodes[b.a], q = nodes[b.b];
    return p.dist(q.u, q.v, q.w);
  }

  /// Nudo existente a menos de [tol] metros, o -1.
  int nodeAt(double u, double v, {double w = 0, double tol = 0.01}) {
    var best = -1;
    var bd = tol;
    for (var i = 0; i < nodes.length; i++) {
      final d = nodes[i].dist(u, v, w);
      if (d <= bd) {
        bd = d;
        best = i;
      }
    }
    return best;
  }

  /// Añade (o reutiliza) un nudo. Los nudos en el suelo (v ≤ 0) nacen empotrados.
  int addNode(double u, double v, {double w = 0, double tol = 0.01}) {
    final i = nodeAt(u, v, w: w, tol: tol);
    if (i >= 0) return i;
    nodes.add(DrawNode(u, v, w: w, support: v <= 0.001 ? DrawSupport.fixed : DrawSupport.none));
    return nodes.length - 1;
  }

  /// Añade una barra entre dos puntos (fondo [w1] y [w2]); si un extremo cae
  /// sobre otra barra, la parte en dos para que queden unidas en ese nudo.
  DrawBar? addBar(double u1, double v1, double u2, double v2, {MemberRole? role, double tol = 0.01, double w1 = 0, double w2 = 0}) {
    final a = addNode(u1, v1, w: w1, tol: tol);
    final b = addNode(u2, v2, w: w2, tol: tol);
    if (a == b) return null;
    for (final n in [a, b]) {
      _splitAt(n, tol);
    }
    if (bars.any((x) => (x.a == a && x.b == b) || (x.a == b && x.b == a))) return null;
    final bar = DrawBar(a, b, role: role ?? guessRole(nodes[a], nodes[b]));
    bars.add(bar);
    return bar;
  }

  /// Parte las barras que pasan por el nudo [n] (sin acabar en él).
  void _splitAt(int n, double tol) {
    final p = nodes[n];
    for (final bar in [...bars]) {
      if (bar.a == n || bar.b == n) continue;
      final a = nodes[bar.a], b = nodes[bar.b];
      final dx = b.u - a.u, dy = b.v - a.v, dz = b.w - a.w;
      final l2 = dx * dx + dy * dy + dz * dz;
      if (l2 < 1e-9) continue;
      final t = ((p.u - a.u) * dx + (p.v - a.v) * dy + (p.w - a.w) * dz) / l2;
      if (t <= 0.001 || t >= 0.999) continue;
      if (p.dist(a.u + t * dx, a.v + t * dy, a.w + t * dz) > tol) continue;
      final old = bar.b;
      bar.b = n;
      bars.add(DrawBar(n, old, role: bar.role, profile: bar.profile, hinged: bar.hinged));
    }
  }

  /// Quita un nudo y sus barras.
  void removeNode(int i) {
    bars.removeWhere((b) => b.a == i || b.b == i);
    nodes.removeAt(i);
    for (final b in bars) {
      if (b.a > i) b.a--;
      if (b.b > i) b.b--;
    }
  }

  /// Quita una barra y los nudos que se quedan sueltos.
  void removeBar(DrawBar bar) {
    bars.remove(bar);
    for (final n in [bar.a, bar.b]..sort((x, y) => y.compareTo(x))) {
      if (!bars.any((b) => b.a == n || b.b == n)) removeNode(n);
    }
  }

  // -------------------------------------------------------------------------
  // Copiar, pegar y duplicar
  // -------------------------------------------------------------------------

  /// Fragmento con las barras [selBars] (con sus nudos) y los nudos
  /// [selNodes], para el portapapeles. Conserva función, perfil, articulación
  /// y apoyos. Vacío si no hay nada elegido.
  StructureDrawing extract({Iterable<DrawBar> selBars = const [], Iterable<int> selNodes = const []}) {
    final keep = <int>{
      for (final n in selNodes)
        if (n >= 0 && n < nodes.length) n,
    };
    final bs = [for (final b in bars) if (selBars.any((s) => identical(s, b))) b];
    for (final b in bs) {
      keep
        ..add(b.a)
        ..add(b.b);
    }
    final order = keep.toList()..sort();
    final map = {for (var i = 0; i < order.length; i++) order[i]: i};
    return StructureDrawing(
      nodes: [for (final n in order) nodes[n].copy()],
      bars: [for (final b in bs) DrawBar(map[b.a]!, map[b.b]!, role: b.role, profile: b.profile, hinged: b.hinged)],
      frames: frames,
      spacing: spacing,
      link: link,
      bracing: bracing,
    );
  }

  /// Nudo de referencia de un fragmento para colocarlo: el más bajo y, entre
  /// los más bajos, el de delante a la izquierda (el pie de un pilar).
  int get anchorNode {
    if (nodes.isEmpty) return -1;
    var best = 0;
    for (var i = 1; i < nodes.length; i++) {
      final n = nodes[i], b = nodes[best];
      if (n.v < b.v - 1e-6 ||
          ((n.v - b.v).abs() <= 1e-6 && (n.w < b.w - 1e-6 || ((n.w - b.w).abs() <= 1e-6 && n.u < b.u)))) {
        best = i;
      }
    }
    return best;
  }

  /// Pega el fragmento [frag] desplazado ([du], [dv]) metros. Los nudos que
  /// caen sobre uno existente se unen a él (y las barras que pasan por ellos
  /// se parten), así una copia queda unida a la estructura. Un nudo nuevo
  /// conserva el apoyo del original. Devuelve lo pegado para elegirlo.
  ({List<DrawBar> bars, List<int> nodes}) paste(StructureDrawing frag, double du, double dv, {double dw = 0, double tol = 0.005}) {
    final idx = <int>[];
    for (final n in frag.nodes) {
      final u = _r(n.u + du), v = _r(n.v + dv), w = _r(n.w + dw);
      final before = nodes.length;
      final i = addNode(u, v, w: w, tol: tol);
      if (i == before) {
        nodes[i].support = n.support != DrawSupport.none ? n.support : (v <= 0.001 ? DrawSupport.fixed : DrawSupport.none);
      }
      idx.add(i);
    }
    final out = <DrawBar>[];
    for (final b in frag.bars) {
      final a = idx[b.a], c = idx[b.b];
      if (a == c) continue;
      final dup = bars.where((x) => (x.a == a && x.b == c) || (x.a == c && x.b == a));
      if (dup.isNotEmpty) {
        out.add(dup.first);
        continue;
      }
      final nb = DrawBar(a, c, role: b.role, profile: b.profile, hinged: b.hinged);
      bars.add(nb);
      out.add(nb);
    }
    for (final n in {...idx}) {
      _splitAt(n, tol);
    }
    return (bars: out, nodes: {...idx}.toList());
  }

  /// Duplica la selección [copies] veces, cada copia desplazada ([du], [dv],
  /// [dw]) respecto a la anterior (p. ej. un pilar cada 5 m, o un pórtico a
  /// 5 m de fondo). Con [join] une cada nudo alto con su copia: correas en los
  /// nudos de faldón y vigas de atado en el resto (o [joinRole] en todos).
  /// Devuelve la última copia.
  ({List<DrawBar> bars, List<int> nodes}) duplicate(
      {Iterable<DrawBar> selBars = const [],
      Iterable<int> selNodes = const [],
      required double du,
      required double dv,
      double dw = 0,
      int copies = 1,
      bool join = false,
      MemberRole? joinRole}) {
    final frag = extract(selBars: selBars, selNodes: selNodes);
    var last = (bars: <DrawBar>[], nodes: <int>[]);
    if (frag.nodes.isEmpty) return last;
    var prev = [
      for (final n in frag.nodes) nodeAt(n.u, n.v, w: n.w, tol: 0.005),
    ];
    for (var k = 1; k <= copies; k++) {
      last = paste(frag, du * k, dv * k, dw: dw * k);
      if (join) {
        final cur = [
          for (final n in frag.nodes) nodeAt(_r(n.u + du * k), _r(n.v + dv * k), w: _r(n.w + dw * k), tol: 0.005),
        ];
        for (var i = 0; i < cur.length; i++) {
          final a = prev[i], b = cur[i];
          if (a < 0 || b < 0 || a == b) continue;
          // solo los nudos altos (no los pies apoyados)
          if (nodes[a].support != DrawSupport.none && nodes[b].support != DrawSupport.none) continue;
          if (bars.any((x) => (x.a == a && x.b == b) || (x.a == b && x.b == a))) continue;
          // en los nudos de faldón, correas; en el resto, vigas de atado
          final roof = barsAt(a).any((x) => x.role == MemberRole.rafter || x.role == MemberRole.chordTop);
          bars.add(DrawBar(a, b, role: joinRole ?? (roof ? MemberRole.purlin : MemberRole.tie)));
        }
        prev = cur;
      }
    }
    return last;
  }

  /// Quita a la vez varias barras y nudos (y los nudos que se quedan sueltos).
  void removeSelection({Iterable<DrawBar> selBars = const [], Iterable<int> selNodes = const []}) {
    final gone = [for (final b in bars) if (selBars.any((s) => identical(s, b))) b];
    final ends = {for (final b in gone) ...[b.a, b.b]};
    bars.removeWhere((b) => gone.any((g) => identical(g, b)));
    final drop = <int>{
      for (final n in selNodes)
        if (n >= 0 && n < nodes.length) n,
      for (final n in ends)
        if (!bars.any((b) => b.a == n || b.b == n)) n,
    }.toList()
      ..sort((x, y) => y.compareTo(x));
    for (final n in drop) {
      removeNode(n);
    }
  }

  /// Barras y nudos cuyos nudos cumplen [inside]. Una barra entra si sus dos
  /// extremos están dentro (p. ej. un rectángulo de selección en pantalla).
  ({List<DrawBar> bars, List<int> nodes}) where(bool Function(DrawNode n) inside) {
    final ns = [for (var i = 0; i < nodes.length; i++) if (inside(nodes[i])) i];
    final set = ns.toSet();
    return (bars: [for (final b in bars) if (set.contains(b.a) && set.contains(b.b)) b], nodes: ns);
  }

  /// Convierte un pórtico plano que se repite en la estructura 3D completa:
  /// copia el pórtico a cada separación y añade correas (en los nudos de los
  /// faldones), vigas de atado y cruces de San Andrés en los vanos extremos.
  void expandTo3d() {
    if (is3d || frames <= 1 || nodes.isEmpty) {
      frames = 1;
      return;
    }
    final n0 = nodes.length;
    final b0 = [...bars];
    final roofRoles = {MemberRole.rafter, MemberRole.chordTop};
    final explicitRoof = b0.any((b) => roofRoles.contains(b.role));
    final k = frames;
    final sp = spacing;
    final degree = List<int>.filled(n0, 0);
    for (final b in b0) {
      degree[b.a]++;
      degree[b.b]++;
    }
    for (var f = 1; f < k; f++) {
      for (var i = 0; i < n0; i++) {
        final n = nodes[i];
        nodes.add(DrawNode(n.u, n.v, w: _r(f * sp), support: n.support));
      }
      for (final b in b0) {
        bars.add(DrawBar(b.a + f * n0, b.b + f * n0, role: b.role, profile: b.profile, hinged: b.hinged));
      }
    }
    if (link) {
      for (var i = 0; i < n0; i++) {
        if (nodes[i].support != DrawSupport.none || degree[i] == 0) continue;
        final at = [for (final b in b0) if (b.a == i || b.b == i) b];
        final roof = at.any((b) => roofRoles.contains(b.role) || (!explicitRoof && b.role == MemberRole.beam && nodes[i].v > 0.5));
        for (var f = 0; f + 1 < k; f++) {
          bars.add(DrawBar(i + f * n0, i + (f + 1) * n0, role: roof ? MemberRole.purlin : MemberRole.tie));
        }
      }
    }
    if (bracing && k >= 3) {
      final u0 = uMin, u1 = uMax;
      for (final f in {0, k - 2}) {
        for (final b in b0) {
          final roof = roofRoles.contains(b.role) || (!explicitRoof && b.role == MemberRole.beam);
          final edgeCol = b.role == MemberRole.column &&
              ((nodes[b.a].u - u0).abs() < 0.05 || (nodes[b.a].u - u1).abs() < 0.05);
          if (!roof && !edgeCol) continue;
          final a0 = b.a + f * n0, b1 = b.b + (f + 1) * n0, bb0 = b.b + f * n0, a1 = b.a + (f + 1) * n0;
          bars.add(DrawBar(a0, b1, role: MemberRole.brace, hinged: true));
          bars.add(DrawBar(bb0, a1, role: MemberRole.brace, hinged: true));
        }
      }
    }
    frames = 1;
  }

  /// Plantilla 3D: nave completa con pórticos, correas y cruces.
  static StructureDrawing gable3d({double span = 12, double eave = 5, double slopePct = 10, int frames = 5, double spacing = 5}) {
    final d = gable(span: span, eave: eave, slopePct: slopePct, frames: frames, spacing: spacing);
    d.expandTo3d();
    return d;
  }

  /// Cambia la longitud de una barra moviendo su extremo b (o el que no esté apoyado).
  void setBarLength(DrawBar bar, double len) {
    if (len <= 0.01) return;
    final fixedA = nodes[bar.b].support != DrawSupport.none && nodes[bar.a].support == DrawSupport.none;
    final from = nodes[fixedA ? bar.b : bar.a], to = nodes[fixedA ? bar.a : bar.b];
    final l = barLength(bar);
    if (l < 1e-6) return;
    final k = len / l;
    to
      ..u = from.u + (to.u - from.u) * k
      ..v = from.v + (to.v - from.v) * k
      ..w = from.w + (to.w - from.w) * k;
  }

  /// Barras unidas a un nudo.
  List<DrawBar> barsAt(int n) => [for (final b in bars) if (b.a == n || b.b == n) b];

  /// Parte una barra en [parts] tramos iguales (2 = por la mitad). Devuelve
  /// los tramos (el primero es la barra original acortada) y los nudos nuevos.
  ({List<DrawBar> bars, List<int> nodes}) splitBar(DrawBar bar, [int parts = 2]) {
    if (parts < 2 || !bars.any((b) => identical(b, bar))) return (bars: [bar], nodes: <int>[]);
    final a = nodes[bar.a], b = nodes[bar.b];
    final out = <DrawBar>[bar];
    final added = <int>[];
    final end = bar.b;
    var prev = bar;
    for (var k = 1; k < parts; k++) {
      final t = k / parts;
      nodes.add(DrawNode(a.u + (b.u - a.u) * t, a.v + (b.v - a.v) * t, w: a.w + (b.w - a.w) * t));
      final n = nodes.length - 1;
      added.add(n);
      prev.b = n;
      final next = DrawBar(n, end, role: bar.role, profile: bar.profile, hinged: bar.hinged);
      bars.add(next);
      out.add(next);
      prev = next;
    }
    return (bars: out, nodes: added);
  }

  /// Mueve los nudos [ns] el desplazamiento (du, dv, dw) y funde con los nudos
  /// que no se movían los que caigan encima (quedan unidos). Devuelve el nuevo
  /// índice de cada nudo movido (los índices cambian al fundir).
  Map<int, int> moveNodes(Iterable<int> ns, double du, double dv, {double dw = 0, double tol = 0.005}) {
    final moved = {for (final n in ns) if (n >= 0 && n < nodes.length) n};
    for (final n in moved) {
      nodes[n]
        ..u += du
        ..v += dv
        ..w += dw;
    }
    // nudo movido -> nudo fijo sobre el que cae
    final into = <int, int>{};
    for (final n in moved) {
      final p = nodes[n];
      for (var i = 0; i < nodes.length; i++) {
        if (moved.contains(i)) continue;
        if (nodes[i].dist(p.u, p.v, p.w) < tol) {
          into[n] = i;
          break;
        }
      }
    }
    final ids = {for (final n in moved) n: n};
    for (final e in into.entries) {
      for (final b in bars) {
        if (b.a == e.key) b.a = e.value;
        if (b.b == e.key) b.b = e.value;
      }
      if (nodes[e.key].support != DrawSupport.none && nodes[e.value].support == DrawSupport.none) {
        nodes[e.value].support = nodes[e.key].support;
      }
      ids[e.key] = e.value;
    }
    bars.removeWhere((b) => b.a == b.b);
    final seen = <String>{};
    bars.removeWhere((b) => !seen.add(b.a < b.b ? '${b.a}-${b.b}' : '${b.b}-${b.a}'));
    // quita los nudos fundidos (de mayor a menor) y renumera
    final gone = into.keys.toList()..sort((x, y) => y.compareTo(x));
    for (final g in gone) {
      nodes.removeAt(g);
      for (final b in bars) {
        if (b.a > g) b.a--;
        if (b.b > g) b.b--;
      }
      ids.updateAll((k, v) => v > g ? v - 1 : v);
    }
    // los extremos que caen a media barra la parten (quedan unidos)
    for (final n in {...ids.values}) {
      _splitAt(n, tol);
    }
    return ids;
  }

  /// Problemas que impiden calcular (texto para el usuario).
  List<String> problems() {
    final out = <String>[];
    if (bars.isEmpty) out.add('Dibuja al menos una barra.');
    if (!nodes.any((n) => n.support != DrawSupport.none)) {
      out.add('Marca al menos un apoyo (nudo apoyado en el suelo o en la obra).');
    }
    if (frames < 1) out.add('El número de pórticos debe ser 1 o más.');
    if (frames > 1 && spacing <= 0.1) out.add('La separación entre pórticos debe ser mayor de 0,1 m.');
    // grupos de barras sin conexión con ningún apoyo
    final seen = <int>{};
    final stack = [for (var i = 0; i < nodes.length; i++) if (nodes[i].support != DrawSupport.none) i];
    seen.addAll(stack);
    while (stack.isNotEmpty) {
      final n = stack.removeLast();
      for (final b in barsAt(n)) {
        final o = b.a == n ? b.b : b.a;
        if (seen.add(o)) stack.add(o);
      }
    }
    final loose = bars.where((b) => !seen.contains(b.a)).length;
    if (loose > 0) out.add('Hay $loose barra(s) sin unión con ningún apoyo.');
    return out;
  }

  /// Función probable de una barra según su inclinación y posición.
  MemberRole guessRole(DrawNode a, DrawNode b) {
    final dx = math.sqrt(math.pow(b.u - a.u, 2) + math.pow(b.w - a.w, 2)), dy = (b.v - a.v).abs();
    if (dx < 0.2 * dy) return MemberRole.column;
    if (dy < 0.05 * dx) return MemberRole.beam;
    final slope = dy / math.max(dx, 1e-6);
    if (slope <= 0.6 && math.min(a.v, b.v) > 0.5) return MemberRole.rafter;
    return MemberRole.brace;
  }

  // -------------------------------------------------------------------------
  // Plantillas
  // -------------------------------------------------------------------------

  /// Pórtico a dos aguas (nave).
  static StructureDrawing gable({double span = 12, double eave = 5, double slopePct = 10, int frames = 5, double spacing = 5}) {
    final d = StructureDrawing(frames: frames, spacing: spacing);
    final ridge = eave + span / 2 * slopePct / 100;
    d.addBar(0, 0, 0, eave, role: MemberRole.column);
    d.addBar(span, 0, span, eave, role: MemberRole.column);
    d.addBar(0, eave, span / 2, ridge, role: MemberRole.rafter);
    d.addBar(span / 2, ridge, span, eave, role: MemberRole.rafter);
    return d;
  }

  /// Marquesina / porche a un agua.
  static StructureDrawing canopy({double width = 5, double high = 2.6, double low = 2.4, int frames = 3, double spacing = 2.75}) {
    final d = StructureDrawing(frames: frames, spacing: spacing);
    d.addBar(0, 0, 0, high, role: MemberRole.column);
    d.addBar(width, 0, width, low, role: MemberRole.column);
    d.addBar(0, high, width, low, role: MemberRole.rafter);
    return d;
  }

  /// Entreplanta / plataforma con vigas sobre pilares.
  static StructureDrawing platform({double span = 6, double height = 3, int frames = 3, double spacing = 4}) {
    final d = StructureDrawing(frames: frames, spacing: spacing);
    d.addBar(0, 0, 0, height, role: MemberRole.column);
    d.addBar(span, 0, span, height, role: MemberRole.column);
    d.addBar(0, height, span, height, role: MemberRole.beam);
    return d;
  }

  /// Cercha tipo Pratt sobre dos apoyos (un plano, se repite).
  static StructureDrawing truss({double span = 10, double depth = 1.2, int panels = 6, int frames = 4, double spacing = 5}) {
    final d = StructureDrawing(frames: frames, spacing: spacing);
    final w = span / panels;
    for (var i = 0; i < panels; i++) {
      d.addBar(i * w, 0, (i + 1) * w, 0, role: MemberRole.chordBottom);
      d.addBar(i * w, depth, (i + 1) * w, depth, role: MemberRole.chordTop);
    }
    for (var i = 0; i <= panels; i++) {
      d.addBar(i * w, 0, i * w, depth, role: MemberRole.strut);
    }
    for (var i = 0; i < panels; i++) {
      final left = i < panels / 2;
      d.addBar(i * w, left ? depth : 0, (i + 1) * w, left ? 0 : depth, role: MemberRole.diagonal);
    }
    d.nodes[d.nodeAt(0, 0)].support = DrawSupport.pinned;
    d.nodes[d.nodeAt(span, 0)].support = DrawSupport.pinned;
    return d;
  }

  /// Barandilla en un plano: montantes, pasamanos, larguero y barrotes.
  static StructureDrawing railing({double length = 3, double height = 1.1, double postEvery = 1.5}) {
    final d = StructureDrawing(frames: 1, spacing: 1, link: false, bracing: false);
    final np = math.max(1, (length / postEvery).ceil());
    final w = length / np;
    for (var i = 0; i <= np; i++) {
      d.addBar(i * w, 0, i * w, height, role: MemberRole.post);
    }
    for (var i = 0; i < np; i++) {
      d.addBar(i * w, height, (i + 1) * w, height, role: MemberRole.handrail);
      d.addBar(i * w, 0.1, (i + 1) * w, 0.1, role: MemberRole.rail);
      final nb = math.max(1, (w / 0.11).floor());
      for (var k = 1; k < nb; k++) {
        final u = i * w + w * k / nb;
        d.addBar(u, 0.1, u, height, role: MemberRole.baluster);
      }
    }
    return d;
  }

  // -------------------------------------------------------------------------
  // Del diseño calculado al dibujo (para retocar una estructura ya hecha)
  // -------------------------------------------------------------------------

  /// Toma el primer pórtico (o el alzado) del diseño como dibujo editable.
  /// Los perfiles calculados quedan fijados en las barras.
  static StructureDrawing fromDesign(Design d) {
    if (d.spec.drawing != null) return d.spec.drawing!.copy();
    final ms = d.members;
    if (ms.isEmpty) return StructureDrawing();
    bool near(double a, double b) => (a - b).abs() <= 0.02;
    // ¿pórticos repetidos a lo largo de x? (plano y-z)
    final fx = [...d.frameX]..sort();
    if (fx.length >= 2) {
      final x0 = fx.first;
      final inFrame = ms.where((m) => near(m.a.x, x0) && near(m.b.x, x0) && (m.b - m.a).length > 0.05).toList();
      final ys = {for (final m in inFrame) ...[m.a.y, m.b.y]};
      if (inFrame.length >= 2 && ys.isNotEmpty && ys.reduce(math.max) - ys.reduce(math.min) > 0.5) {
        final out = StructureDrawing(frames: fx.length, spacing: (fx.last - fx.first) / (fx.length - 1));
        for (final m in inFrame) {
          out._addMember(m.a.y, m.a.z, m.b.y, m.b.z, m);
        }
        out.connectLoose();
        out._markGround();
        return out;
      }
    }
    // alzado en el plano x-z (barandillas, vallas, carteles…)
    final counts = <double, int>{};
    for (final m in ms) {
      if (near(m.a.y, m.b.y)) {
        final y = (m.a.y * 50).roundToDouble() / 50;
        counts[y] = (counts[y] ?? 0) + 1;
      }
    }
    if (counts.isEmpty) return StructureDrawing();
    final y0 = counts.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
    final out = StructureDrawing(frames: 1, spacing: 1, link: false, bracing: false);
    for (final m in ms) {
      if (near(m.a.y, y0) && near(m.b.y, y0) && (m.b - m.a).length > 0.05) {
        out._addMember(m.a.x, m.a.z, m.b.x, m.b.z, m);
      }
    }
    out.connectLoose();
    out._markGround();
    return out;
  }

  /// Une los extremos sueltos que quedan cerca de otra barra (en los diseños
  /// calculados las barras se dibujan por sus caras y no siempre se tocan):
  /// el nudo se lleva a la barra más cercana, que se parte en ese punto.
  void connectLoose({double tol = 0.3}) {
    for (var pass = 0; pass < 2 * nodes.length + 2; pass++) {
      var changed = false;
      for (var n = 0; n < nodes.length; n++) {
        if (barsAt(n).length != 1) continue;
        final p = nodes[n];
        final own = barsAt(n).single;
        final other = own.a == n ? own.b : own.a;
        DrawBar? best;
        var bd = tol, bt = 0.0;
        for (final b in bars) {
          if (b.a == n || b.b == n || b.a == other || b.b == other) continue;
          final a = nodes[b.a], c = nodes[b.b];
          final dx = c.u - a.u, dy = c.v - a.v;
          final l2 = dx * dx + dy * dy;
          if (l2 < 1e-9) continue;
          final t = (((p.u - a.u) * dx + (p.v - a.v) * dy) / l2).clamp(0.0, 1.0);
          final d = math.sqrt(math.pow(a.u + t * dx - p.u, 2) + math.pow(a.v + t * dy - p.v, 2));
          if (d < bd) {
            bd = d;
            best = b;
            bt = t;
          }
        }
        if (best == null) continue;
        final a = nodes[best.a], c = nodes[best.b];
        final l = barLength(best);
        const endTol = 0.08;
        if (bt * l <= endTol || (1 - bt) * l <= endTol) {
          // cerca de un extremo: se funde con ese nudo
          final into = bt * l <= endTol ? best.a : best.b;
          for (final b in bars) {
            if (b.a == n) b.a = into;
            if (b.b == n) b.b = into;
          }
          bars.removeWhere((b) => b.a == b.b);
          removeNode(n);
        } else {
          p
            ..u = _r(a.u + (c.u - a.u) * bt)
            ..v = _r(a.v + (c.v - a.v) * bt);
          _splitAt(n, 2e-3);
        }
        changed = true;
        break;
      }
      if (!changed) return;
    }
  }

  void _addMember(double u1, double v1, double u2, double v2, Member m) {
    final a = addNode(_r(u1), _r(v1), tol: 0.02);
    final b = addNode(_r(u2), _r(v2), tol: 0.02);
    if (a == b || bars.any((x) => (x.a == a && x.b == b) || (x.a == b && x.b == a))) return;
    final role = drawRoles.contains(m.role) ? m.role : (m.role == MemberRole.gablePost ? MemberRole.column : MemberRole.beam);
    bars.add(DrawBar(a, b, role: role, profile: m.profile.name));
  }

  void _markGround() {
    if (nodes.isEmpty) return;
    final low = vMin;
    for (final n in nodes) {
      if (n.v <= low + 0.02 && barsAt(nodes.indexOf(n)).any((b) => b.role != MemberRole.rail && b.role != MemberRole.chordBottom)) {
        n.support = DrawSupport.fixed;
      }
    }
    if (!nodes.any((n) => n.support != DrawSupport.none)) {
      for (final n in nodes) {
        if (n.v <= low + 0.02) n.support = DrawSupport.pinned;
      }
    }
  }

  /// Perfil fijado de una barra (null = automático o desconocido).
  SteelProfile? fixedProfile(DrawBar b) => b.profile.isEmpty ? null : profileByName(b.profile);
}

double _r(double v) => (v * 1000).roundToDouble() / 1000;
