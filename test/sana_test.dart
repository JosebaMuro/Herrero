// Foto IA de alta resolución con SANA-Sprint (DiT, hasta 1024 px).
//
// Las pruebas con el modelo real se ejecutan solo si HERRERO_SANA apunta a la carpeta
// de la release models-sana-v1 (con su manifest.json), p. ej.:
//   HERRERO_SANA=/ruta/sana HERRERO_OUT=/tmp/out flutter test test/sana_test.dart
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:herrero/ai/gemma_tokenizer.dart';
import 'package:herrero/ai/model_manager.dart';
import 'package:herrero/ai/photo_prompt.dart';
import 'package:herrero/ai/sana_pipeline.dart';
import 'package:herrero/ai/sd_pipeline.dart';
import 'package:herrero/engine/designer.dart';
import 'package:herrero/views/render_view.dart';

void main() {
  test('los niveles de SD-Turbo pasan a ángulos TrigFlow con el mismo ruido', () {
    final sig = sigmasTable();
    final a999 = sanaAngle(sig, 999), a666 = sanaAngle(sig, 666), a249 = sanaAngle(sig, 249);
    expect(a999, greaterThan(1.45));
    expect(a999, lessThan(math.pi / 2));
    expect(a666, lessThan(a999));
    expect(a249, lessThan(a666));
    expect(a249, greaterThan(0.2));
    // mismo cociente señal/ruido: tan(s) = sigma_SD(t)
    expect(math.tan(a666), closeTo(sig[666], 1e-9));
    expect(sanaNoiseAngles(2), [1.5708, 1.3]);
    expect(sanaNoiseAngles(1), [1.5708]);
  });

  test('máscara latente a 1/32 conserva los barrotes finos', () {
    const px = 256;
    final m = Uint8List(px * px);
    for (var y = 0; y < px; y++) {
      m[y * px + 100] = 255; // barrote de 1 px
    }
    final l = latentMask(m, px, 32);
    expect(l.length, 64);
    expect(l[3], 1.0); // columna 100 ~/ 32 = 3
    expect(l[0], 0.0);
  });

  test('recomendación según el hardware: SANA solo si el equipo aguanta', () {
    String rec(DeviceProfile d) => d.recommended(ModelTask.photo).id;
    expect(rec(DeviceProfile('Windows', false, 32, 16, 200)), 'sana-sprint');
    expect(rec(DeviceProfile('Windows', false, 16, 8, 200)), 'sana-sprint');
    expect(rec(DeviceProfile('Windows', false, 12, 8, 200)), 'sdturbo-int8');
    expect(rec(DeviceProfile('Windows', false, 12, 8, 200, ['NVIDIA GeForce RTX 4050 Laptop GPU'])), 'sana-sprint');
    expect(rec(DeviceProfile('Windows', false, 16, 8, 2)), 'sdturbo-int8', reason: 'sin disco libre');
    expect(rec(DeviceProfile('Windows', false, 8, 4, 200)), 'sdturbo-int8');
    expect(rec(DeviceProfile('Windows', false, 4, 4, 200)), 'sdturbo-lite');
    expect(rec(DeviceProfile('Android', true, 16, 8, 200)), 'sdturbo-int8', reason: 'en móvil nunca el DiT');
    expect(rec(DeviceProfile('Android', true, 6, 8, 200)), 'sdturbo-lite');
    final sana = catalog.firstWhere((m) => m.id == 'sana-sprint');
    expect(sana.sizes, [768, 1024]);
    expect(sana.pcOnly, isTrue);
    expect(DeviceProfile('Windows', false, 16, 8, 200).recommendedSizeFor(sana), 768);
    expect(DeviceProfile('Windows', false, 32, 8, 200).recommendedSizeFor(sana), 1024);
    expect(DeviceProfile('Windows', false, 16, 8, 200, ['NVIDIA RTX 3060']).recommendedSizeFor(sana), 1024);
    final sd = catalog.firstWhere((m) => m.id == 'sdturbo-int8');
    expect(DeviceProfile('Windows', false, 16, 8, 200).recommendedSizeFor(sd), 512);
    expect(DeviceProfile('Windows', false, 16, 8, 200).fits(sana), isTrue);
    expect(DeviceProfile('Android', true, 16, 8, 200).fits(sana), isFalse);
  });

  test('tokenizador BPE de SentencePiece: fusiones por rango y bytes de respaldo', () {
    final tok = GemmaTokenizer.fromJson({
      'normalizer': {
        'type': 'Replace',
        'pattern': {'String': ' '},
        'content': '▁'
      },
      'pre_tokenizer': null,
      'added_tokens': [
        {'id': 2, 'content': '<bos>'},
        {'id': 9, 'content': '<x>'},
      ],
      'model': {
        'type': 'BPE',
        'byte_fallback': true,
        'unk_token': '<unk>',
        'vocab': {
          '<unk>': 0, '<bos>': 2, '<0xC3>': 3, '<0xB1>': 4, 'a': 10, 'b': 11, '▁': 12, 'ab': 13, '▁ab': 14,
          'c': 15, 'abc': 16, '<x>': 9,
        },
        'merges': ['a b', '▁ ab', 'ab c'],
      },
    });
    expect(tok.encode('ab'), [2, 13]);
    expect(tok.encode(' ab'), [2, 14]);
    expect(tok.encode('abc'), [2, 16]);
    expect(tok.encode('ñ', addBos: false), [3, 4]);
    expect(tok.encode('a<x>b', addBos: false), [10, 9, 11]);
  });

  final dir = Platform.environment['HERRERO_SANA'];
  final out = Platform.environment['HERRERO_OUT'];
  group('con SANA-Sprint real', skip: dir == null ? 'HERRERO_SANA no definido' : null, () {
    late Map<String, dynamic> mf;
    late GemmaTokenizer tok;
    setUpAll(() async {
      mf = json.decode(File('$dir/manifest.json').readAsStringSync()) as Map<String, dynamic>;
      tok = await GemmaTokenizer.fromFile('$dir/sana_tokenizer.json');
    });

    test('el tokenizador da los mismos ids que el de Hugging Face', () {
      expect(sanaChi, mf['chi'], reason: 'la instrucción de SANA debe ser idéntica');
      expect(tok.encode(sanaChi).length, mf['chi_tokens']);
      for (final t in mf['tokenizer_tests'] as List) {
        final m = t as Map<String, dynamic>;
        expect(tok.encode(m['text'] as String), [for (final v in m['ids'] as List) v as int], reason: m['text'] as String);
      }
    });

    TestWidgetsFlutterBinding.ensureInitialized();
    for (final px in [768, 1024]) {
      testWidgets('foto fiel a $px px', (tester) async {
        await tester.runAsync(() async {
          final d = designFromPrompt('barandilla de 4 m de largo y 1,1 m de alto galvanizada');
          final f = finishFromSpec(d.spec.finish);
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
                modelDir: dir!,
                family: 'sana',
                textEncoderFile: 'sana_text_encoder_int4.onnx',
                unetFile: 'sana_transformer_int8.onnx',
                vaeEncoderFile: 'dcae_encoder.onnx',
                vaeDecoderFile: 'dcae_decoder.onnx',
                vaeScale: (mf['vae_scaling_factor'] as num).toDouble(),
                prompt: photoPrompt(d, f, sc, roof: false),
                size: px,
                initRgba: rgba,
                initMask: mask,
                initUnshadowed: flat,
                backgroundPrompt: backgroundPrompt(f, sc),
                backgroundTimesteps: Platform.environment['HERRERO_BG'] == null
                    ? sanaRealismTimesteps[1]
                    : [for (final v in Platform.environment['HERRERO_BG']!.split(',')) int.parse(v)],
                seed: 7,
                engine: AiEngine.cpu,
              ),
              (_) {});
          final rep = res.fidelity!;
          // ignore: avoid_print
          print('SANA $px px: $rep · ${res.breakdown} · ${res.elapsed.inSeconds} s');
          expect(res.size, px);
          expect(res.rgba.length, px * px * 4);
          expect(rep.ok, isTrue, reason: '$rep');
          if (out != null) {
            File('$out/sana_fiel_${px}_${Platform.environment['HERRERO_BG'] ?? 'std'}.rgba').writeAsBytesSync(res.rgba);
            File('$out/sana_render_$px.rgba').writeAsBytesSync(rgba);
          }
        });
      }, timeout: const Timeout(Duration(minutes: 20)));
    }

    testWidgets('texto a imagen a 1024 px (sin render)', (tester) async {
      await tester.runAsync(() async {
        final res = await generateImage(
            SdRequest(
              modelDir: dir!,
              family: 'sana',
              textEncoderFile: 'sana_text_encoder_int4.onnx',
              unetFile: 'sana_transformer_int8.onnx',
              vaeEncoderFile: 'dcae_encoder.onnx',
              vaeDecoderFile: 'dcae_decoder.onnx',
              vaeScale: (mf['vae_scaling_factor'] as num).toDouble(),
              prompt: 'photo of a galvanized steel carport for two cars, sandwich panel roof, daylight, realistic',
              size: 1024,
              steps: 2,
              seed: 1,
              engine: AiEngine.cpu,
            ),
            (_) {});
        // ignore: avoid_print
        print('SANA t2i 1024: ${res.breakdown}');
        // la imagen no es plana: hay detalle
        var mean = 0.0, sq = 0.0;
        for (var i = 0; i < res.rgba.length; i += 4) {
          mean += res.rgba[i];
          sq += res.rgba[i] * res.rgba[i].toDouble();
        }
        final n = res.rgba.length / 4;
        mean /= n;
        expect(sq / n - mean * mean, greaterThan(100));
        if (out != null) File('$out/sana_t2i_1024.rgba').writeAsBytesSync(res.rgba);
      });
    }, timeout: const Timeout(Duration(minutes: 20)));
  });
}
