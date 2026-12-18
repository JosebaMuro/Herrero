import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../avatar/avatar_activity.dart';
import '../engine/autocomplete.dart';
import '../engine/voice_sketch.dart';
import '../services/dictation.dart';
import '../ai/model_gate.dart';
import '../services/price_store.dart';
import '../services/project_store.dart';
import '../system/boot_mode.dart';
import 'catalog_screen.dart';
import 'knowledge_screen.dart';
import 'models_screen.dart';
import 'plan_import_screen.dart';
import 'prices_screen.dart';
import 'projects_screen.dart';
import 'settings_screen.dart';
import 'sketch_screen.dart';
import 'structure_editor_screen.dart';
import 'understand_screen.dart';
import '../ui/hefesto_theme.dart';
import '../ui/touch.dart';
import '../avatar/avatar_view.dart';
import 'avatars_screen.dart';

const examples = [
  'Nave a dos aguas de 30 x 15 m, 6 m de altura al alero, pórticos cada 6 m, panel sándwich, en Vitoria',
  'Marquesina para 2 coches de 5,5 x 5 m y 2,4 m de alto, panel sándwich, galvanizada',
  'Nave de 20 x 12 m, 6 m al alero, pilares HEB 220, correas de tubo, tirantes de redondo 16, en S355',
  'Escalera recta de 3 m de altura y 1 m de ancho con barandilla, peldaños de tramex, galvanizada',
  'Pasarela de 8 m de luz y 1,5 m de ancho, suelo de chapa lagrimada',
  'Pérgola de aluminio de 4 x 3 m con policarbonato celular de 16 mm',
  'Altillo de 8 x 4 m a 3 m de altura para almacén, suelo de tramex',
  'Cancela corredera de 5 m y 2 m de alto, lacada en negro',
  'Barandilla de inox 316 de 12 m para terraza',
  'Torre de 6 m para depósito de 5000 litros',
];

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _ctrl = TextEditingController();
  final _focus = FocusNode();

  /// Dicta la descripción (Android: reconocedor del sistema; Windows: Win + H).
  Future<void> _dictate() async {
    if (!Dictation.supported) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(Dictation.hint)));
      return;
    }
    _focus.requestFocus();
    try {
      final said = await Dictation.listen();
      if (said == null || said.trim().isEmpty || !mounted) return;
      final clean = cleanDictation(said);
      final cur = _ctrl.text.trim();
      _ctrl.text = cur.isEmpty ? clean : '$cur, $clean';
      _ctrl.selection = TextSelection.collapsed(offset: _ctrl.text.length);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Dictado: $e')));
    }
  }
  List<String> _history = [];
  bool _busy = false;

  List<Suggestion> _suggestions = const [];

  @override
  void initState() {
    super.initState();
    ModelGate.instance.enter(WorkflowStep.inicio);
    _loadHistory();
    _loadProjects();
    _ctrl.addListener(_onEdit);
  }

  List<ProjectSummary> _projects = const [];

  Future<void> _loadProjects() async {
    try {
      final st = await projectStore();
      if (mounted) setState(() => _projects = st.list().take(5).toList());
    } catch (_) {}
  }

  Future<void> _go(Widget screen) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
    ModelGate.instance.enter(WorkflowStep.inicio);
    _loadProjects();
  }

  @override
  void dispose() {
    _ctrl.removeListener(_onEdit);
    _ctrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// Autocompletar: sugerencias con el vocabulario del oficio al escribir.
  void _onEdit() {
    final sel = _ctrl.selection;
    final cur = sel.isValid && sel.isCollapsed ? sel.baseOffset : _ctrl.text.length;
    final next = suggest(_ctrl.text, cursor: cur);
    final same = next.length == _suggestions.length &&
        [for (var i = 0; i < next.length; i++) next[i].label == _suggestions[i].label].every((e) => e);
    if (!same && mounted) setState(() => _suggestions = next);
  }

  void _accept(Suggestion s) {
    _ctrl.value = TextEditingValue(
      text: s.text,
      selection: TextSelection.collapsed(offset: s.cursor.clamp(0, s.text.length)),
    );
  }

  Future<void> _loadHistory() async {
    try {
      final sp = await SharedPreferences.getInstance();
      setState(() => _history = sp.getStringList('history') ?? []);
    } catch (_) {}
  }

  Future<void> _saveHistory(String p) async {
    _history.remove(p);
    _history.insert(0, p);
    if (_history.length > 15) _history = _history.sublist(0, 15);
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setStringList('history', _history);
    } catch (_) {}
  }

  Future<void> _run([String? text]) async {
    final p = (text ?? _ctrl.text).trim();
    if (p.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Describe la estructura: tipo, medidas, altura, ubicación…')));
      return;
    }
    setState(() => _busy = true);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    try {
      await _saveHistory(p);
      // si nombra un estado propio del avatar (alegría, fiesta…), lo verá al terminar
      AvatarActivity.instance.hear(p);
      if (!mounted) return;
      await _go(UnderstandScreen(prompt: p));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('No se pudo calcular: $e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Quita una búsqueda reciente (deslizando), con «Deshacer».
  Future<void> _removeHistory(String h) async {
    final i = _history.indexOf(h);
    if (i < 0) return;
    setState(() => _history.removeAt(i));
    await _storeHistory();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: const Text('Búsqueda quitada de recientes'),
        action: SnackBarAction(
          label: 'Deshacer',
          onPressed: () {
            if (!mounted) return;
            setState(() => _history.insert(i.clamp(0, _history.length), h));
            _storeHistory();
          },
        ),
      ));
  }

  Future<void> _storeHistory() async {
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setStringList('history', _history);
    } catch (_) {}
  }

  /// Pulsación larga en un ejemplo o una búsqueda: editarla antes de calcular.
  void _promptActions(String text, {bool recent = false}) => showTouchActions(context, title: text, actions: [
        TouchAction(Icons.calculate, 'Calcular', () {
          _ctrl.text = text;
          _run(text);
        }),
        TouchAction(Icons.edit, 'Editar antes de calcular', () {
          _ctrl.value = TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
        }),
        TouchAction(Icons.copy, 'Copiar', () => Clipboard.setData(ClipboardData(text: text))),
        if (recent) TouchAction(Icons.delete_outline, 'Quitar de recientes', () => _removeHistory(text), destructive: true),
      ]);

  /// Todas las secciones, para el menú «Más» en táctil (la barra no cabe con botones grandes).
  void _moreMenu() => showTouchActions(context, title: 'Efesto', actions: [
        TouchAction(Icons.euro, 'Precios, facturas y proveedores', () => _go(const PricesScreen())),
        TouchAction(Icons.upload_file, 'Importar plano (PDF o imagen)', () => _go(const PlanImportScreen())),
        TouchAction(Icons.menu_book, 'Estructuras, materiales y vocabulario', () => _go(const CatalogScreen())),
        TouchAction(Icons.auto_stories, 'Conocimientos: leer libro y copias', () => _go(const KnowledgeScreen())),
        TouchAction(Icons.download_for_offline_outlined, 'Modelos de IA locales', () => _go(const ModelsScreen())),
        TouchAction(Icons.touch_app_outlined, 'Gestos de la pantalla táctil', () => showGestureHelp(context)),
        if (bootModeSupported && File('/usr/local/bin/herrero-tui').existsSync())
          TouchAction(Icons.terminal, 'Reiniciar en modo terminal (TUI)', _rebootToTui),
        TouchAction(Icons.info_outline, 'Acerca de', _about),
      ]);

  void _about() => showAboutDialog(
        context: context,
        applicationName: 'Efesto',
        applicationVersion: '4.4.0',
        applicationIcon: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Image.asset(Hefesto.logo, width: 64, height: 64),
        ),
        children: const [
          Text('Predimensionado de estructuras metálicas según CTE DB-SE-A y Eurocódigo 3, '
              'con despiece, soldaduras, planos tipo CAD (PDF y DXF), modelo 3D para SketchUp, '
              'render, lectura de planos y croquis y comprensión de la petición con IA local, '
              'gestor de proyectos y presupuesto con precios de tus facturas y distribuidores cercanos.\n\n'
              'Datos de distribuidores: © colaboradores de OpenStreetMap (ODbL).\n\n'
              'Los resultados son orientativos y deben ser validados por un técnico competente.\n\n'
              'Nombre, icono y colores inspirados en Efesto (Hefesto), dios griego del fuego, la forja y los herreros.'),
        ],
      );

  /// Linux: arranque en modo terminal (sin X11) con la TUI de Efesto, y reinicio.
  Future<void> _rebootToTui() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        icon: const Icon(Icons.terminal),
        title: const Text('Reiniciar en modo terminal'),
        content: const Text('El equipo se reiniciará sin escritorio (sin X11) y abrirá Efesto en la terminal, '
            'con toda la gráfica para la IA. Arrancará así a partir de ahora; desde la terminal se vuelve al '
            'escritorio con Ctrl+R.\n\nGuarda antes lo que tengas abierto.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Reiniciar')),
        ],
      ),
    );
    if (ok != true) return;
    final err = await rebootInto(BootMode.tui, graphical: true);
    if (err != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err), duration: const Duration(seconds: 10)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final touch = touchActive(context);
    return Scaffold(
      appBar: AppBar(
        title: Row(children: [
          LiveAvatar(size: 36, onTap: () => _go(const AvatarsScreen())),
          const SizedBox(width: 10),
          const Flexible(child: Text('Efesto · Oficina técnica', overflow: TextOverflow.ellipsis)),
        ]),
        actions: touch
            ? [
                IconButton(
                  tooltip: 'Proyectos guardados',
                  icon: const Icon(Icons.folder_open),
                  onPressed: () => _go(const ProjectsScreen()),
                ),
                IconButton(
                  tooltip: 'Ajustes',
                  icon: const Icon(Icons.settings_outlined),
                  onPressed: () => _go(const SettingsScreen()),
                ),
                IconButton(tooltip: 'Más', icon: const Icon(Icons.more_vert), onPressed: _moreMenu),
              ]
            : [
          IconButton(
            tooltip: 'Proyectos guardados',
            icon: const Icon(Icons.folder_open),
            onPressed: () => _go(const ProjectsScreen()),
          ),
          IconButton(
            tooltip: 'Precios, facturas y proveedores',
            icon: const Icon(Icons.euro),
            onPressed: () => _go(const PricesScreen()),
          ),
          IconButton(
            tooltip: 'Importar plano (PDF o imagen)',
            icon: const Icon(Icons.upload_file),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PlanImportScreen())),
          ),
          PopupMenuButton<int>(
            key: const ValueKey('books-menu'),
            tooltip: 'Estructuras, materiales y vocabulario · Conocimientos (leer libro)',
            icon: const Icon(Icons.menu_book),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 0, child: ListTile(leading: Icon(Icons.menu_book), title: Text('Estructuras, materiales y vocabulario'))),
              PopupMenuItem(
                  value: 1,
                  child: ListTile(leading: Icon(Icons.auto_stories), title: Text('Conocimientos: leer libro, autoaprendizaje y copias'))),
            ],
            onSelected: (v) => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => v == 0 ? const CatalogScreen() : const KnowledgeScreen())),
          ),
          IconButton(
            tooltip: 'Modelos de IA locales',
            icon: const Icon(Icons.download_for_offline_outlined),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ModelsScreen())),
          ),
          IconButton(
            tooltip: 'Ajustes (endpoint de IA: FreeLLMAPI)',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen())),
          ),
          if (bootModeSupported && File('/usr/local/bin/herrero-tui').existsSync())
            IconButton(
              tooltip: 'Reiniciar en modo terminal (TUI)',
              icon: const Icon(Icons.terminal),
              onPressed: _rebootToTui,
            ),
          IconButton(
            tooltip: 'Acerca de',
            icon: const Icon(Icons.info_outline),
            onPressed: _about,
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 860),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text('¿Qué estructura necesitas?', style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 4),
                Text('Indica tipo, medidas (largo x ancho), altura, cubierta/uso, material y ubicación. Puedes fijar perfiles por partes: «pilares HEB 220, correas de tubo».',
                    style: TextStyle(color: cs.onSurfaceVariant)),
                const SizedBox(height: 12),
                TextField(
                  controller: _ctrl,
                  focusNode: _focus,
                  minLines: 3,
                  maxLines: 6,
                  textInputAction: TextInputAction.newline,
                  decoration: InputDecoration(
                    hintText: 'Ej.: Nave a dos aguas de 20 x 12 m, 5 m al alero, pórticos cada 5 m, en Madrid',
                    suffixIcon: IconButton(
                      key: const ValueKey('dictar'),
                      tooltip: 'Dictar por voz',
                      icon: const Icon(Icons.mic_none),
                      onPressed: _busy ? null : _dictate,
                    ),
                  ),
                ),
                if (_suggestions.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: SingleChildScrollView(
                      key: const ValueKey('autocompletar'),
                      scrollDirection: Axis.horizontal,
                      child: Row(children: [
                        Icon(Icons.auto_awesome, size: 18, color: cs.primary),
                        const SizedBox(width: 6),
                        for (final sg in _suggestions)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ActionChip(
                              visualDensity: VisualDensity.compact,
                              label: Text(sg.label),
                              onPressed: () => _accept(sg),
                            ),
                          ),
                      ]),
                    ),
                  ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _busy ? null : () => _run(),
                  icon: _busy
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.calculate),
                  label: const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text('Calcular estructura', style: TextStyle(fontSize: 16)),
                  ),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _busy
                      ? null
                      : () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PlanImportScreen())),
                  icon: const Icon(Icons.upload_file),
                  label: const Text('Importar plano (PDF o imagen)'),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  key: const ValueKey('voz-croquis'),
                  onPressed: _busy ? null : () => _go(SketchScreen(text: _ctrl.text.trim())),
                  icon: const Icon(Icons.draw_outlined),
                  label: const Text('Voz y croquis a mano'),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  key: const ValueKey('editor-grafico'),
                  onPressed: _busy ? null : () => _go(const StructureEditorScreen()),
                  icon: const Icon(Icons.architecture),
                  label: const Text('Dibujar la estructura (editor gráfico)'),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _busy ? null : () => _go(const ProjectsScreen()),
                  icon: const Icon(Icons.folder_open),
                  label: const Text('Proyectos guardados'),
                ),
                if (_projects.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  Text('Últimos proyectos', style: Theme.of(context).textTheme.titleMedium),
                  for (final p in _projects)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.construction),
                      title: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text([if (p.client.isNotEmpty) p.client, p.status.label].join(' · ')),
                      onTap: () async {
                        await openProject(context, p.id);
                        ModelGate.instance.enter(WorkflowStep.inicio);
                        _loadProjects();
                      },
                    ),
                ],
                const SizedBox(height: 20),
                Text('Ejemplos', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final e in examples)
                      GestureDetector(
                        onLongPress: () => _promptActions(e),
                        child: ActionChip(
                          label: Text(e, maxLines: 2, overflow: TextOverflow.ellipsis),
                          onPressed: () {
                            _ctrl.text = e;
                            _run(e);
                          },
                        ),
                      ),
                  ],
                ),
                if (_history.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  Text('Recientes', style: Theme.of(context).textTheme.titleMedium),
                  for (final h in _history)
                    Dismissible(
                      key: ValueKey('reciente-$h'),
                      background: Container(
                        color: cs.errorContainer,
                        alignment: Alignment.centerLeft,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Icon(Icons.delete_outline, color: cs.onErrorContainer),
                      ),
                      secondaryBackground: Container(
                        color: cs.errorContainer,
                        alignment: Alignment.centerRight,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Icon(Icons.delete_outline, color: cs.onErrorContainer),
                      ),
                      onDismissed: (_) => _removeHistory(h),
                      child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.history),
                        title: Text(h, maxLines: 2, overflow: TextOverflow.ellipsis),
                        onTap: () {
                          _ctrl.text = h;
                          _run(h);
                        },
                        onLongPress: () => _promptActions(h, recent: true),
                      ),
                    ),
                ],
                const SizedBox(height: 20),
                Card(
                  color: cs.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(children: [
                      Icon(Icons.warning_amber, color: cs.onErrorContainer),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Predimensionado orientativo según CTE DB-SE-A / EC3. No sustituye al proyecto: '
                          'debe revisarlo y firmarlo un técnico competente antes de fabricar o montar.',
                          style: TextStyle(color: cs.onErrorContainer, fontSize: 12),
                        ),
                      ),
                    ]),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
