// El mismo banco de comprensión (unas 150 descripciones) medido con modelos:
//  · HERRERO_REASON_ES=<carpeta con jinaes_*> (y LD_LIBRARY_PATH con ONNX
//    Runtime): la tipología con los embeddings de jina-embeddings-v2-base-es.
//  · HERRERO_ENDPOINT=<url /v1> (HERRERO_ENDPOINT_KEY, HERRERO_ENDPOINT_MODEL):
//    embeddings y ficha del LLM por el endpoint (FreeLLMAPI u otro OpenAI).
// Escribe el resultado en build/bench/<nombre>.json para el resumen del CI.
// Sin esas variables no hace nada (el banco por reglas va en comprehension_bench_test).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:herrero/ai/comprehension_core.dart';
import 'package:herrero/ai/local_text.dart';
import 'package:herrero/ai/remote_llm.dart';
import 'package:herrero/ai/remote_media.dart';
import 'package:herrero/engine/comprehension_aids.dart';
import 'package:herrero/engine/model.dart';
import 'package:herrero/engine/understanding.dart';

import 'comprehension_bench_test.dart' as bench show cases;
import 'comprehension_bench_test.dart' show Case, score;

/// HERRERO_BENCH_MAX=n mide solo n descripciones repartidas por todo el banco
/// (para endpoints gratuitos con límite de peticiones al día).
final List<Case> cases = () {
  final max = int.tryParse(Platform.environment['HERRERO_BENCH_MAX'] ?? '') ?? 0;
  final all = bench.cases;
  if (max <= 0 || max >= all.length) return all;
  return [for (var i = 0; i < max; i++) all[i * all.length ~/ max]];
}();

Future<void> _report(String name, Future<Understanding> Function(Case c) run, {bool Function(Case c, Understanding u)? embedOk}) async {
  var ok = 0, total = 0, typeOk = 0, embedTypeOk = 0, errors = 0;
  final fails = <String>[];
  final sw = Stopwatch()..start();
  for (final c in cases) {
    Understanding u;
    try {
      u = await run(c);
    } catch (e) {
      errors++;
      fails.add('«${c.prompt}» → error: $e');
      u = understand(c.prompt);
    }
    final (o, t, f) = score(c, u);
    ok += o;
    total += t;
    fails.addAll(f);
    if (u.type == c.type) typeOk++;
    if (embedOk != null && embedOk(c, u)) embedTypeOk++;
  }
  final pct = 100 * ok / total;
  final res = {
    'banco': name,
    'descripciones': cases.length,
    'datos': total,
    'aciertos': ok,
    'porcentaje': double.parse(pct.toStringAsFixed(1)),
    'tipologia': typeOk,
    if (embedOk != null) 'tipologia_solo_embeddings': embedTypeOk,
    'errores': errors,
    'segundos': sw.elapsed.inSeconds,
    'fallos': fails,
  };
  Directory('build/bench').createSync(recursive: true);
  File('build/bench/$name.json').writeAsStringSync(const JsonEncoder.withIndent('  ').convert(res));
  // ignore: avoid_print
  print('[$name] ${cases.length} descripciones: $ok / $total datos (${pct.toStringAsFixed(1)} %), tipología $typeOk'
      '${embedOk == null ? '' : ', solo embeddings $embedTypeOk'}, errores $errors\n${fails.join('\n')}');
  // si el modelo falla, la ficha cae a las reglas: que no pase por un acierto
  expect(errors, lessThan((cases.length / 4).ceil()), reason: 'el modelo ha fallado en $errors descripciones');
  // con modelos no debe entender peor que solo con reglas
  expect(pct, greaterThanOrEqualTo(95));
}

void main() {
  final jina = Platform.environment['HERRERO_REASON_ES'];
  test('banco con jina-es (embeddings en castellano)', () async {
    final engine = ComprehensionEngine(jina!, embed: jinaEsSpec);
    expect(engine.embedReady, isTrue);
    final top = <String, String>{};
    await _report('jina-es', (c) async {
      final r = await engine.rank(c.prompt);
      top[c.prompt] = r.first.$1.name;
      return understand(c.prompt, ranking: r);
    }, embedOk: (c, u) => top[c.prompt] == c.type.name);
  }, skip: jina == null ? 'sin HERRERO_REASON_ES' : false, timeout: const Timeout(Duration(minutes: 20)));

  final url = Platform.environment['HERRERO_ENDPOINT'];
  test('banco con el endpoint (embeddings y ficha del LLM)', () async {
    final s = RemoteLlmSettings(
        enabled: true,
        embedded: false,
        baseUrl: url!,
        apiKey: Platform.environment['HERRERO_ENDPOINT_KEY'] ?? '',
        model: Platform.environment['HERRERO_ENDPOINT_MODEL'] ?? 'auto');
    await _report('endpoint', (c) async {
      List<(StructureType, double)> r = const [];
      try {
        r = await RemoteRanker.instance.rank(s, c.prompt);
      } catch (_) {} // sin /v1/embeddings: solo la ficha del LLM
      final type = understand(c.prompt, ranking: r).type;
      final res = await startRemoteLlm(s, c.prompt, type, (_) {}, examples: pickExamples(c.prompt, type)).future;
      final t = res.text.trimLeft();
      final llm = t.startsWith('{') ? parseLlmJson(t) : parseLlmJson(res.text, llmSeed(type));
      return understand(c.prompt, ranking: r, llm: llm);
    });
  }, skip: url == null ? 'sin HERRERO_ENDPOINT' : false, timeout: const Timeout(Duration(minutes: 60)));
}
