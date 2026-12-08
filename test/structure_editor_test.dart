// Editor gráfico de la estructura: dibujar con ratón y dedo, apoyos, deshacer
// y calcular la ficha a partir del dibujo.
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:herrero/engine/designer.dart';
import 'package:herrero/engine/drawing.dart';
import 'package:herrero/engine/model.dart';
import 'package:herrero/screens/project_screen.dart';
import 'package:herrero/screens/structure_editor_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<StructureEditorScreenState> open(WidgetTester tester, {StructureDrawing? dr, Size size = const Size(1400, 900)}) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: StructureEditorScreen(drawing: dr ?? StructureDrawing())));
    await tester.pump();
    return tester.state<StructureEditorScreenState>(find.byType(StructureEditorScreen));
  }

  testWidgets('dibuja un pórtico arrastrando y lo calcula', (tester) async {
    final st = await open(tester);
    final canvas = find.byKey(const ValueKey('lienzo-estructura'));
    expect(canvas, findsOneWidget);
    Offset at(double u, double v) => tester.getTopLeft(canvas) + st.toScreen(u, v);
    // dos pilares y una viga (arrastre con el ratón)
    for (final (a, b) in [((0.0, 0.0), (0.0, 3.0)), ((6.0, 0.0), (6.0, 3.0)), ((0.0, 3.0), (6.0, 3.0))]) {
      final g = await tester.startGesture(at(a.$1, a.$2), kind: PointerDeviceKind.mouse);
      await g.moveTo(at((a.$1 + b.$1) / 2, (a.$2 + b.$2) / 2));
      await g.moveTo(at(b.$1, b.$2));
      await g.up();
      await tester.pump();
    }
    final dr = st.drawing;
    expect(dr.bars.length, 3);
    expect(dr.bars.where((b) => b.role == MemberRole.column).length, 2);
    expect(dr.bars.where((b) => b.role == MemberRole.beam).length, 1);
    expect(dr.nodes.where((n) => n.support == DrawSupport.fixed).length, 2);
    expect(dr.barLength(dr.bars.last), closeTo(6, 0.01));

    // deshacer y rehacer
    st.undo();
    await tester.pump();
    expect(st.drawing.bars.length, 2);
    st.redo();
    await tester.pump();
    expect(st.drawing.bars.length, 3);

    // calcular abre la ficha con despiece
    await tester.tap(find.byKey(const ValueKey('calcular-dibujo')));
    await tester.pumpAndSettle();
    expect(find.byType(ProjectScreen), findsOneWidget);
    final ps = tester.widget<ProjectScreen>(find.byType(ProjectScreen));
    expect(ps.design.spec.drawing, isNotNull);
    expect(ps.design.pieces, isNotEmpty);
  });

  testWidgets('barra tocando inicio y final, apoyo y borrar', (tester) async {
    final st = await open(tester, size: const Size(800, 1200));
    final canvas = find.byKey(const ValueKey('lienzo-estructura'));
    Offset at(double u, double v) => tester.getTopLeft(canvas) + st.toScreen(u, v);
    await tester.tapAt(at(1, 0));
    await tester.pump();
    await tester.tapAt(at(1, 2.5));
    await tester.pump();
    expect(st.drawing.bars.length, 1);
    expect(st.drawing.barLength(st.drawing.bars.single), closeTo(2.5, 0.01));
    // apoyo: empotrado -> articulado
    await tester.tap(find.byKey(const ValueKey('herramienta-support')));
    await tester.pump();
    await tester.tapAt(at(1, 0));
    await tester.pump();
    expect(st.drawing.nodes.first.support, DrawSupport.pinned);
    // borrar la barra
    await tester.tap(find.byKey(const ValueKey('herramienta-erase')));
    await tester.pump();
    await tester.tapAt(at(1, 1.2));
    await tester.pump();
    expect(st.drawing.bars, isEmpty);
  });

  testWidgets('elegir una barra y fijar su perfil y su longitud', (tester) async {
    final st = await open(tester, dr: StructureDrawing.canopy());
    final canvas = find.byKey(const ValueKey('lienzo-estructura'));
    Offset at(double u, double v) => tester.getTopLeft(canvas) + st.toScreen(u, v);
    await tester.tap(find.byKey(const ValueKey('herramienta-select')));
    await tester.pump();
    await tester.tapAt(at(0, 1.2)); // pilar izquierdo
    await tester.pump();
    expect(find.text('Barra 1'), findsOneWidget);
    final perfil = find.widgetWithText(TextField, 'Perfil (Automático = lo elige la app)');
    await tester.enterText(perfil, 'SHS 100x4');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(st.drawing.bars.first.profile, 'SHS 100x4');
    final largo = find.widgetWithText(TextField, 'Longitud');
    await tester.enterText(largo, '3,1');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(st.drawing.barLength(st.drawing.bars.first), closeTo(3.1, 0.001));
    final d = designFromSpec(st.buildSpec(), '');
    expect(d.members.firstWhere((m) => m.role == MemberRole.column).profile.name, 'SHS 100x4');
  });

  testWidgets('desde la ficha: editar el dibujo y volver con la estructura cambiada', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final d = designFromPrompt('Marquesina para 2 coches de 5,5 x 5 m y 2,4 m de alto, panel sándwich, galvanizada');
    await tester.pumpWidget(MaterialApp(home: ProjectScreen(design: d)));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('editar-dibujo')));
    await tester.pumpAndSettle();
    final st = tester.state<StructureEditorScreenState>(find.byType(StructureEditorScreen));
    expect(st.drawing.bars, isNotEmpty);
    expect(st.drawing.frames, greaterThan(1));
    st.edit(() => st.drawing.frames = st.drawing.frames + 1);
    await tester.tap(find.byKey(const ValueKey('calcular-dibujo')));
    await tester.pumpAndSettle();
    expect(find.byType(StructureEditorScreen), findsNothing);
  });
}
