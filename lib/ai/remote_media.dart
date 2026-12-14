// El resto de pasos de la IA por el endpoint (FreeLLMAPI u otro compatible
// con OpenAI): embeddings, imágenes y visión. Dart puro (app y TUI).
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import '../avatar/avatar_activity.dart';

import '../engine/comprehension_aids.dart';
import '../engine/model.dart';
import 'comprehension_core.dart';
import 'local_text.dart' show dot;
import 'remote_llm.dart';

/// Tipo MIME de una imagen por sus primeros bytes (png, jpeg, webp, gif).
String? imageMime(Uint8List b) {
  if (b.length > 8 && b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4e && b[3] == 0x47) return 'image/png';
  if (b.length > 3 && b[0] == 0xff && b[1] == 0xd8) return 'image/jpeg';
  if (b.length > 12 && String.fromCharCodes(b.sublist(0, 4)) == 'RIFF' && String.fromCharCodes(b.sublist(8, 12)) == 'WEBP') {
    return 'image/webp';
  }
  if (b.length > 6 && String.fromCharCodes(b.sublist(0, 3)) == 'GIF') return 'image/gif';
  return null;
}

Float32List _unit(List<dynamic> v) {
  final out = Float32List.fromList([for (final x in v) (x as num).toDouble()]);
  var n = 0.0;
  for (final x in out) {
    n += x * x;
  }
  n = math.sqrt(n);
  if (n > 0) {
    for (var i = 0; i < out.length; i++) {
      out[i] /= n;
    }
  }
  return out;
}

/// Embeddings de [texts] por `/v1/embeddings`, normalizados (como los locales).
Future<List<Float32List>> remoteEmbed(RemoteLlmSettings s, List<String> texts, {http.Client? client}) => AvatarActivity.instance.run('working', celebrate: false, () async {
  final c = client ?? http.Client();
  try {
    final r = await c
        .post(Uri.parse('${normalizeBaseUrl(s.baseUrl)}/embeddings'),
            headers: remoteHeaders(s), body: jsonEncode({'input': texts}))
        .timeout(Duration(seconds: s.timeoutS));
    if (r.statusCode != 200) throw Exception(remoteHttpError(r.statusCode, utf8.decode(r.bodyBytes)));
    final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    final data = [...(j['data'] as List)]
      ..sort((a, b) => (((a as Map)['index'] as num?) ?? 0).compareTo(((b as Map)['index'] as num?) ?? 0));
    if (data.length != texts.length) throw Exception('El endpoint ha devuelto ${data.length} vectores de ${texts.length}.');
    return [for (final d in data) _unit((d as Map)['embedding'] as List)];
  } on Exception catch (e) {
    throw Exception(remoteError(e, s));
  } finally {
    if (client == null) c.close();
  }
});

/// Tipologías por parecido de significado con embeddings del endpoint. El
/// índice de frases de ejemplo se calcula una vez por endpoint.
class RemoteRanker {
  RemoteRanker._();
  static final instance = RemoteRanker._();

  List<(StructureType, Float32List)>? _index;
  String? _key;

  Future<List<(StructureType, double)>> rank(RemoteLlmSettings s, String prompt, {http.Client? client}) async {
    final passages = intentPassages('');
    final key = '${normalizeBaseUrl(s.baseUrl)}|${passages.length}';
    if (_index == null || _key != key) {
      final v = await remoteEmbed(s, [for (final p in passages) p.$2, prompt.trim()], client: client);
      _index = [for (var i = 0; i < passages.length; i++) (passages[i].$1, v[i])];
      _key = key;
      return rankTypes(v.last, _index!);
    }
    final q = (await remoteEmbed(s, [prompt.trim()], client: client)).first;
    return rankTypes(q, _index!);
  }

  /// Ejemplos para la ficha más parecidos a la petición.
  Future<List<(String, String)>> examples(RemoteLlmSettings s, String prompt, StructureType type,
      List<(String, String)> pool, {int k = 3, http.Client? client}) async {
    if (pool.length <= k) return pool;
    final v = await remoteEmbed(s, [prompt.trim(), for (final (q, _) in pool) q], client: client);
    final byText = {for (var i = 0; i < pool.length; i++) pool[i].$1: v[i + 1]};
    return pickExamples(prompt, type, pool: pool, k: k, similarity: (e) => dot(v.first, byText[e]!));
  }
}

/// Genera una imagen por `/v1/images/generations` (PNG/JPEG en bytes).
Future<Uint8List> remoteImage(RemoteLlmSettings s, String prompt,
    {String size = '1024x1024', http.Client? client}) => AvatarActivity.instance.run('making_something', () async {
  final c = client ?? http.Client();
  try {
    final r = await c
        .post(Uri.parse('${normalizeBaseUrl(s.baseUrl)}/images/generations'),
            headers: remoteHeaders(s),
            body: jsonEncode({'prompt': prompt, 'n': 1, 'size': size, 'response_format': 'b64_json'}))
        .timeout(Duration(seconds: math.max(s.timeoutS, 180)));
    return await _imageFrom(c, r);
  } on Exception catch (e) {
    throw Exception(remoteError(e, s));
  } finally {
    if (client == null) c.close();
  }
});

/// Edita [image] (PNG) por `/v1/images/edits` con [mask] (PNG con alfa 0 donde
/// se puede cambiar): para la foto fiel, el fondo es editable y la estructura no.
Future<Uint8List> remoteImageEdit(RemoteLlmSettings s, Uint8List image, Uint8List mask, String prompt,
    {String size = '512x512', http.Client? client}) => AvatarActivity.instance.run('making_something', () async {
  final c = client ?? http.Client();
  try {
    final req = http.MultipartRequest('POST', Uri.parse('${normalizeBaseUrl(s.baseUrl)}/images/edits'))
      ..headers.addAll(Map.of(remoteHeaders(s))..remove('Content-Type')..remove('content-type'))
      ..fields.addAll({'prompt': prompt, 'n': '1', 'size': size, 'response_format': 'b64_json'})
      ..files.add(http.MultipartFile.fromBytes('image', image, filename: 'render.png'))
      ..files.add(http.MultipartFile.fromBytes('mask', mask, filename: 'mask.png'));
    final r = await http.Response.fromStream(
        await c.send(req).timeout(Duration(seconds: math.max(s.timeoutS, 180))));
    return await _imageFrom(c, r);
  } on Exception catch (e) {
    throw Exception(remoteError(e, s));
  } finally {
    if (client == null) c.close();
  }
});

Future<Uint8List> _imageFrom(http.Client c, http.Response r) async {
  if (r.statusCode != 200) throw Exception(remoteHttpError(r.statusCode, utf8.decode(r.bodyBytes)));
  final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
  final first = ((j['data'] as List?) ?? const []).cast<Map>().firstOrNull;
  if (first == null) throw Exception('El endpoint no ha devuelto ninguna imagen.');
  final b64 = first['b64_json'];
  if (b64 is String && b64.isNotEmpty) return base64Decode(b64);
  final url = first['url'];
  if (url is String && url.startsWith('data:')) return base64Decode(url.substring(url.indexOf(',') + 1));
  if (url is String && url.isNotEmpty) {
    final img = await c.get(Uri.parse(url)).timeout(const Duration(seconds: 120));
    if (img.statusCode != 200) throw Exception('No se pudo descargar la imagen (HTTP ${img.statusCode}).');
    return img.bodyBytes;
  }
  throw Exception('El endpoint no ha devuelto ninguna imagen.');
}

/// Pregunta a un modelo con visión sobre una imagen ([image]: PNG, JPEG o WebP).
Future<String> remoteVision(RemoteLlmSettings s, Uint8List image, String instruction,
    {String? system, int maxTokens = 1500, http.Client? client}) => AvatarActivity.instance.run('making_something', () async {
  final mime = imageMime(image) ?? 'image/png';
  final c = client ?? http.Client();
  try {
    final r = await c
        .post(Uri.parse('${normalizeBaseUrl(s.baseUrl)}/chat/completions'),
            headers: remoteHeaders(s),
            body: jsonEncode({
              'model': s.model.trim().isEmpty ? 'auto' : s.model.trim(),
              'messages': [
                if (system != null) {'role': 'system', 'content': system},
                {
                  'role': 'user',
                  'content': [
                    {'type': 'text', 'text': instruction},
                    {
                      'type': 'image_url',
                      'image_url': {'url': 'data:$mime;base64,${base64Encode(image)}'}
                    },
                  ],
                },
              ],
              'temperature': 0.1,
              'max_tokens': maxTokens,
              'stream': false,
            }))
        .timeout(Duration(seconds: math.max(s.timeoutS, 120)));
    if (r.statusCode != 200) throw Exception(remoteHttpError(r.statusCode, utf8.decode(r.bodyBytes)));
    final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    final msg = ((j['choices'] as List).first as Map)['message'] as Map;
    final content = msg['content'];
    final text = content is List
        ? content.map((p) => p is Map ? '${p['text'] ?? ''}' : '$p').join()
        : '${content ?? ''}';
    final clean = text
        .replaceAll(RegExp(r'<think>[\s\S]*?</think>'), '')
        .replaceAll(RegExp(r'```[a-z]*'), '')
        .trim();
    if (clean.isEmpty) throw Exception('El modelo con visión no ha devuelto texto.');
    return clean;
  } on Exception catch (e) {
    throw Exception(remoteError(e, s));
  } finally {
    if (client == null) c.close();
  }
});

/// Instrucción para transcribir planos: una línea de texto por renglón.
const planTranscribe = 'Transcribe todo el texto escrito en este plano o croquis de estructura metálica: '
    'cotas, medidas, títulos, notas y rótulos, exactamente como aparecen (sin traducir ni corregir). '
    'Una línea por renglón, de arriba abajo y de izquierda a derecha. Si en un renglón hay varios '
    'textos separados, sepáralos con dos espacios. Devuelve solo el texto, sin comentarios.';

/// Instrucción para transcribir facturas y tarifas.
const invoiceTranscribe = 'Transcribe esta factura, albarán o tarifa tal cual, renglón a renglón y de arriba '
    'abajo: cada línea de la tabla en una sola línea, con las columnas (referencia, descripción, '
    'cantidad, unidad, precio, descuento, importe) separadas por dos espacios. Conserva los números '
    'exactamente como están escritos (coma decimal incluida). Devuelve solo el texto, sin comentarios.';
