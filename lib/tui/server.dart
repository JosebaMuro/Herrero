// Modo servidor de herrero-tui: una página web y una API JSON para usar Herrero desde
// otros equipos de la red (p. ej. instalado como servicio en un Windows Server o en un
// Linux sin escritorio). Usa el mismo motor y la misma carpeta de datos que la app.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import '../engine/pricing.dart' show PriceUnitLabel;
import '../ai/ort_core.dart';
import '../engine/budget.dart';
import '../engine/designer.dart';
import '../engine/model.dart';
import '../engine/understanding.dart';
import 'ai_bridge.dart';
import 'headless.dart';
import 'server_page.dart';
import 'support.dart';

/// Un cálculo en curso o hecho (lo que en la app es una pantalla abierta).
class _Session {
  _Session(this.id, this.prompt);
  final String id;
  String prompt;
  List<(StructureType, double)> ranking = const [];
  Map<String, dynamic>? llm;
  StructureType? forced;
  final Map<String, Object> overrides = {};
  Understanding? u;
  Design? d;
  Budget? b;
  ProjectRecord? record;
  final List<String> ai = [];
  DateTime used = DateTime.now();

  void understandNow() => u = understand(prompt, ranking: ranking, llm: llm, forceType: forced, overrides: overrides);
}

class HerreroServer {
  HerreroServer(this.ai, {required this.engine, this.key = '', this.useAi = true});

  final TuiAi ai;
  final AiEngine engine;
  final String key;
  final bool useAi;
  final Map<String, _Session> _sessions = {};
  final _rnd = math.Random.secure();
  HttpServer? _http;

  int get threads => math.max(1, math.min(8, Platform.numberOfProcessors - 1));

  Future<HttpServer> start(InternetAddress address, int port) async {
    final s = await HttpServer.bind(address, port, shared: true);
    _http = s;
    s.autoCompress = true;
    unawaited(s.forEach(_handle));
    return s;
  }

  Future<void> close() async => _http?.close(force: true);

  String _newId() => List.generate(12, (_) => _rnd.nextInt(36).toRadixString(36)).join();

  _Session _session(String id) {
    final s = _sessions[id];
    if (s == null) throw _HttpError(404, 'No existe el cálculo $id (el servidor se reinició o caducó).');
    s.used = DateTime.now();
    return s;
  }

  void _gc() {
    if (_sessions.length <= 200) return;
    final old = _sessions.values.toList()..sort((a, b) => a.used.compareTo(b.used));
    for (final s in old.take(_sessions.length - 200)) {
      _sessions.remove(s.id);
    }
  }

  bool _authorized(HttpRequest r) {
    if (key.isEmpty) return true;
    final h = r.headers.value(HttpHeaders.authorizationHeader) ?? '';
    if (h == 'Bearer $key') return true;
    if (r.uri.queryParameters['clave'] == key) return true;
    return r.cookies.any((c) => c.name == 'herrero_clave' && Uri.decodeComponent(c.value) == key);
  }

  Future<void> _handle(HttpRequest r) async {
    final res = r.response;
    res.headers.set('X-Content-Type-Options', 'nosniff');
    try {
      final p = r.uri.pathSegments;
      if (r.method == 'GET' && (p.isEmpty || p.first == 'index.html')) {
        res.headers.contentType = ContentType.html;
        res.write(serverPage);
        await res.close();
        return;
      }
      if (p.isEmpty || p.first != 'api') throw _HttpError(404, 'No encontrado');
      if (!_authorized(r)) throw _HttpError(401, 'Falta la clave del servidor');
      final rest = p.sublist(1);
      final route = '${r.method} ${rest.join('/')}';
      switch (rest) {
        case ['estado'] when r.method == 'GET':
          return await _json(res, _estado());
        case ['entender'] when r.method == 'POST':
          return await _json(res, await _entender(await _body(r)));
        case ['calcular'] when r.method == 'POST':
          return await _json(res, await _calcular(await _body(r)));
        case ['catalogo'] when r.method == 'GET':
          final q = r.uri.queryParameters['q'] ?? '';
          return await _json(res, {
            'series': [
              for (final (t, ps) in searchCatalog(q))
                {
                  'serie': t,
                  'perfiles': [
                    for (final x in ps.take(q.trim().isEmpty ? 6 : 400))
                      {'nombre': x.name, 'kgm': x.kgm, 'area': x.area, 'iy': x.iy, 'iz': x.iz, 'wpl': x.wply, 'h': x.h, 'b': x.b}
                  ],
                  'total': ps.length,
                }
            ]
          });
        case ['proyectos'] when r.method == 'GET':
          return await _json(res, {
            'proyectos': [
              for (final s in projectStore().list())
                {
                  'id': s.id,
                  'nombre': s.name,
                  'cliente': s.client,
                  'tipo': s.type,
                  'medidas': s.dims,
                  'estado': s.status.name,
                  'actualizado': s.updated.toIso8601String(),
                  'kg': s.kg,
                  'presupuesto': s.budget,
                }
            ]
          });
        case ['proyectos'] when r.method == 'POST':
          return await _json(res, _guardar(await _body(r)));
        case ['proyectos', final pid] when r.method == 'GET':
          return await _json(res, _abrir(pid));
        case ['proyectos', final pid] when r.method == 'DELETE':
          projectStore().delete(pid);
          return await _json(res, {'ok': true});
        case ['ficheros', final id, final name] when r.method == 'GET':
          return await _file(res, _session(id), name);
        default:
          throw _HttpError(404, 'Ruta desconocida: $route');
      }
    } on _HttpError catch (e) {
      await _error(res, e.status, e.message);
    } catch (e) {
      await _error(res, 500, '$e');
    }
  }

  Future<Map<String, Object?>> _body(HttpRequest r) async {
    final text = await utf8.decoder.bind(r).join();
    if (text.trim().isEmpty) return {};
    final j = jsonDecode(text);
    if (j is! Map) throw _HttpError(400, 'Se esperaba un objeto JSON');
    return j.cast<String, Object?>();
  }

  Future<void> _json(HttpResponse res, Object body) async {
    res.headers.contentType = ContentType.json;
    res.write(jsonEncode(body));
    await res.close();
  }

  Future<void> _error(HttpResponse res, int status, String msg) async {
    try {
      res.statusCode = status;
      res.headers.contentType = ContentType.json;
      res.write(jsonEncode({'error': msg}));
      await res.close();
    } catch (_) {}
  }

  Map<String, Object?> _estado() {
    final models = textModels.where((m) => m.installedIn(ai.local.dir)).length;
    return {
      'version': herreroVersion,
      'sistema': '${Platform.operatingSystem} ${Platform.operatingSystemVersion}',
      'ia': {
        'activa': useAi,
        'local': '$models de ${textModels.length} modelos (${engine.label})',
        'endpoint': ai.remoteLabel,
      },
      'ficheros': [for (final x in deliverables) {'nombre': x.name, 'etiqueta': x.label}],
      'apartados': [for (final s in ProjectSection.values) {'nombre': 'apartado_${s.fileSuffix}.pdf', 'etiqueta': s.label}],
    };
  }

  /// Lee la petición (reglas + IA) y devuelve la ficha.
  Future<Map<String, Object?>> _entender(Map<String, Object?> j) async {
    final text = (j['texto'] as String? ?? '').trim();
    if (text.isEmpty) throw _HttpError(400, 'Falta «texto»');
    final s = _Session(_newId(), text);
    _sessions[s.id] = s;
    _gc();
    s.understandNow();
    if (useAi && j['ia'] != false) await _aiPass(s);
    return _ficha(s);
  }

  Future<void> _aiPass(_Session s) async {
    try {
      if (ai.canRank) {
        final sw = Stopwatch()..start();
        final (rk, who) = await ai.rank(s.prompt, threads: math.min(threads, 4), engine: engine == AiEngine.auto ? AiEngine.cpu : engine);
        s.ranking = rk;
        if (who.isNotEmpty) s.ai.add('Tipología con $who en ${num1(sw.elapsedMilliseconds / 1000, 1)} s.');
        s.understandNow();
      }
      if (ai.canReason) {
        final type = s.u!.type;
        final job = await ai.read(s.prompt, type, (_) {}, threads: threads, engine: engine);
        final r = await job.future.timeout(const Duration(minutes: 3), onTimeout: () {
          job.cancel();
          throw TimeoutException('la IA tardó más de 3 minutos');
        });
        s.llm = parseLlmJson(r.text, llmSeed(type));
        s.ai.add('Ficha razonada con ${r.engineLabel} en ${num1(r.time.inMilliseconds / 1000, 1)} s.');
        s.understandNow();
      }
    } catch (e) {
      s.ai.add('IA no disponible ($e); se usan las reglas.');
    }
  }

  Map<String, Object?> _ficha(_Session s) {
    final u = s.u!;
    return {
      'id': s.id,
      'texto': s.prompt,
      'tipologia': u.type.name,
      'tipologia_texto': u.type.label,
      'tipologia_origen': u.typeSource.label,
      'tipologias': [for (final t in StructureType.values) {'id': t.name, 'texto': t.label}],
      'alternativas': [for (final e in s.ranking.where((e) => e.$1 != u.type).take(2)) e.$1.label],
      'ficha': [
        for (final (k, v, f) in fichaRows(u))
          {'campo': f, 'etiqueta': k, 'valor': v, 'origen': (u.sources[f] ?? DataSource.assumed).label}
      ],
      'editables': fichaEditables,
      'notas': u.notes,
      'ia': s.ai,
    };
  }

  /// Aplica los cambios de la ficha (como al tocar un dato en la app) y calcula.
  Future<Map<String, Object?>> _calcular(Map<String, Object?> j) async {
    _Session s;
    final id = j['id'] as String?;
    if (id != null) {
      s = _session(id);
    } else {
      final text = (j['texto'] as String? ?? '').trim();
      if (text.isEmpty) throw _HttpError(400, 'Falta «id» o «texto»');
      s = _Session(_newId(), text);
      _sessions[s.id] = s;
      _gc();
      s.understandNow();
      if (useAi && j['ia'] == true) await _aiPass(s);
    }
    final t = j['tipologia'];
    if (t is String && t.isNotEmpty) {
      s.forced = StructureType.values.where((x) => x.name == t).firstOrNull ?? s.forced;
      s.overrides.remove('variant');
    }
    final changes = j['cambios'];
    if (changes is Map) {
      changes.forEach((k, v) {
        final parsed = parseFichaValue('$k', v);
        if (parsed != null) s.overrides['$k'] = parsed;
      });
    }
    s.understandNow();
    s.d = designFromSpec(s.u!.spec, s.prompt);
    s.b = budgetFor(s.d!);
    return {..._ficha(s), 'resultado': designJson(s.d!, s.b!), 'ficheros': _files(s)};
  }

  List<Map<String, String>> _files(_Session s) => [
        for (final x in deliverables) {'nombre': x.name, 'etiqueta': x.label, 'url': '/api/ficheros/${s.id}/${x.name}'},
        for (final p in ProjectSection.values)
          {'nombre': 'apartado_${p.fileSuffix}.pdf', 'etiqueta': 'Apartado: ${p.label}', 'url': '/api/ficheros/${s.id}/apartado_${p.fileSuffix}.pdf'},
      ];

  Future<void> _file(HttpResponse res, _Session s, String name) async {
    final d = s.d;
    if (d == null) throw _HttpError(409, 'Todavía no se ha calculado');
    final b = s.b ?? budgetFor(d);
    final info = ProjectInfo(name: s.record?.name ?? '', client: s.record?.client ?? '', site: s.record?.site ?? '');
    List<int> bytes;
    String mime;
    final sec = RegExp(r'^apartado_(.+)\.pdf$').firstMatch(name);
    if (sec != null) {
      final p = ProjectSection.values.where((x) => x.fileSuffix == sec.group(1)).firstOrNull;
      if (p == null) throw _HttpError(404, 'Apartado desconocido');
      bytes = await sectionsPdf(d, [p], budget: b, info: info);
      mime = 'application/pdf';
    } else if (name == 'proyecto.pdf') {
      bytes = await projectPdf(d, budget: b, info: info);
      mime = 'application/pdf';
    } else {
      final x = deliverableNamed(name);
      if (x == null) throw _HttpError(404, 'Fichero desconocido: $name');
      bytes = await x.make(d, b);
      mime = x.mime;
    }
    final inline = mime.startsWith('image/') || mime == 'application/pdf' || mime.startsWith('text/');
    res.headers
      ..set(HttpHeaders.contentTypeHeader, mime.startsWith('text/') ? '$mime; charset=utf-8' : mime)
      ..set('Content-Disposition', '${inline ? 'inline' : 'attachment'}; filename="${_slugName(d, name)}"');
    res.add(bytes);
    await res.close();
  }

  String _slugName(Design d, String name) {
    final t = d.spec.type.label.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-');
    return '${t}_$name';
  }

  Map<String, Object?> _guardar(Map<String, Object?> j) {
    final s = _session(j['id'] as String? ?? '');
    final d = s.d;
    if (d == null) throw _HttpError(409, 'Calcula antes de guardar');
    s.record = saveProject(d,
        existing: s.record,
        name: (j['nombre'] as String?)?.trim().isEmpty ?? true ? null : (j['nombre'] as String).trim(),
        client: j['cliente'] as String? ?? '',
        site: j['obra'] as String? ?? '',
        budget: s.b);
    return {'ok': true, 'proyecto': s.record!.id, 'nombre': s.record!.name};
  }

  Map<String, Object?> _abrir(String pid) {
    final r = projectStore().load(pid);
    if (r == null) throw _HttpError(404, 'No existe el proyecto $pid');
    final s = _Session(_newId(), r.prompt)..record = r;
    _sessions[s.id] = s;
    s.understandNow();
    s.d = designFromSpec(r.spec, r.prompt);
    s.b = budgetFor(s.d!, project: ProjectBudgetSettings.fromJson(r.budget));
    return {..._ficha(s), 'proyecto': {'id': r.id, 'nombre': r.name, 'cliente': r.client, 'obra': r.site}, 'resultado': designJson(s.d!, s.b!), 'ficheros': _files(s)};
  }
}

class _HttpError implements Exception {
  _HttpError(this.status, this.message);
  final int status;
  final String message;
}

/// Resultado completo de un cálculo en JSON (lo que enseñan las pestañas de la app).
Map<String, Object?> designJson(Design d, Budget b) {
  final s = d.spec;
  final (ratio, unit) = d.steelRatio;
  return {
    'resumen': {
      'tipologia': s.type.label,
      'medidas': dimsText(s),
      'acero': s.grade.name,
      'acabado': s.finish,
      'cubierta': s.type.hasRoof ? s.roofing : null,
      'acero_kg': d.steelKg,
      'ratio': '${num1(ratio, 1)} $unit',
      'perfiles_kg': d.profilesKg,
      'chapas_kg': d.platesKg,
      'pintura_m2': d.paintM2,
      'soldadura_m': d.weldMeters,
      'consumible_kg': d.consumableKg,
      'eta_max': d.maxUtilization,
      'nieve': s.snow,
      'viento': s.wind,
    },
    'comprobaciones': [
      for (final c in d.checks) {'elemento': c.element, 'descripcion': c.description, 'eta': c.utilization, 'ok': c.ok, 'detalle': c.detail}
    ],
    'despiece': [
      for (final p in d.pieces)
        {'marca': p.mark, 'descripcion': p.description, 'perfil': p.profile.name, 'longitud_mm': p.lengthMm, 'ud': p.qty, 'corte': p.cut, 'kg': p.totalKg}
    ],
    'chapas': [
      for (final p in d.plates) {'marca': p.mark, 'ud': p.qty, 'medidas': '${p.w.toStringAsFixed(0)}×${p.h.toStringAsFixed(0)}×${p.t.toStringAsFixed(0)}', 'kg': p.totalKg, 'descripcion': p.description}
    ],
    'tornilleria': [for (final t in d.bolts) {'ud': t.qty, 'descripcion': t.description, 'especificacion': t.spec, 'uso': t.use}],
    'soldaduras': [
      for (final w in d.welds)
        {
          'union': w.joint,
          'tipo': w.type,
          'garganta_mm': w.throat,
          'uniones': w.count,
          'longitud_mm': w.lengthPerJoint,
          'total_m': w.totalMeters,
          'consumible_kg': w.consumableKg,
          'proceso': w.process,
          'posicion': w.position,
          'notas': w.notes,
        }
    ],
    'montaje': d.assembly,
    'avisos': d.warnings,
    'normativa': [for (final n in d.norms) {'codigo': n.code, 'titulo': n.title, 'resumen': n.summary}],
    'corte': cutLines(d),
    'presupuesto': {
      'lineas': [
        for (final l in b.lines)
          {
            'apartado': l.section.label,
            'concepto': l.concept,
            'cantidad': l.qty,
            'unidad': l.unit.label,
            'precio': l.unitPrice,
            'total': l.total,
            'nota': l.note,
          }
      ],
      'directo': b.direct,
      'margen': b.margin,
      'base': b.base,
      'iva': b.vat,
      'total': b.total,
      'sin_precio': b.missing.length,
    },
  };
}
