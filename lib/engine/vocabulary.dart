/// Vocabulario técnico del oficio (estructura metálica, calderería ligera y
/// cerrajería) y regionalismos. Sirve para dos cosas:
///  1. [canonicalize] reescribe sinónimos, abreviaturas, faltas habituales y
///     números escritos con letra a la forma que entiende el intérprete.
///  2. [glossary] es el diccionario que se muestra en la app.
library;

import 'spanish.dart';

class TradeTerm {
  final String term;
  final String meaning;
  final String category;
  final List<String> aka;
  const TradeTerm(this.term, this.category, this.meaning, [this.aka = const []]);
}

const glossaryCategories = [
  'Perfiles y materiales',
  'Elementos estructurales',
  'Uniones y soldadura',
  'Procesos de soldadura',
  'Calidad, inspección y ensayos',
  'Cerrajería y herrajes',
  'Herrería y forja',
  'Calderería',
  'Cubiertas, suelos y cerramientos',
  'Escaleras y barandillas',
  'Geometría y cálculo',
  'Cimentación y anclajes',
  'Acabados y protección',
];

/// Reglas de reescritura (texto ya normalizado: minúsculas y sin tildes).
/// El orden importa: primero unidades y números, luego términos.
const List<(String, String)> _unitRules = [
  (r'(\d)\s*(?:ml|m\.l\.|metros lineales|metro lineal|m lineales)(?![a-z])', r'$1 m de longitud'),
  (r'(\d)\s*(?:mtrs?|mt|mtr)\.?(?![a-z0-9])', r'$1 m'),
  (r'(\d)\s*(?:metros cuadrados|mts2|mt2|m\^2|mtrs2)', r'$1 m2'),
  (r'(\d)\s*(?:metros cubicos|mts3|m\^3)', r'$1 m3'),
  (r'(\d)\s*(?:centimetros|cms)(?![a-z])', r'$1 cm'),
  (r'(\d)\s*(?:milimetros)(?![a-z])', r'$1 mm'),
  (r'(\d)\s*(?:kilos|kgs|kilogramos|kilo)(?![a-z])', r'$1 kg'),
  (r'(\d)\s*(?:toneladas|tonelada|tns?|tm)(?![a-z])', r'$1 t'),
  (r'(\d)\s*(?:kilonewtons?|kilonewton)(?![a-z])', r'$1 kn'),
];

/// Prefijos (raíces de palabra): solo se exige separación por la izquierda.
const List<(String, String)> _prefixRules = [
  (r'sandwitch|sanwich|sandwic(?!h)|sandwhich|sandwch|sanguich', 'sandwich'),
  (r'galbaniz', 'galvaniz'),
  (r'termolacad|lacado al horno', 'lacad'),
  (r'zincad\w*|cincad\w*|galvanizacion', 'galvanizado'),
  (r'antioxid\w*', 'imprimacion'),
];

/// Palabras o expresiones completas.
const List<(String, String)> _termRules = [
  // --- Medidas -------------------------------------------------------------
  ('luz libre|vano libre|claro libre|luz entre apoyos|luz entre pilares', 'luz'),
  ('altura a salvar|(?:salvar|salve|salva|salvando) (?:un |el )?desnivel|desnivel entre plantas|altura de planta|de suelo a suelo|altura entre plantas|altura entre forjados', 'altura'),
  ('ancho de paso|ancho util|anchura util|anchura libre|ancho libre', 'ancho'),
  ('longitud total|largo total|desarrollo total', 'longitud'),
  ('hueco de paso|paso libre|luz de paso|vano de (?:la )?puerta|ancho de (?:la )?puerta|apertura libre', 'hueco'),
  ('separacion entre ejes|distancia entre ejes|entre ejes', 'intereje'),
  ('altura de cumbrera|altura a cumbrera|altura en cumbrera|altura maxima en cumbrera', 'cumbrera'),
  // --- Tipologías y elementos --------------------------------------------
  // escaleras
  (
    'escalera (?:en |de )?(?:espiral|helicoidal|circular)|escalera caracol|escalera de caracola|escala de caragol|'
        'escalera de cargol',
    'escalera de caracol',
  ),
  (
    'escalera (?:en|de) (?:l|ele|escuadra|angulo)|escalera de cuarto de vuelta|escalera con (?:un )?giro de 90(?: grados)?|'
        'escalera de (?:dos|2) tramos en l|escalera con (?:un )?giro(?! de 180)',
    'escalera en l',
  ),
  (
    'escalera (?:en|de) (?:u|ida y vuelta)|escalera de (?:media|1/2) vuelta|escalera con (?:un )?giro de 180(?: grados)?|'
        'escalera imperial|escalera de (?:dos|2) tramos paralelos',
    'escalera en u',
  ),
  (
    'escaleras? marineras?|escalas? marineras?|escaleras? de gato|escaleras? verticales?|escalas? verticales?|'
        'escaleras? de pates|escalas? de pates|escalas? fijas?|escaleras? de mano fijas?|escaleras? de bomberos|'
        'escalerillas? verticales?',
    'escala de gato',
  ),
  (
    'escalera (?:de|con) (?:una )?zanca central|escalera de espina(?: de pez| central)?|escalera de viga central|'
        'escalera (?:volada|flotante|en voladizo)|escalera de peldanos volados|peldanos volados',
    'escalera de zanca central',
  ),
  ('eskailera|escaleira|escalerilla(?! vertical)', 'escalera'),
  ('contra ?huellas?|contra-huellas?|tabicas?', 'contrahuella'),
  ('mamperlan(?:es)?|bocel(?:es)?|narices de peldano|cantoneras? de peldano', 'mamperlan'),
  // barandillas y pasamanos
  (
    'asideros?|agarraderos?|barras? de apoyo|barras? de sujecion|pasamanos (?:de|a la|a|en la|en|sobre la|anclados? a la|'
        'fijados? a la|sujetos? a la|adosados? a la) (?:pared|muro|paramento)|pasamanos murale?s?|pasamanos adosados?',
    'pasamanos a pared',
  ),
  ('pasamano(?!s)|pasamans|passama|pasa manos|pasa-manos', 'pasamanos'),
  ('barana|baranes|varandas?|barandela', 'barandilla'),
  ('guarda ?cuerpos', 'guardacuerpos'),
  ('balaustr(?:e|o|illo)s?', 'barrotes'),
  ('pilastras?', 'montantes'),
  ('zocalos?|rodapies|guarda ?pies|plinto|chapa de pie|pletina de pie|tope de pie', 'rodapie'),
  ('cristal(?:es)?|acristalad[ao]s?|vidrios', 'vidrio'),
  ('cables? de acero|cables? inox(?:idable)?|cables? tensados?|sirgas?|tensores', 'cables'),
  (
    'chapa (?:micro)?perforada|chapa troquelada|deploye|metal desplegado|metal expandido|chapa desplegada',
    'chapa perforada',
  ),
  ('barrotes horizontales|travesanos horizontales|barras horizontales|tubos horizontales', 'barras horizontales'),
  // rejas, puertas y vallas
  (
    'rejas? (?:de|para|en) (?:la |las |una |el |los |mis |mi )?(?:ventanas?|balcon(?:es)?|huecos? de ventana)|'
        'rejas? de seguridad|rejas? antirrobo|rejas? de forja|protecci?on(?:es)? (?:de|para) (?:las |la )?ventanas?|'
        'enrejados? de ventanas?|rejeria',
    'reja de ventana',
  ),
  ('batientes?|practicables?', 'abatible'),
  ('corredizas?|deslizantes?|correderas', 'corredera'),
  ('cierre perimetral|cerramiento perimetral|tapias? metalicas?|cerca metalica|tanca', 'cerramiento de parcela'),
  ('mallas? (?:de )?hercules|paneles? rigidos?|mallas? rigidas?|mallas? de panel', 'malla electrosoldada'),
  ('mallas? (?:de )?(?:gallinero|ganadera|cinegetica|anudada|de alambre|metalica)', 'malla de simple torsion'),
  // pérgolas, porches y altillos
  ('glorietas?', 'cenador'),
  ('soportal(?:es)?', 'porche'),
  ('viseras?|tejadillo de entrada|cubre ?puertas?|guardapolvos?', 'tejadillo'),
  ('tabanco|sobrao|soberao|desvan|piso de arriba', 'altillo'),
  ('palets?|paletas?|palles', 'pales'),
  ('diferencial(?:es)? electric[oa]s?|tecles?|aparejo electrico', 'polipasto'),
  ('jacenas?', 'viga'),
  ('pies? derechos?', 'pilares'),
  ('galpon(?:es)?|tinglado', 'nave'),
  ('tranqueras?|tranqueros?|talanqueras?', 'cancela'),
  ('puerta de (?:finca|parcela|cochera|vehiculos|entrada de vehiculos)', 'porton'),
  ('cuchillos?(?: de cubierta)?|tijeras? de cubierta|formas de cubierta', 'cerchas'),
  ('alambrada|cercado|cerco perimetral|vallado perimetral', 'valla'),
  ('pretil(?:es)?|balaustrada|barandado|barandal(?:es)?', 'barandilla'),
  ('astas?(?: de bandera)?', 'mastil'),
  ('escalones|escaloncitos', 'peldanos'),
  ('escalon', 'peldano'),
  ('descansillo|rellano', 'meseta'),
  ('pasadizo|pasillo volado', 'pasarela'),
  ('emparrado|parral', 'pergola'),
  ('columna de alumbrado|poste de luz|poste de alumbrado', 'farola'),
  ('cartel publicitario|valla de publicidad|panel publicitario', 'valla publicitaria'),
  // --- Cubiertas y suelos ---------------------------------------------------
  (
    'panel aislante|panel aislado|chapa aislada|panel de poliuretano|panel termoaislante|chapa sandwich',
    'panel sandwich',
  ),
  ('chapa (?:trapezoidal|perfilada|nervada)', 'chapa grecada'),
  ('chapa (?:minionda|de onda)|zinc ondulado|calaminas?', 'chapa ondulada'),
  ('onduline|placas? asfalticas?|placas? bituminosas?', 'placa asfaltica'),
  ('policarbonato alveolar', 'policarbonato celular'),
  ('placas? traslucidas?|lucernarios?', 'policarbonato'),
  (
    'trames|tramix|tramet|tramez|tramek|emparrillado|rejilla de piso|piso de rejilla|suelo de rejilla|rejilla tramex',
    'tramex',
  ),
  ('chapa (?:estriada|damero|antideslizante|de lagrima|de diamante|diamante|de botones)', 'chapa lagrimada'),
  ('forjado colaborante|chapa colaborante|losa mixta|forjado mixto', 'colaborante'),
  ('placas fotovoltaicas|modulos fotovoltaicos|paneles fv|placas fv|modulos solares', 'paneles solares'),
  // --- Acero y acabados ------------------------------------------------------
  // nombres antiguos de los perfiles H (DIN): IPBl = HEA, IPB = HEB, IPBv = HEM
  // regionalismos de América: perfiles y barras
  ('perfil(?:es)? monten|monten(?:es)?|polin(?:es)? monten|polin(?:es)? c|canal(?:es)? c|costaneras?', 'perfil c'),
  ('ptr|perfil(?:es)? tubular(?:es)? rectangular(?:es)?|hss', 'tubo'),
  ('canos? estructural(?:es)?|canos?', 'tubo'),
  ('platinas?|planchuelas?', 'pletina'),
  ('fierros?', 'hierro'),
  ('rieles', 'carriles'),
  ('riel', 'carril'),
  ('perfil(?:es)? tee|tee', 'perfil t'),
  ('ipbl', 'hea'),
  ('ipbv', 'hem'),
  ('ipb', 'heb'),
  ('doble te|doble t', 'ipe'),
  ('st ?37|ae ?235|a37', 's235'),
  ('a42b?|ae ?275|st ?44', 's275'),
  ('a52b?|ae ?355|st ?52', 's355'),
  ('galva', 'galvanizado'),
  ('pintura en polvo|pintura epoxi|epoxi|poliester en polvo', 'lacado'),
  ('minio|imprimado', 'imprimacion'),
  ('acero patinable|acero autopatinable|oxidado|oxido', 'corten'),
  ('acero inox|inoxidable', 'inox'),
  ('aisi ?304', 'inox 304'),
  ('aisi ?316', 'inox 316'),
  ('aisi ?430', 'inox 430'),
];

const Map<String, num> _numbers = {
  'un': 1,
  'una': 1,
  'uno': 1,
  'dos': 2,
  'tres': 3,
  'cuatro': 4,
  'cinco': 5,
  'seis': 6,
  'siete': 7,
  'ocho': 8,
  'nueve': 9,
  'diez': 10,
  'once': 11,
  'doce': 12,
  'trece': 13,
  'catorce': 14,
  'quince': 15,
  'dieciseis': 16,
  'diecisiete': 17,
  'dieciocho': 18,
  'diecinueve': 19,
  'veinte': 20,
  'veinticinco': 25,
  'treinta': 30,
  'cuarenta': 40,
  'cincuenta': 50,
  'sesenta': 60,
  'cien': 100,
  'mil': 1000,
};

const _units =
    r'metros?|m|cm|mm|kg|t|litros|hojas?|niveles|alturas|baldas|estantes|pales|plantas|pisos|tramos|coches|vanos|porticos';

String _expand(String rep, Match m) => rep.replaceAllMapped(RegExp(r'\$(\d)'), (g) => m.group(int.parse(g[1]!)) ?? '');

/// Reescribe el texto normalizado con el vocabulario canónico.
String canonicalize(String t) {
  var s = fixSpanish(t);
  final words = _numbers.keys.join('|');
  // "cinco mil litros" / "5 mil kg"
  s = s.replaceAllMapped(RegExp('(?<![a-z])($words)\\s+mil(?![a-z])'), (m) => '${_numbers[m[1]!]! * 1000}');
  s = s.replaceAllMapped(RegExp(r'(\d+(?:\.\d+)?)\s+mil(?![a-z])'), (m) => '${(double.parse(m[1]!) * 1000).round()}');
  // Números con letra: "tres metros y medio" -> "3.5 metros"
  s = s.replaceAllMapped(RegExp('(?<![a-z])($words)\\s+($_units)(\\s+y\\s+medio)?(?![a-z])'), (m) {
    final v = _numbers[m[1]!]! + (m[3] != null ? 0.5 : 0);
    return '${v % 1 == 0 ? v.toInt() : v} ${m[2]}';
  });
  s = s.replaceAllMapped(RegExp(r'(\d+)\s+(metros?|m)\s+y\s+medio'), (m) => '${int.parse(m[1]!) + 0.5} ${m[2]}');
  s = s.replaceAll(RegExp(r'(?<![a-z])medio metro'), '0.5 m');
  s = s.replaceAll(RegExp(r'(?<![a-z0-9] )metro y medio'), '1.5 m');
  for (final r in _unitRules) {
    s = s.replaceAllMapped(RegExp(r.$1), (m) => _expand(r.$2, m));
  }
  for (final r in _prefixRules) {
    s = s.replaceAll(RegExp('(?<![a-z])(?:${r.$1})'), r.$2);
  }
  for (final r in _termRules) {
    s = s.replaceAll(RegExp('(?<![a-z])(?:${r.$1})(?![a-z])'), r.$2);
  }
  return s;
}

/// Diccionario del oficio que se muestra en la app.
const List<TradeTerm> glossary = [
  // Perfiles y materiales
  TradeTerm(
    'IPE',
    'Perfiles y materiales',
    'Perfil laminado en doble T de alas estrechas. Trabaja muy bien a flexión en su plano: vigas, correas y dinteles.',
    ['viga doble T'],
  ),
  TradeTerm(
    'HEB / HEA',
    'Perfiles y materiales',
    'Perfil en H de alas anchas (HEB macizo, HEA aligerado). Pilares y vigas muy cargadas.',
    ['perfil H'],
  ),
  TradeTerm(
    'UPN',
    'Perfiles y materiales',
    'Perfil en U de alas inclinadas. Zancas de escalera, bastidores, cercos de cancela y vigas de borde.',
    ['U', 'canal'],
  ),
  TradeTerm('UPE / UAP', 'Perfiles y materiales', 'Perfil en U de alas paralelas; más fácil de unir que el UPN.'),
  TradeTerm(
    'SHS (tubo cuadrado)',
    'Perfiles y materiales',
    'Perfil hueco cuadrado conformado en frío o en caliente. Pilares, montantes, postes y celosías.',
    ['tubo cuadrado', 'cuadradillo'],
  ),
  TradeTerm(
    'RHS (tubo rectangular)',
    'Perfiles y materiales',
    'Perfil hueco rectangular. Largueros, viguetas, bastidores y travesaños.',
    ['tubo rectangular', 'tubo estructural'],
  ),
  TradeTerm('CHS (tubo redondo)', 'Perfiles y materiales', 'Perfil hueco circular. Pasamanos, mástiles y báculos.', [
    'tubo redondo',
  ]),
  TradeTerm(
    'Angular (L)',
    'Perfiles y materiales',
    'Perfil en L de alas iguales o desiguales. Arriostramientos, cantoneras, casquillos y montantes ligeros.',
    ['cantonera', 'ángulo', 'perfil L'],
  ),
  TradeTerm(
    'Pletina',
    'Perfiles y materiales',
    'Llanta o barra plana laminada. Cartelas, orejetas, casquillos y refuerzos.',
    ['llanta', 'platabanda'],
  ),
  TradeTerm(
    'Redondo / varilla',
    'Perfiles y materiales',
    'Barra maciza de sección circular. Tirantes, barrotes y pernos de anclaje.',
    ['varilla', 'barra'],
  ),
  TradeTerm(
    'Cuadradillo',
    'Perfiles y materiales',
    'Barra maciza cuadrada (12, 14, 16 mm…). Barrotes de rejas y barandillas.',
  ),
  TradeTerm(
    'Perfil conformado (C / Z)',
    'Perfiles y materiales',
    'Chapa plegada en frío en forma de C o Z. Correas ligeras de cubierta y fachada.',
    ['correa Z', 'correa C'],
  ),
  TradeTerm('HEM', 'Perfiles y materiales',
      'H de alas anchas reforzada (alas y alma gruesas): la más resistente en poco canto. Pilares de mucha carga y apeos.',
      ['IPBv', 'HEB reforzado']),
  TradeTerm('IPN', 'Perfiles y materiales',
      'Doble T normal de alas inclinadas (serie antigua). Vigas carril de polipasto y rehabilitación de forjados.',
      ['doble T normal']),
  TradeTerm('Angular desigual', 'Perfiles y materiales',
      'Angular con un ala más larga (L 100x50x8). Dinteles de ladrillo, apoyos de forjado y soportes.',
      ['L desigual']),
  TradeTerm('Perfil T', 'Perfiles y materiales', 'T laminada de alas iguales. Marcos de vidrio, claraboyas y soportes.',
      ['T', 'te de hierro']),
  TradeTerm('Omega', 'Perfiles y materiales', 'Perfil de chapa plegada en sombrero. Rastreles y correas ligeras bajo chapa.',
      ['sombrero', 'rastrel']),
  TradeTerm('Tubo oval', 'Perfiles y materiales', 'Tubo de sección oval o elíptica para pasamanos y diseño.',
      ['tubo elíptico']),
  TradeTerm('Chapa / palastro', 'Perfiles y materiales',
      'Producto plano de acero: fina (< 3 mm), media y gruesa (palastro, chapón). Pesa 7,85 kg/m² por mm de espesor.',
      ['plancha', 'chapón', 'palastro']),
  TradeTerm('Chapa galvanizada Z275', 'Perfiles y materiales',
      'Chapa galvanizada en continuo con 275 g/m² de zinc (EN 10346). Correas C/Z, omegas y remates.',
      ['S280GD', 'S350GD']),
  TradeTerm('Damero de aluminio', 'Perfiles y materiales', 'Chapa de aluminio con relieve antideslizante.',
      ['chapa de aluminio lagrimada']),
  TradeTerm('Redondo corrugado (B500S)', 'Perfiles y materiales',
      'Barra corrugada de hormigón armado. En estructura metálica: patillas de placas de anclaje y esperas.',
      ['ferralla', 'corrugado']),
  TradeTerm('Varilla roscada', 'Perfiles y materiales',
      'Barra roscada en toda su longitud (espárrago). Anclajes químicos y tirantes regulables.', ['espárrago', 'barra roscada']),
  TradeTerm('Viga armada', 'Perfiles y materiales',
      'Viga hecha soldando chapas (alas y alma) cuando no hay perfil laminado suficiente o se quiere canto variable.',
      ['viga de chapa', 'PRS']),
  TradeTerm('Viga alveolar', 'Perfiles y materiales',
      'Viga cortada en zigzag y vuelta a soldar con más canto (castellada) o con huecos redondos. Más inercia con el mismo peso.',
      ['viga castellada', 'viga Boyd']),
  TradeTerm('Pilar en cajón / empresillado', 'Perfiles y materiales',
      'Pilar de dos UPN (o angulares) unidos por soldadura continua (cajón) o por presillas (empresillado).',
      ['2 UPN en cajón', 'pilar compuesto']),
  TradeTerm('S235 / S420 / S460', 'Perfiles y materiales',
      'Otros grados del acero estructural: S235 (cerrajería), S420 y S460 (alta resistencia, termomecánicos M/ML).',
      ['A37', 'St 37']),
  TradeTerm('Aceros N y M', 'Perfiles y materiales',
      'Aceros de grano fino: N normalizado (EN 10025-3) y M termomecánico (EN 10025-4). Más tenaces y mejor soldabilidad.',
      ['S355N', 'S355M', 'S355ML']),
  TradeTerm('Tubo estructural (H)', 'Perfiles y materiales',
      'Grados de tubo: S235JRH, S275J0H, S355J2H. EN 10219 conformado en frío; EN 10210 acabado en caliente.',
      ['S275J0H', 'S355J2H']),
  TradeTerm('Inox 304L / 316L', 'Perfiles y materiales',
      'Inoxidables de bajo carbono (1.4307 y 1.4404): no se sensibilizan al soldar. 316L para costa y piscinas.',
      ['1.4307', '1.4404']),
  TradeTerm('Inox dúplex', 'Perfiles y materiales',
      'Inoxidable 1.4462 (2205): doble resistencia que el 304 y muy resistente a cloruros.', ['2205', '1.4462']),
  TradeTerm('Inox ferrítico 430', 'Perfiles y materiales', 'Inoxidable 1.4016, magnético y más barato; solo interiores.',
      ['1.4016']),
  TradeTerm('Aluminio estructural', 'Perfiles y materiales',
      'Aleaciones 6060/6063 (perfilería y acabado), 6061/6082/6005A (estructural) y 5083 (naval, chapa). E = 70 GPa.',
      ['6063', '6082', '5083']),
  TradeTerm(
    'S275 / S355',
    'Perfiles y materiales',
    'Calidades de acero estructural (límite elástico 275 o 355 N/mm²). Antes A42 y A52.',
    ['A42', 'A52', 'St37', 'St52'],
  ),
  TradeTerm('Acero corten', 'Perfiles y materiales', 'Acero autopatinable que forma una pátina de óxido protectora.', [
    'acero patinable',
  ]),
  TradeTerm(
    'Acero inoxidable',
    'Perfiles y materiales',
    'AISI 304 / 316. Barandillas y elementos vistos; se calcula con EN 1993-1-4.',
    ['inox'],
  ),

  // Elementos estructurales
  TradeTerm('Pilar', 'Elementos estructurales', 'Elemento vertical que baja las cargas a la cimentación.', [
    'columna',
    'soporte',
    'pie derecho',
  ]),
  TradeTerm('Viga', 'Elementos estructurales', 'Elemento horizontal que trabaja a flexión.', ['jácena']),
  TradeTerm(
    'Pórtico',
    'Elementos estructurales',
    'Conjunto de dos pilares y el dintel (viga) que los une, normalmente con nudos rígidos.',
  ),
  TradeTerm(
    'Dintel',
    'Elementos estructurales',
    'Viga del pórtico; en naves a dos aguas va inclinada hasta la cumbrera.',
  ),
  TradeTerm(
    'Correa',
    'Elementos estructurales',
    'Viga secundaria que apoya sobre dinteles o cerchas y recibe la chapa de cubierta.',
  ),
  TradeTerm('Larguero de fachada', 'Elementos estructurales', 'Correa vertical de fachada que soporta el cerramiento.'),
  TradeTerm(
    'Cercha',
    'Elementos estructurales',
    'Estructura triangulada que salva una luz trabajando a esfuerzos axiles.',
    ['cuchillo', 'armadura', 'celosía', 'tijera'],
  ),
  TradeTerm(
    'Cordón superior / inferior',
    'Elementos estructurales',
    'Barras longitudinales de una cercha: el superior suele trabajar a compresión y el inferior a tracción.',
  ),
  TradeTerm(
    'Diagonal y montante',
    'Elementos estructurales',
    'Barras interiores de una celosía (inclinadas y verticales).',
  ),
  TradeTerm(
    'Jabalcón',
    'Elementos estructurales',
    'Pieza inclinada que une pilar y viga para acortar la luz o rigidizar el nudo.',
    ['tornapunta'],
  ),
  TradeTerm('Tirante', 'Elementos estructurales', 'Barra que trabaja solo a tracción.', ['tensor']),
  TradeTerm(
    'Cruz de San Andrés',
    'Elementos estructurales',
    'Arriostramiento en X con tirantes o angulares que estabiliza frente a viento y pandeo.',
    ['arriostramiento', 'contraviento', 'cruceta'],
  ),
  TradeTerm(
    'Pilarillo de hastial',
    'Elementos estructurales',
    'Pilar intermedio de la fachada frontal de una nave que recoge el viento.',
  ),
  TradeTerm('Viga carrilera', 'Elementos estructurales', 'Viga por la que rueda un polipasto o puente grúa.', [
    'monorraíl',
  ]),
  TradeTerm('Vigueta', 'Elementos estructurales', 'Viga secundaria de un forjado o pasarela.'),
  TradeTerm('Zuncho', 'Elementos estructurales', 'Viga de atado perimetral.'),
  TradeTerm('Ménsula', 'Elementos estructurales', 'Voladizo empotrado en un extremo.', ['voladizo']),
  TradeTerm('Puntal', 'Elementos estructurales', 'Elemento corto a compresión.'),

  // Uniones y soldadura
  TradeTerm(
    'Placa de anclaje',
    'Uniones y soldadura',
    'Chapa soldada a la base del pilar que se fija a la zapata con pernos.',
    ['placa base'],
  ),
  TradeTerm('Cartela', 'Uniones y soldadura', 'Chapa triangular que refuerza un nudo o una placa.', ['escuadra']),
  TradeTerm(
    'Rigidizador',
    'Uniones y soldadura',
    'Chapa soldada al alma de un perfil para evitar abolladura o transmitir cargas puntuales.',
    ['nervio'],
  ),
  TradeTerm('Casquillo', 'Uniones y soldadura', 'Trozo de angular o chapa que une dos piezas atornilladas.'),
  TradeTerm('Cubrejuntas', 'Uniones y soldadura', 'Chapa que da continuidad a un empalme de perfiles.'),
  TradeTerm('Orejeta', 'Uniones y soldadura', 'Pequeña chapa soldada para atornillar tirantes o arriostramientos.'),
  TradeTerm(
    'Soldadura en ángulo',
    'Uniones y soldadura',
    'Cordón triangular entre dos chapas en T o en solape. Se define por la garganta «a».',
    ['cordón'],
  ),
  TradeTerm(
    'Soldadura a tope',
    'Uniones y soldadura',
    'Une chapas en prolongación, con preparación de bordes (bisel en V, X…).',
  ),
  TradeTerm('Garganta (a)', 'Uniones y soldadura', 'Espesor útil del cordón en ángulo (≈ 0,7 × lado).'),
  TradeTerm('Punteado', 'Uniones y soldadura', 'Puntos de soldadura provisionales para presentar piezas.', ['puntear']),
  TradeTerm(
    'MIG / MAG, electrodo, TIG',
    'Uniones y soldadura',
    'Procesos de soldadura: hilo con gas (135), electrodo revestido (111) y TIG (141).',
  ),
  TradeTerm(
    'Tornillo 8.8 / 10.9',
    'Uniones y soldadura',
    'Tornillos de alta resistencia. Los 10.9 pretensados se usan en uniones resistentes al deslizamiento.',
  ),
  TradeTerm(
    'Unión rígida / articulada',
    'Uniones y soldadura',
    'Rígida: transmite momento (pórticos). Articulada: solo cortante y axil (vigas simplemente apoyadas).',
  ),
  TradeTerm(
    'EXC2',
    'Uniones y soldadura',
    'Clase de ejecución habitual según EN 1090-2 para estructuras de edificación.',
  ),

  // Cerrajería y herrajes
  TradeTerm('Hoja', 'Cerrajería y herrajes', 'Parte móvil de una puerta o cancela.'),
  TradeTerm('Bastidor', 'Cerrajería y herrajes', 'Marco perimetral de tubo que forma la hoja.', ['cerco', 'marco']),
  TradeTerm('Barrote', 'Cerrajería y herrajes', 'Elemento vertical de relleno de rejas, cancelas y barandillas.'),
  TradeTerm('Pernio / bisagra', 'Cerrajería y herrajes', 'Herraje de giro de una hoja abatible.', ['gozne']),
  TradeTerm(
    'Corredera autoportante',
    'Cerrajería y herrajes',
    'Puerta corredera que vuela sobre un carro de rodillos, sin guía en el suelo.',
  ),
  TradeTerm('Guía y rueda', 'Cerrajería y herrajes', 'Carril en el suelo y ruedas de una puerta corredera.'),
  TradeTerm(
    'Cerradero / pasador',
    'Cerrajería y herrajes',
    'Pieza que recibe el pestillo, y cerrojo de fijación de la hoja.',
    ['cerrojo'],
  ),
  TradeTerm('Tope', 'Cerrajería y herrajes', 'Pieza que limita el recorrido de la hoja.'),
  TradeTerm('Pilar de cuelgue', 'Cerrajería y herrajes', 'Poste del que cuelga la hoja abatible.'),
  TradeTerm(
    'Reja de ventana',
    'Cerrajería y herrajes',
    'Enrejado fijo o abatible que protege un hueco: bastidor de pletina, barrotes con hueco ≤ 10–12 cm y garras empotradas en la mocheta.',
    ['rejería', 'reja de forja', 'reja de seguridad'],
  ),
  TradeTerm(
    'Malla electrosoldada / simple torsión',
    'Cerrajería y herrajes',
    'Rellenos de valla: paneles rígidos soldados o malla de alambre trenzado.',
  ),

  // Cubiertas, suelos y cerramientos
  TradeTerm(
    'Chapa grecada',
    'Cubiertas, suelos y cerramientos',
    'Chapa de acero perfilada en grecas para cubiertas y fachadas.',
    ['chapa trapezoidal', 'chapa perfilada'],
  ),
  TradeTerm(
    'Panel sándwich',
    'Cubiertas, suelos y cerramientos',
    'Dos chapas con núcleo aislante (PUR, PIR o lana de roca).',
    ['panel aislante'],
  ),
  TradeTerm('Policarbonato', 'Cubiertas, suelos y cerramientos', 'Placa translúcida para lucernarios y pérgolas.'),
  TradeTerm(
    'Tramex',
    'Cubiertas, suelos y cerramientos',
    'Rejilla electrosoldada (pletina + varilla) para suelos y peldaños.',
    ['trames', 'emparrillado'],
  ),
  TradeTerm('Chapa lagrimada', 'Cubiertas, suelos y cerramientos', 'Chapa antideslizante con relieve en lágrima.', [
    'chapa estriada',
    'chapa damero',
  ]),
  TradeTerm(
    'Chapa colaborante',
    'Cubiertas, suelos y cerramientos',
    'Chapa grecada que hace de encofrado y armadura de una losa de hormigón.',
  ),
  TradeTerm('Cumbrera', 'Cubiertas, suelos y cerramientos', 'Línea más alta de una cubierta a dos aguas.'),
  TradeTerm(
    'Alero',
    'Cubiertas, suelos y cerramientos',
    'Borde inferior de la cubierta; en naves, la altura al alero es la de los pilares.',
  ),
  TradeTerm('Hastial', 'Cubiertas, suelos y cerramientos', 'Fachada frontal de una nave a dos aguas.', ['piñón']),
  TradeTerm('Canalón / bajante', 'Cubiertas, suelos y cerramientos', 'Recogida y bajada de aguas pluviales.'),
  TradeTerm('Faldón', 'Cubiertas, suelos y cerramientos', 'Cada uno de los planos inclinados de una cubierta.', [
    'agua',
  ]),

  // Escaleras y barandillas
  TradeTerm('Zanca', 'Escaleras y barandillas', 'Viga inclinada que soporta los peldaños.'),
  TradeTerm('Huella', 'Escaleras y barandillas', 'Profundidad del peldaño (CTE: ≥ 280 mm).'),
  TradeTerm(
    'Contrahuella',
    'Escaleras y barandillas',
    'Altura de cada escalón (CTE: 130–185 mm). Se cumple 540 ≤ 2C + H ≤ 700 mm.',
    ['tabica'],
  ),
  TradeTerm(
    'Tramo',
    'Escaleras y barandillas',
    'Serie de peldaños seguidos; como máximo 3,20 m de altura en uso general.',
  ),
  TradeTerm('Meseta', 'Escaleras y barandillas', 'Descanso entre tramos.', ['descansillo', 'rellano']),
  TradeTerm('Ojo de escalera', 'Escaleras y barandillas', 'Hueco central entre tramos.'),
  TradeTerm('Pasamanos', 'Escaleras y barandillas', 'Elemento superior donde se apoya la mano (0,90–1,10 m).'),
  TradeTerm(
    'Rodapié',
    'Escaleras y barandillas',
    'Pletina o chapa inferior de la barandilla que evita la caída de objetos.',
    ['zócalo'],
  ),
  TradeTerm(
    'Barandilla no escalable',
    'Escaleras y barandillas',
    'Sin puntos de apoyo entre 30 y 50 cm de altura, sin salientes de más de 5 cm entre 50 y 80 cm y sin huecos por los que pase una esfera de 10 cm (CTE DB-SUA 1 §3.2.3).',
  ),
  TradeTerm('Peldaño', 'Escaleras y barandillas', 'Cada escalón: huella (donde se pisa) y contrahuella (altura).', ['escalón', 'grada']),
  TradeTerm('Mamperlán', 'Escaleras y barandillas', 'Canto o nariz reforzada de la huella, a menudo antideslizante.', ['nariz', 'cantonera de peldaño']),
  TradeTerm(
    'Escalera en L / en U',
    'Escaleras y barandillas',
    'Dos tramos con meseta de giro a 90° (L) o a 180° (U, ida y vuelta). La meseta mide al menos el ancho de la escalera.',
    ['de cuarto de vuelta', 'de ida y vuelta', 'de media vuelta'],
  ),
  TradeTerm(
    'Escalera de zanca central',
    'Escaleras y barandillas',
    'Una sola viga, normalmente un tubo, bajo el eje de la escalera; los peldaños vuelan a ambos lados sobre ménsulas.',
    ['espina', 'escalera volada'],
  ),
  TradeTerm(
    'Escalera de caracol',
    'Escaleras y barandillas',
    'Peldaños en abanico alrededor de un mástil central. El CTE solo la admite en uso restringido (vivienda, altillo): contrahuella ≤ 20 cm, huella ≥ 22 cm y ancho ≥ 0,80 m.',
    ['helicoidal', 'de husillo'],
  ),
  TradeTerm(
    'Escala de gato',
    'Escaleras y barandillas',
    'Escalera vertical fija de largueros y peldaños cada 25–30 cm; con jaula de aros si la subida supera 3 m (EN ISO 14122-4).',
    ['escala marinera', 'escala vertical', 'pates'],
  ),
  TradeTerm('Balaustre', 'Escaleras y barandillas', 'Barrote vertical de la barandilla, a veces torneado o de forja.', ['barrote', 'balaustrada']),
  TradeTerm(
    'Montante de barandilla',
    'Escaleras y barandillas',
    'Poste vertical que ancla la barandilla al suelo o al canto del forjado y recibe el empuje del pasamanos.',
    ['pilastra', 'poste'],
  ),
  TradeTerm(
    'Antepecho / guardacuerpos',
    'Escaleras y barandillas',
    'Barandilla o peto que protege de la caída en balcones, ventanas, terrazas y bordes de forjado.',
    ['peto', 'pretil', 'baranda'],
  ),
  TradeTerm(
    'Pasamanos a pared',
    'Escaleras y barandillas',
    'Pasamanos sujeto al muro con soportes cada ≤ 1,2 m y separado ≥ 4 cm del paramento.',
    ['asidero', 'agarradero', 'barra de apoyo'],
  ),
  TradeTerm(
    'Rellenos de barandilla',
    'Escaleras y barandillas',
    'Barrotes verticales, vidrio laminado con pinzas, chapa perforada, lamas o cables. Cables y barras horizontales son escalables.',
    ['vidrio', 'cables', 'chapa perforada', 'lamas'],
  ),

  // Geometría y cálculo
  TradeTerm('Celosía Pratt / Warren / Howe', 'Elementos estructurales',
      'Formas de triangular una cercha: Pratt (diagonales a tracción), Howe (a compresión), Warren (en zigzag sin montantes).',
      ['viga de celosía', 'viga en celosía']),
  TradeTerm('Viga Vierendeel', 'Elementos estructurales', 'Viga de cordones y montantes rígidos sin diagonales.'),
  TradeTerm('Tornapuntas', 'Elementos estructurales', 'Pieza inclinada que acorta la luz de una viga o apuntala un pilar.',
      ['puntal inclinado']),
  TradeTerm('Contraviento', 'Elementos estructurales', 'Arriostramiento de cubierta o fachada que lleva el viento a la cimentación.',
      ['viga contraviento']),
  TradeTerm('Apeo', 'Elementos estructurales', 'Estructura provisional o definitiva que sostiene una carga mientras se refuerza.',
      ['apuntalamiento']),
  TradeTerm('Esbeltez', 'Geometría y cálculo', 'Longitud de pandeo dividida por el radio de giro: cuanto mayor, antes pandea.',
      ['λ']),
  TradeTerm('Inercia y módulo resistente', 'Geometría y cálculo',
      'Iy/Iz (cm⁴) miden la rigidez a flexión; Wel/Wpl (cm³) la resistencia a flexión de la sección.', ['Iy', 'Wpl']),
  TradeTerm('Prontuario', 'Geometría y cálculo', 'Tabla de perfiles con sus dimensiones y propiedades (A, I, W, i, peso).',
      ['tabla de perfiles']),
  TradeTerm('Luz', 'Geometría y cálculo', 'Distancia libre entre apoyos de una viga o cercha.', ['vano', 'claro']),
  TradeTerm('Crujía / intereje', 'Geometría y cálculo', 'Separación entre pórticos o líneas de pilares.', [
    'separación entre ejes',
    'modulación',
  ]),
  TradeTerm('Canto', 'Geometría y cálculo', 'Altura de la sección de una viga.'),
  TradeTerm('Flecha', 'Geometría y cálculo', 'Deformación vertical de una viga (límites L/300, L/350…).'),
  TradeTerm('Pandeo', 'Geometría y cálculo', 'Inestabilidad de una pieza comprimida (χ según EC3).'),
  TradeTerm('Pandeo lateral', 'Geometría y cálculo', 'Vuelco de una viga flectada no arriostrada.', ['vuelco lateral']),
  TradeTerm(
    'Aprovechamiento (η)',
    'Geometría y cálculo',
    'Esfuerzo de cálculo dividido por la resistencia; debe ser ≤ 1.',
  ),
  TradeTerm('Sobrecarga de uso', 'Geometría y cálculo', 'Carga variable por uso (kN/m²), CTE DB-SE-AE tabla 3.1.'),
  TradeTerm('Carga permanente', 'Geometría y cálculo', 'Peso propio y elementos fijos.'),
  TradeTerm(
    'ELU / ELS',
    'Geometría y cálculo',
    'Estados límite último (resistencia) y de servicio (flechas, vibraciones).',
  ),
  TradeTerm('Despiece', 'Geometría y cálculo', 'Lista de piezas con marca, perfil, longitud, cantidad y peso.'),
  TradeTerm('Marca', 'Geometría y cálculo', 'Código que identifica cada pieza en planos y taller.'),

  // Cimentación y anclajes
  TradeTerm('Zapata', 'Cimentación y anclajes', 'Cimiento de hormigón bajo el pilar.'),
  TradeTerm('Dado', 'Cimentación y anclajes', 'Prisma de hormigón sobre el que apoya un poste o pilar ligero.'),
  TradeTerm('Perno de anclaje', 'Cimentación y anclajes', 'Barra roscada embebida en el hormigón que fija la placa.', [
    'espárrago',
  ]),
  TradeTerm('Anclaje químico', 'Cimentación y anclajes', 'Varilla roscada pegada con resina en un taladro.', [
    'taco químico',
  ]),
  TradeTerm('Anclaje mecánico', 'Cimentación y anclajes', 'Taco expansivo de acero.', ['taco de expansión']),
  TradeTerm('Mortero de nivelación', 'Cimentación y anclajes', 'Mortero sin retracción bajo la placa de anclaje.', [
    'grout',
  ]),
  TradeTerm('Anclaje químico con tamiz', 'Cimentación y anclajes',
      'Varilla con resina dentro de una camisa de malla: para ladrillo hueco y bloque, donde la resina se perdería.', [
    'tamiz',
  ]),
  TradeTerm('Placa lateral', 'Cimentación y anclajes',
      'Placa vertical que fija el montante o pilar a la cara de un muro, del peto o al canto del forjado.', [
    'anclaje lateral',
    'anclaje a canto',
  ]),
  TradeTerm('Canto de forjado', 'Cimentación y anclajes',
      'Frente del forjado (zuncho de borde). Admite anclajes laterales si es macizo y tiene ≥ 20 cm.', [
    'frente de forjado',
    'zuncho de borde',
  ]),
  TradeTerm('Tornillo de cimentación', 'Cimentación y anclajes',
      'Pilote helicoidal de acero que se enrosca en el terreno y lleva placa para atornillar el pilar o poste.', [
    'tornillo helicoidal',
    'pilote helicoidal',
  ]),
  TradeTerm('Poste hincado', 'Cimentación y anclajes', 'Poste clavado a máquina en el terreno, sin hormigón (vallas).', [
    'hinca',
  ]),
  TradeTerm('Pie regulable', 'Cimentación y anclajes',
      'Apoyo con husillo roscado para nivelar sobre suelos irregulares (± 40 mm habituales).', [
    'husillo nivelador',
    'pie nivelable',
  ]),
  TradeTerm('Pendiente del terreno', 'Cimentación y anclajes',
      'Inclinación del suelo donde se monta: en % (cm por metro) o en grados. La estructura se mantiene a nivel y '
          'los apoyos del lado bajo crecen; vallas y barandillas la siguen inclinadas o en paños escalonados.', [
    'desnivel',
    'ladera',
    'cuesta',
    'rasante',
  ]),
  TradeTerm('Bancal', 'Cimentación y anclajes',
      'Terreno escalonado en terrazas horizontales separadas por muretes o taludes.', [
    'terreno escalonado',
    'aterrazado',
  ]),
  TradeTerm('Zapata escalonada', 'Cimentación y anclajes',
      'Cimentación en terreno inclinado con la base de cada zapata horizontal y a distinta cota.'),
  TradeTerm('Murete', 'Cimentación y anclajes',
      'Muro bajo sobre el que se ancla una valla o reja por su coronación (albardilla).', [
    'zócalo de obra',
  ]),
  TradeTerm('Bajante', 'Cimentación y anclajes',
      'Tubo vertical de pluviales: un pilar o placa no puede taparla; separar ≥ 10 cm o desviarla.'),
  TradeTerm('Arqueta', 'Cimentación y anclajes',
      'Registro enterrado de saneamiento o instalaciones: no se apoya una zapata encima.', [
    'registro',
  ]),
  TradeTerm('Junta de dilatación', 'Cimentación y anclajes',
      'Corte del edificio que se mueve: no se une rígidamente una pieza a los dos lados.'),

  // Acabados y protección
  TradeTerm(
    'Galvanizado en caliente',
    'Acabados y protección',
    'Inmersión en zinc fundido (EN ISO 1461). Muy durable en exterior.',
    ['galva'],
  ),
  TradeTerm('Imprimación', 'Acabados y protección', 'Primera capa anticorrosiva antes del esmalte.', [
    'minio',
    'antioxidante',
  ]),
  TradeTerm('Lacado', 'Acabados y protección', 'Pintura en polvo polimerizada al horno.', ['termolacado', 'epoxi']),
  TradeTerm('Granallado', 'Acabados y protección', 'Limpieza por proyección de granalla (grado Sa 2½).', ['chorreado']),
  TradeTerm(
    'Ignifugado',
    'Acabados y protección',
    'Pintura intumescente o mortero para resistencia al fuego (R30, R60…).',
  ),

  // Procesos de soldadura
  TradeTerm('Soldadura MAG (135)', 'Procesos de soldadura',
      'Hilo macizo continuo protegido con gas activo (argón + CO₂, M21). La más usada en taller de estructura: rápida y limpia.',
      ['soldadura de hilo', 'semiautomática', 'MIG/MAG']),
  TradeTerm('Soldadura MIG (131)', 'Procesos de soldadura',
      'Como la MAG pero con gas inerte (argón): aluminio e inoxidable. En el taller se llama «MIG» a toda la de hilo.'),
  TradeTerm('Electrodo revestido (111)', 'Procesos de soldadura',
      'Varilla con revestimiento que genera su propia protección: sin bombona, buena en obra con viento. Básico (E7018) para '
          'estructura, guardado seco en estufa; rutilo (E6013) para cerrajería ligera.',
      ['electrodo', 'arco manual', 'varilla revestida']),
  TradeTerm('Soldadura TIG (141)', 'Procesos de soldadura',
      'Electrodo de tungsteno que no se funde y varilla de aporte a mano, con argón. Cordones finos y limpios en inox, aluminio, '
          'piezas vistas y raíces de tubería; lenta en estructura.',
      ['argón', 'tungsteno']),
  TradeTerm('Hilo tubular (136 / 114)', 'Procesos de soldadura',
      'Hilo hueco relleno de fundente: deposita mucho y aguanta mejor el viento; el 114 no lleva gas. Bueno en obra y en posición.',
      ['flux', 'tubular']),
  TradeTerm('Arco sumergido (121)', 'Procesos de soldadura',
      'Arco bajo una capa de fundente en grano, automatizado. Cordones largos en chapa gruesa: vigas armadas y virolas.'),
  TradeTerm('Soldadura de espárragos (783)', 'Procesos de soldadura',
      'Conectores o pernos soldados por arco con una pistola y una férula cerámica (forjados mixtos, anclajes).',
      ['conectores', 'pernos conectores']),
  TradeTerm('Soldadura por puntos (21)', 'Procesos de soldadura', 'Por resistencia eléctrica entre dos electrodos; solo chapa fina.'),
  TradeTerm('Corte térmico', 'Procesos de soldadura',
      'Oxicorte (chapa gruesa de acero), plasma (cualquier metal conductor) y láser (precisión). Calidad del corte según EN ISO 9013.',
      ['oxicorte', 'plasma', 'láser']),
  TradeTerm('Gas de protección', 'Procesos de soldadura',
      'M21 argón + 15–25 % CO₂ para MAG de acero, I1 argón puro para TIG y MIG, C1 CO₂ puro (más salpicadura).',
      ['mezcla', 'botella']),
  TradeTerm('Precalentamiento', 'Procesos de soldadura',
      'Calentar la zona antes de soldar chapa gruesa, acero de más carbono o con frío, para evitar grietas en frío (EN 1011-2).'),
  TradeTerm('Posiciones de soldeo', 'Procesos de soldadura',
      'PA plana, PB horizontal en ángulo, PC cornisa, PD y PE bajo techo, PF vertical ascendente, PG descendente (EN ISO 6947).',
      ['posición', 'en cornisa', 'bajo techo', 'vertical ascendente']),
  TradeTerm('Bisel / chaflán', 'Procesos de soldadura',
      'Corte inclinado del borde para soldar a tope con penetración: en V, X, Y, U o J según espesor (EN ISO 9692-1).',
      ['preparación de bordes', 'biselado', 'achaflanado']),
  TradeTerm('Talón y separación de raíz', 'Procesos de soldadura',
      'Parte recta que se deja en el bisel y hueco entre piezas para que la primera pasada penetre bien.'),
  TradeTerm('Pasadas de soldadura', 'Procesos de soldadura',
      'Raíz (primera, la que penetra), relleno y peinado o acabado (la vista). En cordones gruesos se suelda en varias pasadas.',
      ['raíz', 'relleno', 'peinado', 'pasada']),
  TradeTerm('Saneado de raíz', 'Procesos de soldadura',
      'Vaciar la raíz por el reverso con arco-aire o amoladora hasta metal sano antes de soldar esa cara.',
      ['resanado', 'arco-aire']),
  TradeTerm('Penetración completa', 'Procesos de soldadura',
      'Soldadura a tope que funde todo el espesor de la chapa. Necesaria en empalmes de alas y uniones a tope resistentes.',
      ['penetración total']),
  TradeTerm('Cordón continuo / discontinuo', 'Procesos de soldadura',
      'Continuo: todo el largo de la unión, estanco. Discontinuo o cosido: tramos n × l (e), solo en interior seco.',
      ['cordón corrido', 'cosido', 'a tramos', 'intermitente']),
  TradeTerm('Soldadura en obra', 'Procesos de soldadura',
      'Se hace en el montaje: en el plano lleva una banderita. Necesita protección del viento y reparar la pintura o el galvanizado.',
      ['soldado en obra', 'in situ']),
  TradeTerm('Símbolo de soldadura', 'Procesos de soldadura',
      'Flecha, línea de referencia y símbolo del cordón con su garganta «a» y longitud (EN ISO 2553). Ver pestaña Normativa.'),
  TradeTerm('WPS', 'Procesos de soldadura',
      'Especificación del procedimiento de soldeo: proceso, consumible, gas, parámetros, posición y secuencia (EN ISO 15609-1).',
      ['procedimiento de soldeo', 'WPQR']),
  TradeTerm('Deformación por soldadura', 'Procesos de soldadura',
      'El cordón encoge al enfriarse y tira de la pieza. Se controla con punteado, secuencia alterna, embridado y contraflecha.',
      ['tiro', 'alabeo', 'distorsión', 'contracción']),

  // Calidad, inspección y ensayos
  TradeTerm('Clase de ejecución (EXC1–EXC4)', 'Calidad, inspección y ensayos',
      'Nivel de exigencia de EN 1090-2. EXC1 agrícola, EXC2 edificación habitual, EXC3 puentes y fatiga, EXC4 consecuencias muy graves.',
      ['EXC1', 'EXC3', 'EXC4', 'clase de ejecución']),
  TradeTerm('Nivel de calidad B / C / D', 'Calidad, inspección y ensayos',
      'Límites de imperfecciones de EN ISO 5817: B exigente, C intermedio (habitual), D moderado.',
      ['calidad de soldadura', 'nivel B', 'nivel C']),
  TradeTerm('Mordedura', 'Calidad, inspección y ensayos', 'Surco en el borde del cordón por exceso de corriente o mal ángulo.',
      ['socavado']),
  TradeTerm('Poro', 'Calidad, inspección y ensayos', 'Burbuja de gas atrapada: viento, poco gas, óxido, pintura o humedad.',
      ['porosidad', 'picaduras']),
  TradeTerm('Falta de fusión / penetración', 'Calidad, inspección y ensayos',
      'El metal de aporte no se une al de base o no llega a la raíz: el cordón «pegado».', ['pegado', 'falta de penetración']),
  TradeTerm('Grieta de soldadura', 'Calidad, inspección y ensayos',
      'Fisura en caliente (al solidificar) o en frío (hidrógeno, temple). Siempre inaceptable.', ['fisura']),
  TradeTerm('Ensayos no destructivos (END)', 'Calidad, inspección y ensayos',
      'VT visual, PT líquidos penetrantes, MT partículas magnéticas, UT ultrasonidos y RT radiografía.',
      ['END', 'radiografiado', 'ultrasonidos', 'líquidos penetrantes', 'partículas magnéticas']),
  TradeTerm('Soldador homologado', 'Calidad, inspección y ensayos',
      'Con certificado según EN ISO 9606-1 para el proceso, posición, espesor y tipo de unión que suelda.',
      ['homologación', 'certificado de soldador']),
  TradeTerm('Coordinador de soldeo', 'Calidad, inspección y ensayos',
      'Responsable técnico de la soldadura en el taller (EN ISO 14731): WPS, soldadores, consumibles e inspección.'),
  TradeTerm('Certificado 3.1', 'Calidad, inspección y ensayos',
      'Certificado del fabricante del acero con los ensayos de la colada (EN 10204). Da trazabilidad al material.',
      ['certificado de material', 'colada']),
  TradeTerm('Marcado CE (EN 1090)', 'Calidad, inspección y ensayos',
      'Obligatorio para componentes estructurales: control de producción en fábrica certificado y declaración de prestaciones.',
      ['CPF', 'declaración de prestaciones']),
  TradeTerm('Galga de soldadura', 'Calidad, inspección y ensayos', 'Calibre para medir la garganta y el sobreespesor de los cordones.'),
  TradeTerm('Prueba hidráulica / de estanqueidad', 'Calidad, inspección y ensayos',
      'Llenado con agua (a presión en recipientes) para comprobar resistencia y fugas en depósitos y tuberías.',
      ['prueba de presión', 'prueba de llenado']),

  // Herrería y forja
  TradeTerm('Forja', 'Herrería y forja',
      'Conformado en caliente con fragua, yunque y martillo o martinete. Hoy se combina con piezas de forja industrial soldadas.',
      ['hierro forjado', 'herrería artística', 'fragua']),
  TradeTerm('Voluta / roleo', 'Herrería y forja', 'Remate en espiral de pletina o cuadradillo en rejas, cancelas y barandillas.',
      ['espiral', 'caracolillo', 'ese']),
  TradeTerm('Retorcido', 'Herrería y forja', 'Barra cuadrada girada sobre su eje en caliente o en frío.', ['torsionado', 'salomónico']),
  TradeTerm('Punta de lanza', 'Herrería y forja', 'Remate de barrote de reja o verja, de forja o fundición.', ['lanza', 'remate']),
  TradeTerm('Cuadradillo', 'Herrería y forja', 'Barra maciza cuadrada de 10 a 20 mm, típica de rejas y barrotes.', ['macizo']),
  TradeTerm('Garra / patilla', 'Herrería y forja',
      'Pletina con el extremo abierto o doblado que se empotra en la fábrica con mortero para fijar rejas y marcos.',
      ['patilla de empotrar']),
  TradeTerm('Barrote pasante', 'Herrería y forja',
      'Barrote que atraviesa la pletina por un taladro o punzonado: reja más fina y resistente que la soldada a tope.',
      ['reja pasante', 'punzonado']),
  TradeTerm('Corte a inglete', 'Herrería y forja', 'Corte a 45° para unir dos perfiles en esquina de un marco.', ['inglete']),
  TradeTerm('Cordón repasado', 'Herrería y forja',
      'Soldadura amolada a ras y lijada para que no se vea en piezas de cerrajería vista.', ['amolado', 'repasado']),

  // Calderería
  TradeTerm('Calderería', 'Calderería',
      'Fabricación con chapa curvada, plegada y soldada: depósitos, tolvas, conductos, chimeneas, bancadas y recipientes.',
      ['calderero']),
  TradeTerm('Virola', 'Calderería', 'Cilindro de chapa curvada y soldada; cada anillo del cuerpo de un depósito o chimenea.'),
  TradeTerm('Curvado de chapa', 'Calderería', 'Cilindrado en curvadora de 3 o 4 rodillos para virolas y conos.',
      ['rolado', 'cilindrado', 'curvadora']),
  TradeTerm('Plegado', 'Calderería',
      'Doblado de chapa en plegadora. Radio interior mínimo del orden del espesor; el desarrollo se calcula sobre la fibra neutra.',
      ['plegadora', 'doblado de chapa']),
  TradeTerm('Desarrollo de chapa', 'Calderería',
      'Forma plana que, conformada, da la pieza: longitud de la fibra neutra (π · diámetro medio en una virola; factor K en plegados).',
      ['desarrollo', 'trazado', 'fibra neutra']),
  TradeTerm('Fondo de depósito', 'Calderería',
      'Tapa del cuerpo: plano, toriesférico (Klöpper o Korbbogen, DIN 28011/28013), semielíptico 2:1 o semiesférico.',
      ['fondo toriesférico', 'fondo Klöpper', 'fondo bombeado']),
  TradeTerm('Tolva', 'Calderería',
      'Tronco de pirámide o cono para descargar material a granel; las paredes deben ser más inclinadas que su ángulo de rozamiento.',
      ['embudo']),
  TradeTerm('Cono / reducción', 'Calderería', 'Tronco de cono que une virolas de distinto diámetro, concéntrico o excéntrico.',
      ['tronco de cono', 'reducción concéntrica', 'reducción excéntrica']),
  TradeTerm('Tubuladura', 'Calderería', 'Trozo de tubo soldado al cuerpo, con brida, para conectar tuberías o instrumentos.',
      ['boca', 'conexión']),
  TradeTerm('Boca de hombre', 'Calderería', 'Abertura con tapa atornillada para entrar a inspeccionar el depósito.', ['registro']),
  TradeTerm('Brida', 'Calderería', 'Disco con taladros para unir tubos o tapas con tornillos y junta (EN 1092-1, PN 6–40).',
      ['valona', 'brida ciega']),
  TradeTerm('Codo de gajos', 'Calderería', 'Codo de conducto o chimenea hecho con segmentos de tubo cortados en bisel.',
      ['codo segmentado', 'codo de sectores']),
  TradeTerm('Anillo rigidizador', 'Calderería', 'Perfil o pletina curvada soldada alrededor de la virola contra abolladura y viento.'),
  TradeTerm('Chapa antidesgaste', 'Calderería', 'Acero templado de 400–500 HB para tolvas, cazos y conductos con abrasión.'),
  TradeTerm('Equipo a presión', 'Calderería',
      'Recipiente, caldera o tubería con más de 0,5 bar: proyecto según EN 13445, marcado CE y Reglamento de equipos a presión.',
      ['recipiente a presión', 'calderín', 'autoclave']),
];

/// Expresiones del texto (normalizado) que el vocabulario del oficio traduce a
/// su término canónico: (como lo dices, cómo se entiende). Regionalismos,
/// sinónimos y formas de hablar que la lectura tiene que reconocer.
List<(String, String)> vocabularyHits(String t, {int max = 6}) {
  final out = <(String, String)>[];
  final seen = <String>{};
  for (final r in _termRules) {
    if (out.length >= max) break;
    for (final m in RegExp('(?<![a-z])(?:${r.$1})(?![a-z])').allMatches(t)) {
      final said = m[0]!.trim();
      if (said == r.$2 || r.$2.contains(r'$') || !seen.add(said)) continue;
      out.add((said, r.$2));
      break;
    }
  }
  return out;
}
