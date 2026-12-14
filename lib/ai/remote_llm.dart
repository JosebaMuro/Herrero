// IA por un endpoint compatible con OpenAI (FreeLLMAPI u otro): alternativa
// opcional a los modelos locales en cada paso (comprensión, ficha, foto,
// planos, croquis y facturas). Dart puro (app y TUI).
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import '../avatar/avatar_activity.dart';

import '../engine/comprehension_aids.dart';
import '../engine/model.dart';
import '../engine/reading_flow.dart';
import '../engine/understanding.dart';
import 'local_text.dart';

/// Proyecto FreeLLMAPI (proxy que reúne los planes gratuitos de muchos
/// proveedores tras un único endpoint `/v1` compatible con OpenAI).
const freeLlmApiRepo = 'https://github.com/tashfeenahmed/freellmapi';

/// Direcciones habituales de FreeLLMAPI: servidor/Docker y app de escritorio.
const freeLlmApiDocker = 'http://localhost:3001/v1';
const freeLlmApiDesktop = 'http://127.0.0.1:31415/v1';

/// Pasos de la IA que pueden ir por el endpoint.
enum AiStep { understand, reason, photo, plans, sketch, invoices }

extension AiStepLabel on AiStep {
  String get label => switch (this) {
        AiStep.understand => 'Comprensión de la petición',
        AiStep.reason => 'Razonar la ficha',
        AiStep.photo => 'Foto realista',
        AiStep.plans => 'Leer planos (texto y cotas)',
        AiStep.sketch => 'Interpretar croquis (visión)',
        AiStep.invoices => 'Leer facturas y tarifas',
      };

  /// Qué hace el endpoint en este paso.
  String get how => switch (this) {
        AiStep.understand => 'Embeddings (/v1/embeddings) para reconocer la tipología.',
        AiStep.reason => 'Chat (/v1/chat/completions) que rellena la ficha.',
        AiStep.photo => 'Imagen (/v1/images/generations) a partir de la descripción: no copia el render exacto.',
        AiStep.plans => 'Modelo con visión que transcribe textos y cotas del plano.',
        AiStep.sketch => 'Modelo con visión que describe el croquis.',
        AiStep.invoices => 'Modelo con visión que transcribe las líneas de la factura.',
      };
}

/// Forma de pedir la ficha al modelo del endpoint.
enum PromptProfile { auto, compact, large }

extension PromptProfileLabel on PromptProfile {
  String get label => switch (this) {
        PromptProfile.auto => 'Automático según el modelo',
        PromptProfile.compact => 'Compacto (modelos pequeños y gratuitos)',
        PromptProfile.large => 'Completo por pasos (Claude Fable u Opus, GPT, Gemini…)',
      };
}

/// Modelos grandes que aprovechan el flujo de lectura completo (razonan los
/// siete pasos y devuelven dudas y el origen de cada dato).
bool isLargeModel(String model) => RegExp(
        r'claude|fable|mythos|opus|sonnet|haiku|gpt-?4|gpt-?5|(^|[/:\-])o[134](-|$)|gemini|deepseek|grok|kimi|glm|'
        r'mistral-large|llama-?3\.?[13]?-?(70|405)b|qwen3?-?(14|30|32|72|235)b|qwq|auto:smart',
        caseSensitive: false)
    .hasMatch(model);

/// Modelos que razonan siempre y no admiten temperatura (Claude 4.6 y
/// posteriores, Fable, serie o de OpenAI, GPT-5): se pide sin ella.
bool rejectsSampling(String model) =>
    RegExp(r'claude|fable|mythos|opus|sonnet|haiku|(^|[/:\-])o[134](-|$)|gpt-?5', caseSensitive: false).hasMatch(model);

/// Ajustes del endpoint remoto (se guardan en `ai.remote.*`).
class RemoteLlmSettings {
  const RemoteLlmSettings({
    this.enabled = false,
    this.baseUrl = freeLlmApiDocker,
    this.apiKey = '',
    this.model = 'auto',
    this.fallbackLocal = true,
    this.timeoutS = 90,
    this.embedded = true,
    this.off = const {},
    this.promptProfile = PromptProfile.auto,
  });

  /// Cómo se le pide la ficha al modelo del endpoint.
  final PromptProfile promptProfile;

  /// Perfil efectivo: en automático, el completo para modelos grandes.
  bool get largePrompt => switch (promptProfile) {
        PromptProfile.large => true,
        PromptProfile.compact => false,
        PromptProfile.auto => isLargeModel(model),
      };

  /// Pasos que NO usan el endpoint (por defecto, todos lo usan).
  final Set<AiStep> off;

  /// El endpoint se usa en [step].
  bool usableFor(AiStep step) => usable && !off.contains(step);

  /// Usar el FreeLLMAPI que trae Herrero (lo arranca él, URL y clave solas).
  final bool embedded;

  /// Usar el endpoint (en los pasos que no estén en [off]).
  final bool enabled;

  /// URL base hasta `/v1` (se admite sin `/v1` y con barra final).
  final String baseUrl;

  /// Clave unificada (`freellmapi-…`) o la del proveedor; vacía si no pide.
  final String apiKey;

  /// Modelo: `auto` deja elegir a FreeLLMAPI (`auto:fast`, `auto:smart`, un id…).
  final String model;

  /// Si el endpoint falla, usar el modelo local instalado.
  final bool fallbackLocal;
  final int timeoutS;

  bool get usable => enabled && (embedded || baseUrl.trim().isNotEmpty);

  RemoteLlmSettings copyWith(
          {bool? enabled,
          String? baseUrl,
          String? apiKey,
          String? model,
          bool? fallbackLocal,
          int? timeoutS,
          bool? embedded,
          Set<AiStep>? off,
          PromptProfile? promptProfile}) =>
      RemoteLlmSettings(
        enabled: enabled ?? this.enabled,
        baseUrl: baseUrl ?? this.baseUrl,
        apiKey: apiKey ?? this.apiKey,
        model: model ?? this.model,
        fallbackLocal: fallbackLocal ?? this.fallbackLocal,
        timeoutS: timeoutS ?? this.timeoutS,
        embedded: embedded ?? this.embedded,
        off: off ?? this.off,
        promptProfile: promptProfile ?? this.promptProfile,
      );

  /// Activa o quita el endpoint en un paso.
  RemoteLlmSettings withStep(AiStep step, bool on) =>
      copyWith(off: on ? ({...off}..remove(step)) : {...off, step});

  Map<String, Object> toJson() => {
        'enabled': enabled,
        'baseUrl': baseUrl,
        'apiKey': apiKey,
        'model': model,
        'fallbackLocal': fallbackLocal,
        'timeoutS': timeoutS,
        'embedded': embedded,
        'off': [for (final s in off) s.name],
        'promptProfile': promptProfile.name,
      };

  factory RemoteLlmSettings.fromJson(Map<String, dynamic> j) => RemoteLlmSettings(
        enabled: j['enabled'] == true,
        baseUrl: (j['baseUrl'] as String?) ?? freeLlmApiDocker,
        apiKey: (j['apiKey'] as String?) ?? '',
        model: ((j['model'] as String?) ?? '').trim().isEmpty ? 'auto' : (j['model'] as String).trim(),
        fallbackLocal: j['fallbackLocal'] != false,
        timeoutS: (j['timeoutS'] as num?)?.toInt() ?? 90,
        embedded: j['embedded'] != false,
        off: {
          for (final n in (j['off'] as List? ?? const []))
            for (final s in AiStep.values)
              if (s.name == n) s
        },
        promptProfile:
            PromptProfile.values.where((p) => p.name == j['promptProfile']).firstOrNull ?? PromptProfile.auto,
      );
}

/// `http://host:3001`, `http://host:3001/`, `…/v1/` -> `http://host:3001/v1`.
String normalizeBaseUrl(String url) {
  var u = url.trim();
  while (u.endsWith('/')) {
    u = u.substring(0, u.length - 1);
  }
  if (u.isEmpty) return u;
  if (!u.contains('://')) u = 'http://$u';
  for (final tail in ['/chat/completions', '/models']) {
    if (u.endsWith(tail)) u = u.substring(0, u.length - tail.length);
  }
  // GitHub Models (https://models.github.ai/inference) no lleva /v1
  if (!RegExp(r'/v\d+[a-z]*$').hasMatch(u) && !u.endsWith('/inference')) u = '$u/v1';
  return u;
}

Map<String, String> remoteHeaders(RemoteLlmSettings s) => {
      'Content-Type': 'application/json',
      'Accept': 'text/event-stream, application/json',
      if (s.apiKey.trim().isNotEmpty) 'Authorization': 'Bearer ${s.apiKey.trim()}',
    };

/// Instrucción extra para un LLM de chat: no se le puede forzar el comienzo
/// de la respuesta como al local, así que se le pide solo el JSON.
String remoteSystem(StructureType type) => '${llmSystem()}\n'
    'Responde SOLO con la ficha en JSON, en una línea, sin explicaciones ni bloques de código. '
    'La tipología ya está decidida: empieza exactamente por {"tipo": "${type.name}", '
    'y no inventes medidas que no estén en la petición.';

/// Instrucción para modelos grandes: el flujo de lectura completo.
String remoteSystemLarge(StructureType type) => '${llmSystemLarge()}\n'
    'La tipología ya está decidida: la ficha empieza exactamente por {"tipo": "${type.name}", '
    'y no inventes medidas que no estén en la petición.';

/// Mensajes de chat (OpenAI) para leer [prompt] con la tipología ya decidida.
/// Con [large], el flujo por pasos y los ejemplos resueltos con su razonamiento.
List<Map<String, String>> remoteMessages(String prompt, StructureType type,
        [List<(String, String)>? examples, bool large = false]) =>
    [
      {'role': 'system', 'content': large ? remoteSystemLarge(type) : remoteSystem(type)},
      if (large)
        for (final (q, think, a) in llmWorkedExamples) ...[
          {'role': 'user', 'content': llmUser(q)},
          {'role': 'assistant', 'content': '<think>$think</think>\n$a'},
        ],
      for (final (q, a) in examples ?? pickExamples(prompt, type)) ...[
        {'role': 'user', 'content': llmUser(q)},
        {'role': 'assistant', 'content': a},
      ],
      {'role': 'user', 'content': llmUser(prompt)},
    ];

/// Quita el razonamiento en línea (`<think>…</think>`) y las vallas ``` de
/// la respuesta; devuelve (ficha, razonamiento).
(String, String) splitRemoteAnswer(String text) {
  var t = text;
  var thought = '';
  final m = RegExp(r'<think>([\s\S]*?)(</think>|$)').firstMatch(t);
  if (m != null) {
    thought = m.group(1)!.trim();
    t = t.replaceRange(m.start, m.end, '');
  }
  t = t.replaceAll(RegExp(r'```(json)?', caseSensitive: false), '').trim();
  final i = t.indexOf('{');
  if (i > 0) t = t.substring(i);
  return (t, thought);
}

/// Error legible del endpoint.
String remoteError(Object e, RemoteLlmSettings s) {
  final base = normalizeBaseUrl(s.baseUrl);
  if (e is SocketException || e is http.ClientException) {
    return 'No se puede conectar con $base. ¿Está FreeLLMAPI en marcha? '
        'Desde el móvil usa la IP del PC (y en Docker, HOST_BIND=0.0.0.0).';
  }
  if (e is TimeoutException) return 'El endpoint no ha respondido a tiempo ($base).';
  return '$e'.replaceFirst('Exception: ', '');
}

String remoteHttpError(int code, String body) {
  var msg = body.trim();
  try {
    final j = jsonDecode(body);
    if (j is Map) {
      final err = j['error'];
      msg = err is Map ? '${err['message'] ?? err}' : '${err ?? j['message'] ?? body}';
    }
  } catch (_) {}
  if (msg.length > 200) msg = '${msg.substring(0, 200)}…';
  return switch (code) {
    401 || 403 => 'Clave no válida o ausente (HTTP $code). Copia la clave unificada de la página Keys de FreeLLMAPI.',
    404 => 'Ruta no encontrada (HTTP 404): revisa que la URL base acabe en /v1. $msg',
    429 => 'Sin cuota en los proveedores ahora mismo (HTTP 429). $msg',
    _ => 'HTTP $code: $msg',
  };
}

/// Modelos que ofrece el endpoint (`GET /models`), con `auto` delante.
Future<List<String>> listRemoteModels(RemoteLlmSettings s, {http.Client? client}) async {
  final c = client ?? http.Client();
  try {
    final r = await c
        .get(Uri.parse('${normalizeBaseUrl(s.baseUrl)}/models'), headers: remoteHeaders(s))
        .timeout(const Duration(seconds: 15));
    if (r.statusCode != 200) throw Exception(remoteHttpError(r.statusCode, r.body));
    final j = jsonDecode(utf8.decode(r.bodyBytes));
    final data = j is Map ? j['data'] : j;
    final ids = <String>[
      for (final m in (data as List? ?? const []))
        if (m is Map && m['id'] is String) m['id'] as String,
    ]..sort();
    return ['auto', for (final id in ids) if (id != 'auto') id];
  } finally {
    if (client == null) c.close();
  }
}

/// Lanza la lectura de la ficha en el endpoint, con streaming SSE (y
/// respuesta JSON normal si el servidor no lo hace). Mismo [LlmJob] que el local.
LlmJob startRemoteLlm(RemoteLlmSettings s, String prompt, StructureType type, void Function(String) onPartial,
    {List<(String, String)>? examples, http.Client? client}) {
  final c = client ?? http.Client();
  final completer = Completer<LlmResult>();
  final sw = Stopwatch()..start();
  // el avatar de la IA piensa mientras dura
  AvatarActivity.instance.track('working', completer.future).ignore();
  StreamSubscription<String>? sub;
  void done() {
    sub?.cancel();
    if (client == null) c.close();
  }

  Future<void> run() async {
    final req = http.Request('POST', Uri.parse('${normalizeBaseUrl(s.baseUrl)}/chat/completions'))
      ..headers.addAll(remoteHeaders(s))
      ..body = jsonEncode({
        'model': s.model.trim().isEmpty ? 'auto' : s.model.trim(),
        'messages': remoteMessages(prompt, type, examples, s.largePrompt),
        if (!rejectsSampling(s.model)) 'temperature': 0.1,
        'max_tokens': s.largePrompt ? 2000 : 600,
        'stream': true,
      });
    final resp = await c.send(req).timeout(Duration(seconds: s.timeoutS));
    if (resp.statusCode != 200) {
      throw Exception(remoteHttpError(resp.statusCode, await resp.stream.bytesToString()));
    }
    final via = resp.headers['x-routed-via'];
    final label = via == null || via.isEmpty ? 'Endpoint' : 'Endpoint · $via';
    final text = StringBuffer(), thought = StringBuffer();
    final isSse = (resp.headers['content-type'] ?? '').contains('event-stream');
    if (!isSse) {
      final body = await resp.stream.bytesToString();
      if (body.trimLeft().startsWith('data:')) {
        // eventos SSE sin la cabecera text/event-stream (algunas pasarelas)
        for (final line in const LineSplitter().convert(body)) {
          if (!line.startsWith('data:')) continue;
          final data = line.substring(5).trim();
          if (data == '[DONE]' || data.isEmpty) continue;
          try {
            final j = jsonDecode(data) as Map<String, dynamic>;
            if (j['error'] != null) throw Exception('${(j['error'] as Map?)?['message'] ?? j['error']}');
            final ch = j['choices'] as List?;
            if (ch == null || ch.isEmpty) continue;
            final d = ((ch.first as Map)['delta'] ?? (ch.first as Map)['message'] ?? const {}) as Map;
            final r = d['reasoning_content'] ?? d['reasoning'];
            if (r is String) thought.write(r);
            final ct = d['content'];
            if (ct is String) text.write(ct);
          } on FormatException {
            // trozo incompleto: se ignora
          }
        }
        onPartial(text.toString());
      } else {
        final Map<String, dynamic> j;
        try {
          j = jsonDecode(body) as Map<String, dynamic>;
        } on FormatException {
          throw Exception('El endpoint no ha devuelto JSON: «${_tail(body)}»');
        }
        final msg = ((j['choices'] as List).first as Map)['message'] as Map;
        text.write(msg['content'] ?? '');
        thought.write(msg['reasoning_content'] ?? msg['reasoning'] ?? '');
      }
    } else {
      final finished = Completer<void>();
      sub = resp.stream.transform(utf8.decoder).transform(const LineSplitter()).timeout(Duration(seconds: s.timeoutS)).listen(
        (line) {
          if (!line.startsWith('data:')) return;
          final data = line.substring(5).trim();
          if (data == '[DONE]') return;
          try {
            final j = jsonDecode(data) as Map<String, dynamic>;
            if (j['error'] != null) throw Exception('${(j['error'] as Map?)?['message'] ?? j['error']}');
            final ch = j['choices'] as List?;
            if (ch == null || ch.isEmpty) return;
            final d = ((ch.first as Map)['delta'] ?? const {}) as Map;
            final r = d['reasoning_content'] ?? d['reasoning'];
            if (r is String && r.isNotEmpty) {
              thought.write(r);
              onPartial('$thinkingLabel${_tail(thought.toString())}');
            }
            final ct = d['content'];
            if (ct is String && ct.isNotEmpty) {
              text.write(ct);
              onPartial(text.toString());
            }
          } on FormatException {
            // trozo incompleto: se ignora
          } catch (e) {
            if (!finished.isCompleted) finished.completeError(e);
          }
        },
        onError: (Object e) {
          if (!finished.isCompleted) finished.completeError(e);
        },
        onDone: () {
          if (!finished.isCompleted) finished.complete();
        },
        cancelOnError: true,
      );
      await finished.future;
    }
    final (ficha, inline) = splitRemoteAnswer(text.toString());
    if (!ficha.contains('{')) throw Exception('El endpoint no ha devuelto una ficha JSON: «${_tail(text.toString())}»');
    final th = [thought.toString().trim(), inline].where((x) => x.isNotEmpty).join('\n');
    if (!completer.isCompleted) completer.complete(LlmResult(ficha, const [], 0, sw.elapsed, label, th));
  }

  run().catchError((Object e) {
    if (!completer.isCompleted) completer.completeError(Exception(remoteError(e, s)));
  }).whenComplete(done);
  return LlmJob(completer.future, () {
    if (!completer.isCompleted) completer.completeError(Exception('Cancelado'));
    done();
  });
}

String _tail(String s) {
  final t = s.replaceAll('\n', ' ').trim();
  return t.length <= 160 ? t : '…${t.substring(t.length - 160)}';
}
