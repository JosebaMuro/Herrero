// Interfaz táctil: detección, tema, gestos y menús de pulsación larga.
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:herrero/engine/designer.dart';
import 'package:herrero/screens/project_screen.dart';
import 'package:herrero/screens/projects_screen.dart';
import 'package:herrero/screens/settings_screen.dart';
import 'package:herrero/services/price_store.dart';
import 'package:herrero/services/project_store.dart';
import 'package:herrero/ui/touch.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _rpi = '''
I: Bus=0019 Vendor=0001 Product=0001 Version=0100
N: Name="gpio_keys"
B: PROP=0
B: EV=3
B: KEY=100000 0 0 0

I: Bus=0018 Vendor=0000 Product=0000 Version=0000
N: Name="raspberrypi-ts"
P: Phys=
B: PROP=2
B: EV=b
B: KEY=400 0 0 0 0 0 0 0 0 0 0
B: ABS=2608000 3
''';

const _laptop = '''
I: Bus=0018 Vendor=06cb Product=7e7e Version=0100
N: Name="SYNA7DB5:01 06CB:7E7E Touchpad"
B: PROP=5
B: EV=1b
B: KEY=e520 10000 0 0 0 0
B: ABS=2e0800000000003

I: Bus=0003 Vendor=046d Product=c52b Version=0111
N: Name="Logitech USB Receiver Mouse"
B: PROP=0
B: EV=17
B: KEY=ffff0000 0 0 0 0
B: REL=1943

I: Bus=0003 Vendor=056a Product=0357 Version=0110
N: Name="Wacom Intuos Pro M Pen"
B: PROP=1
B: EV=1b
B: ABS=1000f000003
''';

const _goodix = '''
I: Bus=0018 Vendor=0416 Product=038f Version=0100
N: Name="Goodix Capacitive TouchScreen"
B: PROP=0
B: EV=b
B: ABS=2658000 3
''';

ThemeData _app(bool touch) {
  final base = ThemeData(useMaterial3: true, extensions: const [TouchTheme(false)]);
  return touch ? touchTheme(base) : base;
}

void main() {
  group('detección de pantalla táctil en Linux', () {
    test('pantalla oficial de la Raspberry Pi (entrada directa)', () {
      expect(linuxHasTouchscreen(_rpi), isTrue);
    });
    test('panel táctil de portátil, ratón y tableta de lápiz no cuentan', () {
      expect(linuxHasTouchscreen(_laptop), isFalse);
    });
    test('por el nombre del dispositivo', () {
      expect(linuxHasTouchscreen(_goodix), isTrue);
    });
  });

  group('modo táctil', () {
    test('automático: se activa al tocar con el dedo, no con el ratón', () {
      final t = TouchUi.instance..reset();
      expect(t.active, isFalse);
      t.noteDown(PointerDeviceKind.mouse);
      expect(t.active, isFalse);
      t.noteDown(PointerDeviceKind.touch);
      expect(t.active, isTrue);
    });
    test('forzado gana a la detección y se guarda', () async {
      SharedPreferences.setMockInitialValues({});
      final t = TouchUi.instance..reset(hardware: true);
      expect(t.active, isTrue);
      await t.setPref(TouchPref.off);
      expect(t.active, isFalse);
      expect((await SharedPreferences.getInstance()).getString(TouchUi.prefKey), 'off');
      await t.setPref(TouchPref.on);
      t.reset(pref: TouchPref.on);
      expect(t.active, isTrue);
      t.reset();
    });
  });

  testWidgets('tema táctil: botones de al menos 52 dp', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: _app(true),
      home: Scaffold(
        body: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            IconButton(key: const Key('i'), onPressed: () {}, icon: const Icon(Icons.add)),
            FilledButton(key: const Key('f'), onPressed: () {}, child: const Text('Calcular')),
          ]),
        ),
      ),
    ));
    expect(tester.getSize(find.byKey(const Key('i'))).height, greaterThanOrEqualTo(52));
    expect(tester.getSize(find.byKey(const Key('f'))).height, greaterThanOrEqualTo(52));
    expect(touchActive(tester.element(find.byKey(const Key('f')))), isTrue);
  });

  testWidgets('vista ampliable: doble toque amplía y vuelve; deslizar cambia de hoja', (tester) async {
    final tc = TransformationController();
    final swipes = <int>[];
    var longs = 0;
    await tester.pumpWidget(MaterialApp(
      home: ZoomPanView(
        controller: tc,
        onSwipe: swipes.add,
        onLongPress: () => longs++,
        child: const SizedBox.expand(child: ColoredBox(color: Colors.white)),
      ),
    ));
    final c = tester.getCenter(find.byType(ZoomPanView));
    await tester.tapAt(c);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(c);
    await tester.pumpAndSettle();
    expect(tc.value.getMaxScaleOnAxis(), closeTo(2.5, 0.01));
    await tester.tapAt(c);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(c);
    await tester.pumpAndSettle();
    expect(tc.value.getMaxScaleOnAxis(), closeTo(1, 0.01));

    await tester.flingFrom(c, const Offset(-300, 0), 2000);
    await tester.pumpAndSettle();
    await tester.flingFrom(c, const Offset(300, 0), 2000);
    await tester.pumpAndSettle();
    expect(swipes, [1, -1]);

    await tester.longPressAt(c);
    await tester.pumpAndSettle();
    expect(longs, 1);
  });

  testWidgets('ficha en táctil: deslizar entre pestañas y pulsación larga en el despiece', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final d = designFromPrompt('Marquesina para 2 coches de 5,5 x 5 m y 2,4 m de alto, panel sándwich, galvanizada');
    await tester.pumpWidget(MaterialApp(theme: _app(true), home: ProjectScreen(design: d)));
    await tester.pump();
    final tabs = DefaultTabController.maybeOf(tester.element(find.byType(TabBarView)));
    expect(tabs, isNull); // la ficha usa su propio controlador
    TabController ctrl() => tester.widget<TabBarView>(find.byType(TabBarView)).controller!;
    expect(ctrl().index, 0);
    expect(find.byTooltip('Gestos'), findsOneWidget);

    await tester.fling(find.byType(TabBarView), const Offset(-300, 0), 1500);
    await tester.pumpAndSettle();
    expect(ctrl().index, 1);

    final mark = d.pieces.first.mark;
    await tester.longPress(find.text(mark).first);
    await tester.pumpAndSettle();
    expect(find.text('Ver en la isométrica'), findsOneWidget);
    await tester.tap(find.text('Ver en la isométrica'));
    await tester.pumpAndSettle();
    expect(ctrl().index, 3);

    // en la isométrica el arrastre mueve el dibujo: se cambia desde el borde
    final size = tester.getSize(find.byType(TabBarView));
    final top = tester.getTopLeft(find.byType(TabBarView));
    await tester.flingFrom(Offset(top.dx + 8, top.dy + size.height / 3), const Offset(200, 0), 1500);
    await tester.pumpAndSettle();
    expect(ctrl().index, 2);
  });

  testWidgets('ficha con ratón: sin deslizar entre pestañas ni ayuda de gestos', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final d = designFromPrompt('Marquesina para 2 coches de 5,5 x 5 m y 2,4 m de alto, panel sándwich, galvanizada');
    await tester.pumpWidget(MaterialApp(theme: _app(false), home: ProjectScreen(design: d)));
    await tester.pump();
    await tester.fling(find.byType(TabBarView), const Offset(-300, 0), 1500);
    await tester.pumpAndSettle();
    expect(tester.widget<TabBarView>(find.byType(TabBarView)).controller!.index, 0);
    expect(find.byTooltip('Gestos'), findsNothing);
  });

  testWidgets('proyectos: deslizar para borrar con deshacer', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final dir = Directory.systemTemp.createTempSync('herrero_touch').path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'), (call) async => dir);
    final st = await tester.runAsync(projectStore);
    final d = designFromPrompt('Marquesina para 2 coches de 5,5 x 5 m y 2,4 m de alto, panel sándwich, galvanizada');
    final r = ProjectStore.fromDesign(d, finish: 'galvanizado')..name = 'Marquesina de prueba táctil';
    st!.save(r, kg: d.steelKg);
    addTearDown(() => st.delete(r.id));

    await tester.pumpWidget(MaterialApp(theme: _app(true), home: const ProjectsScreen()));
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(const Duration(milliseconds: 30));
    }
    final tile = find.text('Marquesina de prueba táctil');
    expect(tile, findsOneWidget);
    await tester.drag(tile, const Offset(-600, 0));
    await tester.pumpAndSettle();
    expect(tile, findsNothing);
    expect(find.text('Deshacer'), findsOneWidget);
    await tester.tap(find.text('Deshacer'));
    await tester.pumpAndSettle();
    expect(tile, findsOneWidget);
    expect(st.load(r.id), isNotNull);

    await tester.longPress(tile);
    await tester.pumpAndSettle();
    expect(find.text('Historial'), findsOneWidget);
  });

  testWidgets('Ajustes: elegir interfaz táctil', (tester) async {
    SharedPreferences.setMockInitialValues({});
    TouchUi.instance.reset();
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: TouchSettingsCard())));
    await tester.tap(find.text('Táctil'));
    await tester.pumpAndSettle();
    expect(TouchUi.instance.pref, TouchPref.on);
    expect(TouchUi.instance.active, isTrue);
    expect(find.textContaining('forzado'), findsOneWidget);
    TouchUi.instance.reset();
  });
}
