// IA de la TUI y del modo servidor, como la de la app: el endpoint (FreeLLMAPI integrado,
// pasarela de Infinito u otro compatible con OpenAI) si está activado y, si falla o no
// hay, los modelos locales (e5-small y Qwen3) con ONNX Runtime.
import 'dart:async';

import '../ai/comprehension_core.dart';
import '../ai/local_text.dart';
import '../ai/ort_core.dart';
import '../ai/remote_core.dart';
import '../engine/comprehension_aids.dart';
import '../engine/domain_embedding.dart';
import '../engine/model.dart';
import 'headless.dart';

class TuiAi {
  TuiAi(this.local);

  final ComprehensionEngine local;
  RemoteLlmSettings? _remote;

  /// Ajustes del endpoint (se releen tras cambiarlos).
  RemoteLlmSettings get remote => _remote ??= loadRemoteSettings();
  void reload() => _remote = null;

  bool get remoteRank => remote.usableFor(AiStep.understand);
  bool get remoteReason => remote.usableFor(AiStep.reason);
  bool get canRank => remoteRank || local.embedReady;
  bool get canReason => remoteReason || local.reasonReady();

  /// Texto corto del endpoint para la pantalla de IA.
  String get remoteLabel {
    final r = remote;
    if (!r.enabled) return 'desactivado (solo IA local)';
    if (r.embedded) return 'FreeLLMAPI integrado';
    return '${r.baseUrl} · modelo ${r.model.isEmpty ? 'auto' : r.model}';
  }

  /// Tipologías por parecido de significado y de dónde salen.
  Future<(List<(StructureType, double)>, String)> rank(String prompt, {int threads = 4, AiEngine engine = AiEngine.cpu}) async {
    if (remoteRank) {
      try {
        final s = await resolveRemote(remote);
        return (fuseRankings(await RemoteRanker.instance.rank(s, prompt), domainRank(prompt)), 'endpoint de IA');
      } catch (e) {
        if (!remote.fallbackLocal || !local.embedReady) rethrow;
      }
    }
    if (!local.embedReady) return (const <(StructureType, double)>[], '');
    return (await local.rank(prompt, threads: threads, engine: engine), 'e5-small (${engine.label})');
  }

  /// Lanza el razonamiento de la ficha: endpoint primero y, si falla, Qwen3 local.
  Future<LlmJob> read(String prompt, StructureType type, void Function(String) onPartial,
      {int threads = 4, AiEngine engine = AiEngine.auto}) async {
    LlmJob localJob() => local.read(prompt, type, onPartial, threads: threads, engine: engine);
    if (!remoteReason) return localJob();
    final RemoteLlmSettings s;
    try {
      s = await resolveRemote(remote);
    } catch (e) {
      if (remote.fallbackLocal && local.reasonReady()) return localJob();
      rethrow;
    }
    List<(String, String)>? examples;
    if (remoteRank && !local.embedReady) {
      try {
        examples = await RemoteRanker.instance.examples(s, prompt, type, llmExamplePool);
      } catch (_) {}
    }
    examples ??= pickExamples(prompt, type, pool: llmExamplePool);
    final completer = Completer<LlmResult>();
    var cancelled = false;
    LlmJob? current = startRemoteLlm(s, prompt, type, onPartial, examples: examples);
    current.future.then((r) {
      if (!completer.isCompleted) completer.complete(r);
    }, onError: (Object e) {
      if (completer.isCompleted || cancelled) return;
      if (!s.fallbackLocal || !local.reasonReady()) {
        completer.completeError(e);
        return;
      }
      final l = localJob();
      current = l;
      l.future.then((r) {
        if (!completer.isCompleted) completer.complete(r);
      }, onError: (Object e2) {
        if (!completer.isCompleted) completer.completeError(Exception('$e · local: $e2'));
      });
    });
    return LlmJob(completer.future, () {
      cancelled = true;
      current?.cancel();
      if (!completer.isCompleted) completer.completeError(Exception('Cancelado'));
    });
  }
}
