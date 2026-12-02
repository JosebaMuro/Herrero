// Ayudas de la app para llevar cada paso de la IA al endpoint de Ajustes
// (FreeLLMAPI integrado o externo) y volver al modelo local si falla.
import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import '../plans/plan_token.dart';
import 'remote_settings.dart';

export 'remote_settings.dart';

/// Ajustes del endpoint si [step] lo usa (con el integrado arrancado), o null.
/// Lanza si el endpoint está activado pero no se puede preparar.
Future<RemoteLlmSettings?> remoteFor(AiStep step) async {
  final s = await RemoteLlmStore.instance.load();
  if (!s.usableFor(step)) return null;
  return resolveRemote(s);
}

/// El endpoint está activado para [step] (sin arrancarlo).
Future<bool> remoteOn(AiStep step) async => (await RemoteLlmStore.instance.load()).usableFor(step);

/// Si el endpoint falla en [step], se puede seguir con el modelo local.
Future<bool> remoteFallsBack() async => (await RemoteLlmStore.instance.load()).fallbackLocal;

/// RGBA -> PNG para los modelos con visión, con el lado mayor como mucho [maxSide].
Future<Uint8List> visionPng(Uint8List rgba, int w, int h, {int maxSide = 1600}) async {
  final k = w > h ? maxSide / w : maxSide / h;
  final tw = k < 1 ? (w * k).round() : w, th = k < 1 ? (h * k).round() : h;
  final c = Completer<ui.Image>();
  ui.decodeImageFromPixels(rgba, w, h, ui.PixelFormat.rgba8888, c.complete, targetWidth: tw, targetHeight: th);
  final img = await c.future;
  try {
    final bd = await img.toByteData(format: ui.ImageByteFormat.png);
    return bd!.buffer.asUint8List();
  } finally {
    img.dispose();
  }
}

/// Texto transcrito (un renglón por línea, columnas con dos espacios) como
/// fichas de texto colocadas en renglones, para el mismo análisis que el OCR.
List<PlanToken> linesToTokens(String text) {
  final out = <PlanToken>[];
  var y = 0.0;
  for (final raw in text.split('\n')) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    var x = 0.0;
    for (final part in line.split(RegExp(r'\s{2,}|\t|\s\|\s'))) {
      final p = part.trim();
      if (p.isEmpty) continue;
      final w = p.length * 10.0;
      out.add(PlanToken(p, x, y, x + w, y + 16, confidence: 0.9));
      x += w + 30;
    }
    y += 24;
  }
  return out;
}
