// Ajustes → Avatares animados (paquetes de Infinito Avatares).
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:herrero/avatar/avatar_activity.dart';
import 'package:herrero/avatar/avatar_pack.dart';
import 'package:herrero/avatar/avatar_speaker.dart';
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

  testWidgets('estados propios y cara en «Estados y clips»; el avatar los usa al terminar', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1000, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late AvatarPack a;
    await tester.runAsync(() async {
      a = await AppAvatars.instance.store.createFromStill('Mi herrero', _png);
      await AppAvatars.instance.store.saveCustom(a, name: 'De fiesta', triggers: ['cumpleaños']);
      await AppAvatars.instance.use(a.key);
      await AppAvatars.instance.load();
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(fontFamily: 'Roboto'),
        home: AvatarStatesScreen(pack: AppAvatars.instance.chosen.value!),
      ),
    );
    await settle(tester, 6);
    expect(find.text('Escenas y estados de ánimo propios'), findsOneWidget);
    expect(find.text('De fiesta'), findsOneWidget);
    expect(find.textContaining('Fiesta (baila con confeti)'), findsOneWidget);
    expect(find.byKey(const ValueKey('avatar-cara')), findsOneWidget);
    expect(find.textContaining('Sin marcar'), findsOneWidget);

    // nuevo estado propio
    await tester.tap(find.byKey(const ValueKey('avatar-propio-nuevo')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('propio-nombre')), 'Cansado');
    await tester.enterText(find.byKey(const ValueKey('propio-palabras')), 'agotado, sueño');
    await tester.tap(find.byKey(const ValueKey('propio-guardar')));
    await settle(tester, 6);
    expect(find.text('Cansado'), findsOneWidget);
    final saved = AppAvatars.instance.chosen.value!;
    expect(saved.customState('x-cansado')!.motion, 'cansancio');
    expect(saved.customState('x-cansado')!.triggers, ['agotado', 'sueño', 'cansado']);

    // el avatar vivo enseña el estado propio cuando la petición lo nombra
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: Center(child: LiveAvatar(size: 64)))));
    AvatarActivity.instance.hear('Escenario para el cumpleaños del pueblo');
    AvatarActivity.instance.begin('working')();
    await tester.pump();
    expect(find.byTooltip('Mi herrero: De fiesta'), findsOneWidget);
  });

  testWidgets('cara viva: parpadeo y labios sobre la foto (captura)', (tester) async {
    final face = Platform.environment['HERRERO_FACE'];
    if (out == null || face == null) return;
    const marks = FaceMarks(lx: .3496, ly: .5293, rx: .6387, ry: .5215, mx: .4941, my: .8344, source: 'detectada');
    final key = GlobalKey();
    Widget cell(String label, double open, double mouth) => Column(mainAxisSize: MainAxisSize.min, children: [
          FaceStill(path: face, face: marks, open: open, mouth: mouth, size: 200, fallback: const SizedBox()),
          Text(label),
        ]);
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(fontFamily: 'Roboto'),
      home: Scaffold(
        body: RepaintBoundary(
          key: key,
          child: ColoredBox(
            color: Colors.white,
            child: Wrap(spacing: 8, children: [
              cell('ojos abiertos', 1, 0),
              cell('parpadeo a medias', .5, 0),
              cell('ojos cerrados', 0, 0),
              cell('hablando', 1, .5),
              cell('boca abierta', 1, 1),
            ]),
          ),
        ),
      ),
    ));
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
    await tester.runAsync(() async {
      final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final img = await b.toImage(pixelRatio: 1);
      final bd = await img.toByteData(format: ui.ImageByteFormat.png);
      File('$out/avatares-cara-viva.png').writeAsBytesSync(bd!.buffer.asUint8List());
    });
  });

  testWidgets('voz: Ajustes y labios del avatar mientras habla', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1000, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final old = AvatarSpeech.instance;
    final src = _VoiceSource();
    final player = _VoicePlayer();
    AvatarSpeech.instance = AvatarSpeech(source: src, player: player);
    addTearDown(() => AvatarSpeech.instance = old);
    await tester.runAsync(() async {
      final a = await AppAvatars.instance.store.createFromStill('Con cara', _png);
      await AppAvatars.instance.store.setFace(a, const FaceMarks(lx: .35, ly: .4, rx: .65, ry: .4, mx: .5, my: .7));
      await AppAvatars.instance.use(a.key);
      await AppAvatars.instance.load();
    });
    await tester.pumpWidget(MaterialApp(theme: ThemeData(fontFamily: 'Roboto'), home: const AvatarsScreen()));
    await settle(tester, 20);
    expect(find.text('La IA habla'), findsOneWidget);
    expect(find.byType(FaceStill), findsNothing); // en pruebas no se anima: imagen fija

    await tester.tap(find.byKey(const ValueKey('avatar-voz-probar')));
    await settle(tester, 4);
    expect(src.asked.single, contains('Con cara'));
    expect(player.played, 1);
    expect(AvatarSpeech.instance.speaking.value, isTrue);
    expect(find.text('Callar'), findsOneWidget);
    expect(find.byType(FaceStill), findsWidgets); // al hablar, labios vivos sobre la imagen
    player.finish();
    await settle(tester, 2);
    expect(AvatarSpeech.instance.speaking.value, isFalse);
    expect(find.text('Probar la voz'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('avatar-voz')));
    await settle(tester, 2);
    expect(AvatarSpeech.instance.on.value, isFalse);
    final sp = await SharedPreferences.getInstance();
    expect(sp.getBool('avatar.voz'), isFalse);
  });
}

class _VoiceSource implements SpeechSource {
  final asked = <String>[];
  @override
  Future<Uint8List?> speech(String text, String voice) async {
    asked.add(text);
    // WAV de 2 s de silencio (16 kHz, 16 bits)
    final n = 64000;
    final b = BytesBuilder()
      ..add(ascii.encode('RIFF'))
      ..add((ByteData(4)..setUint32(0, 36 + n, Endian.little)).buffer.asUint8List())
      ..add(ascii.encode('WAVEfmt '))
      ..add((ByteData(20)
            ..setUint32(0, 16, Endian.little)
            ..setUint16(4, 1, Endian.little)
            ..setUint16(6, 1, Endian.little)
            ..setUint32(8, 16000, Endian.little)
            ..setUint32(12, 32000, Endian.little)
            ..setUint16(16, 2, Endian.little)
            ..setUint16(18, 16, Endian.little))
          .buffer
          .asUint8List())
      ..add(ascii.encode('data'))
      ..add((ByteData(4)..setUint32(0, n, Endian.little)).buffer.asUint8List())
      ..add(Uint8List(n));
    return b.toBytes();
  }
}

class _VoicePlayer implements SpeechPlayer {
  final _done = StreamController<void>.broadcast();
  var played = 0;
  @override
  Stream<void> get done => _done.stream;
  void finish() => _done.add(null);
  @override
  Future<void> play(Uint8List audio) async => played++;
  @override
  Future<void> stop() async {}
}
