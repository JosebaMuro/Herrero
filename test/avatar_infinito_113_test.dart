// Novedades de Infinito Avatares 1.10.0.a–1.13.0.b en Herrero: estados propios
// (escenas y estados de ánimo), cara con parpadeo y labios, y compatibilidad
// del manifiesto.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:herrero/avatar/avatar_activity.dart';
import 'package:herrero/avatar/avatar_face.dart';
import 'package:herrero/avatar/avatar_motion.dart';
import 'package:herrero/avatar/avatar_pack.dart';

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);
final _mp4 = Uint8List.fromList([0, 0, 0, 0x18, ...ascii.encode('ftypisom'), 0, 0, 2, 0]);

/// Manifiesto como lo escribe Infinito Avatares 1.13.0.b.
Map<String, dynamic> _manifest() => {
  'format': 'muse-avatar',
  'version': 1,
  'id': 'robot',
  'name': 'Robot',
  'still': 'avatar.png',
  'states': {'idle': 'animations/idle.mp4'},
  'created': '2026-12-15T10:00:00Z',
  'rev': 7,
  'custom_states': [
    {
      'id': 'fiesta',
      'name': 'De fiesta',
      'kind': 'animo',
      'description': 'Baila con confeti',
      'action': 'sopla las velas de una tarta',
      'motion': 'fiesta',
      'triggers': ['fiesta', 'cumpleaños', 'celebrar'],
      'clip': 'animations/x-fiesta.mp4',
      'pose': 'poses/fiesta.png',
    },
    {'id': 'cansado', 'name': 'Cansado', 'kind': 'sentimiento', 'motion': 'cansancio', 'triggers': ['cansado', 'agotado']},
    {'id': 'Mal ID', 'name': 'x'}, // id no válido: se descarta
    {'id': 'perdido', 'name': 'Perdido', 'clip': 'animations/x-perdido.mp4'}, // falta el clip: se descarta
  ],
  'face': {'lx': .38, 'ly': .42, 'rx': .62, 'ry': .42, 'mx': .5, 'my': .66, 'source': 'detectada'},
  'face_checked': true,
  'campo_futuro': {'a': 1},
};

void main() {
  late Directory tmp;
  late AvatarStore store;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('avatares113');
    store = AvatarStore(() async => '${tmp.path}/herrero');
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  Future<AvatarPack> importRobot() async {
    final ar = Archive();
    void add(String n, List<int> b) => ar.add(ArchiveFile(n, b.length, b));
    add('robot/avatar.json', utf8.encode(jsonEncode(_manifest())));
    add('robot/avatar.png', _png);
    add('robot/animations/idle.mp4', _mp4);
    add('robot/animations/x-fiesta.mp4', _mp4);
    add('robot/poses/fiesta.png', _png);
    return (await store.importZip(ZipEncoder().encodeBytes(ar))).single;
  }

  test('la versión de compatibilidad es la de Infinito Avatares 1.13.0.b', () {
    expect(infinitoAvatarsVersion, '1.13.0.b');
  });

  test('importa estados propios, poses, cara y campos nuevos, y los vuelve a exportar', () async {
    final a = await importRobot();
    expect(a.custom.map((c) => c.id), ['fiesta', 'cansado']);
    final f = a.customState('x-fiesta')!;
    expect(f.clip, 'animations/x-fiesta.mp4');
    expect(f.pose, 'poses/fiesta.png');
    expect(f.action, 'sopla las velas de una tarta');
    expect(File(a.file(f.pose)!).existsSync(), isTrue);
    expect(a.clip('x-fiesta'), 'animations/x-fiesta.mp4');
    expect(a.clip('x-cansado'), ''); // sin clip: Herrero lo anima
    expect(a.clip('x-nada'), '');
    expect(a.face, isNotNull);
    expect(a.face!.source, 'detectada');
    expect(a.faceChecked, isTrue);
    expect(a.rev, 7);

    final zip = ZipDecoder().decodeBytes(await store.exportZip(a));
    final names = zip.files.map((f) => f.name).toSet();
    expect(names, containsAll(['animations/x-fiesta.mp4', 'poses/fiesta.png', 'avatar.png', 'avatar.json']));
    final m = jsonDecode(utf8.decode(zip.files.firstWhere((f) => f.name == 'avatar.json').readBytes()!)) as Map;
    expect(m['format'], 'muse-avatar');
    expect((m['custom_states'] as List).length, 2);
    expect((m['face'] as Map)['mx'], .5);
    expect(m['campo_futuro'], {'a': 1}); // no se pierde nada de Infinito
  });

  test('crear, cambiar y borrar estados propios sin IA', () async {
    final a = await store.createFromStill('Herrero', _png);
    final c = await store.saveCustom(a, name: 'Muy contento', description: 'Sonríe feliz', triggers: ['genial', 'Genial', 'ok']);
    expect(c.id, 'muy-contento');
    expect(c.motion, 'alegria'); // automático por la descripción
    expect(c.triggers, ['genial', 'muy contento']); // sin repetir, de 3 letras o más y con el nombre
    final c2 = await store.saveCustom(a, name: 'Muy contento', motion: 'fiesta');
    expect(c2.id, 'muy-contento-2');
    expect(c2.motion, 'fiesta');
    await store.saveCustom(a, id: c.id, name: 'Contento', kind: 'escena', motion: 'calma');
    expect(a.customState('x-muy-contento')!.name, 'Contento');
    await store.setCustomClip(a, c2.id, 'baile.gif', _png);
    expect(a.customState('x-${c2.id}')!.clip, 'animations/x-muy-contento-2.gif');
    final clip = File(a.file('animations/x-muy-contento-2.gif')!);
    expect(clip.existsSync(), isTrue);
    await store.removeCustom(a, c2.id);
    expect(clip.existsSync(), isFalse);
    // se guarda en avatar.json
    final again = (await store.byKey(a.id))!;
    expect(again.custom.single.name, 'Contento');
    expect(() => store.saveCustom(a, name: '  '), throwsFormatException);
  });

  test('marcar la cara a mano y validarla', () async {
    final a = await store.createFromStill('Cara', _png);
    await store.setFace(a, const FaceMarks(lx: .35, ly: .4, rx: .65, ry: .4, mx: .5, my: .65));
    expect((await store.byKey(a.id))!.face!.source, 'manual');
    // la boca por encima de los ojos no vale
    expect(() => store.setFace(a, const FaceMarks(lx: .35, ly: .4, rx: .65, ry: .4, mx: .5, my: .2)),
        throwsFormatException);
    await store.setFace(a, null);
    expect((await store.byKey(a.id))!.face, isNull);
  });

  test('el estado de ánimo sale si la petición nombra sus palabras clave', () async {
    final a = await importRobot();
    expect(moodState(a, 'Pérgola para celebrar el cumpleaños de mi hija'), 'x-fiesta');
    expect(moodState(a, 'Estoy AGOTADO, una escalera sencilla'), 'x-cansado');
    expect(moodState(a, 'Marquesina para 2 coches'), '');
    expect(moodState(a, 'refiestas'), ''); // palabra entera o comienzo de palabra

    final act = AvatarActivity(onceDuration: const Duration(milliseconds: 50));
    act.moodFor = (t) => moodState(a, t);
    act.moodDuration = (_) => const Duration(milliseconds: 80);
    act.hear('Barandilla para la fiesta del pueblo');
    act.begin('working')();
    expect(act.state, 'x-fiesta');
    // sin nada oído, «¡hecho!»
    act.reset();
    act.begin('working')();
    expect(act.state, 'milestone_level_up');
  });

  test('movimientos propios de Infinito', () {
    expect(customMotions.length, 12);
    expect(guessCustomMotion('animo', 'Triste y con pena'), 'tristeza');
    expect(guessCustomMotion('escena', 'xyz'), 'escena');
    expect(guessCustomMotion('animo', 'xyz'), 'calma');
    for (final m in customMotionIds) {
      expect(motionSeconds('x-a', motion: m), inInclusiveRange(1.5, 6));
      for (var i = 0; i <= 20; i++) {
        final p = motionPose('x-a', i / 20, motion: m);
        expect(p.scale, inInclusiveRange(.9, 1.15), reason: m);
        expect(p.rot.abs(), lessThan(.1), reason: m);
      }
    }
    expect(motionOnce('x-fiesta'), isTrue);
    expect(avatarFace('x-a', motion: 'tristeza'), '(;_;)');
    for (final m in customMotionIds) {
      expect(avatarFace('x-a', motion: m).codeUnits.every((c) => c < 128), isTrue, reason: m);
    }
  });

  test('parpadeo y labios: expresiones y deformación de la imagen', () {
    // idle parpadea a los 0,9 s; working habla
    expect(expressionAt('idle', .9, 4).$1, 0);
    expect(expressionAt('idle', 2, 4).$1, 1);
    var talk = 0.0;
    for (var t = 0.0; t < 2; t += .05) {
      talk = talk > expressionAt('working', t, 2).$2 ? talk : expressionAt('working', t, 2).$2;
    }
    expect(talk, greaterThan(.2));
    expect(customExpression('sorpresa', 1, 2).$2, greaterThan(.5));
    expect(customExpression('enfado', 0, 2).$1, .8);

    // cara sintética: piel clara con ojos y boca oscuros
    const s = 64;
    final base = Uint8List(s * s * 4);
    for (var i = 0; i < s * s; i++) {
      final x = i % s, y = i ~/ s;
      final dark = ((x - 22).abs() < 3 || (x - 42).abs() < 3) && (y - 26).abs() < 2;
      base.setAll(i * 4, dark ? [20, 20, 20, 255] : [230, 190, 170, 255]);
    }
    const f = FaceMarks(lx: 22 / s, ly: 26 / s, rx: 42 / s, ry: 26 / s, mx: .5, my: 44 / s);
    expect(faceFrame(base, s, f, 1, 0), base); // abierta y callada: igual
    final closed = faceFrame(base, s, f, 0, 0);
    int diff(Uint8List a, int x0, int x1, int y0, int y1) {
      var n = 0;
      for (var y = y0; y < y1; y++) {
        for (var x = x0; x < x1; x++) {
          final i = (y * s + x) * 4;
          if ((a[i] - base[i]).abs() > 8) n++;
        }
      }
      return n;
    }

    expect(diff(closed, 14, 30, 18, 32), greaterThan(5)); // el ojo izquierdo cambia
    expect(diff(closed, 0, s, 38, s), 0); // la boca no
    final talking = faceFrame(base, s, f, 1, .8);
    expect(diff(talking, 20, 44, 40, 60), greaterThan(10)); // se abre la boca
    expect(diff(talking, 0, s, 0, 34), 0);
    expect(faceSize, 256);
  });
}
