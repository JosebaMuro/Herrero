// La IA habla: pide la voz (endpoint o sistema), la reproduce y publica la
// apertura de la boca al ritmo del audio para que el avatar mueva los labios
// (Infinito Avatares 1.12.0.a: avSpeak / lfLevel).
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../ai/remote_settings.dart';
import 'avatar_motion.dart' show talkAt;
import 'avatar_voice.dart';

/// De dónde sale la voz.
abstract class SpeechSource {
  /// Audio para [text] (WAV si se puede) o null si no hay voz.
  Future<Uint8List?> speech(String text, String voice);
}

/// La del endpoint de Ajustes (FreeLLMAPI integrado o externo) y, si falla,
/// la del sistema en el PC.
class DefaultSpeechSource implements SpeechSource {
  /// Último error del endpoint (para decirlo al probar la voz).
  String? lastError;

  @override
  Future<Uint8List?> speech(String text, String voice) async {
    lastError = null;
    final s = await RemoteLlmStore.instance.load();
    if (s.usable) {
      try {
        return await remoteSpeech(await resolveRemote(s), text, voice: voice);
      } catch (e) {
        lastError = '$e'.replaceFirst('Exception: ', '');
      }
    }
    return systemSpeech(text);
  }
}

/// Reproduce audio y dice por dónde va.
abstract class SpeechPlayer {
  Future<void> play(Uint8List audio);
  Future<void> stop();

  /// Termina de sonar.
  Stream<void> get done;
}

class AudioSpeechPlayer implements SpeechPlayer {
  AudioPlayer? _p;
  File? _file;
  final _done = StreamController<void>.broadcast();
  StreamSubscription<void>? _sub;

  @override
  Stream<void> get done => _done.stream;

  @override
  Future<void> play(Uint8List audio) async {
    await stop();
    // DeviceFileSource funciona en todas las plataformas (BytesSource no)
    final f = File('${Directory.systemTemp.path}${Platform.pathSeparator}herrero-voz-${DateTime.now().microsecondsSinceEpoch}${audioExt(audio)}');
    await f.writeAsBytes(audio);
    _file = f;
    final p = _p ??= AudioPlayer();
    _sub = p.onPlayerComplete.listen((_) => _done.add(null));
    await p.play(DeviceFileSource(f.path));
  }

  @override
  Future<void> stop() async {
    await _sub?.cancel();
    _sub = null;
    try {
      await _p?.stop();
    } catch (_) {}
    final f = _file;
    _file = null;
    if (f != null) await f.delete().catchError((_) => f);
  }
}

/// La voz del avatar de la IA.
class AvatarSpeech {
  AvatarSpeech({SpeechSource? source, SpeechPlayer? player}) : source = source ?? DefaultSpeechSource() {
    _player = player;
  }

  static AvatarSpeech instance = AvatarSpeech();

  /// Hablar solo al terminar de entender (en `flutter test`, nunca).
  static bool auto = !Platform.environment.containsKey('FLUTTER_TEST');

  final SpeechSource source;
  SpeechPlayer? _player;
  SpeechPlayer get player => _player ??= AudioSpeechPlayer();

  /// La IA habla (`avatar_sin_voz` de Infinito: activada por defecto).
  final on = ValueNotifier<bool>(true);

  /// Voz ('' = la del proveedor).
  final voice = ValueNotifier<String>('');

  /// Está hablando.
  final speaking = ValueNotifier<bool>(false);

  /// Apertura de la boca ahora (0..1).
  final level = ValueNotifier<double>(0);

  static const _kOn = 'avatar.voz';
  static const _kVoice = 'avatar.voz.nombre';

  Timer? _tick;
  StreamSubscription<void>? _doneSub;
  var _gen = 0;

  Future<void> load() async {
    try {
      final sp = await SharedPreferences.getInstance();
      on.value = sp.getBool(_kOn) ?? true;
      voice.value = sp.getString(_kVoice) ?? '';
    } catch (_) {}
  }

  Future<void> set({bool? enabled, String? name}) async {
    if (enabled != null) on.value = enabled;
    if (name != null) voice.value = name;
    if (!on.value) await stop();
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setBool(_kOn, on.value);
      await sp.setString(_kVoice, voice.value);
    } catch (_) {}
  }

  /// Dice [text]. Sin [force] solo si la voz está activada (y no en pruebas).
  /// Con [force] (Probar la voz, Escuchar) lanza si no hay voz.
  Future<void> say(String text, {bool force = false}) async {
    if (!force && (!on.value || !auto)) return;
    final clean = cleanSpeech(text);
    if (clean.isEmpty) return;
    await stop();
    final gen = ++_gen;
    speaking.value = true;
    final sw = Stopwatch()..start();
    // mientras llega el audio la boca está quieta
    Uint8List? audio;
    try {
      audio = await source.speech(clean, voice.value);
    } catch (e) {
      if (gen == _gen) _end();
      if (force) rethrow;
      return;
    }
    if (gen != _gen) return;
    if (audio == null) {
      _end();
      if (force) {
        final err = source is DefaultSpeechSource ? (source as DefaultSpeechSource).lastError : null;
        throw Exception(err != null
            ? 'Sin voz: $err'
            : 'Sin voz: activa el endpoint de IA (FreeLLMAPI) en Ajustes'
                '${Platform.isLinux ? ' o instala espeak-ng' : ''}.');
      }
      return;
    }
    final env = speechEnvelope(audio);
    sw.reset();
    _doneSub = player.done.listen((_) {
      if (gen == _gen) _end();
    });
    try {
      await player.play(audio);
    } catch (e) {
      if (gen == _gen) _end();
      if (force) throw Exception('No se pudo reproducir la voz: $e');
      return;
    }
    sw.reset();
    var smooth = 0.0;
    final total = env == null ? null : envelopeDuration(env) + const Duration(milliseconds: 400);
    _tick = Timer.periodic(const Duration(milliseconds: 33), (_) {
      final t = sw.elapsedMilliseconds;
      final double raw;
      if (env != null) {
        final i = t ~/ 20;
        raw = i < env.length ? env[i] : 0;
        // por si el reproductor no avisa al acabar
        if (t > total!.inMilliseconds) {
          if (gen == _gen) _end();
          return;
        }
      } else {
        raw = talkAt(t / 1000, .7); // mp3: ritmo de habla
      }
      // sube deprisa y baja despacio (como lfFrame)
      smooth += (raw - smooth) * (raw > smooth ? .55 : .25);
      level.value = math.max(0, smooth);
    });
  }

  void _end() {
    _tick?.cancel();
    _tick = null;
    _doneSub?.cancel();
    _doneSub = null;
    level.value = 0;
    speaking.value = false;
  }

  /// Calla.
  Future<void> stop() async {
    _gen++;
    _end();
    await _player?.stop();
  }
}
