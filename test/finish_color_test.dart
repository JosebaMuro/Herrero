import 'package:flutter_test/flutter_test.dart';
import 'package:herrero/ai/photo_prompt.dart';
import 'package:herrero/engine/designer.dart';
import 'package:herrero/engine/parser.dart';
import 'package:herrero/ui/finish_picker.dart';
import 'package:herrero/views/render_view.dart';
import 'package:material_ui/material_ui.dart';

/// Acabado/material y color RAL por separado en el render y la foto IA.
void main() {
  group('RAL', () {
    test('código y nombres', () {
      expect(ralFromText('lacado RAL 9005')!.code, 9005);
      expect(ralFromText('ral9016')!.code, 9016);
      expect(ralFromText('gris antracita')!.code, 7016);
      expect(ralFromText('gris claro')!.code, 7035);
      expect(ralFromText('marrón')!.code, 8017);
      expect(ralFromText('plataforma de 3 m'), isNull);
      expect(ralFromText('galvanizado en caliente'), isNull);
      // Código fuera de la tabla: color genérico de su familia.
      final c = ralFromText('RAL 6011')!;
      expect(c.code, 6011);
      expect(c.g, greaterThan(c.r));
    });
  });

  group('la descripción rellena acabado y color', () {
    final cases = <String, (Coating, int?)>{
      'barandilla de 4 m lacada RAL 9005': (Coating.lacado, 9005),
      'pérgola de 4 x 3 m lacada en negro': (Coating.lacado, 9005),
      'valla de 20 m galvanizada y lacada en verde': (Coating.galvaLacado, 6005),
      'valla de 20 m galvanizada': (Coating.galvanizado, null),
      'barandilla de inox de 3 m': (Coating.inox, null),
      'barandilla de aluminio de 3 m lacada RAL 7016': (Coating.aluminioLacado, 7016),
      'barandilla de aluminio de 3 m': (Coating.aluminio, null),
      'pérgola de corten de 3 x 3 m': (Coating.corten, null),
      'reja de 1 x 1,2 m en oxirón': (Coating.oxiron, 9005),
      'portón de 5 m lacado en blanco': (Coating.lacado, 9016),
      'barandilla de 6 m con pintura antioxidante': (Coating.lacado, 7016),
    };
    for (final e in cases.entries) {
      test(e.key, () {
        final s = parsePrompt(e.key);
        final f = finishFromSpec(s.finish);
        expect(f.coating, e.value.$1, reason: s.finish);
        expect(f.color?.code, e.value.$2, reason: s.finish);
      });
    }
    test('la ficha lleva el RAL', () {
      expect(parsePrompt('barandilla de 4 m lacada RAL 9005').finish, contains('RAL 9005'));
      expect(parsePrompt('portón de 5 m lacado en blanco').finish, 'lacado en blanco (RAL 9016)');
    });
  });

  group('elegir por separado', () {
    test('color sobre material natural pasa a su versión lacada', () {
      final f = Finish.galvanizado.withColor(ralByCode(9005));
      expect(f.coating, Coating.galvaLacado);
      expect(f.color!.code, 9005);
      expect(f.withColor(null), Finish.galvanizado);
      expect(Finish.aluminio.withColor(ralByCode(9016)).coating, Coating.aluminioLacado);
    });
    test('cambiar el acabado conserva el color si admite pintura', () {
      final f = Finish(Coating.lacado, ralByCode(3000));
      expect(f.withCoating(Coating.oxiron).color!.code, 3000);
      expect(f.withCoating(Coating.galvanizado).color, isNull);
      // Y al volver a un acabado pintado sin color, el suyo por defecto.
      expect(const Finish(Coating.lacado).color!.code, 7016);
    });
    test('mismo acabado, distinto color: distinto albedo y clave guardada', () {
      final a = Finish(Coating.lacado, ralByCode(9005));
      final b = Finish(Coating.lacado, ralByCode(6005));
      expect(a == b, isFalse);
      expect(a.albedo.y, lessThan(b.albedo.y));
      expect(a.name, 'lacado:9005');
      expect(Finish.parse(a.name), a);
      expect(Finish.parse('galvanizado'), Finish.galvanizado);
    });
    test('proyectos guardados con los acabados antiguos', () {
      expect(Finish.parse('pintadoGris'), Finish(Coating.lacado, ralByCode(7016)));
      expect(Finish.parse('pintadoRojo')!.coating, Coating.imprimacion);
      expect(Finish.parse('negro')!.color!.code, 9005);
      expect(Finish.parse('blanco')!.color!.code, 9016);
      expect(Finish.parse('corten'), Finish.corten);
      expect(Finish.parse('xyz'), isNull);
    });
  });

  group('foto IA según el color', () {
    final d = designFromPrompt('barandilla de 4 m de largo y 1,1 m de alto');
    test('el prompt dice acabado y color', () {
      final p = photoPrompt(d, Finish(Coating.galvaLacado, ralByCode(7016)), PhotoScene.sunny);
      expect(p, contains('anthracite grey powder coated galvanized steel'));
      expect(photoPrompt(d, Finish(Coating.lacado, ralByCode(3000)), PhotoScene.sunny), contains('flame red'));
      expect(photoPrompt(d, Finish.galvanizado, PhotoScene.sunny), contains('galvanized'));
    });
    test('losa oscura para colores claros, clara para oscuros', () {
      expect(lightFinish(Finish(Coating.lacado, ralByCode(9016))), isTrue);
      expect(lightFinish(Finish(Coating.lacado, ralByCode(7035))), isTrue);
      expect(lightFinish(Finish(Coating.lacado, ralByCode(1015))), isTrue);
      expect(lightFinish(Finish(Coating.lacado, ralByCode(9005))), isFalse);
      expect(lightFinish(Finish(Coating.lacado, ralByCode(3000))), isFalse);
      expect(lightFinish(Finish.galvanizado), isFalse);
      expect(photoSetting(PhotoScene.sunny, Finish(Coating.aluminioLacado, ralByCode(9010))), contains('dark'));
    });
    test('verde sobre césped: el fondo pasa a grava', () {
      final green = Finish(Coating.lacado, ralByCode(6005));
      expect(lawnClash(green), isTrue);
      expect(photoSetting(PhotoScene.sunny, green), contains('gravel'));
      expect(aiBackdrop(PhotoScene.sunny, green).ground[0], greaterThan(0.3));
      expect(lawnClash(Finish(Coating.lacado, ralByCode(9005))), isFalse);
      expect(lawnClash(Finish.galvanizado), isFalse);
      expect(lawnClash(Finish(Coating.lacado, ralByCode(7016))), isFalse);
      expect(photoSetting(PhotoScene.sunny, Finish.galvanizado), contains('lawn'));
    });
  });

  testWidgets('selector del render: acabado y color en filas separadas', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var f = Finish.galvanizado;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(
          builder: (ctx, set) => FinishPicker(finish: f, onChanged: (v) => set(() => f = v)),
        ),
      ),
    ));
    expect(find.text('Acabado'), findsOneWidget);
    expect(find.text('Color'), findsOneWidget);
    await tester.tap(find.byTooltip('RAL 9005 Negro intenso'));
    await tester.pump();
    expect(f, Finish(Coating.galvaLacado, ralByCode(9005)));
    expect(find.text('Galvanizado + lacado · RAL 9005 Negro intenso'), findsOneWidget);
    await tester.tap(find.text('Natural'));
    await tester.pump();
    expect(f, Finish.galvanizado);
    await tester.ensureVisible(find.text('Más RAL…'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Más RAL…'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '7016');
    await tester.pump();
    await tester.tap(find.text('RAL 7016 Gris antracita').last);
    await tester.pumpAndSettle();
    expect(f, Finish(Coating.galvaLacado, ralByCode(7016)));
  });
}
