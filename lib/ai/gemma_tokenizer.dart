// Tokenizador BPE de SentencePiece (Gemma) leído de tokenizer.json, en Dart puro.
//
// Reproduce lo que hace `tokenizers` de Hugging Face con el tokenizador de Gemma:
// normalizador (Replace ' ' -> '▁', Prepend), pre-tokenizador nulo o Metaspace,
// tokens añadidos que no se parten, BPE por rango de fusión (la de menor rango y, a
// igualdad, la de más a la izquierda) y bytes de respaldo <0xNN> para lo que no está
// en el vocabulario. Se comprueba con los vectores de manifest.json (test/sana_test.dart).
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

class GemmaTokenizer {
  final Map<String, int> vocab;
  final Map<String, int> _ranks;
  final bool byteFallback;
  final int? unkId;
  final int? bosId;
  final List<(String, String)> _replace;
  final String _prepend;
  final bool _metaspace;
  final bool _metaspaceSplit;
  final String _metaspacePrepend; // 'always' | 'first' | 'never'
  final List<String> _added; // por longitud descendente
  final Map<String, int> _addedIds;
  final List<int> _byteIds;

  GemmaTokenizer._(this.vocab, this._ranks, this.byteFallback, this.unkId, this.bosId, this._replace, this._prepend,
      this._metaspace, this._metaspaceSplit, this._metaspacePrepend, this._added, this._addedIds, this._byteIds);

  static Future<GemmaTokenizer> fromFile(String path) async =>
      fromJson(json.decode(await File(path).readAsString()) as Map<String, dynamic>);

  static GemmaTokenizer fromJson(Map<String, dynamic> j) {
    final model = j['model'] as Map<String, dynamic>;
    final vocab = <String, int>{
      for (final e in (model['vocab'] as Map<String, dynamic>).entries) e.key: (e.value as num).toInt()
    };
    final ranks = <String, int>{};
    final merges = model['merges'] as List;
    for (var i = 0; i < merges.length; i++) {
      final m = merges[i];
      final String a, b;
      if (m is String) {
        final k = m.indexOf(' ', 1);
        a = m.substring(0, k);
        b = m.substring(k + 1);
      } else {
        a = (m as List)[0] as String;
        b = m[1] as String;
      }
      ranks.putIfAbsent('$a\u0000$b', () => i);
    }
    final replace = <(String, String)>[];
    var prepend = '';
    void norm(Map<String, dynamic>? n) {
      if (n == null) return;
      switch (n['type']) {
        case 'Sequence':
          for (final x in n['normalizers'] as List) {
            norm(x as Map<String, dynamic>);
          }
        case 'Replace':
          final p = (n['pattern'] as Map)['String'];
          if (p is String) replace.add((p, n['content'] as String));
        case 'Prepend':
          prepend = n['prepend'] as String;
      }
    }

    norm(j['normalizer'] as Map<String, dynamic>?);
    var meta = false, metaSplit = false;
    var metaPrepend = 'never';
    void pre(Map<String, dynamic>? p) {
      if (p == null) return;
      if (p['type'] == 'Sequence') {
        for (final x in p['pretokenizers'] as List) {
          pre(x as Map<String, dynamic>);
        }
      } else if (p['type'] == 'Metaspace') {
        meta = true;
        metaSplit = p['split'] as bool? ?? true;
        metaPrepend = p['prepend_scheme'] as String? ?? ((p['add_prefix_space'] as bool? ?? true) ? 'always' : 'never');
      }
    }

    pre(j['pre_tokenizer'] as Map<String, dynamic>?);
    final addedIds = <String, int>{};
    for (final a in (j['added_tokens'] as List? ?? const [])) {
      final m = a as Map<String, dynamic>;
      addedIds[m['content'] as String] = (m['id'] as num).toInt();
    }
    final added = addedIds.keys.where((k) => k.isNotEmpty).toList()..sort((a, b) => b.length.compareTo(a.length));
    final byteIds = List<int>.generate(256, (b) {
      final k = '<0x${b.toRadixString(16).toUpperCase().padLeft(2, '0')}>';
      return vocab[k] ?? -1;
    });
    final unk = model['unk_token'] as String?;
    return GemmaTokenizer._(
      vocab,
      ranks,
      model['byte_fallback'] as bool? ?? false,
      unk == null ? null : vocab[unk],
      addedIds['<bos>'] ?? vocab['<bos>'],
      replace,
      prepend,
      meta,
      metaSplit,
      metaPrepend,
      added,
      addedIds,
      byteIds,
    );
  }

  /// Ids de [text]; con [addBos] empieza por `<bos>` (como add_special_tokens=True).
  List<int> encode(String text, {bool addBos = true}) {
    final out = <int>[];
    if (addBos && bosId != null) out.add(bosId!);
    var first = true;
    for (final (piece, isAdded) in _splitAdded(text)) {
      if (isAdded) {
        out.add(_addedIds[piece]!);
        continue;
      }
      var s = piece;
      for (final (a, b) in _replace) {
        s = s.replaceAll(a, b);
      }
      if (_prepend.isNotEmpty && s.isNotEmpty) s = '$_prepend$s';
      if (_metaspace) {
        s = s.replaceAll(' ', '▁');
        if ((_metaspacePrepend == 'always' || (_metaspacePrepend == 'first' && first)) && !s.startsWith('▁')) {
          s = '▁$s';
        }
      }
      first = false;
      if (s.isEmpty) continue;
      for (final w in _metaspace && _metaspaceSplit ? _splitMeta(s) : [s]) {
        _bpe(w, out);
      }
    }
    return out;
  }

  /// Parte el texto en tokens añadidos (enteros) y el resto.
  List<(String, bool)> _splitAdded(String text) {
    if (_added.isEmpty) return [(text, false)];
    final out = <(String, bool)>[];
    var start = 0, i = 0;
    while (i < text.length) {
      String? hit;
      final c = text.codeUnitAt(i);
      for (final a in _added) {
        if (a.codeUnitAt(0) == c && text.startsWith(a, i)) {
          hit = a;
          break;
        }
      }
      if (hit != null) {
        if (i > start) out.add((text.substring(start, i), false));
        out.add((hit, true));
        i += hit.length;
        start = i;
      } else {
        i++;
      }
    }
    if (start < text.length) out.add((text.substring(start), false));
    return out;
  }

  static List<String> _splitMeta(String s) {
    final out = <String>[];
    var b = 0;
    for (var i = 1; i < s.length; i++) {
      if (s[i] == '▁') {
        out.add(s.substring(b, i));
        b = i;
      }
    }
    out.add(s.substring(b));
    return out;
  }

  void _bpe(String word, List<int> out) {
    // símbolos iniciales: un carácter (punto de código) cada uno
    final sym = <String>[for (final r in word.runes) String.fromCharCode(r)];
    if (sym.isEmpty) return;
    final whole = vocab[word];
    if (whole != null && sym.length == 1) {
      out.add(whole);
      return;
    }
    const none = 1 << 62;
    int rank(int i) => _ranks['${sym[i]}\u0000${sym[i + 1]}'] ?? none;
    final r = <int>[for (var i = 0; i + 1 < sym.length; i++) rank(i)];
    while (r.isNotEmpty) {
      var best = none, at = -1;
      for (var i = 0; i < r.length; i++) {
        if (r[i] < best) {
          best = r[i];
          at = i;
        }
      }
      if (at < 0) break;
      sym[at] = sym[at] + sym[at + 1];
      sym.removeAt(at + 1);
      r.removeAt(at);
      if (at < r.length) r[at] = rank(at);
      if (at > 0) r[at - 1] = rank(at - 1);
    }
    for (final s in sym) {
      final id = vocab[s];
      if (id != null) {
        out.add(id);
      } else if (byteFallback) {
        for (final b in utf8.encode(s)) {
          final bid = _byteIds[b];
          out.add(bid >= 0 ? bid : (unkId ?? 0));
        }
      } else if (unkId != null) {
        out.add(unkId!);
      }
    }
  }

  Int64List encodeInt64(String text) => Int64List.fromList(encode(text));
}
