import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:herrero/ai/model_gate.dart';
import 'package:herrero/ai/model_manager.dart';
import 'package:herrero/avatar/avatar_activity.dart';
import 'package:herrero/avatar/avatar_motion.dart';
import 'package:herrero/avatar/avatar_pack.dart';

// GIF animado de 2 fotogramas (1x1) y PNG de 1x1.
final _gif2 = Uint8List.fromList([
  ...ascii.encode('GIF89a'), 1, 0, 1, 0, 0x80, 0, 0, 0, 0, 0, 255, 255, 255, //
  0x21, 0xF9, 0x04, 0, 10, 0, 0, 0, 0x2C, 0, 0, 0, 0, 1, 0, 1, 0, 0, 2, 2, 0x44, 0x01, 0,
  0x21, 0xF9, 0x04, 0, 10, 0, 0, 0, 0x2C, 0, 0, 0, 0, 1, 0, 1, 0, 0, 2, 2, 0x44, 0x01, 0,
  0x3B,
]);
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);
final _mp4 = Uint8List.fromList([0, 0, 0, 0x18, ...ascii.encode('ftypisom'), 0, 0, 2, 0]);

void main() {
  late Directory tmp;
  late AvatarStore store;
  late Directory inf;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('avatares');
    inf = Directory('${tmp.path}/infinito/avatares')..createSync(recursive: true);
    store = AvatarStore(() async => '${tmp.path}/herrero', infinitoDir: () => inf.path);
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  test('reconoce los estados por el nombre como Infinito', () {
    expect(statesFromName('idle.mp4').$1, ['idle']);
    expect(statesFromName('idle.mp4').$2, isFalse);
    expect(statesFromName('making-something.mp4').$1, ['making_something']);
    expect(statesFromName('idle-and-connecting.mp4').$1, containsAll(['idle', 'connecting']));
    expect(statesFromName('working-and-waiting.mp4').$1, containsAll(['working', 'waiting_for_subagents']));
    expect(statesFromName('working_dark.mp4').$1, ['working']);
    expect(statesFromName('working_dark.mp4').$2, isTrue);
    expect(statesFromName('milestone.mp4').$1, ['milestone_level_up']);
    expect(statesFromName('level-up.gif').$1, ['milestone_level_up']);
    expect(statesFromName('retrato.png').$1, isEmpty);
  });

  test('importa un paquete de la comunidad (archivos sueltos) y respeta los respaldos', () async {
    final a = (await store.importFiles([
      AvatarFile('avatar.webp', _png),
      AvatarFile('animations/idle-and-connecting.mp4', _mp4),
      AvatarFile('animations/working.gif', _gif2),
      AvatarFile('animations/working_dark.mp4', _mp4),
      AvatarFile('animations/milestone.mp4', _mp4),
      AvatarFile('__MACOSX/._idle.mp4', _mp4),
      AvatarFile('LEEME.txt', Uint8List(3)),
    ], name: 'Robot')).single;
    expect(a.name, 'Robot');
    expect(a.still, 'avatar.webp');
    expect(a.states['idle'], 'animations/idle.mp4');
    expect(a.states['connecting'], 'animations/idle.mp4'); // un solo archivo para los dos
    expect(a.states['working'], 'animations/working.gif');
    expect(a.dark['working'], 'animations/working-dark.mp4');
    // respaldos de Muse
    expect(a.clip('waiting_for_subagents'), 'animations/working.gif');
    expect(a.clip('making_something'), 'animations/working.gif');
    expect(a.clip('waking'), 'animations/idle.mp4');
    expect(a.clip('working', darkMode: true), 'animations/working-dark.mp4');
    expect(File(a.file(a.states['working']!)!).readAsBytesSync(), _gif2);
    final m = jsonDecode(File('${a.dir}/avatar.json').readAsStringSync()) as Map;
    expect(m['format'], 'muse-avatar');
    expect(m['version'], 1);
  });

  test('un ZIP con varias carpetas da un avatar por carpeta', () async {
    final ar = Archive()
      ..add(ArchiveFile('gato/avatar.png', _png.length, _png))
      ..add(ArchiveFile('gato/animations/idle.gif', _gif2.length, _gif2))
      ..add(ArchiveFile('perro/still.png', _png.length, _png))
      ..add(ArchiveFile('perro/clips/thinking.mp4', _mp4.length, _mp4));
    final out = await store.importZip(ZipEncoder().encodeBytes(ar));
    expect(out.map((a) => a.name), ['gato', 'perro']);
    expect(out[1].states['working'], 'animations/working.mp4');
    expect((await store.list()).length, 2);
  });

  test('exporta en el formato de Infinito y se vuelve a importar igual', () async {
    final a = await store.createFromStill('Señor Herrero', _png);
    expect(a.id, 'senor-herrero');
    await store.setClip(a, 'working', 'piensa.gif', _gif2);
    await store.setClip(a, 'idle', 'reposo.mp4', _mp4, dark: true);
    final zip = await store.exportZip(a);
    final names = ZipDecoder().decodeBytes(zip).files.map((f) => f.name).toSet();
    expect(names, {'avatar.png', 'animations/working.gif', 'animations/idle-dark.mp4', 'avatar.json'});
    final b = (await store.importZip(zip)).single;
    expect(b.id, 'senor-herrero-2');
    expect(b.name, 'Señor Herrero');
    expect(b.states, {'working': 'animations/working.gif'});
    expect(b.dark, {'idle': 'animations/idle-dark.mp4'});
    expect(b.still, 'avatar.png');
    await store.removeClip(b, 'working');
    expect(File('${b.dir}/animations/working.gif').existsSync(), isFalse);
    expect(b.clip('working'), '');
  });

  test('usa los avatares de Infinito sin copiarlos y los puede copiar', () async {
    final d = Directory('${inf.path}/robot')..createSync();
    File('${d.path}/avatar.png').writeAsBytesSync(_png);
    Directory('${d.path}/animations').createSync();
    File('${d.path}/animations/idle.gif').writeAsBytesSync(_gif2);
    File('${d.path}/avatar.json').writeAsStringSync(
      jsonEncode({
        'format': 'muse-avatar',
        'version': 1,
        'id': 'robot',
        'name': 'Robot',
        'still': 'avatar.png',
        'states': {'idle': 'animations/idle.gif'},
        'created': '2026-12-14T07:00:00Z',
      }),
    );
    final list = await store.list();
    final r = list.single;
    expect(r.fromInfinito, isTrue);
    expect(r.key, 'infinito:robot');
    expect((await store.byKey('infinito:robot'))?.name, 'Robot');
    expect(() => store.delete(r), throwsStateError);
    final c = await store.copyFromInfinito(r);
    expect(c.fromInfinito, isFalse);
    expect(c.states['idle'], 'animations/idle.gif');
    expect((await store.list()).length, 2);
    // config.json de Infinito: su avatar de la IA
    final cfg = File('${tmp.path}/infinito/config.json')..writeAsStringSync(jsonEncode({'avatar_ia': 'robot'}));
    expect(infinitoChosenAvatar(cfg.path), 'robot');
    expect(infinitoAvatarsDirFrom(cfg.path), isNotNull);
  });

  test('no sale de la carpeta del avatar', () {
    final a = AvatarPack(id: 'x', name: 'x', dir: '/tmp/x');
    expect(a.file('../y.png'), isNull);
    expect(a.file('/etc/passwd'), isNull);
    expect(a.file('animations/idle.gif'), isNotNull);
  });

  test('sin imagen ni clips no importa nada', () async {
    expect(() => store.importFiles([AvatarFile('nota.txt', Uint8List(1))]), throwsFormatException);
  });

  group('estado del avatar de la IA', () {
    final act = AvatarActivity.instance;
    setUp(act.reset);

    test('pensando, creando algo y ¡hecho! al acabar', () async {
      final seen = <String>[];
      final sub = act.changes.listen(seen.add);
      final think = act.begin('working');
      expect(act.state, 'working');
      final photo = act.begin('making_something');
      expect(act.state, 'making_something');
      photo();
      expect(act.state, 'working');
      think();
      expect(act.state, 'milestone_level_up');
      expect(act.onceRemaining, greaterThan(Duration.zero));
      await sub.cancel();
      expect(seen, ['working', 'making_something', 'working', 'milestone_level_up']);
    });

    test('conectar o un fallo no celebran', () async {
      await act.track('connecting', Future.value(1), celebrate: false);
      expect(act.state, 'idle');
      await expectLater(act.track('working', Future<void>.error(Exception('x'))), throwsException);
      expect(act.state, 'idle');
    });

    test('el estado de una vez caduca', () async {
      final a = AvatarActivity(onceDuration: const Duration(milliseconds: 20));
      a.begin('working')();
      expect(a.state, 'milestone_level_up');
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(a.state, 'idle');
    });

    test('los modelos locales mueven el avatar', () async {
      expect(avatarStateFor(ModelTask.reason), 'working');
      expect(avatarStateFor(ModelTask.photo), 'making_something');
      String? during;
      await ModelGate.instance.run(ModelTask.plans, () async => during = act.state);
      expect(during, 'making_something');
      expect(act.state, 'milestone_level_up');
    });

    test('carita en la TUI', () {
      for (final s in avatarStates) {
        expect(avatarFace(s), isNotEmpty);
        expect(avatarFace(s).codeUnits.every((c) => c < 128), isTrue, reason: s);
      }
    });
  });

  test('movimientos de Infinito: poses razonables en todo el ciclo', () {
    for (final s in avatarStates) {
      expect(motionSeconds(s), inInclusiveRange(1.5, 4));
      for (var i = 0; i <= 20; i++) {
        final p = motionPose(s, i / 20);
        expect(p.scale, inInclusiveRange(.8, 1.1), reason: s);
        expect(p.rot.abs(), lessThan(.06), reason: s);
        expect(p.alpha, inInclusiveRange(0, 1), reason: s);
      }
    }
    expect(motionPose('waking', 0).alpha, 0);
    expect(motionOnce('milestone_level_up'), isTrue);
    expect(motionOnce('idle'), isFalse);
  });
}
