// Emplazamiento: terreno inclinado, desniveles y detalles de la superficie
// de instalación (soporte, anclaje y obstáculos).
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:herrero/cad/cad.dart';
import 'package:herrero/cad/cad_painter.dart';
import 'package:herrero/cad/sheets.dart';
import 'package:herrero/engine/designer.dart';
import 'package:herrero/engine/model.dart';
import 'package:herrero/engine/parser.dart';
import 'package:herrero/engine/site.dart';
import 'package:herrero/engine/understanding.dart';
import 'package:herrero/engine/vocabulary.dart';
import 'package:herrero/views/drawing_utils.dart';

SiteConditions site(String p, [StructureType? type]) => readSite(canonicalize(normalize(p)), type: type);

bool _vert(Member m) => (m.a.x - m.b.x).abs() < 0.01 && (m.a.y - m.b.y).abs() < 0.01;

void main() {
  group('lectura del terreno', () {
    test('pendiente con cifra, en % y en grados', () {
      final a = site('marquesina de 5 x 4 m en terreno con pendiente del 8 %', StructureType.marquesina);
      expect(a.profile, 'pendiente');
      expect(a.slopePct, 8);
      final b = site('valla de 20 m en una parcela con una inclinación de 5 grados', StructureType.valla);
      expect(b.slopePct, closeTo(8.75, 0.01));
    });
    test('desnivel, escalón y bancales', () {
      final a = site('valla de 20 m en una parcela con un desnivel de 1,2 m', StructureType.valla);
      expect(a.profile, 'pendiente');
      expect(a.drop, 1.2);
      final b = site('pérgola de 5 x 4 con un escalón de 40 cm en el suelo', StructureType.marquesina);
      expect(b.profile, 'escalon');
      expect(b.drop, closeTo(0.4, 1e-9));
      final c = site('pérgola en un jardín en bancales, 3 niveles con 40 cm de desnivel cada uno', StructureType.marquesina);
      expect(c.profile, 'escalonado');
      expect(c.steps, 3);
      expect(c.drop, closeTo(0.8, 1e-9));
    });
    test('pendiente sin cifra se supone y el sentido se lee', () {
      final a = site('nave de 20 x 10 en ladera, el terreno baja hacia el fondo', StructureType.nave);
      expect(a.profile, 'pendiente');
      expect(a.axis, 'y');
      expect(a.slopePct, 8);
      expect(a.notes.join(), contains('8 %'));
    });
    test('valla escalonada: los paños, no el terreno', () {
      final a = site('valla escalonada de 15 m en terreno con desnivel de 1,5 m', StructureType.valla);
      expect(a.fence, 'escalonada');
      expect(a.profile, 'pendiente');
      expect(a.drop, 1.5);
    });
    test('terreno llano: nada', () {
      expect(site('Marquesina para 2 coches de 5,5 x 5 m y 2,4 m de alto, panel sándwich', StructureType.marquesina).isEmpty,
          isTrue);
      // la pendiente de la cubierta no es la del terreno
      expect(site('marquesina de 6 x 4 con pendiente del 10 %', StructureType.marquesina).sloped, isFalse);
    });
    test('el desnivel de una escalera es su altura', () {
      expect(site('escalera para salvar un desnivel de 2,8 m', StructureType.escalera).sloped, isFalse);
      expect(parsePrompt('escalera para salvar un desnivel de 2,8 m').height, 2.8);
      expect(parsePrompt('escalera con un desnivel de 3,2 m').height, 3.2);
    });
  });

  group('lectura del soporte', () {
    test('canto de forjado, peto, muro y coronación', () {
      final a = site('barandilla de 6 m anclada al canto del forjado de 25 cm', StructureType.barandilla);
      expect((a.base, a.mount), ('forjado', 'lateral'));
      expect(a.slabThk, closeTo(0.25, 1e-9));
      final b = site('pérgola de 4 x 3 m adosada a la pared de ladrillo hueco de la vivienda', StructureType.marquesina);
      expect((b.base, b.mount, b.baseMaterial), ('muro', 'lateral', 'ladrillo hueco'));
      final c = site('valla de 12 m sobre murete de 50 cm de bloque', StructureType.valla);
      expect((c.base, c.mount), ('muro', 'coronacion'));
      expect(c.wallH, closeTo(0.5, 1e-9));
      final d = site('barandilla atornillada al peto de la terraza', StructureType.barandilla);
      expect((d.base, d.mount), ('peto', 'lateral'));
    });
    test('solera, forjado, terreno, roca, pavimento, madera y cubierta', () {
      expect(site('marquesina de 6 x 5 sobre solera').base, 'solera');
      expect(site('pérgola de 4 x 4 en la azotea').base, 'forjado');
      expect(site('valla de 30 m en terreno natural con postes hincados', StructureType.valla).base, 'terreno');
      expect(site('valla de 30 m en terreno natural con postes hincados', StructureType.valla).postFix, 'hincado');
      expect(site('pérgola sobre roca').base, 'roca');
      expect(site('marquesina en un patio de adoquín').base, 'pavimento');
      expect(site('pérgola sobre una tarima de madera').base, 'madera');
      expect(site('estructura para placas sobre la cubierta de la nave existente').base, 'cubierta');
    });
    test('obstáculos con posición', () {
      final a = site('marquesina de 6 x 5 m sobre solera, hay una bajante a 3 m y una arqueta');
      expect(a.obstacles.map((o) => o.kind), containsAll(['bajante', 'arqueta']));
      expect(a.obstacles.firstWhere((o) => o.kind == 'bajante').at, 3);
    });
    test('irregular y pies regulables', () {
      final a = site('altillo de 6 x 4 sobre suelo irregular con pies regulables');
      expect(a.irregular, isTrue);
      expect(a.levelers, isTrue);
    });
  });

  group('las cifras del sitio no son medidas de la estructura', () {
    test('largo, alto y pendiente de cubierta se conservan', () {
      final a = parsePrompt('valla de 20 m y 1,5 m de alto en una parcela con un desnivel de 1,2 m');
      expect((a.length, a.height), (20, 1.5));
      final b = parsePrompt('barandilla de rampa de 8 m con pendiente del 6 %');
      expect(b.length, 8);
      expect(b.site.slopePct, 6);
      final c = parsePrompt('Marquesina de 5,5 x 5 m y 2,4 m de alto en terreno con pendiente del 8 %');
      expect((c.length, c.width, c.height), (5.5, 5, 2.4));
      expect(c.slopePct, 5, reason: 'la pendiente del terreno no cambia la de la cubierta');
      final d = parsePrompt('valla de 12 m sobre murete de 50 cm de bloque');
      expect(d.height, 2.0);
      final e = understand('valla de 12 m sobre murete de 50 cm de bloque');
      expect(e.spec.height, 2.0, reason: 'el murete no es una barandilla sobre peto');
    });
  });

  group('geometría', () {
    test('marquesina en pendiente: pilares del lado bajo más largos y zapatas a su cota', () {
      final d = designFromPrompt('marquesina de 6 x 4 m y 2,5 m de alto en terreno con pendiente del 10 %');
      expect(d.terrain, isNotNull);
      final cols = d.members.where((m) => m.role == MemberRole.column && m.a.y.abs() < 0.01).toList();
      final lens = cols.map((m) => m.length).toList();
      expect(lens.reduce(math.max) - lens.reduce(math.min), closeTo(0.6, 0.02), reason: 'misma fila, 6 m al 10 %');
      expect(d.footings.map((f) => f.z).reduce(math.min), closeTo(-0.6, 0.02));
      expect(d.checks.any((c) => c.element.contains('desnivel')), isTrue);
      expect(d.surfaces.any((s) => s.kind == SurfaceKind.ground), isTrue);
    });
    test('valla en pendiente suave: largueros inclinados, postes verticales', () {
      final d = designFromPrompt('valla de 10 m y 1,5 m de alto en terreno con pendiente del 10 %');
      final posts = d.members.where((m) => _vert(m) && (m.role == MemberRole.post || m.role == MemberRole.column)).toList();
      expect(posts, isNotEmpty);
      final rails = d.members.where((m) => !_vert(m) && (m.b.x - m.a.x).abs() > 0.5).toList();
      expect(rails.any((m) => (m.a.z - m.b.z).abs() > 0.05), isTrue, reason: 'largueros inclinados');
      final lastPost = posts.reduce((a, b) => a.a.x > b.a.x ? a : b);
      expect(math.min(lastPost.a.z, lastPost.b.z), closeTo(-lastPost.a.x * 0.1, 0.02));
    });
    test('valla escalonada: largueros horizontales a distinta cota', () {
      final d = designFromPrompt('valla escalonada de 10 m y 1,5 m de alto en terreno con desnivel de 1 m');
      final rails = d.members.where((m) => !_vert(m) && (m.b.x - m.a.x).abs() > 0.5).toList();
      expect(rails.every((m) => (m.a.z - m.b.z).abs() < 1e-6), isTrue);
      final zs = rails.map((m) => m.a.z.toStringAsFixed(2)).toSet();
      expect(zs.length, greaterThan(2));
    });
    test('cancela abatible en pendiente avisa del roce', () {
      final d = designFromPrompt('cancela abatible de 4 m de hueco y 1,8 m de alto en una calle con pendiente del 10 %');
      expect(d.warnings.join(), contains('Cancela abatible'));
    });
  });

  group('cimentación y anclajes', () {
    test('canto de forjado: placa lateral y anclaje químico lateral', () {
      final d = designFromPrompt('barandilla de 6 m anclada al canto del forjado de 25 cm');
      expect(d.plates.any((p) => p.mark == 'PL'), isTrue);
      expect(d.bolts.any((b) => b.description.contains('lateral')), isTrue);
      final post = d.members.firstWhere((m) => m.role == MemberRole.post);
      expect(math.min(post.a.z, post.b.z), lessThan(-0.1), reason: 'el montante baja por el canto');
    });
    test('sobre solera: sin zapatas y con anclaje químico', () {
      final d = designFromPrompt('marquesina de 6 x 5 m sobre solera');
      expect(d.footingSize, 0);
      expect(d.bolts.any((b) => b.description == 'Anclaje químico'), isTrue);
    });
    test('fábrica hueca: tamiz', () {
      final d = designFromPrompt('pérgola de 4 x 3 m adosada a la pared de ladrillo hueco de la vivienda');
      expect(d.bolts.any((b) => b.spec.contains('tamiz')), isTrue);
    });
    test('valla sobre murete: sube a la coronación y se dibuja el murete', () {
      final d = designFromPrompt('valla de 12 m sobre murete de 50 cm de bloque');
      final zMin = d.members.fold<double>(9, (s, m) => math.min(s, math.min(m.a.z, m.b.z)));
      expect(zMin, closeTo(0.5, 0.01));
      expect(d.surfaces.where((s) => s.kind == SurfaceKind.wall), isNotEmpty);
    });
    test('bajante junto a un pilar', () {
      final d = designFromPrompt('marquesina de 6 x 5 m sobre solera, hay una bajante a 3 m');
      expect(d.warnings.any((w) => w.startsWith('Bajante a 3 m')), isTrue);
    });
  });

  group('planos', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    final out = Platform.environment['HERRERO_OUT'];
    setUpAll(() async {
      final loader = FontLoader('Roboto')
        ..addFont(rootBundle.load('assets/fonts/Roboto-Regular.ttf'))
        ..addFont(rootBundle.load('assets/fonts/Roboto-Bold.ttf'));
      await loader.load();
    });
    const prompts = {
      'marquesina_pendiente': 'marquesina de 6 x 4 m y 2,5 m de alto en terreno con pendiente del 10 %',
      'nave_ladera': 'nave de 20 x 10 m en ladera con 2 m de desnivel a lo ancho',
      'valla_escalonada': 'valla escalonada de 10 m y 1,5 m de alto en terreno con desnivel de 1 m',
      'pergola_bancales': 'pérgola de 6 x 4 en bancales, 3 niveles con 40 cm de desnivel cada uno',
    };
    prompts.forEach((name, p) {
      testWidgets('planos en terreno no llano: $name', (tester) async {
        await tester.runAsync(() async {
          final d = designFromPrompt(p);
          final sheets = buildSheets(d);
          for (final s in sheets) {
            final (x0, y0, x1, y1) = s.bounds;
            expect(x0, greaterThanOrEqualTo(-1), reason: '${s.number} se sale por la izquierda');
            expect(y0, greaterThanOrEqualTo(-1), reason: '${s.number} se sale por abajo');
            expect(x1, lessThanOrEqualTo(s.width + 1), reason: '${s.number} se sale por la derecha');
            expect(y1, lessThanOrEqualTo(s.height + 1), reason: '${s.number} se sale por arriba');
          }
          // algún alzado dibuja el terreno inclinado o escalonado
          final terrain = sheets
              .expand((s) => s.ents)
              .whereType<CLine>()
              .where((l) => l.layer == CadLayer.terreno)
              .toList();
          expect(terrain.any((l) => (l.y1 - l.y2).abs() > 0.5) || terrain.map((l) => l.y1.round()).toSet().length > 2,
              isTrue);
          if (out != null) {
            for (final s in sheets) {
              final img = await paintToImage((c, sz) => CadPainter(s).paint(c, sz), const Size(1680, 1188), 1);
              final bd = await img.toByteData(format: ui.ImageByteFormat.png);
              File('$out/site_${name}_${s.number}.png').writeAsBytesSync(bd!.buffer.asUint8List());
            }
          }
        });
      });
    });
  });
}
