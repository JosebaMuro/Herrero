/// Carta RAL Classic (los colores de uso habitual en cerrajería y carpintería
/// metálica) y lectura del color en el texto de una descripción.
///
/// Los valores RGB son sRGB aproximados (la carta oficial no tiene una conversión
/// única); bastan para el render y para el prompt de la foto IA.
library;

class RalColor {
  final int code;
  final String name; // nombre en castellano
  final String english; // para el prompt de la foto IA
  final int rgb; // 0xRRGGBB
  const RalColor(this.code, this.name, this.english, this.rgb);

  double get r => ((rgb >> 16) & 0xff) / 255;
  double get g => ((rgb >> 8) & 0xff) / 255;
  double get b => (rgb & 0xff) / 255;

  /// Luminancia relativa (0 negro – 1 blanco).
  double get luminance => 0.2126 * r + 0.7152 * g + 0.0722 * b;

  /// «RAL 9005 Negro intenso».
  String get label => 'RAL $code $name';

  @override
  bool operator ==(Object other) => other is RalColor && other.code == code;
  @override
  int get hashCode => code;
  @override
  String toString() => label;
}

const ralColors = <RalColor>[
  RalColor(1013, 'Blanco perla', 'oyster white', 0xEAE6CA),
  RalColor(1015, 'Marfil claro', 'light ivory', 0xE6D690),
  RalColor(1021, 'Amarillo colza', 'bright yellow', 0xF3A505),
  RalColor(2004, 'Naranja puro', 'bright orange', 0xF44611),
  RalColor(3000, 'Rojo vivo', 'flame red', 0xAF2B1E),
  RalColor(3005, 'Rojo vino', 'wine red', 0x5E2129),
  RalColor(3009, 'Rojo óxido', 'oxide red', 0x642424),
  RalColor(3020, 'Rojo tráfico', 'traffic red', 0xCC0605),
  RalColor(5010, 'Azul genciana', 'gentian blue', 0x0E294B),
  RalColor(5012, 'Azul luminoso', 'light blue', 0x3B83BD),
  RalColor(5015, 'Azul celeste', 'sky blue', 0x2271B3),
  RalColor(6005, 'Verde musgo', 'dark moss green', 0x114232),
  RalColor(6009, 'Verde abeto', 'fir green', 0x31372B),
  RalColor(6018, 'Verde amarillento', 'yellow green', 0x57A639),
  RalColor(7011, 'Gris hierro', 'iron grey', 0x434B4D),
  RalColor(7015, 'Gris pizarra', 'slate grey', 0x434750),
  RalColor(7016, 'Gris antracita', 'anthracite grey', 0x293133),
  RalColor(7022, 'Gris sombra', 'umbra grey', 0x332F2C),
  RalColor(7024, 'Gris grafito', 'graphite grey', 0x474A51),
  RalColor(7030, 'Gris piedra', 'stone grey', 0x8B8C7A),
  RalColor(7035, 'Gris luminoso', 'light grey', 0xD7D7D7),
  RalColor(7037, 'Gris polvo', 'dusty grey', 0x7D7F7D),
  RalColor(7039, 'Gris cuarzo', 'quartz grey', 0x6C6960),
  RalColor(7040, 'Gris ventana', 'window grey', 0x9DA1AA),
  RalColor(8014, 'Marrón sepia', 'sepia brown', 0x382C1E),
  RalColor(8017, 'Marrón chocolate', 'chocolate brown', 0x45322E),
  RalColor(8019, 'Marrón grisáceo', 'grey brown', 0x403A3A),
  RalColor(9001, 'Blanco crema', 'cream white', 0xFDF4E3),
  RalColor(9005, 'Negro intenso', 'jet black', 0x0A0A0A),
  RalColor(9006, 'Aluminio blanco', 'silver metallic', 0xA5A5A5),
  RalColor(9007, 'Aluminio gris', 'grey metallic', 0x8F8F8F),
  RalColor(9010, 'Blanco puro', 'pure white', 0xF7F9EF),
  RalColor(9011, 'Negro grafito', 'graphite black', 0x1C1C1C),
  RalColor(9016, 'Blanco tráfico', 'traffic white', 0xF6F6F6),
];

/// Los que se ofrecen primero en el selector de color del render.
const ralFavorites = [9005, 7016, 9016, 7035, 9006, 7011, 6005, 3000, 3009, 5010, 8017, 1015];

RalColor? ralByCode(int code) {
  for (final c in ralColors) {
    if (c.code == code) return c;
  }
  // Código que no está en la tabla: color genérico de su familia (el primer dígito
  // da el tono en la carta RAL Classic).
  final fam = code ~/ 1000;
  if (code < 1000 || code > 9023) return null;
  const generic = {
    1: ('Amarillo', 'yellow', 0xD9B23A),
    2: ('Naranja', 'orange', 0xE0631E),
    3: ('Rojo', 'red', 0xA02128),
    4: ('Violeta', 'violet', 0x6C4675),
    5: ('Azul', 'blue', 0x1F4E8C),
    6: ('Verde', 'green', 0x2E5E3A),
    7: ('Gris', 'grey', 0x7A7E80),
    8: ('Marrón', 'brown', 0x5A3D2B),
    9: ('Blanco / negro', 'neutral', 0xB0B0B0),
  };
  final g = generic[fam]!;
  return RalColor(code, g.$1, g.$2, g.$3);
}

/// Nombres de color de la descripción → RAL habitual (texto sin tildes, minúsculas).
/// Los compuestos van antes que el nombre suelto («gris claro» antes que «gris»).
const _byName = <(String, int)>[
  ('negro forja', 9005),
  ('negro mate', 9005),
  ('negro grafito', 9011),
  ('blanco roto', 9001),
  ('blanco crema', 9001),
  ('blanco perla', 1013),
  ('blanco puro', 9010),
  ('gris antracita', 7016),
  ('antracita', 7016),
  ('gris oscuro', 7016),
  ('gris claro', 7035),
  ('gris perla', 7035),
  ('gris plata', 9006),
  ('plateado', 9006),
  ('plata', 9006),
  ('gris grafito', 7024),
  ('grafito', 7024),
  ('gris pizarra', 7015),
  ('gris hierro', 7011),
  ('gris forja', 7011),
  ('gris piedra', 7030),
  ('rojo oxido', 3009),
  ('minio', 3009),
  ('granate', 3005),
  ('burdeos', 3005),
  ('azul cielo', 5015),
  ('celeste', 5015),
  ('azul claro', 5012),
  ('verde oscuro', 6009),
  ('verde carruaje', 6009),
  ('verde claro', 6018),
  ('marron forja', 8017),
  ('marfil', 1015),
  ('beige', 1015),
  ('crema', 9001),
  ('negro', 9005),
  ('blanco', 9016),
  ('gris', 7016),
  ('verde', 6005),
  ('rojo', 3000),
  ('azul', 5010),
  ('marron', 8017),
  ('amarillo', 1021),
  ('naranja', 2004),
];

String _plain(String s) => s
    .toLowerCase()
    .replaceAll('á', 'a')
    .replaceAll('é', 'e')
    .replaceAll('í', 'i')
    .replaceAll('ó', 'o')
    .replaceAll('ú', 'u');

/// Color que dice el texto: un código («RAL 9005», «ral9016») o un nombre
/// («negro», «gris antracita»). null si no habla de color.
RalColor? ralFromText(String text) {
  final t = _plain(text);
  final code = RegExp(r'\bral\s*-?\s*(\d{4})\b').firstMatch(t);
  if (code != null) {
    final c = ralByCode(int.parse(code[1]!));
    if (c != null) return c;
  }
  for (final (name, ral) in _byName) {
    if (RegExp('\\b$name\\b').hasMatch(t)) return ralByCode(ral);
  }
  return null;
}
