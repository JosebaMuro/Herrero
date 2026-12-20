// Editor gráfico de la estructura: dibujar con ratón y dedo, apoyos, deshacer
// y calcular la ficha a partir del dibujo.
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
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
    final st = await open(tester, dr: StructureDrawing.platform(span: 6, height: 3));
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

  testWidgets('copiar y pegar un pilar con el teclado y deshacer', (tester) async {
    final st = await open(tester, dr: StructureDrawing.platform(span: 6, height: 3));
    final canvas = find.byKey(const ValueKey('lienzo-estructura'));
    Offset at(double u, double v) => tester.getTopLeft(canvas) + st.toScreen(u, v);
    await tester.tap(find.byKey(const ValueKey('herramienta-select')));
    await tester.pump();
    await tester.tapAt(at(0, 1.2)); // pilar izquierdo
    await tester.pump();
    expect(st.selectedBars.single.role, MemberRole.column);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(find.byKey(const ValueKey('pegando')), findsOneWidget);
    final before = st.drawing.bars.length;
    await tester.tapAt(at(3, 0)); // el pie de la copia va a 3 m
    await tester.pump();
    expect(st.drawing.bars.length, before + 2);
    final copy = st.selectedBars.single;
    expect(copy.role, MemberRole.column);
    final foot = st.drawing.nodes[copy.a].v < st.drawing.nodes[copy.b].v ? st.drawing.nodes[copy.a] : st.drawing.nodes[copy.b];
    expect(foot.u, closeTo(3, 1e-6));
    expect(foot.support, DrawSupport.fixed);
    // la cabeza de la copia cae en la viga: queda unida (la viga se parte)
    expect(st.drawing.bars.where((b) => b.role == MemberRole.beam).length, 2);
    st.undo();
    await tester.pump();
    expect(st.drawing.bars.length, 3);
  });

  testWidgets('duplicar varios pilares con Ctrl+D y selección por rectángulo', (tester) async {
    final st = await open(tester, dr: StructureDrawing()..addBar(0, 0, 0, 3));
    final canvas = find.byKey(const ValueKey('lienzo-estructura'));
    Offset at(double u, double v) => tester.getTopLeft(canvas) + st.toScreen(u, v);
    await tester.tap(find.byKey(const ValueKey('herramienta-select')));
    await tester.pump();
    await tester.tapAt(at(0, 1.5));
    await tester.pump();
    st.setDuplicateShift(du: 5, copies: 3);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyD);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(st.drawing.bars.length, 4);
    expect(st.drawing.uMax, closeTo(15, 1e-6));
    await tester.tap(find.byTooltip('Encajar el dibujo'));
    await tester.pump();
    // rectángulo con el ratón alrededor de los dos primeros pilares
    final g = await tester.startGesture(at(-0.5, 3.5), kind: PointerDeviceKind.mouse);
    await g.moveTo(at(2, 2));
    await g.moveTo(at(6, -0.5));
    await g.up();
    await tester.pump();
    expect(st.selectedBars.length, 2);
    expect(find.textContaining('Selección: 2 barras'), findsOneWidget);
    // y se borran juntos
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pump();
    expect(st.drawing.bars.length, 2);
  });

  testWidgets('vista 3D: girar, dibujar una correa entre pórticos y pegar a otro fondo', (tester) async {
    final st = await open(tester, dr: StructureDrawing.gable(span: 10, eave: 4, frames: 3, spacing: 5));
    // pasar a 3D crea los pórticos, correas y cruces
    await tester.tap(find.byKey(const ValueKey('pasar-3d')));
    await tester.pumpAndSettle();
    expect(st.drawing.is3d, isTrue);
    expect(st.view, EditView.iso);
    final canvas = find.byKey(const ValueKey('lienzo-estructura'));
    Offset at(double u, double v, double w) => tester.getTopLeft(canvas) + st.toScreen(u, v, w);
    // girar con la herramienta de girar
    final before = st.toScreen(10, 4, 10);
    await tester.tap(find.byKey(const ValueKey('herramienta-orbit')));
    await tester.pump();
    await tester.dragFrom(tester.getCenter(canvas), const Offset(60, 20));
    await tester.pump();
    expect(st.toScreen(10, 4, 10), isNot(equals(before)));
    // barra de un nudo a otro de distinto fondo
    await tester.tap(find.byKey(const ValueKey('herramienta-bar')));
    await tester.pump();
    final nb = st.drawing.bars.length;
    await tester.tapAt(at(0, 0, 0));
    await tester.pump();
    await tester.tapAt(at(0, 4, 10)); // diagonal de fachada a mano, dos vanos
    await tester.pump();
    expect(st.drawing.bars.length, nb + 1);
    final nb2 = st.drawing.bars.last;
    expect((st.drawing.nodes[nb2.a].w - st.drawing.nodes[nb2.b].w).abs(), closeTo(10, 1e-6));
    // copiar esa barra y pegarla al otro lado (ancho 10) con el pie en el suelo
    st.edit(() {});
    await tester.tap(find.byKey(const ValueKey('herramienta-select')));
    await tester.pump();
    st.setDuplicateShift(du: 10);
    await tester.tap(find.byKey(const ValueKey('editar-duplicar')));
    await tester.pump();
    expect(st.drawing.bars.length, nb + 2);
    final dup = st.selectedBars.single;
    expect([st.drawing.nodes[dup.a].u, st.drawing.nodes[dup.b].u], everyElement(closeTo(10, 1e-6)));
    // vistas de alzado, planta y lateral con el teclado
    await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
    await tester.pump();
    expect(st.view, EditView.plan);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
    await tester.pump();
    expect(st.view, EditView.front);
    // y calcula la estructura 3D
    await tester.tap(find.byKey(const ValueKey('calcular-dibujo')));
    await tester.pumpAndSettle();
    final ps = tester.widget<ProjectScreen>(find.byType(ProjectScreen));
    expect(ps.design.spec.drawing!.is3d, isTrue);
    expect(ps.design.members.length, st.drawing.bars.length);
  });

  testWidgets('en alzado solo se editan las barras del plano de trabajo', (tester) async {
    final st = await open(tester, dr: StructureDrawing.gable3d(span: 10, eave: 4, frames: 3, spacing: 5));
    await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
    await tester.pump();
    expect(st.view, EditView.front);
    expect(st.planeValue, 0);
    final canvas = find.byKey(const ValueKey('lienzo-estructura'));
    Offset at(double u, double v) => tester.getTopLeft(canvas) + st.toScreen(u, v, st.planeValue);
    await tester.tap(find.byKey(const ValueKey('herramienta-select')));
    await tester.pump();
    await tester.tapAt(at(0, 2));
    await tester.pump();
    final col = st.selectedBars.single;
    expect(st.drawing.nodes[col.a].w, 0);
    // siguiente plano: fondo 5
    await tester.tap(find.byKey(const ValueKey('plano-siguiente')));
    await tester.pump();
    expect(st.planeValue, 5);
    await tester.tapAt(at(0, 2));
    await tester.pump();
    expect(st.drawing.nodes[st.selectedBars.single.a].w, 5);
    // copiar el pilar del plano 5 y pegarlo en el plano 5 a 5 m de ancho
    await tester.tap(find.byKey(const ValueKey('editar-copiar')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('editar-pegar')));
    await tester.pump();
    await tester.tapAt(at(5, 0));
    await tester.pump();
    final p = st.selectedBars.single;
    expect([st.drawing.nodes[p.a].w, st.drawing.nodes[p.b].w], everyElement(5));
  });

  testWidgets('barras encadenadas tocando y con la medida escrita', (tester) async {
    final st = await open(tester);
    final canvas = find.byKey(const ValueKey('lienzo-estructura'));
    Offset at(double u, double v) => tester.getTopLeft(canvas) + st.toScreen(u, v);
    await tester.tapAt(at(0, 0));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tapAt(at(0, 3));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tapAt(at(5, 3));
    await tester.pump(const Duration(milliseconds: 400));
    expect(st.drawing.bars.length, 2);
    expect(st.barStart, isNotNull); // sigue desde (5; 3)
    // medida escrita: 3 m hacia abajo con ángulo
    await tester.enterText(find.byKey(const ValueKey('medida')), '3<-90');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(st.drawing.bars.length, 3);
    final last = st.drawing.bars.last;
    final ends = [st.drawing.nodes[last.a], st.drawing.nodes[last.b]];
    expect(ends.any((n) => (n.u - 5).abs() < 1e-9 && n.v.abs() < 1e-9), isTrue);
    expect(st.drawing.nodes.where((n) => n.support == DrawSupport.fixed).length, 2);
    // desplazamiento horizontal;vertical
    await tester.enterText(find.byKey(const ValueKey('medida')), '2;1,5');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(st.drawing.nodes.any((n) => (n.u - 7).abs() < 1e-9 && (n.v - 1.5).abs() < 1e-9), isTrue);
    // tocar otra vez el último punto termina la cadena
    await tester.tapAt(at(7, 1.5));
    await tester.pump(const Duration(milliseconds: 400));
    expect(st.barStart, isNull);
    expect(st.drawing.bars.length, 4);
    // con una barra empezada, las cifras del teclado escriben la medida (no cambian de vista)
    await tester.tapAt(at(10, 0));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
    await tester.pump();
    expect(st.view, EditView.front);
    final field = tester.widget<TextField>(find.byKey(const ValueKey('medida')));
    expect(field.controller!.text, '2');
    expect(st.measuredEnd(const P3(0, 0, 0), '4<90')!.v, closeTo(4, 1e-9));
    expect(st.measuredEnd(const P3(1, 1, 0), '2;0')!.u, closeTo(3, 1e-9));
    expect(st.measuredEnd(const P3(0, 0, 0), 'hola'), isNull);
  });

  testWidgets('imán al punto medio y sobre la barra', (tester) async {
    final st = await open(tester, dr: StructureDrawing.platform(span: 6, height: 3));
    expect(st.snap(st.toWorld(st.toScreen(3.05, 3.02))), const P3(3, 3, 0));
    expect(st.lastSnap, SnapKind.mid);
    final p = st.snap(st.toWorld(st.toScreen(1.02, 2.98)));
    expect(st.lastSnap, SnapKind.onBar);
    expect(p.v, closeTo(3, 1e-9));
    expect(p.u, closeTo(1, 1e-9));
    // una barra que arranca sobre la viga la parte y queda unida
    final canvas = find.byKey(const ValueKey('lienzo-estructura'));
    Offset at(double u, double v) => tester.getTopLeft(canvas) + st.toScreen(u, v);
    final g = await tester.startGesture(at(1.02, 2.98), kind: PointerDeviceKind.mouse);
    await g.moveTo(at(1, 2));
    await g.moveTo(at(1, 0.6));
    await g.up();
    await tester.pump();
    expect(st.drawing.bars.where((b) => b.role == MemberRole.beam).length, 2);
  });

  testWidgets('arrastrar una barra la mueve y las flechas la empujan', (tester) async {
    final st = await open(tester, dr: StructureDrawing.platform(span: 6, height: 3));
    final canvas = find.byKey(const ValueKey('lienzo-estructura'));
    Offset at(double u, double v) => tester.getTopLeft(canvas) + st.toScreen(u, v);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyM); // herramienta Mover / elegir
    await tester.pump();
    expect(st.tool, EditTool.select);
    final g = await tester.startGesture(at(1.5, 3), kind: PointerDeviceKind.mouse);
    await g.moveTo(at(1.5, 3.4));
    await g.moveTo(at(1.5, 4));
    await g.up();
    await tester.pump();
    final beam = st.drawing.bars.firstWhere((b) => b.role == MemberRole.beam);
    expect(st.drawing.nodes[beam.a].v, closeTo(4, 1e-9));
    expect(st.drawing.nodes[beam.b].v, closeTo(4, 1e-9));
    expect(st.selectedBars.single, same(beam));
    // los pilares siguen unidos y se alargan
    expect(st.drawing.bars.where((b) => b.role == MemberRole.column).map(st.drawing.barLength), everyElement(closeTo(4, 1e-9)));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(st.drawing.nodes[beam.a].v, closeTo(3.75, 1e-9));
    st.undo();
    st.undo();
    await tester.pump();
    expect(st.drawing.vMax, closeTo(3, 1e-9));
  });

  testWidgets('pulsación larga: menú con partir; clic derecho: borrar', (tester) async {
    final st = await open(tester, dr: StructureDrawing.platform(span: 6, height: 3));
    final canvas = find.byKey(const ValueKey('lienzo-estructura'));
    Offset at(double u, double v) => tester.getTopLeft(canvas) + st.toScreen(u, v);
    await tester.longPressAt(at(1.5, 3));
    await tester.pumpAndSettle();
    expect(find.text('Partir por la mitad'), findsOneWidget);
    await tester.tap(find.text('Partir por la mitad'));
    await tester.pumpAndSettle();
    expect(st.drawing.bars.where((b) => b.role == MemberRole.beam).length, 2);
    // clic derecho sin arrastrar sobre el pilar izquierdo
    final g = await tester.startGesture(at(0, 1.5), kind: PointerDeviceKind.mouse, buttons: kSecondaryMouseButton);
    await g.up();
    await tester.pumpAndSettle();
    expect(find.text('Borrar barra'), findsOneWidget);
    await tester.tap(find.text('Borrar barra'));
    await tester.pumpAndSettle();
    expect(st.drawing.bars.where((b) => b.role == MemberRole.column).length, 1);
  });

  testWidgets('móvil: lupa al dibujar con el dedo y panel plegable', (tester) async {
    final st = await open(tester, size: const Size(400, 800));
    final canvas = find.byKey(const ValueKey('lienzo-estructura'));
    Offset at(double u, double v) => tester.getTopLeft(canvas) + st.toScreen(u, v);
    expect(st.panelOpen, isFalse);
    final g = await tester.startGesture(at(1, 0));
    await g.moveTo(at(1, 1));
    await g.moveTo(at(1, 2));
    await tester.pump();
    expect(st.showingLoupe, isTrue);
    await g.up();
    await tester.pump();
    expect(st.showingLoupe, isFalse);
    expect(st.drawing.bars.length, 1);
    // elegir la barra y abrir sus propiedades desde la barra de acciones
    await tester.tap(find.byKey(const ValueKey('herramienta-select')));
    await tester.pump();
    await tester.tapAt(at(1, 1));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const ValueKey('editar-propiedades')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('editar-propiedades')));
    await tester.pump();
    expect(st.panelOpen, isTrue);
    expect(find.text('Barra 1'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('panel-plegar')));
    await tester.pump();
    expect(st.panelOpen, isFalse);
  });
}
