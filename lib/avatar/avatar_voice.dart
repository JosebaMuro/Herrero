// Voz del avatar (Infinito Avatares 1.12.0.a, avatar_voice.go): la IA dice en
// voz alta lo que ha entendido con la voz del endpoint (FreeLLMAPI,
// `/v1/audio/speech`) y el avatar mueve los labios al ritmo del audio. Si el
// endpoint no da voz, en el PC se usa la del sistema (Windows: System.Speech;
// Linux: espeak-ng). Dart puro (sin Flutter): limpieza del texto, petición al
// endpoint, voz del sistema y la envolvente del audio para los labios.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../ai/remote_llm.dart';

/// Voces de OpenAI que entiende FreeLLMAPI; los proveedores que no las tienen
/// usan la suya ('' = la del proveedor).
const avatarVoices = ['alloy', 'ash', 'coral', 'echo', 'fable', 'nova', 'onyx', 'sage', 'shimmer'];

/// Lo que tiene sentido decir en voz alta: sin bloques de código, enlaces,
/// marcas de Markdown ni tablas, y unos 1200 caracteres como mucho, cortando
/// al final de una frase (`cleanSpeech` de Infinito).
String cleanSpeech(String s) {
  s = s.replaceAll(RegExp(r'```[\s\S]*?```'), ' (te dejo el código escrito) ');
  s = s.replaceAllMapped(RegExp(r'`([^`]*)`'), (m) => m[1]!);
  s = s.replaceAllMapped(RegExp(r'!?\[([^\]]*)\]\([^)]*\)'), (m) => m[1]!);
  s = s.replaceAll(RegExp(r'https?://\S+'), '');
  s = s.replaceAll(RegExp(r'^\s{0,3}(#{1,6}\s+|>\s?|[-*+]\s+|\d+[.)]\s+)', multiLine: true), '');
  s = s.replaceAll(RegExp(r'[*_~|]{1,3}'), '');
  s = s.replaceAll(RegExp(r'[ \t]+'), ' ');
  s = s.replaceAll(RegExp(r'\n{2,}'), '\n').trim();
  const max = 1200;
  final r = s.runes.toList();
  if (r.length <= max) return s;
  var cut = String.fromCharCodes(r.take(max));
  var i = cut.length - 1;
  while (i >= 0 && !'.!?…\n'.contains(cut[i])) {
    i--;
  }
  if (i > max ~/ 3) cut = cut.substring(0, i + 1);
  return cut.trim();
}

/// Pide la voz al endpoint. [format] `wav` deja calcular los labios; si el
/// proveedor da otro (mp3), los labios siguen un ritmo de habla.
Future<Uint8List> remoteSpeech(RemoteLlmSettings s, String text,
    {String voice = '', String format = 'wav', http.Client? client}) async {
  text = cleanSpeech(text);
  if (text.isEmpty) throw const FormatException('No hay nada que decir');
  final c = client ?? http.Client();
  try {
    final r = await c
        .post(Uri.parse('${normalizeBaseUrl(s.baseUrl)}/audio/speech'),
            headers: remoteHeaders(s),
            body: jsonEncode({
              'model': s.model.trim().isEmpty ? 'auto' : s.model.trim(),
              'input': text,
              'response_format': format,
              if (voice.isNotEmpty) 'voice': voice,
            }))
        .timeout(const Duration(minutes: 2));
    if (r.statusCode ~/ 100 != 2) throw Exception(remoteHttpError(r.statusCode, utf8.decode(r.bodyBytes, allowMalformed: true)));
    final ct = r.headers['content-type'] ?? '';
    if (ct.startsWith('application/json') || ct.startsWith('text/') || r.bodyBytes.length < 64) {
      throw Exception('El endpoint no ha devuelto audio');
    }
    return r.bodyBytes;
  } on Exception catch (e) {
    throw Exception(remoteError(e, s));
  } finally {
    if (client == null) c.close();
  }
}

/// Extensión del audio por sus primeros bytes.
String audioExt(Uint8List b) {
  String at(int i, int n) => b.length >= i + n ? String.fromCharCodes(b.sublist(i, i + n)) : '';
  if (at(0, 4) == 'RIFF' && at(8, 4) == 'WAVE') return '.wav';
  if (at(0, 4) == 'OggS') return '.ogg';
  if (at(0, 4) == 'fLaC') return '.flac';
  if (at(4, 4) == 'ftyp') return '.m4a';
  return '.mp3';
}

/// Envolvente de un WAV PCM (8, 16, 24 o 32 bits, mono o estéreo): apertura de
/// la boca (0..1) cada [stepMs] milisegundos, con la misma escala que el
/// `AnalyserNode` de Infinito (`(rms - 0,012) × 7`). null si no es un WAV PCM.
List<double>? speechEnvelope(Uint8List wav, {int stepMs = 20}) {
  if (audioExt(wav) != '.wav') return null;
  final bd = ByteData.sublistView(wav);
  int? channels, rate, bits, fmt;
  var pos = 12;
  int? dataAt, dataLen;
  while (pos + 8 <= wav.length) {
    final id = String.fromCharCodes(wav.sublist(pos, pos + 4));
    var len = bd.getUint32(pos + 4, Endian.little);
    final body = pos + 8;
    if (id == 'fmt ' && body + 16 <= wav.length) {
      fmt = bd.getUint16(body, Endian.little);
      channels = bd.getUint16(body + 2, Endian.little);
      rate = bd.getUint32(body + 4, Endian.little);
      bits = bd.getUint16(body + 14, Endian.little);
      if (fmt == 0xFFFE && body + 26 <= wav.length) fmt = bd.getUint16(body + 24, Endian.little);
    } else if (id == 'data') {
      // los WAV en streaming traen 0 o 0xFFFFFFFF: hasta el final
      if (len == 0 || len == 0xFFFFFFFF || body + len > wav.length) len = wav.length - body;
      dataAt = body;
      dataLen = len;
      break;
    }
    pos = body + len + (len & 1);
  }
  if (dataAt == null || channels == null || rate == null || bits == null || channels == 0 || rate == 0) return null;
  if (fmt != 1 && !(fmt == 3 && bits == 32)) return null;
  final bps = bits ~/ 8;
  if (bps < 1 || bps > 4) return null;
  final frame = bps * channels;
  final frames = dataLen! ~/ frame;
  final per = math.max(1, rate * stepMs ~/ 1000);
  double sample(int off) => switch (bps) {
        1 => (wav[off] - 128) / 128,
        2 => bd.getInt16(off, Endian.little) / 32768,
        3 => (((wav[off] | wav[off + 1] << 8 | wav[off + 2] << 16) << 8).toSigned(32) >> 8) / 8388608,
        _ => fmt == 3 ? bd.getFloat32(off, Endian.little) : bd.getInt32(off, Endian.little) / 2147483648,
      };
  final out = <double>[];
  for (var f0 = 0; f0 < frames; f0 += per) {
    final n = math.min(per, frames - f0);
    var acc = 0.0;
    for (var k = 0; k < n; k++) {
      final v = sample(dataAt + (f0 + k) * frame); // primer canal
      acc += v * v;
    }
    final rms = math.sqrt(acc / n);
    out.add(((rms - .012) * 7).clamp(0.0, 1.0));
  }
  return out;
}

/// Duración de un WAV según su envolvente.
Duration envelopeDuration(List<double> env, {int stepMs = 20}) => Duration(milliseconds: env.length * stepMs);

/// Orden para la voz del sistema que deja [text] (en [textFile]) en el WAV
/// [outWav], o null si este sistema no tiene (Android, iOS, macOS sin probar).
(String, List<String>)? systemSpeechCommand(String textFile, String outWav, {String? os}) {
  os ??= Platform.operatingSystem;
  String ps(String p) => p.replaceAll("'", "''");
  switch (os) {
    case 'windows':
      return (
        'powershell',
        [
          '-NoProfile',
          '-NonInteractive',
          '-Command',
          "Add-Type -AssemblyName System.Speech; "
              r"$s = New-Object System.Speech.Synthesis.SpeechSynthesizer; "
              r"try { $s.SelectVoiceByHints('NotSet', 'NotSet', 0, [Globalization.CultureInfo]'es-ES') } catch {}; "
              "\$s.SetOutputToWaveFile('${ps(outWav)}'); "
              "\$s.Speak([IO.File]::ReadAllText('${ps(textFile)}', [Text.Encoding]::UTF8)); "
              r"$s.Dispose()",
        ],
      );
    case 'linux':
      return ('espeak-ng', ['-v', 'es', '-w', outWav, '-f', textFile]);
  }
  return null;
}

/// Voz del sistema en WAV, o null si no hay.
Future<Uint8List?> systemSpeech(String text) async {
  text = cleanSpeech(text);
  if (text.isEmpty) return null;
  final dir = await Directory.systemTemp.createTemp('herrero-voz');
  try {
    final txt = File('${dir.path}${Platform.pathSeparator}texto.txt');
    final wav = File('${dir.path}${Platform.pathSeparator}voz.wav');
    await txt.writeAsString(text);
    final cmd = systemSpeechCommand(txt.path, wav.path);
    if (cmd == null) return null;
    for (final exe in [cmd.$1, if (cmd.$1 == 'espeak-ng') 'espeak']) {
      try {
        final r = await Process.run(exe, cmd.$2).timeout(const Duration(minutes: 1));
        if (r.exitCode == 0 && await wav.exists() && await wav.length() > 64) return await wav.readAsBytes();
      } catch (_) {}
    }
    return null;
  } finally {
    await dir.delete(recursive: true).catchError((_) => dir);
  }
}
