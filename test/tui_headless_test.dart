// Funciones de la app sin ventana (TUI y modo servidor): mismas salidas que la app.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:herrero/engine/designer.dart';
import 'package:herrero/engine/understanding.dart';
import 'package:herrero/plans/pdf_text.dart';
import 'package:herrero/tui/headless.dart';
import 'package:herrero/tui/png.dart';
import 'package:herrero/tui/server.dart';
import 'package:herrero/tui/ai_bridge.dart';
import 'package:herrero/ai/comprehension_core.dart';
import 'package:herrero/ai/ort_core.dart';
import 'dart:typed_data';

void main() {
  final d = designFromSpec(understand('marquesina para 2 coches de 5,5 x 5 m y 2,4 m de alto, panel sándwich').spec, 'marquesina');

  test('PNG válido', () {
    final png = encodePng(Uint8List.fromList(List<int>.filled(4 * 3 * 2, 200)), 3, 2);
    expect(png.sublist(0, 8), [137, 80, 78, 71, 13, 10, 26, 10]);
    expect(String.fromCharCodes(png.sublist(12, 16)), 'IHDR');
  });

  test('render 3D sin Flutter', () async {
    final png = await renderPng(d, width: 160, height: 100, ss: 1);
    expect(png.length, greaterThan(1000));
  });

  test('isométrica SVG con marcas y cotas', () {
    final svg = isoSvg(d);
    expect(svg, startsWith('<svg'));
    for (final p in d.pieces.take(3)) {
      expect(svg, contains('>${p.mark}<'));
    }
    expect(svg, contains(' m</text>'));
  });

  test('PDF del proyecto, apartados y planos', () async {
    final all = await projectPdf(d, budget: budgetFor(d));
    expect(ascii.decode(all.sublist(0, 4)), '%PDF');
    final weld = await sectionsPdf(d, [ProjectSection.soldadura]);
    expect(weld.length, lessThan(all.length));
    expect(ascii.decode((await cadPdf(d, monochrome: true)).sublist(0, 4)), '%PDF');
    // la TUI genera el mismo dossier apaisado que la app: todo A3 horizontal
    for (final (w, h) in PdfTextReader(all).mediaBoxes()) {
      expect(w, closeTo(420 * 72 / 25.4, 1));
      expect(h, closeTo(297 * 72 / 25.4, 1));
    }
  });

  test('modelo 3D (DXF y SketchUp)', () {
    expect(ascii.decode(model3dDxf(d).sublist(0, 40)), contains('SECTION'));
    expect(utf8.decode(sketchUpDae(d)), contains('<COLLADA'));
  });

  test('presupuesto sin precios: líneas «sin precio», sin inventar', () {
    final b = budgetFor(d);
    expect(b.lines, isNotEmpty);
    expect(budgetCsv(b), contains('sin precio'));
    expect(budgetLines(b).last, isNotEmpty);
  });

  test('plan de corte', () {
    final l = cutLines(d);
    expect(l.first, startsWith('Sierra'));
    expect(l.join('\n'), contains('12 m'));
  });

  test('catálogo como la app', () {
    expect(searchCatalog('hea 200').expand((e) => e.$2).map((p) => p.name), contains('HEA 200'));
    expect(searchCatalog('80x40'), isNotEmpty);
    expect(catalogLines('zzzz').single, contains('Ningún perfil'));
  });

  test('correcciones de la ficha', () {
    expect(parseFichaValue('height', '3,1'), 3.1);
    expect(parseFichaValue('height', '-1'), isNull);
    expect(parseFichaValue('city', ' Burgos '), 'Burgos');
    final u = understand('marquesina de 5 x 5 m', overrides: {'height': parseFichaValue('height', '3,1')!});
    expect(u.spec.height, closeTo(3.1, 1e-9));
    expect(u.sources['height'], DataSource.user);
  });

  test('proyectos en la carpeta de datos compartida', () {
    final tmp = Directory.systemTemp.createTempSync('herrero-datos');
    final st = ProjectStore(Directory('${tmp.path}/proyectos'));
    final r = ProjectStore.fromDesign(d, name: 'Prueba');
    st.save(r, kg: d.steelKg);
    expect(st.list().single.name, 'Prueba');
    expect(designFromSpec(st.load(r.id)!.spec, r.prompt).steelKg, closeTo(d.steelKg, 1e-6));
  });

  test('JSON del servidor', () {
    final j = jsonDecode(jsonEncode(designJson(d, budgetFor(d)))) as Map;
    expect((j['despiece'] as List).length, d.pieces.length);
    expect(j['presupuesto'], contains('total'));
    expect(j['corte'], isNotEmpty);
  });

  test('servidor HTTP: página, clave y cálculo', () async {
    final srv = HerreroServer(TuiAi(ComprehensionEngine(Directory.systemTemp.path)), engine: AiEngine.cpu, key: 'k', useAi: false);
    final s = await srv.start(InternetAddress.loopbackIPv4, 0);
    final c = HttpClient();
    Future<(int, String)> call(String method, String path, [Object? body, bool auth = true]) async {
      final rq = await c.openUrl(method, Uri.parse('http://127.0.0.1:${s.port}$path'));
      if (auth) rq.headers.set('Authorization', 'Bearer k');
      if (body != null) rq.write(jsonEncode(body));
      final rs = await rq.close();
      return (rs.statusCode, await utf8.decodeStream(rs));
    }

    expect((await call('GET', '/', null, false)).$2, contains('HERRERO'));
    expect((await call('GET', '/api/estado', null, false)).$1, 401);
    final (code, body) = await call('POST', '/api/calcular', {'texto': 'escalera recta para salvar 3 m', 'cambios': {'height': '3,2'}});
    expect(code, 200, reason: body);
    final r = jsonDecode(body) as Map;
    expect((r['ficheros'] as List).length, greaterThan(15));
    final (fc, _) = await call('GET', '/api/ficheros/${r['id']}/despiece.csv');
    expect(fc, 200);
    c.close(force: true);
    await srv.close();
  });
}
