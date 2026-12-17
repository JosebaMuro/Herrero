import 'dart:async';
import 'package:material_ui/material_ui.dart';

import '../avatar/avatar_speaker.dart';
import '../ai/remote_settings.dart';
import '../ai/comprehension.dart';
import '../ai/knowledge_store.dart';
import '../ai/learned_examples.dart';
import '../ai/local_text.dart';
import '../ai/model_gate.dart';
import '../ai/model_manager.dart';
import '../engine/comprehension_aids.dart' show fichaJson;
import '../engine/composition.dart';
import '../engine/designer.dart';
import '../engine/domain_embedding.dart';
import '../engine/model.dart';
import '../engine/parser.dart' show stairForms, railForms;
import '../engine/reading_flow.dart';
import '../engine/summary.dart';
import '../engine/understanding.dart';
import '../engine/validation.dart';
import 'models_screen.dart';
import 'project_screen.dart';
import '../avatar/avatar_view.dart';

/// Ficha de interpretación: lo que la app ha entendido de la petición, con el
/// origen de cada dato, antes de calcular. Sale al instante con las reglas y
/// la IA local (si está instalada) la afina en segundo plano.
class UnderstandScreen extends StatefulWidget {
  final String prompt;
  const UnderstandScreen({super.key, required this.prompt});

  @override
  State<UnderstandScreen> createState() => _UnderstandScreenState();
}

class _UnderstandScreenState extends State<UnderstandScreen> {
  late Understanding u;
  List<(StructureType, double)> _ranking = const [];
  Map<String, dynamic>? _llm;
  StructureType? _forced;
  final Map<String, Object> _overrides = {};
  final Set<String> _dismissed = {}; // comprobaciones que el usuario da por buenas
  bool _embedBusy = false, _llmBusy = false, _noModels = false;
  String _partial = '';
  String _thought = ''; // razonamiento del LLM (modelos con modo razonamiento)
  String? _aiError;
  LlmJob? _job;

  @override
  void initState() {
    super.initState();
    ModelGate.instance.enter(WorkflowStep.comprension);
    u = understand(widget.prompt);
    // tus correcciones parecidas deciden lo que el texto no dice claro
    LearnedExamples.instance.load().then((_) => _recompute());
    _startAi();
  }

  @override
  void dispose() {
    _job?.cancel();
    super.dispose();
  }

  void _recompute() {
    if (!mounted) return;
    setState(() {
      u = understand(widget.prompt,
          ranking: _ranking,
          llm: _llm,
          forceType: _forced,
          overrides: _overrides,
          learned: LearnedExamples.instance.cached);
    });
  }

  Future<void> _startAi() async {
    final mgr = ModelManager.instance;
    try {
      await mgr.load();
    } catch (_) {
      // sin catálogo local aún puede razonar el endpoint de Ajustes
      final r = await RemoteLlmStore.instance.load();
      if (!r.usableFor(AiStep.reason) && !r.usableFor(AiStep.understand)) {
        if (mounted) setState(() => _noModels = true);
        return;
      }
    }
    if (!mounted) return;
    final canReason = await Comprehension.instance.canReason();
    final canRank = await Comprehension.instance.canRank();
    if (!mounted) return;
    setState(() => _noModels = !canRank && !canReason);
    if (canRank) {
      setState(() => _embedBusy = true);
      try {
        _ranking = await Comprehension.instance.rank(widget.prompt);
      } catch (e) {
        _aiError = 'Comprensión: $e';
      }
      if (!mounted) return;
      _embedBusy = false;
      _recompute();
    } else {
      // sin modelo: el embedding del oficio da las alternativas de tipología
      _ranking = domainRank(widget.prompt);
      _recompute();
    }
    if (canReason) {
      final type = u.type;
      setState(() => _llmBusy = true);
      try {
        _job = await Comprehension.instance.read(widget.prompt, type, (p) {
          if (mounted) setState(() => _partial = p);
        });
        final job = _job;
        if (job == null) throw Exception('sin modelo de razonamiento');
        final r = await job.future;
        // el endpoint devuelve la ficha entera; el local sigue tras la semilla
        final t = r.text.trimLeft();
        _llm = t.startsWith('{') ? parseLlmJson(t) : parseLlmJson(r.text, llmSeed(type));
        _thought = r.thought;
      } catch (e) {
        if (!'$e'.contains('Cancelado')) _aiError = 'Razonamiento: $e';
      }
      _job = null;
      if (!mounted) return;
      _llmBusy = false;
      _recompute();
    }
    // la IA dice lo que ha entendido (voz del avatar, Infinito Avatares 1.12)
    if (mounted && !_noModels) unawaited(AvatarSpeech.instance.say(_speech));
  }

  String get _speech =>
      'Voy a dibujar ${summaryText(u, city: _overrides['city'] is String ? _overrides['city'] as String : null)}.';

  Future<void> _listen() async {
    final sp = AvatarSpeech.instance;
    if (sp.speaking.value) return sp.stop();
    try {
      await sp.say(_speech, force: true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e'.replaceFirst('Exception: ', ''))));
      }
    }
  }

  void _skipLlm() {
    _job?.cancel();
    setState(() => _llmBusy = false);
  }

  /// Comprobaciones de norma y geometría pendientes (sin las ya aceptadas).
  List<SpecCheck> get _checks => [for (final c in u.checks) if (!_dismissed.contains(c.text)) c];

  Future<void> _calc() async {
    final blocking = _checks.where((c) => c.blocking).toList();
    if (blocking.isNotEmpty) {
      final go = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Hay datos que no cuadran'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final c in blocking)
              Padding(padding: const EdgeInsets.only(bottom: 8), child: Text('•  ${c.text}\n   (${c.rule})')),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Calcular igual')),
            FilledButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Revisar')),
          ],
        ),
      );
      if (go != true || !mounted) return;
    }
    _learn();
    try {
      final d = designFromSpec(u.spec, widget.prompt);
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ProjectScreen(design: d)));
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('No se pudo calcular: $e')));
    }
  }

  /// Si el usuario ha corregido la ficha, la guarda como ejemplo para el LLM
  /// (con lo que dice el texto y lo cambiado; no los valores de serie).
  void _learn() {
    // autoaprendizaje: lo que se calcula queda como ficha confirmada (sin los valores de serie)
    KnowledgeStore.instance.confirm(widget.prompt, fichaJson(u.type, _ficha(const {DataSource.text, DataSource.user, DataSource.deduced, DataSource.ai}))).ignore();
    if (_overrides.isEmpty && _forced == null) return;
    LearnedExamples.instance.add(widget.prompt, fichaJson(u.type, _ficha(const {DataSource.user, DataSource.text}))).ignore();
  }

  /// Datos de la ficha cuyo origen está en [keepFrom].
  Map<String, Object> _ficha(Set<DataSource> keepFrom) {
    final s = u.spec;
    final all = <String, Object>{
      'length': s.length,
      'width': s.width,
      'height': s.height,
      'roofing': s.roofing,
      'finish': s.finish,
      if (_overrides['city'] case final Object c) 'city': c,
      'use': s.use,
      'liveLoad': (s.liveLoad * 100).roundToDouble(),
      'levels': s.levels,
      'variant': s.variant.split(' · ').first.trim(),
    };
    return <String, Object>{
      for (final e in all.entries)
        if (keepFrom.contains(u.sources[e.key])) e.key: e.value
    };
  }

  // --- edición de la ficha ----------------------------------------------------

  /// Cambia un dato de la ficha y guarda la corrección como ejemplo.
  void _set(String field, Object value) {
    _overrides[field] = value;
    _recompute();
    _learn();
  }

  void _setType(StructureType v) {
    _forced = v;
    _overrides.remove('variant');
    _recompute();
    _learn();
  }

  /// Aplica el arreglo que propone una comprobación.
  void _fix(SpecCheck c, Fix f) {
    final (_, field, value) = f;
    if (field == 'type' && value is StructureType) {
      _setType(value);
    } else if (field == 'note') {
      setState(() => _dismissed.add(c.text));
    } else {
      _set(field, value);
    }
  }

  static const _roofs = [
    'panel sándwich', 'chapa grecada', 'policarbonato', 'teja sobre panel', 'vidrio laminado', 'paneles fotovoltaicos',
    'sin cubierta (pérgola abierta)'
  ];
  static const _floors = ['rejilla tramex', 'chapa lagrimada'];

  /// Editor de cada dato (desde la ficha o tocando el resumen).
  Future<void> _edit(String field) async {
    final s = u.spec;
    final t = u.type;
    final roof = t == StructureType.nave || t == StructureType.marquesina || t == StructureType.cercha;
    switch (field) {
      case 'type':
        final v = await showDialog<StructureType>(
          context: context,
          builder: (ctx) => SimpleDialog(title: const Text('Tipología'), children: [
            for (final x in StructureType.values)
              SimpleDialogOption(onPressed: () => Navigator.pop(ctx, x), child: Text(x.label)),
          ]),
        );
        if (v != null) _setType(v);
      case 'variant':
        if (_forms(t) case (final title, final options)) await _choose('variant', title, options, labels: _formLabels);
      case 'length' || 'width' || 'height':
        final label = _dims(t, s.variant).where((d) => d.$1 == field).firstOrNull?.$2 ?? field;
        await _editNumber(field, label, _dimValue(field));
      case 'levels':
        await _editNumber('levels', 'Niveles', s.levels.toDouble(), unit: '');
      case 'roofing':
        await _choose('roofing', roof ? 'Cubierta' : 'Suelo', roof ? _roofs : _floors);
      case 'liveLoad':
        await _editNumber('liveLoad', 'Sobrecarga de uso', s.liveLoad * 100, unit: 'kg/m²');
      case 'grade':
        await _choose('grade', 'Acero', const ['S235JR', 'S275JR', 'S355J2', 'corten', 'inoxidable 304', 'inoxidable 316', 'aluminio 6060', 'aluminio 6082']);
      case 'finish':
        await _choose('finish', 'Acabado', const ['galvanizado en caliente', 'pintado', 'galvanizado y lacado', 'lacado', 'acero corten']);
      case 'city':
        await _editText('city', 'Ubicación', 'Ciudad o provincia');
      case 'site':
        await _editText('site', 'Terreno y apoyo', 'p. ej. sobre peto de 30 cm, terreno con pendiente del 8 %, anclada al canto del forjado');
      case 'use':
        await _editText('use', 'Uso', 'Para qué es');
      case 'pieces':
        await _showPieces();
    }
  }

  Future<void> _showPieces() => showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Piezas de la descripción'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final l in u.composition.lines) Padding(padding: const EdgeInsets.only(bottom: 6), child: Text('•  $l')),
            const SizedBox(height: 6),
            const Text('Para cambiarlas, corrige la descripción y vuelve a calcular.', style: TextStyle(fontSize: 12)),
          ]),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cerrar'))],
        ),
      );

  /// Calcula aparte otra estructura que nombra la descripción.
  void _openPiece(DescPiece p) {
    final prompt = piecePrompt(u.composition, p, u.spec);
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => UnderstandScreen(prompt: prompt)));
  }

  Widget _summaryCard() {
    final cs = Theme.of(context).colorScheme;
    final parts = summarize(u, city: _overrides['city'] is String ? _overrides['city'] as String : null);
    return Card(
      key: const ValueKey('resumen'),
      color: cs.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.fact_check_outlined, size: 18, color: cs.onPrimaryContainer),
            const SizedBox(width: 6),
            Expanded(
                child: Text('Lo que voy a dibujar',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(color: cs.onPrimaryContainer))),
            ValueListenableBuilder<bool>(
              valueListenable: AvatarSpeech.instance.speaking,
              builder: (_, talking, _) => IconButton(
                key: const ValueKey('resumen-escuchar'),
                tooltip: talking ? 'Callar' : 'Escuchar',
                visualDensity: VisualDensity.compact,
                icon: Icon(talking ? Icons.stop_circle_outlined : Icons.volume_up_outlined, color: cs.onPrimaryContainer),
                onPressed: _listen,
              ),
            ),
          ]),
          const SizedBox(height: 6),
          Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
            for (final p in parts)
              if (p.field == null)
                Text(p.text, style: TextStyle(fontSize: 16, color: cs.onPrimaryContainer))
              else
                InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: () => _edit(p.field!),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
                    decoration: BoxDecoration(
                      border: Border(
                          bottom: BorderSide(
                              color: p.source == DataSource.assumed ? cs.outline : cs.onPrimaryContainer, width: 1.5)),
                    ),
                    child: Text(p.text,
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: p.source == DataSource.assumed ? cs.onSurfaceVariant : cs.onPrimaryContainer)),
                  ),
                ),
          ]),
          const SizedBox(height: 6),
          Text(
              u.learnedFrom != null
                  ? 'Toca un dato para corregirlo. Se ha tenido en cuenta tu corrección de «${u.learnedFrom}».'
                  : 'Toca un dato para corregirlo: la corrección se guarda para que la próxima vez lo entienda a la primera.',
              style: TextStyle(fontSize: 11, color: cs.onPrimaryContainer)),
        ]),
      ),
    );
  }

  Widget _piecesCard() {
    final c = u.composition;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Piezas y cómo van', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 6),
          for (final l in c.lines)
            Padding(padding: const EdgeInsets.only(bottom: 3), child: Text('•  $l', style: const TextStyle(fontSize: 13))),
          if (c.separate.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(spacing: 8, runSpacing: 4, children: [
              for (final p in c.separate)
                ActionChip(
                  avatar: const Icon(Icons.add_box_outlined, size: 16),
                  label: Text('Calcular también ${_art(p)}${p.kind}'),
                  onPressed: () => _openPiece(p),
                ),
            ]),
          ],
        ]),
      ),
    );
  }

  static String _art(DescPiece p) =>
      const {'escalera', 'pasarela', 'marquesina', 'nave', 'cancela', 'valla', 'reja', 'escala de gato'}.contains(p.kind)
          ? 'la '
          : 'el ';

  Widget _checksCard(List<SpecCheck> checks) {
    final cs = Theme.of(context).colorScheme;
    final hard = checks.any((c) => c.blocking);
    return Card(
      key: const ValueKey('comprobaciones'),
      color: hard ? cs.errorContainer : cs.tertiaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.rule, size: 20, color: hard ? cs.onErrorContainer : cs.onTertiaryContainer),
            const SizedBox(width: 6),
            Text('Norma y medidas', style: Theme.of(context).textTheme.titleSmall),
          ]),
          for (final c in checks) ...[
            const SizedBox(height: 8),
            Text('${c.blocking ? '✗' : '!'}  ${c.text}', style: const TextStyle(fontSize: 13)),
            Text(c.rule, style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
            const SizedBox(height: 4),
            Wrap(spacing: 6, runSpacing: 4, children: [
              for (final f in c.fixes) ActionChip(label: Text(f.$1), onPressed: () => _fix(c, f)),
              ActionChip(
                label: const Text('Está bien así'),
                onPressed: () => setState(() => _dismissed.add(c.text)),
              ),
            ]),
          ],
        ]),
      ),
    );
  }

  Future<void> _editNumber(String field, String label, double current, {String unit = 'm'}) async {
    final c = TextEditingController(text: _fmt(current));
    final v = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(label),
        content: TextField(
          controller: c,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(suffixText: unit),
          onSubmitted: (t) => Navigator.pop(ctx, double.tryParse(t.replaceAll(',', '.'))),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, double.tryParse(c.text.replaceAll(',', '.'))),
              child: const Text('Aceptar')),
        ],
      ),
    );
    if (v != null && v > 0) _set(field, v);
  }

  Future<void> _editText(String field, String label, String hint) async {
    final c = TextEditingController();
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(label),
        content: TextField(
          controller: c,
          autofocus: true,
          decoration: InputDecoration(hintText: hint),
          onSubmitted: (t) => Navigator.pop(ctx, t),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('Aceptar')),
        ],
      ),
    );
    if (v != null && v.trim().isNotEmpty) _set(field, v.trim());
  }

  Future<void> _choose(String field, String label, List<String> options, {Map<String, String> labels = const {}}) async {
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(label),
        children: [
          for (final o in options) SimpleDialogOption(onPressed: () => Navigator.pop(ctx, o), child: Text(labels[o] ?? o)),
        ],
      ),
    );
    if (v != null) _set(field, v);
  }

  /// Formas o rellenos que se pueden elegir en la ficha: (título, opciones).
  static (String, List<String>)? _forms(StructureType t) => switch (t) {
        StructureType.escalera => ('Forma', stairForms),
        StructureType.barandilla => ('Relleno', railForms),
        StructureType.valla => ('Tipo', const ['barrotes', 'chapa', 'malla', 'reja']),
        _ => null,
      };

  static const _formLabels = {
    'recta': 'Recta',
    'en l': 'En L (meseta de giro a 90°)',
    'en u': 'En U (ida y vuelta)',
    'zanca central': 'Zanca central',
    'caracol': 'De caracol',
    'escala de gato': 'Escala de gato (vertical)',
    'barrotes': 'Barrotes',
    'vidrio': 'Vidrio',
    'cables': 'Cables de acero',
    'chapa perforada': 'Chapa perforada',
    'lamas': 'Lamas',
    'barras horizontales': 'Barras horizontales',
    'pasamanos a pared': 'Solo pasamanos a pared',
    'chapa': 'Chapa ciega',
    'malla': 'Malla',
    'reja': 'Reja de ventana',
  };

  /// Forma actual (sin los añadidos «· exterior», «· rodapié»…).
  static String _formOf(String variant) => variant.split(' · ').first.trim();

  // --- presentación -----------------------------------------------------------

  static String _fmt(double v) => v.toStringAsFixed(v % 1 == 0 ? 0 : 2).replaceAll('.', ',');

  /// Medidas que tienen sentido en cada tipología: (campo, etiqueta).
  static List<(String, String)> _dims(StructureType t, [String variant = '']) {
    final f = _formOf(variant);
    if (t == StructureType.escalera && f == 'caracol') return [('height', 'Desnivel a salvar'), ('width', 'Diámetro')];
    if (t == StructureType.escalera && f == 'escala de gato') return [('height', 'Altura de subida'), ('width', 'Ancho entre largueros')];
    if (t == StructureType.valla && f == 'reja') return [('length', 'Ancho del hueco'), ('height', 'Alto del hueco')];
    return _dimsOf(t);
  }

  static List<(String, String)> _dimsOf(StructureType t) => switch (t) {
        StructureType.nave => [('length', 'Largo'), ('width', 'Luz (ancho)'), ('height', 'Altura al alero')],
        StructureType.marquesina => [('length', 'Largo'), ('width', 'Fondo'), ('height', 'Altura libre')],
        StructureType.entreplanta => [('length', 'Largo'), ('width', 'Ancho'), ('height', 'Altura bajo forjado')],
        StructureType.escalera => [('height', 'Desnivel a salvar'), ('width', 'Ancho de paso')],
        StructureType.pasarela => [('length', 'Longitud'), ('width', 'Ancho útil'), ('height', 'Altura')],
        StructureType.barandilla => [('length', 'Longitud'), ('height', 'Altura')],
        StructureType.cercha => [('length', 'Longitud de cubierta'), ('width', 'Luz'), ('height', 'Altura de apoyo')],
        StructureType.torre => [('length', 'Lado de la base'), ('height', 'Altura')],
        StructureType.estanteria => [('length', 'Largo'), ('width', 'Fondo'), ('height', 'Altura')],
        StructureType.cancela => [('length', 'Hueco libre'), ('height', 'Altura')],
        StructureType.valla => [('length', 'Longitud'), ('height', 'Altura')],
        StructureType.portico => [('width', 'Luz entre patas'), ('height', 'Altura bajo viga')],
        StructureType.poste => [('length', 'Ancho del cartel'), ('width', 'Alto del cartel'), ('height', 'Altura libre')],
      };

  double _dimValue(String f) => switch (f) {
        'length' => u.spec.length,
        'width' => u.spec.width,
        _ => u.spec.height,
      };

  Widget _source(DataSource? s) {
    final cs = Theme.of(context).colorScheme;
    final (bg, fg) = switch (s ?? DataSource.assumed) {
      DataSource.text => (Colors.green.shade100, Colors.green.shade900),
      DataSource.deduced => (Colors.blue.shade100, Colors.blue.shade900),
      DataSource.ai => (Colors.purple.shade100, Colors.purple.shade900),
      DataSource.user => (Colors.orange.shade100, Colors.orange.shade900),
      DataSource.assumed => (cs.surfaceContainerHighest, cs.onSurfaceVariant),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
      child: Text((s ?? DataSource.assumed).label, style: TextStyle(fontSize: 11, color: fg)),
    );
  }

  Widget _row(String label, String value, DataSource? src, VoidCallback onTap) => ListTile(
        dense: true,
        title: Text(label),
        subtitle: Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [_source(src), const Icon(Icons.edit, size: 18)]),
        onTap: onTap,
      );

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final s = u.spec;
    final t = u.type;
    final floor = t == StructureType.entreplanta || t == StructureType.pasarela || t == StructureType.escalera;
    final roof = t == StructureType.nave || t == StructureType.marquesina || t == StructureType.cercha;
    final alternatives = _ranking.where((e) => e.$1 != t).take(2).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Lo que he entendido')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 860),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                Text('«${widget.prompt.trim()}»', style: TextStyle(fontStyle: FontStyle.italic, color: cs.onSurfaceVariant)),
                const SizedBox(height: 8),
                _summaryCard(),
                if (_checks.isNotEmpty) _checksCard(_checks),
                if (u.composition.compound) _piecesCard(),
                if (_embedBusy || _llmBusy)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          const _BusyAvatar(),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(_embedBusy
                                ? 'Comprendiendo tu petición con IA local…'
                                : 'Leyendo tu petición con razonamiento local… Puedes calcular ya si la ficha está bien.'),
                          ),
                          if (_llmBusy) TextButton(onPressed: _skipLlm, child: const Text('Saltar')),
                        ]),
                        if (_llmBusy && _partial.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(_partial, style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
                          ),
                      ]),
                    ),
                  ),
                if (!_llmBusy && _thought.isNotEmpty)
                  Card(
                    child: ExpansionTile(
                      leading: const Icon(Icons.psychology_alt_outlined),
                      title: const Text('Cómo lo ha razonado la IA'),
                      subtitle: const Text('Solo se usan los datos que respalda tu texto'),
                      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                      children: [SelectableText(_thought, style: const TextStyle(fontSize: 12))],
                    ),
                  ),
                if (_noModels)
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.psychology_outlined),
                      title: const Text('Comprensión con IA no instalada'),
                      subtitle: const Text('La ficha sale de las reglas del oficio. Descarga «Comprensión» y '
                          '«Razonamiento», o activa un endpoint (FreeLLMAPI) en Ajustes, para que entienda peticiones con tus palabras.'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.of(context)
                          .push(MaterialPageRoute<void>(builder: (_) => const ModelsScreen()))
                          .then((_) => _startAi()),
                    ),
                  ),
                if (_aiError != null)
                  Card(
                    color: cs.errorContainer,
                    child: ListTile(dense: true, leading: const Icon(Icons.error_outline), title: Text(_aiError!)),
                  ),
                Card(
                  child: Column(children: [
                    ListTile(
                      title: const Text('Tipología'),
                      subtitle: DropdownButton<StructureType>(
                        value: t,
                        isExpanded: true,
                        underline: const SizedBox.shrink(),
                        items: [
                          for (final x in StructureType.values) DropdownMenuItem(value: x, child: Text(x.label)),
                        ],
                        onChanged: (v) {
                          if (v != null) _setType(v);
                        },
                      ),
                      trailing: _source(u.typeSource),
                    ),
                    if (alternatives.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                        child: Wrap(spacing: 8, children: [
                          for (final (a, _) in alternatives)
                            ActionChip(
                              avatar: const Icon(Icons.swap_horiz, size: 16),
                              label: Text('¿O es ${a.label.split('/').first.trim().toLowerCase()}?'),
                              onPressed: () => _setType(a),
                            ),
                        ]),
                      ),
                    const Divider(height: 1),
                    if (_forms(t) case (final title, final options))
                      _row(title, _formLabels[_formOf(s.variant)] ?? _formOf(s.variant), u.sources['variant'],
                          () => _choose('variant', title, options, labels: _formLabels)),
                    for (final (f, label) in _dims(t, s.variant))
                      _row(label, '${_fmt(_dimValue(f))} m', u.sources[f], () => _editNumber(f, label, _dimValue(f))),
                    if (t == StructureType.estanteria || t == StructureType.torre)
                      _row('Niveles', s.levels > 0 ? '${s.levels}' : 'según altura', u.sources['levels'],
                          () => _editNumber('levels', 'Niveles', s.levels.toDouble(), unit: '')),
                    if (roof || floor)
                      _row(
                        roof ? 'Cubierta' : 'Suelo',
                        s.roofing.isEmpty ? '—' : s.roofing,
                        u.sources['roofing'],
                        () => _choose(
                          'roofing',
                          roof ? 'Cubierta' : 'Suelo',
                          roof
                              ? const [
                                  'panel sándwich', 'chapa grecada', 'policarbonato', 'teja sobre panel',
                                  'vidrio laminado', 'paneles fotovoltaicos', 'sin cubierta (pérgola abierta)'
                                ]
                              : const ['rejilla tramex', 'chapa lagrimada'],
                        ),
                      ),
                    if (floor || t == StructureType.estanteria)
                      _row('Sobrecarga de uso', '${_fmt(s.liveLoad * 100)} kg/m²', u.sources['liveLoad'],
                          () => _editNumber('liveLoad', 'Sobrecarga de uso', s.liveLoad * 100, unit: 'kg/m²')),
                    _row('Acero', s.grade.name, u.sources['grade'],
                        () => _choose('grade', 'Acero', const ['S235JR', 'S275JR', 'S355J2', 'corten', 'inoxidable 304', 'inoxidable 316', 'aluminio 6060', 'aluminio 6082'])),
                    _row('Acabado', s.finish, u.sources['finish'],
                        () => _choose('finish', 'Acabado', const ['galvanizado en caliente', 'pintado', 'galvanizado y lacado', 'lacado', 'acero corten'])),
                    _row('Ubicación (nieve y viento)',
                        'nieve ${_fmt(s.snow)} kN/m² · viento qb ${_fmt(s.wind)} kN/m²', u.sources['city'],
                        () => _editText('city', 'Ubicación', 'Ciudad o provincia')),
                    if (!s.site.isEmpty)
                      _row('Terreno y apoyo', s.site.summary, u.sources['site'],
                          () => _editText('site', 'Terreno y apoyo',
                              'p. ej. terreno con pendiente del 8 %, anclada al canto del forjado, bajante a 3 m')),
                    if (s.use.isNotEmpty || u.sources['use'] != DataSource.assumed)
                      _row('Uso', s.use.isEmpty ? '—' : s.use, u.sources['use'],
                          () => _editText('use', 'Uso', 'Para qué es')),
                  ]),
                ),
                if (u.warnings.isNotEmpty)
                  Card(
                    color: cs.errorContainer,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          Icon(Icons.warning_amber, color: cs.onErrorContainer, size: 20),
                          const SizedBox(width: 6),
                          Text('Revisa estos datos',
                              style: Theme.of(context).textTheme.titleSmall?.copyWith(color: cs.onErrorContainer)),
                        ]),
                        const SizedBox(height: 6),
                        for (final w in u.warnings)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Text('•  $w', style: TextStyle(fontSize: 13, color: cs.onErrorContainer)),
                          ),
                      ]),
                    ),
                  ),
                if (u.questions.isNotEmpty)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('Para afinar', style: Theme.of(context).textTheme.titleSmall),
                        for (final q in u.questions) ...[
                          const SizedBox(height: 8),
                          Text(q.text, style: const TextStyle(fontSize: 13)),
                          const SizedBox(height: 4),
                          Wrap(spacing: 6, runSpacing: 4, children: [
                            for (final (label, value) in q.options)
                              ActionChip(label: Text(label), onPressed: () => _set(q.field, value)),
                          ]),
                        ],
                      ]),
                    ),
                  ),
                if (u.flow.notes.isNotEmpty)
                  Card(
                    key: const ValueKey('reading-flow'),
                    child: ExpansionTile(
                      leading: Icon(u.flow.hasDoubts ? Icons.help_outline : Icons.fact_check_outlined),
                      title: const Text('Cómo he leído tu texto'),
                      subtitle: Text(u.flow.hasDoubts ? 'Siete pasos · hay datos que revisar' : 'Siete pasos · sin dudas',
                          style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                      expandedCrossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final step in FlowStep.values)
                          if (u.flow.of(step).isNotEmpty) ...[
                            Padding(
                              padding: const EdgeInsets.only(top: 6, bottom: 2),
                              child: Text(step.label, style: Theme.of(context).textTheme.labelLarge),
                            ),
                            for (final n in u.flow.of(step))
                              Padding(
                                padding: const EdgeInsets.only(bottom: 3),
                                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Icon(
                                    switch (n.level) {
                                      FlowLevel.ok => Icons.check_circle_outline,
                                      FlowLevel.info => Icons.info_outline,
                                      FlowLevel.doubt => Icons.help_outline,
                                      FlowLevel.conflict => Icons.error_outline,
                                    },
                                    size: 16,
                                    color: switch (n.level) {
                                      FlowLevel.ok => Colors.green.shade700,
                                      FlowLevel.info => cs.onSurfaceVariant,
                                      FlowLevel.doubt => Colors.orange.shade800,
                                      FlowLevel.conflict => cs.error,
                                    },
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(child: Text(n.text, style: const TextStyle(fontSize: 13))),
                                ]),
                              ),
                          ],
                      ],
                    ),
                  ),
                if (u.notes.isNotEmpty || s.notes.isNotEmpty)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('Razonamiento', style: Theme.of(context).textTheme.titleSmall),
                        const SizedBox(height: 6),
                        for (final n in [...u.notes, ...s.notes])
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              const Text('•  '),
                              Expanded(child: Text(n, style: const TextStyle(fontSize: 13))),
                            ]),
                          ),
                      ]),
                    ),
                  ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _calc,
                  icon: const Icon(Icons.calculate),
                  label: const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text('Calcular estructura', style: TextStyle(fontSize: 16)),
                  ),
                ),
                const SizedBox(height: 8),
                Text('Toca un dato para cambiarlo. Verde: de tu texto · azul: deducido por oficio · morado: leído por '
                    'la IA · gris: valor habitual · naranja: cambiado por ti.',
                    style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}


/// Avatar de la IA pensando (o, si está apagado, la ruedita de siempre).
class _BusyAvatar extends StatelessWidget {
  const _BusyAvatar();

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
        valueListenable: AppAvatars.instance.enabled,
        builder: (_, on, _) => on
            ? const LiveAvatar(size: 44)
            : const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
      );
}
