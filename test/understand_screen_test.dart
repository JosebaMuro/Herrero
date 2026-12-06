// Ficha de interpretación: sale al instante con las reglas, se puede corregir
// y lleva al cálculo. Sin modelos instalados funciona igual.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:herrero/ai/learned_examples.dart';
import 'package:herrero/engine/model.dart';
import 'package:herrero/screens/project_screen.dart';
import 'package:herrero/screens/understand_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    // cada prueba con sus correcciones guardadas (vacías)
    LearnedExamples.instance.dirOverride = Directory.systemTemp.createTempSync('learned');
    await LearnedExamples.instance.clear();
  });

  Future<void> pump(WidgetTester tester, String prompt) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: UnderstandScreen(prompt: prompt)));
    await tester.pump(const Duration(milliseconds: 100));
  }

  testWidgets('ficha deducida y corrección del usuario', (tester) async {
    await pump(tester, 'un techado para aparcar tres coches');
    expect(find.text('Lo que he entendido'), findsOneWidget);
    expect(find.text(StructureType.marquesina.label), findsOneWidget);
    expect(find.text('7,50 m'), findsOneWidget);
    expect(find.text('deducido'), findsWidgets);
    // resumen de lo que se va a dibujar, arriba
    expect(find.text('Lo que voy a dibujar'), findsOneWidget);
    expect(find.text('7,50 m de largo'), findsOneWidget);
    // falta la cubierta: se pregunta con respuestas rápidas
    await tester.scrollUntilVisible(find.text('¿De qué será la cubierta?'), 200);
    expect(find.text('¿De qué será la cubierta?'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Altura libre'), -200);

    await tester.tap(find.text('Altura libre'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '3,2');
    await tester.tap(find.text('Aceptar'));
    await tester.pumpAndSettle();
    expect(find.text('3,20 m'), findsOneWidget);
    expect(find.text('cambiado por ti'), findsOneWidget);

    await tester.scrollUntilVisible(find.textContaining('3 plazas'), 200);
    expect(find.textContaining('3 plazas'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Policarbonato'), -200);
    await tester.tap(find.text('Policarbonato'));
    await tester.pumpAndSettle();
    expect(find.text('¿De qué será la cubierta?'), findsNothing);
  });

  testWidgets('cambiar la tipología y calcular', (tester) async {
    await pump(tester, 'marquesina para 2 coches de 5,5 x 5 m');
    await tester.tap(find.text(StructureType.marquesina.label));
    await tester.pumpAndSettle();
    await tester.tap(find.text(StructureType.nave.label).last);
    await tester.pumpAndSettle();
    expect(find.text('Luz (ancho)'), findsOneWidget);
    expect(find.text('cambiado por ti'), findsWidgets);

    await tester.scrollUntilVisible(find.textContaining('Toca un dato para cambiarlo'), 200);
    await tester.tap(find.text('Calcular estructura'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(ProjectScreen), findsOneWidget);
  });

  testWidgets('elegir la forma de la escalera', (tester) async {
    await pump(tester, 'escalera de 3 m de altura');
    expect(find.text('Forma'), findsOneWidget);
    expect(find.text('Recta'), findsOneWidget);
    await tester.tap(find.text('Forma'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('De caracol'));
    await tester.pumpAndSettle();
    expect(find.text('De caracol'), findsOneWidget);
    expect(find.text('Diámetro'), findsOneWidget);
    expect(find.text('cambiado por ti'), findsWidgets);
  });

  testWidgets('el resumen se corrige tocándolo y se guarda como ejemplo', (tester) async {
    await pump(tester, 'barandilla de 6 m y 80 cm de alto para la terraza');
    expect(find.text('6 m'), findsWidgets);
    // la norma pide 0,90 m: se pregunta con arreglos
    expect(find.text('Norma y medidas'), findsOneWidget);
    expect(find.textContaining('CTE DB-SUA 1'), findsWidgets);
    await tester.tap(find.text('0,80 m de alto'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '1,1');
    await tester.tap(find.text('Aceptar'));
    await tester.pumpAndSettle();
    expect(find.text('1,10 m de alto'), findsOneWidget);
    expect(find.text('Norma y medidas'), findsNothing);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    final l = await tester.runAsync(() => LearnedExamples.instance.load());
    expect(l!.single.$1, 'barandilla de 6 m y 80 cm de alto para la terraza');
    expect(l.single.$2, contains('"alto_m": 1.1'));
  });

  testWidgets('piezas de una descripción compuesta', (tester) async {
    await pump(tester, 'altillo de 6 x 4 a 3 m con escalera de acceso y barandilla en el frente');
    expect(find.text('Piezas y cómo van'), findsOneWidget);
    expect(find.text('Calcular también la escalera'), findsOneWidget);
    await tester.tap(find.text('Calcular también la escalera'));
    await tester.pumpAndSettle();
    expect(find.textContaining('escalera para subir 3 m al altillo'), findsOneWidget);
  });
}
