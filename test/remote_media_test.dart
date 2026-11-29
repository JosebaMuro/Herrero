// Endpoint de IA en el resto de pasos: embeddings (comprensión), imagen
// (foto), visión (planos, croquis y facturas) y los ajustes por paso.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:herrero/ai/remote_settings.dart';
import 'package:herrero/ai/remote_steps.dart' show linesToTokens;
import 'package:herrero/engine/invoice_parser.dart';
import 'package:herrero/engine/model.dart';
import 'package:herrero/plans/plan_analyzer.dart';
import 'package:herrero/plans/plan_token.dart';

/// Vector falso por palabras clave: parecido si comparten tipología.
List<double> fakeVec(String t) {
  final l = t.toLowerCase();
  final keys = ['marquesina', 'nave', 'escalera', 'barandilla', 'puerta', 'altillo', 'pasarela', 'coche', 'aparcar', 'peldaño'];
  final v = [for (final k in keys) l.contains(k) ? 1.0 : 0.0];
  if (l.contains('coche') || l.contains('aparcar')) v[0] += 1;
  if (l.contains('peldaño')) v[2] += 1;
  v.add(0.05);
  return v;
}

final png1x1 = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==');

Future<(HttpServer, List<Map<String, dynamic>>)> server({bool urlImage = false, int status = 200}) async {
  final bodies = <Map<String, dynamic>>[];
  final srv = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  srv.listen((req) async {
    final res = req.response;
    if (req.method == 'GET' && req.uri.path == '/img.png') {
      res.headers.contentType = ContentType('image', 'png');
      res.add(png1x1);
      await res.close();
      return;
    }
    final body = jsonDecode(await utf8.decodeStream(req)) as Map<String, dynamic>;
    bodies.add(body);
    res.headers.contentType = ContentType.json;
    if (status != 200) {
      res.statusCode = status;
      res.write(jsonEncode({'error': {'message': 'no quota'}}));
    } else if (req.uri.path == '/v1/embeddings') {
      final input = (body['input'] as List).cast<String>();
      // al revés a propósito: el cliente ordena por index
      res.write(jsonEncode({
        'data': [for (var i = input.length - 1; i >= 0; i--) {'index': i, 'embedding': fakeVec(input[i])}]
      }));
    } else if (req.uri.path == '/v1/images/generations') {
      res.write(jsonEncode({
        'data': [urlImage ? {'url': 'http://127.0.0.1:${srv.port}/img.png'} : {'b64_json': base64Encode(png1x1)}]
      }));
    } else {
      final user = ((body['messages'] as List).last as Map)['content'] as List;
      final instr = (user.first as Map)['text'] as String;
      final text = instr.startsWith('Transcribe esta factura')
          ? 'FACTURA 123\nTubo 40x40x2  12  m  4,50  54,00\nPletina 50x5  6  m  2,10  12,60'
          : instr.startsWith('Transcribe todo')
              ? 'ALZADO\n5000  3000\nH=2500'
              : '<think>hmm</think>A carport with 4 columns.';
      res.write(jsonEncode({'choices': [{'message': {'role': 'assistant', 'content': text}}]}));
    }
    await res.close();
  });
  return (srv, bodies);
}

RemoteLlmSettings settingsFor(HttpServer srv) =>
    RemoteLlmSettings(enabled: true, embedded: false, baseUrl: 'http://127.0.0.1:${srv.port}', apiKey: 'k');

void main() {
  test('ajustes por paso: todos activados de serie, se guardan y se leen', () {
    const s = RemoteLlmSettings(enabled: true, embedded: false, baseUrl: 'http://x');
    for (final step in AiStep.values) {
      expect(s.usableFor(step), isTrue, reason: step.name);
    }
    final off = s.withStep(AiStep.photo, false).withStep(AiStep.plans, false);
    expect(off.usableFor(AiStep.photo), isFalse);
    expect(off.usableFor(AiStep.reason), isTrue);
    final back = RemoteLlmSettings.fromJson(jsonDecode(jsonEncode(off.toJson())) as Map<String, dynamic>);
    expect(back.off, {AiStep.photo, AiStep.plans});
    expect(back.withStep(AiStep.photo, true).off, {AiStep.plans});
    // ajustes viejos (v4.3.0-e) sin la lista: todos los pasos
    expect(RemoteLlmSettings.fromJson({'enabled': true, 'embedded': true}).usableFor(AiStep.sketch), isTrue);
    expect(const RemoteLlmSettings().usableFor(AiStep.reason), isFalse);
  });

  test('embeddings: ordenados por index y normalizados', () async {
    final (srv, bodies) = await server();
    addTearDown(srv.close);
    final v = await remoteEmbed(settingsFor(srv), ['marquesina', 'nave industrial']);
    expect(v, hasLength(2));
    var n = 0.0;
    for (final x in v.first) {
      n += x * x;
    }
    expect(math.sqrt(n), closeTo(1, 1e-5));
    expect(v.first[0], greaterThan(v.first[1]));
    expect(v[1][1], greaterThan(v[1][0]));
    expect(bodies.single['input'], ['marquesina', 'nave industrial']);
  });

  test('comprensión por el endpoint: la tipología más parecida primero', () async {
    final (srv, bodies) = await server();
    addTearDown(srv.close);
    final s = settingsFor(srv);
    final r = await RemoteRanker.instance.rank(s, 'Quiero un sitio para aparcar dos coches');
    expect(r.first.$1, StructureType.marquesina);
    // el índice se calcula una vez: la segunda petición solo manda la consulta
    final r2 = await RemoteRanker.instance.rank(s, 'Escalera de 14 peldaños');
    expect(r2.first.$1, StructureType.escalera);
    expect((bodies.last['input'] as List), hasLength(1));
  });

  test('foto: imagen en base64 o por URL', () async {
    final (srv, bodies) = await server();
    addTearDown(srv.close);
    final img = await remoteImage(settingsFor(srv), 'steel carport, photo');
    expect(imageMime(img), 'image/png');
    expect(bodies.single['prompt'], 'steel carport, photo');
    final (srv2, _) = await server(urlImage: true);
    addTearDown(srv2.close);
    expect(imageMime(await remoteImage(settingsFor(srv2), 'x')), 'image/png');
  });

  test('visión: manda la imagen como data URL y limpia el razonamiento', () async {
    final (srv, bodies) = await server();
    addTearDown(srv.close);
    final t = await remoteVision(settingsFor(srv), Uint8List.fromList(png1x1), 'Describe');
    expect(t, 'A carport with 4 columns.');
    final user = ((bodies.single['messages'] as List).last as Map)['content'] as List;
    expect(((user[1] as Map)['image_url'] as Map)['url'], startsWith('data:image/png;base64,'));
  });

  test('planos por el endpoint: las líneas pasan al mismo análisis que el OCR', () async {
    final (srv, _) = await server();
    addTearDown(srv.close);
    final text = await remoteVision(settingsFor(srv), Uint8List.fromList(png1x1), planTranscribe);
    final toks = linesToTokens(text);
    expect(toks.map((t) => t.text), ['ALZADO', '5000', '3000', 'H=2500']);
    expect(toks[1].cy, toks[2].cy);
    expect(toks[2].x0, greaterThan(toks[1].x1));
    final a = analyzePlan(PlanReading(toks, 'imagen-ocr'));
    expect(a.prompt, isNotEmpty);
  });

  test('facturas por el endpoint: el texto se lee con el mismo analizador', () async {
    final (srv, _) = await server();
    addTearDown(srv.close);
    final text = await remoteVision(settingsFor(srv), Uint8List.fromList(png1x1), invoiceTranscribe);
    final inv = parseInvoiceText(text);
    expect(inv.lines, isNotEmpty);
  });

  test('errores legibles (sin cuota)', () async {
    final (srv, _) = await server(status: 429);
    addTearDown(srv.close);
    expect(
        () => remoteEmbed(settingsFor(srv), ['x']),
        throwsA(predicate((e) => '$e'.contains('429'))));
    expect(
        () => remoteImage(settingsFor(srv), 'x'),
        throwsA(predicate((e) => '$e'.contains('Sin cuota'))));
  });
}
