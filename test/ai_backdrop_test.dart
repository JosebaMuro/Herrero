import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:herrero/ai/photo_prompt.dart';
import 'package:herrero/ai/sd_pipeline.dart' show latentMask;
import 'package:herrero/engine/designer.dart';
import 'package:herrero/views/render_view.dart';

/// Render base de la foto IA: fondo reconocible, máscara de la estructura en el
/// alfa y prompt que describe ese mismo fondo.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final out = Platform.environment['HERRERO_OUT'];

  const prompts = {
    'barandilla': 'barandilla de 4 m de largo y 1,1 m de alto galvanizada',
    'nave': 'nave de 12 x 20 m con 6 m de altura',
    'pergola': 'pérgola de 4 x 3 m lacada en negro',
    'barandilla_blanca': 'barandilla de 3 m de largo lacada en blanco',
  };

  for (final e in prompts.entries) {
    testWidgets('fondo para la IA: ${e.key}', (tester) async {
      await tester.runAsync(() async {
        final d = designFromPrompt(e.value);
        final f = finishFromSpec(d.spec.finish);
        const size = 512;
        for (final scene in PhotoScene.values) {
          final bd = aiBackdrop(scene, f);
          final (rgba, img) = await renderHq(
            d,
            f,
            OrbitCamera(distance: 2.0),
            width: size,
            height: size,
            ss: 2,
            roof: false,
            backdrop: bd,
          );
          // la estructura contrasta con el suelo que la rodea (antes ambos eran gris claro)
          var structure = 0, sky = 0;
          var lumS = 0.0, lumG = 0.0, ground = 0;
          for (var i = 0; i < rgba.length; i += 4) {
            final r = rgba[i], g = rgba[i + 1], b = rgba[i + 2];
            final lum = 0.2126 * r + 0.7152 * g + 0.0722 * b;
            if (rgba[i + 3] > 200) {
              structure++;
              lumS += lum;
            } else if (rgba[i + 3] == 0) {
              if (b > r + 20 && b > g) sky++;
              if (i ~/ 4 >= size * size ~/ 2) {
                ground++;
                lumG += lum;
              }
            }
          }
          final n = size * size;
          expect(structure, greaterThan(n * 0.005), reason: 'la máscara marca la estructura');
          expect(structure, lessThan(n * 0.8));
          if (scene == PhotoScene.sunny) expect(sky, greaterThan(n * 0.02), reason: 'hay cielo azul');
          expect(
            (lumS / structure - lumG / ground).abs(),
            greaterThan(25),
            reason: 'el acero no se funde con el suelo',
          );
          final p = photoPrompt(d, f, scene, roof: false);
          expect(p, contains(photoSetting(scene, f)));
          if (out != null) {
            final bdata = await img.toByteData(format: ui.ImageByteFormat.png);
            File('$out/ai_${e.key}_${scene.name}.png').writeAsBytesSync(bdata!.buffer.asUint8List());
            final m = <int>[for (var i = 3; i < rgba.length; i += 4) rgba[i]];
            File('$out/ai_${e.key}_${scene.name}.mask').writeAsBytesSync(m);
            File('$out/ai_${e.key}_${scene.name}.txt').writeAsStringSync(p);
          }
        }
      });
    });
  }

  test('sin fondo para la IA el render sigue opaco y con su fondo de siempre', () {
    final d = designFromPrompt(prompts['barandilla']!);
    final scene = SceneMesh.build(d, Finish.galvanizado).pack();
    final px = renderZ(scene, zViewFor(OrbitCamera(), 64, 48));
    for (var i = 3; i < px.length; i += 4) {
      expect(px[i], 255);
    }
  });

  test('máscara latente: los barrotes finos no se pierden', () {
    final m = Uint8List(64 * 64);
    for (var y = 0; y < 64; y++) {
      m[y * 64 + 13] = 255; // barrote de 1 píxel
    }
    final l = latentMask(m, 64);
    expect(l.length, 64);
    for (var y = 0; y < 8; y++) {
      expect(l[y * 8 + 1], 1.0);
      expect(l[y * 8 + 2], 0.0);
    }
  });

  test('la losa contrasta con el acabado', () {
    expect(lightFinish(Finish.blanco), isTrue);
    expect(lightFinish(Finish.galvanizado), isFalse);
    expect(lightFinish(Finish.negro), isFalse);
    expect(photoSetting(PhotoScene.sunny, Finish.blanco), contains('dark'));
    expect(photoSetting(PhotoScene.sunny, Finish.negro), contains('light'));
  });
}
