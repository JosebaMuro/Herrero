// Tema e icono de Hefesto: paleta de fragua, barra superior de carbón y el icono
// en «Acerca de». Con HERRERO_OUT=<carpeta> guarda capturas de la pantalla principal.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:herrero/screens/home_screen.dart';
import 'package:herrero/ui/hefesto_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final out = Platform.environment['HERRERO_OUT'];

  setUpAll(() async {
    await (FontLoader('Roboto')
          ..addFont(rootBundle.load('assets/fonts/Roboto-Regular.ttf'))
          ..addFont(rootBundle.load('assets/fonts/Roboto-Bold.ttf')))
        .load();
    final icons = File(
      '${Platform.environment['FLUTTER_ROOT'] ?? '/opt/flutter'}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    );
    if (out != null && icons.existsSync()) {
      await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())))).load();
    }
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('el modo de ahorro (oscuro) es el de partida y se guarda', () async {
    await TemaUi.instance.load();
    expect(TemaUi.instance.pref, TemaPref.ahorro);
    expect(TemaUi.instance.mode, ThemeMode.dark);
    await TemaUi.instance.setPref(TemaPref.claro);
    expect((await SharedPreferences.getInstance()).getString(TemaUi.prefKey), 'claro');
    await TemaUi.instance.setPref(TemaPref.ahorro);
  });

  test('paleta de fragua en claro y oscuro', () {
    final light = Hefesto.theme(Brightness.light);
    final dark = Hefesto.theme(Brightness.dark);
    expect(light.colorScheme.brightness, Brightness.light);
    expect(dark.colorScheme.brightness, Brightness.dark);
    // ahorro de batería en OLED: fondo, barra, tarjetas y contenedor más bajo en negro puro
    expect(dark.colorScheme.surface, Hefesto.negro);
    expect(dark.scaffoldBackgroundColor, Hefesto.negro);
    expect(dark.appBarTheme.backgroundColor, Hefesto.negro);
    expect(dark.cardTheme.color, Hefesto.negro);
    expect(dark.colorScheme.surfaceContainerLowest, Hefesto.negro);
    // sin grandes manchas de color: el botón relleno va en tono oscuro
    final fill = dark.filledButtonTheme.style!.backgroundColor!.resolve({})!;
    expect(fill.computeLuminance(), lessThan(.03));
    // contraste suficiente del texto sobre el color principal (WCAG AA, 4,5:1)
    double ratio(Color a, Color b) {
      final la = a.computeLuminance(), lb = b.computeLuminance();
      return (la > lb ? la + .05 : lb + .05) / (la > lb ? lb + .05 : la + .05);
    }
    for (final t in [light, dark]) {
      final cs = t.colorScheme;
      expect(ratio(cs.primary, cs.onPrimary), greaterThan(4.5));
      expect(ratio(cs.surface, cs.onSurface), greaterThan(4.5));
    }
    expect(ratio(fill, dark.colorScheme.onPrimaryContainer), greaterThan(4.5));
    expect(ratio(Hefesto.negro, Hefesto.bronceSuave), greaterThan(4.5));
  });

  test('el icono está en los recursos', () async {
    final logo = await rootBundle.load(Hefesto.logo);
    expect(logo.lengthInBytes, greaterThan(10000));
    for (final f in [
      'android/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml',
      'android/app/src/main/res/mipmap-xxxhdpi/ic_launcher_foreground.png',
      'windows/runner/resources/app_icon.ico',
    ]) {
      expect(File(f).existsSync(), isTrue, reason: f);
    }
  });

  for (final b in Brightness.values) {
    testWidgets('pantalla principal con el tema de Hefesto (${b.name})', (tester) async {
      tester.view.physicalSize = const Size(1080, 2000);
      tester.view.devicePixelRatio = 2.5;
      addTearDown(tester.view.reset);
      final key = GlobalKey();
      await tester.pumpWidget(RepaintBoundary(
        key: key,
        child: MaterialApp(debugShowCheckedModeBanner: false, theme: Hefesto.theme(b), home: const HomeScreen()),
      ));
      await tester.pump(const Duration(milliseconds: 300));
      final bar = tester.widget<Material>(
          find.descendant(of: find.byType(AppBar), matching: find.byType(Material)).first);
      expect(bar.color, b == Brightness.light ? const Color(0xFFFAF9F8) : Hefesto.negro);
      if (out != null) {
        await tester.runAsync(() async {
          final img = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 2.5);
          final bd = await img.toByteData(format: ui.ImageByteFormat.png);
          File('$out/hefesto-${b.name}.png').writeAsBytesSync(bd!.buffer.asUint8List());
        });
      }
    });
  }
}
