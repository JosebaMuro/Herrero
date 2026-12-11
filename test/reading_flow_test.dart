// Flujo de lectura en 7 pasos: plantillas del LLM (local y endpoint), perfil
// para modelos grandes (Claude Fable u Opus…), dudas y origen de cada dato.
import 'package:flutter_test/flutter_test.dart';
import 'package:herrero/ai/remote_settings.dart';
import 'package:herrero/engine/model.dart';
import 'package:herrero/engine/reading_flow.dart';
import 'package:herrero/engine/understanding.dart';

import 'remote_llm_test.dart' show fakeServer;

void main() {
  test('la ficha trae los siete pasos de la lectura', () {
    final u = understand('Marquesina para 2 coches de 5,5 x 5 m y 2,4 m de alto, panel sándwich, galvanizada');
    for (final s in FlowStep.values) {
      expect(u.flow.of(s), isNotEmpty, reason: s.label);
    }
    expect(u.flow.hasDoubts, isFalse);
    expect(u.flow.of(FlowStep.tipologia).first.text, contains('la nombras'));
    final e = understand('para subir al altillo de 3 m, 1 m de ancho');
    expect(e.type, StructureType.escalera);
    expect(e.flow.of(FlowStep.tipologia).first.text, contains('finalidad'));
  });

  test('contradicción: aviso, pregunta con las dos opciones y paso 4 en conflicto', () {
    final u = understand('marquesina de 5 x 3 m y 3 m de alto, que tenga 2,5 m de alto');
    expect(u.warnings.any((w) => w.contains('dos valores de alto')), isTrue);
    expect(u.questions.first.field, 'height');
    expect([for (final o in u.questions.first.options) o.$2], containsAll([3.0, 2.5]));
    expect(u.flow.of(FlowStep.dudas).any((n) => n.level == FlowLevel.conflict), isTrue);
    // elegir una opción resuelve la duda
    final r = understand('marquesina de 5 x 3 m y 3 m de alto, que tenga 2,5 m de alto', overrides: {'height': 2.5});
    expect(r.spec.height, 2.5);
    expect(r.flow.ambiguities, isEmpty);
  });

  test('el LLM recibe la lectura previa y el flujo por pasos', () {
    const p = 'barandilla de 90 de alto y 6 m de largo';
    expect(llmUser(p), contains('Lectura previa de la app'));
    expect(llmUser(p), contains('0,9 m'));
    expect(llmThinkChat(p, StructureType.barandilla), contains('paso a paso'));
    expect(llmSystemLarge(), contains('7. Verificación'));
    expect(llmUser('marquesina de 5 x 3 m de 2,5 m de alto'), isNot(contains('Lectura previa')));
  });

  test('perfil de prompt: automático según el modelo, guardado en Ajustes', () {
    const s = RemoteLlmSettings(model: 'claude-fable-5-2');
    expect(s.largePrompt, isTrue);
    expect(const RemoteLlmSettings(model: 'auto').largePrompt, isFalse);
    expect(const RemoteLlmSettings(model: 'claude-opus-5-5').largePrompt, isTrue);
    expect(const RemoteLlmSettings(model: 'auto', promptProfile: PromptProfile.large).largePrompt, isTrue);
    expect(const RemoteLlmSettings(model: 'gpt-4.1', promptProfile: PromptProfile.compact).largePrompt, isFalse);
    final back = RemoteLlmSettings.fromJson(s.copyWith(promptProfile: PromptProfile.compact).toJson());
    expect(back.promptProfile, PromptProfile.compact);
    expect(RemoteLlmSettings.fromJson(const {}).promptProfile, PromptProfile.auto);
    expect(rejectsSampling('claude-fable-5-2'), isTrue);
    expect(rejectsSampling('llama-3.3-70b'), isFalse);
  });

  test('mensajes para modelos grandes: flujo y ejemplos resueltos con su razonamiento', () {
    final m = remoteMessages('nave de 20 x 40', StructureType.nave, const [], true);
    expect(m.first['content'], contains('Razona los pasos'));
    expect(m.first['content'], contains('{"tipo": "nave"'));
    expect(m.where((x) => x['role'] == 'assistant' && x['content']!.startsWith('<think>')).length,
        llmWorkedExamples.length);
    for (final (_, _, a) in llmWorkedExamples) {
      expect(parseLlmJson(a), isNotNull);
    }
    final small = remoteMessages('nave de 20 x 40', StructureType.nave, const []);
    expect(small.first['content'], isNot(contains('Razona los pasos')));
  });

  test('endpoint con Claude Fable: sin temperatura y con margen para razonar', () async {
    final (srv, bodies) = await fakeServer('sse');
    addTearDown(srv.close);
    final s = RemoteLlmSettings(
        enabled: true,
        embedded: false,
        baseUrl: 'http://127.0.0.1:${srv.port}',
        apiKey: 'freellmapi-abc',
        model: 'claude-fable-5-2');
    await startRemoteLlm(s, 'marquesina de 5 x 3', StructureType.marquesina, (_) {}).future;
    expect(bodies.single.containsKey('temperature'), isFalse);
    expect(bodies.single['max_tokens'], 2000);
    await startRemoteLlm(s.copyWith(model: 'auto'), 'marquesina de 5 x 3', StructureType.marquesina, (_) {})
        .future;
    expect(bodies.last['temperature'], 0.1);
    expect(bodies.last['max_tokens'], 600);
  });

  test('la ficha del modelo grande: lo «supuesto» no entra y sus dudas se muestran', () {
    const p = 'nave de 20 m de luz y 40 de fondo con panel sándwich';
    final u = understand(p, llm: {
      'tipo': 'nave',
      'cubierta': 'panel sándwich',
      'ubicacion': 'Madrid',
      'dudas': ['¿Qué altura al alero necesita?'],
      'origen': {'cubierta': 'literal', 'ubicacion': 'supuesto'},
    });
    expect(u.sources['city'], isNot(DataSource.ai));
    expect(u.flow.of(FlowStep.preguntas).any((n) => n.text.contains('altura al alero')), isTrue);
  });
}
