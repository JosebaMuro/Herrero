// Flujo de lectura de la descripción, paso a paso, como lo haría un técnico
// (o un asistente grande) que lee la petición de un cliente:
//   1. descomponer en piezas y relaciones,
//   2. decidir la tipología por la finalidad, no por una palabra suelta,
//   3. extraer cada dato con su unidad y marcar si es literal, deducido o supuesto,
//   4. resolver ambigüedades y contradicciones (medidas incoherentes, unidades
//      que faltan, autocorrecciones, dictado y regionalismos),
//   5. contrastar con las reglas del oficio y la norma,
//   6. preguntar solo lo que cambia el diseño,
//   7. verificar la ficha contra el texto.
// Todo es determinista (sin modelos). El LLM, local o por endpoint, recibe el
// mismo flujo como plantilla y su ficha pasa por la misma verificación.
import 'dart:math' as math;

import 'comprehension_aids.dart';
import 'composition.dart';
import 'model.dart';
import 'parser.dart' show normalize;
import 'vocabulary.dart' show canonicalize;

/// Los siete pasos del flujo de lectura.
enum FlowStep { piezas, tipologia, datos, dudas, oficio, preguntas, verificacion }

extension FlowStepLabel on FlowStep {
  String get label => switch (this) {
    FlowStep.piezas => '1. Piezas y relaciones',
    FlowStep.tipologia => '2. Tipología por su finalidad',
    FlowStep.datos => '3. Datos con su unidad y su origen',
    FlowStep.dudas => '4. Ambigüedades y contradicciones',
    FlowStep.oficio => '5. Reglas del oficio y norma',
    FlowStep.preguntas => '6. Dudas que cambian el diseño',
    FlowStep.verificacion => '7. Comprobación contra tu texto',
  };
}

/// Gravedad de lo que encuentra un paso.
enum FlowLevel { ok, info, doubt, conflict }

/// Lo que ha encontrado un paso del flujo.
class FlowNote {
  final FlowStep step;
  final FlowLevel level;
  final String text;
  const FlowNote(this.step, this.level, this.text);

  @override
  String toString() => '${step.label}: $text';
}

/// Ambigüedad o contradicción del texto. [resolved] es el valor que se toma
/// (deducido) cuando se puede resolver solo; [options] son las respuestas
/// posibles cuando hay que preguntar.
class Ambiguity {
  final String kind; // contradiccion, autocorreccion, unidad
  final String? field; // length, width, height
  final String text;
  final List<(String, Object)> options;
  final double? resolved;
  const Ambiguity(this.kind, this.field, this.text, {this.options = const [], this.resolved});

  /// Hay que preguntar: cambia el diseño y no se puede resolver con seguridad.
  bool get ask => options.length > 1;

  String get id => field == null ? kind : '$kind:$field';

  @override
  String toString() => '$id · $text';
}

/// Resultado del flujo de lectura: notas por paso, ambigüedades y cifras que
/// no se han sabido interpretar.
class ReadingFlow {
  final List<FlowNote> notes;
  final List<Ambiguity> ambiguities;
  final List<String> unused;
  const ReadingFlow(this.notes, {this.ambiguities = const [], this.unused = const []});
  static const empty = ReadingFlow([]);

  List<FlowNote> of(FlowStep s) => [
    for (final n in notes)
      if (n.step == s) n,
  ];

  /// Hay algo que el usuario debería revisar (dudas o contradicciones).
  bool get hasDoubts => notes.any((n) => n.level == FlowLevel.doubt || n.level == FlowLevel.conflict);

  /// Texto por pasos (para la TUI, el registro y los tests).
  List<String> get lines => [
    for (final s in FlowStep.values)
      if (of(s).isNotEmpty) '${s.label}: ${of(s).map((n) => n.text).join(' ')}',
  ];
}

String _f(double v) => v.toStringAsFixed(v % 1 == 0 ? 0 : (v * 10 % 1 == 0 ? 1 : 2)).replaceAll('.', ',');

const _fieldWord = {'length': 'largo', 'width': 'ancho', 'height': 'alto'};

/// Palabras con las que uno se corrige a sí mismo al escribir o dictar.
final _selfFix = RegExp(
  r'(?<![a-z])(?:perdon|digo|mejor dicho|corrijo|rectifico|en realidad|o sea|mejor|'
  r'aunque (?:la|lo|las|los) quiero|al final|no,)(?![a-z])',
);

/// Rango razonable de cada medida según la tipología (metros).
(double, double)? plausibleRange(StructureType type, String field) {
  switch (field) {
    case 'height':
      return switch (type) {
        StructureType.barandilla => (0.3, 2.5),
        StructureType.valla => (0.3, 4),
        StructureType.cancela => (0.5, 5),
        StructureType.escalera => (0.3, 15),
        StructureType.marquesina => (1.8, 10),
        StructureType.entreplanta => (1.8, 8),
        StructureType.pasarela => (1, 30),
        StructureType.nave => (2, 40),
        StructureType.estanteria => (0.5, 15),
        _ => (0.2, 80),
      };
    case 'width':
      return switch (type) {
        StructureType.escalera => (0.4, 4),
        StructureType.pasarela => (0.4, 8),
        StructureType.barandilla || StructureType.valla || StructureType.cancela => null,
        StructureType.marquesina => (0.8, 60),
        StructureType.nave => (3, 120),
        StructureType.entreplanta => (1, 60),
        _ => (0.1, 200),
      };
    case 'length':
      return switch (type) {
        StructureType.cancela => (0.5, 20),
        _ => (0.2, 500),
      };
  }
  return null;
}

/// Cifras del texto con la unidad que llevan detrás (null si ninguna) y su
/// posición. «2.800» se lee como 2800 (miles) y como 2,8.
List<(Set<double>, String?, int)> numberTokens(String t) {
  final out = <(Set<double>, String?, int)>[];
  for (final m in RegExp(
    r'(?<![a-z0-9.,])(\d+(?:[.,]\d+)*)\s*(mm|cm|m|mts?|metros?|milimetros|centimetros)?(?![a-z0-9])',
  ).allMatches(t)) {
    final s = m[1]!;
    final vals = <double>{};
    final dec = double.tryParse(s.replaceAll(',', '.'));
    if (dec != null) vals.add(dec);
    if (RegExp(r'^\d{1,3}(?:\.\d{3})+$').hasMatch(s)) vals.add(double.parse(s.replaceAll('.', '')));
    final u = switch (m[2]) {
      null => null,
      'mm' || 'milimetros' => 'mm',
      'cm' || 'centimetros' => 'cm',
      _ => 'm',
    };
    out.add((vals, u, m.start));
  }
  return out;
}

bool _near(double a, double b) => (a - b).abs() < 1e-6;

/// Ambigüedades y contradicciones de las medidas: el mismo dato con dos
/// valores, autocorrecciones («3 m, perdón, 2,5») y unidades que no cuadran
/// con la tipología («barandilla de 90 de alto», «a 2.800 mm»).
/// [values] son las medidas que ha tomado la ficha (campo -> valor), para
/// revisar también las que el intérprete ha leído sin regla de dato.
List<Ambiguity> readAmbiguities(
  String prompt,
  StructureType type,
  List<Fact> facts, {
  Composition comp = Composition.empty,
  Map<String, double> values = const {},
}) {
  final t = normalize(prompt);
  final out = <Ambiguity>[];
  final chosen = <String, double>{};
  // en una pasarela la luz es el largo, no el ancho
  facts = [
    for (final f in facts)
      type == StructureType.pasarela && f.label.startsWith('luz') ? Fact('luz (largo)', 'length', f.value, f.unit, f.quote) : f
  ];
  // 1) el mismo dato con valores distintos
  for (final field in const ['length', 'width', 'height']) {
    final fs = [
      for (final f in facts)
        if (f.field == field &&
            !f.label.startsWith('altura en la parte') &&
            !f.label.startsWith('altura de la cara interior') &&
            !(field == 'height' &&
                f.label.startsWith('altura al alero') &&
                facts.any((o) => o.label.startsWith('altura a cumbrera'))))
          f,
    ];
    final distinct = <double>[];
    for (final f in fs) {
      if (!distinct.any((d) => _near(d, f.value))) distinct.add(f.value);
    }
    if (distinct.length < 2) continue;
    int pos(Fact f) => math.max(0, t.indexOf(f.quote));
    fs.sort((a, b) => pos(a).compareTo(pos(b)));
    final first = fs.first, last = fs.lastWhere((f) => !_near(f.value, first.value));
    final between = t.substring(math.min(pos(first), t.length), math.max(pos(first), math.min(pos(last), t.length)));
    final word = _fieldWord[field]!;
    if (pos(last) > pos(first) && _selfFix.hasMatch(between)) {
      chosen[field] = last.value;
      out.add(
        Ambiguity(
          'autocorreccion',
          field,
          'Te corriges en el ${word == 'alto' ? 'alto' : word}: de ${_f(first.value)} m a ${_f(last.value)} m. Se toma ${_f(last.value)} m.',
          resolved: last.value,
        ),
      );
      continue;
    }
    // en una descripción con varias piezas, cada cifra puede ser de una pieza
    if (comp.pieces.length > 1) continue;
    out.add(
      Ambiguity(
        'contradiccion',
        field,
        'Tu texto da dos valores de $word: ${distinct.map((v) => '${_f(v)} m').join(' y ')}. ¿Cuál es?',
        options: [for (final v in distinct) ('${_f(v)} m', v)],
      ),
    );
  }
  // 2) unidades: medidas fuera de lo razonable para la tipología
  final tokens = numberTokens(t);
  final checked = <String>{};
  void unit(String field, double v) {
    if (v <= 0 || !checked.add('$field:$v')) return;
    if (out.any((a) => a.field == field && a.kind == 'contradiccion')) return;
    final r = plausibleRange(type, field);
    if (r == null || (v >= r.$1 && v <= r.$2)) return;
    bool inR(double x) => x >= r.$1 && x <= r.$2;
    final tok = tokens.where((k) => k.$1.any((x) => _near(x, v))).firstOrNull;
    final u = tok?.$2;
    final word = _fieldWord[field]!;
    double? cand;
    if (u == 'mm' && inR(v / 1000)) {
      cand = v / 1000;
    } else if (u == 'cm' && inR(v / 100)) {
      cand = v / 100;
    } else {
      for (final d in const [10.0, 100.0, 1000.0]) {
        if (inR(v / d)) {
          cand = v / d;
          break;
        }
      }
    }
    if (cand == null) return;
    if (u == 'mm' || u == 'cm') {
      out.add(
        Ambiguity('unidad', field, 'El $word de tu texto está en $u: ${_f(v)} $u = ${_f(cand)} m.', resolved: cand),
      );
    } else if (u == null) {
      out.add(
        Ambiguity(
          'unidad',
          field,
          '«${_f(v)}» de $word sin unidad no es razonable en metros para ${type.label.toLowerCase()}: '
              'se toma ${_f(cand)} m. ¿Es así?',
          options: [('${_f(cand)} m', cand), ('${_f(v)} m', v)],
          resolved: cand,
        ),
      );
    } else {
      out.add(
        Ambiguity(
          'unidad',
          field,
          '${_f(v)} m de $word es muy poco habitual en ${type.label.toLowerCase()}: ¿no serán ${_f(cand)} m?',
          options: [('${_f(cand)} m', cand), ('${_f(v)} m', v)],
        ),
      );
    }
  }

  for (final f in facts) {
    final field = f.field;
    if (field == null || !_fieldWord.containsKey(field)) continue;
    if (f.label.startsWith('altura de la cara interior')) continue;
    if (chosen.containsKey(field) && !_near(chosen[field]!, f.value)) continue;
    unit(field, f.value);
  }
  values.forEach((field, v) {
    if (!_fieldWord.containsKey(field) || chosen.containsKey(field)) return;
    if (out.any((a) => a.field == field)) return;
    // solo lo que está escrito en el texto
    if (!tokens.any((k) => k.$1.any((x) => _near(x, v)))) return;
    unit(field, v);
  });
  return out;
}

/// Palabras que dicen qué es una cifra que no es una medida de la estructura.
final _countAfter = RegExp(r'^\s*(?:x|por|coches?|plazas?|vehiculos?|motos?|niveles|alturas|baldas|estantes|pisos|plantas|'
    r'tramos|peldanos|escalones|listones|barrotes|barras|hojas|pilares|porticos|cerchas|vanos|personas|aguas|'
    r'palets?|pales|kg|kilos|t|tn|toneladas?|kn|mm|cm|%|grados|º|o|ª|a|ral|anos|dias|horas|unidades|uds|piezas|filas|'
    r'modulos|puertas|ventanas|caras|lados|apoyos|patas|postes|montantes|tubos|lamas|paneles|placas|pernos|tornillos|'
    r'agujeros|soldaduras|travesanos|correas|mil|euros|€|kw|kwp|w|v|m2|m²|m3|mts2|litros?|l|pulgadas?|"|/)(?![a-z])');
final _profileBefore = RegExp(r'(?<![a-z])(?:ipe|ipn|ipb|ipbl|ipbv|hea|heaa|heb|hem|upn|upe|uap|shs|rhs|chs|tubo|perfil|'
    r'cuadradillo|llanta|pletina|angular|redondo|chapa|panel|ral|s|st|aisi|inoxidable|aluminio|planta|piso|numero|n|nº|calle|'
    r'tr|art|cte|en|une|iso|clase|grado|serie|diametro|o|ø|seccion|espesor|calibre|minimo|maximo|hasta|cada|c|z|omega|'
    r'te|a|aa|tramos de|modulos de|panos de|hojas de|/)(?:\s+[a-z]+){0,2}\s*(?:de\s+)?$');

/// Cifras del texto que la lectura no ha sabido situar (ni medida, ni
/// cantidad, ni perfil, ni dato leído). Solo informa: no cambia la ficha.
List<String> unusedNumbers(String prompt, StructureSpec s, List<Fact> facts, Composition comp) {
  final t = canonicalize(normalize(prompt));
  final known = <double>{
    s.length,
    s.width,
    s.height,
    s.levels.toDouble(),
    s.liveLoad * 100,
    s.liveLoad,
    for (final f in facts) f.value,
    s.site.slopePct,
    s.site.drop,
  };
  final quotes = [for (final f in facts) f.quote, for (final p in comp.pieces) p.measure];
  final out = <String>[];
  for (final (vals, unit, at) in numberTokens(t)) {
    if (vals.any((v) => known.any((k) => _near(k, v) || _near(k, v / 100) || _near(k, v / 1000)))) continue;
    final end = t.indexOf(RegExp(r'[^0-9.,]'), at);
    final after = end < 0 ? '' : t.substring(end);
    final before = t.substring(math.max(0, at - 32), at);
    if (unit == 'mm' || unit == 'cm') continue; // secciones, espesores, cotas de detalle
    if (_countAfter.hasMatch(after) || _profileBefore.hasMatch(before)) continue;
    if (RegExp(r'(?:x|/)\s*$').hasMatch(before)) continue; // «100x100x5», «1 1/2»
    final raw = t.substring(at, end < 0 ? t.length : end);
    if (quotes.any((q) => q.contains(raw))) continue;
    if (vals.any((v) => v >= 1900 && v <= 2100)) continue; // años
    out.add(raw.replaceAll('.', ','));
  }
  return out;
}

// ---------------------------------------------------------------------------
// Plantillas para el LLM (local y endpoint)
// ---------------------------------------------------------------------------

/// Los pasos del flujo tal como se le dan al LLM.
const llmWorkflowSteps = <String>[
  'Piezas: separa la estructura principal de sus partes y de lo que se apoya en ella (peto, muro, barandilla de una escalera).',
  'Tipología: la decide la finalidad (para qué es), no una palabra suelta. Ya viene decidida en la ficha: no la cambies.',
  'Datos: cada número con su unidad y su sentido (luz = ancho_m, fondo = largo_m, alero = alto_m, carga en kg/m²). '
      'Una sección de perfil («tubo 40x40», «llanta 30x5») no es una medida de la estructura.',
  'Ambigüedades: si el texto da dos valores del mismo dato sin corregirse, deja el dato fuera y anótalo en dudas; si se '
      'corrige («perdón», «mejor»), vale el último. Un número sin unidad se lee como lo razonable en el oficio '
      '(«barandilla de 90 de alto» son 0,90 m). Corrige errores de dictado y entiende los regionalismos.',
  'Oficio y norma: contrasta con lo habitual (barandilla ≥ 0,90 m, coche ≥ 2,2 m de altura libre y 2,5 m por plaza, '
      'peldaño de 28 cm de huella y 17 cm de tabica) sin cambiar lo que dice el texto.',
  'Dudas: anota solo las que cambian el diseño o el cálculo; lo que no dice el texto se deja fuera, no se inventa.',
  'Verificación: cada valor de la ficha tiene que aparecer en el texto o deducirse de él sin dudas; si no, quítalo.',
];

/// Pasos numerados en una línea cada uno.
String llmWorkflowText() =>
    [for (var i = 0; i < llmWorkflowSteps.length; i++) '${i + 1}. ${llmWorkflowSteps[i]}'].join('\n');

/// Lectura previa que hace la app con el mismo flujo (pasos 1 a 4), para que el
/// LLM no tenga que adivinar lo que ya está resuelto.
String readingForLlm(List<Ambiguity> amb, List<String> unused, List<(String, String)> vocab) {
  final b = <String>[];
  for (final a in amb) {
    b.add(
      '- ${a.kind == 'contradiccion'
          ? 'Contradicción'
          : a.kind == 'autocorreccion'
          ? 'Autocorrección'
          : 'Unidad'}: ${a.text}',
    );
  }
  if (vocab.isNotEmpty) b.add('- Se entiende: ${vocab.map((v) => '«${v.$1}» = ${v.$2}').join(', ')}');
  if (unused.isNotEmpty) b.add('- Cifras sin sentido claro (no las uses como medidas): ${unused.join(', ')}');
  return b.isEmpty ? '' : '\nLectura previa de la app:\n${b.join('\n')}';
}

/// Ejemplos resueltos con el razonamiento por pasos, para modelos grandes:
/// (petición, razonamiento, ficha).
const llmWorkedExamples = <(String, String, String)>[
  (
    'barandilla para la terraza de 6 m, 90 de alto, perdón, de 1 m, galvanizada, en Bilbao',
    '1) Una pieza: barandilla. 2) Para que nadie se caiga de la terraza: barandilla. 3) 6 m es el largo; «90 de alto» sin '
        'unidad serían 0,90 m, pero se corrige. 4) Autocorrección: vale el último, alto 1 m. 5) CTE DB-SUA: ≥ 0,90 m, cumple. '
        '6) Sin dudas que cambien el diseño. 7) largo 6, alto 1, galvanizado y Bilbao están en el texto.',
    '{"tipo": "barandilla", "largo_m": 6, "alto_m": 1, "acabado": "galvanizado", "ubicacion": "Bilbao", "dudas": [], '
        '"origen": {"largo_m": "literal", "alto_m": "literal", "acabado": "literal", "ubicacion": "literal"}}',
  ),
  (
    'nave de 20 de luz y 40 de fondo, 6 m al alero, panel sándwich, y el alero a 7 m para que entre el camión',
    '1) Una pieza: nave. 2) Para guardar un camión bajo cubierta: nave. 3) luz 20 = ancho, fondo 40 = largo, alero 6 m y '
        'luego 7 m. 4) Contradicción en el alero sin corrección: no se pone alto_m, va a dudas. 5) Luz menor que el fondo, '
        'normal. 6) Duda que cambia los pilares: alero 6 o 7 m. 7) ancho 20, largo 40 y panel sándwich están en el texto.',
    '{"tipo": "nave", "largo_m": 40, "ancho_m": 20, "cubierta": "panel sándwich", '
        '"dudas": ["El alero aparece a 6 m y a 7 m: ¿cuál es?"], '
        '"origen": {"largo_m": "literal", "ancho_m": "literal", "cubierta": "literal"}}',
  ),
];
