// Conocimiento aprendido: lo que la app saca de los libros que lee («Leer
// libro») y de las fichas que confirmas (autoaprendizaje). Leer, entender,
// razonar y aprender, sin modelos:
//   - leer: el texto del documento, limpio (book_reader.dart);
//   - entender: párrafos del oficio (léxico + embedding del oficio), con su tema;
//   - razonar: definiciones de términos, reglas con cifras (mínimos, máximos,
//     recomendaciones) y descripciones de estructuras leídas con understand();
//   - aprender: se guarda y se usa en cada petición (glosario y reglas para el
//     LLM, tipología de términos nuevos y ejemplos parecidos).
// Dart puro (app y TUI).
import 'book_reader.dart';
import 'comprehension_aids.dart' show textSimilarity;
import 'domain_embedding.dart';
import 'model.dart';
import 'parser.dart' show normalize;
import 'spanish.dart' show tradeLexicon;

/// Término aprendido con su definición.
class LearnedTerm {
  final String term;
  final String definition;
  final StructureType? type; // tipología de la que habla, si se ve clara
  final String source;
  const LearnedTerm(this.term, this.definition, this.source, {this.type});

  Map<String, Object?> toJson() => {'t': term, 'd': definition, 's': source, if (type != null) 'y': type!.name};
  factory LearnedTerm.fromJson(Map<String, dynamic> j) => LearnedTerm(j['t'] as String, j['d'] as String,
      (j['s'] as String?) ?? '', type: StructureType.values.where((t) => t.name == j['y']).firstOrNull);
}

/// Regla del oficio con cifras («la altura mínima de la barandilla será de 0,90 m»).
class LearnedRule {
  final String text;
  final StructureType? type;
  final String? field; // height, width, length, liveLoad, slope, step…
  final String source;
  const LearnedRule(this.text, this.source, {this.type, this.field});

  Map<String, Object?> toJson() =>
      {'x': text, 's': source, if (type != null) 'y': type!.name, if (field != null) 'f': field};
  factory LearnedRule.fromJson(Map<String, dynamic> j) => LearnedRule(j['x'] as String, (j['s'] as String?) ?? '',
      type: StructureType.values.where((t) => t.name == j['y']).firstOrNull, field: j['f'] as String?);
}

/// Fragmento útil de un libro (párrafo del oficio).
class KnowledgeChunk {
  final String text;
  final String source;
  final StructureType? type;
  const KnowledgeChunk(this.text, this.source, {this.type});

  Map<String, Object?> toJson() => {'x': text, 's': source, if (type != null) 'y': type!.name};
  factory KnowledgeChunk.fromJson(Map<String, dynamic> j) => KnowledgeChunk(j['x'] as String, (j['s'] as String?) ?? '',
      type: StructureType.values.where((t) => t.name == j['y']).firstOrNull);
}

/// Libro leído: datos para la lista y el informe.
class BookInfo {
  final String title;
  final String format;
  final int words;
  final int chunks, terms, rules, examples;
  final Map<String, int> topics; // tipología -> párrafos
  final List<String> warnings;
  final DateTime read;
  const BookInfo(this.title, this.format, this.words, this.chunks, this.terms, this.rules, this.examples, this.topics,
      this.warnings, this.read);

  /// Temas principales, de más a menos párrafos.
  List<String> get mainTopics {
    final l = topics.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return [
      for (final e in l.take(4))
        StructureType.values.where((t) => t.name == e.key).firstOrNull?.label ?? e.key
    ];
  }

  Map<String, Object?> toJson() => {
        'title': title, 'format': format, 'words': words, 'chunks': chunks, 'terms': terms, 'rules': rules,
        'examples': examples, 'topics': topics, 'warnings': warnings, 'read': read.toIso8601String(),
      };
  factory BookInfo.fromJson(Map<String, dynamic> j) => BookInfo(
        j['title'] as String,
        (j['format'] as String?) ?? '',
        (j['words'] as num?)?.toInt() ?? 0,
        (j['chunks'] as num?)?.toInt() ?? 0,
        (j['terms'] as num?)?.toInt() ?? 0,
        (j['rules'] as num?)?.toInt() ?? 0,
        (j['examples'] as num?)?.toInt() ?? 0,
        {for (final e in ((j['topics'] as Map?) ?? const {}).entries) '${e.key}': (e.value as num).toInt()},
        [for (final w in (j['warnings'] as List? ?? const [])) '$w'],
        DateTime.tryParse('${j['read']}') ?? DateTime.now(),
      );
}

/// Lo aprendido de un libro.
class BookLesson {
  final BookInfo info;
  final List<KnowledgeChunk> chunks;
  final List<LearnedTerm> terms;
  final List<LearnedRule> rules;
  final List<(String, String)> examples; // (descripción, tipología)
  const BookLesson(this.info, this.chunks, this.terms, this.rules, this.examples);

  /// Resumen para el usuario.
  String get summary => '«${info.title}» (${info.format}, ${info.words} palabras): ${chunks.length} párrafos del oficio, '
      '${terms.length} términos, ${rules.length} reglas con cifras y ${examples.length} descripciones de estructuras'
      '${info.mainTopics.isEmpty ? '' : '. Temas: ${info.mainTopics.join(', ')}'}.';
}

// ---------------------------------------------------------------------------
// Leer y entender
// ---------------------------------------------------------------------------

final _wordRe = RegExp(r'[a-z0-9ñ]+');

/// Palabras del oficio de [t] (texto normalizado).
int tradeWordCount(String t) => _wordRe.allMatches(t).where((m) => tradeLexicon.contains(m[0])).length;

/// Párrafos de un texto (los muy largos, en trozos de frases de ~700 letras).
List<String> paragraphs(String text) {
  final out = <String>[];
  for (final p in text.split(RegExp(r'\n\s*\n|\n(?=[A-ZÁÉÍÓÚÑ0-9•\-–·] )'))) {
    final s = p.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (s.length < 40) continue;
    if (s.length <= 900) {
      out.add(s);
      continue;
    }
    final b = StringBuffer();
    for (final f in s.split(RegExp(r'(?<=[.;:!?])\s+'))) {
      if (b.length + f.length > 700 && b.isNotEmpty) {
        out.add(b.toString().trim());
        b.clear();
      }
      b.write('$f ');
    }
    if (b.isNotEmpty) out.add(b.toString().trim());
  }
  return out;
}

/// Frases de un párrafo.
List<String> sentences(String p) =>
    [for (final s in p.split(RegExp(r'(?<=[.;!?])\s+(?=[A-ZÁÉÍÓÚÑ¿¡«(])'))) if (s.trim().length > 15) s.trim()];

/// Tema del texto (tipología) por el embedding del oficio, si destaca.
StructureType? topicOf(String text) {
  final r = domainRank(text);
  if (r.isEmpty || r.first.$2 < 0.18) return null;
  if (r.length > 1 && r.first.$2 - r[1].$2 < 0.01) return null;
  return r.first.$1;
}

const _unitRe = r'(?:mm|cm|m|metros?|kg|kn|n/mm2|n/mm²|kg/m2|kg/m²|kn/m2|kn/m²|%|º|°|grados)';
final _numUnit = RegExp('\\d+(?:[.,]\\d+)?\\s*$_unitRe(?![a-z])');
final _modal = RegExp(r'(?<![a-z])(?:minim[oa]s?|maxim[oa]s?|no (?:sera|debe ser|podra ser|superara|excedera) '
    r'(?:inferior|superior|mayor|menor)|al menos|como minimo|como maximo|debera|deben|debe|se recomienda|'
    r'recomendable|no menos de|no mas de|hasta|entre|igual o (?:mayor|menor)|superior a|inferior a)(?![a-z])');

String? _fieldOf(String t) {
  if (RegExp(r'huella|tabica|contrahuella|peldan|escalon').hasMatch(t)) return 'step';
  if (RegExp(r'sobrecarga|carga de uso|kg/m|kn/m').hasMatch(t)) return 'liveLoad';
  if (RegExp(r'pendiente|inclinacion').hasMatch(t)) return 'slope';
  if (RegExp(r'altura|alto(?![a-z])|alzado').hasMatch(t)) return 'height';
  if (RegExp(r'anchura|ancho(?![a-z])|ancho de paso').hasMatch(t)) return 'width';
  if (RegExp(r'longitud|largo|luz(?![a-z])|vano').hasMatch(t)) return 'length';
  if (RegExp(r'separacion|distancia entre|hueco|abertura').hasMatch(t)) return 'gap';
  if (RegExp(r'espesor|garganta|cordon|soldadura').hasMatch(t)) return 'weld';
  return null;
}

final _defPatterns = <RegExp>[
  // «Tejavana: cubierta ligera a un agua…»
  RegExp(r'^([A-ZÁÉÍÓÚÑ][\wáéíóúñü ]{2,40}?)\s*[:—–-]\s+(.{20,300})$'),
  // «La tejavana es una cubierta…» / «Los petos son muros…»
  RegExp(r'^(?:(?:El|La|Los|Las|Un|Una)\s+)?([\wáéíóúñü]+(?: (?:de|del|en|a)? ?[\wáéíóúñü]+){0,3}?)\s+(?:es|son)\s+'
      r'((?:un|una|el|la|los|las|aquel|aquella|cada)\s.{15,300})$'),
  // «Se denomina tejavana a la cubierta…»
  RegExp(r'^Se\s+(?:denomina|llama|conoce como|define como)\s+([\wáéíóúñü ]{3,40}?)\s+(?:a|al|a la|a los|a las)\s+(.{15,300})$'),
];

final _stopTerms = {
  'esto', 'esta', 'este', 'ello', 'que', 'lo que', 'todo', 'nota', 'figura', 'tabla', 'capitulo', 'indice',
  'ejemplo', 'resumen', 'tema', 'pagina', 'fuente', 'objeto', 'el objetivo', 'objetivo', 'introduccion', 'caso',
};

/// Lee [doc] y saca lo que sirve para el trabajo: párrafos del oficio con su
/// tema, términos con su definición, reglas con cifras y descripciones de
/// estructuras. [describe] (opcional) lee una descripción y devuelve su
/// tipología si la reconoce con seguridad (la app pasa la comprensión).
BookLesson learnFromText(ExtractedDoc doc,
    {StructureType? Function(String sentence)? describe, int maxChunks = 4000, DateTime? now}) {
  final src = doc.title;
  final chunks = <KnowledgeChunk>[];
  final terms = <LearnedTerm>[];
  final rules = <LearnedRule>[];
  final examples = <(String, String)>[];
  final topics = <String, int>{};
  final seenChunk = <String>{}, seenTerm = <String>{}, seenRule = <String>{};
  for (final p in paragraphs(doc.text)) {
    final np = normalize(p);
    final words = _wordRe.allMatches(np).length;
    if (words < 6) continue;
    final trade = tradeWordCount(np);
    final hasNum = _numUnit.hasMatch(np);
    // entender: solo lo que habla del oficio (palabras del léxico o cifras con unidad)
    final relevance = trade / words + (hasNum ? 0.08 : 0);
    if (trade < 2 || relevance < 0.06) continue;
    final type = topicOf(p);
    if (type != null) topics[type.name] = (topics[type.name] ?? 0) + 1;
    final key = np.length > 120 ? np.substring(0, 120) : np;
    if (chunks.length < maxChunks && seenChunk.add(key)) chunks.add(KnowledgeChunk(p, src, type: type));
    for (final s in sentences(p)) {
      final ns = normalize(s);
      // razonar 1: definiciones
      for (final re in _defPatterns) {
        final m = re.firstMatch(s);
        if (m == null) continue;
        final term = m[1]!.trim().replaceAll(RegExp(r'\s+'), ' ');
        final nt = normalize(term);
        if (term.split(' ').length > 5 || nt.length < 4 || _stopTerms.contains(nt) || RegExp(r'^\d').hasMatch(nt)) break;
        // tiene que ser del oficio: el término o su definición con palabras del léxico
        if (tradeWordCount(nt) == 0 && tradeWordCount(normalize(m[2]!)) < 2) break;
        if (seenTerm.add(nt)) terms.add(LearnedTerm(term, s, src, type: topicOf(s)));
        break;
      }
      // razonar 2: reglas con cifras
      if (_numUnit.hasMatch(ns) && _modal.hasMatch(ns) && tradeWordCount(ns) >= 1 && s.length <= 400) {
        final k = ns.replaceAll(RegExp(r'\s+'), ' ');
        if (seenRule.add(k)) rules.add(LearnedRule(s, src, type: topicOf(s) ?? type, field: _fieldOf(ns)));
      }
      // razonar 3: descripciones de estructuras (como las peticiones de los clientes)
      if (describe != null && examples.length < 300 && RegExp(r'\d').hasMatch(ns) && s.length <= 220) {
        final measures = _numUnit.allMatches(ns).length;
        if (measures >= 2) {
          final t = describe(s);
          if (t != null) examples.add((s, t.name));
        }
      }
    }
  }
  final info = BookInfo(doc.title, doc.format, doc.words, chunks.length, terms.length, rules.length, examples.length,
      topics, doc.warnings, now ?? DateTime.now());
  return BookLesson(info, chunks, terms, rules, examples);
}

// ---------------------------------------------------------------------------
// Aprender y usar
// ---------------------------------------------------------------------------

/// Todo lo aprendido en este dispositivo.
class KnowledgeBase {
  final List<BookInfo> books;
  final List<KnowledgeChunk> chunks;
  final List<LearnedTerm> terms;
  final List<LearnedRule> rules;
  final List<(String, String)> examples; // descripciones de los libros (texto, tipología)
  final List<(String, String)> confirmed; // fichas que confirmaste al calcular (petición, ficha JSON)
  bool autoLearn;
  KnowledgeBase(
      {List<BookInfo>? books,
      List<KnowledgeChunk>? chunks,
      List<LearnedTerm>? terms,
      List<LearnedRule>? rules,
      List<(String, String)>? examples,
      List<(String, String)>? confirmed,
      this.autoLearn = true})
      : books = books ?? [],
        chunks = chunks ?? [],
        terms = terms ?? [],
        rules = rules ?? [],
        examples = examples ?? [],
        confirmed = confirmed ?? [];

  /// La base que usan la comprensión y el LLM (la carga la app al arrancar).
  static KnowledgeBase active = KnowledgeBase();

  static const maxChunks = 40000, maxConfirmed = 5000;

  bool get isEmpty => books.isEmpty && confirmed.isEmpty;

  /// Añade lo aprendido de un libro (si ya estaba, lo sustituye).
  void merge(BookLesson l) {
    forget(l.info.title);
    books.add(l.info);
    chunks.addAll(l.chunks);
    if (chunks.length > maxChunks) chunks.removeRange(0, chunks.length - maxChunks);
    final have = {for (final t in terms) normalize(t.term)};
    terms.addAll(l.terms.where((t) => have.add(normalize(t.term))));
    final hr = {for (final r in rules) normalize(r.text)};
    rules.addAll(l.rules.where((r) => hr.add(normalize(r.text))));
    examples.addAll(l.examples);
    _index = null;
    _termRe.clear();
  }

  /// Olvida un libro y lo que se aprendió de él.
  void forget(String title) {
    books.removeWhere((b) => b.title == title);
    chunks.removeWhere((c) => c.source == title);
    terms.removeWhere((t) => t.source == title);
    rules.removeWhere((r) => r.source == title);
    _index = null;
  }

  /// Autoaprendizaje: guarda una ficha confirmada al calcular.
  void confirm(String prompt, String ficha) {
    final p = prompt.trim();
    if (p.isEmpty) return;
    confirmed.removeWhere((e) => e.$1 == p);
    confirmed.add((p, ficha));
    if (confirmed.length > maxConfirmed) confirmed.removeRange(0, confirmed.length - maxConfirmed);
  }

  /// Términos aprendidos que aparecen en [prompt].
  List<LearnedTerm> termsIn(String prompt) {
    if (terms.isEmpty) return const [];
    final t = ' ${normalize(prompt)} ';
    final words = _wordRe.allMatches(t).map((m) => m[0]!).toSet();
    final out = <LearnedTerm>[];
    for (final x in terms) {
      final (first, re) = _termRe[x.term] ??= () {
        final n = normalize(x.term);
        return (_wordRe.firstMatch(n)?[0] ?? n, RegExp('(?<![a-z])${RegExp.escape(n)}(?![a-z])'));
      }();
      // primero la palabra suelta (rápido) y luego la expresión entera
      if (words.contains(first) && re.hasMatch(t)) out.add(x);
    }
    return out;
  }

  final Map<String, (String, RegExp)> _termRe = {};

  List<(String, Map<int, double>, Object)>? _index;

  /// Lo aprendido más útil para [prompt]: reglas, términos y párrafos, por
  /// parecido de palabras y del oficio, con preferencia por su tipología.
  List<Object> relevant(String prompt, {StructureType? type, int k = 4}) {
    final idx = _index ??= [
      for (final r in rules) (r.text, embedDomain(r.text), r),
      for (final t in terms) ('${t.term} ${t.definition}', embedDomain(t.definition), t),
      for (final c in chunks.take(6000)) (c.text, embedDomain(c.text), c),
    ];
    if (idx.isEmpty) return const [];
    final q = embedDomain(prompt);
    final named = termsIn(prompt).toSet();
    // primero el embedding del oficio (barato) y, entre los 150 mejores, las palabras
    final pre = [for (final e in idx) (e, domainCosine(q, e.$2))]..sort((a, b) => b.$2.compareTo(a.$2));
    final scored = <(Object, double)>[];
    for (final ((text, _, o), cos) in pre.take(150)) {
      var s = cos + 0.6 * textSimilarity(prompt, text);
      final ot = switch (o) { LearnedRule r => r.type, LearnedTerm t => t.type, KnowledgeChunk c => c.type, _ => null };
      if (type != null && ot == type) s += 0.15;
      if (o is LearnedRule) s += 0.05;
      if (o is LearnedTerm && named.contains(o)) s += 1;
      if (o is KnowledgeChunk) s -= 0.05;
      scored.add((o, s));
    }
    for (final t in named) {
      if (!scored.any((e) => identical(e.$1, t))) scored.add((t, 1.2));
    }
    scored.sort((a, b) => b.$2.compareTo(a.$2));
    return [for (final (o, s) in scored.take(k)) if (s > 0.25) o];
  }

  /// Tipología de un término aprendido que nombra [prompt] (o null).
  (LearnedTerm, StructureType)? typeFromTerms(String prompt) {
    for (final t in termsIn(prompt)) {
      if (t.type != null) return (t, t.type!);
    }
    return null;
  }

  Map<String, Object?> toJson() => {
        'version': 1,
        'autoLearn': autoLearn,
        'books': [for (final b in books) b.toJson()],
        'chunks': [for (final c in chunks) c.toJson()],
        'terms': [for (final t in terms) t.toJson()],
        'rules': [for (final r in rules) r.toJson()],
        'examples': [for (final (a, b) in examples) [a, b]],
        'confirmed': [for (final (a, b) in confirmed) {'peticion': a, 'ficha': b}],
      };

  factory KnowledgeBase.fromJson(Map<String, dynamic> j) => KnowledgeBase(
        autoLearn: j['autoLearn'] != false,
        books: [for (final b in (j['books'] as List? ?? const [])) BookInfo.fromJson(b as Map<String, dynamic>)],
        chunks: [for (final c in (j['chunks'] as List? ?? const [])) KnowledgeChunk.fromJson(c as Map<String, dynamic>)],
        terms: [for (final t in (j['terms'] as List? ?? const [])) LearnedTerm.fromJson(t as Map<String, dynamic>)],
        rules: [for (final r in (j['rules'] as List? ?? const [])) LearnedRule.fromJson(r as Map<String, dynamic>)],
        examples: [for (final e in (j['examples'] as List? ?? const [])) ('${(e as List)[0]}', '${e[1]}')],
        confirmed: [
          for (final e in (j['confirmed'] as List? ?? const []))
            ('${(e as Map)['peticion']}', '${e['ficha']}')
        ],
      );

  /// Junta otra base (al restaurar una copia sin borrar lo que hay).
  void absorb(KnowledgeBase o) {
    for (final b in o.books) {
      if (books.any((x) => x.title == b.title)) continue;
      books.add(b);
      chunks.addAll(o.chunks.where((c) => c.source == b.title));
      rules.addAll(o.rules.where((r) => r.source == b.title));
    }
    final have = {for (final t in terms) normalize(t.term)};
    terms.addAll(o.terms.where((t) => have.add(normalize(t.term))));
    final ex = {for (final e in examples) e.$1};
    examples.addAll(o.examples.where((e) => ex.add(e.$1)));
    for (final c in o.confirmed) {
      if (!confirmed.any((x) => x.$1 == c.$1)) confirmed.add(c);
    }
    _index = null;
  }
}

/// Lo aprendido que se le da al LLM con la petición (vacío si no hay nada útil).
String knowledgeForLlm(String prompt, {StructureType? type, KnowledgeBase? kb, int max = 3}) {
  final base = kb ?? KnowledgeBase.active;
  if (base.isEmpty || base.books.isEmpty) return '';
  final items = base.relevant(prompt, type: type, k: max);
  if (items.isEmpty) return '';
  String cut(String s) => s.length <= 260 ? s : '${s.substring(0, 257)}…';
  final lines = [
    for (final o in items)
      switch (o) {
        LearnedTerm t => '- ${t.term}: ${cut(t.definition)} (${t.source})',
        LearnedRule r => '- Regla: ${cut(r.text)} (${r.source})',
        KnowledgeChunk c => '- ${cut(c.text)} (${c.source})',
        _ => '',
      }
  ];
  return '\nDe tus libros (úsalo para entender, no para inventar medidas):\n${lines.join('\n')}';
}

/// Ejemplos para el LLM de las fichas que has confirmado (autoaprendizaje),
/// los más parecidos a [prompt].
List<(String, String)> confirmedExamples(String prompt, {KnowledgeBase? kb, int k = 6}) {
  final base = kb ?? KnowledgeBase.active;
  if (base.confirmed.isEmpty) return const [];
  final scored = [for (final e in base.confirmed) (e, textSimilarity(prompt, e.$1))]
    ..sort((a, b) => b.$2.compareTo(a.$2));
  return [for (final (e, s) in scored.take(k)) if (s > 0.2) e];
}
