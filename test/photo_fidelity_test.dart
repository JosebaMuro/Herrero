// Guarda de fidelidad de la foto IA: la estructura sale con la geometría exacta
// del render, la IA solo pone entorno, luz y materiales.
//
// La prueba con el modelo real se ejecuta solo si HERRERO_SD apunta a la carpeta
// de la release models-sdturbo-v1, p. ej.:
//   HERRERO_SD=/ruta/sd HERRERO_OUT=/tmp/out flutter test test/photo_fidelity_test.dart
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:herrero/ai/photo_fidelity.dart';
import 'package:herrero/ai/photo_prompt.dart';
import 'package:herrero/ai/sd_pipeline.dart';
import 'package:herrero/engine/designer.dart';
import 'package:herrero/views/render_view.dart';

const size = 128;

/// Render sintético: cielo, losa con una sombra y una barandilla de barrotes
/// verticales de 2 px. Devuelve (rgb, máscara).
(Float32List, Uint8List) scene({int shift = 0, bool ghost = false, double tint = 0}) {
  final rgb = Float32List(size * size * 3);
  final mask = Uint8List(size * size);
  for (var y = 0; y < size; y++) {
    for (var x = 0; x < size; x++) {
      final i = y * size + x;
      final sky = y < 50;
      var c = sky ? [110.0 + tint, 160.0, 230.0] : [170.0 + tint, 165.0, 155.0];
      // sombra de los barrotes en la losa
      if (!sky && y > 90 && y < 100 && (x - 20 - shift) % 10 < 2 && x > 18 && x < 110) {
        c = [c[0] * 0.5, c[1] * 0.5, c[2] * 0.5];
      }
      final bar = y >= 40 && y <= 88 && x >= 20 + shift && x < 110 + shift && (x - 20 - shift) % 10 < 2;
      final rail = y >= 38 && y < 41 && x >= 20 + shift && x < 112 + shift;
      final g = ghost && y >= 40 && y <= 88 && x >= 26 && x < 116 && (x - 26) % 10 < 2;
      if (bar || rail) {
        c = [60, 62, 66];
        mask[i] = 255;
      } else if (g) {
        c = [62, 64, 68];
      }
      rgb[i * 3] = c[0];
      rgb[i * 3 + 1] = c[1];
      rgb[i * 3 + 2] = c[2];
    }
  }
  return (rgb, mask);
}

void main() {
  test('sin la estructura no queda ningún barrote y la sombra se conserva', () {
    final (rgb, mask) = scene();
    final empty = removeStructure(rgb, mask, size);
    for (var i = 0; i < mask.length; i++) {
      if (mask[i] == 0) continue;
      final y = i ~/ size;
      final lum = (empty[i * 3] + empty[i * 3 + 1] + empty[i * 3 + 2]) / 3;
      expect(lum, greaterThan(y < 50 ? 120 : 140), reason: 'el barrote se rellena con el fondo ($i)');
    }
    final r = shadowRatio(empty, size);
    expect(r[95 * size + 30], lessThan(0.7), reason: 'sombra');
    expect(r[110 * size + 64], greaterThan(0.95), reason: 'losa al sol');
  });

  test('sombra exacta: render con sombras frente al mismo sin ellas', () {
    final lit = Float32List.fromList([100, 100, 100, 50, 50, 50, 0, 0, 0]);
    final flat = Float32List.fromList([100, 100, 100, 100, 100, 100, 0, 0, 0]);
    expect(shadowBetween(lit, flat), [1.0, 0.5, 1.0]);
  });

  (Float32List, Float32List) compose(Float32List render, Uint8List mask, Float32List bg) =>
      (composite(render, mask, bg, Float32List(size * size)..fillRange(0, size * size, 1)), bg);

  test('la guarda conserva los bordes del render y toma la luz de la IA', () {
    final (render, mask) = scene();
    final (comp, _) = compose(render, mask, removeStructure(render, mask, size));
    // pasada de la IA realista: luz más cálida, textura y un poco de desenfoque
    final rnd = math.Random(1);
    final harm = blur(comp, size, size, 3, 1);
    for (var i = 0; i < harm.length; i++) {
      harm[i] = (harm[i] * (i % 3 == 0 ? 1.15 : 1.0) + rnd.nextDouble() * 12 - 6).clamp(0, 255);
    }
    final (out, rep) = finishFaithful(render, mask, comp, harm, size);
    expect(rep.ok, isTrue, reason: '$rep');
    expect(rep.structure, greaterThan(0.92), reason: '$rep');
    // la luz cálida de la IA sí llega a la estructura
    final i = 60 * size + 20;
    expect(mask[i], 255);
    expect(out[i * 3], greaterThan(render[i * 3] + 3));
  });

  test('si la IA mueve y añade barrotes, la foto se queda con la estructura exacta', () {
    final (render, mask) = scene();
    final (ai, _) = scene(shift: 3, ghost: true, tint: 30);
    expect(checkFidelity(render, mask, ai, size).ok, isFalse, reason: 'sin guarda la foto se aparta');
    final (comp, _) = compose(render, mask, removeStructure(ai, dilate(mask, size, size, 6), size));
    final (out, rep) = finishFaithful(render, mask, comp, ai, size);
    expect(rep.ok, isTrue, reason: '$rep');
    // la estructura sigue en su sitio: cada barrote sigue más oscuro que el fondo
    // de al lado, y la luz de la IA no cambia un píxel más de 40 niveles
    for (var i = 0; i < mask.length; i++) {
      if (mask[i] != 255) continue;
      expect((out[i * 3] - render[i * 3]).abs(), lessThanOrEqualTo(40.01));
    }
    for (var x = 20; x < 110; x += 10) {
      final bar = 70 * size + x, gap = 70 * size + x + 5;
      expect(out[gap * 3] - out[bar * 3], greaterThan(30), reason: 'barrote en x = $x');
    }
  });

  test('foto del endpoint: estructura exacta y sin la barandilla fantasma de al lado', () {
    final (render, mask) = scene();
    final (edited, _) = scene(shift: 2, ghost: false, tint: 20);
    final res = faithfulFromEdit(render, mask, edited, size);
    expect(res, isNotNull);
    final (out, rep) = res!;
    expect(rep.ok, isTrue, reason: '$rep');
    // donde la IA había dibujado el barrote desplazado (x = 23, fuera de la máscara) vuelve el fondo
    final i = 70 * size + 23;
    expect(mask[i], 0);
    expect((out[i * 3] + out[i * 3 + 1] + out[i * 3 + 2]) / 3, greaterThan(120));
  });

  test('foto del endpoint que cambia el suelo de debajo: se rechaza', () {
    final (render, mask) = scene();
    final moved = Float32List.fromList(render);
    for (var i = 0; i < size * size; i++) {
      if (i ~/ size >= 50) {
        moved[i * 3] = 30;
        moved[i * 3 + 1] = 120;
        moved[i * 3 + 2] = 30;
      }
    }
    expect(faithfulFromEdit(render, mask, moved, size), isNull);
  });

  test('el prompt del fondo no nombra la estructura', () {
    final d = designFromPrompt('barandilla de 4 m de largo y 1,1 m de alto galvanizada');
    final f = finishFromSpec(d.spec.finish);
    for (final s in PhotoScene.values) {
      final p = backgroundPrompt(f, s);
      expect(p, isNot(contains('railing')));
      expect(p, isNot(contains('steel')), reason: p);
      expect(p, contains('concrete slab with rough weathered concrete texture'));
      expect(p, contains(photoSetting(s, f).split(', ').last));
    }
  });

  final sd = Platform.environment['HERRERO_SD'];
  final out = Platform.environment['HERRERO_OUT'];
  group('con SD-Turbo real', skip: sd == null ? 'HERRERO_SD no definido' : null, () {
    TestWidgetsFlutterBinding.ensureInitialized();
    const prompts = {
      'barandilla': 'barandilla de 4 m de largo y 1,1 m de alto galvanizada',
      'pergola': 'pérgola de 4 x 3 m lacada en negro',
      'nave': 'nave de 12 x 20 m con 6 m de altura',
    };
    for (final e in prompts.entries) {
      testWidgets('foto fiel: ${e.key}', (tester) async {
        await tester.runAsync(() async {
          final d = designFromPrompt(e.value);
          final f = finishFromSpec(d.spec.finish);
          const px = 512;
          final levels = (Platform.environment['HERRERO_LEVELS'] ?? '0,1,2').split(',').map(int.parse);
          final harmTs = Platform.environment['HERRERO_HARM'];
          for (final level in levels) {
            const sc = PhotoScene.sunny;
            final (rgba, img) = await renderHq(d, f, OrbitCamera(distance: 2.0),
                width: px, height: px, ss: 2, roof: false, backdrop: aiBackdrop(sc, f));
            img.dispose();
            final (flat, fimg) = await renderHq(d, f, OrbitCamera(distance: 2.0),
                width: px, height: px, ss: 2, roof: false, backdrop: aiBackdrop(sc, f).withoutShadow());
            fimg.dispose();
            final mask = Uint8List(px * px);
            for (var i = 0; i < mask.length; i++) {
              mask[i] = rgba[i * 4 + 3];
              rgba[i * 4 + 3] = 255;
            }
            final res = await generateImage(
                SdRequest(
                  modelDir: sd!,
                  unetFile: 'sdturbo_unet_int8.onnx',
                  prompt: photoPrompt(d, f, sc, roof: false),
                  size: px,
                  initRgba: rgba,
                  initMask: mask,
                  initUnshadowed: flat,
                  backgroundPrompt: backgroundPrompt(f, sc),
                  backgroundTimesteps: const [[499], [666, 332], [799, 499]][level],
                  harmonizeTimesteps: harmTs == null ? const [249] : [int.parse(harmTs)],
                  seed: 7,
                  engine: AiEngine.cpu,
                ),
                (_) {});
            final rep = res.fidelity!;
            // ignore: avoid_print
            print('${e.key} nivel $level: $rep · ${res.breakdown}${res.softened ? ' · fondo rehecho' : ''}');
            expect(rep.ok, isTrue, reason: '$rep');
            if (out != null) {
              File('$out/fiel_${e.key}_$level.rgba').writeAsBytesSync(res.rgba);
              if (level == 0) File('$out/fiel_${e.key}_render.rgba').writeAsBytesSync(rgba);
            }
          }
        });
      }, timeout: const Timeout(Duration(minutes: 10)));
    }
  });
}
