// Descomposición de descripciones compuestas («escalera en L con barandilla y
// rellano», «altillo con escalera de acceso y barandilla en el frente») en
// piezas con sus relaciones: qué va sobre qué, a qué lado y en qué tramo.
// Solo reglas: la tipología principal la siguen decidiendo las reglas y los
// embeddings; aquí se ordena lo demás que nombra el texto.
import 'model.dart';
import 'parser.dart' show normalize;

/// Pieza que nombra la descripción.
class DescPiece {
  final String kind; // escalera, barandilla, meseta, altillo…
  final StructureType? type; // tipología si es una estructura que se calcula
  final String form; // en L, de vidrio, de caracol… ('' si no lo dice)
  final String measure; // medida que acompaña a la pieza («de 1,1 m de alto»)
  final String quote; // trozo del texto
  final bool main; // pieza principal (la tipología de la ficha)
  const DescPiece(this.kind, this.type, {this.form = '', this.measure = '', this.quote = '', this.main = false});

  String get name => form.isEmpty ? kind : '$kind $form';

  DescPiece copyWith({bool? main, String? form, String? measure}) =>
      DescPiece(kind, type, form: form ?? this.form, measure: measure ?? this.measure, quote: quote, main: main ?? this.main);
}

/// Relación de una pieza con otra pieza o con el soporte.
class Relation {
  final String piece; // pieza que se describe
  final String kind; // sobre, lado, tramo, acceso, parte de
  final String target; // peto, forjado, ambos lados, primer tramo, altillo…
  final String detail; // medida del soporte («30 cm») u otra precisión
  const Relation(this.piece, this.kind, this.target, {this.detail = ''});

  String get text => switch (kind) {
    'sobre' => 'sobre ${_art(target)}$target${detail.isEmpty ? '' : ' de $detail'}',
    'lado' =>
      target.startsWith('lado')
          ? 'en el $target'
          : target == 'ambos lados'
          ? 'a ambos lados'
          : 'en $target',
    'tramo' => target.startsWith('todo') ? 'en $target' : 'en ${_art(target)}$target',
    'acceso' => 'para subir ${_al(target)}$target',
    'parte de' => 'en ${_art(target)}$target',
    _ => '$kind $target',
  };

  @override
  String toString() => '$piece: $text';
}

String _art(String noun) {
  final w = noun.split(' ').first;
  if (RegExp(r'(?:as|es)$').hasMatch(w) && w.endsWith('s')) return w.endsWith('as') ? 'las ' : 'los ';
  if (RegExp(r'^(?:dos|ambos|tres|todos)').hasMatch(w)) return 'los ';
  if (RegExp(r'^(?:primer|segundo|tercer|ultimo|último)').hasMatch(w)) return 'el ';
  const fem = {
    'escalera',
    'meseta',
    'pasarela',
    'marquesina',
    'nave',
    'cancela',
    'valla',
    'fachada',
    'pared',
    'losa',
    'solera',
    'albardilla',
    'terraza',
    'cubierta',
    'azotea',
    'plataforma',
    'entreplanta',
    'zanca',
    'viga',
    'puerta',
    'escala de gato',
  };
  return fem.contains(noun) || fem.contains(w) ? 'la ' : 'el ';
}

String _al(String noun) => _art(noun) == 'el ' ? 'al ' : 'a ${_art(noun)}';

/// Resultado: piezas (la principal primero) y relaciones.
class Composition {
  final List<DescPiece> pieces;
  final List<Relation> relations;
  const Composition(this.pieces, this.relations);
  static const empty = Composition([], []);

  /// La descripción junta más de una pieza o sitúa alguna.
  bool get compound => pieces.length > 1 || relations.any((r) => r.kind != 'parte de');

  DescPiece? get main => pieces.where((p) => p.main).firstOrNull ?? pieces.firstOrNull;

  List<Relation> of(String kind) => [
    for (final r in relations)
      if (r.piece == kind) r,
  ];

  /// Piezas que son otra estructura y se pueden calcular aparte.
  List<DescPiece> get separate => [
    for (final p in pieces)
      if (!p.main && p.type != null && p.type != main?.type && !_included(p)) p,
  ];

  /// La barandilla de una escalera, altillo o pasarela va en su cálculo.
  bool _included(DescPiece p) {
    final m = main?.type;
    if (p.type == StructureType.barandilla) {
      return m == StructureType.escalera ||
          m == StructureType.entreplanta ||
          m == StructureType.pasarela ||
          m == StructureType.torre;
    }
    return false;
  }

  /// Frase por pieza: «barandilla: a ambos lados, en los dos tramos».
  List<String> get lines => [
    for (final p in pieces)
      '${p.main ? 'Principal: ' : ''}${p.name}${p.measure.isEmpty ? '' : ' ${p.measure}'}'
          '${of(p.kind).isEmpty ? '' : ' (${of(p.kind).map((r) => r.text).join(', ')})'}',
  ];

  /// Texto para el LLM.
  String get forLlm => !compound ? '' : '\nPiezas que nombra la petición:\n${lines.map((l) => '- $l').join('\n')}';
}

/// Palabras de pieza: (patrón, pieza, tipología o null si es parte de otra).
const _pieceWords = <(String, String, StructureType?)>[
  (r'escalas? de gato', 'escala de gato', StructureType.escalera),
  (r'escaleras?|escalinatas?', 'escalera', StructureType.escalera),
  (r'barandillas?|antepechos?|quitamiedos|guardacuerpos', 'barandilla', StructureType.barandilla),
  (r'pasamanos', 'pasamanos', StructureType.barandilla),
  (r'rellanos?|mesetas?|descansillos?|descansos?', 'meseta', null),
  (r'altillos?|entreplantas?|plataformas?|altilllo', 'altillo', StructureType.entreplanta),
  (r'pasarelas?|puente peatonal', 'pasarela', StructureType.pasarela),
  (r'marquesinas?|pergolas?|porches?|tejadillos?|tejavanas?|cobertizos?|voladizo', 'marquesina', StructureType.marquesina),
  (r'naves?', 'nave', StructureType.nave),
  (r'puertas? peatonal(?:es)?|portillos?|puerta de paso', 'puerta peatonal', null),
  (
    r'cancelas?|portones?|puertas? corredera|puertas? abatible|puertas? de (?:entrada|garaje|acceso)',
    'cancela',
    StructureType.cancela,
  ),
  (r'vallas?|vallados?|verjas?|cerca', 'valla', StructureType.valla),
  (r'rejas?', 'reja', StructureType.valla),
  (r'rodapies?|zocalos?', 'rodapié', null),
  (r'trampillas?', 'trampilla', null),
  (r'aros de proteccion|jaula de proteccion|quitamiedos circular', 'aros de protección', null),
  (r'zancas?', 'zanca', null),
];

/// Piezas que pueden llevar otras (a las que se cuelga una pieza sin soporte).
const _hosts = {'escalera', 'escala de gato', 'altillo', 'pasarela', 'marquesina', 'nave', 'valla', 'cancela'};

const _supports =
    r'(peto|murete|muro|forjado|solera|albardilla|fachada|pared|zancas?|viga|losa|terraza|azotea|'
    r'cubierta|tejado|altillo|entreplanta|plataforma|pasarela|meseta|rellano|escalera|bordillo|terreno|suelo)';

final _formRe = <String, List<(RegExp, String)>>{
  'escalera': [
    (RegExp(r'en (?:forma de )?l(?![a-z])|de un cuarto|con giro de 90'), 'en L'),
    (RegExp(r'en (?:forma de )?u(?![a-z])|ida y vuelta|de dos tramos con giro|giro de 180'), 'en U'),
    (RegExp(r'caracol|helicoidal|espiral'), 'de caracol'),
    (RegExp(r'zanca central'), 'de zanca central'),
    (RegExp(r'(?<![a-z])recta'), 'recta'),
  ],
  'barandilla': [
    (RegExp(r'vidrio|cristal'), 'de vidrio'),
    (RegExp(r'cables?'), 'de cables'),
    (RegExp(r'chapa perforada'), 'de chapa perforada'),
    (RegExp(r'barrotes?'), 'de barrotes'),
    (RegExp(r'lamas?'), 'de lamas'),
    (RegExp(r'barras horizontales|listones|horizontales'), 'de barras horizontales'),
  ],
  'valla': [(RegExp(r'malla'), 'de malla'), (RegExp(r'chapa'), 'de chapa'), (RegExp(r'barrotes?'), 'de barrotes')],
  'cancela': [
    (RegExp(r'corredera'), 'corredera'),
    (RegExp(r'abatible|dos hojas|batiente'), 'abatible'),
    (RegExp(r'basculante|seccional'), 'basculante'),
  ],
};

final _measureRe = RegExp(
  r'(?:de\s+)?(\d+(?:\.\d+)?)\s*(m|cm|mm|metros?)?\s+de\s+(alto|altura|largo|ancho|longitud)'
  r'|(?:de\s+)(\d+(?:\.\d+)?)\s*(m|cm|mm|metros?)(?![a-z])',
);

String _fmtNum(String n) => n.replaceAll('.', ',');

/// Descompone la petición en piezas y relaciones. [main] es la tipología
/// que ya han decidido las reglas o los embeddings.
Composition decompose(String prompt, {StructureType? main}) {
  final t = normalize(prompt);
  // apariciones de piezas, sin solaparse (gana la más larga)
  final hits = <(int, int, String, StructureType?)>[];
  for (final (re, kind, type) in _pieceWords) {
    for (final m in RegExp('(?<![a-z])(?:$re)(?![a-z])').allMatches(t)) {
      if (hits.any((h) => m.start < h.$2 && m.end > h.$1)) continue;
      hits.add((m.start, m.end, kind, type));
    }
  }
  hits.sort((a, b) => a.$1.compareTo(b.$1));
  // las zancas son parte de la escalera, no pieza aparte; «sobre el altillo»
  // o «al altillo» es un soporte o un destino si no es lo pedido
  final pieces = <String, DescPiece>{};
  final relations = <Relation>[];
  final order = <String>[];
  void rel(Relation r) {
    if (!relations.any((x) => x.piece == r.piece && x.kind == r.kind && x.target == r.target)) relations.add(r);
  }

  String? mainKind;
  for (final h in hits) {
    if (main != null && h.$4 == main) {
      mainKind = h.$3;
      break;
    }
  }
  mainKind ??= hits.isEmpty ? null : hits.first.$3;

  for (var i = 0; i < hits.length; i++) {
    final (s, e, kind, type) = hits[i];
    if (kind == 'zanca') continue;
    final before = t.substring(s < 24 ? 0 : s - 24, s);
    // destino o soporte de otra pieza: «para subir al altillo», «sobre la meseta»
    final asTarget = RegExp(
      r'(?:sobre|encima de|a caballo de|al|a la|hasta el|hasta la|desde el|desde la|'
      r'acceso a|acceso al|acceder a|acceder al|subir a|subir al|entre|entre las|entre los)\s+(?:el |la |los |las |un |una |dos |ambas |ambos )?$',
    ).hasMatch(before);
    if (asTarget && kind != mainKind && pieces.isNotEmpty) continue;
    final next = i + 1 < hits.length ? hits[i + 1].$1 : t.length;
    // ventana de la pieza: hasta la siguiente pieza o el final de la frase
    var w = t.substring(s, next);
    final stop = RegExp(r'[.;]\s').firstMatch(w);
    if (stop != null) w = w.substring(0, stop.start);
    var form = '';
    for (final (re, f) in _formRe[kind] ?? const <(RegExp, String)>[]) {
      if (re.hasMatch(w)) {
        form = f;
        break;
      }
    }
    final mm = _measureRe.firstMatch(w.substring(e - s));
    final measure = mm == null || mm.start > 14
        ? ''
        : mm[1] != null
        ? 'de ${_fmtNum(mm[1]!)} ${mm[2] ?? 'm'} de ${mm[3]}'
        : 'de ${_fmtNum(mm[4]!)} ${mm[5]!.startsWith('metro') ? 'm' : mm[5]}';
    final old = pieces[kind];
    pieces[kind] = DescPiece(
      kind,
      type,
      form: old?.form.isNotEmpty == true ? old!.form : form,
      measure: old?.measure.isNotEmpty == true ? old!.measure : measure,
      quote: old?.quote ?? w.trim(),
      main: kind == mainKind,
    );
    if (old == null) order.add(kind);

    // sobre qué va
    final on = RegExp(
      r'(?:sobre|encima de|a caballo (?:de|del)|apoyad[ao]s? (?:en|sobre)|anclad[ao]s? (?:a|al|en)|'
      r'fijad[ao]s? (?:a|al|en)|coronando)\s+(?:el |la |los |las |un |una |su )?(?:canto (?:del?|de la) )?'
      '$_supports(?:\\s+(?:de|del)\\s+(?:la |el )?[a-z]+)?(?:\\s+de\\s+(\\d+(?:\\.\\d+)?)\\s*(cm|mm|m)?)?',
    ).firstMatch(w);
    if (on != null) {
      var target = on[1]!;
      if (target == 'rellano') target = 'meseta';
      if (target == 'entreplanta' || target == 'plataforma') target = 'altillo';
      if (target != kind) {
        rel(
          Relation(
            kind,
            'sobre',
            target,
            detail: on[2] == null ? '' : '${_fmtNum(on[2]!)} ${on[3] ?? (double.parse(on[2]!) > 5 ? 'cm' : 'm')}',
          ),
        );
      }
    }
    // a qué lado
    final side = <(RegExp, String)>[
      (RegExp(r'(?:a|en|por) (?:ambos|los dos) lados|(?:a|en) cada lado|doble pasamanos|por los dos costados'), 'ambos lados'),
      (RegExp(r'(?:a|en|por) (?:un|un solo) lado|(?:a|en) un costado'), 'un lado'),
      (RegExp(r'(?:a|en|por) la izquierda|lado izquierdo'), 'lado izquierdo'),
      (RegExp(r'(?:a|en|por) la derecha|lado derecho'), 'lado derecho'),
      (RegExp(r'lado (?:libre|abierto)|(?:en|por) el lado del hueco|lado del vacio'), 'lado libre'),
      (RegExp(r'(?:contra|junto a|pegad[ao] a|a) la pared|lado de la pared|a pared'), 'lado de la pared'),
      (RegExp(r'(?:en|por) (?:el|todo el) perimetro|perimetral|todo alrededor|alrededor'), 'todo el perímetro'),
      (RegExp(r'(?:en|por) el frente|frontal|(?:en|por) la parte delantera'), 'el frente'),
      (RegExp(r'(?:en|por) (?:el|la) (?:exterior|parte exterior)|lado exterior'), 'el exterior'),
      (RegExp(r'(?:en|por) (?:el|la) (?:interior|parte interior)|lado interior'), 'el interior'),
    ];
    for (final (re, target) in side) {
      if (re.hasMatch(w)) {
        rel(Relation(kind, 'lado', target));
        break;
      }
    }
    // en qué tramo
    final tramo = RegExp(
      r'(?:en|del|de) (?:el |los |las )?(primer|segundo|tercer|ultimo|dos|ambos|todos los|los dos|tres)'
      r' (?:tramos?|vanos?)|(?:en|sobre) (?:el |la )?(rellano|meseta|descansillo)|(?:en|a lo largo de) todo el (recorrido|largo|tramo)'
      r'|(?:en|solo en) (?:el |la )?(arranque|llegada|desembarco)',
    ).firstMatch(w);
    if (tramo != null && kind != 'meseta') {
      final target = tramo[1] != null
          ? switch (tramo[1]!) {
              'primer' => 'primer tramo',
              'segundo' => 'segundo tramo',
              'tercer' => 'tercer tramo',
              'ultimo' => 'último tramo',
              'tres' => 'tres tramos',
              _ => 'dos tramos',
            }
          : tramo[2] != null
          ? 'meseta'
          : tramo[3] != null
          ? 'todo el recorrido'
          : tramo[4]!;
      rel(Relation(kind, 'tramo', target));
    }
    // a qué da acceso
    final acc = RegExp(
      r'(?:para (?:subir|acceder|bajar|llegar)|de acceso|que (?:sube|da acceso|lleva)|para el acceso)'
      r'(?:\s+(?:unos\s+)?\d+(?:\.\d+)?\s*(?:m|metros|cm)?)?'
      r'\s+(?:a|al|a la|hasta el|hasta la)?\s*(?:el |la )?(altillo|entreplanta|plataforma|pasarela|nave|cubierta|azotea|'
      r'terraza|piso|planta|tejado|deposito|altilllo)',
    ).firstMatch(w);
    if (acc != null) {
      var target = acc[1]!;
      if (target == 'entreplanta' || target == 'plataforma') target = 'altillo';
      if (target != kind) rel(Relation(kind, 'acceso', target));
    } else if (kind == 'escalera' && RegExp(r'(?:escalera|escala de gato) de acceso').hasMatch(w) && mainKind != kind) {
      rel(Relation(kind, 'acceso', mainKind ?? 'altillo'));
    }
  }
  if (pieces.isEmpty) return Composition.empty;
  // las piezas sin soporte cuelgan de la pieza que las lleva («escalera en L
  // con barandilla y rellano»: barandilla y meseta son de la escalera)
  final list = [for (final k in order) pieces[k]!];
  DescPiece? host;
  for (final p in list) {
    if (p.main || _hosts.contains(p.kind)) {
      host ??= p;
      if (p.main) host = p;
    }
  }
  for (final p in list) {
    if (p.main || host == null || p.kind == host.kind) continue;
    final rs = relations.where((r) => r.piece == p.kind);
    if (rs.any((r) => r.kind == 'sobre' || r.kind == 'acceso')) continue;
    if (p.type == null || p.type == StructureType.barandilla) rel(Relation(p.kind, 'parte de', host.kind));
  }
  // si nada es principal (la tipología no aparece con su palabra), la primera
  if (!list.any((p) => p.main)) list[0] = list[0].copyWith(main: true);
  list.sort((a, b) => (b.main ? 1 : 0) - (a.main ? 1 : 0));
  return Composition(list, relations);
}

/// Petición para calcular aparte una pieza que es otra estructura («altillo
/// a 3 m con escalera de acceso» -> «escalera para subir 3 m al altillo»).
String piecePrompt(Composition c, DescPiece p, StructureSpec main) {
  final rs = c.of(p.kind);
  String f(double v) => v.toStringAsFixed(v % 1 == 0 ? 0 : 2).replaceAll('.', ',');
  final withRail =
      c.pieces.any((x) => x.kind == 'barandilla' && c.of('barandilla').any((r) => r.target == p.kind)) ||
      c.of('meseta').any((r) => r.target == p.kind);
  final b = StringBuffer(p.name);
  final acc = rs.where((r) => r.kind == 'acceso').firstOrNull;
  if (p.type == StructureType.escalera) {
    final h = acc != null && acc.target == c.main?.kind && main.height > 0 ? main.height : null;
    if (h != null) {
      b.write(' para subir ${f(h)} m ${_al(acc!.target)}${acc.target}');
    } else if (acc != null) {
      b.write(' ${acc.text}');
    }
    if (p.measure.isNotEmpty) b.write(' ${p.measure}');
  } else {
    if (p.measure.isNotEmpty) b.write(' ${p.measure}');
    for (final r in rs) {
      b.write(' ${r.text}');
    }
  }
  if (withRail) b.write(' con barandilla');
  return b.toString();
}
