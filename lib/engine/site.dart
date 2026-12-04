// Emplazamiento: terreno y superficie de instalación.
//
// Lee de la petición cómo es el sitio donde va la estructura (pendiente del
// terreno, desnivel, escalón, bancales, terreno irregular), sobre qué se
// apoya o a qué se ancla (solera, forjado, canto de forjado, muro, peto,
// terreno natural, roca, pavimento, madera, cubierta) y los detalles
// puntuales que estorban (bajantes, arquetas, árboles, juntas…). Después lo
// aplica al diseño ya calculado: alarga pilares en el lado bajo, inclina o
// escalona vallas y barandillas, cambia la cimentación y los anclajes según
// el soporte y avisa de las interferencias. Los planos dibujan el perfil del
// terreno con [Terrain].
import 'dart:math' as math;

import 'model.dart';
import 'profiles.dart';

String _f(double v, [int d = 2]) {
  final s = v.toStringAsFixed(d);
  final t = s.contains('.') ? s.replaceFirst(RegExp(r'\.?0+$'), '') : s;
  return t.replaceAll('.', ',');
}

double _toM(String n, String? u) {
  final v = double.parse(n);
  return switch (u) { 'mm' => v / 1000, 'cm' => v / 100, _ => v };
}

/// Detalle puntual de la superficie que puede estorbar a un pilar o poste.
class SiteObstacle {
  final String kind; // clave: bajante, arqueta, arbol…
  final String label; // nombre para el usuario
  final double? at; // posición a lo largo (m desde el arranque) si se da
  const SiteObstacle(this.kind, this.label, [this.at]);
}

/// Condiciones del emplazamiento leídas de la petición.
class SiteConditions {
  /// Pendiente del terreno en % (0 si es llano).
  final double slopePct;

  /// Eje en el que cae el terreno: 'x' (a lo largo) o 'y' (a lo ancho/fondo).
  final String axis;

  /// true si el terreno sube en el sentido del eje (si no, baja).
  final bool rising;

  /// Desnivel total entre el punto más alto y el más bajo (m).
  final double drop;

  /// Forma del terreno: '' (llano), 'pendiente', 'escalon' o 'escalonado'.
  final String profile;

  /// Niveles o bancales del terreno escalonado.
  final int steps;

  /// Posición del escalón a lo largo del eje (m), si se da.
  final double? stepAt;

  /// Soporte: '', solera, forjado, muro, peto, terreno, roca, pavimento, madera, cubierta.
  final String base;

  /// Material del muro o del soporte (ladrillo hueco, bloque, hormigón…).
  final String baseMaterial;

  /// Cómo se fija: '', apoyado, lateral (a la cara o al canto), coronacion (encima del muro), colgado.
  final String mount;

  /// Alto del muro o murete (m), espesor del muro o del forjado (m) y distancia al borde (m).
  final double? wallH, wallThk, slabThk, edgeDist;

  /// Fijación de postes al terreno: '', zapata, dado, hincado, tornillo.
  final String postFix;

  /// Vallas y barandillas en pendiente: '', 'inclinada' (sigue el terreno) o 'escalonada'.
  final String fence;

  final bool irregular;
  final bool levelers;
  final List<SiteObstacle> obstacles;

  /// Supuestos que se han tomado al leer el sitio.
  final List<String> notes;

  const SiteConditions({
    this.slopePct = 0,
    this.axis = 'x',
    this.rising = false,
    this.drop = 0,
    this.profile = '',
    this.steps = 0,
    this.stepAt,
    this.base = '',
    this.baseMaterial = '',
    this.mount = '',
    this.wallH,
    this.wallThk,
    this.slabThk,
    this.edgeDist,
    this.postFix = '',
    this.fence = '',
    this.irregular = false,
    this.levelers = false,
    this.obstacles = const [],
    this.notes = const [],
  });

  static const flat = SiteConditions();

  bool get sloped => profile.isNotEmpty;
  bool get isEmpty =>
      !sloped && base.isEmpty && mount.isEmpty && obstacles.isEmpty && !irregular && postFix.isEmpty && !levelers;

  /// Resumen en una línea para la ficha.
  String get summary {
    final p = <String>[];
    switch (profile) {
      case 'pendiente':
        p.add('terreno en pendiente${slopePct > 0 ? ' ${_f(slopePct, 1)} %' : ''}${drop > 0 ? ' (desnivel ${_f(drop)} m)' : ''} '
            '${axis == 'y' ? 'a lo ancho' : 'a lo largo'}');
        break;
      case 'escalon':
        p.add('escalón de ${_f(drop)} m en el terreno${stepAt != null ? ' a ${_f(stepAt!)} m' : ''}');
        break;
      case 'escalonado':
        p.add('terreno escalonado en $steps niveles (desnivel ${_f(drop)} m)');
        break;
    }
    if (fence.isNotEmpty) p.add(fence == 'escalonada' ? 'paños escalonados' : 'paños inclinados siguiendo el terreno');
    if (irregular) p.add('terreno irregular');
    final b = baseLabel;
    if (b.isNotEmpty) p.add(b);
    if (postFix.isNotEmpty) p.add(_postFixLabel[postFix]!);
    if (obstacles.isNotEmpty) {
      p.add('obstáculos: ${obstacles.map((o) => o.at == null ? o.label : '${o.label} a ${_f(o.at!)} m').join(', ')}');
    }
    return p.join('; ');
  }

  /// Soporte y fijación en palabras.
  String get baseLabel {
    final mat = baseMaterial.isEmpty ? '' : ' de $baseMaterial';
    final what = switch (base) {
      'solera' => 'sobre solera o losa de hormigón',
      'forjado' => mount == 'lateral' ? 'anclada al canto del forjado' : 'sobre forjado',
      'muro' => mount == 'lateral'
          ? 'anclada a la cara del muro$mat'
          : mount == 'coronacion'
              ? 'sobre la coronación del muro$mat${wallH != null ? ' de ${_f(wallH!)} m' : ''}'
              : 'junto a muro$mat',
      'peto' => mount == 'lateral' ? 'anclada a la cara interior del peto' : 'sobre el peto',
      'terreno' => 'sobre terreno natural',
      'roca' => 'sobre roca',
      'pavimento' => 'sobre pavimento (adoquín, baldosa o asfalto)',
      'madera' => 'sobre estructura de madera',
      'cubierta' => 'sobre cubierta existente',
      _ => '',
    };
    final edge = edgeDist != null ? ' a ${_f(edgeDist! * 100, 0)} cm del borde' : '';
    final thk = slabThk != null ? ' (${_f(slabThk! * 100, 0)} cm de espesor)' : '';
    return what.isEmpty ? '' : '$what$thk$edge';
  }

  /// Altura del punto de apoyo más bajo respecto al más alto (m, ≥ 0).
  double get maxDrop => drop;
}

const _postFixLabel = {
  'zapata': 'zapatas de hormigón',
  'dado': 'dados de hormigón',
  'hincado': 'postes hincados',
  'tornillo': 'tornillos de cimentación (helicoidales)',
};

// ---------------------------------------------------------------------------
// Lectura
// ---------------------------------------------------------------------------

const _num = r'(\d+(?:\.\d+)?)';
const _unit = r'\s*(mm|cm|m)?(?:etros?|ts?)?(?![a-z])';
const _ground = r'(?:terreno|suelo|parcela|solar|finca|rasante|calle|acera|ladera|explanada|jardin|patio|huerta|'
    r'camino|acceso|entrada|rampa|cuesta|monte|campo|zona)';
const _slopeWord = r'(?:pendiente|inclinacion|cuesta|caida|desnivel)';

/// Frases del sitio con cifras: se leen aquí y se tapan para que el resto del
/// intérprete no las tome por medidas de la estructura.
List<RegExp> _sitePatterns(bool stairLike, [bool linear = false]) => [
      // pendiente del terreno con cifra
      RegExp('$_ground[a-z ]{0,30}?$_slopeWord\\s*(?:de|del|al|en)?\\s*(?:un|una)?\\s*$_num\\s*(%|por ?ciento|grados|º|°)'),
      RegExp('$_slopeWord\\s*(?:de|del)?\\s*$_num\\s*(%|por ?ciento|grados|º|°)\\s*(?:en|de|del)\\s*(?:el|la)?\\s*$_ground'),
      RegExp('$_num\\s*(%|por ?ciento|grados|º|°)\\s*de\\s*$_slopeWord\\s*(?:en|de|del)\\s*(?:el|la)?\\s*$_ground'),
      RegExp('(?:en|con)\\s+(?:una\\s+)?(?:pendiente|cuesta|rampa)\\s*(?:de|del)\\s*$_num\\s*(%|por ?ciento|grados|º|°)'
          '(?=[^.]{0,40}(?:terreno|suelo|parcela|calle|acera|finca|solar|ladera|valla|barandilla|cancela|rampa))'),
      RegExp('rampa[a-z0-9 ]{0,30}?(?:pendiente|inclinacion)\\s*(?:de|del)?\\s*$_num\\s*(%|por ?ciento|grados|º|°)'),
      // vallas, barandillas y cancelas no tienen cubierta: su pendiente es la del terreno
      if (linear) RegExp('(?:pendiente|inclinacion|cuesta)\\s*(?:de|del)?\\s*$_num\\s*(%|por ?ciento|grados|º|°)'),
      if (!stairLike) ...[
        RegExp('desnivel\\s*(?:total\\s*)?(?:de|del|:)?\\s*$_num$_unit'),
        RegExp('$_num$_unit\\s*de\\s*desnivel'),
        RegExp('diferencia de (?:altura|cota|nivel)\\s*(?:de|del)?\\s*$_num$_unit'),
        RegExp('(?:escalon|talud|bancal(?:es)?|resalto|muro de contencion)\\s*(?:de|del)\\s*$_num$_unit'),
        RegExp('(?:peldano|escalon)\\s*(?:de|del)\\s*$_num$_unit(?=[a-z ]{0,30}(?:suelo|terreno|patio|jardin|entrada|acera|calle|parcela))'),
        RegExp('(?:terreno|suelo|parcela|calle|rasante|finca)\\s+(?:que\\s+)?(?:baja|sube|cae)\\s*(?:unos?\\s*)?$_num$_unit'),
      ],
      // forjados con espesor (no son medidas de la estructura)
      RegExp('(?:forjado|losa|solera)\\s*(?:de\\s+hormigon\\s*)?(?:de|del)?\\s*$_num\\s*(cm|mm)(?:\\s*de\\s*(?:espesor|canto|grosor))?'),
      RegExp('(?:canto|espesor|grosor) (?:del?|de la) (?:forjado|losa|solera|muro|pared)\\s*(?:de|es de|:)?\\s*$_num\\s*(cm|mm)'),
      RegExp('a\\s*$_num\\s*(cm|mm|m)\\s*del\\s*borde'),
      // posición de obstáculos
      RegExp('(?:bajante|arqueta|registro|arbol|farola|tuberia|canalon|alcorque|junta de dilatacion|pilar existente|'
          'columna|contador|cuadro electrico|sumidero|imbornal|boca de riego|hidrante|tapa)[a-z ]{0,25}?\\s+a\\s*$_num$_unit'),
    ];

/// Tapa las cifras de las frases del sitio con «#» para que el intérprete no
/// las lea como largo, ancho o altura. [type] evita tapar el desnivel que
/// salva una escalera (ahí es su altura).
String maskSite(String t, {StructureType? type}) {
  var out = t;
  String hide(String x) => x.replaceAll(RegExp(r'\d+(?:\.\d+)?'), '#');
  for (final re in _sitePatterns(_stairLike(type), _linear(type))) {
    out = out.replaceAllMapped(re, (m) => _hideNumber(m));
  }
  for (final m in _wallMeasures(out).toList().reversed) {
    out = out.replaceRange(m.start, m.end, hide(m[0]!));
  }
  return out;
}

/// Tapa solo la cifra que lee el patrón (grupo 1): en «rampa de 8 m con
/// pendiente del 6 %» el 8 sigue siendo la longitud.
String _hideNumber(Match m) {
  final txt = m[0]!, n = m[1];
  if (n == null) return txt;
  final unit = m.groupCount >= 2 ? m[2] : null;
  final occ = RegExp('(?<![\\d.])${RegExp.escape(n)}(?![\\d.])').allMatches(txt).toList();
  if (occ.isEmpty) return txt;
  var pick = occ.first;
  if (unit != null) {
    for (final o in occ) {
      if (RegExp('^\\s*${RegExp.escape(unit)}').hasMatch(txt.substring(o.end))) pick = o;
    }
  }
  return txt.replaceRange(pick.start, pick.end, '#');
}

final _wallRe = RegExp('((?:sobre|encima de|encima del|coronacion de|coronacion del)\\s+(?:el |un |la |una )?)?'
    '(murete|muro|tapia|zocalo de obra|pared)(?:\\s+de\\s+(?:ladrillo|bloque|bloques|hormigon|piedra|obra|mamposteria)'
    '(?:\\s+(?:hueco|macizo|perforado|armado|de hormigon))?)?\\s*(?:de|del)?\\s*$_num$_unit'
    '(?:\\s*de\\s*(alto|altura|espesor|grosor|ancho))?');

/// Medidas de muros y muretes: solo cuando está claro que son del muro
/// (alto o espesor dicho, centímetros, «sobre el muro» o murete/tapia).
Iterable<RegExpMatch> _wallMeasures(String t) => _wallRe.allMatches(t).where((m) =>
    m[5] != null || m[1] != null || m[4] == 'cm' || m[4] == 'mm' || m[2] == 'murete' || m[2] == 'tapia');

bool _stairLike(StructureType? type) => type == StructureType.escalera;

bool _linear(StructureType? type) =>
    type == StructureType.valla || type == StructureType.barandilla || type == StructureType.cancela;

const _obstacleWords = <(String, String, String)>[
  ('bajante', r'bajantes?', 'bajante'),
  ('arqueta', r'arquetas?|registros? de saneamiento|tapas? de registro|sumideros?|imbornal(?:es)?', 'arqueta o registro'),
  ('arbol', r'arbol(?:es)?|alcorques?|palmeras?|raices', 'árbol o alcorque'),
  ('farola', r'farolas?|postes? de (?:luz|telefono|telefonica)|columnas? de alumbrado', 'farola o poste'),
  ('tuberia', r'tuberias?|canalizacion(?:es)?|instalaciones enterradas|tubos? enterrados?|zanja', 'tubería o canalización'),
  ('canalon', r'canalon(?:es)?', 'canalón'),
  ('junta', r'juntas? de dilatacion', 'junta de dilatación'),
  ('pilar', r'pilar(?:es)? existentes?|columnas? existentes?|pilares de la nave|pilares del edificio', 'pilar existente'),
  ('ventana', r'ventanas?|huecos? de ventana|persianas?', 'ventana'),
  ('puerta', r'puertas? de (?:entrada|acceso|la vivienda|la nave)|portal(?:es)?', 'puerta'),
  ('contador', r'contador(?:es)?|cuadros? electricos?|cajas? de (?:luz|registro)|hornacinas?', 'contador o cuadro'),
  ('maquina', r'aire acondicionado|maquinas? de (?:aire|clima)|condensadoras?|split', 'máquina de aire'),
  ('chimenea', r'chimeneas?|salidas? de humos|extractor(?:es)?', 'chimenea o salida de humos'),
  ('claraboya', r'claraboyas?|lucernarios?|tragaluces?', 'claraboya'),
  ('bordillo', r'bordillos?', 'bordillo'),
  ('riego', r'bocas? de riego|hidrantes?', 'boca de riego'),
];

String _material(String t) {
  if (RegExp(r'ladrillo hueco|hueco doble|rasillon|tabique|tabicon|ladrillo de hueco').hasMatch(t)) return 'ladrillo hueco';
  if (RegExp(r'ladrillo (?:macizo|perforado|caravista|cara vista)|caravista').hasMatch(t)) return 'ladrillo macizo';
  if (RegExp(r'(?:muro|pared|tapia|murete|peto) de ladrillo|ladrillo').hasMatch(t)) return 'ladrillo';
  if (RegExp(r'bloques? de hormigon|bloque|termoarcilla').hasMatch(t)) return 'bloque de hormigón';
  if (RegExp(r'(?:muro|pared|tapia|murete|peto) de (?:hormigon|ha)|hormigon armado|muro de contencion').hasMatch(t)) {
    return 'hormigón armado';
  }
  if (RegExp(r'piedra|mamposteria|sillar|granito').hasMatch(t)) return 'piedra';
  if (RegExp(r'pladur|cartonyeso|placa de yeso').hasMatch(t)) return 'placa de yeso';
  return '';
}

/// Lee el emplazamiento de un texto ya normalizado y canonicalizado.
SiteConditions readSite(String t, {StructureType? type}) {
  final notes = <String>[];
  final stair = _stairLike(type);
  final linear = type == StructureType.valla || type == StructureType.barandilla || type == StructureType.cancela;

  // --- Pendiente y desnivel ---------------------------------------------------
  double slope = 0, drop = 0;
  var perLevel = false;
  String profile = '';
  for (final re in _sitePatterns(stair, linear).take(linear ? 6 : 5)) {
    final m = re.firstMatch(t);
    if (m == null) continue;
    final v = double.parse(m[1]!);
    final u = m[2] ?? '%';
    slope = (u == 'grados' || u == 'º' || u == '°') ? math.tan(v * math.pi / 180) * 100 : v;
    profile = 'pendiente';
    break;
  }
  if (!stair) {
    final dm = RegExp('desnivel\\s*(?:total\\s*)?(?:de|del|:)?\\s*$_num$_unit').firstMatch(t) ??
        RegExp('$_num$_unit\\s*de\\s*desnivel').firstMatch(t) ??
        RegExp('diferencia de (?:altura|cota|nivel)\\s*(?:de|del)?\\s*$_num$_unit').firstMatch(t) ??
        RegExp('(?:terreno|suelo|parcela|calle|rasante|finca)\\s+(?:que\\s+)?(?:baja|sube|cae)\\s*(?:unos?\\s*)?$_num$_unit')
            .firstMatch(t);
    if (dm != null) {
      drop = _toM(dm[1]!, dm[2]);
      perLevel = RegExp(r'^[a-z ]{0,6}(?:cada uno|cada una|por nivel|por bancal|cada bancal|cada nivel|entre niveles|por escalon)')
          .hasMatch(t.substring(dm.end));
    }
  }
  final noNumberSlope = RegExp('$_ground\\s+(?:en\\s+|con\\s+(?:algo de |mucha |poca |bastante )?)?(?:pendiente|cuesta|ladera|declive|desnivel)|'
          r'(?:terreno|suelo|parcela|solar|finca|calle|acera|jardin|patio|explanada) (?:inclinad[oa]|en rampa|en cuesta|que baja|que sube|cuesta abajo|cuesta arriba|desnivelad[oa])|'
          r'en (?:una )?ladera|a media ladera|sobre (?:un )?talud|en (?:la |una )?cuesta|siguiendo (?:la|el) (?:pendiente|terreno|desnivel|rasante)|'
          r'(?:valla|barandilla|cerramiento|vallado)[a-z ]{0,20}(?:en|con) pendiente')
      .hasMatch(t) || (linear && RegExp(r'(?:de|en|para) (?:la |una )?rampa').hasMatch(t));
  final stepWords = RegExp(r'escalonad[oa]s?|bancal(?:es)?|aterrazad[oa]|terrazas? de cultivo|banqueo|en escalones|'
          r'a distintos niveles|a dos niveles|en dos niveles|en varios niveles|por tramos a distinta altura')
      .hasMatch(t);
  final stepMatch = RegExp(r'(?:escalon|resalto|muro de contencion|talud)\s*(?:de|del)\s*' '$_num$_unit').firstMatch(t) ??
      // «escalón» puede llegar como «peldaño» (diccionario): solo si es del suelo
      RegExp(r'(?:peldano|escalon)\s*(?:de|del)\s*' '$_num$_unit' r'(?=[a-z ]{0,30}(?:suelo|terreno|patio|jardin|entrada|acera|calle|parcela))')
          .firstMatch(t);
  int steps = 0;
  final ns = RegExp(r'(\d+)\s*(bancales|terrazas|niveles|escalones|alturas)').firstMatch(t);
  if (ns != null) steps = int.parse(ns[1]!);
  if (RegExp(r'a dos niveles|en dos niveles').hasMatch(t)) steps = 2;

  // vallas y barandillas «escalonadas» hablan de los paños, no del terreno
  var fence = '';
  if (linear && RegExp(r'(?:valla|vallado|cerramiento|barandilla|panos?|paneles?)[a-z ]{0,20}escalonad|escalonad[oa]s? (?:los|sus) panos|'
          r'panos escalonados|en escalera')
      .hasMatch(t)) {
    fence = 'escalonada';
  } else if (linear && RegExp(r'siguiendo (?:la|el) (?:pendiente|terreno|desnivel|rasante)|inclinad[oa]s? (?:como|con) el terreno|'
          r'paralel[oa] al terreno|rampante|que siga (?:la|el) (?:pendiente|terreno)')
      .hasMatch(t)) {
    fence = 'inclinada';
  }
  final fenceStepOnly = fence == 'escalonada' && !RegExp('bancal|aterrazad|terreno escalonad|a distintos niveles').hasMatch(t);

  if (stepMatch != null && !stair) {
    drop = math.max(drop, _toM(stepMatch[1]!, stepMatch[2]));
    profile = profile.isEmpty ? (steps > 2 ? 'escalonado' : 'escalon') : profile;
  }
  if (stepWords && !fenceStepOnly && !stair) {
    profile = 'escalonado';
  } else if (profile.isEmpty && (drop > 0 || noNumberSlope) && !stair) {
    profile = (RegExp(r'escalon(?!ad)|peldano|resalto|salto de nivel|muro de contencion').hasMatch(t)) ? 'escalon' : 'pendiente';
  } else if (fenceStepOnly && profile.isEmpty && !stair) {
    profile = 'pendiente';
  }
  if (profile == 'escalonado' && steps < 2) {
    steps = 3;
    notes.add('Terreno escalonado sin número de niveles: se suponen 3 bancales.');
  }
  if (profile == 'escalonado' && steps > 8) steps = 8;
  if (profile == 'escalonado' && perLevel && drop > 0) drop *= steps - 1;

  // --- Sentido ----------------------------------------------------------------
  var axis = 'x';
  if (RegExp(r'a lo ancho|en (?:el sentido de )?(?:la )?luz|hacia (?:el )?fondo|de delante (?:a|hacia) atras|'
          r'de (?:la )?(?:fachada|calle|entrada) (?:al|hacia el) fondo|transversal|perpendicular a la fachada|'
          r'hacia atras|hacia delante|en (?:el sentido del )?fondo')
      .hasMatch(t)) {
    axis = 'y';
  }
  if (linear) axis = 'x';
  final rising = RegExp(r'(?:terreno|suelo|calle|parcela|rasante) (?:que )?sube|cuesta arriba|hacia arriba|en subida').hasMatch(t);

  // --- Soporte y fijación -------------------------------------------------------
  var base = '', mount = '';
  final mat = _material(t);
  final lateralWall = RegExp(r'(?:anclad|fijad|sujet|atornillad|adosad|pegad|colgad|apoyad)[oa]s?\s+(?:a|en|contra)\s+(?:la |el |una |un )?'
          r'(?:pared|muro|fachada|tapia|paramento|cara (?:del|de la) (?:muro|pared|fachada))|'
          r'(?:a|en) (?:la )?(?:cara|parte) (?:lateral|frontal|exterior) del (?:muro|peto)|lateral(?:mente)? al (?:muro|peto)|'
          r'(?:mensulas?|palomillas?|escuadras?) (?:a|en|sobre) (?:la )?(?:pared|muro|fachada)|adosad[oa] a (?:la )?(?:vivienda|casa|nave)')
      .hasMatch(t);
  final topWall = RegExp(r'(?:sobre|encima de|en la coronacion de|coronando) (?:el |un |la |una )?(?:murete|muro|tapia|zocalo|pared baja|muro bajo)|'
          r'(?:sobre|encima del?) (?:muro|murete) de|coronacion del muro')
      .hasMatch(t);
  final edgeSlab = RegExp(r'(?:al|en el|a|sobre el|por el) (?:canto|frente|borde) (?:del?|de la) (?:forjado|losa|balcon|terraza|voladizo)|'
          r'anclaje lateral|anclad[oa] (?:de|por) (?:lado|canto)|fijacion lateral|a canto de forjado|en el canto')
      .hasMatch(t);
  final petoLateral = RegExp(r'(?:cara|parte) interior del (?:peto|antepecho)|(?:anclad|fijad|atornillad)[oa]s? al (?:peto|antepecho)').hasMatch(t);
  final onPeto = RegExp(r'(?:sobre|encima de) (?:el |la )?(?:peto|albardilla|antepecho|pretil)|a caballo').hasMatch(t);

  if (edgeSlab) {
    base = 'forjado';
    mount = 'lateral';
  } else if (petoLateral && !onPeto) {
    base = 'peto';
    mount = 'lateral';
  } else if (onPeto) {
    base = 'peto';
    mount = 'coronacion';
  } else if (topWall) {
    base = 'muro';
    mount = 'coronacion';
  } else if (lateralWall) {
    base = 'muro';
    mount = 'lateral';
  } else if (RegExp(r'(?:sobre|en) (?:la |el |una |un )?(?:cubierta|tejado) (?:existente|de la nave|del edificio|de chapa|de panel|de teja|plana)|'
          r'(?:sobre|en) (?:el |la )?(?:tejado|azotea no transitable)|sobre (?:las )?correas existentes')
      .hasMatch(t)) {
    base = 'cubierta';
  } else if (RegExp(r'(?:sobre|en) (?:una |la |el |un )?(?:tarima|deck|estructura de madera|vigas? de madera|forjado de madera|suelo de madera)').hasMatch(t)) {
    base = 'madera';
  } else if (RegExp(r'(?:sobre|en) (?:el |un |la |una )?(?:forjado|azotea|terraza|balcon|planta primera|primera planta|cubierta plana transitable)|'
          r'anclad[oa]s? al forjado|(?:sobre|en) (?:el |un )?forjado')
      .hasMatch(t)) {
    base = 'forjado';
  } else if (RegExp(r'(?:sobre|en) (?:la |una |el )?(?:roca|pena|granito)|terreno rocoso|suelo rocoso|lecho de roca').hasMatch(t)) {
    base = 'roca';
  } else if (RegExp(r'(?:sobre|en) (?:el |la |un |una )?(?:asfalto|adoquin(?:ado)?|baldosa|baldosas|pavimento|terrazo|gres|aglomerado)|'
          r'(?:suelo|patio) (?:de |con )?(?:adoquin|baldosa|asfalto|terrazo)')
      .hasMatch(t)) {
    base = 'pavimento';
  } else if (RegExp(r'solera|losa (?:de hormigon|existente)|(?:sobre|en) (?:el |la |un |una )?(?:hormigon|suelo de hormigon|pavimento de hormigon|plaza de garaje|garaje|nave existente)|'
          r'suelo de la nave|hormigon impreso|hormigon pulido')
      .hasMatch(t)) {
    base = 'solera';
  } else if (RegExp(r'terreno natural|(?:sobre|en) (?:la |el )?(?:tierra|cesped|jardin|huerta|grava|zahorra|arena|campo|prado)|'
          r'suelo de tierra|tierra vegetal|(?:en|sobre) (?:un |una |el |la )?(?:terreno|solar|finca|parcela)(?! de)')
      .hasMatch(t)) {
    base = 'terreno';
  }
  if (base == 'muro' && mount == '' && RegExp(r'contra (?:el|la) (?:muro|pared)').hasMatch(t)) mount = 'lateral';

  // medidas del soporte
  double? wallH, wallThk, slabThk, edge;
  final wm = _wallMeasures(t).firstOrNull;
  if (wm != null) {
    final v = _toM(wm[3]!, wm[4]);
    final what = wm[5] ?? '';
    final low = wm[2] == 'murete' || wm[2] == 'zocalo de obra';
    if (what == 'espesor' || what == 'grosor' || what == 'ancho' ||
        (what.isEmpty && !low && (wm[4] == 'cm' || wm[4] == 'mm') && v <= 0.6)) {
      wallThk = v;
    } else if (v > 0.1 && v < 6) {
      wallH = v;
    }
  }
  final sm = RegExp('(?:forjado|losa|solera)\\s*(?:de\\s+hormigon\\s*)?(?:de|del)?\\s*$_num\\s*(cm|mm)').firstMatch(t) ??
      RegExp('(?:canto|espesor|grosor) (?:del?|de la) (?:forjado|losa|solera)\\s*(?:de|es de|:)?\\s*$_num\\s*(cm|mm)').firstMatch(t);
  if (sm != null) slabThk = _toM(sm[1]!, sm[2]);
  final em = RegExp('a\\s*$_num\\s*(cm|mm|m)\\s*del\\s*borde').firstMatch(t);
  if (em != null) edge = _toM(em[1]!, em[2]);

  // fijación de postes
  var postFix = '';
  if (RegExp(r'hincad[oa]s?|hinca(?:dos)? (?:en|al) (?:el )?terreno|clavad[oa]s? (?:en|al) (?:el )?(?:terreno|suelo)').hasMatch(t)) {
    postFix = 'hincado';
  } else if (RegExp(r'tornillos? (?:de cimentacion|helicoidal(?:es)?|de tierra|krinner)|pilotes? helicoidal(?:es)?|cimentacion helicoidal').hasMatch(t)) {
    postFix = 'tornillo';
  } else if (RegExp(r'dados? de hormigon|empotrad[oa]s? en (?:dados|hormigon)|recibid[oa]s? con hormigon').hasMatch(t)) {
    postFix = 'dado';
  } else if (RegExp(r'zapatas?').hasMatch(t)) {
    postFix = 'zapata';
  }

  // obstáculos (con posición a lo largo si se da)
  final obstacles = <SiteObstacle>[];
  for (final (kind, re, label) in _obstacleWords) {
    final m = RegExp('(?<![a-z])(?:$re)(?![a-z])([a-z ]{0,25}?\\s+a\\s*$_num$_unit)?').firstMatch(t);
    if (m == null) continue;
    // «ventana» y «puerta» solo cuentan como obstáculo cuando estorban
    if ((kind == 'ventana' || kind == 'puerta' || kind == 'pilar') &&
        !RegExp('(?:hay|con|tiene|junto a|delante de|debajo de|bajo|encima de|al lado de|respetar|salvar|esquivar|evitar)[a-z ]{0,12}(?:$re)').hasMatch(t)) {
      continue;
    }
    if (kind == 'ventana' && (type == StructureType.valla) && RegExp('reja').hasMatch(t)) continue;
    final at = m[2] == null ? null : _toM(m[2]!, m[3]);
    obstacles.add(SiteObstacle(kind, label, at));
  }

  final irregular = RegExp(r'terreno (?:irregular|desigual|sin nivelar|sin explanar|con desniveles|accidentado|ondulado)|'
          r'suelo (?:irregular|desigual|sin nivelar|que no esta a nivel|desnivelado)|no esta (?:a nivel|nivelado)')
      .hasMatch(t);
  final levelers = RegExp(r'(?:pies?|patas?|apoyos?|placas?) (?:regulables?|nivelables?|niveladoras?)|husillos?|tornillos? nivelador(?:es)?').hasMatch(t);

  // completar pendiente y desnivel
  if (profile == 'pendiente' && slope == 0 && drop == 0) {
    slope = 8;
    notes.add('Pendiente del terreno no indicada: se supone 8 %.');
  }
  if (profile == 'escalon' && drop == 0) {
    drop = 0.5;
    notes.add('Altura del escalón no indicada: se suponen 0,5 m.');
  }
  if (profile == 'escalonado' && drop == 0) {
    drop = 0.4 * (steps - 1);
    notes.add('Desnivel de los bancales no indicado: se suponen 0,4 m por nivel.');
  }
  final atM = RegExp('(?:escalon|resalto|salto)[a-z ]{0,20}?\\s+a\\s*$_num$_unit\\s*(?:del?\\s+(?:inicio|principio|arranque|esquina))?').firstMatch(t);
  final stepAt = atM == null ? null : _toM(atM[1]!, atM[2]);

  return SiteConditions(
    slopePct: slope,
    axis: axis,
    rising: rising,
    drop: drop,
    profile: profile,
    steps: steps,
    stepAt: stepAt,
    base: base,
    baseMaterial: (base == 'muro' || base == 'peto' || mat == 'ladrillo hueco') ? mat : '',
    mount: mount,
    wallH: wallH,
    wallThk: wallThk,
    slabThk: slabThk,
    edgeDist: edge,
    postFix: postFix,
    fence: fence,
    irregular: irregular,
    levelers: levelers,
    obstacles: obstacles,
    notes: notes,
  );
}

// ---------------------------------------------------------------------------
// Terreno (perfil) para el diseño y los planos
// ---------------------------------------------------------------------------

/// Cota del terreno en cada punto de la planta. El punto más alto está en
/// z = 0 (ahí se mide la altura pedida) y el resto queda por debajo.
class Terrain {
  final SiteConditions site;
  final double u0, u1; // extensión a lo largo del eje de caída
  late final double slope; // m/m

  Terrain(this.site, this.u0, this.u1) {
    final span = math.max(u1 - u0, 0.01);
    slope = site.profile == 'pendiente'
        ? (site.slopePct > 0 ? site.slopePct / 100 : site.drop / span)
        : 0;
  }

  double get span => math.max(u1 - u0, 0.01);

  /// Desnivel entre los extremos de la estructura.
  double get totalDrop => switch (site.profile) {
        'pendiente' => slope * span,
        'escalon' || 'escalonado' => site.drop,
        _ => 0,
      };

  double _down(double u) {
    // distancia recorrida desde el lado alto
    final d = site.rising ? (u1 - u) : (u - u0);
    switch (site.profile) {
      case 'pendiente':
        return slope * d;
      case 'escalon':
        final at = site.stepAt ?? span / 2;
        return d >= at - 1e-9 ? site.drop : 0;
      case 'escalonado':
        final n = math.max(2, site.steps);
        final w = span / n;
        final k = (d / w).floor().clamp(0, n - 1);
        return site.drop / (n - 1) * k;
      default:
        return 0;
    }
  }

  double z(double x, double y) => -_down(site.axis == 'y' ? y : x);

  double zAlong(double u) => -_down(u);

  /// Puntos de quiebro del perfil entre [a] y [b] (incluidos los extremos),
  /// para dibujarlo como polilínea.
  List<double> breaks(double a, double b) {
    final out = <double>{a, b};
    if (site.profile == 'escalon' || site.profile == 'escalonado') {
      final n = site.profile == 'escalon' ? 2 : math.max(2, site.steps);
      for (var k = 1; k < n; k++) {
        final d = site.profile == 'escalon' ? (site.stepAt ?? span / 2) : span / n * k;
        final u = site.rising ? u1 - d : u0 + d;
        if (u > a && u < b) {
          out.add(u - 1e-4);
          out.add(u + 1e-4);
        }
      }
    }
    return out.toList()..sort();
  }
}

// ---------------------------------------------------------------------------
// Aplicación al diseño
// ---------------------------------------------------------------------------

const _followTypes = {StructureType.valla, StructureType.barandilla};
const _levelTypes = {
  StructureType.nave,
  StructureType.marquesina,
  StructureType.entreplanta,
  StructureType.pasarela,
  StructureType.torre,
  StructureType.estanteria,
  StructureType.portico,
  StructureType.poste,
};

bool _vertical(Member m) => (m.a.x - m.b.x).abs() < 0.01 && (m.a.y - m.b.y).abs() < 0.01;

Member _with(Member m, Vec3 a, Vec3 b) => Member(role: m.role, profile: m.profile, a: a, b: b, webDir: m.webDir, cut: m.cut);

Surface _shiftSurface(Surface s, Vec3 Function(Vec3) f) => Surface(f(s.a), f(s.b), f(s.c), f(s.d), s.kind);

/// Aplica el emplazamiento al diseño: geometría, cimentación, anclajes y avisos.
void applySite(Design d) {
  final site = d.spec.site;
  if (site.isEmpty) return;
  final type = d.spec.type;
  if (d.members.isEmpty) return;

  var x0 = 1e9, x1 = -1e9, y0 = 1e9, y1 = -1e9;
  for (final m in d.members) {
    for (final p in [m.a, m.b]) {
      x0 = math.min(x0, p.x);
      x1 = math.max(x1, p.x);
      y0 = math.min(y0, p.y);
      y1 = math.max(y1, p.y);
    }
  }

  for (final n in site.notes) {
    if (!d.hypotheses.contains(n)) d.hypotheses.add(n);
  }

  if (site.sloped) {
    // el perfil se mide entre los apoyos extremos (no entre vuelos ni aleros)
    var sx0 = x0, sx1 = x1, sy0 = y0, sy1 = y1;
    if (d.frameX.length >= 2) {
      sx0 = d.frameX.reduce(math.min);
      sx1 = d.frameX.reduce(math.max);
    }
    if (d.gridY.length >= 2) {
      sy0 = d.gridY.reduce(math.min);
      sy1 = d.gridY.reduce(math.max);
    }
    final terrain = site.axis == 'y' ? Terrain(site, sy0, sy1) : Terrain(site, sx0, sx1);
    d.terrain = terrain;
    if (_followTypes.contains(type)) {
      _followGround(d, terrain);
    } else if (_levelTypes.contains(type)) {
      _levelOnGround(d, terrain);
    } else {
      _slopeNotesOnly(d, terrain);
    }
    _groundSurfaces(d, terrain, x0, x1, y0, y1);
  }

  _support(d, site);
  _obstacles(d, site);
  if (site.irregular || site.levelers) {
    d.hypotheses.add('Terreno o suelo irregular: placas de anclaje sobre mortero de nivelación sin retracción (≤ 50 mm) '
        '${site.levelers ? 'o pies regulables con husillo M20 (± 40 mm)' : 'y cuñas de acero para aplomar'}; '
        'si la diferencia pasa de 5 cm, recrecido de hormigón o dado bajo cada apoyo.');
  }
}

/// Vallas y barandillas: paños inclinados o escalonados siguiendo el terreno.
void _followGround(Design d, Terrain tr) {
  final site = d.spec.site;
  final stepped = site.fence == 'escalonada' ||
      (site.fence.isEmpty && (site.profile != 'pendiente' || tr.slope > 0.25));
  final posts = <double>{};
  for (final m in d.members) {
    if (_vertical(m) && math.min(m.a.z, m.b.z) < 0.05 &&
        (m.role == MemberRole.post || m.role == MemberRole.column || m.role == MemberRole.gablePost)) {
      posts.add(double.parse(m.a.x.toStringAsFixed(3)));
    }
  }
  final xs = posts.toList()..sort();
  double panelShift(double x) {
    if (!stepped || xs.length < 2) return tr.z(x, 0);
    for (var i = 0; i + 1 < xs.length; i++) {
      if (x < xs[i + 1] - 1e-6 || i + 2 == xs.length) return tr.z((xs[i] + xs[i + 1]) / 2, 0);
    }
    return tr.z((xs[xs.length - 2] + xs.last) / 2, 0);
  }

  double postTopShift(double x) {
    if (!stepped || xs.length < 2) return tr.z(x, 0);
    final i = xs.indexWhere((v) => (v - x).abs() < 0.005);
    final left = i > 0 ? tr.z((xs[i - 1] + xs[i]) / 2, 0) : null;
    final right = i >= 0 && i + 1 < xs.length ? tr.z((xs[i] + xs[i + 1]) / 2, 0) : null;
    return [left, right].whereType<double>().fold<double>(-1e9, math.max);
  }

  final out = <Member>[];
  for (final m in d.members) {
    final isPost = _vertical(m) && math.min(m.a.z, m.b.z) < 0.05 && posts.contains(double.parse(m.a.x.toStringAsFixed(3)));
    if (isPost) {
      final g = tr.z(m.a.x, m.a.y);
      final top = postTopShift(m.a.x);
      final lowA = m.a.z <= m.b.z;
      final a = lowA ? Vec3(m.a.x, m.a.y, m.a.z + g) : Vec3(m.a.x, m.a.y, m.a.z + top);
      final b = lowA ? Vec3(m.b.x, m.b.y, m.b.z + top) : Vec3(m.b.x, m.b.y, m.b.z + g);
      out.add(_with(m, a, b));
    } else if (!stepped) {
      Vec3 f(Vec3 p) => Vec3(p.x, p.y, p.z + tr.z(p.x, p.y));
      out.add(_with(m, f(m.a), f(m.b)));
    } else {
      // paños escalonados: cada pieza baja con su paño; las que cruzan un poste se parten en él
      final lo = math.min(m.a.x, m.b.x), hi = math.max(m.a.x, m.b.x);
      final cuts = [lo, ...xs.where((x) => x > lo + 1e-3 && x < hi - 1e-3), hi];
      for (var k = 0; k + 1 < cuts.length; k++) {
        Vec3 at(double x) {
          final t = (m.b.x - m.a.x).abs() < 1e-9 ? 0.0 : (x - m.a.x) / (m.b.x - m.a.x);
          return m.a + (m.b - m.a) * t;
        }
        final pa = cuts.length == 2 ? m.a : at(cuts[k]), pb = cuts.length == 2 ? m.b : at(cuts[k + 1]);
        final sh = panelShift((pa.x + pb.x) / 2);
        out.add(_with(m, Vec3(pa.x, pa.y, pa.z + sh), Vec3(pb.x, pb.y, pb.z + sh)));
      }
    }
  }
  d.members
    ..clear()
    ..addAll(out);
  d.surfaces = [
    for (final s in d.surfaces)
      stepped
          ? (() {
              final sh = panelShift((s.a.x + s.b.x + s.c.x + s.d.x) / 4);
              return _shiftSurface(s, (p) => Vec3(p.x, p.y, p.z + sh));
            })()
          : _shiftSurface(s, (p) => Vec3(p.x, p.y, p.z + tr.z(p.x, p.y))),
  ];
  for (var i = 0; i < d.footings.length; i++) {
    final f = d.footings[i];
    d.footings[i] = Vec3(f.x, f.y, f.z + tr.z(f.x, f.y));
  }
  final drop = tr.totalDrop;
  if (stepped) {
    d.hypotheses.add('Terreno con desnivel de ${_f(drop)} m a lo largo: paños escalonados, cada uno horizontal y bajado '
        'al nivel del terreno en su centro; los postes llegan al paño más alto que reciben.');
    if (d.spec.type == StructureType.barandilla || d.spec.type == StructureType.valla) {
      final gap = xs.length >= 2 ? (tr.slope * (xs[1] - xs[0]) / 2) : site.drop / 2;
      if (gap > 0.1) {
        d.warnings.add('En los extremos de cada paño escalonado queda un hueco bajo de hasta ${_f(gap * 100, 0)} cm: '
            '${d.spec.type == StructureType.barandilla ? 'en barandillas no puede pasar una esfera de 10 cm (CTE DB-SUA 1): pon rodapié o reduce el paño.' : 'ciérralo con un zócalo o un faldón de malla si hay animales.'}');
      }
    }
  } else {
    d.hypotheses.add('Terreno en pendiente del ${_f(tr.slope * 100, 1)} % (desnivel ${_f(drop)} m): largueros y '
        'pasamanos inclinados paralelos al terreno; montantes y barrotes verticales (corte a inglete en los encuentros).');
    if (d.spec.type == StructureType.barandilla) {
      d.hypotheses.add('En tramos inclinados la altura de la barandilla se mide en vertical desde la línea de pendiente '
          '(CTE DB-SUA 1: ≥ 0,90 m en rampas y escaleras con desnivel ≤ 6 m).');
    }
  }
  d.assembly.insert(0, 'Replanteo del perfil del terreno: tomar cotas en cada poste y marcar la altura de corte de cada uno '
      '(desnivel total ${_f(drop)} m).');
}

/// Estructuras que mantienen su nivel: los apoyos bajan hasta el terreno.
void _levelOnGround(Design d, Terrain tr) {
  final grown = <String, (double, Member)>{};
  double maxGrow = 0;
  Member? longest;
  for (var i = 0; i < d.members.length; i++) {
    final m = d.members[i];
    final ga = m.a.z.abs() < 0.02 ? tr.z(m.a.x, m.a.y) : 0.0;
    final gb = m.b.z.abs() < 0.02 ? tr.z(m.b.x, m.b.y) : 0.0;
    if (ga == 0 && gb == 0) continue;
    final nm = _with(m, Vec3(m.a.x, m.a.y, m.a.z + ga), Vec3(m.b.x, m.b.y, m.b.z + gb));
    d.members[i] = nm;
    final grow = -(ga + gb);
    if (_vertical(m) && grow > maxGrow + 1e-6) {
      maxGrow = grow;
      longest = nm;
    }
    if (_vertical(m)) grown['${m.a.x.toStringAsFixed(2)}|${m.a.y.toStringAsFixed(2)}'] = (grow, nm);
  }
  d.surfaces = [
    for (final s in d.surfaces)
      _shiftSurface(s, (p) => p.z.abs() < 0.02 ? Vec3(p.x, p.y, p.z + tr.z(p.x, p.y)) : p),
  ];
  for (var i = 0; i < d.footings.length; i++) {
    final f = d.footings[i];
    d.footings[i] = Vec3(f.x, f.y, f.z + tr.z(f.x, f.y));
  }
  final drop = tr.totalDrop;
  final what = switch (d.spec.site.profile) {
    'escalon' => 'escalón de ${_f(drop)} m',
    'escalonado' => 'bancales (${d.spec.site.steps} niveles, ${_f(drop)} m)',
    _ => 'pendiente del ${_f(tr.slope * 100, 1)} % (${_f(drop)} m de desnivel)',
  };
  d.hypotheses.add('Terreno con $what ${d.spec.site.axis == 'y' ? 'a lo ancho' : 'a lo largo'}: la estructura se '
      'mantiene a nivel y la altura pedida se mide en el punto más alto del terreno; los apoyos del lado bajo '
      'crecen hasta ${_f(maxGrow)} m.');
  if (longest != null && maxGrow > 0.05) {
    final p = longest.profile;
    final l0 = math.max(0.3, longest.length - maxGrow), l1 = longest.length;
    final r = _chiB(l0 * 1000, p) / _chiB(l1 * 1000, p);
    final base = d.checks
        .where((c) => RegExp(r'^(?:Pilar|Poste|Montante|Pata|Soporte)', caseSensitive: false).hasMatch(c.element))
        .fold<double>(0, (s, c) => math.max(s, c.utilization));
    final eta = (base > 0 ? base : 0.5) * r;
    d.checks.add(Check('Pilar más largo por el desnivel (${p.name}, L = ${_f(l1)} m)', 'Pandeo con la longitud real',
        eta, 'χ(${_f(l0)} m)/χ(${_f(l1)} m) = ${_f(r, 2)} sobre el pilar tipo'));
    if (eta > 1) {
      d.warnings.add('Los pilares del lado bajo (${_f(l1)} m) no cumplen a pandeo con ${p.name}: sube un perfil, '
          'arriostra a media altura o recrece el apoyo con un dado o un muro.');
    }
  }
  if (maxGrow > 1.0) {
    d.warnings.add('Desnivel de ${_f(maxGrow)} m bajo la estructura: estudiar muro de contención o talud estable y '
        'zapatas escalonadas (la base de cada zapata siempre en terreno firme y horizontal).');
  }
  if (d.spec.type == StructureType.nave || d.spec.type == StructureType.entreplanta) {
    d.warnings.add('${d.spec.type == StructureType.nave ? 'La solera de la nave' : 'El suelo bajo el altillo'} necesita '
        'explanación (desmonte/terraplén) o un muro de contención: el desnivel no lo absorben los pilares si hay que pisar.');
  }
  if (d.spec.type == StructureType.marquesina) {
    d.hypotheses.add('Marquesina en terreno inclinado: correas y cubierta conservan su pendiente de evacuación; '
        'comprobar el gálibo de los vehículos en el lado alto.');
  }
  final cols = grown.values.where((e) => e.$1 > 0.005).length;
  if (cols > 0) {
    d.assembly.insert(0, 'Replanteo con nivel láser: cota de cada zapata y longitud de cada pilar '
        '($cols apoyos más largos que el tipo, hasta +${_f(maxGrow)} m).');
  }
}

void _slopeNotesOnly(Design d, Terrain tr) {
  final s = d.spec;
  final drop = tr.totalDrop;
  switch (s.type) {
    case StructureType.cancela:
      final leaf = s.variant.contains('corredera') ? s.length : (s.variant.contains('dos hojas') ? s.length / 2 : s.length);
      if (s.variant.contains('corredera')) {
        d.warnings.add('Cancela corredera con terreno en pendiente (${_f(drop)} m): el carril tiene que ir a nivel; '
            'hace falta un murete o un rebaje en el recorrido de la hoja, o una hoja con el bajo inclinado.');
      } else {
        final lift = tr.slope * leaf;
        d.warnings.add('Cancela abatible sobre terreno que ${s.site.rising ? 'sube' : 'baja'}: si abre hacia el lado alto, '
            'el canto inferior choca a ${_f(lift * 100, 0)} cm del suelo al final del giro. Abre hacia el lado bajo, '
            'eleva la hoja o usa bisagras con subida (rampantes).');
      }
      break;
    case StructureType.escalera:
      d.hypotheses.add('El arranque de la escalera apoya en terreno inclinado: dado de hormigón horizontal bajo las zancas.');
      break;
    case StructureType.cercha:
      d.hypotheses.add('Muros de apoyo a distinta cota (desnivel ${_f(drop)} m): igualar con durmiente o '
          'pilastras para que las cerchas apoyen a nivel.');
      break;
    default:
      d.hypotheses.add('Terreno con desnivel de ${_f(drop)} m: ajustar los apoyos en obra.');
  }
}

/// Terreno como superficie para el render y la isométrica.
void _groundSurfaces(Design d, Terrain tr, double x0, double x1, double y0, double y1) {
  const m = 0.8;
  final ax = d.spec.site.axis;
  final a0 = ax == 'y' ? y0 - m : x0 - m, a1 = ax == 'y' ? y1 + m : x1 + m;
  final b0 = ax == 'y' ? x0 - m : y0 - m, b1 = ax == 'y' ? x1 + m : y1 + m;
  Vec3 pt(double a, double b, double z) => ax == 'y' ? Vec3(b, a, z) : Vec3(a, b, z);
  final cuts = tr.breaks(a0, a1);
  final out = <Surface>[];
  for (var i = 0; i + 1 < cuts.length; i++) {
    final ua = cuts[i], ub = cuts[i + 1];
    if (ub - ua < 1e-3) {
      // contrahuella del escalón
      final za = tr.zAlong(ua - 1e-3), zb = tr.zAlong(ub + 1e-3);
      out.add(Surface(pt(ua, b0, za), pt(ua, b1, za), pt(ua, b1, zb), pt(ua, b0, zb), SurfaceKind.ground));
      continue;
    }
    final mid = (ua + ub) / 2;
    final za = d.spec.site.profile == 'pendiente' ? tr.zAlong(ua) : tr.zAlong(mid);
    final zb = d.spec.site.profile == 'pendiente' ? tr.zAlong(ub) : tr.zAlong(mid);
    out.add(Surface(pt(ua, b0, za), pt(ub, b0, zb), pt(ub, b1, zb), pt(ua, b1, za), SurfaceKind.ground));
  }
  d.surfaces = [...out, ...d.surfaces];
}

/// Coeficiente de pandeo curva b (α = 0,34) sobre el eje débil.
double _chiB(double lMm, SteelProfile p) {
  final i = math.sqrt(p.iz / math.max(p.area, 0.01)) * 10; // mm
  final lam = lMm / math.max(i, 1) / 86.8;
  final phi = 0.5 * (1 + 0.34 * (lam - 0.2) + lam * lam);
  return math.min(1.0, 1 / (phi + math.sqrt(math.max(0, phi * phi - lam * lam))));
}

/// Cimentación y anclajes según el soporte.
void _support(Design d, SiteConditions site) {
  final s = d.spec;
  final hasPosts = d.members.any((m) => _vertical(m) &&
      (m.role == MemberRole.column || m.role == MemberRole.post || m.role == MemberRole.gablePost));
  int anchorDiam() {
    for (final b in d.bolts) {
      if (RegExp('anclaje', caseSensitive: false).hasMatch(b.description)) {
        final m = RegExp(r'M(\d+)').firstMatch(b.spec);
        if (m != null) return int.parse(m[1]!);
      }
    }
    return 12;
  }

  final dia = anchorDiam();
  (String, String)? anchor; // (descripción, especificación)
  final hyp = <String>[];
  final warn = <String>[];
  var noFootings = false;
  switch (site.base) {
    case 'solera':
      noFootings = true;
      anchor = ('Anclaje químico', 'M$dia x ${dia * 12} varilla 8.8 + resina epoxi (o anclaje mecánico de expansión M$dia con ETA)');
      hyp.add('Apoyo sobre solera o losa existente: anclaje químico M$dia; la solera debe tener ≥ 15 cm de hormigón '
          'y no estar fisurada. Si el pilar transmite mucha carga, cortar la solera y hacer zapata.');
      break;
    case 'forjado':
      noFootings = true;
      if (site.mount == 'lateral') {
        anchor = ('Anclaje químico lateral', 'M$dia x ${dia * 10} varilla 8.8 + resina epoxi con ETA, a ≥ 100 mm del borde superior');
        hyp.add('Anclaje lateral al canto del forjado: placa vertical con 2 anclajes químicos M$dia por poste, '
            'a ≥ 100 mm de las aristas y ≥ 2,5·d entre ellos; el canto debe ser macizo (zuncho), no bovedilla.');
        if (site.slabThk != null && site.slabThk! < 0.2) {
          warn.add('Canto de forjado de ${_f(site.slabThk! * 100, 0)} cm: con menos de 20 cm no caben dos anclajes con '
              'distancias al borde; usa una placa en L que abrace el canto o ancla por arriba.');
        }
        _lateralGeometry(d, 0.15);
      } else {
        anchor = ('Anclaje químico', 'M$dia x ${dia * 10} varilla 8.8 + resina epoxi (sobre zuncho o nervio)');
        hyp.add('Apoyo sobre forjado existente: anclar sobre vigas, zunchos o nervios (no en bovedilla); '
            'impermeabilización repuesta con pieza de sellado alrededor de cada placa. '
            'Comprobar con el técnico que el forjado admite la carga añadida.');
      }
      if (site.edgeDist != null && site.edgeDist! < 0.1) {
        warn.add('Anclaje a ${_f(site.edgeDist! * 100, 0)} cm del borde: con menos de 10 cm el hormigón se rompe '
            'en cono; separa la placa o pásala al canto con anclaje lateral.');
      }
      break;
    case 'muro':
      noFootings = site.mount == 'lateral' || site.mount == 'coronacion';
      final hollow = site.baseMaterial.contains('hueco') || site.baseMaterial.contains('bloque') ||
          site.baseMaterial.contains('yeso');
      anchor = hollow
          ? ('Anclaje químico con tamiz', 'M$dia x ${dia * 10} varilla 8.8 + resina + tamiz de malla (fábrica hueca)')
          : site.baseMaterial.contains('piedra')
              ? ('Anclaje químico', 'M$dia x ${dia * 14} varilla inox A4 + resina para piedra')
              : ('Anclaje químico', 'M$dia x ${dia * 10} varilla 8.8 + resina epoxi');
      if (site.mount == 'lateral') {
        hyp.add('Fijación lateral a muro${site.baseMaterial.isEmpty ? '' : ' de ${site.baseMaterial}'}: placas verticales '
            'con anclajes ${hollow ? 'químicos con tamiz' : 'químicos'} M$dia; en fábrica hueca, mejor pasante con '
            'contraplaca o buscar el zuncho/forjado.');
        if (site.baseMaterial.contains('yeso')) {
          warn.add('Tabique de placa de yeso: no admite anclajes estructurales. Hay que llegar a la estructura del edificio.');
        }
        _lateralGeometry(d, 0);
      } else if (site.mount == 'coronacion') {
        hyp.add('Apoyo sobre la coronación del muro${site.wallH != null ? ' (${_f(site.wallH!)} m)' : ''}: '
            'placas sobre la albardilla con anclaje ${hollow ? 'químico con tamiz' : 'químico'} M$dia a ≥ 7 cm '
            'de las caras${site.wallThk != null ? ' (muro de ${_f(site.wallThk! * 100, 0)} cm)' : ''}.');
        if (site.wallThk != null && site.wallThk! < 0.2) {
          warn.add('Muro de ${_f(site.wallThk! * 100, 0)} cm: es estrecho para anclar en coronación; usa una '
              'pletina lateral a la cara del muro o un zuncho de coronación de hormigón.');
        }
        if (_followTypes.contains(s.type) && site.wallH != null) _raiseOnWall(d, site.wallH!);
      }
      if (s.type == StructureType.marquesina && site.mount == 'lateral') {
        hyp.add('Marquesina adosada: la línea de pilares junto al muro puede sustituirse por un perfil durmiente anclado '
            'al muro (anclajes cada ≤ 60 cm), siempre que el muro sea de carga.');
      }
      break;
    case 'peto':
      noFootings = true;
      anchor = ('Anclaje químico', 'M$dia x ${dia * 8} varilla inox A4 + resina, a ≥ 7 cm de las caras del peto');
      hyp.add('Fijación al peto${site.mount == 'lateral' ? ' por su cara interior' : ' (sobre la albardilla)'}: '
          'comprobar que el peto es macizo o tiene zuncho; si es de ladrillo hueco, anclaje con tamiz.');
      if (site.mount == 'lateral') _lateralGeometry(d, 0);
      break;
    case 'roca':
      noFootings = true;
      anchor = ('Anclaje a roca', 'Barra corrugada Ø${dia + 4} B500S + resina o lechada, empotrada ≥ ${(dia + 4) * 15} mm');
      hyp.add('Apoyo sobre roca: sin zapata; dado de regularización de 10–15 cm y anclajes con resina o lechada '
          'en taladro, previa limpieza de la roca alterada.');
      break;
    case 'pavimento':
      anchor = ('Pernos de anclaje', 'M$dia B500S en dado de hormigón (atravesando el pavimento)');
      hyp.add('Sobre pavimento de adoquín, baldosa o asfalto: no anclar al pavimento. Levantar la pieza, '
          'hacer dado o zapata y reponer el acabado alrededor de la placa.');
      break;
    case 'madera':
      noFootings = true;
      anchor = ('Fijación a madera', 'Tirafondos Ø${math.max(8, dia - 2)} x 120 mm o pernos pasantes M$dia con arandela ancha');
      hyp.add('Apoyo sobre estructura de madera: fijar a vigas o durmientes (nunca solo a la tarima), con tirafondos '
          'o pernos pasantes y arandela ancha; separación ≥ 5·d a la testa.');
      break;
    case 'cubierta':
      noFootings = true;
      anchor = ('Fijación a la estructura de cubierta', 'Abarcones o placas M$dia a correas/vigas existentes + remate estanco');
      hyp.add('Sobre cubierta existente: apoyos sobre correas o vigas (nunca solo a la chapa o al panel), con piezas de '
          'estanqueidad en cada paso. Comprobar la capacidad de la cubierta con la carga añadida.');
      warn.add('Verifica que la estructura de la cubierta existente admite el peso y el viento de lo que se añade.');
      break;
    case 'terreno':
      if (_followTypes.contains(s.type) || s.type == StructureType.cancela) {
        hyp.add(switch (site.postFix) {
          'hincado' => 'Postes hincados en el terreno ≥ 0,6–0,8 m (terreno compacto, sin roca). Comprobar en obra.',
          'tornillo' => 'Postes sobre tornillos de cimentación helicoidales (L ≥ 0,8 m) con placa atornillada.',
          _ => 'Postes en terreno natural: dado de hormigón HM-20 de 30x30x50 cm por poste '
              '(40x40x60 en los de esquina y cancela).',
        });
      } else {
        hyp.add('Terreno natural: zapatas aisladas apoyadas por debajo de la tierra vegetal (≥ 50–80 cm), sobre '
            'terreno firme; se recomienda estudio geotécnico.');
      }
      break;
  }
  if (site.postFix == 'tornillo' && site.base != 'terreno') {
    hyp.add('Cimentación con tornillos helicoidales (L ≥ 0,8–1,2 m según carga) y placa adaptadora atornillada.');
    noFootings = true;
    anchor = ('Tornillo de cimentación', 'Tornillo helicoidal galvanizado Ø76 x 1000 mm + placa adaptadora M$dia');
  }
  if (site.postFix == 'hincado' && site.base != 'terreno') {
    hyp.add('Postes hincados ≥ 0,6–0,8 m en el terreno.');
    noFootings = true;
  }

  if (anchor != null && hasPosts) {
    for (var i = 0; i < d.bolts.length; i++) {
      final b = d.bolts[i];
      if (RegExp('anclaje', caseSensitive: false).hasMatch(b.description)) {
        d.bolts[i] = BoltItem(anchor.$1, anchor.$2, b.qty, '${b.use} – ${site.baseLabel}');
      }
    }
    if (!d.bolts.any((b) => b.description == anchor!.$1)) {
      final n = _groundSupports(d);
      if (n > 0) d.bolts.add(BoltItem(anchor.$1, anchor.$2, n * 4, 'Apoyos – ${site.baseLabel}'));
    }
  }
  if (noFootings && d.footingSize > 0) {
    d.footingSize = 0;
    d.hypotheses.removeWhere((h) => h.startsWith('Cimentación orientativa'));
  }
  d.hypotheses.addAll(hyp);
  for (final w in warn) {
    if (!d.warnings.contains(w)) d.warnings.add(w);
  }
}

int _groundSupports(Design d) {
  final seen = <String>{};
  for (final m in d.members) {
    if (!_vertical(m)) continue;
    if (m.role != MemberRole.column && m.role != MemberRole.post && m.role != MemberRole.gablePost) continue;
    seen.add('${m.a.x.toStringAsFixed(2)}|${m.a.y.toStringAsFixed(2)}');
  }
  return seen.length;
}

/// Anclaje lateral: los postes bajan [below] m por el canto y llevan placa lateral.
void _lateralGeometry(Design d, double below) {
  var n = 0;
  final zMin = d.members.fold<double>(1e9, (s, m) => math.min(s, math.min(m.a.z, m.b.z)));
  for (var i = 0; i < d.members.length; i++) {
    final m = d.members[i];
    if (!_vertical(m) || (m.role != MemberRole.post && m.role != MemberRole.column)) continue;
    if ((math.min(m.a.z, m.b.z) - zMin).abs() > 0.05) continue;
    n++;
    if (below > 0) {
      final lowA = m.a.z <= m.b.z;
      d.members[i] = lowA
          ? _with(m, Vec3(m.a.x, m.a.y, m.a.z - below), m.b)
          : _with(m, m.a, Vec3(m.b.x, m.b.y, m.b.z - below));
    }
  }
  if (n == 0) return;
  d.plates.add(PlatePiece(
      mark: 'PL',
      description: 'Placa lateral de anclaje (vertical, a canto o cara de muro)',
      w: 120,
      h: 200,
      t: 10,
      qty: n,
      notes: '2 anclajes laterales por placa, taladros a ≥ 50 mm de los bordes de la chapa'));
  d.welds.add(WeldSpec(
      joint: 'Montante – placa lateral (PL)',
      type: 'En ángulo',
      throat: 4,
      lengthPerJoint: 2 * 120.0 + 2 * 60.0,
      count: n));
}

/// Vallas sobre murete: la estructura sube a la coronación y el murete se dibuja.
void _raiseOnWall(Design d, double h) {
  for (var i = 0; i < d.members.length; i++) {
    final m = d.members[i];
    d.members[i] = _with(m, Vec3(m.a.x, m.a.y, m.a.z + h), Vec3(m.b.x, m.b.y, m.b.z + h));
  }
  d.surfaces = [for (final s in d.surfaces) _shiftSurface(s, (p) => Vec3(p.x, p.y, p.z + h))];
  var x0 = 1e9, x1 = -1e9;
  for (final m in d.members) {
    x0 = math.min(x0, math.min(m.a.x, m.b.x));
    x1 = math.max(x1, math.max(m.a.x, m.b.x));
  }
  final t = d.spec.site.wallThk ?? 0.2;
  Vec3 g(double x, double y, double z) => Vec3(x, y, z + (d.terrain?.z(x, y) ?? 0));
  d.surfaces.add(Surface(g(x0 - 0.1, -t / 2, 0), g(x1 + 0.1, -t / 2, 0), g(x1 + 0.1, -t / 2, h), g(x0 - 0.1, -t / 2, h), SurfaceKind.wall));
  d.surfaces.add(Surface(g(x0 - 0.1, -t / 2, h), g(x1 + 0.1, -t / 2, h), g(x1 + 0.1, t / 2, h), g(x0 - 0.1, t / 2, h), SurfaceKind.wall));
  d.hypotheses.add('${d.spec.type == StructureType.barandilla ? 'Barandilla' : 'Valla'} sobre murete de ${_f(h)} m: '
      'altura total desde el terreno ${_f(h + d.spec.height)} m.');
  if (d.spec.type == StructureType.barandilla && h < 0.9 && h + d.spec.height < 0.9) {
    d.warnings.add('Murete + barandilla no llegan a 0,90 m de protección (CTE DB-SUA 1).');
  }
}

/// Interferencias con obstáculos puntuales.
void _obstacles(Design d, SiteConditions site) {
  if (site.obstacles.isEmpty) return;
  final cols = <Vec3>[];
  final seen = <String>{};
  for (final m in d.members) {
    if (!_vertical(m)) continue;
    if (m.role != MemberRole.column && m.role != MemberRole.post && m.role != MemberRole.gablePost) continue;
    final p = m.a.z <= m.b.z ? m.a : m.b;
    if (seen.add('${p.x.toStringAsFixed(2)}|${p.y.toStringAsFixed(2)}')) cols.add(p);
  }
  for (final o in site.obstacles) {
    final advice = switch (o.kind) {
      'bajante' => 'separar el pilar ≥ 10 cm de la bajante o desviarla con codos; no embeberla en la placa',
      'arqueta' => 'no apoyar zapatas ni placas sobre arquetas o registros: desplazar el apoyo o puentear con una viga',
      'arbol' => 'respetar el alcorque y las raíces (≥ 1 m al tronco); dejar hueco en la cubierta o recortar el paño',
      'farola' => 'mantener ≥ 0,5 m de la farola o poste y sus canalizaciones; avisar a la compañía si hay que moverlo',
      'tuberia' => 'localizar las instalaciones enterradas antes de excavar; las zapatas no pueden cortarlas',
      'canalon' => 'el remate de la cubierta debe evacuar al canalón existente o llevar canalón propio',
      'junta' => 'no unir rígidamente piezas a ambos lados de una junta de dilatación: apoyo deslizante o dos tramos',
      'pilar' => 'apoyar en el pilar existente solo con su comprobación; si no, pilar propio separado',
      'ventana' => 'no tapar ni anclar en el hueco de la ventana; los anclajes a ≥ 15 cm del cerco',
      'puerta' => 'dejar libre el barrido y el paso de la puerta (≥ 0,80 m de hueco libre)',
      'contador' => 'dejar accesibles contadores y cuadros (la compañía exige acceso libre)',
      'maquina' => 'no apoyar en la máquina de aire: dejar 0,5 m libres para ventilación y mantenimiento',
      'chimenea' => 'separar ≥ 0,5 m de salidas de humos y usar material incombustible alrededor',
      'claraboya' => 'no apoyar sobre la claraboya: puentear con vigas sobre la estructura',
      'bordillo' => 'la placa no puede apoyar a caballo del bordillo: dado de hormigón por debajo',
      'riego' => 'dejar accesible la boca de riego o hidrante',
      _ => 'tenerlo en cuenta en el replanteo',
    };
    if (o.at == null) {
      d.hypotheses.add('${_cap(o.label)} en la zona de montaje: $advice.');
      continue;
    }
    final at = o.at!;
    final hit = cols.where((c) => (c.x - at).abs() < 0.3).toList();
    if (hit.isEmpty) {
      d.hypotheses.add('${_cap(o.label)} a ${_f(at)} m: ningún apoyo cae a menos de 30 cm; $advice.');
    } else {
      final c = hit.first;
      d.warnings.add('${_cap(o.label)} a ${_f(at)} m: el apoyo en x = ${_f(c.x)} m queda a ${_f((c.x - at).abs() * 100, 0)} cm. '
          'Desplaza ese apoyo (o cambia la modulación) y $advice.');
    }
  }
}

String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
