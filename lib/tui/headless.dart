// Funciones de la app que no necesitan ventana, para la TUI y el modo servidor:
// presupuesto, optimizador de corte, proyectos guardados, catálogo de perfiles,
// render 3D en PNG, isométrica, PDF (proyecto, apartados, planos CAD), DXF 3D,
// SketchUp (.dae) y el endpoint de IA. Comparte con la app de escritorio la misma
// carpeta de datos (proyectos, base de precios y ajustes), así que lo que se guarda
// en un sitio se ve en el otro.
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:pdf/widgets.dart' as pw;

import '../ai/remote_core.dart';
import '../cad/cad_pdf.dart';
import '../cad/collada.dart';
import '../cad/dxf.dart';
import '../cad/sheets.dart';
import '../engine/bom.dart';
import '../engine/budget.dart';
import '../engine/cutting.dart';
import '../engine/model.dart';
import '../engine/pricing.dart';
import '../engine/profiles.dart';
import '../engine/steel_sections.dart';
import '../engine/parser.dart' show normalize;
import '../services/project_store.dart';
import '../services/sections_pdf_core.dart';
import '../views/iso_svg.dart';
import '../views/render_scene.dart';
import 'png.dart';
import 'support.dart';

export '../services/project_store.dart' show ProjectStore, ProjectRecord, ProjectSummary, ProjectStatus;
export '../services/sections_pdf_core.dart' show ProjectSection, ProjectSectionInfo, ProjectInfo;
export '../views/iso_svg.dart' show isoSvg;
export '../views/render_scene.dart' show Finish, finishFromSpec;

String get _sep => Platform.pathSeparator;

// ---------------------------------------------------------------------------
// Datos compartidos con la app de escritorio
// ---------------------------------------------------------------------------

/// Carpeta de datos (proyectos y base de precios), la misma que la app:
/// `<soporte de la app>/datos`. Se puede cambiar con HERRERO_DATOS (servidor).
String herreroDatosDir() {
  final o = Platform.environment['HERRERO_DATOS'];
  if (o != null && o.isNotEmpty) return o;
  return '${herreroDataDir()}${_sep}datos';
}

/// Ajustes guardados por la app (shared_preferences.json, claves con «flutter.»).
Map<String, Object?> appPrefs() {
  try {
    final f = File('${herreroDataDir()}${_sep}shared_preferences.json');
    if (!f.existsSync()) return const {};
    return (jsonDecode(f.readAsStringSync()) as Map).cast<String, Object?>();
  } catch (_) {
    return const {};
  }
}

Map<String, Object?>? _prefJson(String key) {
  final raw = appPrefs()['flutter.$key'];
  if (raw is! String) return null;
  try {
    return (jsonDecode(raw) as Map).cast<String, Object?>();
  } catch (_) {
    return null;
  }
}

/// Ajustes propios de la TUI (tui.json): endpoint de IA y otros.
class TuiConfig {
  static File get file {
    final env = Platform.environment;
    final own = env['HERRERO_CONFIG']; // p. ej. el servicio de Windows (cuenta del sistema)
    if (own != null && own.isNotEmpty) return File('$own${_sep}tui.json');
    final base = Platform.isWindows
        ? '${env['APPDATA'] ?? '.'}\\Herrero'
        : '${(env['XDG_CONFIG_HOME'] ?? '').startsWith('/') ? env['XDG_CONFIG_HOME'] : '${env['HOME'] ?? '.'}/.config'}/herrero';
    return File('$base${_sep}tui.json');
  }

  static Map<String, Object?> load() {
    try {
      return (jsonDecode(file.readAsStringSync()) as Map).cast<String, Object?>();
    } catch (_) {
      return {};
    }
  }

  static void put(String key, Object? value) {
    final j = load();
    if (value == null) {
      j.remove(key);
    } else {
      j[key] = value;
    }
    try {
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(j));
    } catch (_) {}
  }
}

/// Endpoint de IA: el de la TUI (tui.json o --endpoint) o, si no, el de Ajustes de la app.
/// Sin nada configurado queda desactivado (la TUI usa sus modelos locales).
RemoteLlmSettings loadRemoteSettings() {
  final own = TuiConfig.load()['remote'];
  if (own is Map) return RemoteLlmSettings.fromJson(own.cast<String, dynamic>());
  final app = _prefJson('ai.remote');
  if (app != null) return RemoteLlmSettings.fromJson(app.cast<String, dynamic>());
  return const RemoteLlmSettings(enabled: false);
}

void saveRemoteSettings(RemoteLlmSettings? s) => TuiConfig.put('remote', s?.toJson());

/// Ajustes del optimizador de corte de la app (sierra, despunte, retales…).
void loadCutSettingsFromApp() {
  final raw = appPrefs()['flutter.cut_settings_v1'];
  if (raw is! String) return;
  try {
    CutSettings.current = CutSettings.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  } catch (_) {}
}

// ---------------------------------------------------------------------------
// Ficha: datos que se pueden corregir (los mismos que en la app)
// ---------------------------------------------------------------------------

/// Datos de la ficha que se pueden cambiar (campo, etiqueta, tipo y opciones), los mismos que en la app.
const fichaEditables = <Map<String, Object>>[
  {'campo': 'length', 'etiqueta': 'Largo / luz (m)', 'tipo': 'numero'},
  {'campo': 'width', 'etiqueta': 'Ancho / fondo (m)', 'tipo': 'numero'},
  {'campo': 'height', 'etiqueta': 'Alto (m)', 'tipo': 'numero'},
  {'campo': 'levels', 'etiqueta': 'Niveles', 'tipo': 'numero'},
  {'campo': 'liveLoad', 'etiqueta': 'Sobrecarga de uso (kg/m²)', 'tipo': 'numero'},
  {
    'campo': 'roofing',
    'etiqueta': 'Cubierta / suelo',
    'tipo': 'opcion',
    'opciones': ['panel sándwich', 'chapa grecada', 'policarbonato', 'teja sobre panel', 'vidrio laminado', 'paneles fotovoltaicos',
      'sin cubierta (pérgola abierta)', 'rejilla tramex', 'chapa lagrimada']
  },
  {
    'campo': 'grade',
    'etiqueta': 'Acero',
    'tipo': 'opcion',
    'opciones': ['S235JR', 'S275JR', 'S355J2', 'corten', 'inoxidable 304', 'inoxidable 316', 'aluminio 6060', 'aluminio 6082']
  },
  {
    'campo': 'finish',
    'etiqueta': 'Acabado',
    'tipo': 'opcion',
    'opciones': ['galvanizado en caliente', 'pintado', 'galvanizado y lacado', 'lacado', 'acero corten']
  },
  {'campo': 'variant', 'etiqueta': 'Forma', 'tipo': 'texto'},
  {'campo': 'city', 'etiqueta': 'Ubicación', 'tipo': 'texto'},
  {'campo': 'site', 'etiqueta': 'Terreno y apoyo', 'tipo': 'texto'},
  {'campo': 'use', 'etiqueta': 'Uso', 'tipo': 'texto'},
];

/// Valor de un cambio de la ficha como lo guarda la app (números en double, el resto texto).
Object? parseFichaValue(String field, Object? v) {
  const numeric = {'length', 'width', 'height', 'levels', 'liveLoad'};
  if (numeric.contains(field)) {
    final n = v is num ? v.toDouble() : double.tryParse('$v'.replaceAll(',', '.').trim());
    return n == null || n <= 0 ? null : n;
  }
  final t = '$v'.trim();
  return t.isEmpty || v == null ? null : t;
}

// ---------------------------------------------------------------------------
// Presupuesto
// ---------------------------------------------------------------------------

PriceBook loadPriceBook() {
  try {
    final f = File('${herreroDatosDir()}${_sep}precios.json');
    if (f.existsSync()) return PriceBook.fromJson((jsonDecode(f.readAsStringSync()) as Map).cast<String, Object?>());
  } catch (_) {}
  return PriceBook();
}

WorkshopRates loadRates() {
  final j = _prefJson('budget.rates');
  return j == null ? WorkshopRates() : WorkshopRates.fromJson(j);
}

PriceQuery loadPriceQuery() {
  final j = _prefJson('budget.geo') ?? const {};
  return PriceQuery(
    here: GeoPoint.fromJson(j['here']),
    radiusKm: (j['radius'] as num?)?.toDouble() ?? 50,
    includeUnlocated: j['unlocated'] as bool? ?? true,
    maxAgeMonths: (j['age'] as num?)?.toInt() ?? 12,
    policy: PricePolicy.values.firstWhere((p) => p.name == j['policy'], orElse: () => PricePolicy.mediana),
  );
}

/// Presupuesto con la base de precios y las tarifas de la app. Sin precio, la línea
/// queda «sin precio» (no se inventan precios).
Budget budgetFor(Design d, {ProjectBudgetSettings project = const ProjectBudgetSettings()}) =>
    buildBudget(d, loadPriceBook(), loadPriceQuery(), loadRates(), project: project);

String eur(double v) {
  final s = v.toStringAsFixed(2);
  final parts = s.split('.');
  final ent = parts[0].replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]}.');
  return '$ent,${parts[1]} €';
}

/// Presupuesto en texto (una línea por partida).
List<String> budgetLines(Budget b) {
  final out = <String>[];
  for (final s in BudgetSection.values) {
    final ls = b.of(s).toList();
    if (ls.isEmpty) continue;
    out.add('## ${s.label}  ·  ${eur(b.subtotalOf(s))}');
    for (final l in ls) {
      final price = l.unitPrice == null ? 'SIN PRECIO' : '${num1(l.unitPrice!, 2)} ${l.unit.label}';
      final total = l.total == null ? '—' : eur(l.total!);
      out.add('  ${l.concept}  ·  ${num1(l.qty, 2)} × $price  =  $total${l.note.isEmpty ? '' : '  (${l.note})'}');
    }
  }
  out
    ..add('')
    ..add('Coste directo ${eur(b.direct)} · margen ${num1(b.rates.marginPct, 0)} % ${eur(b.margin)}')
    ..add('Base ${eur(b.base)} · IVA ${num1(b.rates.vatPct, 0)} % ${eur(b.vat)} · TOTAL ${eur(b.total)}');
  if (!b.complete) {
    out.add('${b.missing.length} partidas sin precio: añade precios en la app (Precios) o en precios.json.');
  }
  return out;
}

/// Presupuesto en CSV (separador «;», como el despiece).
String budgetCsv(Budget b) {
  final sb = StringBuffer('Apartado;Concepto;Cantidad;Unidad;Precio unitario;Total;Nota\n');
  String n(double? v) => v == null ? '' : v.toStringAsFixed(2).replaceAll('.', ',');
  for (final l in b.lines) {
    sb.writeln([l.section.label, l.concept, n(l.qty), l.unit.label, l.unitPrice == null ? 'sin precio' : n(l.unitPrice),
      n(l.total), l.note].map((e) => '"${e.replaceAll('"', '""')}"').join(';'));
  }
  sb
    ..writeln(';Coste directo;;;;${n(b.direct)};')
    ..writeln(';Margen;;;;${n(b.margin)};')
    ..writeln(';Base imponible;;;;${n(b.base)};')
    ..writeln(';IVA;;;;${n(b.vat)};')
    ..writeln(';TOTAL;;;;${n(b.total)};');
  return sb.toString();
}

/// Especificación general de soldadura (la misma que la pestaña Soldadura de la app).
const weldingGeneralSpec = [
  'Garganta "a" de cordones en ángulo para resistencia completa: a ≥ 0,46·t (S235), 0,48·t (S275), 0,55·t (S355), con mínimos constructivos (3/4/5 mm) y a ≤ 0,7·t mín.',
  'Procesos: 135 MAG (hilo macizo ER70S-6 / G3Si1, Ø1,0–1,2 mm, gas Ar+18 % CO₂) en taller; 111 electrodo básico E7018 en obra.',
  'Precalentamiento: no necesario para t ≤ 25 mm en S275; para S355 y t > 25 mm, 75–100 °C (EN 1011-2).',
  'Preparación: limpieza de cascarilla, óxido, pintura y humedad en 20 mm a cada lado del cordón.',
  'Cualificación: soldadores EN ISO 9606-1, procedimientos EN ISO 15614-1 (WPS/WPQR).',
  'Inspección: visual 100 % (EN ISO 17637); END complementarios según EN 1090-2 EXC2 (p. ej. 10 % partículas magnéticas en uniones de nudo).',
  'Calidad: nivel C según EN ISO 5817. Tras soldar, cepillado y retoque de imprimación (zinc en galvanizados).',
];

// ---------------------------------------------------------------------------
// Optimizador de corte
// ---------------------------------------------------------------------------

List<String> cutLines(Design d) {
  if (d.stock.isEmpty) return const ['Sin barras que cortar.'];
  final s = d.stock.first.settings;
  return [
    'Sierra ${s.kerf} mm · despunte ${s.trim} mm por extremo · retal útil desde ${s.minRemnant} mm',
    '',
    for (final st in d.stock) ...[
      '${st.profile.name}: ${st.orderText}',
      for (final l in cutPlanLines(st)) '   $l',
      '',
    ],
  ];
}

// ---------------------------------------------------------------------------
// Catálogo (prontuario)
// ---------------------------------------------------------------------------

String _sq(String s) => s.replaceAll(' ', '');

String profileLine(SteelProfile p) {
  String f(double v) => num1(v, v < 1 ? 2 : (v >= 1000 ? 0 : 1));
  return '${p.name.padRight(18)} ${f(p.kgm).padLeft(7)} kg/m · A ${f(p.area)} cm² · Iy ${f(p.iy)} · Iz ${f(p.iz)} cm⁴ · Wpl ${f(p.wply)} cm³';
}

/// Busca en el prontuario como la app: por serie («IPE», «tubo»), designación
/// («HEA 200») o medidas («80x40»). Devuelve (título de la serie, perfiles).
List<(String, List<SteelProfile>)> searchCatalog(String query) {
  final q = normalize(query.trim());
  final out = <(String, List<SteelProfile>)>[];
  for (final s in sectionSeries) {
    final seriesHit = q.isEmpty || normalize(s.title).contains(q) || s.aka.any((a) => a.contains(q)) || s.id == q;
    final ps = seriesHit ? s.profiles : [for (final p in s.profiles) if (_sq(normalize(p.name)).contains(_sq(q))) p];
    if (ps.isNotEmpty) out.add(('${s.title} (${s.norm})', ps));
  }
  return out;
}

List<String> catalogLines(String query, {int maxPerSeries = 1 << 30}) {
  final hits = searchCatalog(query);
  if (hits.isEmpty) return ['Ningún perfil se llama así. Prueba con la serie (IPE, tubo, angular…) o las medidas (80x40).'];
  final n = hits.fold<int>(0, (a, h) => a + h.$2.length);
  return [
    query.trim().isEmpty
        ? '${allProfiles.length} perfiles en ${sectionSeries.length} series'
        : '$n perfiles en ${hits.length} series',
    for (final (t, ps) in hits) ...[
      '',
      '## $t',
      for (final p in ps.take(maxPerSeries)) '  ${profileLine(p)}',
      if (ps.length > maxPerSeries) '  … y ${ps.length - maxPerSeries} más',
    ],
  ];
}

// ---------------------------------------------------------------------------
// Proyectos guardados
// ---------------------------------------------------------------------------

ProjectStore? _store;
ProjectStore projectStore() => _store ??= ProjectStore(Directory('${herreroDatosDir()}${_sep}proyectos'));

/// Guarda el diseño como proyecto nuevo (o actualiza [existing]). Devuelve el registro.
ProjectRecord saveProject(Design d, {ProjectRecord? existing, String? name, String client = '', String site = '', Budget? budget}) {
  final st = projectStore();
  final r = existing ?? ProjectStore.fromDesign(d, name: name, finish: finishFromSpec(d.spec.finish).name);
  r
    ..spec = d.spec
    ..prompt = d.prompt
    ..budgetTotal = budget?.base;
  if (client.isNotEmpty) r.client = client;
  if (site.isNotEmpty) r.site = site;
  if (existing != null) r.log('Guardado desde la terminal');
  st.save(r, kg: d.steelKg);
  return r;
}

// ---------------------------------------------------------------------------
// Fuentes, render e imágenes
// ---------------------------------------------------------------------------

String get exeDir => File(Platform.resolvedExecutable).parent.path;

(pw.Font, pw.Font)? _fonts;

/// Roboto de la app (junto al ejecutable: data/flutter_assets/assets/fonts o fonts/);
/// si no está, Helvetica del PDF (sin algunos símbolos como ² o η).
(pw.Font, pw.Font) pdfFonts() {
  if (_fonts != null) return _fonts!;
  final dirs = [
    Platform.environment['HERRERO_FUENTES'],
    '$exeDir${_sep}data${_sep}flutter_assets${_sep}assets${_sep}fonts',
    '$exeDir${_sep}fonts',
    '$exeDir$_sep..${_sep}share${_sep}herrero${_sep}fonts',
    '${Directory.current.path}${_sep}assets${_sep}fonts',
  ];
  for (final d in dirs) {
    if (d == null) continue;
    final r = File('$d${_sep}Roboto-Regular.ttf'), b = File('$d${_sep}Roboto-Bold.ttf');
    if (r.existsSync() && b.existsSync()) {
      return _fonts = (pw.Font.ttf(r.readAsBytesSync().buffer.asByteData()), pw.Font.ttf(b.readAsBytesSync().buffer.asByteData()));
    }
  }
  return _fonts = (pw.Font.helvetica(), pw.Font.helveticaBold());
}

/// Render 3D (z-buffer con sombras, el mismo de la app) en PNG.
Future<Uint8List> renderPng(Design d, {Finish? finish, int width = 1200, int height = 800, int ss = 2, OrbitCamera? camera}) async {
  final f = finish ?? finishFromSpec(d.spec.finish);
  final cam = camera ?? OrbitCamera();
  final scene = SceneMesh.build(d, f).pack();
  final view = ZView(width: width, height: height, ss: ss, yaw: cam.yaw, pitch: cam.pitch, distance: cam.distance,
      sunAzimuth: 0.9, shadowRes: 1536, softShadows: true);
  final px = await Isolate.run(() => renderZ(scene, view));
  for (var i = 3; i < px.length; i += 4) {
    px[i] = 255;
  }
  return encodePng(px, width, height);
}

// ---------------------------------------------------------------------------
// PDF y modelos 3D
// ---------------------------------------------------------------------------

Future<Uint8List> cadPdf(Design d, {bool monochrome = false}) async {
  final (reg, bold) = pdfFonts();
  final doc = pw.Document(title: 'Planos – ${d.spec.type.label}', author: 'Herrero · Oficina técnica');
  addCadPages(doc, buildSheets(d), reg, bold, monochrome: monochrome);
  return doc.save();
}

Future<Uint8List> sectionsPdf(Design d, List<ProjectSection> sections,
    {Budget? budget, ProjectInfo info = const ProjectInfo(), Uint8List? render}) async {
  final (reg, bold) = pdfFonts();
  final needRender = sections.any((s) => s.needsRender);
  return buildSectionsPdfWith(d, sections,
      regular: reg, bold: bold, render: render ?? (needRender ? await renderPng(d) : null), budget: budget, info: info);
}

Future<Uint8List> projectPdf(Design d, {Budget? budget, ProjectInfo info = const ProjectInfo(), Uint8List? render}) =>
    sectionsPdf(d, [for (final s in ProjectSection.values) if (s != ProjectSection.presupuesto || budget != null) s],
        budget: budget, info: info, render: render);

Uint8List model3dDxf(Design d) => modelDxf(SceneMesh.groups(d, finishFromSpec(d.spec.finish)));

Uint8List sketchUpDae(Design d) => colladaModel(SceneMesh.groups(d, finishFromSpec(d.spec.finish)),
    title: '${d.spec.type.label} ${dimsText(d.spec)}');

// ---------------------------------------------------------------------------
// Exportar todo
// ---------------------------------------------------------------------------

/// Un fichero que se puede generar de un diseño (nombre, tipo MIME, descripción).
class Deliverable {
  final String name, mime, label;
  final Future<List<int>> Function(Design d, Budget? b) make;
  const Deliverable(this.name, this.mime, this.label, this.make);
}

final deliverables = <Deliverable>[
  Deliverable('proyecto.pdf', 'application/pdf', 'Proyecto completo (PDF)', (d, b) => projectPdf(d, budget: b)),
  Deliverable('planos-a3.pdf', 'application/pdf', 'Planos CAD A3 (PDF)', (d, b) => cadPdf(d)),
  Deliverable('planos-plotter.pdf', 'application/pdf', 'Planos CAD para plotter (PDF B/N)', (d, b) => cadPdf(d, monochrome: true)),
  Deliverable('planos.dxf', 'application/dxf', 'Planos 2D (DXF)', (d, b) async => sheetsDxf(buildSheets(d))),
  Deliverable('modelo3d.dxf', 'application/dxf', 'Modelo 3D (DXF)', (d, b) async => model3dDxf(d)),
  Deliverable('modelo.dae', 'model/vnd.collada+xml', 'SketchUp 2017 (.dae)', (d, b) async => sketchUpDae(d)),
  Deliverable('render.png', 'image/png', 'Render 3D (PNG)', (d, b) => renderPng(d)),
  Deliverable('isometrica.svg', 'image/svg+xml', 'Isométrica con marcas (SVG)', (d, b) async => utf8.encode(isoSvg(d))),
  Deliverable('despiece.csv', 'text/csv', 'Despiece (CSV / Excel)', (d, b) async => utf8.encode(bomCsv(d))),
  Deliverable('presupuesto.csv', 'text/csv', 'Presupuesto (CSV)', (d, b) async => utf8.encode(budgetCsv(b ?? budgetFor(d)))),
  Deliverable('corte.txt', 'text/plain', 'Optimizador de corte (texto)', (d, b) async => utf8.encode(cutLines(d).join('\n'))),
  Deliverable('memoria.md', 'text/markdown', 'Memoria de cálculo (Markdown)', (d, b) async => utf8.encode(memoriaMarkdown(d))),
];

Deliverable? deliverableNamed(String name) => deliverables.where((x) => x.name == name).firstOrNull;

/// Exporta todo a `[base]/<proyecto>_<fecha>/`. Con [sections], además un PDF por apartado.
Future<List<String>> exportAll(Design d, String base, {Budget? budget, bool sections = true}) async {
  final b = budget ?? budgetFor(d);
  final dir = exportFolder(d, base);
  final out = <String>[];
  for (final x in deliverables) {
    try {
      final f = File('${dir.path}$_sep${x.name}')..writeAsBytesSync(await x.make(d, b));
      out.add(f.path);
    } catch (e) {
      out.add('(${x.name} no generado: $e)');
    }
  }
  if (sections) {
    final render = await renderPng(d);
    for (final s in ProjectSection.values) {
      if (s == ProjectSection.presupuesto && b.lines.isEmpty) continue;
      try {
        final f = File('${dir.path}${_sep}apartado_${s.fileSuffix}.pdf')
          ..writeAsBytesSync(await sectionsPdf(d, [s], budget: b, render: render));
        out.add(f.path);
      } catch (e) {
        out.add('(apartado ${s.label} no generado: $e)');
      }
    }
  }
  return out;
}
