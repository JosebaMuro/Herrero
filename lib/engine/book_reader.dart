// «Leer libro»: saca el texto escrito de un documento en casi cualquier formato
// (txt, md, csv, html, rtf, doc, docx, odt, xls, xlsx, ods, pptx, odp, epub,
// fb2, pdf…) sin dependencias nativas, para que la app lo entienda y aprenda.
// Dart puro (app y TUI).
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../plans/pdf_text.dart';
import 'invoice_parser.dart' show tokensToText;

/// Texto sacado de un documento.
class ExtractedDoc {
  final String title;
  final String format;
  final String text;
  final List<String> warnings;
  const ExtractedDoc(this.title, this.format, this.text, {this.warnings = const []});

  int get words => RegExp(r'[A-Za-zÁÉÍÓÚÜÑáéíóúüñ]{2,}').allMatches(text).length;
}

/// Extensiones que sabe leer «Leer libro».
const bookExtensions = <String>[
  'txt', 'text', 'md', 'markdown', 'csv', 'tsv', 'log', 'json', 'xml', 'html', 'htm', 'xhtml', 'rtf',
  'doc', 'docx', 'docm', 'dotx', 'odt', 'ott', 'xls', 'xlsx', 'xlsm', 'ods', 'pptx', 'odp', 'epub', 'fb2', 'pdf',
];

String _ext(String name) {
  final i = name.lastIndexOf('.');
  return i < 0 ? '' : name.substring(i + 1).toLowerCase();
}

String _base(String name) {
  final n = name.split(RegExp(r'[/\\]')).last;
  final i = n.lastIndexOf('.');
  return i <= 0 ? n : n.substring(0, i);
}

/// Saca el texto de [bytes] según la extensión de [name] (o por la firma del
/// fichero si la extensión no ayuda).
ExtractedDoc extractText(List<int> bytes, String name) {
  final b = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
  var ext = _ext(name);
  final warnings = <String>[];
  // la firma manda si la extensión engaña
  if (b.length > 4 && b[0] == 0x25 && b[1] == 0x50 && b[2] == 0x44 && b[3] == 0x46) ext = 'pdf';
  final isZip = b.length > 4 && b[0] == 0x50 && b[1] == 0x4b && b[2] == 0x03 && b[3] == 0x04;
  final isOle = b.length > 8 && b[0] == 0xd0 && b[1] == 0xcf && b[2] == 0x11 && b[3] == 0xe0;
  String text;
  var format = ext;
  try {
    if (ext == 'pdf') {
      // el lector de planos coloca cada trozo en su página y su línea; si saca
      // poco (fuentes raras), el lector de flujos sin posiciones
      var byPos = '';
      try {
        final r = PdfTextReader.read(b, maxPages: 5000);
        byPos = tokensToText(r.tokens);
      } catch (_) {}
      final w = <String>[];
      final byStream = byPos.length < 400 ? pdfText(b, w) : '';
      text = byStream.length > byPos.length * 1.3 ? byStream : byPos;
      if (text == byStream) warnings.addAll(w);
      if (RegExp(r'[A-Za-zÁÉÍÓÚáéíóúñÑ]').allMatches(text).length < 80 && !warnings.any((x) => x.contains('escaneado'))) {
        warnings.add('El PDF apenas tiene texto: parece escaneado. Para leer un escaneo usa «Importar plano» (OCR) '
            'o un PDF con texto.');
      }
    } else if (isZip) {
      final a = ZipDecoder().decodeBytes(b);
      if (a.find('META-INF/container.xml') != null || ext == 'epub') {
        text = _epub(a);
        format = 'epub';
      } else if (a.find('word/document.xml') != null) {
        text = _docx(a);
        format = 'docx';
      } else if (a.find('xl/workbook.xml') != null) {
        text = _xlsx(a);
        format = 'xlsx';
      } else if (a.find('ppt/presentation.xml') != null) {
        text = _pptx(a);
        format = 'pptx';
      } else if (a.find('content.xml') != null) {
        text = _odf(a);
        format = ext.isEmpty ? 'odf' : ext;
      } else {
        // zip con documentos dentro: se leen todos los que se sepa
        final parts = <String>[];
        for (final f in a.files.where((f) => f.isFile && bookExtensions.contains(_ext(f.name)))) {
          parts.add(extractText(f.content, f.name).text);
        }
        text = parts.join('\n\n');
        format = 'zip';
      }
    } else if (isOle) {
      text = ext == 'xls' ? _oleStrings(b, minRun: 3) : _oleStrings(b);
      warnings.add('Formato antiguo de Office (${ext.isEmpty ? 'OLE' : ext}): se saca el texto sin formato; '
          'si sale mal, guárdalo como ${ext == 'xls' ? 'xlsx' : 'docx'} o PDF.');
    } else {
      final raw = decodeText(b);
      text = switch (ext) {
        'html' || 'htm' || 'xhtml' => htmlToText(raw),
        'xml' || 'fb2' => htmlToText(raw),
        'rtf' => rtfToText(raw),
        'json' => _jsonText(raw),
        _ => raw.trimLeft().startsWith('{\\rtf')
            ? rtfToText(raw)
            : RegExp(r'^\s*<(?:!doctype html|html)', caseSensitive: false).hasMatch(raw)
                ? htmlToText(raw)
                : raw,
      };
    }
  } catch (e) {
    text = '';
    warnings.add('No se ha podido leer el documento ($e).');
  }
  return ExtractedDoc(_base(name), format.isEmpty ? 'texto' : format, cleanText(text), warnings: warnings);
}

/// Texto plano: UTF-8 (con o sin BOM), UTF-16 con BOM o Latin-1/Windows-1252.
String decodeText(List<int> b) {
  if (b.length >= 2 && b[0] == 0xff && b[1] == 0xfe) return _utf16(b.sublist(2), little: true);
  if (b.length >= 2 && b[0] == 0xfe && b[1] == 0xff) return _utf16(b.sublist(2), little: false);
  final start = b.length >= 3 && b[0] == 0xef && b[1] == 0xbb && b[2] == 0xbf ? 3 : 0;
  try {
    return utf8.decode(b.sublist(start));
  } on FormatException {
    return latin1.decode(b, allowInvalid: true);
  }
}

String _utf16(List<int> b, {required bool little}) {
  final units = <int>[
    for (var i = 0; i + 1 < b.length; i += 2) little ? b[i] | (b[i + 1] << 8) : (b[i] << 8) | b[i + 1],
  ];
  return String.fromCharCodes(units);
}

const _entities = {
  'amp': '&', 'lt': '<', 'gt': '>', 'quot': '"', 'apos': "'", 'nbsp': ' ', 'aacute': 'á', 'eacute': 'é',
  'iacute': 'í', 'oacute': 'ó', 'uacute': 'ú', 'Aacute': 'Á', 'Eacute': 'É', 'Iacute': 'Í', 'Oacute': 'Ó',
  'Uacute': 'Ú', 'ntilde': 'ñ', 'Ntilde': 'Ñ', 'uuml': 'ü', 'Uuml': 'Ü', 'ordm': 'º', 'ordf': 'ª', 'deg': '°',
  'middot': '·', 'laquo': '«', 'raquo': '»', 'iquest': '¿', 'iexcl': '¡', 'sup2': '²', 'sup3': '³', 'euro': '€',
  'times': '×', 'mdash': '—', 'ndash': '–', 'hellip': '…', 'bull': '•', 'ccedil': 'ç',
};

/// Quita etiquetas de HTML/XML dejando saltos de línea en los bloques.
String htmlToText(String s) {
  var t = s.replaceAll(RegExp(r'<(script|style|head)[^>]*>[\s\S]*?</\1>', caseSensitive: false), ' ');
  t = t.replaceAll(RegExp(r'<!--[\s\S]*?-->'), ' ');
  t = t.replaceAll(
      RegExp(r'<\s*(br|/p|/div|/h[1-6]|/li|/tr|/title|/section|/table|p|li|h[1-6]|tr)\b[^>]*>', caseSensitive: false),
      '\n');
  t = t.replaceAll(RegExp(r'<\s*/?(td|th)\b[^>]*>', caseSensitive: false), ' \t ');
  t = t.replaceAll(RegExp(r'<[^>]+>'), '');
  return decodeEntities(t);
}

String decodeEntities(String t) => t.replaceAllMapped(RegExp(r'&(#x[0-9a-fA-F]+|#\d+|[a-zA-Z]+);'), (m) {
      final e = m[1]!;
      if (e.startsWith('#x')) return String.fromCharCode(int.parse(e.substring(2), radix: 16));
      if (e.startsWith('#')) return String.fromCharCode(int.parse(e.substring(1)));
      return _entities[e] ?? m[0]!;
    });

/// RTF a texto: quita grupos de control, respeta \par y \'xx (Windows-1252).
String rtfToText(String s) {
  var t = s.replaceAll(RegExp(r'\{\\\*[^{}]*(?:\{[^{}]*\}[^{}]*)*\}'), '');
  t = t.replaceAll(RegExp(r'\{\\(?:fonttbl|colortbl|stylesheet|info|pict)[\s\S]*?\}\s*\}'), '');
  t = t.replaceAllMapped(RegExp(r"\\'([0-9a-fA-F]{2})"), (m) => latin1.decode([int.parse(m[1]!, radix: 16)]));
  t = t.replaceAllMapped(RegExp(r'\\u(-?\d+)\??'), (m) {
    var c = int.parse(m[1]!);
    if (c < 0) c += 65536;
    return String.fromCharCode(c);
  });
  t = t.replaceAll(RegExp(r'\\(?:par|line|row)\b ?'), '\n').replaceAll(RegExp(r'\\(?:tab|cell)\b ?'), '\t');
  t = t.replaceAll(RegExp(r'\\[a-zA-Z]+-?\d* ?'), '').replaceAll(RegExp(r'\\([{}\\])'), r'$1');
  return t.replaceAll(RegExp(r'[{}]'), '');
}

String _jsonText(String raw) {
  final out = <String>[];
  void walk(Object? v) {
    if (v is String) out.add(v);
    if (v is List) v.forEach(walk);
    if (v is Map) v.values.forEach(walk);
  }

  try {
    walk(jsonDecode(raw));
    return out.join('\n');
  } catch (_) {
    return raw;
  }
}

String _xmlOf(Archive a, String name) {
  final f = a.find(name);
  return f == null ? '' : utf8.decode(f.content, allowMalformed: true);
}

/// Texto de los párrafos de Word (w:p, w:t, tabuladores y saltos).
String _wordXml(String x) {
  var t = x.replaceAll(RegExp(r'<w:tab/>'), '\t').replaceAll(RegExp(r'<w:br[^>]*/>'), '\n');
  t = t.replaceAll(RegExp(r'</w:p>'), '\n').replaceAll(RegExp(r'</w:tc>'), ' \t ');
  t = t.replaceAll(RegExp(r'<w:delText[^>]*>[\s\S]*?</w:delText>'), '');
  return htmlToText(t.replaceAll(RegExp(r'<[^>]+>'), ''));
}

String _docx(Archive a) {
  final parts = [
    _xmlOf(a, 'word/document.xml'),
    _xmlOf(a, 'word/footnotes.xml'),
    _xmlOf(a, 'word/endnotes.xml'),
  ];
  return parts.where((p) => p.isNotEmpty).map(_wordXml).join('\n');
}

String _xlsx(Archive a) {
  final shared = <String>[
    for (final m in RegExp(r'<si>([\s\S]*?)</si>').allMatches(_xmlOf(a, 'xl/sharedStrings.xml')))
      htmlToText(m[1]!.replaceAll(RegExp(r'<rPh[\s\S]*?</rPh>'), '')).trim(),
  ];
  final sheets = a.files.where((f) => RegExp(r'^xl/worksheets/sheet\d+\.xml$').hasMatch(f.name)).toList()
    ..sort((x, y) => x.name.compareTo(y.name));
  final out = StringBuffer();
  for (final s in sheets) {
    final x = utf8.decode(s.content, allowMalformed: true);
    for (final row in RegExp(r'<row[^>]*>([\s\S]*?)</row>').allMatches(x)) {
      final cells = <String>[];
      for (final c in RegExp(r'<c([^>]*)>([\s\S]*?)</c>').allMatches(row[1]!)) {
        final attrs = c[1]!, body = c[2]!;
        final v = RegExp(r'<v>([\s\S]*?)</v>').firstMatch(body)?[1];
        final inline = RegExp(r'<is>([\s\S]*?)</is>').firstMatch(body)?[1];
        if (attrs.contains('t="s"') && v != null) {
          final i = int.tryParse(v);
          if (i != null && i < shared.length) cells.add(shared[i]);
        } else if (inline != null) {
          cells.add(htmlToText(inline).trim());
        } else if (v != null) {
          cells.add(decodeEntities(v));
        }
      }
      if (cells.any((c) => c.isNotEmpty)) out.writeln(cells.join('\t'));
    }
    out.writeln();
  }
  return out.toString();
}

String _pptx(Archive a) {
  final slides = a.files.where((f) => RegExp(r'^ppt/slides/slide\d+\.xml$').hasMatch(f.name)).toList()
    ..sort((x, y) => int.parse(RegExp(r'\d+').firstMatch(x.name.split('/').last)![0]!)
        .compareTo(int.parse(RegExp(r'\d+').firstMatch(y.name.split('/').last)![0]!)));
  return [
    for (final s in slides)
      htmlToText(utf8.decode(s.content, allowMalformed: true).replaceAll('</a:p>', '\n').replaceAll(RegExp(r'<[^>]+>'), ''))
  ].join('\n\n');
}

String _odf(Archive a) {
  var x = _xmlOf(a, 'content.xml');
  x = x.replaceAll(RegExp(r'<text:tab/>'), '\t').replaceAll(RegExp(r'<text:line-break/>'), '\n');
  x = x.replaceAllMapped(RegExp(r'<text:s(?: text:c="(\d+)")?/>'), (m) => ' ' * int.parse(m[1] ?? '1'));
  x = x.replaceAll(RegExp(r'</text:(?:p|h)>'), '\n').replaceAll(RegExp(r'</table:table-cell>'), '\t');
  return htmlToText(x.replaceAll(RegExp(r'<[^>]+>'), ''));
}

String _epub(Archive a) {
  final container = _xmlOf(a, 'META-INF/container.xml');
  final opfPath = RegExp(r'full-path="([^"]+)"').firstMatch(container)?[1];
  final order = <String>[];
  if (opfPath != null) {
    final opf = _xmlOf(a, opfPath);
    final dir = opfPath.contains('/') ? opfPath.substring(0, opfPath.lastIndexOf('/') + 1) : '';
    final items = <String, String>{
      for (final m in RegExp(r'<item\b[^>]*>').allMatches(opf))
        if (RegExp(r'id="([^"]+)"').firstMatch(m[0]!) case final id?)
          if (RegExp(r'href="([^"]+)"').firstMatch(m[0]!) case final href?) id[1]!: '$dir${Uri.decodeFull(href[1]!)}',
    };
    for (final m in RegExp(r'<itemref\b[^>]*idref="([^"]+)"').allMatches(opf)) {
      final h = items[m[1]!];
      if (h != null) order.add(h);
    }
  }
  if (order.isEmpty) {
    order.addAll(a.files.where((f) => RegExp(r'\.x?html?$').hasMatch(f.name)).map((f) => f.name).toList()..sort());
  }
  return [for (final p in order) htmlToText(_xmlOf(a, p))].join('\n\n');
}

/// Word 97–2003 y Excel 97–2003 (ficheros OLE): tiradas de texto en UTF-16LE
/// y en 8 bits, sin la maquetación. Suficiente para leer y aprender.
String _oleStrings(Uint8List b, {int minRun = 4}) {
  final out = <String>[];
  // UTF-16LE (Word y Excel guardan así el texto con tildes)
  final buf = StringBuffer();
  void flush(StringBuffer s) {
    final t = s.toString().trim();
    if (t.length >= minRun && RegExp(r'[A-Za-zÁÉÍÓÚáéíóúñÑ]{2}').hasMatch(t)) out.add(t);
    s.clear();
  }

  bool printable(int c) =>
      c == 9 || c == 10 || c == 13 || (c >= 0x20 && c < 0x7f) || (c >= 0xa0 && c <= 0x17f) || c == 0x2019 || c == 0x201c || c == 0x201d;
  for (var i = 0; i + 1 < b.length; i += 2) {
    final c = b[i] | (b[i + 1] << 8);
    if (printable(c)) {
      buf.writeCharCode(c == 13 ? 10 : c);
    } else {
      flush(buf);
    }
  }
  flush(buf);
  final utf16 = out.join('\n');
  // texto en 8 bits (Word guarda así el texto sin caracteres especiales)
  final out8 = <String>[];
  final b8 = StringBuffer();
  for (final c in b) {
    if (c == 13 || c == 10 || c == 9 || (c >= 0x20 && c < 0x7f) || (c >= 0xc0 && c <= 0xff)) {
      b8.writeCharCode(c == 13 ? 10 : c);
    } else {
      final t = b8.toString().trim();
      if (t.length >= 12 && RegExp(r'[a-z]{3,} [a-z]{2,}').hasMatch(t)) out8.add(t);
      b8.clear();
    }
  }
  final eight = out8.join('\n');
  return eight.length > utf16.length * 1.5 ? eight : (utf16.isEmpty ? eight : utf16);
}

// ---------------------------------------------------------------------------
// PDF
// ---------------------------------------------------------------------------

/// Texto de un PDF: flujos de contenido (Flate o sin comprimir), cadenas de
/// Tj/TJ/'/" con sus saltos de línea y los mapas ToUnicode de las fuentes.
String pdfText(Uint8List b, [List<String>? warnings]) {
  final src = latin1.decode(b);
  final streams = <(String, Uint8List)>[];
  final re = RegExp(r'<<((?:[^<>]|<<(?:[^<>]|<<[^<>]*>>)*>>|<[0-9A-Fa-f\s]*>)*)>>\s*stream\r?\n');
  for (final m in re.allMatches(src)) {
    final dict = m[1]!;
    final start = m.end;
    var end = src.indexOf('endstream', start);
    if (end < 0) continue;
    final lenM = RegExp(r'/Length\s+(\d+)(?!\s+\d+\s+R)').firstMatch(dict);
    if (lenM != null) {
      final l = int.parse(lenM[1]!);
      if (start + l <= b.length) end = start + l;
    }
    var data = Uint8List.sublistView(b, start, end);
    if (dict.contains('/Subtype /Image') || dict.contains('/Subtype/Image')) continue;
    if (dict.contains('FlateDecode')) {
      try {
        data = const ZLibDecoder().decodeBytes(data);
      } catch (_) {
        try {
          data = const ZLibDecoder().decodeBytes(data, raw: true);
        } catch (_) {
          continue;
        }
      }
    } else if (RegExp(r'/Filter\s*/?(?:DCT|JPX|CCITT|JBIG2|LZW|ASCII85)').hasMatch(dict)) {
      continue;
    }
    streams.add((dict, data));
  }
  // objetos dentro de flujos de objetos (PDF 1.5+): se buscan también sus CMaps
  final cmap = <int, String>{};
  var twoByte = false;
  for (final (_, d) in streams) {
    final s = latin1.decode(d);
    if (!s.contains('beginbfchar') && !s.contains('beginbfrange')) continue;
    if (RegExp(r'<[0-9A-Fa-f]{4}>\s*<[0-9A-Fa-f]{4}>\s*endcodespacerange').hasMatch(s)) twoByte = true;
    for (final blk in RegExp(r'beginbfchar([\s\S]*?)endbfchar').allMatches(s)) {
      for (final m in RegExp(r'<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>').allMatches(blk[1]!)) {
        cmap[int.parse(m[1]!, radix: 16)] = _hexUnicode(m[2]!);
      }
    }
    for (final blk in RegExp(r'beginbfrange([\s\S]*?)endbfrange').allMatches(s)) {
      for (final m in RegExp(r'<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>\s*(<[0-9A-Fa-f]+>|\[[^\]]*\])').allMatches(blk[1]!)) {
        final lo = int.parse(m[1]!, radix: 16), hi = int.parse(m[2]!, radix: 16);
        if (hi - lo > 5000) continue;
        if (m[3]!.startsWith('[')) {
          final list = RegExp(r'<([0-9A-Fa-f]+)>').allMatches(m[3]!).map((x) => x[1]!).toList();
          for (var i = 0; i <= hi - lo && i < list.length; i++) {
            cmap[lo + i] = _hexUnicode(list[i]);
          }
        } else {
          final base = int.parse(m[3]!.substring(1, m[3]!.length - 1), radix: 16);
          for (var i = 0; i <= hi - lo; i++) {
            cmap[lo + i] = String.fromCharCode(base + i);
          }
        }
      }
    }
  }
  final out = StringBuffer();
  var pages = 0;
  for (final (dict, d) in streams) {
    if (dict.contains('/Type /XRef') || dict.contains('/Type/XRef') || dict.contains('/Type /ObjStm')) continue;
    final s = latin1.decode(d);
    if (!s.contains('BT')) continue;
    pages++;
    out.write(_pdfContent(s, cmap, twoByte));
    out.write('\n\n');
  }
  final text = out.toString();
  final letters = RegExp(r'[A-Za-zÁÉÍÓÚáéíóúñÑ]').allMatches(text).length;
  if (warnings != null && (pages == 0 || letters < 80 * math.max(1, pages ~/ 4))) {
    warnings.add('El PDF apenas tiene texto: parece escaneado. Para leer un escaneo usa «Importar plano» (OCR) '
        'o un PDF con texto.');
  }
  return text;
}

String _hexUnicode(String h) {
  final units = <int>[
    for (var i = 0; i + 3 < h.length + 1 && i + 4 <= h.length; i += 4) int.parse(h.substring(i, i + 4), radix: 16),
  ];
  if (units.isEmpty && h.isNotEmpty) units.add(int.parse(h, radix: 16));
  return String.fromCharCodes(units);
}

/// Operadores de texto de un flujo de contenido.
String _pdfContent(String s, Map<int, String> cmap, bool twoByte) {
  final out = StringBuffer();
  double? lastY;
  var i = 0;
  final n = s.length;
  final operands = <Object>[];

  String decodeLiteral(String lit) {
    if (cmap.isEmpty) return _pdfDocEncoding(lit);
    final codes = lit.codeUnits;
    final sb = StringBuffer();
    if (twoByte && codes.length % 2 == 0) {
      for (var k = 0; k + 1 < codes.length; k += 2) {
        final c = (codes[k] << 8) | codes[k + 1];
        sb.write(cmap[c] ?? '');
      }
    } else {
      for (final c in codes) {
        sb.write(cmap[c] ?? String.fromCharCode(c));
      }
    }
    return sb.toString();
  }

  void show(List<Object> ops) {
    for (final o in ops) {
      if (o is String) out.write(decodeLiteral(o));
      if (o is double && o < -180) out.write(' ');
    }
  }

  while (i < n) {
    final c = s[i];
    if (c == '(') {
      final sb = StringBuffer();
      var depth = 1;
      i++;
      while (i < n && depth > 0) {
        final ch = s[i];
        if (ch == '\\' && i + 1 < n) {
          final nx = s[i + 1];
          const esc = {'n': '\n', 'r': '\r', 't': '\t', 'b': '\b', 'f': '\f', '(': '(', ')': ')', '\\': '\\'};
          if (esc.containsKey(nx)) {
            sb.write(esc[nx]);
            i += 2;
            continue;
          }
          final oct = RegExp(r'[0-7]{1,3}').matchAsPrefix(s, i + 1);
          if (oct != null) {
            sb.writeCharCode(int.parse(oct[0]!, radix: 8));
            i += 1 + oct[0]!.length;
            continue;
          }
          i += 2;
          continue;
        }
        if (ch == '(') depth++;
        if (ch == ')') depth--;
        if (depth > 0) sb.write(ch);
        i++;
      }
      operands.add(sb.toString());
      continue;
    }
    if (c == '<' && i + 1 < n && s[i + 1] != '<') {
      final end = s.indexOf('>', i);
      if (end < 0) break;
      final hex = s.substring(i + 1, end).replaceAll(RegExp(r'\s'), '');
      final bytes = <int>[
        for (var k = 0; k + 1 < hex.length + 1 && k < hex.length; k += 2)
          int.parse(hex.substring(k, math.min(k + 2, hex.length)).padRight(2, '0'), radix: 16),
      ];
      operands.add(String.fromCharCodes(bytes));
      i = end + 1;
      continue;
    }
    if (c == '[') {
      operands.add('[');
      i++;
      continue;
    }
    if (c == ']') {
      final k = operands.lastIndexOf('[');
      final arr = k < 0 ? <Object>[] : operands.sublist(k + 1);
      if (k >= 0) operands.removeRange(k, operands.length);
      operands.add(arr);
      i++;
      continue;
    }
    final num = RegExp(r'[+-]?(?:\d+\.?\d*|\.\d+)').matchAsPrefix(s, i);
    if (num != null) {
      operands.add(double.parse(num[0]!));
      i = num.end;
      continue;
    }
    final op = RegExp(r"[A-Za-z'\x22*]+").matchAsPrefix(s, i);
    if (op != null) {
      switch (op[0]) {
        case 'Tj':
          show([for (final o in operands) if (o is String) o]);
        case "'" || '"':
          out.write('\n');
          show([for (final o in operands) if (o is String) o]);
        case 'TJ':
          final arr = operands.whereType<List<Object>>().lastOrNull;
          if (arr != null) show(arr);
        case 'Td' || 'TD':
          final nums = operands.whereType<double>().toList();
          if (nums.length >= 2 && nums.last.abs() > 0.5) out.write('\n');
          if (nums.length >= 2 && nums.last.abs() <= 0.5 && nums[nums.length - 2] > 1) out.write(' ');
        case 'T*':
          out.write('\n');
        case 'Tm':
          final nums = operands.whereType<double>().toList();
          if (nums.length >= 6) {
            final y = nums[5];
            if (lastY != null && (y - lastY).abs() > 0.5) out.write('\n');
            if (lastY != null && (y - lastY).abs() <= 0.5) out.write(' ');
            lastY = y;
          }
        case 'ET':
          out.write(' ');
      }
      operands.clear();
      i = op.end;
      continue;
    }
    i++;
  }
  return out.toString();
}

/// PDFDocEncoding / WinAnsi (lo más habitual en PDF con fuentes simples).
String _pdfDocEncoding(String s) {
  const win = {
    0x80: '€', 0x91: '‘', 0x92: '’', 0x93: '“', 0x94: '”', 0x95: '•', 0x96: '–', 0x97: '—', 0x85: '…',
  };
  final sb = StringBuffer();
  for (final c in s.codeUnits) {
    sb.write(win[c] ?? String.fromCharCode(c));
  }
  return sb.toString();
}

/// Limpia el texto sacado: guiones de fin de línea, espacios, números de
/// página sueltos, líneas repetidas (cabeceras y pies) y párrafos partidos.
String cleanText(String t) {
  var s = t.replaceAll('\r\n', '\n').replaceAll('\r', '\n').replaceAll('\u00ad', '').replaceAll('\u00a0', ' ');
  s = s.replaceAll(RegExp(r'[\u0000-\u0008\u000b\u000c\u000e-\u001f]'), ' ');
  // «estruc-\ntura» -> «estructura»
  s = s.replaceAllMapped(RegExp(r'([a-záéíóúñ])-\n\s*([a-záéíóúñ])'), (m) => '${m[1]}${m[2]}');
  s = s.replaceAll(RegExp(r'[ \t]+'), ' ');
  final lines = s.split('\n').map((l) => l.trim()).toList();
  // cabeceras y pies repetidos (más de 3 veces, cortos)
  final count = <String, int>{};
  for (final l in lines) {
    if (l.isNotEmpty && l.length < 80) count[l] = (count[l] ?? 0) + 1;
  }
  final kept = <String>[];
  for (final l in lines) {
    if (RegExp(r'^(?:página|pag\.?|page)?\s*\d{1,4}(?:\s*(?:de|/|of)\s*\d{1,4})?$', caseSensitive: false).hasMatch(l)) continue;
    if (l.length < 80 && (count[l] ?? 0) > 3 && !RegExp(r'^\W*$').hasMatch(l) && l.split(' ').length < 10) continue;
    if (RegExp(r'^\.{4,}|\.{6,}\s*\d+$').hasMatch(l)) continue; // índice con puntos
    kept.add(l);
  }
  // une líneas partidas de un mismo párrafo
  final out = StringBuffer();
  for (var k = 0; k < kept.length; k++) {
    final l = kept[k];
    if (l.isEmpty) {
      out.write('\n\n');
      continue;
    }
    out.write(l);
    final next = k + 1 < kept.length ? kept[k + 1] : '';
    final joins = next.isNotEmpty &&
        !RegExp(r'[.:;!?»”)]$').hasMatch(l) &&
        RegExp(r'^[a-záéíóúñ(«“0-9]').hasMatch(next) &&
        !l.contains('\t');
    out.write(joins ? ' ' : '\n');
  }
  return out.toString().replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
}
