// Herrero en la terminal (TUI). Funciona sin escritorio, en la consola de texto de Linux,
// y usa la gráfica NVIDIA con CUDA para la IA local si está el paquete CUDA.
//
// Compilar:  scripts/build_tui.sh build/linux/x64/release/bundle/herrero-tui
// (junto a la app de Linux, en la carpeta del bundle, para que encuentre lib/).
import 'dart:async';
import 'dart:ffi' as ffi;
import 'dart:io';

import 'package:herrero/ai/comprehension_core.dart';
import 'package:herrero/avatar/avatar_motion.dart';
import 'package:herrero/avatar/avatar_pack.dart';
import 'package:herrero/ai/download.dart';
import 'package:herrero/ai/knowledge_files.dart';
import 'package:herrero/ai/ort_core.dart';
import 'package:herrero/ai/remote_core.dart';
import 'package:herrero/engine/budget.dart';
import 'package:herrero/engine/designer.dart';
import 'package:herrero/engine/model.dart';
import 'package:herrero/engine/understanding.dart';
import 'package:herrero/tui/ai_bridge.dart';
import 'package:herrero/tui/app.dart';
import 'package:herrero/tui/headless.dart';
import 'package:herrero/tui/win_console.dart';
import 'package:herrero/tui/server.dart';
import 'package:herrero/tui/support.dart';
import 'package:herrero/tui/term.dart';
import 'package:onnxruntime/onnxruntime.dart';

const _help = '''
Herrero · oficina técnica de estructuras metálicas (terminal)

Uso:
  herrero-tui                          abre la TUI interactiva
  herrero-tui --calcular "TEXTO"       calcula y escribe el resultado (sin TUI)
      --sin-ia                         solo reglas, sin modelos de IA
      --tipo TIPOLOGÍA                 fuerza la tipología (nave, marquesina, escalera…)
      --dato CAMPO=VALOR               corrige un dato de la ficha (se puede repetir):
                                       length, width, height, levels, liveLoad (kg/m²),
                                       roofing, grade, finish, variant, city, site, use
      --exportar [CARPETA]             guarda proyecto y apartados en PDF, planos (PDF A3,
                                       plotter y DXF), modelo 3D (DXF y SketchUp .dae),
                                       render PNG, isométrica SVG, despiece y presupuesto
                                       CSV, plan de corte y memoria
      --guardar [NOMBRE]               lo guarda en Proyectos (los mismos que la app)
  herrero-tui --proyectos              lista los proyectos guardados
  herrero-tui --abrir ID               recalcula un proyecto guardado (admite --exportar)
  herrero-tui --catalogo [TEXTO]       prontuario de perfiles (HEA 200, tubo, 80x40…)
  herrero-tui --servidor               servidor web y API para usarlo desde otros equipos
      --puerto N                       puerto (8080)
      --escuchar IP                    dirección (127.0.0.1; 0.0.0.0 para toda la red)
      --clave CLAVE                    pide esta clave (o HERRERO_CLAVE)
  herrero-tui --endpoint URL|integrado|app|no
                                       endpoint de IA (FreeLLMAPI, Infinito u otro OpenAI):
      --api-key CLAVE --modelo NOMBRE  su clave y su modelo (auto por defecto)
  herrero-tui --leer-libro FICHERO...  lee libros o documentos (txt, doc, docx, pdf, xls, xlsx, epub…) y aprende
  herrero-tui --copia-conocimientos [FICHERO]
                                       guarda una copia de lo aprendido (libros y fichas confirmadas)
  herrero-tui --restaurar-conocimientos FICHERO
                                       junta una copia de conocimientos con lo que ya hay
  herrero-tui --avatares               avatares animados de la IA (los de la app y los de Infinito)
  herrero-tui --importar-avatar FICHERO...
                                       importa paquetes de Infinito Avatares (.zip, o la imagen y los clips)
  herrero-tui --gpu                    diagnóstico de la gráfica, CUDA y ONNX Runtime
  herrero-tui --descargar-modelos      descarga los modelos de comprensión y razonamiento
  herrero-tui --descargar-cuda CARPETA descarga los ficheros del paquete CUDA (sin instalar)
  herrero-tui --instalar-cuda [--desde CARPETA]
                                       instala el paquete CUDA (desde CARPETA: sin conexión)

Opciones:
  --motor auto|cuda|cpu                motor de la IA (se recuerda)
  --modelos CARPETA                    carpeta de los modelos (o HERRERO_MODELOS)
  --ascii                              sin caracteres de dibujo (fuentes de consola básicas)
  --ayuda                              esta ayuda
''';

String? _opt(List<String> a, String name) {
  final i = a.indexOf(name);
  if (i < 0 || i + 1 >= a.length || a[i + 1].startsWith('--')) return null;
  return a[i + 1];
}

/// Sale sin pasar por los destructores de las bibliotecas nativas: el proveedor CUDA de
/// ONNX Runtime puede romperse al descargarse (p. ej. si la gráfica no arrancó), y eso
/// mostraría «Violación de segmento» al salir de la TUI.
Future<Never> _exitNow(int code) async {
  await stdout.flush();
  await stderr.flush();
  if (Platform.isLinux || Platform.isMacOS) {
    try {
      ffi.DynamicLibrary.process()
          .lookupFunction<ffi.Void Function(ffi.Int32), void Function(int)>('_exit')(code);
    } catch (_) {}
  }
  exit(code);
}

Future<void> main(List<String> args) async {
  if (Platform.isWindows) WinConsole.instance.utf8Output();
  await _main(args);
  await _exitNow(exitCode);
}

Future<void> _main(List<String> args) async {
  if (args.contains('--ayuda') || args.contains('--help') || args.contains('-h')) {
    stdout.write(_help);
    return;
  }
  final modelsDir = reasonModelsDir(_opt(args, '--modelos'));
  final engineArg = _opt(args, '--motor');
  var engine = TuiSettings.loadEngine() ?? AiEngine.auto;
  if (engineArg != null) {
    final e = {'auto': AiEngine.auto, 'cuda': AiEngine.cuda, 'cpu': AiEngine.cpu}[engineArg];
    if (e == null) {
      stderr.writeln('Motor desconocido: $engineArg (auto, cuda o cpu)');
      exitCode = 2;
      return;
    }
    engine = e;
    TuiSettings.saveEngine(engine);
  }
  if (!enginesForPlatform().contains(engine)) engine = AiEngine.auto;

  // lo aprendido (la misma carpeta que la app de escritorio)
  final kf = KnowledgeFiles(() async => Directory(herreroDataDir()));
  try {
    await kf.load();
  } catch (_) {}
  if (args.contains('--leer-libro') || args.contains('--copia-conocimientos') || args.contains('--restaurar-conocimientos')) {
    exitCode = await _knowledge(kf, args);
    return;
  }
  if (args.contains('--avatares') || args.contains('--importar-avatar')) {
    exitCode = await _avatars(args);
    return;
  }
  if (args.contains('--gpu')) {
    exitCode = await _gpu(engine);
    return;
  }
  loadCutSettingsFromApp();
  if (args.contains('--endpoint')) {
    exitCode = await _endpoint(args);
    if (exitCode != 0 || args.length == args.indexOf('--endpoint') + 2 && !args.contains('--calcular')) return;
  }
  if (args.contains('--catalogo')) {
    stdout.writeln(catalogLines(_opt(args, '--catalogo') ?? '').join('\n'));
    return;
  }
  if (args.contains('--proyectos')) {
    final list = projectStore().list();
    if (list.isEmpty) stdout.writeln('Sin proyectos guardados en ${herreroDatosDir()}');
    for (final p in list) {
      stdout.writeln('${p.id}  ${p.name}  ·  ${p.type} ${p.dims}  ·  ${num1(p.kg, 0)} kg'
          '${p.budget == null ? '' : '  ·  ${eur(p.budget!)}'}  ·  ${p.status.name}${p.client.isEmpty ? '' : '  ·  ${p.client}'}');
    }
    return;
  }
  if (args.contains('--abrir')) {
    final id = _opt(args, '--abrir');
    final r = id == null ? null : projectStore().load(id);
    if (r == null) {
      stderr.writeln('No existe el proyecto ${id ?? ''} (mira la lista con --proyectos)');
      exitCode = 1;
      return;
    }
    final d = designFromSpec(r.spec, r.prompt);
    final b = budgetFor(d, project: ProjectBudgetSettings.fromJson(r.budget));
    stdout.writeln('Proyecto: ${r.name}${r.client.isEmpty ? '' : ' · ${r.client}'}${r.site.isEmpty ? '' : ' · ${r.site}'}');
    stdout.write(plainReport(understand(r.prompt), d, budget: b));
    if (args.contains('--exportar')) {
      for (final p in await exportAll(d, _opt(args, '--exportar') ?? defaultExportDir(), budget: b)) {
        stdout.writeln('Exportado: $p');
      }
    }
    return;
  }
  if (args.contains('--servidor')) {
    exitCode = await _serve(args, modelsDir, engine);
    return;
  }
  if (args.contains('--descargar-modelos')) {
    exitCode = await _downloadModels(modelsDir);
    return;
  }
  if (args.contains('--descargar-cuda')) {
    final dir = _opt(args, '--descargar-cuda');
    if (dir == null) {
      stderr.writeln('Falta la carpeta: --descargar-cuda CARPETA');
      exitCode = 2;
      return;
    }
    exitCode = await _downloadCuda(dir);
    return;
  }
  if (args.contains('--instalar-cuda')) {
    exitCode = await _installCuda(_opt(args, '--desde'), engine);
    return;
  }
  final text = _opt(args, '--calcular');
  if (args.contains('--calcular')) {
    if (text == null) {
      stderr.writeln('Falta el texto: --calcular "nave de 20 x 10 m en León"');
      exitCode = 2;
      return;
    }
    final overrides = <String, Object>{};
    for (var i = 0; i < args.length - 1; i++) {
      if (args[i] != '--dato') continue;
      final kv = args[i + 1];
      final eq = kv.indexOf('=');
      final v = eq < 0 ? null : parseFichaValue(kv.substring(0, eq).trim(), kv.substring(eq + 1));
      if (v == null) {
        stderr.writeln('Dato no válido: $kv (CAMPO=VALOR, p. ej. height=3,5)');
        exitCode = 2;
        return;
      }
      overrides[kv.substring(0, eq).trim()] = v;
    }
    final tipo = _opt(args, '--tipo');
    StructureType? forced;
    if (tipo != null) {
      forced = StructureType.values.where((t) => t.name == tipo || normalizeLabel(t.label) == normalizeLabel(tipo)).firstOrNull;
      if (forced == null) {
        stderr.writeln('Tipología desconocida: $tipo (${StructureType.values.map((t) => t.name).join(', ')})');
        exitCode = 2;
        return;
      }
    }
    exitCode = await _calc(text, modelsDir, engine,
        ai: !args.contains('--sin-ia'),
        overrides: overrides,
        forced: forced,
        save: args.contains('--guardar') ? (_opt(args, '--guardar') ?? '') : null,
        export: args.contains('--exportar') ? (_opt(args, '--exportar') ?? defaultExportDir()) : null);
    return;
  }

  if (!stdin.hasTerminal || !stdout.hasTerminal) {
    stderr.writeln('La TUI necesita una terminal. Para usarlo en guiones: herrero-tui --calcular "TEXTO"');
    exitCode = 2;
    return;
  }
  ortLog = (_) {}; // nada de mensajes sueltos sobre la pantalla
  final term = Terminal(ascii: args.contains('--ascii'));
  final app = TuiApp(term, modelsDir: modelsDir, engine: engine);
  try {
    await app.run();
  } catch (e, st) {
    term.stop();
    stderr.writeln('Error: $e\n$st');
    exitCode = 1;
  }
}

Future<int> _gpu(AiEngine engine) async {
  final packs = GpuPackStore();
  await packs.load();
  packs.syncRuntime(engine);
  stdout.writeln('Sistema: ${Platform.operatingSystem} ${Platform.operatingSystemVersion}');
  stdout.writeln('Gráficas: ${packs.gpus.isEmpty ? '(ninguna detectada)' : packs.gpus.join(' · ')}');
  for (final n in packs.nvidia) {
    stdout.writeln('NVIDIA: $n · controlador ${n.driver}');
  }
  final wk = packs.wake;
  if (wk != null) {
    stdout.writeln('Arranque NVIDIA: ${wk.message} (${wk.time.inMilliseconds} ms)');
    for (final f in wk.fix) {
      stdout.writeln('  arreglo: $f');
    }
  }
  stdout.writeln('Motor elegido: ${engine.label}');
  for (final p in gpuPacks) {
    stdout.writeln('Paquete ${p.name}: ${packs.installed(p.id) ? 'instalado en ${GpuPackStore.dirFor(p.id)}' : 'no instalado'}');
  }
  try {
    OrtEnv.instance.init();
    final pr = ortProviders();
    final rt = loadedRuntimeId();
    stdout.writeln('ONNX Runtime: ${rt == null || rt.isEmpty ? 'el de serie' : 'paquete $rt'} · ${pr.join(', ')}');
    final cuda = pr.contains(OrtEp.cuda.ortName);
    if (Platform.isLinux && wk != null && wk.state != GpuWakeState.notNvidia) {
      if (!cuda) stdout.writeln('CUDA no disponible: instala el paquete con  herrero-tui --instalar-cuda');
      return wk.ok && cuda ? 0 : 1;
    }
  } catch (e) {
    stdout.writeln('ONNX Runtime no se pudo cargar: $e');
    return 1;
  }
  return 0;
}

void Function(int, int) _printer(String label) {
  var last = -1;
  return (done, total) {
    final pc = total <= 0 ? 0 : done * 100 ~/ total;
    if (pc != last && (pc % 5 == 0 || pc == 100)) {
      last = pc;
      stdout.write('\r$label ${pc.toString().padLeft(3)} % de ${(total / (1 << 20)).toStringAsFixed(0)} MB');
    }
  };
}

Future<int> _downloadModels(String dir) async {
  var rc = 0;
  for (final m in textModels) {
    if (m.installedIn(dir)) {
      stdout.writeln('${m.name}: ya instalado');
      continue;
    }
    try {
      await downloadTextModel(m, dir, _printer(m.name));
      stdout.writeln('\n${m.name}: instalado en $dir');
    } catch (e) {
      stdout.writeln('\n${m.name}: ${friendlyDownloadError(e)}');
      rc = 1;
    }
  }
  return rc;
}

GpuPack? get _cudaPack => gpuPacks.where((p) => p.id == 'cuda').firstOrNull;

Future<int> _downloadCuda(String dir) async {
  final p = _cudaPack;
  if (p == null) {
    stderr.writeln('No hay paquete CUDA para este sistema.');
    return 1;
  }
  Directory(dir).createSync(recursive: true);
  for (final f in [...p.files, ...p.vendorFiles]) {
    final target = File('$dir${Platform.pathSeparator}${f.name}');
    if (target.existsSync() && target.lengthSync() == f.size) {
      stdout.writeln('${f.name}: ya descargado');
      continue;
    }
    final pr = _printer(f.name);
    try {
      await downloadVerified(f.url, target, f.size, f.sha256, (got) => pr(got, f.size), () => false);
      stdout.writeln('\n${f.name}: listo');
    } catch (e) {
      stdout.writeln('\n${f.name}: ${friendlyDownloadError(e)}');
      return 1;
    }
  }
  return 0;
}

Future<int> _installCuda(String? from, AiEngine engine) async {
  final p = _cudaPack;
  if (p == null) {
    stderr.writeln('No hay paquete CUDA para este sistema.');
    return 1;
  }
  final packs = GpuPackStore();
  await packs.load();
  if (packs.installed('cuda')) {
    stdout.writeln('El paquete CUDA ya está instalado en ${GpuPackStore.dirFor('cuda')}');
  } else {
    if (from != null) {
      // sin conexión: los ficheros ya descargados van a la carpeta de descargas, donde
      // la instalación los da por buenos y no los vuelve a pedir
      final dl = Directory('${GpuPackStore.base}${Platform.pathSeparator}_descargas')..createSync(recursive: true);
      for (final f in packs.filesFor(p)) {
        final src = File('$from${Platform.pathSeparator}${f.name}');
        if (!src.existsSync() || src.lengthSync() != f.size) {
          stderr.writeln('Falta ${f.name} en $from (o está incompleto).');
          return 1;
        }
        stdout.writeln('Comprobando ${f.name}…');
        if (!await verifySha256(src.path, f.sha256)) {
          stderr.writeln('${f.name} está dañado (SHA-256 incorrecto).');
          return 1;
        }
        src.copySync('${dl.path}${Platform.pathSeparator}${f.name}');
      }
    }
    final done = Completer<void>();
    var last = -1;
    packs.addListener(() {
      final st = packs.status['cuda'];
      if (st == null) return;
      if (st.state == DlState.verifying && last != -2) {
        last = -2;
        stdout.writeln('\nDescomprimiendo…');
      } else if (st.state == DlState.downloading) {
        final pc = (st.progress * 100).floor();
        if (pc != last && pc % 5 == 0) {
          last = pc;
          stdout.write('\rDescargando ${pc.toString().padLeft(3)} %');
        }
      }
    });
    unawaited(packs.install(p).then((_) => done.complete()));
    await done.future;
    final st = packs.status['cuda']!;
    if (st.state != DlState.installed) {
      stderr.writeln('\nNo se pudo instalar: ${st.error}');
      return 1;
    }
    stdout.writeln('\nPaquete CUDA instalado en ${GpuPackStore.dirFor('cuda')}');
  }
  packs.syncRuntime(engine == AiEngine.cpu ? AiEngine.cpu : engine);
  if (engine == AiEngine.cpu) stdout.writeln('Aviso: el motor elegido es «Solo CPU» (cámbialo con --motor auto).');
  return 0;
}

Future<int> _calc(String text, String modelsDir, AiEngine engine,
    {required bool ai, String? export, String? save, Map<String, Object> overrides = const {}, StructureType? forced}) async {
  var u = understand(text, forceType: forced, overrides: overrides);
  if (ai) {
    final tai = TuiAi(ComprehensionEngine(modelsDir));
    final packs = GpuPackStore();
    await packs.load();
    packs.syncRuntime(engine);
    final threads = (Platform.numberOfProcessors - 1).clamp(1, 8).toInt();
    try {
      var ranking = const <(StructureType, double)>[];
      if (tai.canRank) {
        final (rk, who) = await tai.rank(text, threads: threads.clamp(1, 4).toInt(), engine: engine == AiEngine.auto ? AiEngine.cpu : engine);
        ranking = rk;
        if (who.isNotEmpty) stderr.writeln('IA: tipología con $who');
      }
      u = understand(text, ranking: ranking, forceType: forced, overrides: overrides);
      if (tai.canReason) {
        final r = await (await tai.read(text, u.type, (_) {}, threads: threads, engine: engine)).future;
        stderr.writeln('IA: ficha en ${(r.time.inMilliseconds / 1000).toStringAsFixed(1)} s con ${r.engineLabel}');
        u = understand(text, ranking: ranking, llm: parseLlmJson(r.text, llmSeed(u.type)), forceType: forced, overrides: overrides);
      }
    } catch (e) {
      stderr.writeln('IA no disponible ($e); se usan las reglas.');
    }
  }
  final d = designFromSpec(u.spec, text);
  final b = budgetFor(d);
  stdout.write(plainReport(u, d, budget: b));
  if (save != null) {
    final r = saveProject(d, name: save.trim().isEmpty ? null : save.trim(), budget: b);
    stdout.writeln('Guardado en Proyectos: ${r.name} (${r.id})');
  }
  if (export != null) {
    for (final p in await exportAll(d, export, budget: b)) {
      stdout.writeln('Exportado: $p');
    }
  }
  return 0;
}

/// «Leer libro», copia y restauración de lo aprendido desde la línea de órdenes.
Future<int> _knowledge(KnowledgeFiles kf, List<String> args) async {
  if (args.contains('--leer-libro')) {
    final files = args.skip(args.indexOf('--leer-libro') + 1).takeWhile((a) => !a.startsWith('--')).toList();
    if (files.isEmpty) {
      stderr.writeln('Falta el fichero: --leer-libro manual.pdf');
      return 2;
    }
    var code = 0;
    for (final f in files) {
      try {
        final l = await kf.readBook(await File(f).readAsBytes(), f);
        stdout.writeln('Aprendido: ${l.summary}');
        for (final w in l.info.warnings) {
          stdout.writeln('  Aviso: $w');
        }
      } catch (e) {
        stderr.writeln('No se pudo leer $f: $e');
        code = 1;
      }
    }
    return code;
  }
  if (args.contains('--copia-conocimientos')) {
    final (bytes, name) = await kf.exportBackup();
    final out = File(_opt(args, '--copia-conocimientos') ?? '${defaultExportDir()}${Platform.pathSeparator}$name');
    await out.parent.create(recursive: true);
    await out.writeAsBytes(bytes);
    stdout.writeln('Copia guardada en ${out.path}');
    return 0;
  }
  final from = _opt(args, '--restaurar-conocimientos');
  if (from == null) {
    stderr.writeln('Falta el fichero: --restaurar-conocimientos copia.json');
    return 2;
  }
  try {
    stdout.writeln('Copia restaurada: ${await kf.restore(await File(from).readAsBytes())}');
    return 0;
  } catch (e) {
    stderr.writeln('No se pudo restaurar: $e');
    return 1;
  }
}

String normalizeLabel(String s) => s.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();

/// --endpoint: guarda el endpoint de IA de la TUI (tui.json).
Future<int> _endpoint(List<String> args) async {
  final v = _opt(args, '--endpoint');
  if (v == null) {
    stdout.writeln('Endpoint de IA: ${TuiAi(ComprehensionEngine('.')).remoteLabel}');
    return 0;
  }
  switch (v) {
    case 'no' || 'off':
      saveRemoteSettings(const RemoteLlmSettings(enabled: false));
      stdout.writeln('Endpoint de IA desactivado: solo IA local.');
    case 'app':
      saveRemoteSettings(null);
      stdout.writeln('Se usa el endpoint de Ajustes de la app: ${TuiAi(ComprehensionEngine('.')).remoteLabel}');
    case 'integrado':
      saveRemoteSettings(const RemoteLlmSettings(enabled: true, embedded: true));
      stdout.writeln('Endpoint de IA: FreeLLMAPI integrado (arranca junto al programa).');
    case 'infinito':
      final found = await detectInfinito();
      final e = found.isEmpty ? null : found.first;
      saveRemoteSettings(RemoteLlmSettings(enabled: true, embedded: false, baseUrl: e?.baseUrl ?? infinitoGateway, apiKey: e?.apiKey ?? ''));
      stdout.writeln('Endpoint de IA: ${e?.name ?? 'pasarela de Infinito'} (${e?.baseUrl ?? infinitoGateway})');
    default:
      if (!v.startsWith('http://') && !v.startsWith('https://')) {
        stderr.writeln('Endpoint no válido: $v (URL http(s)://…/v1, integrado, infinito, app o no)');
        return 2;
      }
      saveRemoteSettings(RemoteLlmSettings(
          enabled: true,
          embedded: false,
          baseUrl: normalizeBaseUrl(v),
          apiKey: _opt(args, '--api-key') ?? '',
          model: _opt(args, '--modelo') ?? 'auto'));
      stdout.writeln('Endpoint de IA: ${normalizeBaseUrl(v)}');
  }
  return 0;
}

/// --servidor: web y API (Ctrl+C para parar; como servicio, lo para el sistema).
Future<int> _serve(List<String> args, String modelsDir, AiEngine engine) async {
  final port = int.tryParse(_opt(args, '--puerto') ?? Platform.environment['HERRERO_PUERTO'] ?? '') ?? 8080;
  final host = _opt(args, '--escuchar') ?? Platform.environment['HERRERO_ESCUCHAR'] ?? '127.0.0.1';
  final key = _opt(args, '--clave') ?? Platform.environment['HERRERO_CLAVE'] ?? '';
  final addr = host == '0.0.0.0' ? InternetAddress.anyIPv4 : (host == '::' ? InternetAddress.anyIPv6 : InternetAddress(host));
  final packs = GpuPackStore();
  await packs.load();
  packs.syncRuntime(engine);
  final server = HerreroServer(TuiAi(ComprehensionEngine(modelsDir)), engine: engine, key: key, useAi: !args.contains('--sin-ia'));
  try {
    final s = await server.start(addr, port);
    stdout.writeln('Herrero $herreroVersion · servidor en http://${host == '0.0.0.0' ? '<IP de este equipo>' : host}:${s.port}/');
    stdout.writeln('Datos: ${herreroDatosDir()} · modelos: $modelsDir · endpoint de IA: ${server.ai.remoteLabel}');
    if (key.isEmpty && host != '127.0.0.1' && host != 'localhost') {
      stdout.writeln('Aviso: sin clave (--clave); cualquiera en la red puede usarlo.');
    }
  } catch (e) {
    stderr.writeln('No se pudo abrir el puerto $port en $host: $e');
    return 1;
  }
  final done = Completer<void>();
  void stop(ProcessSignal _) {
    if (!done.isCompleted) done.complete();
  }

  ProcessSignal.sigint.watch().listen(stop);
  if (!Platform.isWindows) ProcessSignal.sigterm.watch().listen(stop);
  await done.future;
  await server.close();
  stdout.writeln('Servidor parado.');
  return 0;
}


/// Avatares de Infinito Avatares: lista e importación (los mismos que ve la app).
Future<int> _avatars(List<String> args) async {
  final store = AvatarStore(() async => '${herreroDataDir()}${Platform.pathSeparator}avatares',
      infinitoDir: () => infinitoAvatarsDirFrom(infinitoConfigPath()));
  var code = 0;
  if (args.contains('--importar-avatar')) {
    final files = args.skip(args.indexOf('--importar-avatar') + 1).takeWhile((a) => !a.startsWith('--')).toList();
    if (files.isEmpty) {
      stderr.writeln('Falta el fichero: --importar-avatar avatar.zip');
      return 2;
    }
    final loose = <AvatarFile>[];
    try {
      for (final f in files) {
        final b = await File(f).readAsBytes();
        if (f.toLowerCase().endsWith('.zip')) {
          for (final a in await store.importZip(b)) {
            stdout.writeln('Importado: ${a.name} (${a.id})');
          }
        } else {
          loose.add(AvatarFile(f.split(RegExp(r'[\\/]')).last, b));
        }
      }
      if (loose.isNotEmpty) {
        for (final a in await store.importFiles(loose)) {
          stdout.writeln('Importado: ${a.name} (${a.id})');
        }
      }
    } catch (e) {
      stderr.writeln('No se pudo importar: $e');
      code = 1;
    }
  }
  final all = await store.list();
  if (all.isEmpty) stdout.writeln('Sin avatares. Elige el de la IA en la app: Ajustes → Avatares animados.');
  for (final a in all) {
    final clips = [for (final s in avatarStates) if ((a.states[s] ?? '').isNotEmpty) avatarStateLabel[s]];
    stdout.writeln('${a.key}  ${a.name}${a.fromInfinito ? '  (de Infinito)' : ''}  ·  '
        '${clips.isEmpty ? 'imagen animada' : clips.join(', ')}'
        '${a.face != null ? '  ·  parpadea y habla' : ''}');
    for (final c in a.custom) {
      stdout.writeln('    x-${c.id}  ${c.name} (${customKinds[c.kind] ?? c.kind}, '
          '${customMotions[c.motion]?.label ?? c.motion})'
          '${c.triggers.isEmpty ? '' : '  ·  palabras: ${c.triggers.join(', ')}'}');
    }
  }
  return code;
}
