// Prontuario completo de perfiles, barras y chapas de acero para estructura
// metálica: todas las series comerciales habituales con sus propiedades y las
// formas en que la gente las nombra.
//
// Las series de cálculo de siempre (IPE, HEB, UPN, tubo, angular, redondo,
// pletina) siguen en profiles.dart: son entre las que la app elige sola.
// Aquí se añaden el resto de tamaños y series (HEA, HEM, IPN, UPE, angulares
// desiguales, T, cuadradillo, llantas, conformados C/Z/omega…) para que el
// usuario pueda pedirlas por su nombre y la app las calcule.
//
// Propiedades: las de las series laminadas se calculan con la geometría del
// prontuario (canto, ala, espesores y radio de acuerdo), con acuerdos
// incluidos; los conformados en frío, por la línea media del espesor. Se
// comprueban frente a los valores tabulados de IPE/HEB/UPN (diferencia < 3 %).
import 'dart:math' as math;

import 'profiles.dart';

part 'steel_sections_more.dart';

/// Forma de la sección (para el dibujo y la descripción).
enum SectionShape { i, h, u, l, t, shs, rhs, chs, round, square, flat, c, z, omega, rail, truss }

/// Serie comercial de perfiles.
class SectionSeries {
  final String id;
  final String name;
  final String title;
  final SectionShape shape;
  final String norm;
  final String description;

  /// Formas de nombrarla (minúsculas, sin tildes).
  final List<String> aka;
  final List<String> uses;
  final List<SteelProfile> profiles;
  const SectionSeries(this.id, this.name, this.title, this.shape, this.norm, this.description, this.aka, this.uses,
      this.profiles);

  /// Grupo para filtrar («vigas», «tubos», «conformados»…): ver [sectionGroups].
  String get group => _groupOf[id] ?? 'otros';

  /// «IPE 80 … IPE 600 (6,0–122 kg/m)».
  String get range {
    if (profiles.isEmpty) return '';
    String kg(double v) => v.toStringAsFixed(v < 10 ? 1 : 0).replaceAll('.', ',');
    final w = profiles.map((p) => p.kgm).toList()..sort();
    return '${profiles.first.name} … ${profiles.last.name} (${kg(w.first)}–${kg(w.last)} kg/m)';
  }
}

// ---------------------------------------------------------------------------
// Cálculo de propiedades a partir de la geometría
// ---------------------------------------------------------------------------

/// Rectángulo de la sección: y vertical (flexión fuerte), z horizontal (mm).
class _R {
  final double y0, y1, z0, z1;
  const _R(this.y0, this.y1, this.z0, this.z1);
  double get a => (y1 - y0) * (z1 - z0);
  double get yc => (y0 + y1) / 2;
  double get zc => (z0 + z1) / 2;
}

/// Área concentrada (acuerdos de laminación): área y posición.
class _P {
  final double a, y, z;
  const _P(this.a, this.y, this.z);
}

/// Propiedades de una sección hecha de rectángulos y áreas puntuales:
/// (área cm², Iy cm⁴, Wpl,y cm³, Iz cm⁴, kg/m).
(double, double, double, double, double) _props(List<_R> rs, [List<_P> ps = const []]) {
  var a = 0.0, sy = 0.0, sz = 0.0;
  for (final r in rs) {
    a += r.a;
    sy += r.a * r.yc;
    sz += r.a * r.zc;
  }
  for (final p in ps) {
    a += p.a;
    sy += p.a * p.y;
    sz += p.a * p.z;
  }
  final yc = sy / a, zc = sz / a;
  var iy = 0.0, iz = 0.0;
  for (final r in rs) {
    final h = r.y1 - r.y0, b = r.z1 - r.z0;
    iy += b * h * h * h / 12 + r.a * math.pow(r.yc - yc, 2);
    iz += h * b * b * b / 12 + r.a * math.pow(r.zc - zc, 2);
  }
  for (final p in ps) {
    iy += p.a * math.pow(p.y - yc, 2);
    iz += p.a * math.pow(p.z - zc, 2);
  }
  // eje neutro plástico: la recta horizontal que parte el área en dos
  double below(double y) {
    var s = 0.0;
    for (final r in rs) {
      if (y > r.y0) s += (math.min(y, r.y1) - r.y0) * (r.z1 - r.z0);
    }
    for (final p in ps) {
      if (p.y < y) s += p.a;
    }
    return s;
  }

  var lo = rs.map((r) => r.y0).reduce(math.min), hi = rs.map((r) => r.y1).reduce(math.max);
  for (var k = 0; k < 60; k++) {
    final m = (lo + hi) / 2;
    if (below(m) < a / 2) {
      lo = m;
    } else {
      hi = m;
    }
  }
  final yp = (lo + hi) / 2;
  var wpl = 0.0;
  for (final r in rs) {
    final b = r.z1 - r.z0;
    // parte bajo yp y parte sobre yp
    final d0 = math.min(yp, r.y1) - r.y0;
    if (d0 > 0) wpl += b * d0 * (yp - (r.y0 + d0 / 2));
    final u0 = r.y1 - math.max(yp, r.y0);
    if (u0 > 0) wpl += b * u0 * ((r.y1 - u0 / 2) - yp);
  }
  for (final p in ps) {
    wpl += p.a * (p.y - yp).abs();
  }
  return (a / 100, iy / 1e4, wpl / 1e3, iz / 1e4, a * 7850 / 1e6);
}

/// Área y distancia al vértice del centro de gravedad de un acuerdo de radio r.
const double _fillet = 1 - math.pi / 4;
double _fc(double r) => r * (10 - 3 * math.pi) / (12 - 3 * math.pi);

String _n(double v) => v.toStringAsFixed(v % 1 == 0 ? 0 : 1);

SteelProfile _mk(String name, ProfileFamily f, double h, double b, double tw, double tf,
    (double, double, double, double, double) p) {
  final (a, iy, wpl, iz, kg) = p;
  return SteelProfile(name: name, family: f, h: h, b: b, tw: tw, tf: tf, area: a, iy: iy, wply: wpl, iz: iz, kgm: kg);
}

/// Doble T o H laminado con acuerdos de radio [r].
SteelProfile iSection(String name, ProfileFamily f, double h, double b, double tw, double tf, double r) {
  final y = h / 2;
  final c = _fc(r);
  return _mk(name, f, h, b, tw, tf, _props([
    _R(y - tf, y, -b / 2, b / 2),
    _R(-y, -y + tf, -b / 2, b / 2),
    _R(-y + tf, y - tf, -tw / 2, tw / 2),
  ], [
    for (final sy in [-1, 1])
      for (final sz in [-1, 1]) _P(_fillet * r * r, sy * (y - tf - c), sz * (tw / 2 + c)),
  ]));
}

/// U laminada (UPN con el espesor medio del ala, UPE de alas paralelas).
SteelProfile uSection(String name, double h, double b, double tw, double tf, double r) {
  final y = h / 2;
  final c = _fc(r);
  return _mk(name, ProfileFamily.upn, h, b, tw, tf, _props([
    _R(y - tf, y, 0, b),
    _R(-y, -y + tf, 0, b),
    _R(-y + tf, y - tf, 0, tw),
  ], [
    for (final sy in [-1, 1]) _P(_fillet * r * r, sy * (y - tf - c), tw + c),
  ]));
}

/// Angular: propiedades respecto al eje paralelo al ala corta (Iy, para la
/// flexión) y al eje principal de menor inercia (Iz = Iv, el que manda en el
/// pandeo). [r] es el radio del acuerdo interior (0 en chapa plegada).
(double, double, double, double, double) _angleProps(double h, double b, double t, double r) {
  final c = _fc(r);
  final rs = [_R(0, h, 0, t), _R(0, t, t, b)];
  final ps = [if (r > 0) _P(_fillet * r * r, t + c, t + c)];
  final (a, iy, wpl, iz, kg) = _props(rs, ps);
  // producto de inercia respecto al centro de gravedad
  var area = 0.0, sy = 0.0, sz = 0.0;
  for (final x in rs) {
    area += x.a;
    sy += x.a * x.yc;
    sz += x.a * x.zc;
  }
  for (final x in ps) {
    area += x.a;
    sy += x.a * x.y;
    sz += x.a * x.z;
  }
  final yc = sy / area, zc = sz / area;
  var iyz = 0.0;
  for (final x in rs) {
    iyz += x.a * (x.yc - yc) * (x.zc - zc);
  }
  for (final x in ps) {
    iyz += x.a * (x.y - yc) * (x.z - zc);
  }
  iyz /= 1e4;
  final iv = (iy + iz) / 2 - math.sqrt(math.pow((iy - iz) / 2, 2) + iyz * iyz);
  return (a, iy, wpl, iv, kg);
}

/// Angular de alas desiguales h x b x t (ala larga vertical).
SteelProfile lSection(double h, double b, double t) =>
    _mk('L ${_n(h)}x${_n(b)}x${_n(t)}', ProfileFamily.angle, h, b, t, t, _angleProps(h, b, t, t));

/// Angular de alas iguales calculado por geometría (tamaños fuera de la serie de cálculo).
SteelProfile lEqual(double b, double t) =>
    _mk('L ${_n(b)}x${_n(t)}', ProfileFamily.angle, b, b, t, t, _angleProps(b, b, t, t));

/// T laminada de alas iguales (EN 10055): canto = ala = b, espesor t.
SteelProfile tSection(double b, double t) => _mk('T ${_n(b)}x${_n(t)}', ProfileFamily.angle, b, b, t, t, _props([
      _R(b - t, b, -b / 2, b / 2),
      _R(0, b - t, -t / 2, t / 2),
    ]));

/// Cuadradillo macizo de lado [a].
SteelProfile squareBar(double a) => _mk('Cuadradillo ${_n(a)}', ProfileFamily.flat, a, a, a, a, _props([
      _R(-a / 2, a / 2, -a / 2, a / 2),
    ]));

/// Correa C de chapa plegada h x b x labio c x espesor t (línea media).
SteelProfile cSection(double h, double b, double c, double t) {
  final y = h / 2;
  return _mk('C ${_n(h)}x${_n(b)}x${_n(c)}x${_n(t)}', ProfileFamily.upn, h, b, t, t, _props([
    _R(-y, y, 0, t), // alma
    _R(y - t, y, t, b), // ala superior
    _R(-y, -y + t, t, b), // ala inferior
    _R(y - c, y - t, b - t, b), // labio superior
    _R(-y + t, -y + c, b - t, b), // labio inferior
  ]));
}

/// Correa Z de chapa plegada (alas en sentidos opuestos).
SteelProfile zSection(double h, double b, double c, double t) {
  final y = h / 2;
  return _mk('Z ${_n(h)}x${_n(b)}x${_n(c)}x${_n(t)}', ProfileFamily.upn, h, b, t, t, _props([
    _R(-y, y, -t / 2, t / 2),
    _R(y - t, y, t / 2, b - t / 2),
    _R(-y, -y + t, -b + t / 2, -t / 2),
    _R(y - c, y - t, b - t / 2 - t, b - t / 2),
    _R(-y + t, -y + c, -b + t / 2, -b + t / 2 + t),
  ]));
}

/// Omega (sombrero) de chapa plegada: alto h, cabeza b, alas f, espesor t.
SteelProfile omegaSection(double h, double b, double f, double t) =>
    _mk('Omega ${_n(h)}x${_n(b)}x${_n(t)}', ProfileFamily.upn, h, b + 2 * f, t, t, _props([
      _R(h - t, h, -b / 2, b / 2), // cabeza
      _R(0, h - t, -b / 2, -b / 2 + t), // almas
      _R(0, h - t, b / 2 - t, b / 2),
      _R(0, t, -b / 2 - f, -b / 2), // alas
      _R(0, t, b / 2, b / 2 + f),
    ]));

// ---------------------------------------------------------------------------
// Datos de las series (dimensiones de prontuario, mm)
// ---------------------------------------------------------------------------

/// HEA (EN 10365): h, b, tw, tf, r.
const _hea = <(int, double, double, double, double, double)>[
  (100, 96, 100, 5, 8, 12), (120, 114, 120, 5, 8, 12), (140, 133, 140, 5.5, 8.5, 12), (160, 152, 160, 6, 9, 15),
  (180, 171, 180, 6, 9.5, 15), (200, 190, 200, 6.5, 10, 18), (220, 210, 220, 7, 11, 18), (240, 230, 240, 7.5, 12, 21),
  (260, 250, 260, 7.5, 12.5, 24), (280, 270, 280, 8, 13, 24), (300, 290, 300, 8.5, 14, 27), (320, 310, 300, 9, 15.5, 27),
  (340, 330, 300, 9.5, 16.5, 27), (360, 350, 300, 10, 17.5, 27), (400, 390, 300, 11, 19, 27), (450, 440, 300, 11.5, 21, 27),
  (500, 490, 300, 12, 23, 27), (550, 540, 300, 12.5, 24, 27), (600, 590, 300, 13, 25, 27), (650, 640, 300, 13.5, 26, 27),
  (700, 690, 300, 14.5, 27, 27), (800, 790, 300, 15, 28, 30), (900, 890, 300, 16, 30, 30), (1000, 990, 300, 16.5, 31, 30),
];

/// HEB que faltan en la serie de cálculo.
const _hebExtra = <(int, double, double, double, double, double)>[
  (320, 320, 300, 11.5, 20.5, 27), (360, 360, 300, 12.5, 22.5, 27), (450, 450, 300, 14, 26, 27),
  (500, 500, 300, 14.5, 28, 27), (550, 550, 300, 15, 29, 27), (600, 600, 300, 15.5, 30, 27),
  (650, 650, 300, 16, 31, 27), (700, 700, 300, 17, 32, 27), (800, 800, 300, 17.5, 33, 30),
  (900, 900, 300, 18.5, 35, 30), (1000, 1000, 300, 19, 36, 30),
];

/// HEM (EN 10365).
const _hem = <(int, double, double, double, double, double)>[
  (100, 120, 106, 12, 20, 12), (120, 140, 126, 12.5, 21, 12), (140, 160, 146, 13, 22, 12), (160, 180, 166, 14, 23, 15),
  (180, 200, 186, 14.5, 24, 15), (200, 220, 206, 15, 25, 18), (220, 240, 226, 15.5, 26, 18), (240, 270, 248, 18, 32, 21),
  (260, 290, 268, 18, 32.5, 24), (280, 310, 288, 18.5, 33, 24), (300, 340, 310, 21, 39, 27), (320, 359, 309, 21, 40, 27),
  (340, 377, 309, 21, 40, 27), (360, 395, 308, 21, 40, 27), (400, 432, 307, 21, 40, 27), (450, 478, 307, 21, 40, 27),
  (500, 524, 306, 21, 40, 27), (550, 572, 306, 21, 40, 27), (600, 620, 305, 21, 40, 27), (650, 668, 305, 21, 40, 27),
  (700, 716, 304, 21, 40, 27), (800, 814, 303, 21, 40, 30), (900, 910, 302, 21, 40, 30), (1000, 1008, 302, 21, 40, 30),
];

/// IPN (alas inclinadas; tf = espesor medio del ala, r = tw).
const _ipn = <(int, double, double, double)>[
  (80, 42, 3.9, 5.9), (100, 50, 4.5, 6.8), (120, 58, 5.1, 7.7), (140, 66, 5.7, 8.6), (160, 74, 6.3, 9.5),
  (180, 82, 6.9, 10.4), (200, 90, 7.5, 11.3), (220, 98, 8.1, 12.2), (240, 106, 8.7, 13.1), (260, 113, 9.4, 14.1),
  (280, 119, 10.1, 15.2), (300, 125, 10.8, 16.2), (320, 131, 11.5, 17.3), (340, 137, 12.2, 18.3), (360, 143, 13, 19.5),
  (380, 149, 13.7, 20.5), (400, 155, 14.4, 21.6), (450, 170, 16.2, 24.3), (500, 185, 18, 27), (550, 200, 19, 30),
  (600, 215, 21.6, 32.4),
];

/// UPN que faltan en la serie de cálculo: h, b, tw, tf, r.
const _upnExtra = <(int, double, double, double, double)>[
  (50, 38, 5, 7, 7), (65, 42, 5.5, 7.5, 7.5), (280, 95, 10, 15, 15), (320, 100, 14, 17.5, 17.5),
  (350, 100, 14, 16, 16), (380, 102, 13.5, 16, 16), (400, 110, 14, 18, 18),
];

/// UPE (alas paralelas, EN 10365): h, b, tw, tf, r.
const _upe = <(int, double, double, double, double)>[
  (80, 50, 4, 7, 10), (100, 55, 4.5, 7.5, 10), (120, 60, 5, 8, 12), (140, 65, 5, 9, 12), (160, 70, 5.5, 9.5, 12),
  (180, 75, 5.5, 10.5, 12), (200, 80, 6, 11, 13), (220, 85, 6.5, 12, 13), (240, 90, 7, 12.5, 15), (270, 95, 7.5, 13.5, 15),
  (300, 100, 9.5, 15, 15), (330, 105, 11, 16, 18), (360, 110, 12, 17, 18), (400, 115, 13.5, 18, 18),
];

const _lEqualExtra = <(double, double)>[
  (20, 3), (25, 3), (25, 4), (30, 3), (30, 4), (35, 4), (40, 5), (45, 5), (50, 4), (50, 6), (60, 5), (60, 8),
  (70, 6), (80, 6), (80, 10), (90, 7), (100, 8), (100, 12), (120, 10), (120, 12), (150, 12), (150, 15),
  (160, 15), (180, 18), (200, 16), (200, 20),
];

const _lUnequal = <(double, double, double)>[
  (40, 20, 4), (45, 30, 4), (50, 30, 5), (60, 30, 5), (60, 40, 5), (60, 40, 6), (65, 50, 5), (70, 50, 6),
  (75, 50, 6), (80, 40, 6), (80, 60, 7), (100, 50, 6), (100, 50, 8), (100, 65, 7), (100, 75, 8), (120, 80, 8),
  (120, 80, 10), (125, 75, 8), (150, 75, 9), (150, 90, 10), (150, 100, 10), (200, 100, 10), (200, 100, 12),
];

const _tSizes = <(double, double)>[
  (20, 3), (25, 3.5), (30, 4), (35, 4.5), (40, 5), (45, 5.5), (50, 6), (60, 7), (70, 8), (80, 9), (100, 11),
  (120, 13), (140, 15),
];

const _shsExtra = <(double, double)>[
  (15, 1.5), (16, 1.5), (20, 2), (25, 1.5), (25, 2), (30, 1.5), (30, 3), (35, 2), (40, 1.5), (40, 4), (45, 2),
  (50, 2), (50, 4), (50, 5), (60, 2), (60, 5), (70, 3), (70, 5), (80, 3), (80, 5), (80, 6), (90, 5), (100, 3),
  (100, 6), (100, 8), (120, 4), (120, 8), (140, 5), (140, 8), (150, 5), (150, 8), (160, 6), (160, 10), (180, 6),
  (180, 10), (200, 6), (200, 12.5), (220, 8), (250, 8), (250, 10), (300, 10), (300, 12.5), (400, 12.5),
];

const _rhsExtra = <(double, double, double)>[
  (30, 15, 1.5), (30, 20, 2), (40, 20, 1.5), (40, 30, 2), (50, 20, 2), (50, 25, 2), (50, 30, 3), (60, 20, 2),
  (60, 30, 2), (60, 30, 3), (60, 40, 4), (70, 30, 2), (70, 40, 3), (80, 20, 2), (80, 40, 2), (80, 40, 4),
  (80, 60, 4), (90, 50, 3), (100, 40, 3), (100, 40, 4), (100, 50, 5), (100, 60, 3), (100, 60, 4), (100, 60, 5),
  (100, 80, 4), (120, 40, 3), (120, 60, 3), (120, 60, 5), (120, 80, 4), (120, 80, 6), (140, 60, 4), (140, 80, 4),
  (140, 80, 6), (150, 50, 4), (150, 100, 6), (160, 80, 5), (160, 80, 8), (180, 100, 6), (200, 100, 5),
  (200, 100, 8), (200, 120, 6), (200, 150, 8), (250, 100, 8), (250, 150, 6), (250, 150, 10), (300, 100, 8),
  (300, 150, 10), (300, 200, 10), (400, 200, 10), (400, 200, 12.5),
];

const _chsExtra = <(double, double)>[
  (17.2, 2), (21.3, 2), (21.3, 2.6), (26.9, 2.3), (26.9, 2.6), (33.7, 3.2), (42.4, 3.2), (48.3, 2.6), (48.3, 4),
  (60.3, 2.6), (60.3, 4), (76.1, 4), (76.1, 5), (88.9, 3.2), (88.9, 5), (101.6, 5), (114.3, 3.2), (114.3, 6.3),
  (139.7, 4), (139.7, 6.3), (168.3, 4), (168.3, 8), (219.1, 5), (219.1, 8), (244.5, 6.3), (244.5, 8), (273, 6.3),
  (273, 10), (323.9, 8), (323.9, 10), (355.6, 10), (406.4, 10), (457, 10), (508, 12.5),
];

const _roundExtra = <double>[6, 8, 10, 18, 22, 25, 32, 36, 40, 45, 50, 60];

const _squares = <double>[6, 8, 10, 12, 14, 16, 18, 20, 22, 25, 30, 35, 40, 50];

const _flatExtra = <(double, double)>[
  (12, 3), (15, 3), (20, 3), (20, 4), (20, 5), (25, 3), (25, 4), (25, 5), (30, 3), (30, 4), (30, 6), (30, 8),
  (30, 10), (35, 5), (40, 3), (40, 4), (40, 6), (40, 10), (40, 12), (45, 5), (50, 3), (50, 4), (50, 6), (50, 12),
  (50, 15), (60, 5), (60, 6), (60, 12), (60, 15), (70, 6), (70, 8), (70, 10), (80, 5), (80, 6), (80, 8), (80, 12),
  (80, 15), (90, 10), (100, 5), (100, 6), (100, 8), (100, 12), (100, 15), (100, 20), (120, 8), (120, 10), (120, 12),
  (120, 15), (150, 8), (150, 10), (150, 12), (150, 15), (150, 20), (180, 10), (200, 10), (200, 12), (200, 15),
  (200, 20), (250, 10), (250, 15), (250, 20), (300, 10), (300, 15), (300, 20),
];

/// C plegadas: h, b, labio, t.
const _cSizes = <(double, double, double, double)>[
  (80, 40, 15, 2), (100, 40, 15, 2), (100, 50, 15, 2), (120, 50, 20, 2), (120, 50, 20, 2.5), (140, 50, 20, 2),
  (140, 60, 20, 2.5), (160, 60, 20, 2), (160, 60, 20, 2.5), (180, 70, 20, 2.5), (180, 70, 20, 3), (200, 70, 20, 2.5),
  (200, 70, 20, 3), (220, 75, 20, 3), (250, 80, 25, 3), (275, 80, 25, 3), (300, 90, 25, 3),
];

const _zSizes = <(double, double, double, double)>[
  (100, 50, 15, 2), (120, 50, 20, 2), (140, 60, 20, 2), (140, 60, 20, 2.5), (160, 60, 20, 2), (160, 60, 20, 2.5),
  (180, 70, 20, 2.5), (200, 70, 20, 2.5), (200, 70, 20, 3), (225, 75, 20, 3), (250, 80, 25, 3), (275, 80, 25, 3),
  (300, 90, 25, 3),
];

/// Omega: h, cabeza, alas, t.
const _omegaSizes = <(double, double, double, double)>[
  (30, 30, 15, 1.5), (40, 40, 20, 1.5), (40, 40, 20, 2), (50, 50, 20, 2), (60, 60, 25, 2), (70, 60, 25, 2),
  (80, 80, 30, 2), (100, 80, 30, 2.5), (120, 100, 35, 3),
];

SteelProfile _shsOf(double b, double t) => rhsOf(b, b, t).copyAs('SHS ${_n(b)}x${_n(t)}', ProfileFamily.shs);

SteelProfile _chsOf(double d, double t) {
  final di = d - 2 * t;
  final a = math.pi / 4 * (d * d - di * di);
  final i = math.pi / 64 * (math.pow(d, 4) - math.pow(di, 4));
  String f(double v) => v.toStringAsFixed(1).replaceAll('.0', '');
  return SteelProfile(
      name: 'CHS ${f(d)}x${f(t)}',
      family: ProfileFamily.chs,
      h: d,
      b: d,
      tw: t,
      tf: t,
      area: a / 100,
      iy: i / 1e4,
      wply: (math.pow(d, 3) - math.pow(di, 3)) / 6 / 1e3,
      iz: i / 1e4,
      kgm: a * 7850 / 1e6);
}

SteelProfile _roundOf(double d) {
  final a = math.pi * d * d / 4;
  final i = math.pi * math.pow(d, 4) / 64;
  return SteelProfile(
      name: 'R${_n(d)}',
      family: ProfileFamily.round,
      h: d,
      b: d,
      tw: d / 2,
      tf: d / 2,
      area: a / 100,
      iy: i / 1e4,
      wply: math.pow(d, 3) / 6 / 1e3,
      iz: i / 1e4,
      kgm: a * 7850 / 1e6);
}

extension on SteelProfile {
  SteelProfile copyAs(String name, ProfileFamily f) => SteelProfile(
      name: name, family: f, h: h, b: b, tw: tw, tf: tf, area: area, iy: iy, wply: wply, iz: iz, kgm: kgm);
}

/// Junta la serie de cálculo con los tamaños añadidos: sin repetir nombres y
/// ordenada por canto, ancho y espesor.
List<SteelProfile> _merge(List<SteelProfile> base, Iterable<SteelProfile> extra) {
  final names = {for (final p in base) p.name.toUpperCase()};
  final out = [...base, for (final p in extra) if (names.add(p.name.toUpperCase())) p];
  out.sort((a, b) {
    final c = a.h.compareTo(b.h);
    if (c != 0) return c;
    final d = a.b.compareTo(b.b);
    return d != 0 ? d : a.tw.compareTo(b.tw);
  });
  return out;
}

// ---------------------------------------------------------------------------
// Series
// ---------------------------------------------------------------------------

List<SectionSeries>? _series;

/// Todas las series comerciales, de las laminadas a las de chapa plegada.
List<SectionSeries> get sectionSeries => _series ??= _buildSeries();

List<SectionSeries> _buildSeries() => [
      SectionSeries('ipe', 'IPE', 'IPE · doble T de alas paralelas', SectionShape.i, 'UNE-EN 10365 / EN 10034',
          'Perfil laminado en doble T de alas estrechas. El más usado en vigas, correas y dinteles.',
          ['ipe', 'viga doble t', 'doble t', 'doble te', 'viga en i', 'perfil i'],
          ['vigas', 'correas', 'dinteles de pórtico', 'viguetas de altillo'], [...ipeTable, ..._moreIpe()]),
      SectionSeries('ipn', 'IPN', 'IPN · doble T normal de alas inclinadas', SectionShape.i, 'UNE 36521 / DIN 1025-1',
          'Serie antigua de doble T con alas de cara interior inclinada (14 %). Viga carril de polipasto y rehabilitación.',
          ['ipn', 'doble t normal', 'perfil normal', 'viga carril', 'viga de rodadura'],
          ['vigas carril de polipasto', 'dinteles', 'refuerzo de forjados antiguos'],
          [for (final (n, h, b, tw, tf) in _ipn.map((e) => (e.$1, e.$1.toDouble(), e.$2, e.$3, e.$4)))
            iSection('IPN $n', ProfileFamily.ipe, h, b, tw, tf, tw)]),
      SectionSeries('hea', 'HEA', 'HEA · H de alas anchas, serie ligera', SectionShape.h, 'UNE-EN 10365 / EN 10034',
          'H aligerada (canto algo menor que el nominal). Pilares y vigas con buena relación peso/resistencia.',
          ['hea', 'he a', 'ipbl', 'heb aligerado', 'h ligera'],
          ['pilares de nave', 'vigas de altillo', 'pilares de marquesina grande'],
          [for (final (n, h, b, tw, tf, r) in _hea) iSection('HEA $n', ProfileFamily.heb, h, b, tw, tf, r)]),
      SectionSeries('heb', 'HEB', 'HEB · H de alas anchas, serie normal', SectionShape.h, 'UNE-EN 10365 / EN 10034',
          'H maciza de canto igual al nominal. Pilares muy cargados, jácenas y pórticos grúa.',
          ['heb', 'he b', 'ipb', 'perfil h', 'viga h', 'pilar h'],
          ['pilares', 'jácenas', 'pórticos grúa', 'apeos'],
          _merge(hebTable, [for (final (n, h, b, tw, tf, r) in _hebExtra) iSection('HEB $n', ProfileFamily.heb, h, b, tw, tf, r)])),
      SectionSeries('hem', 'HEM', 'HEM · H de alas anchas reforzada', SectionShape.h, 'UNE-EN 10365 / EN 10034',
          'H de alas y alma gruesas: máxima capacidad en poco canto. Pilares de mucha carga y apeos.',
          ['hem', 'he m', 'ipbv', 'heb reforzado', 'h pesada'],
          ['pilares muy cargados', 'apeos', 'vigas de poco canto con mucha carga'],
          [for (final (n, h, b, tw, tf, r) in _hem) iSection('HEM $n', ProfileFamily.heb, h, b, tw, tf, r)]),
      SectionSeries('upn', 'UPN', 'UPN · U de alas inclinadas', SectionShape.u, 'UNE 36522 / DIN 1026-1',
          'U laminada de alas inclinadas. Zancas, bastidores, cercos y pilares en cajón (2 UPN).',
          ['upn', 'perfil u', 'perfil en u', 'canal u', 'u de hierro', 'hierro en u'],
          ['zancas de escalera', 'bastidores', 'cercos de cancela', 'pilares en cajón'],
          _merge(upnTable, [for (final (n, b, tw, tf, r) in _upnExtra) uSection('UPN $n', n.toDouble(), b, tw, tf, r), ..._moreUpn()])),
      SectionSeries('upe', 'UPE', 'UPE · U de alas paralelas', SectionShape.u, 'UNE-EN 10365',
          'U de alas paralelas: más fácil de atornillar y unir que la UPN.',
          ['upe', 'u de alas paralelas', 'u europea'],
          ['zancas', 'vigas de borde', 'bastidores atornillados'],
          [for (final (n, b, tw, tf, r) in _upe) uSection('UPE $n', n.toDouble(), b, tw, tf, r)]),
      SectionSeries('l', 'L', 'Angular de alas iguales', SectionShape.l, 'UNE-EN 10056-1',
          'Perfil en L de alas iguales. Arriostramientos, casquillos, cercos y bastidores de tramex.',
          ['angular', 'angulo', 'perfil l', 'cantonera', 'ele de hierro', 'escuadra'],
          ['arriostramientos', 'casquillos', 'cercos', 'bastidor de tramex'],
          _merge(angleTable, [for (final (b, t) in _lEqualExtra) lEqual(b, t), ..._moreLEqual()])),
      SectionSeries('ld', 'L desigual', 'Angular de alas desiguales', SectionShape.l, 'UNE-EN 10056-1',
          'Perfil en L con un ala más larga. Dinteles de fachada, apoyos de forjado y soportes de carril.',
          ['angular desigual', 'angulo desigual', 'l desigual', 'angular de alas desiguales'],
          ['dinteles de ladrillo', 'apoyos de forjado', 'soportes de remates'],
          _merge(const [], [for (final (h, b, t) in _lUnequal) lSection(h, b, t), ..._moreLUnequal()])),
      SectionSeries('t', 'T', 'T laminada de alas iguales', SectionShape.t, 'UNE-EN 10055',
          'Perfil en T. Marcos de vidrio, claraboyas, soportes de peldaño y cerrajería.',
          ['perfil t', 'perfil en t', 'te de hierro', 'hierro en t'],
          ['marcos de vidrio y claraboyas', 'soportes de peldaño', 'cercos'],
          [for (final (b, t) in _tSizes) tSection(b, t)]),
      SectionSeries('shs', 'Tubo cuadrado', 'Tubo cuadrado (SHS)', SectionShape.shs, 'UNE-EN 10219 / EN 10210',
          'Perfil hueco cuadrado conformado en frío (EN 10219) o en caliente (EN 10210).',
          ['tubo cuadrado', 'shs', 'cuadrado hueco', 'tubo de seccion cuadrada'],
          ['pilares', 'postes', 'montantes', 'bastidores', 'celosías'],
          _merge(shsTable, [for (final (b, t) in _shsExtra) _shsOf(b, t), ..._moreShs()])),
      SectionSeries('rhs', 'Tubo rectangular', 'Tubo rectangular (RHS)', SectionShape.rhs, 'UNE-EN 10219 / EN 10210',
          'Perfil hueco rectangular. Largueros, viguetas, correas ligeras y travesaños.',
          ['tubo rectangular', 'rhs', 'tubo estructural', 'tubo de seccion rectangular'],
          ['vigas ligeras', 'correas', 'largueros', 'bastidores'],
          _merge(rhsTable, [for (final (h, b, t) in _rhsExtra) rhsOf(h, b, t), ..._moreRhs()])),
      SectionSeries('chs', 'Tubo redondo', 'Tubo redondo (CHS)', SectionShape.chs, 'UNE-EN 10219 / EN 10210 / EN 10255',
          'Perfil hueco circular, en diámetros de tubería (21,3 = 1/2", 26,9 = 3/4", 33,7 = 1", 42,4 = 1 1/4", 48,3 = 1 1/2", 60,3 = 2").',
          ['tubo redondo', 'chs', 'tubo circular', 'tuberia estructural', 'tubo de pulgada'],
          ['pasamanos', 'mástiles', 'cordones de celosía', 'columnas vistas'],
          _merge(chsTable, [for (final (d, t) in _chsExtra) _chsOf(d, t), ..._moreChs()])),
      SectionSeries('r', 'Redondo', 'Redondo macizo', SectionShape.round, 'UNE-EN 10060',
          'Barra maciza circular. Tirantes, barrotes, pernos y aros de escala.',
          ['redondo', 'redondo macizo', 'varilla', 'barra redonda', 'tirante'],
          ['tirantes', 'barrotes', 'pernos de anclaje', 'aros de escala de gato'],
          _merge(roundTable, [for (final d in _roundExtra) _roundOf(d), ..._moreRound()])),
      SectionSeries('cuadradillo', 'Cuadradillo', 'Cuadradillo macizo', SectionShape.square, 'UNE-EN 10059',
          'Barra maciza cuadrada de cerrajería y forja.',
          ['cuadradillo', 'cuadradillo macizo', 'cuadrado macizo', 'barra cuadrada'],
          ['barrotes de reja y barandilla', 'forja', 'balaustres'],
          _merge(const [], [for (final a in _squares) squareBar(a), ..._moreSquare()])),
      SectionSeries('llanta', 'Llanta', 'Llanta / pletina', SectionShape.flat, 'UNE-EN 10058',
          'Barra plana laminada. Cartelas, casquillos, rigidizadores, barrotes planos y zancas ligeras.',
          ['llanta', 'pletina', 'platabanda', 'fleje', 'barra plana', 'planchuela'],
          ['cartelas y rigidizadores', 'casquillos', 'barrotes planos', 'zancas ligeras'],
          _merge(flatTable, [for (final (w, t) in _flatExtra) flatOf(w, t), ..._moreFlat()])),
      SectionSeries('c', 'C', 'Correa C de chapa plegada', SectionShape.c, 'UNE-EN 10162 / EN 1993-1-3',
          'Perfil C con labios de chapa galvanizada (S280GD/S350GD+Z275). Correas de cubierta y fachada.',
          ['perfil c', 'correa c', 'ce plegada', 'c plegado', 'perfil conformado c'],
          ['correas de cubierta', 'correas de fachada', 'cercos de puerta'],
          _merge(const [], [for (final (h, b, c, t) in _cSizes) cSection(h, b, c, t), ..._moreC()])),
      SectionSeries('z', 'Z', 'Correa Z de chapa plegada', SectionShape.z, 'UNE-EN 10162 / EN 1993-1-3',
          'Perfil Z con labios: se solapa en los apoyos para correas continuas.',
          ['perfil z', 'correa z', 'zeta', 'perfil conformado z'],
          ['correas continuas de cubierta', 'correas de fachada'],
          _merge(const [], [for (final (h, b, c, t) in _zSizes) zSection(h, b, c, t), ..._moreZ()])),
      SectionSeries('omega', 'Omega', 'Omega (sombrero) de chapa plegada', SectionShape.omega, 'UNE-EN 10162',
          'Perfil en sombrero: rastreles y correas ligeras bajo chapa o panel.',
          ['omega', 'perfil omega', 'sombrero', 'rastrel'],
          ['rastreles', 'correas ligeras', 'refuerzos de chapa'],
          _merge(const [], [for (final (h, b, f, t) in _omegaSizes) omegaSection(h, b, f, t), ..._moreOmega()])),
      ..._moreSeries(),
    ];

/// Todos los perfiles comerciales (series de cálculo y añadidas).
List<SteelProfile>? _all;
List<SteelProfile> get commercialProfiles => _all ??= () {
      final seen = <String>{};
      return [
        for (final s in sectionSeries)
          for (final p in s.profiles)
            if (seen.add(p.name.toUpperCase())) p
      ];
    }();

/// Serie por su id («hea», «upe», «c»…).
SectionSeries? seriesById(String id) {
  for (final s in sectionSeries) {
    if (s.id == id) return s;
  }
  return null;
}

/// Serie de un perfil por su nombre («HEA 200» → HEA).
SectionSeries? seriesOf(SteelProfile p) {
  for (final s in sectionSeries) {
    if (s.profiles.any((x) => x.name == p.name)) return s;
  }
  return null;
}

// ---------------------------------------------------------------------------
// Chapas y productos planos
// ---------------------------------------------------------------------------

/// Espesores comerciales de chapa (mm).
const plateThicknesses = <double>[
  0.5, 0.6, 0.8, 1, 1.2, 1.5, 2, 2.5, 3, 4, 5, 6, 8, 10, 12, 15, 20, 25, 30, 35, 40, 50, 60, 80, 100,
];

/// Peso de chapa de acero (kg/m²) para un espesor en mm.
double plateKgM2(double tMm, {double density = 7850}) => tMm * density / 1000;
