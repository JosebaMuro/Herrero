// Ajustes del endpoint de IA (FreeLLMAPI, la pasarela de Infinito / 9000
// tokens, u otro compatible con OpenAI), guardados en shared_preferences.
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'remote_core.dart';

export 'remote_core.dart';

class RemoteLlmStore {
  RemoteLlmStore._();
  static final instance = RemoteLlmStore._();
  static const _key = 'ai.remote';

  RemoteLlmSettings? _cache;

  Future<RemoteLlmSettings> load() async {
    if (_cache != null) return _cache!;
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_key);
      _cache = raw == null
          ? const RemoteLlmSettings()
          : RemoteLlmSettings.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      _cache = const RemoteLlmSettings();
    }
    return _cache!;
  }

  Future<void> save(RemoteLlmSettings s) async {
    _cache = s;
    final p = await SharedPreferences.getInstance();
    await p.setString(_key, jsonEncode(s.toJson()));
  }
}
