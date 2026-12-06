// Voz y croquis juntos: el texto dictado se limpia («cinco coma cinco» ->
// «5,5») y se completa con las cotas que la visión IA lee del croquis a mano,
// sin repetir las medidas que ya dice el texto. Dart puro (app y pruebas).
import 'understanding.dart' show mentionedLengths;

/// Limpia el texto del dictado: decimales dichos («cinco coma cinco», «2
/// punto 4»), «por» entre cifras y la mayúscula inicial.
String cleanDictation(String text) {
  var t = text.trim();
  if (t.isEmpty) return t;
  // decimales dichos con letra («cinco coma cinco»): a cifras
  const w = {
    'cero': 0, 'uno': 1, 'una': 1, 'dos': 2, 'tres': 3, 'cuatro': 4, 'cinco': 5, 'seis': 6, 'siete': 7, 'ocho': 8,
    'nueve': 9, 'diez': 10, 'once': 11, 'doce': 12, 'quince': 15, 'veinte': 20, 'veinticinco': 25, 'treinta': 30,
    'cuarenta': 40, 'cincuenta': 50, 'sesenta': 60, 'setenta': 70, 'ochenta': 80, 'noventa': 90,
  };
  final num = '(\\d+|${w.keys.join('|')})';
  String d(String x) => '${int.tryParse(x) ?? w[x.toLowerCase()]}';
  t = t.replaceAllMapped(RegExp('(?<![a-záéíóúñ])$num\\s+(?:coma|punto)\\s+$num(?![a-záéíóúñ])', caseSensitive: false),
      (m) => '${d(m[1]!)},${d(m[2]!)}');
  t = t.replaceAllMapped(RegExp(r'(\d+)\s+(?:coma|punto)\s+(\d+)', caseSensitive: false), (m) => '${m[1]},${m[2]}');
  t = t.replaceAllMapped(RegExp(r'(\d)\s*(?:equis|×)\s*(\d)', caseSensitive: false), (m) => '${m[1]} x ${m[2]}');
  t = t.replaceAll(RegExp(r'\s{2,}'), ' ');
  return t[0].toUpperCase() + t.substring(1);
}

/// Junta lo dictado o escrito ([said]) con la descripción que sale del
/// croquis ([sketch], de [analyzePlan]): manda el texto; del croquis se
/// añaden las cotas que el texto no dice.
String combineVoiceSketch(String said, String sketch) {
  final s = said.trim(), k = sketch.trim();
  if (s.isEmpty) return k;
  if (k.isEmpty) return s;
  final known = mentionedLengths(s);
  // «, » separa datos; «2,5» es un decimal
  final parts = k.split(RegExp(r',\s+'));
  final add = <String>[];
  for (var i = 0; i < parts.length; i++) {
    var p = parts[i].trim();
    if (!RegExp(r'\d').hasMatch(p)) continue;
    // la primera parte empieza por la tipología («Marquesina de 5 x 3 m»): solo las medidas
    if (i == 0) {
      final m = RegExp(r'(?:de\s+)?\d').firstMatch(p);
      if (m == null) continue;
      p = p.substring(m.start);
    }
    final nums = mentionedLengths(p);
    if (nums.isEmpty || nums.every(known.contains)) continue;
    add.add(p);
  }
  if (add.isEmpty) return s;
  final sep = RegExp(r'[.,;]$').hasMatch(s) ? ' ' : ', ';
  return '$s${sep}cotas del croquis: ${add.join(', ')}';
}
