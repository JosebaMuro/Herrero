// Ajustes → Avatares animados (paquetes de Infinito Avatares).
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:herrero/avatar/avatar_activity.dart';
import 'package:herrero/avatar/avatar_pack.dart';
import 'package:herrero/avatar/avatar_view.dart';
import 'package:herrero/screens/avatars_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

void main() {
  final out = Platform.environment['HERRERO_OUT'];
  late Directory tmp;

  setUpAll(() async {
    final loader = FontLoader('Roboto')..addFont(rootBundle.load('assets/fonts/Roboto-Regular.ttf'));
    await loader.load();
    // iconos de verdad en la captura (si no, salen cuadrados)
    final icons = File(
      '${Platform.environment['FLUTTER_ROOT'] ?? '/opt/flutter'}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    );
    if (out != null && icons.existsSync()) {
      await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())))).load();
    }
  });

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('avatares-ui');
    AppAvatars.dirOverride = '${tmp.path}/herrero';
    final inf = Directory('${tmp.path}/infinito/avatares')..createSync(recursive: true);
    AppAvatars.infinitoOverride = () => inf.path;
    AvatarActivity.instance.reset();
  });
  tearDown(() {
    AppAvatars.dirOverride = null;
    AppAvatars.infinitoOverride = null;
    tmp.deleteSync(recursive: true);
  });

  Future<void> settle(WidgetTester tester, [int n = 16]) async {
    for (var i = 0; i < n; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(const Duration(milliseconds: 30));
    }
  }

  testWidgets('elegir el avatar de la IA, uno de Infinito o el de serie', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1000, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // uno propio y uno de Infinito (con una foto real si se pide la captura)
    final still = out != null && File('/tmp/infhome/avatares/herrero-prueba/avatar.png').existsSync()
        ? File('/tmp/infhome/avatares/herrero-prueba/avatar.png').readAsBytesSync()
        : _png;
    late AvatarPack own;
    await tester.runAsync(() async {
      own = await AppAvatars.instance.store.createFromStill('Mi herrero', Uint8List.fromList(still));
      final d = Directory('${tmp.path}/infinito/avatares/robot')..createSync();
      File('${d.path}/avatar.png').writeAsBytesSync(_png);
      File('${d.path}/avatar.json').writeAsStringSync(
        jsonEncode({
          'format': 'muse-avatar',
          'version': 1,
          'id': 'robot',
          'name': 'Robot',
          'still': 'avatar.png',
          'states': {},
        }),
      );
      await AppAvatars.instance.load();
    });
    final key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(colorSchemeSeed: const Color(0xFF8D5524), fontFamily: 'Roboto'),
        home: RepaintBoundary(key: key, child: const AvatarsScreen()),
      ),
    );
    await settle(tester, 20);
    expect(find.text('Herrero (de serie)'), findsWidgets);
    expect(find.text('Mi herrero'), findsOneWidget);
    expect(find.text('Robot'), findsOneWidget);
    expect(find.text('Avatares de Infinito en este equipo'), findsOneWidget);
    expect(find.text('El mismo que Infinito'), findsOneWidget);

    await tester.tap(find.text('Mi herrero'));
    await settle(tester);
    expect(AppAvatars.instance.key, own.key);
    expect(AppAvatars.instance.chosen.value?.name, 'Mi herrero');
    final sp = await SharedPreferences.getInstance();
    expect(sp.getString('avatar.ia'), own.key);

    await tester.tap(find.text('Robot'));
    await settle(tester);
    expect(AppAvatars.instance.key, 'infinito:robot');

    await tester.tap(find.text('pensando'));
    await settle(tester);

    if (out != null) {
      await tester.tap(find.text('Mi herrero'));
      await tester.tap(find.text('pensando'));
      await settle(tester, 12);
      await tester.runAsync(() async {
        final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final img = await b.toImage(pixelRatio: 1);
        final bd = await img.toByteData(format: ui.ImageByteFormat.png);
        File('$out/avatares-ajustes.png').writeAsBytesSync(bd!.buffer.asUint8List());
      });
    }

    await tester.tap(find.byKey(const ValueKey('avatar-serie')));
    await settle(tester);
    expect(AppAvatars.instance.key, '');
    expect(AppAvatars.instance.chosen.value, isNull);

    await tester.tap(find.byKey(const ValueKey('avatar-mostrar')));
    await settle(tester);
    expect(AppAvatars.instance.enabled.value, isFalse);
    await AppAvatars.instance.setEnabled(true);
  });

  testWidgets('el avatar vivo sigue lo que hace la IA', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.runAsync(AppAvatars.instance.load);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: Center(child: LiveAvatar(size: 64))),
      ),
    );
    expect(find.byTooltip('Herrero: en reposo'), findsOneWidget);
    final end = AvatarActivity.instance.begin('making_something');
    await tester.pump();
    expect(find.byTooltip('Herrero: creando algo'), findsOneWidget);
    end();
    await tester.pump();
    expect(find.byTooltip('Herrero: ¡hecho!'), findsOneWidget);
  });
}
