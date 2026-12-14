// TUI de Herrero: la oficina técnica en una terminal (también en modo texto, sin
// escritorio), con la IA local acelerada por CUDA si hay gráfica NVIDIA.
//
// Pantallas: Petición → Lo que he entendido → Resultado (resumen, despiece,
// comprobaciones, uniones, montaje, normativa) y «IA y GPU» (Ctrl+G).
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:onnxruntime/onnxruntime.dart';

import '../ai/comprehension_core.dart';
import '../ai/download.dart';
import '../ai/local_text.dart';
import '../ai/ort_core.dart';
import '../ai/remote_core.dart';
import '../engine/budget.dart';
import '../engine/designer.dart';
import '../engine/model.dart';
import '../engine/pricing.dart' show PriceUnitLabel;
import '../engine/reading_flow.dart';
import '../engine/understanding.dart';
import '../system/boot_mode.dart';
import 'ai_bridge.dart';
import 'headless.dart';
import 'support.dart';
import 'term.dart';
import '../avatar/avatar_activity.dart';

enum Screen { prompt, ficha, result, gpu, help, projects, catalog }

const _examples = [
  'nave a dos aguas de 30 x 15 m, 6 m al alero, panel sándwich, en Vitoria',
  'marquesina para 3 coches en Burgos, que no pase de 2,5 m de alto',
  'altillo de 8 x 4 m para oficina con suelo de tramex, galvanizado',
  'escalera de caracol para salvar 3 m, diámetro 1,6 m',
  'barandilla de 12 m de acero inoxidable con cables',
  'cancela corredera de 5 m de hueco y 2 m de alto',
];

const _tabs = ['Resumen', 'Despiece', 'Soldadura', 'Comprobaciones', 'Uniones', 'Montaje', 'Corte', 'Presupuesto', 'Normativa'];

/// Ajustes de la TUI (~/.config/herrero/tui.json).
class TuiSettings {
  static File get _file {
    final env = Platform.environment;
    final base = Platform.isWindows
        ? '${env['APPDATA'] ?? '.'}\\Herrero'
        : '${(env['XDG_CONFIG_HOME'] ?? '').startsWith('/') ? env['XDG_CONFIG_HOME'] : '${env['HOME'] ?? '.'}/.config'}/herrero';
    return File('$base${Platform.pathSeparator}tui.json');
  }

  static AiEngine? loadEngine() {
    try {
      final j = jsonDecode(_file.readAsStringSync()) as Map<String, dynamic>;
      final n = j['engine'] as String?;
      return AiEngine.values.where((e) => e.name == n).firstOrNull;
    } catch (_) {
      return null;
    }
  }

  static void saveEngine(AiEngine e) {
    try {
      _file.parent.createSync(recursive: true);
      _file.writeAsStringSync(jsonEncode({'engine': e.name}));
    } catch (_) {}
  }
}

class _Bench {
  final String label;
  final int tokens;
  final Duration time;
  final String ep;
  const _Bench(this.label, this.tokens, this.time, this.ep);
  double get tps => time.inMilliseconds == 0 ? 0 : tokens * 1000 / time.inMilliseconds;
}

class TuiApp {
  TuiApp(this.term, {required this.modelsDir, required this.engine, String? exportDir})
      : exportDir = exportDir ?? defaultExportDir(),
        ai = ComprehensionEngine(modelsDir) {
    tai = TuiAi(ai);
  }

  final Terminal term;
  final String modelsDir;
  final String exportDir;
  final ComprehensionEngine ai;
  late final TuiAi tai;
  final GpuPackStore packs = GpuPackStore();
  AiEngine engine;

  Screen screen = Screen.prompt;
  Screen _back = Screen.prompt;
  final input = TextField();
  int _example = 0;

  // petición y comprensión
  String prompt = '';
  Understanding? u;
  List<(StructureType, double)> ranking = const [];
  Map<String, dynamic>? llm;
  bool embedBusy = false, llmBusy = false;
  String partial = '';
  final List<String> aiInfo = [];
  String? aiError;
  LlmJob? _job;
  int _run = 0; // invalida resultados de peticiones anteriores

  // correcciones de la ficha (como al tocar un dato en la app)
  final Map<String, Object> overrides = {};
  StructureType? forced;
  int fichaSel = 0;
  String? editField;
  final editInput = TextField();
  List<String> editOptions = const [];
  int _opt = -1;

  // proyectos y catálogo
  ProjectRecord? record;
  List<ProjectSummary> projList = const [];
  int projSel = 0;
  final catInput = TextField();
  bool exporting = false;

  // resultado
  Budget? budget;
  Design? design;
  String? calcError;
  int tab = 0;
  int scroll = 0;
  List<String> exported = const [];

  // IA y GPU
  bool _ortTried = false;
  List<String> providers = const [];
  String? ortError;
  final Map<String, (int, int, String?)> modelDl = {};
  final List<_Bench> _bench = [];
  bool benchBusy = false;
  String? benchError;
  String? flash;

  // reinicio con escritorio
  bool _confirmReboot = false;
  bool _rebooting = false;
  BootMode? bootMode;

  int _spin = 0;
  bool _dirty = false;
  Timer? _ticker;
  StreamSubscription<Key>? _keys;
  final _done = Completer<void>();
  StreamSubscription<String>? _avatarSub;

  int get threads => math.max(1, math.min(8, Platform.numberOfProcessors - 1));

  /// Motor de los modelos ligeros (e5): como la app, Automático = CPU.
  AiEngine get lightEngine => engine == AiEngine.auto ? AiEngine.cpu : engine;

  bool get busy =>
      embedBusy || llmBusy || benchBusy || modelDl.values.any((v) => v.$3 == null && v.$1 < v.$2) || _packBusy;

  bool get _packBusy => packs.status.values.any((s) => s.state == DlState.downloading || s.state == DlState.verifying);

  Future<void> run() async {
    term.start();
    term.onResize = redraw;
    term.onInterrupt = quit;
    packs.addListener(redraw);
    _keys = term.keys.listen(_onKey);
    _avatarSub = AvatarActivity.instance.changes.listen((_) {
      redraw();
      // despertar y ¡hecho! duran un momento: luego vuelve la carita de reposo
      final left = AvatarActivity.instance.onceRemaining;
      if (left > Duration.zero) Timer(left + const Duration(milliseconds: 50), redraw);
    });
    AvatarActivity.instance.wake();
    _ticker = Timer.periodic(const Duration(milliseconds: 150), (_) {
      if (busy) {
        _spin++;
        redraw();
      }
    });
    redraw();
    unawaited(_init());
    try {
      await _done.future;
    } finally {
      _ticker?.cancel();
      await _keys?.cancel();
      await _avatarSub?.cancel();
      _job?.cancel();
      term.stop();
    }
  }

  void quit() {
    if (!_done.isCompleted) _done.complete();
  }

  Future<void> _init() async {
    await packs.load(); // en Linux despierta la gráfica NVIDIA
    packs.syncRuntime(engine);
    _loadOrt();
    bootMode = await currentBootMode();
    redraw();
  }

  /// Carga ONNX Runtime (con el paquete CUDA si está elegido) para ver sus proveedores.
  void _loadOrt() {
    if (_ortTried) return;
    _ortTried = true;
    try {
      OrtEnv.instance.init();
      providers = ortProviders();
    } catch (e) {
      ortError = '$e';
    }
  }

  // -------------------------------------------------------------------------
  // Teclado
  // -------------------------------------------------------------------------

  void _onKey(Key k) {
    flash = null;
    if (_confirmReboot) {
      _confirmReboot = false;
      if (k.isChar('s') || k.isChar('S') || k.k == K.enter) _rebootDesktop();
      redraw();
      return;
    }
    if (k.isCtrl('c') || k.isCtrl('q')) {
      quit();
      return;
    }
    if (editField != null) {
      _keyEdit(k);
      redraw();
      return;
    }
    if (k.isCtrl('p') || k.k == K.f3) {
      _goProjects();
      redraw();
      return;
    }
    if (k.isCtrl('t') || k.k == K.f4) {
      if (screen != Screen.catalog) _back = screen == Screen.help ? Screen.prompt : screen;
      screen = Screen.catalog;
      scroll = 0;
      redraw();
      return;
    }
    if (k.isCtrl('r') && bootModeSupported) {
      _askReboot();
      redraw();
      return;
    }
    if (k.isCtrl('g') || k.k == K.f2) {
      _goGpu();
      redraw();
      return;
    }
    if (k.k == K.f1 || (screen != Screen.prompt && screen != Screen.catalog && k.isChar('?'))) {
      if (screen != Screen.help) _back = screen;
      screen = Screen.help;
      redraw();
      return;
    }
    switch (screen) {
      case Screen.prompt:
        _keyPrompt(k);
      case Screen.ficha:
        _keyFicha(k);
      case Screen.result:
        _keyResult(k);
      case Screen.gpu:
        _keyGpu(k);
      case Screen.help:
        if (k.k == K.esc || k.k == K.enter || k.isChar('q')) screen = _back;
      case Screen.projects:
        _keyProjects(k);
      case Screen.catalog:
        _keyCatalog(k);
    }
    redraw();
  }

  void _goProjects() {
    if (screen != Screen.projects) _back = screen == Screen.help ? Screen.prompt : screen;
    screen = Screen.projects;
    try {
      projList = projectStore().list();
    } catch (e) {
      projList = const [];
      flash = 'No se pudieron leer los proyectos: $e';
    }
    projSel = projSel.clamp(0, projList.isEmpty ? 0 : projList.length - 1);
  }

  void _keyProjects(Key k) {
    switch (k.k) {
      case K.up:
        projSel = math.max(0, projSel - 1);
      case K.down:
        projSel = math.min(math.max(0, projList.length - 1), projSel + 1);
      case K.enter:
        if (projList.isEmpty) return;
        _openProject(projList[projSel].id);
      case K.esc:
        screen = _back;
      default:
        if (k.isChar('q')) screen = _back;
    }
  }

  void _openProject(String id) {
    final r = projectStore().load(id);
    if (r == null) {
      flash = 'No existe el proyecto $id';
      return;
    }
    _job?.cancel();
    _run++;
    embedBusy = llmBusy = false;
    prompt = r.prompt;
    overrides.clear();
    forced = null;
    ranking = const [];
    llm = null;
    aiInfo.clear();
    aiError = null;
    record = r;
    u = understand(prompt);
    try {
      design = designFromSpec(r.spec, r.prompt);
      budget = budgetFor(design!, project: ProjectBudgetSettings.fromJson(r.budget));
      tab = 0;
      scroll = 0;
      exported = const [];
      screen = Screen.result;
      flash = 'Proyecto «${r.name}» abierto';
    } catch (e) {
      flash = 'No se pudo calcular el proyecto: $e';
    }
  }

  void _keyCatalog(Key k) {
    if (k.k == K.esc) {
      screen = _back;
      return;
    }
    if (k.k == K.pageDown) {
      scroll += math.max(1, term.rows - 8);
      return;
    }
    if (k.k == K.pageUp || k.k == K.up) {
      scroll = math.max(0, scroll - (k.k == K.up ? 1 : math.max(1, term.rows - 8)));
      return;
    }
    if (k.k == K.down) {
      scroll++;
      return;
    }
    if (catInput.handle(k)) scroll = 0;
  }

  // --- edición de la ficha ---------------------------------------------------

  /// Filas de la ficha: la tipología y luego los datos (campo, etiqueta, valor).
  List<(String, String, String)> get _fichaItems {
    final uu = u;
    if (uu == null) return const [];
    return [('type', 'Tipología', uu.type.label), for (final (k, v, f) in fichaRows(uu)) (f, k, v)];
  }

  Map<String, Object>? _editable(String field) => fichaEditables.where((e) => e['campo'] == field).firstOrNull;

  void _startEdit() {
    final items = _fichaItems;
    if (items.isEmpty) return;
    final (field, label, value) = items[fichaSel.clamp(0, items.length - 1)];
    if (field == 'type') {
      _cycleType(1);
      return;
    }
    final e = _editable(field);
    if (e == null) {
      flash = '«$label» se cambia corrigiendo la descripción (Esc y vuelve a escribirla).';
      return;
    }
    editField = field;
    editOptions = (e['opciones'] as List?)?.cast<String>() ?? const [];
    _opt = -1;
    final num = e['tipo'] == 'numero';
    editInput.set(num ? (field == 'liveLoad' ? num1(u!.spec.liveLoad * 100, 0) : value.replaceAll(RegExp(r'[^0-9,.]'), '')) : (editOptions.isEmpty ? '' : value));
  }

  void _keyEdit(Key k) {
    final f = editField!;
    switch (k.k) {
      case K.esc:
        editField = null;
      case K.enter:
        final v = parseFichaValue(f, editInput.text);
        if (v == null) {
          flash = 'Valor no válido';
          return;
        }
        overrides[f] = v;
        editField = null;
        _recompute();
      case K.tab || K.shiftTab when editOptions.isNotEmpty:
        _opt = (_opt + (k.k == K.tab ? 1 : -1) + editOptions.length) % editOptions.length;
        editInput.set(editOptions[_opt]);
      default:
        editInput.handle(k);
    }
  }

  void _cycleType(int dir) {
    final uu = u;
    if (uu == null) return;
    const all = StructureType.values;
    forced = all[(all.indexOf(forced ?? uu.type) + dir + all.length) % all.length];
    overrides.remove('variant');
    _recompute();
  }

  void _goGpu() {
    if (screen != Screen.gpu) _back = screen == Screen.help ? Screen.prompt : screen;
    screen = Screen.gpu;
    scroll = 0;
  }

  void _keyPrompt(Key k) {
    if (k.k == K.enter) {
      final t = input.text.trim();
      if (t.isEmpty) return;
      input.remember();
      _start(t);
      return;
    }
    if (k.k == K.tab) {
      input.set(_examples[_example % _examples.length]);
      _example++;
      return;
    }
    if (k.k == K.esc) {
      input.set('');
      return;
    }
    input.handle(k);
  }

  void _keyFicha(Key k) {
    final n = _fichaItems.length;
    if (k.k == K.up) {
      fichaSel = math.max(0, fichaSel - 1);
    } else if (k.k == K.down) {
      fichaSel = math.min(math.max(0, n - 1), fichaSel + 1);
    } else if ((k.k == K.left || k.k == K.right) && fichaSel == 0) {
      _cycleType(k.k == K.left ? -1 : 1);
    } else if (k.isChar('e') || k.k == K.f5) {
      _startEdit();
    } else if (k.isChar('b') && (overrides.isNotEmpty || forced != null)) {
      overrides.clear();
      forced = null;
      _recompute();
      flash = 'Correcciones borradas';
    } else if (k.k == K.enter || k.isChar('c')) {
      _calc();
    } else if (k.isChar('s') && llmBusy) {
      _job?.cancel();
    } else if (k.k == K.esc || k.isChar('n')) {
      _job?.cancel();
      _run++;
      embedBusy = llmBusy = false;
      screen = Screen.prompt;
    } else if (k.isChar('g')) {
      _goGpu();
    }
  }

  void _keyResult(Key k) {
    final page = math.max(1, term.rows - 6);
    switch (k.k) {
      case K.left:
      case K.shiftTab:
        tab = (tab - 1 + _tabs.length) % _tabs.length;
        scroll = 0;
      case K.right:
      case K.tab:
        tab = (tab + 1) % _tabs.length;
        scroll = 0;
      case K.up:
        scroll = math.max(0, scroll - 1);
      case K.down:
        scroll++;
      case K.pageUp:
        scroll = math.max(0, scroll - page);
      case K.pageDown:
        scroll += page;
      case K.home:
        scroll = 0;
      case K.esc:
        screen = Screen.ficha;
      case K.char:
        final n = int.tryParse(k.ch);
        if (n != null && n >= 1 && n <= _tabs.length) {
          tab = n - 1;
          scroll = 0;
        } else if (k.ch == 'e') {
          _export();
        } else if (k.ch == 'w') {
          _save();
        } else if (k.ch == 'n') {
          input.set('');
          screen = Screen.prompt;
        } else if (k.ch == 'g') {
          _goGpu();
        } else if (k.ch == 'q') {
          quit();
        }
      default:
        break;
    }
  }

  void _keyGpu(Key k) {
    final engines = enginesForPlatform();
    switch (k.k) {
      case K.left:
      case K.right:
        final i = engines.indexOf(engine);
        final n = (i + (k.k == K.left ? -1 : 1) + engines.length) % engines.length;
        engine = engines[n];
        TuiSettings.saveEngine(engine);
        packs.syncRuntime(engine);
      case K.up:
        scroll = math.max(0, scroll - 1);
      case K.down:
        scroll++;
      case K.esc:
        screen = _back;
        scroll = 0;
      case K.char:
        switch (k.ch) {
          case 'm':
            _downloadModels();
          case 'p':
            _installCuda();
          case 'b':
            _benchmark();
          case 'i':
            _cycleEndpoint();
          case 'r':
            if (bootModeSupported) _askReboot();
          case 'q':
            screen = _back;
        }
      default:
        break;
    }
  }

  // -------------------------------------------------------------------------
  // Acciones
  // -------------------------------------------------------------------------

  void _start(String text) {
    _job?.cancel();
    final run = ++_run;
    prompt = text;
    ranking = const [];
    llm = null;
    partial = '';
    aiInfo.clear();
    aiError = null;
    design = null;
    calcError = null;
    exported = const [];
    overrides.clear();
    forced = null;
    fichaSel = 0;
    record = null;
    budget = null;
    u = understand(prompt);
    screen = Screen.ficha;
    unawaited(_aiPass(run));
  }

  Future<void> _aiPass(int run) async {
    await packs.load();
    _loadOrt();
    if (run != _run) return;
    if (tai.canRank) {
      embedBusy = true;
      redraw();
      final sw = Stopwatch()..start();
      try {
        final (rk, who) = await tai.rank(prompt, threads: math.min(threads, 4), engine: lightEngine);
        ranking = rk;
        if (run != _run) return;
        aiInfo.add('Tipología con $who en ${num1(sw.elapsedMilliseconds / 1000, 1)} s.');
      } catch (e) {
        aiError = 'Comprensión: $e';
      }
      embedBusy = false;
      _recompute();
    }
    if (run != _run) return;
    if (tai.canReason) {
      final type = u!.type;
      llmBusy = true;
      redraw();
      try {
        _job = await tai.read(prompt, type, (p) {
          if (run != _run) return;
          partial = p;
          redraw();
        }, threads: threads, engine: engine);
        final r = await _job!.future;
        if (run != _run) return;
        llm = parseLlmJson(r.text, llmSeed(type));
        final secs = r.time.inMilliseconds / 1000;
        aiInfo.add('Ficha con Qwen3 en ${num1(secs, 1)} s con ${r.engineLabel} '
            '(${r.ids.length} tokens, ${num1(secs == 0 ? 0 : r.ids.length / secs, 1)} tok/s).');
      } catch (e) {
        if (!'$e'.contains('Cancelado')) aiError = 'Razonamiento: $e';
      }
      _job = null;
      llmBusy = false;
      _recompute();
    }
  }

  void _recompute() {
    u = understand(prompt, ranking: ranking, llm: llm, forceType: forced, overrides: overrides);
    redraw();
  }

  void _calc() {
    if (u == null) return;
    try {
      design = designFromSpec(u!.spec, prompt);
      budget = budgetFor(design!);
      calcError = null;
      tab = 0;
      scroll = 0;
      exported = const [];
      screen = Screen.result;
    } catch (e) {
      calcError = 'No se pudo calcular: $e';
    }
  }

  void _export() {
    final d = design;
    if (d == null || exporting) return;
    exporting = true;
    flash = 'Exportando proyecto, planos, modelo 3D, render y presupuesto${g('…', '...')}';
    unawaited(() async {
      try {
        exported = await exportAll(d, exportDir, budget: budget);
        final ok = exported.where((e) => !e.startsWith('(')).length;
        flash = '$ok ficheros en ${File(exported.firstWhere((e) => !e.startsWith('('))).parent.path}';
      } catch (e) {
        flash = 'No se pudo exportar: $e';
      }
      exporting = false;
      redraw();
    }());
  }

  void _save() {
    final d = design;
    if (d == null) return;
    try {
      record = saveProject(d, existing: record, budget: budget);
      flash = 'Guardado en Proyectos: «${record!.name}» (Ctrl+P para verlos; también en la app)';
    } catch (e) {
      flash = 'No se pudo guardar: $e';
    }
  }

  void _downloadModels() {
    for (final m in textModels) {
      if (m.installedIn(modelsDir)) continue;
      final cur = modelDl[m.id];
      if (cur != null && cur.$3 == null && cur.$1 < cur.$2) continue;
      modelDl[m.id] = (0, 1, null);
      unawaited(() async {
        try {
          await downloadTextModel(m, modelsDir, (done, total) {
            modelDl[m.id] = (done, total, null);
          });
          modelDl[m.id] = (1, 1, null);
        } catch (e) {
          modelDl[m.id] = (0, 1, friendlyDownloadError(e));
        }
        redraw();
      }());
    }
    if (modelDl.isEmpty) flash = 'Los modelos ya están instalados.';
  }

  void _installCuda() {
    final p = gpuPacks.where((p) => p.id == 'cuda').firstOrNull;
    if (p == null) {
      flash = 'No hay paquete CUDA para este sistema.';
      return;
    }
    if (packs.installed('cuda')) {
      flash = 'El paquete CUDA ya está instalado.';
      return;
    }
    if (_packBusy) return;
    unawaited(packs.install(p).then((_) {
      final st = packs.status['cuda'];
      if (st?.state == DlState.installed) {
        if (engine != AiEngine.auto) engine = AiEngine.cuda;
        TuiSettings.saveEngine(engine);
        packs.syncRuntime(engine);
        flash = 'Paquete CUDA instalado. Sal (Ctrl+C) y vuelve a abrir Herrero para usarlo.';
      }
      redraw();
    }));
  }

  /// «i» en IA y GPU: endpoint de la app → FreeLLMAPI integrado → sin endpoint.
  void _cycleEndpoint() {
    final own = TuiConfig.load()['remote'];
    if (own == null) {
      saveRemoteSettings(const RemoteLlmSettings(enabled: true, embedded: true));
    } else if (own is Map && own['embedded'] == true && own['enabled'] != false) {
      saveRemoteSettings(const RemoteLlmSettings(enabled: false));
    } else {
      saveRemoteSettings(null);
    }
    tai.reload();
    flash = 'Endpoint de IA: ${tai.remoteLabel}';
  }

  void _askReboot() {
    if (_rebooting) return;
    if (!desktopInstalled) {
      flash = 'No hay escritorio instalado (sudo apt install ubuntu-desktop-minimal).';
      return;
    }
    _job?.cancel();
    _confirmReboot = true;
  }

  void _rebootDesktop() {
    _rebooting = true;
    flash = 'Reiniciando con el escritorio${g('…', '...')}';
    redraw();
    unawaited(rebootInto(BootMode.desktop).then((err) {
      if (err != null) {
        _rebooting = false;
        flash = err;
      }
      redraw();
    }));
  }

  void _benchmark() {
    if (benchBusy) return;
    if (!ai.reasonReady()) {
      benchError = 'Falta el modelo Qwen3: descárgalo con «m».';
      return;
    }
    benchBusy = true;
    benchError = null;
    _bench.clear();
    unawaited(() async {
      final engines = <AiEngine>[
        if (providers.contains(OrtEp.cuda.ortName)) AiEngine.cuda,
        if (providers.contains(OrtEp.directml.ortName)) AiEngine.directml,
        AiEngine.cpu,
      ];
      const p = 'nave a dos aguas de 30 x 15 m, 6 m al alero, panel sándwich, en Vitoria';
      for (final e in engines) {
        try {
          // la primera pasada calienta (carga del modelo y de cuDNN); se mide la segunda
          for (var i = 0; i < 2; i++) {
            final job = ai.read(p, StructureType.nave, (_) {}, threads: threads, engine: e);
            final r = await job.future;
            if (i == 1) _bench.add(_Bench(e.label, r.ids.length, r.time, r.engineLabel));
          }
        } catch (err) {
          benchError = '${e.label}: $err';
        }
        redraw();
      }
      benchBusy = false;
      redraw();
    }());
  }

  // -------------------------------------------------------------------------
  // Dibujo
  // -------------------------------------------------------------------------

  void redraw() {
    if (_dirty) return;
    _dirty = true;
    scheduleMicrotask(() {
      _dirty = false;
      _paint();
    });
  }

  /// Estado del avatar de la IA (paquetes de Infinito Avatares): en la TUI, su carita.
  String get _avatarState {
    final act = AvatarActivity.instance;
    if (act.busy) return act.state;
    if (embedBusy || llmBusy || benchBusy) return 'working';
    return act.state;
  }

  String get _spinner {
    const f = ['|', '/', '-', '\\'];
    return f[_spin % f.length];
  }

  St _srcStyle(DataSource? s) => switch (s ?? DataSource.assumed) {
        DataSource.text => St.green,
        DataSource.deduced => St.cyan,
        DataSource.ai => St.magenta,
        DataSource.user => St.yellow,
        DataSource.assumed => St.dim,
      };

  String _gpuBadge() {
    final nv = packs.nvidia.isNotEmpty ? packs.nvidia.first.toString() : null;
    final cuda = providers.contains(OrtEp.cuda.ortName);
    final dml = providers.contains(OrtEp.directml.ortName);
    if (nv != null && cuda) return '$nv · CUDA';
    if (nv != null) return '$nv · ${dml ? 'DirectML' : 'CPU'}';
    if (dml) return 'GPU · DirectML';
    return providers.isEmpty ? 'IA: ${g('…', '...')}' : 'CPU';
  }

  void _paint() {
    final w = term.cols, h = term.rows;
    final lines = <Line>[];
    // cabecera
    final title = ' HERRERO · oficina técnica de estructuras metálicas ';
    final badge = ' ${avatarFace(_avatarState)} ${_gpuBadge()} ';
    final gap = math.max(1, w - textWidth(title) - textWidth(badge));
    lines.add(Line([Seg(title, St.header), Seg(' ' * gap, St.header), Seg(badge, St.header)]));
    // migas
    final crumbs = <(String, bool)>[
      ('Petición', screen == Screen.prompt),
      ('Lo que he entendido', screen == Screen.ficha),
      ('Resultado', screen == Screen.result),
      ('IA, GPU y sistema', screen == Screen.gpu),
      ('Proyectos', screen == Screen.projects),
      ('Catálogo', screen == Screen.catalog),
    ];
    final cl = Line();
    for (final (t, on) in crumbs) {
      cl.add(' $t ', on ? St.selected : St.dim);
      cl.add(' ');
    }
    lines.add(cl);
    lines.add(Line.of(term.hLine * w, St.dim));

    final bodyH = h - lines.length - 2;
    (int, int)? cursor;
    List<Line> body;
    switch (screen) {
      case Screen.prompt:
        final (b, c) = _bodyPrompt(w);
        body = b;
        if (c != null) cursor = (c.$1 + lines.length, c.$2);
      case Screen.ficha:
        body = _bodyFicha(w);
      case Screen.result:
        body = _bodyResult(w, bodyH);
      case Screen.gpu:
        body = _bodyGpu(w);
      case Screen.help:
        body = _bodyHelp(w);
      case Screen.projects:
        body = _bodyProjects(w);
      case Screen.catalog:
        final (b, c) = _bodyCatalog(w, bodyH);
        body = b;
        cursor = (c.$1 + lines.length, c.$2);
    }
    if (screen == Screen.ficha && editField != null) {
      final e = _editable(editField!);
      final label = '${e?['etiqueta'] ?? editField}: ';
      final fw = math.max(10, w - label.length - 4);
      final (vis, cur) = editInput.view(fw);
      body = [
        ...body.take(math.max(0, bodyH - 2)),
        Line(),
        Line([Seg(' $label', St.boldYellow), Seg(fit(vis, fw), St.inverse)]),
      ];
      cursor = (lines.length + body.length - 1, 1 + label.length + cur);
    }
    // desplazamiento (resultado y GPU)
    if ((screen == Screen.gpu || screen == Screen.projects) && body.length > bodyH) {
      if (screen == Screen.projects) scroll = math.max(0, projSel + 3 - bodyH);
      scroll = math.min(scroll, body.length - bodyH);
      body = body.sublist(scroll);
    }
    for (var i = 0; i < bodyH; i++) {
      lines.add(i < body.length ? body[i] : Line());
    }
    lines.add(Line.of(term.hLine * w, St.dim));
    if (_confirmReboot) {
      lines.add(Line.of(fit(' ¿Reiniciar con el escritorio (X11)? Arrancará así a partir de ahora (desde el escritorio '
          'se vuelve al modo terminal). s = sí · otra tecla = no', w), St.selected));
    } else {
      final foot = flash ?? _hints();
      lines.add(Line.of(fit(' $foot', w), flash != null ? St.boldYellow : St.bar));
    }
    term.draw(lines, cursor: cursor);
  }

  String _hints() {
    final lr = g('←→', '<->'), ud = g('↑↓', 'arriba/abajo'), sep = g(' · ', ' | ');
    return switch (screen) {
      Screen.prompt => ['Enter calcular', 'Tab ejemplo', '$ud historial', 'Ctrl+P proyectos', 'Ctrl+T catálogo', 'Ctrl+G IA', 'F1 ayuda', 'Ctrl+C salir'],
      Screen.ficha => editField != null
          ? ['Enter aplicar', if (editOptions.isNotEmpty) 'Tab opciones', 'Esc cancelar']
          : ['$ud dato', 'e corregir', '$lr tipología', 'Enter calcular', if (overrides.isNotEmpty || forced != null) 'b borrar cambios', 's saltar IA', 'Esc nueva'],
      Screen.result => ['$lr o 1-9 pestañas', '$ud RePág AvPág', 'e exportar todo', 'w guardar proyecto', 'n nueva', 'Esc ficha'],
      Screen.gpu => ['$lr motor', 'm modelos', 'p paquete CUDA', 'b prueba', 'i endpoint', if (bootModeSupported) 'r escritorio', 'Esc volver'],
      Screen.help => ['Esc volver'],
      Screen.projects => ['$ud elegir', 'Enter abrir', 'Esc volver'],
      Screen.catalog => ['escribe para buscar', '$ud RePág AvPág', 'Esc volver'],
    }.join(sep);
  }

  (List<Line>, (int, int)?) _bodyPrompt(int w) {
    final out = <Line>[
      Line(),
      Line.of(' Describe la estructura como se la contarías a un calderero:', St.bold),
      Line(),
    ];
    final fieldW = math.max(10, w - 6);
    final (vis, cur) = input.view(fieldW);
    out.add(Line([Seg(' ${term.arrow} ', St.boldYellow), Seg(fit(vis, fieldW), St.inverse)]));
    final cursorRow = out.length - 1;
    out.add(Line());
    out.add(Line.of(' Ejemplos (Tab los va poniendo):', St.dim));
    for (final e in _examples) {
      out.add(Line.of('   ${term.bullet} $e', St.dim));
    }
    out.add(Line());
    out.add(Line.of(' Tipos: naves, marquesinas, altillos, escaleras, pasarelas, barandillas, cerchas, torres,', St.dim));
    out.add(Line.of(' estanterías, cancelas, vallas, rejas, pórticos y postes.', St.dim));
    out.add(Line());
    final models = textModels.where((m) => m.installedIn(modelsDir)).length;
    out.add(Line.of(
        models == textModels.length
            ? ' IA local lista (comprensión y razonamiento) · motor: ${engine.label}'
            : ' IA local: faltan modelos (Ctrl+G y «m» para descargarlos); sin ellos se usan las reglas.',
        models == textModels.length ? St.green : St.yellow));
    final wk = packs.wake;
    if (wk != null && wk.state != GpuWakeState.notNvidia && !wk.ok) {
      out.add(Line.of(' ${wk.message}', St.yellow));
    }
    out.add(Line());
    out.add(Line.of(' Predimensionado orientativo: debe revisarlo y firmarlo un técnico competente.', St.dim));
    return (out, (cursorRow, 3 + cur));
  }

  List<Line> _bodyFicha(int w) {
    final out = <Line>[];
    final uu = u;
    if (uu == null) return out;
    for (final l in wrap('«$prompt»', w - 2)) {
      out.add(Line.of(' $l', St.dim));
    }
    out.add(Line());
    if (embedBusy) out.add(Line.of(' $_spinner Comprendiendo la petición con IA local (e5, ${lightEngine.label})${g('…', '...')}', St.cyan));
    if (llmBusy) {
      out.add(Line.of(' $_spinner Razonando con Qwen3 (${engine.label})${g('…', '...')} puedes calcular ya o saltar con «s».', St.cyan));
      if (partial.isNotEmpty) {
        for (final l in wrap(partial.replaceAll('\n', ' '), w - 6).take(2)) {
          out.add(Line.of('     $l', St.dim));
        }
      }
    }
    for (final i in aiInfo) {
      out.add(Line.of(' ${term.bullet} $i', St.dim));
    }
    if (aiError != null) out.add(Line.of(' ${term.bullet} $aiError', St.red));
    if (embedBusy || llmBusy || aiInfo.isNotEmpty || aiError != null) out.add(Line());

    final sel0 = fichaSel == 0 && editField == null;
    out.add(Line()
      ..add(sel0 ? '${term.arrow}Tipología  ' : ' Tipología  ', sel0 ? St.selected : St.bold)
      ..add(uu.type.label, St.boldWhite)
      ..add('  [${uu.typeSource.label}]', _srcStyle(uu.typeSource)));
    final alt = ranking.where((e) => e.$1 != uu.type).take(2).map((e) => e.$1.label).toList();
    if (alt.isNotEmpty) out.add(Line.of('            también podría ser: ${alt.join(', ')}', St.dim));
    out.add(Line());
    var row = 0;
    for (final (k, v, f) in fichaRows(uu)) {
      row++;
      final src = uu.sources[f];
      final sel = row == fichaSel;
      out.add(Line()
        ..add('${sel ? term.arrow : ' '}${fit(k, 26)}', sel ? St.selected : St.none)
        ..add(fit(v, math.max(10, w - 48)), St.bold)
        ..add('  [${(src ?? DataSource.assumed).label}]', _srcStyle(src)));
    }
    if (uu.notes.isNotEmpty) {
      out.add(Line());
      for (final n in uu.notes) {
        final ls = wrap(n, w - 5);
        for (var i = 0; i < ls.length; i++) {
          out.add(Line.of('${i == 0 ? ' ${term.bullet} ' : '   '}${ls[i]}', St.dim));
        }
      }
    }
    if (uu.flow.notes.isNotEmpty) {
      out.add(Line());
      out.add(Line.of(' Cómo he leído tu texto', St.bold));
      for (final step in FlowStep.values) {
        final ns = uu.flow.of(step);
        if (ns.isEmpty) continue;
        out.add(Line.of(' ${step.label}', St.dim));
        for (final n in ns) {
          final mark = switch (n.level) { FlowLevel.ok => '✓', FlowLevel.info => '·', FlowLevel.doubt => '?', FlowLevel.conflict => '!' };
          final style = switch (n.level) {
            FlowLevel.ok => St.green,
            FlowLevel.info => St.dim,
            FlowLevel.doubt => St.boldYellow,
            FlowLevel.conflict => St.boldRed,
          };
          final ls = wrap(n.text, w - 7);
          for (var i = 0; i < ls.length; i++) {
            out.add(Line.of('${i == 0 ? '   $mark ' : '     '}${ls[i]}', style));
          }
        }
      }
    }
    out.add(Line());
    out.add(Line()
      ..add(' Origen: ')
      ..add('de tu texto ', St.green)
      ..add('deducido ', St.cyan)
      ..add('leído por la IA ', St.magenta)
      ..add('valor habitual', St.dim));
    if (calcError != null) out.add(Line.of(' $calcError', St.boldRed));
    out.add(Line.of(' Enter: calcular la estructura', St.boldYellow));
    return out;
  }

  Line _bar(double eta, int width) {
    final n = (eta.clamp(0, 1.5) / 1.5 * width).round();
    final st = eta > 1 ? St.red : (eta > 0.8 ? St.yellow : St.green);
    return Line()
      ..add(term.blockFull * n, st)
      ..add(term.blockLight * (width - n), St.dim);
  }

  List<Line> _bodyResult(int w, int h) {
    final d = design;
    if (d == null) return [Line.of(' Sin resultado.')];
    final out = <Line>[];
    final tl = Line()..add(' ');
    for (var i = 0; i < _tabs.length; i++) {
      final name = w < 110 && i != tab ? _tabs[i].substring(0, math.min(5, _tabs[i].length)) : _tabs[i];
      tl.add(' ${i + 1} $name ', i == tab ? St.selected : St.none);
      tl.add(' ');
    }
    out.add(tl);
    out.add(Line());
    final content = switch (tab) {
      0 => _tabSummary(d, w),
      1 => _tabPieces(d, w),
      2 => _tabWelds(d, w),
      3 => _tabChecks(d, w),
      4 => _tabJoints(d, w),
      5 => _tabAssembly(d, w),
      6 => [for (final l in cutLines(d)) Line.of(' $l', l.startsWith('   ') ? St.dim : St.none)],
      7 => _tabBudget(w),
      _ => _tabNorms(d, w),
    };
    final room = h - out.length;
    if (content.length > room) {
      scroll = math.min(scroll, content.length - room);
      out.addAll(content.sublist(scroll, scroll + room));
    } else {
      scroll = 0;
      out.addAll(content);
    }
    return out;
  }

  List<Line> _tabSummary(Design d, int w) {
    final s = d.spec;
    final (ratio, unit) = d.steelRatio;
    final out = <Line>[
      Line()
        ..add(' ${s.type.label}', St.boldWhite)
        ..add('  ${dimsText(s)}', St.bold),
      Line.of(' ${s.grade.name} · ${s.finish}${s.type.hasRoof ? ' · cubierta ${s.roofing}' : ''}', St.dim),
      Line(),
      Line()
        ..add(' Acero        ', St.dim)
        ..add('${num1(d.steelKg, 0)} kg', St.boldWhite)
        ..add('  (${num1(ratio, 1)} $unit · perfiles ${num1(d.profilesKg, 0)} kg · chapas ${num1(d.platesKg, 0)} kg)'),
      Line()
        ..add(' Pintura      ', St.dim)
        ..add('${num1(d.paintM2, 1)} m²'),
      Line()
        ..add(' Soldadura    ', St.dim)
        ..add('${num1(d.weldMeters, 1)} m · consumible ${num1(d.consumableKg, 1)} kg'),
      Line()
        ..add(' Piezas       ', St.dim)
        ..add('${d.pieces.fold<int>(0, (a, p) => a + p.qty)} perfiles en ${d.pieces.length} marcas · '
            '${d.plates.fold<int>(0, (a, p) => a + p.qty)} chapas'),
      Line()
        ..add(' η máximo     ', St.dim)
        ..add('${num1(d.maxUtilization, 2)}  ', d.maxUtilization > 1 ? St.boldRed : St.boldGreen)
        ..segs.addAll(_bar(d.maxUtilization, 30).segs),
      Line(),
      Line.of(' Hipótesis', St.bold),
    ];
    for (final hyp in d.hypotheses) {
      final ls = wrap(hyp, w - 5);
      for (var i = 0; i < ls.length; i++) {
        out.add(Line.of('${i == 0 ? ' ${term.bullet} ' : '   '}${ls[i]}'));
      }
    }
    if (d.warnings.isNotEmpty) {
      out.add(Line());
      for (final wn in d.warnings) {
        for (final l in wrap('Aviso: $wn', w - 2)) {
          out.add(Line.of(' $l', St.yellow));
        }
      }
    }
    if (exported.isNotEmpty) {
      out.add(Line());
      out.add(Line.of(' Exportado:', St.bold));
      for (final p in exported) {
        out.add(Line.of('   $p', St.green));
      }
    }
    return out;
  }

  List<Line> _tabPieces(Design d, int w) {
    final descW = math.max(8, w - 56);
    final out = <Line>[
      Line.of(' ${fit('Marca', 7)}${fit('Ud.', 5, right: true)}  ${fit('Perfil', 16)}${fit('Long. mm', 9, right: true)}'
          '${fit('kg', 10, right: true)}  ${fit('Descripción', descW)}', St.bold),
    ];
    for (final p in d.pieces) {
      out.add(Line()
        ..add(' ${fit(p.mark, 7)}', St.boldCyan)
        ..add('${fit('${p.qty}', 5, right: true)}  ${fit(p.profile.name, 16)}'
            '${fit(p.lengthMm.toStringAsFixed(0), 9, right: true)}${fit(num1(p.totalKg, 1), 10, right: true)}  ')
        ..add(fit('${p.description}${p.cut == 'Escuadra' ? '' : ' · ${p.cut}'}', descW), St.dim));
    }
    out.add(Line.of(' ${fit('', 37)}${fit('Total', 9, right: true)}${fit(num1(d.profilesKg, 1), 10, right: true)}', St.bold));
    if (d.stock.isNotEmpty) {
      out.add(Line());
      out.add(Line.of(' Barras comerciales', St.bold));
      for (final st in d.stock) {
        out.add(Line.of('   ${fit(st.profile.name, 16)} ${st.bars} × ${num1(st.barLength / 1000, 1)} m'
            ' · merma ${num1(st.wastePct, 0)} %'));
      }
    }
    return out;
  }

  List<Line> _tabChecks(Design d, int w) {
    final out = <Line>[];
    for (final c in d.checks) {
      out.add(Line()
        ..add(' ${c.ok ? 'OK' : '!!'} ', c.ok ? St.boldGreen : St.boldRed)
        ..add('η ${fit(num1(c.utilization, 2), 5, right: true)} ')
        ..segs.addAll(_bar(c.utilization, 16).segs)
        ..add('  ${c.element}', St.bold)
        ..add(': ${c.description}'));
      for (final l in wrap(c.detail, w - 8)) {
        out.add(Line.of('       $l', St.dim));
      }
    }
    return out;
  }

  List<Line> _tabJoints(Design d, int w) {
    final out = <Line>[];
    if (d.plates.isNotEmpty) {
      out.add(Line.of(' Chapas', St.bold));
      for (final p in d.plates) {
        out.add(Line()
          ..add('   ${fit(p.mark, 7)}', St.boldCyan)
          ..add('${fit('${p.qty}', 4, right: true)} × ${fit('${p.w.toStringAsFixed(0)}×${p.h.toStringAsFixed(0)}×${p.t.toStringAsFixed(0)}', 16)}'
              '${fit(num1(p.totalKg, 1), 8, right: true)} kg  ')
          ..add(fit(p.description, math.max(8, w - 48)), St.dim));
      }
      out.add(Line());
    }
    if (d.bolts.isNotEmpty) {
      out.add(Line.of(' Tornillería', St.bold));
      for (final b in d.bolts) {
        out.add(Line.of('   ${fit('${b.qty}', 5, right: true)} × ${b.description} ${b.spec} — ${b.use}'));
      }
      out.add(Line());
    }
    if (d.welds.isNotEmpty) {
      out.add(Line.of(' Soldaduras', St.bold));
      for (final s in d.welds) {
        out.add(Line()
          ..add('   ${s.joint}', St.boldCyan)
          ..add(': ${s.type}, a = ${s.throat.toStringAsFixed(0)} mm, ${s.count} × ${s.lengthPerJoint.toStringAsFixed(0)} mm'
              ' (${num1(s.totalMeters, 1)} m)'));
        for (final l in wrap('${s.process} · ${s.position}${s.notes.isEmpty ? '' : ' · ${s.notes}'}', w - 7)) {
          out.add(Line.of('     $l', St.dim));
        }
      }
    }
    return out;
  }

  List<Line> _tabWelds(Design d, int w) {
    final dep = d.welds.fold<double>(0, (s, x) => s + x.depositedKg);
    final out = <Line>[
      Line()
        ..add(' Cordón total ', St.dim)
        ..add('${num1(d.weldMeters, 1)} m', St.boldWhite)
        ..add('   metal depositado ', St.dim)
        ..add('${num1(dep, 2)} kg', St.boldWhite)
        ..add('   consumible (≈65 %) ', St.dim)
        ..add('${num1(d.consumableKg, 1)} kg', St.boldWhite),
      Line(),
    ];
    for (final s in d.welds) {
      out.add(Line()
        ..add(' a${s.throat.toStringAsFixed(0)} ', St.selected)
        ..add(' ${s.joint}', St.boldCyan));
      for (final l in wrap('${s.type} · ${s.count} uniones × ${s.lengthPerJoint.toStringAsFixed(0)} mm = ${num1(s.totalMeters, 1)} m · '
          'consumible ${num1(s.consumableKg, 2)} kg · ${s.process} · ${s.position}${s.notes.isEmpty ? '' : ' · ${s.notes}'}', w - 6)) {
        out.add(Line.of('     $l', St.dim));
      }
    }
    out
      ..add(Line())
      ..add(Line.of(' Especificación general de soldadura', St.bold));
    for (final t in weldingGeneralSpec) {
      final ls = wrap(t, w - 5);
      for (var i = 0; i < ls.length; i++) {
        out.add(Line.of('${i == 0 ? ' ${term.bullet} ' : '   '}${ls[i]}'));
      }
    }
    return out;
  }

  List<Line> _tabBudget(int w) {
    final b = budget;
    if (b == null) return [Line.of(' Sin presupuesto.')];
    final out = <Line>[];
    for (final s in BudgetSection.values) {
      final ls = b.of(s).toList();
      if (ls.isEmpty) continue;
      out.add(Line()
        ..add(' ${s.label}', St.bold)
        ..add('  ${eur(b.subtotalOf(s))}', St.boldWhite));
      for (final l in ls) {
        out.add(Line()
          ..add('   ${fit(l.concept, math.max(12, w - 50))}')
          ..add(fit(num1(l.qty, 2), 10, right: true), St.dim)
          ..add(l.unitPrice == null ? fit('sin precio', 18, right: true) : fit('${num1(l.unitPrice!, 2)} ${l.unit.label}', 18, right: true),
              l.unitPrice == null ? St.yellow : St.none)
          ..add(fit(l.total == null ? '—' : eur(l.total!), 16, right: true), St.bold));
      }
      out.add(Line());
    }
    out
      ..add(Line.of(' Coste directo ${eur(b.direct)} · margen ${num1(b.rates.marginPct, 0)} % ${eur(b.margin)}'))
      ..add(Line()
        ..add(' Base ${eur(b.base)} · IVA ${num1(b.rates.vatPct, 0)} % ${eur(b.vat)} · ')
        ..add('TOTAL ${eur(b.total)}', St.boldGreen));
    if (!b.complete) {
      out.add(Line.of(' ${b.missing.length} partidas sin precio: los precios se meten en la app (Precios) y se usan aquí.', St.yellow));
    }
    return out;
  }

  List<Line> _bodyProjects(int w) {
    final out = <Line>[Line.of(' Proyectos guardados (los mismos que en la app) · ${herreroDatosDir()}', St.dim), Line()];
    if (projList.isEmpty) {
      out.add(Line.of(' Todavía no hay proyectos. Calcula una estructura y pulsa «w» en el resultado.'));
      return out;
    }
    for (var i = 0; i < projList.length; i++) {
      final p = projList[i];
      final sel = i == projSel;
      out.add(Line()
        ..add(sel ? ' ${term.arrow} ' : '   ', sel ? St.selected : St.none)
        ..add(fit(p.name, 30), sel ? St.selected : St.bold)
        ..add(' ${fit('${p.type} ${p.dims}', math.max(10, w - 74))}', St.dim)
        ..add(fit('${num1(p.kg, 0)} kg', 10, right: true))
        ..add(fit(p.budget == null ? '' : eur(p.budget!), 14, right: true), St.green)
        ..add('  ${fit(p.status.name, 12)}', St.dim));
    }
    return out;
  }

  (List<Line>, (int, int)) _bodyCatalog(int w, int h) {
    final fieldW = math.max(10, w - 6);
    final (vis, cur) = catInput.view(fieldW);
    final head = <Line>[
      Line.of(' Prontuario de perfiles: busca por serie (IPE, tubo, angular…), designación (HEA 200) o medidas (80x40)', St.dim),
      Line([Seg(' ${term.arrow} ', St.boldYellow), Seg(fit(vis, fieldW), St.inverse)]),
      Line(),
    ];
    final lines = catalogLines(catInput.text, maxPerSeries: catInput.text.trim().isEmpty ? 4 : 1 << 30);
    final room = math.max(1, h - head.length);
    scroll = math.min(scroll, math.max(0, lines.length - room));
    final body = [
      for (final l in lines.skip(scroll).take(room))
        Line.of(' $l', l.startsWith('## ') ? St.boldCyan : (l.startsWith('  ') ? St.none : St.dim))
    ];
    return ([...head, ...body], (1, 3 + cur));
  }

  List<Line> _tabAssembly(Design d, int w) {
    final out = <Line>[];
    for (var i = 0; i < d.assembly.length; i++) {
      final ls = wrap(d.assembly[i], w - 7);
      for (var j = 0; j < ls.length; j++) {
        out.add(Line()
          ..add(j == 0 ? fit(' ${i + 1}.', 5, right: true) : '     ', St.boldCyan)
          ..add(' ${ls[j]}'));
      }
    }
    return out;
  }

  List<Line> _tabNorms(Design d, int w) {
    final out = <Line>[];
    for (final n in d.norms) {
      out.add(Line()
        ..add(' ${n.code}', St.boldCyan)
        ..add(' — ${n.title}', St.bold));
      for (final l in wrap(n.summary, w - 4)) {
        out.add(Line.of('   $l', St.dim));
      }
    }
    if (out.isEmpty) out.add(Line.of(' Sin normativa específica.', St.dim));
    return out;
  }

  Line _progress(int done, int total, int width) {
    final f = total <= 0 ? 0.0 : (done / total).clamp(0.0, 1.0);
    final n = (f * width).round();
    return Line()
      ..add('   ')
      ..add(term.blockFull * n, St.cyan)
      ..add(term.blockLight * (width - n), St.dim)
      ..add(' ${(f * 100).toStringAsFixed(0)} % de ${_mb(total)}');
  }

  String _mb(int b) => b >= 1 << 30 ? '${num1(b / (1 << 30), 2)} GB' : '${num1(b / (1 << 20), 0)} MB';

  List<Line> _bodyGpu(int w) {
    final out = <Line>[
      Line.of(' Endpoint de IA (FreeLLMAPI, Infinito u otro compatible con OpenAI)', St.bold),
      Line()
        ..add('   ${tai.remoteLabel}', tai.remote.enabled ? St.boldGreen : St.dim)
        ..add('  «i» cambia: el de la app → FreeLLMAPI integrado → ninguno · una URL: herrero-tui --endpoint URL', St.dim),
      Line(),
      Line.of(' Gráficas', St.bold),
    ];
    if (packs.gpus.isEmpty && packs.nvidia.isEmpty) out.add(Line.of('   (detectando${g('…', '...')})', St.dim));
    for (final g in packs.gpus) {
      out.add(Line.of('   ${term.bullet} $g'));
    }
    for (final n in packs.nvidia) {
      out.add(Line.of('   ${term.bullet} $n · controlador ${n.driver}', St.green));
    }
    final wk = packs.wake;
    if (wk != null && wk.state != GpuWakeState.notNvidia) {
      out.add(Line());
      out.add(Line.of(' Arranque de la gráfica NVIDIA', St.bold));
      for (final l in wrap(wk.message, w - 4)) {
        out.add(Line.of('   $l', wk.ok ? St.green : St.yellow));
      }
      if (wk.fix.isNotEmpty) {
        out.add(Line.of('   Para arreglarlo, en otra consola (Ctrl+Alt+F2):', St.dim));
        for (final f in wk.fix) {
          out.add(Line.of('     $f', St.cyan));
        }
      }
    }
    out.add(Line());
    out.add(Line.of(' ONNX Runtime', St.bold));
    final rt = loadedRuntimeId();
    out.add(Line.of(
        '   Cargado: ${rt == null ? 'todavía no' : rt.isEmpty ? 'el de serie' : 'paquete $rt (${GpuPackStore.dirFor(rt)})'}'));
    if (providers.isNotEmpty) out.add(Line.of('   Proveedores: ${providers.join(', ')}', St.dim));
    if (ortError != null) {
      for (final l in wrap('Error: $ortError', w - 4)) {
        out.add(Line.of('   $l', St.red));
      }
    }
    out.add(Line());
    final el = Line()..add(' Motor  ', St.bold);
    for (final e in enginesForPlatform()) {
      el.add(' ${e.label} ', e == engine ? St.selected : St.none);
      el.add(' ');
    }
    out.add(el);
    for (final l in wrap(engine.help, w - 4)) {
      out.add(Line.of('   $l', St.dim));
    }
    if (packs.needsRestart(engine)) {
      out.add(Line.of('   Sal y vuelve a abrir Herrero para cambiar de motor (ya está cargado otro).', St.yellow));
    }
    for (final p in gpuPacks) {
      out.add(Line());
      final st = packs.status[p.id];
      final state = st?.state ?? (packs.installed(p.id) ? DlState.installed : DlState.notInstalled);
      out.add(Line()
        ..add(' Paquete ${p.name}  ', St.bold)
        ..add(switch (state) {
          DlState.installed => 'instalado',
          DlState.downloading => 'descargando${g('…', '...')}',
          DlState.verifying => 'comprobando y descomprimiendo${g('…', '...')}',
          DlState.error => 'error',
          DlState.notInstalled => 'no instalado (${_mb(packs.sizeOf(p))}) · «p» para instalarlo',
        }, state == DlState.installed ? St.green : (state == DlState.error ? St.red : St.yellow)));
      if (state == DlState.downloading && st != null) out.add(_progress(st.bytesDone, st.bytesTotal, 30));
      if (state == DlState.error && st?.error != null) {
        for (final l in wrap(st!.error!, w - 4)) {
          out.add(Line.of('   $l', St.red));
        }
      }
    }
    out.add(Line());
    out.add(Line.of(' Modelos de IA  ($modelsDir)', St.bold));
    for (final m in textModels) {
      final dl = modelDl[m.id];
      final ok = m.installedIn(modelsDir);
      out.add(Line()
        ..add('   ${ok ? 'OK' : '--'} ', ok ? St.boldGreen : St.yellow)
        ..add(m.name)
        ..add('  ${m.summary}', St.dim));
      if (!ok && dl != null) {
        if (dl.$3 != null) {
          out.add(Line.of('      ${dl.$3}', St.red));
        } else {
          out.add(_progress(dl.$1, dl.$2, 30));
        }
      }
    }
    if (!textModels.every((m) => m.installedIn(modelsDir))) {
      out.add(Line.of('   «m» para descargar los que faltan (de GitHub, con SHA-256).', St.dim));
    }
    out.add(Line());
    out.add(Line()
      ..add(' Prueba de velocidad (Qwen3)', St.bold)
      ..add(benchBusy ? '  $_spinner midiendo${g('…', '...')}' : '  «b» para medir', St.dim));
    for (final b in _bench) {
      out.add(Line()
        ..add('   ${fit(b.label, 18)}', St.bold)
        ..add('${fit(num1(b.tps, 1), 7, right: true)} tok/s', St.boldGreen)
        ..add('  ${b.tokens} tokens en ${num1(b.time.inMilliseconds / 1000, 2)} s · ejecutado con ${b.ep}', St.dim));
    }
    if (_bench.length > 1 && _bench.last.tps > 0) {
      out.add(Line.of('   ${num1(_bench.first.tps / _bench.last.tps, 1)}× más rápido que la CPU', St.boldCyan));
    }
    if (benchError != null) out.add(Line.of('   $benchError', St.red));
    if (bootModeSupported) {
      out.add(Line());
      out.add(Line.of(' Sistema', St.bold));
      out.add(Line.of('   Arranque: ${bootMode == null ? 'desconocido' : bootMode!.label}'));
      out.add(Line()
        ..add('   «r» (o Ctrl+R) ', St.boldYellow)
        ..add(desktopInstalled
            ? 'reinicia con el escritorio (X11). Desde la app de escritorio se vuelve al modo terminal.'
            : 'no disponible: no hay escritorio instalado.'));
    }
    return out;
  }

  List<Line> _bodyHelp(int w) {
    final t = <String>[
      'Herrero en la terminal',
      '',
      'Escribe la estructura en lenguaje natural («nave de 20 x 10 m en León»). Herrero',
      'la entiende (reglas + IA local), te enseña la ficha con el origen de cada dato y',
      'calcula el predimensionado según CTE DB-SE-A / Eurocódigo 3.',
      '',
      'Teclas',
      '  Ctrl+G / F2   IA y GPU: motor (CUDA o CPU), modelos, paquete CUDA, prueba, endpoint de IA',
      '  Ctrl+P / F3   proyectos guardados (los mismos que la app)',
      '  Ctrl+T / F4   catálogo de perfiles (prontuario)',
      '  F1 / ?        esta ayuda',
      '  Ctrl+R        reiniciar con el escritorio (X11)',
      '  Ctrl+C        salir',
      '  En la ficha: ${g('↑↓', 'arriba/abajo')} elige un dato, «e» lo corrige (Tab: opciones), ${g('←→', '<->')} cambia la tipología.',
      '  En el resultado: ${g('←→', '<->')} o 1-9 pestañas, ${g('↑↓', 'arriba/abajo')}, RePág, AvPág; «w» guarda el proyecto;',
      '  «e» exporta a $exportDir: proyecto y apartados en PDF, planos (PDF A3, plotter',
      '  y DXF), modelo 3D (DXF y SketchUp .dae), render PNG, isométrica SVG, despiece,',
      '  presupuesto, plan de corte y memoria.',
      '',
      'Sin escritorio (modo texto) la IA usa la gráfica NVIDIA entera: Herrero la',
      'despierta al arrancar. Sin modelos de IA funciona igual, solo con las reglas.',
      '',
      'Desde la línea de órdenes: herrero-tui --ayuda',
    ];
    return [for (final l in t) Line.of(' $l', l == t.first || l == 'Teclas' ? St.bold : St.none)];
  }
}
