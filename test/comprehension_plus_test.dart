// Mejoras de comprensión de la v4.3.0-i: resumen editable, piezas de una
// descripción compuesta, correcciones sin límite buscadas por parecido,
// comprobación de norma y geometría, y voz más croquis.
import 'package:flutter_test/flutter_test.dart';
import 'package:herrero/engine/comprehension_aids.dart';
import 'package:herrero/engine/composition.dart';
import 'package:herrero/engine/model.dart';
import 'package:herrero/engine/summary.dart';
import 'package:herrero/engine/understanding.dart';
import 'package:herrero/engine/voice_sketch.dart';
import 'package:herrero/screens/sketch_screen.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('resumen de lo entendido', () {
    test('una frase con cada dato tocable', () {
      final u = understand('Marquesina para 2 coches de 5,5 x 5 m y 2,4 m de alto, panel sándwich, galvanizada, en Burgos');
      expect(summaryText(u),
          'Marquesina, 5,50 m de largo, 5 m de fondo, 2,40 m de alto, cubierta de panel sándwich, galvanizado en caliente, en Burgos');
      final fields = summarize(u).where((p) => p.field != null).map((p) => p.field).toList();
      expect(fields, ['type', 'length', 'width', 'height', 'roofing', 'finish', 'city']);
      expect(summarize(u).firstWhere((p) => p.field == 'length').source, DataSource.text);
    });

    test('barandilla sobre peto y escalera en L', () {
      expect(summaryText(understand('barandilla recta de 4,2 m de 1,10 m de alto sobre peto de 30 cm')),
          'Barandilla, 4,20 m, 1,40 m de alto por dentro, sobre el peto de 30 cm');
      expect(summaryText(understand('escalera en L con barandilla y rellano para subir 3,5 m')),
          'Escalera en L, sube 3,50 m, 1 m de ancho, con barandilla, con meseta');
    });
  });

  group('descripciones compuestas', () {
    test('piezas, lado y tramo', () {
      final c = decompose('escalera en U con barandilla a ambos lados en los dos tramos y meseta de 1 x 2',
          main: StructureType.escalera);
      expect(c.main!.name, 'escalera en U');
      expect(c.pieces.map((p) => p.kind), ['escalera', 'barandilla', 'meseta']);
      expect(c.of('barandilla').map((r) => r.text), containsAll(['a ambos lados', 'en los dos tramos']));
      expect(c.of('meseta').single.kind, 'parte de');
      expect(c.forLlm, contains('Piezas que nombra la petición'));
    });

    test('otra estructura que se calcula aparte', () {
      final u = understand('altillo de 6 x 4 a 3 m con escalera de acceso y barandilla en el frente');
      final c = u.composition;
      expect(c.separate.map((p) => p.kind), ['escalera']); // la barandilla va en el altillo
      expect(piecePrompt(c, c.separate.single, u.spec), 'escalera para subir 3 m al altillo');
      expect(understand(piecePrompt(c, c.separate.single, u.spec)).spec.height, 3);
    });

    test('lo que es destino o soporte no es pieza', () {
      final c = decompose('pasarela de 10 m entre dos naves', main: StructureType.pasarela);
      expect(c.pieces.map((p) => p.kind), ['pasarela']);
      expect(c.compound, isFalse);
      expect(llmUser('escalera en L con barandilla'), contains('barandilla (en la escalera)'));
    });
  });

  group('norma y geometría', () {
    test('la escalera de un tramo de 4 m pide meseta y se arregla con un toque', () {
      final u = understand('escalera recta de 4 m de alto y 1 m de ancho');
      final c = u.checks.singleWhere((c) => c.rule.contains('§4.2.2'));
      expect(c.blocking, isTrue);
      expect(u.blocked, isTrue);
      final fix = c.fixes.first;
      expect(fix.$2, 'variant');
      final fixed = understand('escalera recta de 4 m de alto y 1 m de ancho', overrides: {fix.$2: fix.$3});
      expect(fixed.checks.where((c) => c.rule.contains('§4.2.2')), isEmpty);
    });

    test('barandilla baja y peto', () {
      expect(understand('barandilla de 6 m y 80 cm de alto').checks.single.fixes.first.$3, 0.9);
      // sobre el peto cuenta el peto: 0,7 + 0,2 = 0,9
      expect(understand('barandilla de 5 m y 0,7 m de alto sobre un peto de 20 cm').checks, isEmpty);
      // la de Joseba (tiestos sobre el peto) avisa pero no para
      expect(understand('barandilla de balcon con altura exterior de 390 mm e interior de 685 mm').blocked, isFalse);
    });

    test('medidas que no cuadran', () {
      final u = understand('valla de 20 m en 4 tramos de 6 m');
      expect(u.checks.single.text, contains('suman 24 m'));
      expect(u.checks.single.fixes.first.$3, 24.0);
    });
  });

  group('aprender la forma de hablar', () {
    test('parecido sin modelos', () {
      expect(textSimilarity('tejavana para la leña de 4 x 2', 'tejavanas para leña de 6 x 3'), greaterThan(0.6));
      expect(textSimilarity('tejavana para la leña', 'nave industrial en Soria'), lessThan(0.2));
      final pool = [for (var i = 0; i < 500; i++) ('petición $i', '{}'), ('chamizo para la leña', '{}')];
      expect(nearestExamples('un chamizo para guardar la leña', pool, k: 3).first.$1, 'chamizo para la leña');
    });

    test('una corrección parecida decide la tipología', () {
      // «chamizo» no es palabra del oficio: la app no sabe qué es
      final before = understand('chamizo de 4 x 3 para la leña');
      final learned = [('chamizo de 3 x 2 para la leña', fichaJson(StructureType.marquesina, {'variant': ''}))];
      final after = understand('chamizo de 4 x 3 para la leña', learned: learned);
      expect(after.type, StructureType.marquesina);
      expect(after.learnedFrom, 'chamizo de 3 x 2 para la leña');
      expect(after.spec.length, 4);
      // lo que dice claro el texto manda
      expect(understand('nave de 20 x 10', learned: learned).type, StructureType.nave);
      expect(before.learnedFrom, isNull);
    });
  });

  group('voz y croquis', () {
    test('limpia el dictado', () {
      expect(cleanDictation('marquesina de cinco coma cinco por cinco metros'), 'Marquesina de 5,5 por cinco metros');
      expect(cleanDictation('nave de 20 equis 10'), 'Nave de 20 x 10');
      expect(cleanDictation('barandilla de 1 punto 10 de alto'), 'Barandilla de 1,10 de alto');
    });

    test('junta lo dicho con las cotas del croquis', () {
      expect(combineVoiceSketch('marquesina para dos coches, panel sándwich', 'Marquesina de 5 x 3 m, altura al alero 2,5 m'),
          'marquesina para dos coches, panel sándwich, cotas del croquis: de 5 x 3 m, altura al alero 2,5 m');
      // lo que ya dice el texto no se repite
      expect(combineVoiceSketch('marquesina de 5 x 3 m', 'Marquesina de 5 x 3 m, altura al alero 2,5 m'),
          'marquesina de 5 x 3 m, cotas del croquis: altura al alero 2,5 m');
      expect(combineVoiceSketch('', 'Nave de 20 x 10 m'), 'Nave de 20 x 10 m');
      final u = understand(combineVoiceSketch('marquesina para dos coches', 'Marquesina de 5 x 3 m, altura al alero 2,5 m'));
      expect([u.spec.length, u.spec.width, u.spec.height], [5, 3, 2.5]);
    });

    testWidgets('se dibuja, se deshace y sin dibujo no se lee', (tester) async {
      tester.view.physicalSize = const Size(1080, 2000);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const MaterialApp(home: SketchScreen(text: 'marquesina para dos coches')));
      expect(find.text('marquesina para dos coches'), findsOneWidget);
      await tester.tap(find.text('Leer croquis y cotas'));
      await tester.pump();
      expect(find.text('Dibuja primero el croquis con sus cotas.'), findsOneWidget);
      final lienzo = find.byKey(const ValueKey('lienzo'));
      await tester.drag(lienzo, const Offset(200, 0));
      await tester.drag(lienzo, const Offset(0, 120));
      await tester.pump();
      final undo = find.widgetWithIcon(IconButton, Icons.undo);
      expect(tester.widget<IconButton>(undo).onPressed, isNotNull);
      await tester.tap(undo);
      await tester.tap(undo);
      await tester.pump();
      expect(tester.widget<IconButton>(undo).onPressed, isNull);
    });
  });
}
