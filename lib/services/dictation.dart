import 'dart:ffi';
import 'dart:io';

import 'package:flutter/services.dart';

/// Dictado por voz con lo que trae el sistema, sin modelos ni permisos nuevos:
///  · Android: el reconocedor de voz del sistema (RecognizerIntent, es-ES);
///    devuelve el texto.
///  · Windows: el dictado de Windows (Win + H) escribe en el campo que tiene
///    el foco; devuelve null.
///  · Resto: el micrófono del teclado (iPhone) o nada.
class Dictation {
  static const _ch = MethodChannel('herrero/voz');

  static bool get supported => Platform.isAndroid || Platform.isWindows;

  /// Qué hacer si no hay dictado propio.
  static String get hint => Platform.isIOS
      ? 'Usa el micrófono del teclado para dictar.'
      : 'Este sistema no trae dictado: escribe la descripción o usa el croquis.';

  static Future<String?> listen() async {
    if (Platform.isAndroid) {
      return _ch.invokeMethod<String>('dictar', {'idioma': 'es-ES', 'aviso': 'Describe la estructura'});
    }
    if (Platform.isWindows) {
      _winH();
      return null;
    }
    throw UnsupportedError(hint);
  }

  /// Pulsa Win + H: abre el dictado de Windows sobre el campo con el foco.
  static void _winH() {
    final user32 = DynamicLibrary.open('user32.dll');
    final keybd = user32.lookupFunction<Void Function(Uint8, Uint8, Uint32, IntPtr), void Function(int, int, int, int)>(
        'keybd_event');
    const win = 0x5B, h = 0x48, up = 0x0002;
    keybd(win, 0, 0, 0);
    keybd(h, 0, 0, 0);
    keybd(h, 0, up, 0);
    keybd(win, 0, up, 0);
  }
}
