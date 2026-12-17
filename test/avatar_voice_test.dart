// Voz del avatar (Infinito Avatares 1.12.0.a): limpieza del texto, voz del
// endpoint, voz del sistema, labios al ritmo del audio y reproducción.
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:herrero/ai/remote_llm.dart';
import 'package:herrero/avatar/avatar_speaker.dart';
import 'package:herrero/avatar/avatar_voice.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// WAV PCM de [secs] segundos: silencio y luego un tono de amplitud [amp].
Uint8List wav({int rate = 16000, int channels = 1, int bits = 16, double silence = .5, double tone = .5, double amp = .5}) {
  final n = ((silence + tone) * rate).round();
  final bps = bits ~/ 8;
  final data = ByteData(n * channels * bps);
  for (var i = 0; i < n; i++) {
    final v = i < silence * rate ? 0.0 : amp * math.sin(2 * math.pi * 220 * i / rate);
    for (var c = 0; c < channels; c++) {
      final off = (i * channels + c) * bps;
      if (bits == 8) {
        data.setUint8(off, (128 + v * 127).round());
      } else {
        data.setInt16(off, (v * 32767).round(), Endian.little);
      }
    }
  }
  final h = ByteData(44);
  void str(int o, String s) => s.codeUnits.asMap().forEach((i, c) => h.setUint8(o + i, c));
  str(0, 'RIFF');
  h.setUint32(4, 36 + data.lengthInBytes, Endian.little);
  str(8, 'WAVE');
  str(12, 'fmt ');
  h.setUint32(16, 16, Endian.little);
  h.setUint16(20, 1, Endian.little);
  h.setUint16(22, channels, Endian.little);
  h.setUint32(24, rate, Endian.little);
  h.setUint32(28, rate * channels * bps, Endian.little);
  h.setUint16(32, channels * bps, Endian.little);
  h.setUint16(34, bits, Endian.little);
  str(36, 'data');
  h.setUint32(40, data.lengthInBytes, Endian.little);
  return Uint8List.fromList([...h.buffer.asUint8List(), ...data.buffer.asUint8List()]);
}

class FakeSource implements SpeechSource {
  FakeSource(this.audio);
  Uint8List? audio;
  final asked = <(String, String)>[];
  @override
  Future<Uint8List?> speech(String text, String voice) async {
    asked.add((text, voice));
    return audio;
  }
}

class FakePlayer implements SpeechPlayer {
  final _done = StreamController<void>.broadcast();
  final played = <Uint8List>[];
  var stops = 0;
  @override
  Stream<void> get done => _done.stream;
  void finish() => _done.add(null);
  @override
  Future<void> play(Uint8List audio) async => played.add(audio);
  @override
  Future<void> stop() async => stops++;
}

void main() {
  test('limpia el texto como Infinito', () {
    expect(cleanSpeech('# Título\n\n**Hola** `x` [enlace](http://a.b) ```\ncódigo\n``` https://ejemplo.com fin'),
        'Título\nHola x enlace (te dejo el código escrito) fin');
    expect(cleanSpeech('- uno\n- dos'), 'uno\ndos');
    final long = List.filled(300, 'Frase corta.').join(' ');
    final c = cleanSpeech(long);
    expect(c.length, lessThanOrEqualTo(1200));
    expect(c.endsWith('.'), isTrue);
    expect(cleanSpeech('   '), '');
  });

  test('envolvente del audio para los labios', () {
    final env = speechEnvelope(wav())!;
    expect(env.length, 50); // 1 s en pasos de 20 ms
    expect(env.take(24).every((v) => v == 0), isTrue); // silencio: boca cerrada
    expect(env.skip(26).every((v) => v > .9), isTrue); // tono fuerte: boca abierta
    final soft = speechEnvelope(wav(amp: .05))!;
    expect(soft.last, inExclusiveRange(.05, .5));
    expect(speechEnvelope(wav(channels: 2))!.length, 50);
    expect(speechEnvelope(wav(bits: 8))!.last, greaterThan(.9));
    expect(envelopeDuration(env), const Duration(seconds: 1));
    expect(speechEnvelope(Uint8List.fromList([0xFF, 0xFB, 0x90, 0, ...List.filled(100, 0)])), isNull); // mp3
    expect(audioExt(wav()), '.wav');
    expect(audioExt(Uint8List.fromList([...ascii.encode('ID3'), 0, 0, 0, 0, 0])), '.mp3');
    expect(audioExt(Uint8List.fromList([0, 0, 0, 0x18, ...ascii.encode('ftypM4A ')])), '.m4a');
  });

  test('voz del sistema en el PC', () {
    final w = systemSpeechCommand(r"C:\t\o'k.txt", r'C:\t\voz.wav', os: 'windows')!;
    expect(w.$1, 'powershell');
    expect(w.$2.last, contains('System.Speech'));
    expect(w.$2.last, contains("'C:\\t\\o''k.txt'")); // comillas escapadas
    final l = systemSpeechCommand('/t/x.txt', '/t/v.wav', os: 'linux')!;
    expect(l.$1, 'espeak-ng');
    expect(l.$2, ['-v', 'es', '-w', '/t/v.wav', '-f', '/t/x.txt']);
    expect(systemSpeechCommand('a', 'b', os: 'android'), isNull);
  });

  test('pide la voz al endpoint (FreeLLMAPI /audio/speech)', () async {
    late http.Request seen;
    final audio = wav();
    final c = MockClient((r) async {
      seen = r;
      return http.Response.bytes(audio, 200, headers: {'content-type': 'audio/wav'});
    });
    const s = RemoteLlmSettings(enabled: true, baseUrl: 'http://127.0.0.1:8686', apiKey: 'k');
    final b = await remoteSpeech(s, '**Hola**', voice: 'nova', client: c);
    expect(b, audio);
    expect(seen.url.path, '/v1/audio/speech');
    expect(seen.headers['Authorization'], 'Bearer k');
    final j = jsonDecode(seen.body) as Map;
    expect(j['input'], 'Hola');
    expect(j['voice'], 'nova');
    expect(j['response_format'], 'wav');
    // sin voz: error claro
    final bad = MockClient((_) async => http.Response('{"error":{"message":"no tts"}}', 404));
    await expectLater(remoteSpeech(s, 'hola', client: bad), throwsException);
    final json = MockClient((_) async => http.Response('{"ok":true}', 200, headers: {'content-type': 'application/json'}));
    await expectLater(remoteSpeech(s, 'hola', client: json), throwsException);
  });

  group('la IA habla', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('reproduce el audio y mueve la boca con su volumen', () async {
      final src = FakeSource(wav(silence: .3, tone: .6));
      final pl = FakePlayer();
      final sp = AvatarSpeech(source: src, player: pl);
      await sp.set(name: 'nova');
      await sp.say('Voy a dibujar una marquesina.', force: true);
      expect(sp.speaking.value, isTrue);
      expect(pl.played.single, src.audio);
      expect(src.asked.single, ('Voy a dibujar una marquesina.', 'nova'));
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(sp.level.value, lessThan(.05)); // silencio al principio
      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(sp.level.value, greaterThan(.5)); // habla
      pl.finish();
      await Future<void>.delayed(Duration.zero);
      expect(sp.speaking.value, isFalse);
      expect(sp.level.value, 0);
    });

    test('termina sola aunque el reproductor no avise, y se puede callar', () async {
      final pl = FakePlayer();
      final sp = AvatarSpeech(source: FakeSource(wav(silence: .05, tone: .1)), player: pl);
      await sp.say('hola', force: true);
      await Future<void>.delayed(const Duration(milliseconds: 700));
      expect(sp.speaking.value, isFalse);
      await sp.say('otra vez', force: true);
      expect(sp.speaking.value, isTrue);
      await sp.stop();
      expect(sp.speaking.value, isFalse);
      expect(pl.stops, greaterThan(0));
    });

    test('mp3: la boca sigue un ritmo de habla hasta que acaba', () async {
      final pl = FakePlayer();
      final sp = AvatarSpeech(source: FakeSource(Uint8List.fromList([0xFF, 0xFB, ...List.filled(200, 1)])), player: pl);
      await sp.say('hola', force: true);
      var max = 0.0;
      for (var i = 0; i < 20; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 40));
        max = math.max(max, sp.level.value);
      }
      expect(max, greaterThan(.1));
      expect(sp.speaking.value, isTrue);
      pl.finish();
      await Future<void>.delayed(Duration.zero);
      expect(sp.speaking.value, isFalse);
    });

    test('sin voz: al probarla avisa; sola no dice nada', () async {
      final sp = AvatarSpeech(source: FakeSource(null), player: FakePlayer());
      await expectLater(sp.say('hola', force: true), throwsException);
      expect(sp.speaking.value, isFalse);
      // en las pruebas (y con la voz apagada) no habla sola
      final src = FakeSource(wav());
      final sp2 = AvatarSpeech(source: src, player: FakePlayer());
      await sp2.say('hola');
      expect(src.asked, isEmpty);
    });

    test('la voz se guarda en Ajustes', () async {
      final sp = AvatarSpeech(source: FakeSource(null), player: FakePlayer());
      await sp.set(enabled: false, name: 'onyx');
      final sp2 = AvatarSpeech(source: FakeSource(null), player: FakePlayer());
      await sp2.load();
      expect(sp2.on.value, isFalse);
      expect(sp2.voice.value, 'onyx');
    });
  });
}
