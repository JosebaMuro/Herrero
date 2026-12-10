import 'dart:convert';
import 'dart:math' as math;

import 'composition.dart';
import 'comprehension_aids.dart';
import 'domain_embedding.dart';
import 'knowledge.dart';
import 'material_catalog.dart';
import 'model.dart';
import 'parser.dart';
import 'reading_flow.dart';
import 'reasoning.dart';
import 'spanish.dart';
import 'validation.dart';
import 'vocabulary.dart';

/// De dónde sale cada dato de la ficha de interpretación.
enum DataSource { text, deduced, ai, assumed, user }

extension DataSourceLabel on DataSource {
  String get label => switch (this) {
        DataSource.text => 'de tu texto',
        DataSource.deduced => 'deducido',
        DataSource.ai => 'leído por la IA',
        DataSource.assumed => 'valor habitual',
        DataSource.user => 'cambiado por ti',
      };
}

/// Resultado de la comprensión: especificación lista para calcular, con el
/// origen de cada dato y las explicaciones para el usuario.
class Understanding {
  final String prompt;
  final StructureType type;
  final DataSource typeSource;
  final List<(StructureType, double)> ranking; // similitud semántica (embeddings)
  final Map<String, dynamic>? llm; // ficha que devolvió el LLM
  final StructureSpec spec;
  final Map<String, DataSource> sources;
  final List<String> notes; // explicaciones (tipología, deducciones, avisos)
  final String enriched; // texto que se ha calculado (petición + datos añadidos)
  final List<Fact> facts; // cifras con su sentido leídas por reglas
  final List<String> warnings; // datos que no cuadran entre sí
  final List<Question> questions; // datos clave que faltan
  final Composition composition; // piezas y relaciones de una descripción compuesta
  final List<SpecCheck> checks; // norma y geometría que no cuadran
  final String? learnedFrom; // corrección parecida que se ha aplicado
  final ReadingFlow flow; // lectura paso a paso: piezas, tipología, datos, dudas, oficio, preguntas, verificación
  Understanding(this.prompt, this.type, this.typeSource, this.ranking, this.llm, this.spec, this.sources, this.notes,
      this.enriched,
      {this.facts = const [],
      this.warnings = const [],
      this.questions = const [],
      this.composition = Composition.empty,
      this.checks = const [],
      this.learnedFrom,
      this.flow = ReadingFlow.empty});

  /// Hay algo que no cumple la norma o medidas que no pueden ser.
  bool get blocked => checks.any((c) => c.blocking);
}

/// Instrucciones del LLM. La tipología ya viene decidida en la respuesta.
String llmSystem() => 'Eres el asistente de una oficina técnica de estructuras metálicas. Lee la petición del '
    'cliente y completa la ficha JSON con lo que diga el texto. Omite lo que no diga.\n'
    'Campos: largo_m, ancho_m, alto_m (metros); cubierta (panel sándwich, chapa grecada, chapa ondulada, policarbonato, '
    'teja, vidrio, tramex, chapa lagrimada o sin cubierta); acero (S235JR, S275JR, S355JR, corten, inoxidable o aluminio); acabado '
    '(galvanizado, pintado o lacado); ubicacion (ciudad o provincia); uso (para qué es); carga_kg_m2; niveles; '
    'terreno (solo si el texto habla del sitio: pendiente o desnivel del terreno, bancales, sobre qué apoya o a qué se '
    'ancla y obstáculos; p. ej. "terreno con pendiente del 8 %", "anclada al canto del forjado", "sobre murete de 50 cm").';

/// Ejemplos (petición, ficha) de serie que se dan al LLM antes de la petición
/// real cuando no se eligen por parecido.
final llmExamples = llmExamplePool.take(2).toList();

/// Mensaje del usuario: la petición, los datos que ya han leído las reglas
/// (extracción en dos pasos) y el glosario de los términos que usa.
String llmUser(String prompt) =>
    'Petición: ${prompt.trim()}${factsForLlm(readFacts(prompt))}${decompose(prompt).forLlm}${preReading(prompt)}'
    '${glossaryForLlm(prompt)}${materialsForLlm(prompt, max: 3)}${knowledgeForLlm(prompt, type: ruleType(prompt).$1)}';

/// Tipología de una frase de un libro si se reconoce con seguridad (la nombra
/// o dice su finalidad) y trae al menos dos medidas: así se aprende de las
/// descripciones de estructuras que traen los libros.
StructureType? describeType(String sentence) {
  final text = spellNumbers(sentence);
  final (t, w) = ruleType(text);
  if (t == null || w <= 1) return null;
  return mentionedLengths(text).length >= 2 ? t : null;
}

/// Pasos 1 a 4 del flujo de lectura hechos por la app (contradicciones,
/// autocorrecciones, unidades, regionalismos y cifras sin sentido claro).
String preReading(String prompt) {
  final text = spellNumbers(prompt);
  final type = ruleType(text).$1 ?? detectType(canonicalize(text), <String>[]);
  final facts = readFacts(text);
  final comp = decompose(text, main: type);
  final orig = parsePrompt(text, type: type);
  final said = mentionedLengths(text);
  final amb = readAmbiguities(text, type, facts, comp: comp, values: {
    for (final (f, v) in [('length', orig.length), ('width', orig.width), ('height', orig.height)])
      if (_isMentioned(said, v)) f: v,
  });
  return readingForLlm(amb, unusedNumbers(text, orig, facts, comp), vocabularyHits(normalize(text), max: 4));
}

/// Instrucciones y ejemplos resueltos (sin razonamiento).
String llmPrefix([List<(String, String)>? examples]) {
  final b = StringBuffer('<|im_start|>system\n${llmSystem()}<|im_end|>\n');
  for (final (q, a) in examples ?? llmExamples) {
    b.write('<|im_start|>user\n${llmUser(q)}<|im_end|>\n<|im_start|>assistant\n<think>\n\n</think>\n\n$a<|im_end|>\n');
  }
  return b.toString();
}

/// Conversación completa en el formato de chat de Qwen3, sin modo de
/// pensamiento y con la respuesta ya empezada con la tipología decidida.
String llmChat(String prompt, StructureType type, [List<(String, String)>? examples]) =>
    '${llmPrefix(examples ?? pickExamples(prompt, type))}<|im_start|>user\n${llmUser(prompt)}<|im_end|>\n'
    '<|im_start|>assistant\n<think>\n\n</think>\n\n${llmSeed(type)}';

/// Conversación para un LLM que razona (Qwen3-4B-Thinking): piensa en
/// castellano antes de rellenar la ficha. Termina en `<think>\n` y
/// [llmThinkStart]; al acabar de pensar se fuerza `</think>` y [llmSeed].
String llmThinkChat(String prompt, StructureType type, [List<(String, String)>? examples]) {
  final b = StringBuffer('<|im_start|>system\n${llmSystem()}\n$llmThinkHint<|im_end|>\n');
  for (final (q, a) in examples ?? pickExamples(prompt, type)) {
    b.write('<|im_start|>user\n${llmUser(q)}<|im_end|>\n<|im_start|>assistant\n$a<|im_end|>\n');
  }
  b.write('<|im_start|>user\n${llmUser(prompt)}<|im_end|>\n<|im_start|>assistant\n<think>\n$llmThinkStart');
  return b.toString();
}

/// Qué tiene que razonar el modelo antes de responder.
const llmThinkHint = 'Antes de responder, razona en castellano y en pocas líneas, paso a paso: 1) piezas, '
    '2) para qué es, 3) qué medida es cada número y su unidad, 4) contradicciones o autocorrecciones (vale lo último), '
    '5) reglas del oficio, 6) qué falta (no lo inventes), 7) que cada valor esté en el texto. En naves y pórticos la luz '
    'es el ancho_m y el fondo o la longitud es el largo_m; alto_m es la altura libre o al alero. Luego escribe solo la '
    'ficha JSON.';

/// Instrucciones para modelos grandes (Claude Fable u Opus, GPT, Gemini… por el
/// endpoint): el flujo de lectura completo, con dudas y origen de cada dato.
String llmSystemLarge() => '${llmSystem()}\n'
    'Lee la petición como un técnico de oficina técnica, siguiendo estos pasos:\n${llmWorkflowText()}\n'
    'Razona los pasos dentro de <think>…</think>, en pocas líneas, y después escribe solo la ficha JSON en una línea. '
    'Añade "dudas" (lista de frases, solo las que cambian el diseño; vacía si no hay) y "origen" (para cada campo: '
    '"literal" si está escrito, "deducido" si sale del texto sin dudas). No pongas campos supuestos.';

/// Comienzo forzado del razonamiento: así piensa en castellano y dato a dato.
const llmThinkStart = 'Razono en castellano, dato a dato:\n-';

/// Inicio forzado de la respuesta: la tipología ya está decidida.
String llmSeed(StructureType type) => '{"tipo": "${type.name}", "';

/// Extrae la ficha JSON de la respuesta del LLM (tolerante: cierra llaves y
/// comillas que falten, acepta comas decimales). [seed] es el inicio forzado.
Map<String, dynamic>? parseLlmJson(String text, [String seed = '']) {
  var s = (seed + text).trim();
  final start = s.indexOf('{');
  if (start < 0) return null;
  s = s.substring(start);
  var depth = 0, end = -1;
  var inStr = false;
  for (var i = 0; i < s.length; i++) {
    final c = s[i];
    if (c == '"' && (i == 0 || s[i - 1] != '\\')) inStr = !inStr;
    if (inStr) continue;
    if (c == '{') depth++;
    if (c == '}') {
      depth--;
      if (depth == 0) {
        end = i;
        break;
      }
    }
  }
  if (end >= 0) {
    s = s.substring(0, end + 1);
  } else {
    if (inStr) s += '"';
    s = s.replaceAll(RegExp(r',\s*"[^"]*"?\s*:?\s*$'), '');
    s += '}' * math.max(1, depth);
  }
  s = s.replaceAllMapped(RegExp(r'(\d),(\d)'), (m) => '${m[1]}.${m[2]}');
  try {
    final j = jsonDecode(s);
    return j is Map<String, dynamic> ? j : null;
  } catch (_) {
    return null;
  }
}

double? _num(Object? v) {
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v.replaceAll(',', '.').replaceAll(RegExp(r'[^\d.]'), ''));
  return null;
}

String _f(double v) => v.toStringAsFixed(v % 1 == 0 ? 0 : 2).replaceAll('.', ',');

/// Valores en metros de las medidas que aparecen escritas en el texto.
Set<double> mentionedLengths(String prompt) {
  final t = normalize(prompt);
  final out = <double>{};
  for (final m in RegExp(r'(\d+(?:[.,]\d+)?)\s*(mm|cm|m(?:etros?|ts?)?)?(?![\d])').allMatches(t)) {
    final v = double.tryParse(m[1]!.replaceAll(',', '.'));
    if (v == null) continue;
    final u = m[2] ?? '';
    out.add(v);
    if (u == 'mm') out.add(v / 1000);
    if (u == 'cm') out.add(v / 100);
  }
  // números escritos con letra
  const words = {
    'uno': 1, 'dos': 2, 'tres': 3, 'cuatro': 4, 'cinco': 5, 'seis': 6, 'siete': 7, 'ocho': 8, 'nueve': 9,
    'diez': 10, 'once': 11, 'doce': 12, 'quince': 15, 'veinte': 20, 'treinta': 30, 'cuarenta': 40, 'cincuenta': 50,
  };
  for (final e in words.entries) {
    if (RegExp('(?<![a-z])${e.key}(?![a-z])').hasMatch(t)) out.add(e.value.toDouble());
  }
  return out;
}

bool _isMentioned(Set<double> m, double v) => m.any((x) => (x - v).abs() < 1e-6);

/// Para qué es: el verbo y su complemento dicen la tipología aunque el texto
/// nombre otra cosa («para subir al altillo» es una escalera, no un altillo).
const _purposes = <(String, StructureType)>[
  (r'(?:subir|bajar|acceder|llegar)\s+(?:a|al|a la|hasta|desde)(?![a-z])', StructureType.escalera),
  (r'(?:cruzar|atravesar|pasar)\s+(?:por\s+)?(?:encima|sobre|por arriba)|unir .{0,40}por arriba|de una nave a otra',
      StructureType.pasarela),
  (r'que no se caiga|no se caigan|evitar caidas|proteger (?:el|los) (?:borde|hueco)', StructureType.barandilla),
  (r'cerrar (?:la|el|mi|una|un) (?:finca|parcela|terreno|solar|patio|jardin|perimetro|huerta)|'
      r'(?:separar|delimitar) .{0,30}(?:finca|parcela|terreno|solar|jardin|huerta|vecino)|vallar', StructureType.valla),
  (r'(?:que|para que) se abra|(?:abrir|abra) .{0,25}para que (?:entre|entren|pasen|salgan)', StructureType.cancela),
  (r'(?:para|donde)\s+aparcar|dar sombra|'
      r'(?:proteger|cubrir|resguardar) (?:el|los|la|las|mi|mis) (?:coches?|vehiculos?|motos?|furgonetas?|caravanas?|autocaravanas?)',
      StructureType.marquesina),
  (r'(?:colgar|izar)\s|(?:elevar|levantar) (?:el |la |los |las )?(?:motor|motores|carga|cargas|pieza|piezas|peso)',
      StructureType.portico),
];

/// Tipología que dice la finalidad del texto («para subir al altillo»), o null.
StructureType? purposeType(String prompt) {
  final t = canonicalize(normalize(prompt));
  for (final (re, ty) in _purposes) {
    if (RegExp(re).hasMatch(t)) return ty;
  }
  return null;
}

/// Tipología reconocida por palabras clave y por la finalidad, con el peso
/// de la palabra (0 si no hay).
(StructureType?, int) ruleType(String prompt) {
  final t = canonicalize(normalize(prompt));
  final (best, weight, at) = keywordType(t);
  for (final (re, ty) in _purposes) {
    final m = RegExp(re).firstMatch(t);
    // la finalidad manda si lo nombrado va detrás (es su complemento) o no hay nada
    if (m != null && (best == null || at > m.start)) return (ty, 10);
  }
  return (best, weight);
}

/// Frase con la que el intérprete entiende cada dato de la ficha.
String fieldPhrase(String field, Object value) {
  String m(Object v) => v is num ? _f(v.toDouble()) : '$v';
  return switch (field) {
    'length' => 'largo ${m(value)} m',
    'width' => 'ancho ${m(value)} m',
    'height' => 'altura ${m(value)} m',
    'roofing' => 'cubierta de $value',
    'cladding' => 'cerramiento de $value',
    'grade' => 'acero $value',
    'finish' => '$value',
    'city' => 'en $value',
    'use' => 'uso $value',
    'liveLoad' => 'sobrecarga ${m(value)} kg/m2',
    'levels' => '${m(value)} niveles',
    'variant' => 'variante $value',
    'site' => '$value',
    _ => '$value',
  };
}

/// ¿Aparece en el texto alguna palabra significativa (4+ letras) del valor?
bool _backedByText(String text, String value) {
  final words = normalize(value).split(RegExp(r'[^a-z0-9]+')).where((w) => w.length >= 4);
  return words.any((w) => RegExp('(?<![a-z])${RegExp.escape(w.length > 5 ? w.substring(0, w.length - 1) : w)}').hasMatch(text));
}

/// Junta el intérprete por reglas, la similitud semántica (embeddings), el
/// razonamiento de oficio y la ficha del LLM. Manda lo escrito en el texto;
/// lo que falta se deduce por oficio, luego se toma de la IA si el texto lo
/// respalda y, si no, queda el valor habitual de la tipología.
/// [overrides] son los cambios que hace el usuario en la ficha (campo -> valor).
/// [learned] son sus correcciones guardadas: si una se parece mucho a esta
/// petición, se toma la tipología y la forma que eligió entonces.
Understanding understand(String prompt,
    {List<(StructureType, double)> ranking = const [],
    Map<String, dynamic>? llm,
    StructureType? forceType,
    Map<String, Object> overrides = const {},
    List<(String, String)> learned = const []}) {
  final notes = <String>[];
  final text = spellNumbers(prompt);
  final fixes = spanishNote(normalize(prompt));
  if (fixes != null) notes.add(fixes);
  final (rType, rWeight) = ruleType(text);
  // sin modelo de embeddings, el embedding del oficio da el parecido de significado
  if (ranking.isEmpty) ranking = domainRank(prompt);
  final eType = ranking.isEmpty ? null : ranking.first.$1;
  final eMargin = ranking.length > 1 ? ranking[0].$2 - ranking[1].$2 : 1.0;

  StructureType type;
  DataSource typeSource;
  // un término aprendido de tus libros que es el núcleo de la frase (va antes
  // que la palabra clave y no hay finalidad que diga otra cosa) decide
  final learnedTerm = KnowledgeBase.active.typeFromTerms(text);
  final bookHead = learnedTerm != null && purposeType(text) == null && () {
    final t = canonicalize(normalize(text));
    final at = keywordType(t).$3;
    final m = RegExp('(?<![a-z])${RegExp.escape(normalize(learnedTerm.$1.term))}').firstMatch(t);
    return rType == null || (m != null && m.start < at && keywordType(normalize(learnedTerm.$1.term)).$1 == null);
  }();
  if (forceType != null) {
    type = forceType;
    typeSource = DataSource.user;
  } else if (bookHead) {
    type = learnedTerm.$2;
    typeSource = DataSource.deduced;
    notes.add('«${learnedTerm.$1.term}» es ${type.label.toLowerCase()} según lo aprendido de «${learnedTerm.$1.source}».');
  } else if (rType != null && (rWeight > 1 || eType == null || eType == rType || eMargin < 0.01)) {
    type = rType;
    typeSource = DataSource.text;
    if (eType != null && eType != rType) {
      notes.add('Por el significado también podría ser «${eType.label}»; se toma «${rType.label}» porque lo dice tu texto.');
    }
  } else if (eType != null && (rType != null || eMargin > 0.004)) {
    type = eType;
    typeSource = DataSource.ai;
    notes.add(rType == null
        ? 'Tipología reconocida por el significado de tu petición: «${type.label}».'
        : 'Tu texto usa una palabra genérica; por el significado se entiende «${type.label}».');
  } else {
    type = detectType(canonicalize(text), <String>[]);
    typeSource = DataSource.assumed;
    notes.add('No se reconoce la tipología en tu texto: se toma «${type.label}». Cámbiala arriba si no es.');
  }

  // tu forma de hablar: una corrección tuya muy parecida decide la tipología
  // si el texto no la nombra con claridad
  final lm = learned.isEmpty ? null : learnedMatch(prompt, learned);
  String? learnedFrom;
  if (lm != null && forceType == null) {
    final lt = StructureType.values.where((x) => x.name == lm.$2['tipo']).firstOrNull;
    if (lt != null && lt != type && (typeSource != DataSource.text || rWeight <= 1)) {
      type = lt;
      typeSource = DataSource.deduced;
      learnedFrom = lm.$1;
      notes.add('Tipología «${type.label}» como en tu corrección de «${lm.$1}».');
    } else if (lt == type) {
      learnedFrom = lm.$1;
    }
  }

  final orig = parsePrompt(text, type: type);
  final base = parsePrompt('', type: type);
  final said = mentionedLengths(text);
  final src = <String, DataSource>{};
  bool fromText(String field) => switch (field) {
        'length' => _isMentioned(said, orig.length),
        'width' => _isMentioned(said, orig.width),
        'height' => _isMentioned(said, orig.height),
        'roofing' => orig.roofing != base.roofing,
        'cladding' => orig.cladding != base.cladding,
        'grade' => orig.grade != base.grade,
        'finish' => orig.finish != base.finish,
        'city' => orig.snow != base.snow || orig.wind != base.wind,
        'use' => orig.use != base.use,
        'liveLoad' => orig.liveLoad != base.liveLoad,
        'levels' => orig.levels != base.levels && RegExp(r'\d+\s*(niveles|alturas|baldas|estantes|pisos|plantas|tramos)').hasMatch(text),
        'variant' => orig.variant != base.variant,
        'site' => !orig.site.isEmpty,
        _ => false,
      };
  const fields = ['length', 'width', 'height', 'roofing', 'cladding', 'grade', 'finish', 'city', 'use', 'liveLoad', 'levels', 'variant',
    'site'];
  for (final f in fields) {
    if (fromText(f)) src[f] = DataSource.text;
  }

  final extra = <String>[];
  // 0) extracción en dos pasos: cifras con su sentido que el intérprete no ha leído
  final facts = readFacts(text);
  final fromFacts = <String>[];
  // «la parte alta a 3 y la baja a 2,5»: la altura de cálculo es la alta
  final hi = facts.where((f) => f.label.startsWith('altura en la parte alta')).firstOrNull;
  final lo = facts.where((f) => f.label.startsWith('altura en la parte baja')).firstOrNull;
  if (hi != null && lo != null && !overrides.containsKey('height') && (orig.height - lo.value).abs() < 1e-6) {
    extra.add(fieldPhrase('height', hi.value));
    src['height'] = DataSource.text;
    fromFacts.add('${hi.label} ${_f(hi.value)} m');
  }
  // 0b) flujo de lectura (paso 4): contradicciones, autocorrecciones y unidades que no cuadran
  final amb = [
    for (final a in readAmbiguities(text, type, facts, comp: decompose(text, main: type), values: {
      for (final f in const ['length', 'width', 'height'])
        if (fromText(f)) f: switch (f) { 'length' => orig.length, 'width' => orig.width, _ => orig.height },
    }))
      if (a.field == null || !overrides.containsKey(a.field)) a
  ];
  final resolved = <String>{};
  for (final a in amb) {
    final r = a.resolved;
    if (r == null || a.field == null) continue;
    extra.add(fieldPhrase(a.field!, r));
    src[a.field!] = a.kind == 'autocorreccion' ? DataSource.text : DataSource.deduced;
    resolved.add(a.field!);
    notes.add(a.text);
  }
  for (final f in facts) {
    final field = f.field;
    if (field == null || overrides.containsKey(field) || resolved.contains(field)) continue;
    if (src[field] == DataSource.text) {
      // paso 7: el intérprete ha tomado otra cifra para un dato que el texto dice con su nombre
      // («pórticos cada 5 m, 7 m al alero» no es una altura de 5 m)
      final got = switch (field) { 'length' => orig.length, 'width' => orig.width, 'height' => orig.height, _ => null };
      if (got == null || facts.any((o) => o.field == field && _isMentioned({o.value}, got)) ||
          amb.any((a) => a.field == field) || facts.where((o) => o.field == field).length > 1) {
        continue;
      }
      if (!f.label.startsWith('altura al alero') && !f.label.startsWith('luz') && !f.label.startsWith('fondo')) continue;
    }
    if (field == 'height' && facts.any((o) => o.field == 'height' && o.value > f.value)) continue;
    extra.add(field == 'liveLoad' ? 'sobrecarga ${_f(f.value)} kg/m2' : fieldPhrase(field, f.value));
    src[field] = DataSource.text;
    fromFacts.add('${f.label} ${_f(f.value)} ${f.unit}');
  }
  if (fromFacts.isNotEmpty) notes.add('Leído de tu texto: ${fromFacts.join(', ')}.');
  // 0c) paso 7 antes de tiempo: en una valla o barandilla, unos metros sueltos
  // que no son otra medida son su longitud («…para el colegio, 80 metros»)
  if (!src.containsKey('length') && !overrides.containsKey('length') &&
      const [StructureType.valla, StructureType.barandilla].contains(type)) {
    final t = normalize(text);
    for (final raw in unusedNumbers(text, orig, facts, decompose(text, main: type))) {
      final v = double.tryParse(raw.replaceAll(',', '.'));
      if (v == null || v <= 0 || !RegExp('(?<![0-9.,])${RegExp.escape(raw)}\\s*(?:m|metros?)(?![a-z])').hasMatch(t)) continue;
      extra.add(fieldPhrase('length', v));
      src['length'] = DataSource.deduced;
      notes.add('Los ${_f(v)} m sueltos de tu texto se toman como la longitud de la ${type == StructureType.valla ? 'valla' : 'barandilla'}.');
      break;
    }
  }
  // 1) cambios del usuario
  overrides.forEach((f, v) {
    extra.add(fieldPhrase(f, v));
    src[f] = DataSource.user;
  });
  // 1b) forma que elegiste en una corrección parecida
  final lv = lm?.$2['variante'];
  if (learnedFrom != null && lv is String && lv.isNotEmpty && !src.containsKey('variant')) {
    extra.add(fieldPhrase('variant', lv));
    src['variant'] = DataSource.deduced;
    notes.add('Forma «$lv» como en tu corrección parecida.');
  }
  // 2) razonamiento de oficio
  for (final d in tradeDeductions(text, type)) {
    if (src.containsKey(d.field)) continue;
    extra.add(d.phrase);
    src[d.field] = DataSource.deduced;
    notes.add(d.why);
  }
  // 3) ficha del LLM, solo con datos que respalda el texto
  if (llm != null) {
    double? n(String k) => _num(llm[k]);
    String? str(String k) {
      final v = llm[k];
      return v is String && v.trim().isNotEmpty && v.trim().toLowerCase() != 'null' ? v.trim() : null;
    }

    final cand = <String, Object?>{
      for (final e in _llmKeys.entries)
        e.key: const {'length', 'width', 'height', 'liveLoad', 'levels'}.contains(e.key) ? n(e.value) : str(e.value),
    };
    // modelos grandes: el origen de cada dato; lo «supuesto» no entra en la ficha
    final origen = llm['origen'];
    final ignored = <String>[];
    cand.forEach((f, v) {
      if (v == null || src.containsKey(f)) return;
      if (origen is Map && '${origen[_llmKeys[f]] ?? ''}'.toLowerCase().startsWith('supuest')) {
        ignored.add(f);
        return;
      }
      final ok = v is double ? v > 0 && _isMentioned(said, v) : _backedByText(text, v as String);
      if (!ok) {
        ignored.add(f);
        return;
      }
      extra.add(fieldPhrase(f, v));
      src[f] = DataSource.ai;
    });
    final read = src.entries.where((e) => e.value == DataSource.ai).map((e) => _fieldName[e.key]).toList();
    if (read.isNotEmpty) notes.add('La IA ha leído de tu texto: ${read.join(', ')}.');
    if (ignored.isNotEmpty) {
      notes.add('Se descartan datos que la IA proponía sin que estén en tu texto '
          '(${ignored.map((f) => _fieldName[f]).join(', ')}).');
    }
  }
  for (final f in fields) {
    src.putIfAbsent(f, () => DataSource.assumed);
  }
  final enriched = extra.isEmpty ? text : '$text, ${extra.join(', ')}';
  final spec = parsePrompt(enriched, type: type);
  final assumed = {for (final e in src.entries) if (e.value == DataSource.assumed) e.key};
  final comp = decompose(text, main: type);
  if (comp.compound) notes.add('Piezas: ${comp.lines.join(' · ')}.');
  final warnings = [
    ...coherenceWarnings(spec, facts),
    for (final a in amb)
      if (a.kind == 'contradiccion') a.text,
  ];
  // paso 6: primero lo que el texto deja en duda, luego los datos clave que faltan
  final questions = [
    for (final a in amb)
      if (a.ask && a.field != null) Question(a.field!, a.text, a.options),
    ...clarifyingQuestions(type, assumed),
  ].take(3).toList();
  final checks = validateSpec(spec, prompt: text, comp: comp, facts: facts);
  final llmDoubts = [
    if (llm?['dudas'] case final List d)
      for (final x in d)
        if (x is String && x.trim().isNotEmpty) x.trim()
  ];
  final flow = _readingFlow(text, type, typeSource, rType, rWeight, ranking, spec, src, facts, comp, amb, warnings,
      checks, questions, llmDoubts, notes);
  return Understanding(prompt, type, typeSource, ranking, llm, spec, src, notes, enriched,
      facts: facts,
      warnings: warnings,
      questions: questions,
      composition: comp,
      checks: checks,
      learnedFrom: learnedFrom,
      flow: flow);
}

/// Campos de la ficha y su nombre en el JSON del LLM.
const _llmKeys = {
  'length': 'largo_m',
  'width': 'ancho_m',
  'height': 'alto_m',
  'roofing': 'cubierta',
  'cladding': 'cerramiento',
  'grade': 'acero',
  'finish': 'acabado',
  'city': 'ubicacion',
  'use': 'uso',
  'liveLoad': 'carga_kg_m2',
  'levels': 'niveles',
  'site': 'terreno',
};

/// Valor de un campo tal como queda en la ficha, para el paso 3.
String _fieldValue(StructureSpec s, String f) => switch (f) {
      'length' => '${_f(s.length)} m',
      'width' => '${_f(s.width)} m',
      'height' => '${_f(s.height)} m',
      'roofing' => s.roofing,
      'cladding' => s.cladding,
      'grade' => s.grade.name,
      'finish' => s.finish,
      'city' => 'nieve ${_f(s.snow)} kN/m², viento ${_f(s.wind)} kN/m²',
      'use' => s.use,
      'liveLoad' => '${_f(s.liveLoad * 100)} kg/m²',
      'levels' => '${s.levels}',
      'variant' => s.variant,
      'site' => s.site.summary,
      _ => '',
    };

/// Los siete pasos de la lectura con lo que ha encontrado cada uno.
ReadingFlow _readingFlow(
    String text,
    StructureType type,
    DataSource typeSource,
    StructureType? rType,
    int rWeight,
    List<(StructureType, double)> ranking,
    StructureSpec spec,
    Map<String, DataSource> src,
    List<Fact> facts,
    Composition comp,
    List<Ambiguity> amb,
    List<String> warnings,
    List<SpecCheck> checks,
    List<Question> questions,
    List<String> llmDoubts,
    List<String> notes) {
  final out = <FlowNote>[];
  void add(FlowStep s, String t, [FlowLevel l = FlowLevel.info]) => out.add(FlowNote(s, l, t));
  // 1. piezas
  if (comp.compound) {
    add(FlowStep.piezas, comp.lines.join(' · '));
  } else {
    add(FlowStep.piezas, 'Una sola pieza: ${type.label.toLowerCase()}.', FlowLevel.ok);
  }
  // 2. tipología
  final eType = ranking.isEmpty ? null : ranking.first.$1;
  switch (typeSource) {
    case DataSource.user:
      add(FlowStep.tipologia, '«${type.label}», elegida por ti.', FlowLevel.ok);
    case DataSource.text:
      add(
          FlowStep.tipologia,
          purposeType(text) == type
              ? '«${type.label}» por la finalidad que describes (para qué es), no por una palabra suelta.'
              : '«${type.label}» porque la nombras${eType == null || eType == type ? ' y el significado lo confirma' : ''}.',
          FlowLevel.ok);
      if (eType != null && eType != type) {
        add(FlowStep.tipologia, 'Por el significado también podría ser «${eType.label}».', FlowLevel.doubt);
      }
    case DataSource.ai:
      add(FlowStep.tipologia,
          '«${type.label}» por el significado de la petición${rType == null ? ' (no nombras la estructura)' : ''}.');
    case DataSource.deduced:
      add(FlowStep.tipologia, notes.any((n) => n.contains('según lo aprendido'))
          ? '«${type.label}» por un término aprendido de tus libros.'
          : '«${type.label}» como en una corrección tuya parecida.');
    case DataSource.assumed:
      add(FlowStep.tipologia, 'No se reconoce la tipología: se toma «${type.label}». Cámbiala si no es.', FlowLevel.doubt);
  }
  // 3. datos con su unidad y su origen
  final said = <String>[], deduced = <String>[], ai = <String>[], assumed = <String>[];
  for (final e in src.entries) {
    final v = _fieldValue(spec, e.key);
    final name = _fieldName[e.key] ?? e.key;
    switch (e.value) {
      case DataSource.text || DataSource.user:
        if (v.isNotEmpty) said.add('$name $v');
      case DataSource.deduced:
        if (v.isNotEmpty) deduced.add('$name $v');
      case DataSource.ai:
        if (v.isNotEmpty) ai.add('$name $v');
      case DataSource.assumed:
        if (const {'length', 'width', 'height', 'roofing', 'finish', 'liveLoad'}.contains(e.key)) assumed.add(name);
    }
  }
  if (said.isNotEmpty) add(FlowStep.datos, 'Literal: ${said.join(', ')}.', FlowLevel.ok);
  if (deduced.isNotEmpty) add(FlowStep.datos, 'Deducido: ${deduced.join(', ')}.');
  if (ai.isNotEmpty) add(FlowStep.datos, 'Leído por la IA (respaldado por el texto): ${ai.join(', ')}.');
  if (assumed.isNotEmpty) add(FlowStep.datos, 'Supuesto (valor habitual): ${assumed.join(', ')}.');
  final fixes = spanishNote(normalize(text));
  if (fixes != null) add(FlowStep.datos, fixes);
  final learnedTerms = KnowledgeBase.active.termsIn(text);
  if (learnedTerms.isNotEmpty) {
    add(FlowStep.datos,
        'Aprendido de tus libros: ${learnedTerms.take(3).map((t) => '«${t.term}» (${t.source})').join(', ')}.');
  }
  final vocab = vocabularyHits(normalize(text));
  if (vocab.isNotEmpty) add(FlowStep.datos, 'Se entiende ${vocab.map((v) => '«${v.$1}» como ${v.$2}').join(', ')}.');
  // 4. ambigüedades y contradicciones
  for (final a in amb) {
    add(FlowStep.dudas, a.text, a.kind == 'contradiccion' ? FlowLevel.conflict : a.ask ? FlowLevel.doubt : FlowLevel.info);
  }
  for (final w in warnings) {
    if (!amb.any((a) => a.text == w)) add(FlowStep.dudas, w, FlowLevel.doubt);
  }
  if (amb.isEmpty && warnings.isEmpty) add(FlowStep.dudas, 'Los datos no se contradicen.', FlowLevel.ok);
  // 5. oficio y norma
  if (deduced.isNotEmpty) {
    add(FlowStep.oficio, 'Deducciones de oficio aplicadas a lo que no dice el texto.');
  }
  for (final c in checks) {
    add(FlowStep.oficio, '${c.rule}: ${c.text}', c.blocking ? FlowLevel.conflict : FlowLevel.doubt);
  }
  if (checks.isEmpty) add(FlowStep.oficio, 'Cumple las comprobaciones de norma y geometría de la ficha.', FlowLevel.ok);
  // 6. dudas que cambian el diseño
  for (final q in questions) {
    add(FlowStep.preguntas, q.text, FlowLevel.doubt);
  }
  for (final d in llmDoubts) {
    add(FlowStep.preguntas, 'La IA pregunta: $d', FlowLevel.doubt);
  }
  if (questions.isEmpty && llmDoubts.isEmpty) {
    add(FlowStep.preguntas, 'Nada que preguntar: lo que falta no cambia el diseño.', FlowLevel.ok);
  }
  // 7. verificación cruzada con el texto
  final bad = <String>[];
  double val(String f) => switch (f) { 'length' => spec.length, 'width' => spec.width, _ => spec.height };
  for (final f in facts) {
    final field = f.field;
    if (field == null || !const {'length', 'width', 'height'}.contains(field)) continue;
    if (src[field] == DataSource.user || amb.any((a) => a.field == field)) continue;
    if (f.label.startsWith('altura en la parte baja')) continue;
    if (field == 'height' && facts.any((o) => o.field == 'height' && o.value > f.value)) continue;
    if ((val(field) - f.value).abs() > 0.011) {
      bad.add('tu texto dice ${f.label} ${_f(f.value)} ${f.unit} y la ficha tiene ${_f(val(field))} m');
    }
  }
  for (final b in bad) {
    add(FlowStep.verificacion, '${b[0].toUpperCase()}${b.substring(1)}: revisa ese dato.', FlowLevel.conflict);
  }
  final unused = unusedNumbers(text, spec, facts, comp);
  if (unused.isNotEmpty) {
    add(FlowStep.verificacion,
        'Cifras de tu texto que no se han usado: ${unused.join(', ')}. Si son medidas, dilas con su nombre (largo, ancho, alto…).',
        FlowLevel.doubt);
  }
  final dropped = notes.where((n) => n.startsWith('Se descartan datos que la IA')).firstOrNull;
  if (dropped != null) add(FlowStep.verificacion, dropped);
  if (bad.isEmpty && unused.isEmpty) {
    add(FlowStep.verificacion, 'Cada medida de la ficha está en tu texto o va marcada como deducida o supuesta.', FlowLevel.ok);
  }
  return ReadingFlow(out, ambiguities: amb, unused: unused);
}

const _fieldName = {
  'length': 'largo',
  'width': 'ancho',
  'height': 'alto',
  'roofing': 'cubierta',
  'cladding': 'cerramiento',
  'grade': 'acero',
  'finish': 'acabado',
  'city': 'ubicación',
  'use': 'uso',
  'liveLoad': 'sobrecarga',
  'levels': 'niveles',
  'variant': 'forma',
  'site': 'terreno y apoyo',
};
