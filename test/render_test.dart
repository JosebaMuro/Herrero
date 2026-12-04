import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:herrero/engine/catalog.dart';
import 'package:herrero/engine/designer.dart';
import 'package:herrero/engine/model.dart';
import 'package:herrero/services/export.dart';
import 'package:herrero/views/drawing_utils.dart';
import 'package:herrero/views/iso_view.dart';
import 'package:herrero/views/render_view.dart';

Future<void> _save(ui.Image img, String path) async {
  final bd = await img.toByteData(format: ui.ImageByteFormat.png);
  File(path).writeAsBytesSync(bd!.buffer.asUint8List());
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final out = Platform.environment['HERRERO_OUT'];
  setUpAll(() async {
    final loader = FontLoader('Roboto')
      ..addFont(rootBundle.load('assets/fonts/Roboto-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Roboto-Bold.ttf'));
    await loader.load();
  });

  final prompts = {for (final t in typologies) t.type.name: t.example};
  for (final e in prompts.entries) {
    testWidgets('dibujos ${e.key}', (tester) async {
      await tester.runAsync(() async {
        final d = designFromPrompt(e.value);
        final iso = await paintToImage((c, s) => IsoPainter(d).paint(c, s), const Size(900, 640), 1);
        final sw = Stopwatch()..start();
        final (_, ren) = await renderHq(d, finishFromSpec(d.spec.finish), OrbitCamera(), width: 900, height: 600, ss: 1);
        // ignore: avoid_print
        print('${e.key}: render z-buffer 900x600 en ${sw.elapsedMilliseconds} ms');
        expect(iso.width, 900);
        expect(ren.width, 900);
        final pdf = await buildPdf(d);
        expect(pdf.length, greaterThan(10000));
        if (out != null) {
          await _save(iso, '$out/${e.key}_iso.png');
          await _save(ren, '$out/${e.key}_render.png');
          File('$out/${e.key}.pdf').writeAsBytesSync(pdf);
        }
      });
    });
  }

  // Terreno no llano: el render dibuja el terreno inclinado o en bancales bajo la estructura.
  const sloped = {
    'marquesina_pendiente': 'marquesina de 6 x 4 m y 2,5 m de alto en terreno con pendiente del 10 %',
    'valla_escalonada': 'valla escalonada de 10 m y 1,5 m de alto en terreno con desnivel de 1 m',
  };
  for (final e in sloped.entries) {
    testWidgets('render en terreno no llano ${e.key}', (tester) async {
      await tester.runAsync(() async {
        final d = designFromPrompt(e.value);
        expect(d.surfaces.any((s) => s.kind == SurfaceKind.ground), isTrue);
        final iso = await paintToImage((c, s) => IsoPainter(d).paint(c, s), const Size(900, 640), 1);
        final (_, ren) = await renderHq(d, finishFromSpec(d.spec.finish), OrbitCamera(), width: 900, height: 600, ss: 1);
        expect(ren.width, 900);
        if (out != null) {
          await _save(iso, '$out/${e.key}_iso.png');
          await _save(ren, '$out/${e.key}_render.png');
        }
      });
    });
  }

  // Texto de prueba de Joseba: barandilla de balcón sobre el peto, con listones y soporte de tiestos.
  const balcon = 'Barandilla de balcon formada por 5 listones frontales de 20×50 mm horizontales, con llanta de 30×5 mm '
      'vertical en extremos y centro y 170 mm de llanta hacia el interior en parte superior e inferior. Tiene una altura '
      'exterior de 390 mm e interior de 685 mm para union por el interior de la fachada del balcon. Lleva a media altura '
      'entre las llantas, apolladas y soldadas longitudinal para poner tiestos. Pintada en negro.';
  testWidgets('render barandilla de balcón sobre peto', (tester) async {
    await tester.runAsync(() async {
      final d = designFromPrompt(balcon);
      final cam = OrbitCamera()
        ..yaw = 2.35
        ..pitch = 0.42;
      final (_, ren) = await renderHq(d, finishFromSpec(d.spec.finish), cam, width: 900, height: 600, ss: 2);
      final iso = await paintToImage((c, s) => IsoPainter(d).paint(c, s), const Size(900, 640), 1);
      expect(ren.width, 900);
      final pdf = await buildPdf(d);
      expect(pdf.length, greaterThan(10000));
      if (out != null) {
        await _save(ren, '$out/barandilla_balcon_render.png');
        await _save(iso, '$out/barandilla_balcon_iso.png');
        File('$out/barandilla_balcon.pdf').writeAsBytesSync(pdf);
      }
    });
  });

  // Caso de Joseba: inox con doble pasamanos (antes salía de tubo cuadrado y con un solo pasamanos).
  const inoxRail = 'barandilla de acero inoxidable de doble pasamanos de 1,10 m de altura y 4 m de largo';
  testWidgets('render barandilla inox doble pasamanos', (tester) async {
    await tester.runAsync(() async {
      final d = designFromPrompt(inoxRail);
      final (_, ren) = await renderHq(d, finishFromSpec(d.spec.finish), OrbitCamera(), width: 900, height: 600, ss: 2);
      expect(ren.width, 900);
      if (out != null) await _save(ren, '$out/barandilla_inox_doble_render.png');
    });
  });
}
