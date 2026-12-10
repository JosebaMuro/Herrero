// Render de la app: la escena (render_scene.dart, sin Flutter) y su paso a imagen.
import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import '../engine/model.dart';
import 'render_scene.dart';

export 'render_scene.dart';

/// Convierte una imagen a bytes RGBA.
Future<Uint8List?> imageRgba(ui.Image img) async {
  final bd = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
  return bd?.buffer.asUint8List();
}

/// Convierte píxeles RGBA en una imagen.
Future<ui.Image> rgbaToImage(Uint8List px, int w, int h) {
  final c = Completer<ui.Image>();
  ui.decodeImageFromPixels(px, w, h, ui.PixelFormat.rgba8888, c.complete);
  return c.future;
}

/// Render de alta calidad listo para PDF o IA: devuelve (RGBA, imagen).
/// Con [backdrop] (base de la foto IA) el alfa del RGBA es la máscara de la
/// estructura; la imagen devuelta es opaca.
Future<(Uint8List, ui.Image)> renderHq(Design d, Finish finish, OrbitCamera cam,
    {int width = 1200,
    int height = 800,
    int ss = 2,
    double sun = 0.9,
    bool roof = true,
    ZBackdrop? backdrop}) async {
  final scene = SceneMesh.build(d, finish, roof: roof).pack();
  final px = await renderRgba(scene, zViewFor(cam, width, height, sun: sun, ss: ss, backdrop: backdrop));
  if (backdrop == null) return (px, await rgbaToImage(px, width, height));
  final opaque = Uint8List.fromList(px);
  for (var i = 3; i < opaque.length; i += 4) {
    opaque[i] = 255;
  }
  return (px, await rgbaToImage(opaque, width, height));
}
