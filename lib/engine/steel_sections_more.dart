// Ampliación del prontuario: el resto de medidas comerciales de cada serie
// europea, las series británicas y americanas (equivalencias), tubo de
// cerrajería, tubería de pulgadas, conformados en frío (U, L, sigma),
// perfiles de inoxidable y aluminio, carriles y celosías ligeras.
//
// Todo se calcula con la geometría nominal de cada perfil (canto, alas,
// espesores y radio); en las series que llevan el peso en el nombre (UB, UC,
// HD, W, S, IPE 750) el peso calculado se comprueba contra el del nombre.
part of 'steel_sections.dart';

/// Número con hasta dos decimales, sin ceros de más («2.65», «12.5», «40»).
String _n2(double v) {
  var s = v.toStringAsFixed(2);
  if (s.contains('.')) s = s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  return s;
}

SteelProfile _named(SteelProfile p, String name, [ProfileFamily? f, double density = 7850]) => SteelProfile(
    name: name,
    family: f ?? p.family,
    h: p.h,
    b: p.b,
    tw: p.tw,
    tf: p.tf,
    area: p.area,
    iy: p.iy,
    wply: p.wply,
    iz: p.iz,
    kgm: p.area * 100 * density / 1e6);

// --- Formas nuevas -----------------------------------------------------------

/// U de chapa plegada sin labios h x b x t.
SteelProfile uFolded(double h, double b, double t) {
  final y = h / 2;
  return _mk('U plegada ${_n(h)}x${_n(b)}x${_n(t)}', ProfileFamily.upn, h, b, t, t, _props([
    _R(-y, y, 0, t),
    _R(y - t, y, t, b),
    _R(-y, -y + t, t, b),
  ]));
}

/// Angular de chapa plegada a x b x t (esquina viva; ala larga vertical).
SteelProfile lFolded(double a, double b, double t) =>
    _mk('L plegado ${_n(a)}x${_n(b)}x${_n(t)}', ProfileFamily.angle, a, b, t, t, _angleProps(a, b, t, 0));

/// Correa sigma (Σ): C con el alma rehundida en el tercio central.
SteelProfile sigmaSection(double h, double b, double c, double t) {
  final y = h / 2;
  final d = math.min(20.0, b / 3); // rehundido del alma
  final m = h / 6; // media altura del tramo rehundido
  return _mk('Sigma ${_n(h)}x${_n(b)}x${_n(c)}x${_n(t)}', ProfileFamily.upn, h, b, t, t, _props([
    _R(m + d / 2, y, 0, t), // alma, tramos de los extremos
    _R(-y, -m - d / 2, 0, t),
    _R(-m + d / 2, m - d / 2, d, d + t), // tramo rehundido
    _R(m - d / 2, m + d / 2, 0, d + t), // transiciones (inclinadas, como escalón)
    _R(-m - d / 2, -m + d / 2, 0, d + t),
    _R(y - t, y, t, b),
    _R(-y, -y + t, t, b),
    _R(y - c, y - t, b - t, b),
    _R(-y + t, -y + c, b - t, b),
  ]));
}

/// Carril con modelo de tres rectángulos (cabeza, alma y patín): [hk] y [tf]
/// son la altura de la cabeza y el espesor medio del patín.
SteelProfile railSection(String name, double h, double head, double foot, double web, double hk, double tf) =>
    _mk(name, ProfileFamily.ipe, h, foot, web, tf, _props([
      _R(h - hk, h, -head / 2, head / 2),
      _R(tf, h - hk, -web / 2, web / 2),
      _R(0, tf, -foot / 2, foot / 2),
    ]));

/// Celosía ligera (vigueta de celosía): cordones de 2 angulares [b]x[t] y
/// diagonales de redondo [d] a 45°, canto total [h].
SteelProfile latticeJoist(double h, double b, double t, double d) {
  final l = lSection(b, b, t);
  final a = l.area * 100; // mm²
  final e = (b * b + b * t - t * t) / (2 * (2 * b - t)); // c.d.g. del angular desde la cara
  final iL = l.iy * 1e4;
  final arm = h / 2 - e;
  final iy = 4 * (iL + a * arm * arm);
  final iz = 4 * (iL + a * math.pow(e + 4, 2)); // 8 mm entre angulares (el redondo pasa entre ellos)
  final aR = math.pi * d * d / 4;
  return SteelProfile(
      name: 'Celosía ${_n(h)} 2L${_n(b)}x${_n(t)}',
      family: ProfileFamily.ipe,
      h: h,
      b: 2 * b + 8,
      tw: d,
      tf: t,
      area: 4 * a / 100,
      iy: iy / 1e4,
      wply: 2 * a * 2 * arm / 1e3,
      iz: iz / 1e4,
      kgm: (4 * a + math.sqrt2 * aR) * 7850 / 1e6);
}

// --- Datos (mm): h, b, tw, tf, r ----------------------------------------------

const _ipeA = <(int, double, double, double, double, double)>[
  (80, 78, 46, 3.3, 4.2, 5), (100, 98, 55, 3.6, 4.7, 7), (120, 117.6, 64, 3.8, 5.1, 7), (140, 137.4, 73, 3.8, 5.6, 7),
  (160, 157, 82, 4, 5.9, 9), (180, 177, 91, 4.3, 6.5, 9), (200, 197, 100, 4.5, 7, 12), (220, 217, 110, 5, 7.7, 12),
  (240, 237, 120, 5.2, 8.3, 15), (270, 267, 135, 5.5, 8.7, 15), (300, 297, 150, 6.1, 9.2, 15), (330, 327, 160, 6.5, 10, 18),
  (360, 357.6, 170, 6.6, 11.5, 18), (400, 397, 180, 7, 12, 21), (450, 447, 190, 7.6, 13.1, 21), (500, 497, 200, 8.4, 14.5, 21),
  (550, 547, 210, 9, 15.7, 24), (600, 597, 220, 9.8, 17.5, 24),
];

const _ipeO = <(int, double, double, double, double, double)>[
  (180, 182, 92, 6, 9, 9), (200, 202, 102, 6.2, 9.5, 12), (220, 222, 112, 6.6, 10.2, 12), (240, 242, 122, 7, 10.8, 15),
  (270, 274, 136, 7.5, 12.2, 15), (300, 304, 152, 8, 12.7, 15), (330, 334, 162, 8.5, 13.5, 18), (360, 364, 172, 9.2, 14.7, 18),
  (400, 404, 182, 9.7, 15.5, 21), (450, 456, 192, 11, 17.6, 21), (500, 506, 202, 12, 19, 21), (550, 556, 212, 12.7, 20.2, 24),
  (600, 610, 224, 15, 24, 24),
];

/// IPE 750 x peso: h, b, tw, tf (r = 17).
const _ipe750 = <(int, double, double, double, double)>[
  (137, 753, 263, 11.5, 17), (147, 753, 265, 13.2, 17), (173, 762, 267, 14.4, 21.6), (196, 770, 268, 15.6, 25.4),
];

const _heaa = <(int, double, double, double, double, double)>[
  (100, 91, 100, 4.2, 5.5, 12), (120, 109, 120, 4.2, 5.5, 12), (140, 128, 140, 4.3, 6, 12), (160, 148, 160, 4.5, 7, 15),
  (180, 167, 180, 5, 7.5, 15), (200, 186, 200, 5.5, 8, 18), (220, 205, 220, 6, 8.5, 18), (240, 224, 240, 6.5, 9, 21),
  (260, 244, 260, 6.5, 9.5, 24), (280, 264, 280, 7, 10, 24), (300, 283, 300, 7.5, 10.5, 27), (320, 301, 300, 8, 11, 27),
  (340, 320, 300, 8.5, 11.5, 27), (360, 339, 300, 9, 12, 27), (400, 378, 300, 9.5, 13, 27), (450, 425, 300, 10, 13.5, 27),
  (500, 472, 300, 10.5, 14, 27), (550, 522, 300, 11.5, 15, 27), (600, 571, 300, 12, 15.5, 27), (650, 620, 300, 12.5, 16, 27),
  (700, 670, 300, 13, 17, 27), (800, 770, 300, 14, 18, 30), (900, 870, 300, 15, 20, 30), (1000, 970, 300, 16, 21, 30),
];

/// HD (pilares de alas anchas): nombre, h, b, tw, tf (r = 15).
const _hd = <(String, double, double, double, double)>[
  ('360x134', 356, 369, 11.2, 18), ('360x147', 360, 370, 12.3, 19.8), ('360x162', 364, 371, 13.3, 21.8),
  ('360x179', 368, 373, 15, 23.9), ('360x196', 372, 374, 16.4, 26.2), ('400x187', 368, 391, 15, 24),
  ('400x216', 375, 394, 17.3, 27.7), ('400x237', 380, 395, 18.9, 30.2), ('400x262', 387, 398, 21.1, 33.3),
  ('400x287', 393, 399, 22.6, 36.6), ('400x314', 399, 401, 24.9, 39.6), ('400x347', 407, 404, 27.2, 43.7),
  ('400x382', 416, 406, 29.8, 48), ('400x421', 425, 409, 32.8, 52.6), ('400x463', 435, 412, 35.8, 57.4),
  ('400x509', 446, 416, 39.1, 62.7), ('400x551', 455, 418, 42, 67.6), ('400x592', 465, 421, 45, 72.3),
  ('400x634', 474, 424, 47.6, 77.1), ('400x677', 483, 428, 51.2, 81.5),
];

/// UB británicas (BS 4-1): nombre, h, b, tw, tf, r.
const _ub = <(String, double, double, double, double, double)>[
  ('127x76x13', 127, 76, 4, 7.6, 7.6), ('152x89x16', 152.4, 88.7, 4.5, 7.7, 7.6), ('178x102x19', 177.8, 101.2, 4.8, 7.9, 7.6),
  ('203x102x23', 203.2, 101.8, 5.4, 9.3, 7.6), ('203x133x25', 203.2, 133.2, 5.7, 7.8, 7.6),
  ('203x133x30', 206.8, 133.9, 6.4, 9.6, 7.6), ('254x102x22', 254, 101.6, 5.7, 6.8, 7.6),
  ('254x102x25', 257.2, 101.9, 6, 8.4, 7.6), ('254x102x28', 260.4, 102.2, 6.3, 10, 7.6),
  ('254x146x31', 251.4, 146.1, 6, 8.6, 7.6), ('254x146x37', 256, 146.4, 6.3, 10.9, 7.6),
  ('254x146x43', 259.6, 147.3, 7.2, 12.7, 7.6), ('305x102x25', 305.1, 101.6, 5.8, 7, 7.6),
  ('305x102x28', 308.7, 101.8, 6, 8.8, 7.6), ('305x102x33', 312.7, 102.4, 6.6, 10.8, 7.6),
  ('305x127x37', 304.4, 123.4, 7.1, 10.7, 8.9), ('305x127x42', 307.2, 124.3, 8, 12.1, 8.9),
  ('305x127x48', 311, 125.3, 9, 14, 8.9), ('305x165x40', 303.4, 165, 6, 10.2, 8.9),
  ('305x165x46', 306.6, 165.7, 6.7, 11.8, 8.9), ('305x165x54', 310.4, 166.9, 7.9, 13.7, 8.9),
  ('356x127x33', 349, 125.4, 6, 8.5, 10.2), ('356x127x39', 353.4, 126, 6.6, 10.7, 10.2),
  ('356x171x45', 351.4, 171.1, 7, 9.7, 10.2), ('356x171x51', 355, 171.5, 7.4, 11.5, 10.2),
  ('356x171x57', 358, 172.2, 8.1, 13, 10.2), ('356x171x67', 363.4, 173.2, 9.1, 15.7, 10.2),
  ('406x140x39', 398, 141.8, 6.4, 8.6, 10.2), ('406x140x46', 403.2, 142.2, 6.8, 11.2, 10.2),
  ('406x178x54', 402.6, 177.7, 7.7, 10.9, 10.2), ('406x178x60', 406.4, 177.9, 7.9, 12.8, 10.2),
  ('406x178x67', 409.4, 178.8, 8.8, 14.3, 10.2), ('406x178x74', 412.8, 179.5, 9.5, 16, 10.2),
  ('457x152x52', 449.8, 152.4, 7.6, 10.9, 10.2), ('457x152x60', 454.6, 152.9, 8.1, 13.3, 10.2),
  ('457x152x67', 458, 153.8, 9, 15, 10.2), ('457x191x67', 453.4, 189.9, 8.5, 12.7, 10.2),
  ('457x191x74', 457, 190.4, 9, 14.5, 10.2), ('457x191x82', 460, 191.3, 9.9, 16, 10.2),
  ('457x191x89', 463.4, 191.9, 10.5, 17.7, 10.2), ('457x191x98', 467.2, 192.8, 11.4, 19.6, 10.2),
  ('533x210x82', 528.3, 208.8, 9.6, 13.2, 12.7), ('533x210x92', 533.1, 209.3, 10.1, 15.6, 12.7),
  ('533x210x101', 536.7, 210, 10.8, 17.4, 12.7), ('533x210x109', 539.5, 210.8, 11.6, 18.8, 12.7),
  ('533x210x122', 544.5, 211.9, 12.7, 21.3, 12.7), ('610x229x101', 602.6, 227.6, 10.5, 14.8, 12.7),
  ('610x229x113', 607.6, 228.2, 11.1, 17.3, 12.7), ('610x229x125', 612.2, 229, 11.9, 19.6, 12.7),
  ('610x229x140', 617.2, 230.2, 13.1, 22.1, 12.7), ('686x254x125', 677.9, 253, 11.7, 16.2, 15.2),
  ('686x254x140', 683.5, 253.7, 12.4, 19, 15.2), ('686x254x152', 687.5, 254.5, 13.2, 21, 15.2),
  ('686x254x170', 692.9, 255.8, 14.5, 23.7, 15.2), ('762x267x134', 750, 264.4, 12, 15.5, 16.5),
  ('762x267x147', 754, 265.2, 12.8, 17.5, 16.5), ('762x267x173', 762.2, 266.7, 14.3, 21.6, 16.5),
  ('762x267x197', 769.8, 268, 15.6, 25.4, 16.5), ('838x292x176', 834.9, 291.7, 14, 18.8, 17.8),
  ('838x292x194', 840.7, 292.4, 14.7, 21.7, 17.8), ('838x292x226', 850.9, 293.8, 16.1, 26.8, 17.8),
  ('914x305x201', 903, 303.3, 15.1, 20.2, 19.1), ('914x305x224', 910.4, 304.1, 15.9, 23.9, 19.1),
  ('914x305x253', 918.4, 305.5, 17.3, 27.9, 19.1), ('914x305x289', 926.6, 307.7, 19.5, 32, 19.1),
];

/// UC británicas (pilares).
const _uc = <(String, double, double, double, double, double)>[
  ('152x152x23', 152.4, 152.2, 5.8, 6.8, 7.6), ('152x152x30', 157.6, 152.9, 6.5, 9.4, 7.6),
  ('152x152x37', 161.8, 154.4, 8, 11.5, 7.6), ('203x203x46', 203.2, 203.6, 7.2, 11, 10.2),
  ('203x203x52', 206.2, 204.3, 7.9, 12.5, 10.2), ('203x203x60', 209.6, 205.8, 9.4, 14.2, 10.2),
  ('203x203x71', 215.8, 206.4, 10, 17.3, 10.2), ('203x203x86', 222.2, 209.1, 12.7, 20.5, 10.2),
  ('254x254x73', 254.1, 254.6, 8.6, 14.2, 12.7), ('254x254x89', 260.3, 256.3, 10.3, 17.3, 12.7),
  ('254x254x107', 266.7, 258.8, 12.8, 20.5, 12.7), ('254x254x132', 276.3, 261.3, 15.3, 25.3, 12.7),
  ('254x254x167', 289.1, 265.2, 19.2, 31.7, 12.7), ('305x305x97', 307.9, 305.3, 9.9, 15.4, 15.2),
  ('305x305x118', 314.5, 307.4, 12, 18.7, 15.2), ('305x305x137', 320.5, 309.2, 13.8, 21.7, 15.2),
  ('305x305x158', 327.1, 311.2, 15.8, 25, 15.2), ('305x305x198', 339.9, 314.5, 19.1, 31.4, 15.2),
  ('305x305x240', 352.5, 318.4, 23, 37.7, 15.2), ('305x305x283', 365.3, 322.2, 26.8, 44.1, 15.2),
  ('356x368x129', 355.6, 368.6, 10.4, 17.5, 15.2), ('356x368x153', 362, 370.5, 12.3, 20.7, 15.2),
  ('356x368x177', 368.2, 372.6, 14.4, 23.8, 15.2), ('356x368x202', 374.6, 374.7, 16.5, 27, 15.2),
];

/// W americanas (ASTM A6), en pulgadas: nombre (canto x lb/ft), d, bf, tw, tf.
const _w = <(String, double, double, double, double)>[
  ('6x15', 5.99, 5.99, .23, .26), ('8x18', 8.14, 5.25, .23, .33), ('8x31', 8, 8, .285, .435),
  ('10x22', 10.17, 5.75, .24, .36), ('10x33', 9.73, 7.96, .29, .435), ('10x49', 9.98, 10, .34, .56),
  ('12x26', 12.22, 6.49, .23, .38), ('12x40', 11.94, 8.005, .295, .515), ('12x53', 12.06, 9.995, .345, .575),
  ('12x65', 12.12, 12, .39, .605), ('14x30', 13.84, 6.73, .27, .385), ('14x48', 13.79, 8.03, .34, .595),
  ('14x90', 14.02, 14.52, .44, .71), ('16x31', 15.88, 5.525, .275, .44), ('16x40', 16.01, 6.995, .305, .505),
  ('18x35', 17.7, 6, .3, .425), ('18x50', 17.99, 7.495, .355, .57), ('21x44', 20.66, 6.5, .35, .45),
  ('21x62', 20.99, 8.24, .4, .615), ('24x55', 23.57, 7.005, .395, .505), ('24x76', 23.92, 8.99, .44, .68),
  ('27x84', 26.71, 9.96, .46, .64), ('30x99', 29.65, 10.45, .52, .67), ('36x135', 35.55, 11.95, .6, .79),
];

/// S americanas (alas inclinadas), en pulgadas: nombre, d, bf, tw, tf medio.
const _sUs = <(String, double, double, double, double)>[
  ('4x7.7', 4, 2.663, .193, .293), ('6x12.5', 6, 3.332, .232, .359), ('8x18.4', 8, 4.001, .271, .426),
  ('10x25.4', 10, 4.661, .311, .491), ('12x31.8', 12, 5, .35, .544), ('15x42.9', 15, 5.501, .411, .622),
  ('18x54.7', 18, 6.001, .461, .691), ('20x66', 20.3, 6.255, .505, .795), ('24x80', 24, 7, .5, .87),
];

/// UPN pequeñas y UAP francesas: h, b, tw, tf, r.
const _upnSmall = <(int, double, double, double, double)>[(30, 33, 5, 7, 7), (40, 35, 5, 7, 7), (60, 30, 6, 6, 6)];
const _uap = <(int, double, double, double, double)>[
  (80, 45, 5, 8, 8), (100, 50, 5.5, 8.5, 8.5), (130, 55, 6, 9.5, 9.5), (150, 65, 7, 10.25, 10.25),
  (175, 70, 7.5, 10.75, 10.75), (200, 75, 8, 11.5, 11.5), (220, 80, 8, 12.5, 12.5), (250, 85, 9, 13.5, 13.5),
  (300, 100, 9.5, 16, 16),
];

// --- Rejillas de medidas (lado/medidas → espesores) -----------------------------

final _lEqualGrid = <double, List<double>>{
  15: [3], 20: [3, 4], 25: [3, 4, 5], 30: [3, 4, 5], 35: [3, 4, 5], 40: [3, 4, 5, 6], 45: [4, 4.5, 5, 6],
  50: [4, 5, 6, 7, 8], 55: [6], 60: [5, 6, 7, 8, 10], 65: [6, 7, 8], 70: [5, 6, 7, 8, 9, 10], 75: [6, 7, 8, 10],
  80: [6, 7, 8, 10, 12], 90: [7, 8, 9, 10, 12], 100: [8, 10, 12, 15], 110: [10, 12], 120: [10, 11, 12, 13, 15],
  130: [12, 14], 140: [13, 15], 150: [10, 12, 14, 15, 18], 160: [15, 17], 180: [16, 18, 20], 200: [16, 18, 20, 24],
  250: [25, 28, 35],
};

final _lUnequalGrid = <(double, double), List<double>>{
  (30, 20): [3, 4], (40, 20): [3, 4], (40, 25): [4], (45, 30): [4, 5], (50, 30): [4, 5], (50, 40): [5],
  (60, 30): [5, 6], (60, 40): [5, 6, 7], (65, 50): [5, 6, 8], (70, 50): [6], (75, 50): [5, 6, 8], (75, 55): [5, 7],
  (80, 40): [5, 6, 8], (80, 60): [6, 7, 8], (90, 60): [6, 8], (90, 65): [6, 8], (100, 50): [6, 8, 10],
  (100, 65): [7, 8, 10], (100, 75): [8, 10, 12], (110, 70): [10], (120, 80): [8, 10, 12], (125, 75): [8, 10, 12],
  (130, 65): [8, 10], (135, 65): [8, 10], (150, 75): [9, 10, 12, 15], (150, 90): [10, 12, 15],
  (150, 100): [10, 12, 14], (160, 80): [10, 12], (180, 90): [10, 12], (200, 100): [10, 12, 14, 15, 16],
  (200, 150): [12, 15, 18],
};

final _shsGrid = <double, List<double>>{
  20: [1.5, 2], 25: [1.5, 2, 2.5, 3], 30: [1.5, 2, 2.5, 3], 35: [1.5, 2, 2.5, 3], 40: [1.5, 2, 2.5, 3, 4],
  45: [2, 3, 4], 50: [1.5, 2, 2.5, 3, 4, 5], 60: [2, 2.5, 3, 4, 5, 6], 70: [2, 2.5, 3, 4, 5, 6],
  80: [2, 3, 4, 5, 6, 8], 90: [3, 4, 5, 6, 8], 100: [3, 4, 5, 6, 8, 10], 110: [4, 5, 6],
  120: [3, 4, 5, 6, 8, 10, 12.5], 125: [4, 5, 6, 8], 140: [4, 5, 6, 8, 10, 12.5], 150: [4, 5, 6, 8, 10, 12.5, 16],
  160: [4, 5, 6, 8, 10, 12.5, 16], 175: [5, 6, 8, 10], 180: [5, 6, 8, 10, 12.5, 16], 200: [5, 6, 8, 10, 12.5, 16],
  220: [6, 8, 10, 12.5, 16], 250: [6, 8, 10, 12.5, 16], 260: [6, 8, 10, 12.5, 16], 300: [6, 8, 10, 12.5, 16],
  350: [8, 10, 12.5, 16], 400: [10, 12.5, 16, 20],
};

final _rhsGrid = <(double, double), List<double>>{
  (30, 20): [1.5, 2], (40, 20): [1.5, 2, 2.5, 3], (40, 30): [1.5, 2, 3], (50, 20): [1.5, 2, 3],
  (50, 25): [1.5, 2, 2.5, 3], (50, 30): [1.5, 2, 2.5, 3, 4], (50, 40): [2, 3, 4], (60, 20): [1.5, 2, 3],
  (60, 30): [1.5, 2, 3, 4], (60, 40): [1.5, 2, 2.5, 3, 4, 5], (70, 30): [2, 3], (70, 40): [2, 3, 4],
  (70, 50): [2, 3, 4, 5], (80, 20): [2], (80, 30): [2, 3], (80, 40): [1.5, 2, 2.5, 3, 4, 5], (80, 50): [2, 3, 4, 5],
  (80, 60): [2, 3, 4, 5, 6], (90, 50): [2, 3, 4, 5], (100, 20): [2], (100, 30): [2, 3], (100, 40): [2, 3, 4, 5],
  (100, 50): [2, 2.5, 3, 4, 5, 6], (100, 60): [2, 3, 4, 5, 6], (100, 80): [3, 4, 5, 6], (120, 40): [2, 3, 4, 5],
  (120, 60): [2, 3, 4, 5, 6, 8], (120, 80): [3, 4, 5, 6, 8, 10], (120, 100): [4, 5, 6], (140, 60): [3, 4, 5, 6],
  (140, 70): [4, 5], (140, 80): [3, 4, 5, 6, 8, 10], (150, 50): [3, 4, 5, 6], (150, 100): [4, 5, 6, 8, 10, 12.5],
  (160, 80): [4, 5, 6, 8, 10], (180, 80): [4, 5, 6], (180, 100): [4, 5, 6, 8, 10], (200, 80): [4, 5, 6],
  (200, 100): [4, 5, 6, 8, 10, 12.5], (200, 120): [5, 6, 8, 10, 12.5], (200, 150): [5, 6, 8, 10],
  (220, 120): [6, 8, 10], (250, 100): [5, 6, 8, 10], (250, 150): [5, 6, 8, 10, 12.5, 16],
  (260, 180): [6, 8, 10, 12.5], (300, 100): [6, 8, 10], (300, 150): [6, 8, 10, 12.5],
  (300, 200): [6, 8, 10, 12.5, 16], (350, 250): [8, 10, 12.5], (400, 200): [8, 10, 12.5, 16],
  (450, 250): [10, 12.5, 16], (500, 300): [10, 12.5, 16, 20],
};

final _chsGrid = <double, List<double>>{
  21.3: [2, 2.3, 2.6, 3.2], 26.9: [2, 2.3, 2.6, 3.2], 33.7: [2, 2.6, 3.2, 4], 42.4: [2, 2.6, 3.2, 4],
  48.3: [2, 2.6, 3, 3.2, 4, 5], 60.3: [2, 2.6, 3, 3.2, 4, 5], 76.1: [2.6, 3, 3.2, 4, 5], 88.9: [3, 3.2, 4, 5, 6.3],
  101.6: [3.2, 4, 5, 6.3], 114.3: [3, 3.2, 4, 5, 6.3, 8], 139.7: [4, 5, 6.3, 8, 10],
  168.3: [4, 5, 6.3, 8, 10, 12.5], 193.7: [5, 6.3, 8, 10, 12.5], 219.1: [5, 6.3, 8, 10, 12.5, 16],
  244.5: [5, 6.3, 8, 10, 12.5, 16], 273: [5, 6.3, 8, 10, 12.5, 16], 323.9: [6.3, 8, 10, 12.5, 16],
  355.6: [6.3, 8, 10, 12.5, 16], 406.4: [8, 10, 12.5, 16], 457: [8, 10, 12.5, 16], 508: [8, 10, 12.5, 16, 20],
  610: [10, 12.5, 16, 20],
};

/// Tubería de pulgadas (EN 10255, serie media): pulgadas, diámetro exterior, espesor.
const pipeSizes = <(String, double, double)>[
  ('3/8', 17.2, 2.35), ('1/2', 21.3, 2.65), ('3/4', 26.9, 2.65), ('1', 33.7, 3.25), ('1 1/4', 42.4, 3.25),
  ('1 1/2', 48.3, 3.25), ('2', 60.3, 3.65), ('2 1/2', 76.1, 3.65), ('3', 88.9, 4.05), ('4', 114.3, 4.5),
  ('5', 139.7, 4.85), ('6', 165.1, 4.85),
];

/// Diámetro exterior (mm) de un tubo dado en pulgadas («1 1/2» → 48,3).
double? pipeDiameter(String inches) {
  final k = inches.trim().replaceAll(RegExp(r'\s+'), ' ');
  for (final (n, d, _) in pipeSizes) {
    if (n == k) return d;
  }
  return null;
}

const _thinSquare = <double>[10, 12, 15, 16, 18, 20, 25, 30, 35, 40, 45, 50, 60];
const _thinRect = <(double, double)>[
  (20, 10), (25, 15), (30, 10), (30, 15), (30, 20), (40, 10), (40, 15), (40, 20), (40, 25), (40, 30), (50, 10),
  (50, 20), (50, 25), (50, 30), (60, 20), (60, 30), (60, 40), (80, 20), (80, 40),
];
const _thinRound = <double>[
  8, 10, 12, 13, 14, 15, 16, 18, 19, 20, 22, 25, 28, 30, 32, 35, 38, 40, 42, 45, 50, 60,
];
const _thinT = <double>[1, 1.2, 1.5];

const _roundAll = <double>[
  5, 6, 7, 8, 10, 12, 14, 15, 16, 18, 20, 22, 24, 25, 27, 28, 30, 32, 35, 36, 38, 40, 42, 45, 48, 50, 55, 60, 65,
  70, 75, 80, 90, 100, 110, 120,
];
const _squareAll = <double>[
  5, 6, 7, 8, 10, 12, 14, 15, 16, 18, 20, 22, 25, 28, 30, 32, 35, 40, 45, 50, 55, 60, 70, 80, 100,
];

const _flatWidths = <double>[
  10, 12, 15, 16, 20, 25, 30, 35, 40, 45, 50, 60, 70, 80, 90, 100, 110, 120, 130, 140, 150, 160, 180, 200, 220,
  250, 300, 350, 400,
];

/// Espesor de llanta → (ancho mínimo, ancho máximo).
final _flatRange = <double, (double, double)>{
  2: (10, 50), 3: (10, 100), 4: (12, 100), 5: (12, 200), 6: (15, 200), 8: (20, 300), 10: (20, 400), 12: (25, 400),
  15: (30, 400), 20: (40, 400), 25: (50, 400), 30: (60, 400), 40: (80, 400), 50: (100, 400),
};

final _cGrid = <(double, double, double), List<double>>{
  (60, 40, 15): [1.5, 2], (80, 40, 15): [1.5, 2, 2.5], (80, 50, 15): [2, 2.5, 3], (100, 40, 15): [1.5, 2, 2.5],
  (100, 50, 15): [2, 2.5, 3], (120, 50, 20): [1.5, 2, 2.5, 3], (120, 60, 20): [2, 2.5, 3],
  (140, 50, 20): [2, 2.5, 3], (140, 60, 20): [2, 2.5, 3, 4], (150, 50, 20): [2, 2.5, 3],
  (160, 60, 20): [2, 2.5, 3, 4], (175, 60, 20): [2, 2.5, 3], (180, 60, 20): [2, 2.5, 3],
  (180, 70, 20): [2, 2.5, 3, 4], (200, 60, 20): [2, 2.5, 3], (200, 70, 20): [2, 2.5, 3, 4],
  (200, 80, 25): [2.5, 3, 4], (220, 75, 20): [2, 2.5, 3, 4], (225, 80, 25): [2.5, 3, 4], (250, 70, 20): [2.5, 3],
  (250, 80, 25): [2.5, 3, 4], (275, 80, 25): [2.5, 3, 4], (300, 80, 25): [2.5, 3, 4], (300, 90, 25): [3, 4],
  (350, 100, 30): [3, 4, 5], (400, 100, 30): [3, 4, 5],
};

final _zGrid = <(double, double, double), List<double>>{
  (100, 50, 15): [1.5, 2, 2.5], (120, 50, 20): [1.5, 2, 2.5], (140, 60, 20): [1.5, 2, 2.5, 3],
  (160, 60, 20): [1.5, 2, 2.5, 3], (175, 60, 20): [2, 2.5, 3], (180, 70, 20): [2, 2.5, 3],
  (200, 70, 20): [2, 2.5, 3, 4], (225, 75, 20): [2, 2.5, 3, 4], (250, 80, 25): [2, 2.5, 3, 4],
  (275, 80, 25): [2.5, 3, 4], (300, 90, 25): [2.5, 3, 4], (350, 100, 30): [3, 4],
};

final _sigmaGrid = <(double, double, double), List<double>>{
  (140, 60, 20): [1.5, 2], (160, 60, 20): [1.5, 2, 2.5], (180, 70, 20): [2, 2.5], (200, 70, 20): [2, 2.5, 3],
  (220, 70, 20): [2, 2.5, 3], (250, 80, 25): [2, 2.5, 3], (300, 80, 25): [2.5, 3], (350, 90, 25): [3, 4],
};

const _omegaMore = <(double, double, double, double)>[
  (25, 30, 15, 1.5), (30, 30, 15, 2), (50, 40, 20, 1.5), (50, 50, 20, 2.5), (60, 50, 25, 2.5), (80, 80, 30, 3),
  (100, 100, 30, 3), (150, 100, 40, 3),
];

final _uFoldedGrid = <(double, double), List<double>>{
  (30, 15): [1.5, 2], (30, 30): [1.5, 2], (40, 20): [1.5, 2, 3], (40, 40): [2, 3], (50, 25): [1.5, 2, 3],
  (50, 50): [2, 3], (60, 30): [2, 3], (60, 40): [2, 3, 4], (80, 40): [2, 3, 4], (80, 50): [3, 4],
  (100, 40): [2, 3, 4], (100, 50): [3, 4, 5], (120, 50): [3, 4, 5], (120, 60): [3, 4, 5], (150, 50): [3, 4, 5],
  (150, 75): [3, 4, 5], (200, 50): [3, 4, 5], (200, 80): [4, 5, 6], (250, 80): [4, 5, 6], (300, 100): [5, 6, 8],
};

final _lFoldedGrid = <(double, double), List<double>>{
  (20, 20): [1.5, 2], (25, 25): [1.5, 2], (30, 30): [1.5, 2, 3], (40, 40): [1.5, 2, 3], (50, 50): [2, 3, 4],
  (60, 60): [2, 3, 4], (80, 80): [3, 4, 5], (100, 100): [3, 4, 5], (40, 20): [1.5, 2], (50, 30): [2, 3],
  (60, 40): [2, 3], (80, 40): [3, 4], (100, 50): [3, 4, 5],
};

/// Carriles de grúa DIN 536 (A) : nombre, h, cabeza, patín, alma.
const _railA = <(String, double, double, double, double)>[
  ('A45', 55, 45, 125, 24), ('A55', 65, 55, 150, 31), ('A65', 75, 65, 175, 38), ('A75', 85, 75, 200, 45),
  ('A100', 95, 100, 200, 60), ('A120', 105, 120, 220, 72),
];

/// Carriles Vignole (ligeros S y de vía EN 13674): nombre, h, cabeza, patín, alma.
const _railV = <(String, double, double, double, double)>[
  ('S10', 70, 32, 58, 6), ('S14', 80, 38, 70, 9), ('S18', 93, 43, 82, 10), ('S20', 100, 44, 82, 10),
  ('S24', 115, 53, 90, 10), ('S30', 108, 60.3, 108, 12.3), ('S33', 134, 58, 105, 11), ('S41', 138, 67, 125, 12),
  ('S49', 149, 67, 125, 14), ('54E1', 159, 70, 140, 16), ('60E1', 172, 72, 150, 16.5),
];

/// Celosías ligeras: canto, angular, espesor, redondo.
const _joists = <(double, double, double, double)>[
  (200, 30, 3, 10), (250, 30, 3, 10), (300, 35, 4, 12), (350, 40, 4, 12), (400, 40, 4, 12), (450, 45, 5, 14),
  (500, 50, 5, 14), (600, 50, 5, 16), (700, 60, 6, 16), (800, 60, 6, 20), (900, 70, 7, 20), (1000, 80, 8, 22),
];

/// Tubo cuadrado, rectangular y redondo de inoxidable y aluminio (medidas comerciales).
const _inoxSq = <(double, double)>[
  (20, 1.5), (25, 1.5), (30, 1.5), (30, 2), (40, 1.5), (40, 2), (40, 3), (50, 2), (50, 3), (60, 2), (60, 3),
  (80, 2), (80, 3), (100, 3), (100, 4),
];
const _inoxRect = <(double, double, double)>[
  (30, 20, 1.5), (40, 20, 1.5), (40, 20, 2), (50, 30, 2), (60, 30, 2), (60, 40, 2), (80, 40, 2), (80, 40, 3),
  (100, 50, 3), (120, 60, 3),
];
const _inoxRound = <(double, double)>[
  (16, 1.5), (20, 1.5), (25, 1.5), (26.9, 2), (33.7, 2), (38, 1.5), (42.4, 2), (48.3, 2), (48.3, 3), (50.8, 1.5),
  (60.3, 2), (76.1, 2), (88.9, 2), (101.6, 2), (114.3, 3),
];
const _aluSq = <(double, double)>[
  (15, 1.5), (20, 1.5), (20, 2), (25, 2), (30, 2), (30, 3), (40, 2), (40, 3), (40, 4), (50, 2), (50, 3), (50, 4),
  (60, 3), (60, 4), (80, 3), (80, 4), (100, 3), (100, 4), (100, 5), (120, 4), (150, 5),
];
const _aluRect = <(double, double, double)>[
  (30, 15, 2), (30, 20, 2), (40, 20, 2), (40, 30, 2), (50, 20, 2), (50, 25, 2), (50, 30, 2), (50, 30, 3),
  (60, 30, 2), (60, 40, 3), (80, 40, 2), (80, 40, 3), (80, 40, 4), (100, 40, 3), (100, 50, 3), (100, 50, 4),
  (120, 60, 4), (150, 50, 4), (200, 100, 5),
];
const _aluRound = <(double, double)>[
  (10, 1), (12, 1), (16, 1.5), (20, 1.5), (20, 2), (25, 2), (30, 2), (30, 3), (35, 2), (40, 2), (40, 3), (50, 2),
  (50, 3), (50, 5), (60, 3), (60, 5), (80, 3), (80, 5), (100, 3), (100, 5), (120, 5), (150, 5),
];
const _aluL = <(double, double)>[
  (15, 2), (20, 2), (25, 2), (30, 3), (40, 3), (40, 4), (50, 3), (50, 5), (60, 5), (80, 6), (100, 8),
];
const _aluFlat = <(double, double)>[
  (15, 2), (20, 2), (20, 3), (25, 3), (30, 3), (30, 5), (40, 3), (40, 5), (50, 3), (50, 5), (50, 10), (60, 5),
  (60, 10), (80, 5), (80, 10), (100, 5), (100, 10), (150, 10), (200, 10),
];

const double _inoxRho = 7900, _aluRho = 2700;

List<SteelProfile> _sorted(Iterable<SteelProfile> l) => _merge(const [], l);

/// Grupos para filtrar el prontuario.
const sectionGroups = <(String, String)>[
  ('vigas', 'Vigas I y H'),
  ('u', 'Perfiles U'),
  ('angulares', 'Angulares y T'),
  ('tubos', 'Tubos'),
  ('macizos', 'Macizos y llantas'),
  ('conformados', 'Chapa plegada'),
  ('internacional', 'Británicas y americanas'),
  ('inoxalu', 'Inox y aluminio'),
  ('otros', 'Carriles y celosías'),
];

const _groupOf = <String, String>{
  'ipe': 'vigas', 'ipea': 'vigas', 'ipeo': 'vigas', 'ipn': 'vigas', 'heaa': 'vigas', 'hea': 'vigas', 'heb': 'vigas',
  'hem': 'vigas', 'hd': 'vigas', 'upn': 'u', 'upe': 'u', 'uap': 'u', 'l': 'angulares', 'ld': 'angulares',
  't': 'angulares', 'shs': 'tubos', 'rhs': 'tubos', 'chs': 'tubos', 'cerrajeria': 'tubos', 'gas': 'tubos',
  'r': 'macizos', 'cuadradillo': 'macizos', 'llanta': 'macizos', 'c': 'conformados', 'z': 'conformados',
  'sigma': 'conformados', 'omega': 'conformados', 'uplegada': 'conformados', 'lplegado': 'conformados',
  'ub': 'internacional', 'uc': 'internacional', 'w': 'internacional', 's': 'internacional', 'inox': 'inoxalu',
  'alu': 'inoxalu', 'carril': 'otros', 'celosia': 'otros',
};

// Medidas de las series de siempre que faltaban.
List<SteelProfile> _moreIpe() => [for (final (kg, h, b, tw, tf) in _ipe750) iSection('IPE 750x$kg', ProfileFamily.ipe, h, b, tw, tf, 17)];
List<SteelProfile> _moreUpn() => [for (final (n, b, tw, tf, r) in _upnSmall) uSection('UPN $n', n.toDouble(), b, tw, tf, r)];
List<SteelProfile> _moreLEqual() => [for (final e in _lEqualGrid.entries) for (final t in e.value) lEqual(e.key, t)];
List<SteelProfile> _moreLUnequal() =>
    [for (final e in _lUnequalGrid.entries) for (final t in e.value) lSection(e.key.$1, e.key.$2, t)];
List<SteelProfile> _moreShs() => [for (final e in _shsGrid.entries) for (final t in e.value) _shsOf(e.key, t)];
List<SteelProfile> _moreRhs() =>
    [for (final e in _rhsGrid.entries) for (final t in e.value) rhsOf(e.key.$1, e.key.$2, t)];
SteelProfile _chs2(double d, double t) => _named(_chsOf(d, t), 'CHS ${_n2(d)}x${_n2(t)}');
List<SteelProfile> _moreChs() => [for (final e in _chsGrid.entries) for (final t in e.value) _chs2(e.key, t)];
List<SteelProfile> _moreRound() => [for (final d in _roundAll) _roundOf(d)];
List<SteelProfile> _moreSquare() => [for (final a in _squareAll) squareBar(a)];
List<SteelProfile> _moreFlat() => [
      for (final e in _flatRange.entries)
        for (final w in _flatWidths)
          if (w >= e.value.$1 && w <= e.value.$2 && w > e.key) flatOf(w, e.key)
    ];
List<SteelProfile> _moreC() => [for (final e in _cGrid.entries) for (final t in e.value) cSection(e.key.$1, e.key.$2, e.key.$3, t)];
List<SteelProfile> _moreZ() => [for (final e in _zGrid.entries) for (final t in e.value) zSection(e.key.$1, e.key.$2, e.key.$3, t)];
List<SteelProfile> _moreOmega() => [for (final (h, b, f, t) in _omegaMore) omegaSection(h, b, f, t)];

/// Series que se añaden al prontuario.
List<SectionSeries> _moreSeries() {
  const inch = 25.4;
  SteelProfile us(String pre, (String, double, double, double, double) e) => iSection(
      '$pre ${e.$1}', ProfileFamily.ipe, e.$2 * inch, e.$3 * inch, e.$4 * inch, e.$5 * inch, e.$2 < 12 ? 0.3 * inch : 0.5 * inch);
  return [
    SectionSeries('ipea', 'IPE A', 'IPE A · doble T aligerada', SectionShape.i, 'UNE-EN 10365',
        'IPE de alma y alas más finas: mismo canto nominal con menos peso. Correas y viguetas poco cargadas.',
        ['ipe a', 'ipea', 'ipe aligerado', 'ipe ligero'], ['correas', 'viguetas', 'vigas poco cargadas'],
        [for (final (n, h, b, tw, tf, r) in _ipeA) iSection('IPE A $n', ProfileFamily.ipe, h, b, tw, tf, r)]),
    SectionSeries('ipeo', 'IPE O', 'IPE O · doble T reforzada', SectionShape.i, 'UNE-EN 10365',
        'IPE de alma y alas más gruesas: más capacidad sin cambiar de canto nominal.',
        ['ipe o', 'ipeo', 'ipe reforzado', 'ipe pesado'], ['vigas con poco canto disponible', 'dinteles cargados'],
        [for (final (n, h, b, tw, tf, r) in _ipeO) iSection('IPE O $n', ProfileFamily.ipe, h, b, tw, tf, r)]),
    SectionSeries('heaa', 'HEAA', 'HEAA · H de alas anchas extraligera', SectionShape.h, 'UNE-EN 10365',
        'La H más ligera de cada canto. Pilares y vigas donde manda la rigidez y no la carga.',
        ['heaa', 'he aa', 'hea a', 'h extraligera'], ['pilares poco cargados', 'vigas de cubierta'],
        [for (final (n, h, b, tw, tf, r) in _heaa) iSection('HEAA $n', ProfileFamily.heb, h, b, tw, tf, r)]),
    SectionSeries('hd', 'HD', 'HD · pilares de alas anchas', SectionShape.h, 'UNE-EN 10365',
        'H de pilar con alas muy gruesas; el nombre da el canto nominal y el peso (kg/m).',
        ['hd', 'pilar hd', 'h de pilar'], ['pilares de edificio', 'apeos de mucha carga'],
        [for (final (n, h, b, tw, tf) in _hd) iSection('HD $n', ProfileFamily.heb, h, b, tw, tf, 15)]),
    SectionSeries('uap', 'UAP', 'UAP · U de alas paralelas (serie francesa)', SectionShape.u, 'NF A 45-255',
        'U de alas paralelas de la serie francesa; equivale en uso a la UPE.',
        ['uap', 'u francesa'], ['zancas', 'bastidores', 'vigas de borde'],
        [for (final (n, b, tw, tf, r) in _uap) uSection('UAP $n', n.toDouble(), b, tw, tf, r)]),
    SectionSeries('cerrajeria', 'Tubo de cerrajería', 'Tubo de cerrajería y mueble (pared fina)', SectionShape.shs,
        'UNE-EN 10305-3 / EN 10305-5',
        'Tubo soldado de precisión de 1 a 1,5 mm de pared, cuadrado, rectangular y redondo. No es estructural: '
            'barrotes, marcos, muebles y carpintería metálica.',
        ['tubo de cerrajeria', 'tubo de mueble', 'tubo mueble', 'tubo de muebleria', 'tubo de pared fina',
          'tubo fino', 'tubo decorativo', 'perfil tubular', 'cano', 'tubular'],
        ['barrotes y marcos', 'muebles metálicos', 'cancelas ligeras', 'estanterías'],
        [
          ..._sorted([for (final b in _thinSquare) for (final t in _thinT) _shsOf(b, t)]),
          ..._sorted([for (final (h, b) in _thinRect) for (final t in _thinT) rhsOf(h, b, t)]),
          ..._sorted([for (final d in _thinRound) for (final t in [..._thinT, 2.0]) _chs2(d, t)]),
        ]),
    SectionSeries('gas', 'Tubo de pulgadas', 'Tubo de pulgadas (tubería, serie media)', SectionShape.chs, 'UNE-EN 10255',
        'Tubería de acero de rosca gas, que en el taller se pide por pulgadas: 1/2" = 21,3 mm, 1" = 33,7, '
            '1 1/2" = 48,3, 2" = 60,3. Pasamanos, barandillas y postes.',
        ['tubo de pulgada', 'tubo de pulgadas', 'tubo gas', 'tubo de gas', 'tuberia', 'tubo negro',
          'tubo galvanizado', 'caneria', 'tubo de fontaneria', 'tubo din 2440'],
        ['pasamanos', 'barandillas', 'postes y mástiles pequeños'],
        [for (final (_, d, t) in pipeSizes) _chs2(d, t)]),
    SectionSeries('sigma', 'Sigma', 'Correa sigma (Σ) de chapa plegada', SectionShape.c, 'UNE-EN 10162 / EN 1993-1-3',
        'C con el alma rehundida, que la hace más estable: correas de más luz con menos espesor.',
        ['sigma', 'perfil sigma', 'correa sigma'], ['correas de cubierta de mucha luz', 'correas de fachada'],
        [for (final e in _sigmaGrid.entries) for (final t in e.value) sigmaSection(e.key.$1, e.key.$2, e.key.$3, t)]),
    SectionSeries('uplegada', 'U plegada', 'U de chapa plegada (sin labios)', SectionShape.u, 'UNE-EN 10162',
        'U abierta doblada en plegadora o perfiladora, a la medida que haga falta.',
        ['u plegada', 'u plegado', 'u conformada', 'u de chapa', 'canal plegado', 'perfil u plegado', 'ue'],
        ['remates', 'guías y carriles de puerta', 'cercos', 'bastidores ligeros'],
        [for (final e in _uFoldedGrid.entries) for (final t in e.value) uFolded(e.key.$1, e.key.$2, t)]),
    SectionSeries('lplegado', 'L plegado', 'Angular de chapa plegada', SectionShape.l, 'UNE-EN 10162',
        'Angular doblado de chapa, de alas iguales o desiguales y poco espesor.',
        ['angular plegado', 'angulo plegado', 'l plegado', 'l plegada', 'angular de chapa', 'esquinero'],
        ['remates y esquineros', 'cercos de chapa', 'soportes ligeros'],
        [for (final e in _lFoldedGrid.entries) for (final t in e.value) lFolded(e.key.$1, e.key.$2, t)]),
    SectionSeries('ub', 'UB', 'UB · vigas británicas (Universal Beam)', SectionShape.i, 'BS 4-1 / EN 10365',
        'Doble T británica: canto x ancho nominales x peso en kg/m. Equivale en uso a IPE/HEA.',
        ['ub', 'universal beam', 'viga universal', 'viga inglesa', 'viga britanica'],
        ['vigas y dinteles en proyectos con norma británica'],
        [for (final (n, h, b, tw, tf, r) in _ub) iSection('UB $n', ProfileFamily.ipe, h, b, tw, tf, r)]),
    SectionSeries('uc', 'UC', 'UC · pilares británicos (Universal Column)', SectionShape.h, 'BS 4-1 / EN 10365',
        'H británica de pilar: canto x ancho nominales x peso en kg/m. Equivale en uso a HEB/HEM.',
        ['uc', 'universal column', 'columna universal', 'pilar ingles', 'pilar britanico'],
        ['pilares en proyectos con norma británica'],
        [for (final (n, h, b, tw, tf, r) in _uc) iSection('UC $n', ProfileFamily.heb, h, b, tw, tf, r)]),
    SectionSeries('w', 'W', 'W · vigas americanas de ala ancha (IPR)', SectionShape.i, 'ASTM A6 / A992',
        'Perfil americano: canto en pulgadas x peso en libras por pie. En México se llama IPR o IR; '
            'las más anchas hacen de pilar.',
        ['w', 'perfil w', 'viga w', 'wide flange', 'ipr', 'viga ipr', 'ir', 'viga americana', 'wf'],
        ['vigas y pilares en proyectos con norma americana'],
        [for (final e in _w) us('W', e)]),
    SectionSeries('s', 'S', 'S · vigas americanas estándar (IPS)', SectionShape.i, 'ASTM A6',
        'Doble T americana de alas inclinadas (la antigua «I beam»); en México, IPS o IE. Equivale a la IPN.',
        ['perfil s', 'viga s', 'i beam', 'ips', 'viga ips', 'ie', 'american standard'],
        ['vigas carril', 'rehabilitación'],
        [for (final e in _sUs) us('S', e)]),
    SectionSeries('inox', 'Inoxidable', 'Tubo de acero inoxidable', SectionShape.shs, 'UNE-EN 10296-2 / EN ISO 1127',
        'Tubo soldado de inoxidable (AISI 304 o 316), con su peso propio (7,9 kg/dm³). Para calcular con él, '
            'escribe el tubo y «en inox» en la descripción.',
        ['tubo inox', 'tubo de inox', 'tubo inoxidable', 'tubo de acero inoxidable', 'inox pulido', 'inox satinado'],
        ['barandillas', 'pasamanos', 'mobiliario', 'ambiente marino o de piscina'],
        [
          for (final (b, t) in _inoxSq) _named(_shsOf(b, t), 'Inox SHS ${_n(b)}x${_n(t)}', null, _inoxRho),
          for (final (h, b, t) in _inoxRect) _named(rhsOf(h, b, t), 'Inox RHS ${_n(h)}x${_n(b)}x${_n(t)}', null, _inoxRho),
          for (final (d, t) in _inoxRound) _named(_chsOf(d, t), 'Inox CHS ${_n2(d)}x${_n2(t)}', null, _inoxRho),
        ]),
    SectionSeries('alu', 'Aluminio', 'Perfiles de aluminio (tubo, angular y pletina)', SectionShape.shs, 'UNE-EN 755-2 / EN 755-9',
        'Perfiles extruidos de aluminio 6060/6063 T5-T6, con su peso propio (2,7 kg/dm³, un tercio del acero). '
            'Para calcular con ellos, escribe el perfil y «en aluminio».',
        ['tubo de aluminio', 'perfil de aluminio', 'aluminio extruido', 'angular de aluminio', 'pletina de aluminio'],
        ['cerramientos ligeros', 'pérgolas', 'barandillas', 'bastidores'],
        [
          for (final (b, t) in _aluSq) _named(_shsOf(b, t), 'Alu SHS ${_n(b)}x${_n(t)}', null, _aluRho),
          for (final (h, b, t) in _aluRect) _named(rhsOf(h, b, t), 'Alu RHS ${_n(h)}x${_n(b)}x${_n(t)}', null, _aluRho),
          for (final (d, t) in _aluRound) _named(_chsOf(d, t), 'Alu CHS ${_n2(d)}x${_n2(t)}', null, _aluRho),
          for (final (b, t) in _aluL) _named(lFolded(b, b, t), 'Alu L ${_n(b)}x${_n(t)}', null, _aluRho),
          for (final (w, t) in _aluFlat) _named(flatOf(w, t), 'Alu pletina ${_n(w)}x${_n(t)}', null, _aluRho),
        ]),
    SectionSeries('carril', 'Carril', 'Carriles de grúa y de vía', SectionShape.rail, 'DIN 536-1 / UNE-EN 13674',
        'Carriles de puente grúa (A45 a A120) y Vignole (S10 a 60E1). Propiedades con un modelo simplificado '
            'de cabeza, alma y patín: orientativas.',
        ['carril', 'rail', 'riel', 'carril de grua', 'carril burbach', 'carril vignole', 'via', 'carril de rodadura'],
        ['camino de rodadura de puente grúa', 'vías de carro y de puerta pesada'],
        [
          for (final (n, h, k, b, s) in _railA) railSection('Carril $n', h, k, b, s, 0.48 * h, 0.16 * h),
          for (final (n, h, k, b, s) in _railV) railSection('Carril $n', h, k, b, s, 0.16 * h, 0.15 * h),
        ]),
    SectionSeries('celosia', 'Celosía ligera', 'Celosía ligera (vigueta de angulares y redondo)', SectionShape.truss,
        'EN 1993-1-1',
        'Vigueta de celosía soldada en taller: cada cordón son dos angulares y las diagonales un redondo en zigzag '
            'a 45°. El nombre da el canto y el angular de los cordones.',
        ['celosia ligera', 'cercha ligera', 'vigueta de celosia', 'viga de celosia', 'joist', 'cercha de angulares',
          'viga en celosia', 'viga armada ligera'],
        ['correas y viguetas de mucha luz', 'cubiertas ligeras', 'altillos diáfanos'],
        [for (final (h, b, t, d) in _joists) latticeJoist(h, b, t, d)]),
  ];
}

// --- Rejilla electrosoldada (tramex) --------------------------------------------

/// Rejilla de pletinas portantes: malla, pletina y lo que aguanta.
class GratingType {
  /// Separación de portantes y de transversales (mm).
  final double pitch, crossPitch;

  /// Pletina portante: canto x espesor (mm).
  final double h, t;
  const GratingType(this.pitch, this.crossPitch, this.h, this.t);

  String get name => 'Tramex ${_n(pitch)}x${_n(crossPitch)} · pletina ${_n(h)}x${_n(t)}';

  /// Peso (kg/m²): portantes, varilla transversal de 5 mm y un 6 % de marco.
  double get kgM2 => ((1000 / pitch) * h * t + (1000 / crossPitch) * 20) * 7850 / 1e6 * 1.06;

  /// Luz máxima (m) entre apoyos para una carga repartida [q] (kN/m²), con
  /// S235, flecha L/200 y sin contar el reparto de las transversales.
  double maxSpan(double q) {
    final w = q * pitch / 1000; // N/mm por portante
    final wel = t * h * h / 6, i = t * h * h * h / 12;
    final lStrength = math.sqrt(8 * wel * (235 / 1.05) / (1.5 * w));
    final lDeflection = math.pow(384 * 210000 * i / (5 * w * 200), 1 / 3).toDouble();
    return math.min(lStrength, lDeflection) / 1000;
  }
}

const gratingTypes = <GratingType>[
  GratingType(30, 30, 20, 2), GratingType(30, 30, 25, 2), GratingType(30, 30, 30, 2), GratingType(30, 30, 30, 3),
  GratingType(30, 30, 40, 3), GratingType(30, 30, 50, 3), GratingType(34, 38, 25, 2), GratingType(34, 38, 30, 2),
  GratingType(34, 38, 30, 3), GratingType(34, 38, 40, 3), GratingType(34, 38, 40, 4), GratingType(34, 38, 50, 5),
  GratingType(34, 38, 60, 5), GratingType(34, 76, 30, 3), GratingType(34, 76, 40, 3),
];

/// Chapa lagrimada (estriada): peso en kg/m² para un espesor de base en mm
/// (el relieve añade unos 2 kg/m²).
double checkerPlateKgM2(double tMm) => tMm * 7.85 + 2;
