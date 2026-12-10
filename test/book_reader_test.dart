// «Leer libro»: texto de cada formato, aprendizaje (términos, reglas,
// descripciones), uso en la comprensión, autoaprendizaje y copias de seguridad.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:herrero/ai/knowledge_store.dart';
import 'package:herrero/ai/learned_examples.dart';
import 'package:herrero/engine/book_reader.dart';
import 'package:herrero/engine/knowledge.dart';
import 'package:herrero/engine/model.dart';
import 'package:herrero/engine/reading_flow.dart';
import 'package:herrero/engine/understanding.dart';
import 'package:herrero/screens/knowledge_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf/widgets.dart' as pw;

const libro = '''Manual de cerrajería y estructuras ligeras

Capítulo 2. Cubiertas

Tejavana: cubierta ligera de chapa a un agua apoyada en pilares metálicos, para proteger coches o leña del sol y la lluvia.

La marquesina es una estructura de pilares y vigas que cubre un espacio abierto, como una entrada o una plaza de aparcamiento.

Se denomina cobijo a la cubierta metálica pequeña adosada a una fachada sobre una puerta de entrada.

Capítulo 3. Protección de bordes

La altura mínima de la barandilla será de 0,90 m cuando la diferencia de cota sea menor de 6 m, y de 1,10 m en el resto de los casos.

Las aberturas de la barandilla no permitirán el paso de una esfera de 10 cm de diámetro.

Capítulo 4. Escaleras

En una escalera de uso general la huella mínima será de 28 cm y la tabica estará entre 13 cm y 18,5 cm.

Ejemplo: escalera recta de 3 m de alto y 1 m de ancho para subir al altillo del taller.

Este libro se terminó de imprimir en una imprenta de la ciudad.
''';

Uint8List zip(Map<String, String> files) {
  final a = Archive();
  files.forEach((n, c) {
    final b = utf8.encode(c);
    a.add(ArchiveFile(n, b.length, b));
  });
  return Uint8List.fromList(ZipEncoder().encode(a));
}

String paras(String t) => t.split('\n').map((l) => '<w:p><w:r><w:t>${const HtmlEscape().convert(l)}</w:t></w:r></w:p>').join();

void main() {
  test('texto de cada formato', () async {
    final txt = extractText(latin1.encode('Barandilla de balcón de 0,90 m, galvanizada'), 'nota.txt');
    expect(txt.text, contains('balcón'));
    final utf16 = extractText([0xff, 0xfe, ...'Pérgola'.codeUnits.expand((c) => [c & 0xff, c >> 8])], 'a.txt');
    expect(utf16.text, 'Pérgola');
    final html = extractText(utf8.encode('<html><body><h1>Vigas</h1><p>IPE 200 &amp; HEB</p></body></html>'), 'a.html');
    expect(html.text, contains('IPE 200 & HEB'));
    final rtf = extractText(latin1.encode(r"{\rtf1\ansi{\fonttbl{\f0 Arial;}}\f0 Escalera de caracol\par Pelda\'f1o de 28 cm}"), 'a.rtf');
    expect(rtf.text, contains('Peldaño de 28 cm'));
    final docx = extractText(zip({'word/document.xml': '<w:document><w:body>${paras(libro)}</w:body></w:document>'}), 'm.docx');
    expect(docx.format, 'docx');
    expect(docx.text, contains('Tejavana: cubierta ligera'));
    final xlsx = extractText(
        zip({
          'xl/workbook.xml': '<workbook/>',
          'xl/sharedStrings.xml': '<sst><si><t>Perfil</t></si><si><t>IPE 160</t></si></sst>',
          'xl/worksheets/sheet1.xml':
              '<worksheet><sheetData><row><c t="s"><v>0</v></c><c><v>15,8</v></c></row><row><c t="s"><v>1</v></c></row></sheetData></worksheet>',
        }),
        'tabla.xlsx');
    expect(xlsx.text, contains('Perfil'));
    expect(xlsx.text, contains('IPE 160'));
    final epub = extractText(
        zip({
          'META-INF/container.xml': '<container><rootfiles><rootfile full-path="OEBPS/c.opf"/></rootfiles></container>',
          'OEBPS/c.opf':
              '<package><manifest><item id="a" href="uno.xhtml"/><item id="b" href="dos.xhtml"/></manifest><spine><itemref idref="b"/><itemref idref="a"/></spine></package>',
          'OEBPS/uno.xhtml': '<html><body><p>Segundo capítulo: vigas.</p></body></html>',
          'OEBPS/dos.xhtml': '<html><body><p>Primer capítulo: pilares.</p></body></html>',
        }),
        'libro.epub');
    expect(epub.format, 'epub');
    expect(epub.text.indexOf('Primer'), lessThan(epub.text.indexOf('Segundo')));
    final odt = extractText(
        zip({'content.xml': '<office:document-content><text:p>Cercha de 12 m</text:p><text:p>Correas C</text:p></office:document-content>'}),
        'a.odt');
    expect(odt.text, contains('Cercha de 12 m'));
    // Word 97 (OLE): firma y texto en UTF-16LE
    final doc = extractText(
        [0xd0, 0xcf, 0x11, 0xe0, 0xa1, 0xb1, 0x1a, 0xe1, ...List.filled(40, 0), ...'Nave de 20 m de luz con pórticos'.codeUnits.expand((c) => [c & 0xff, c >> 8]), 0, 0],
        'viejo.doc');
    expect(doc.text, contains('Nave de 20 m de luz con pórticos'));
    expect(doc.warnings, isNotEmpty);
  });

  test('PDF con texto (generado con el paquete pdf)', () async {
    final d = pw.Document();
    d.addPage(pw.Page(build: (_) => pw.Column(children: [
          pw.Text('Tejavana: cubierta ligera de chapa a un agua apoyada en pilares metalicos.'),
          pw.Text('La altura minima de la barandilla sera de 0,90 m.'),
        ])));
    final r = extractText(await d.save(), 'manual.pdf');
    expect(r.format, 'pdf');
    expect(r.text, contains('Tejavana'));
    expect(r.text, contains('0,90 m'));
    expect(r.warnings, isEmpty);
  });

  test('limpia cabeceras, números de página y guiones de fin de línea', () {
    final t = cleanText('Manual\nestruc-\ntura metálica\n12\nManual\nvigas\nManual\nx\nManual\n');
    expect(t, contains('estructura metálica'));
    expect(t, isNot(contains('\n12\n')));
    expect(RegExp('Manual').allMatches(t).length, 0);
  });

  test('aprende términos, reglas y descripciones del libro', () {
    final l = learnFromText(ExtractedDoc('Manual', 'txt', libro), describe: describeType);
    final terms = {for (final t in l.terms) t.term.toLowerCase()};
    expect(terms, containsAll(['tejavana', 'marquesina', 'cobijo']));
    expect(l.terms.firstWhere((t) => t.term == 'Tejavana').type, StructureType.marquesina);
    expect(l.rules.any((r) => r.text.contains('0,90 m') && r.field == 'height'), isTrue);
    expect(l.rules.any((r) => r.text.contains('huella mínima') && r.field == 'step'), isTrue);
    expect(l.examples.any((e) => e.$2 == 'escalera'), isTrue);
    // lo que no es del oficio no entra
    expect(l.chunks.any((c) => c.text.contains('imprenta')), isFalse);
    expect(l.summary, contains('términos'));
  });

  test('lo aprendido se usa: término nuevo, reglas para el LLM y en el flujo', () {
    final old = KnowledgeBase.active;
    addTearDown(() => KnowledgeBase.active = old);
    final kb = KnowledgeBase()..merge(learnFromText(ExtractedDoc('Manual', 'txt', libro), describe: describeType));
    KnowledgeBase.active = kb;
    // «cobijo» no está en el vocabulario: lo dice el libro
    final u = understand('un cobijo de 2 x 1 m sobre la puerta');
    expect(u.type, StructureType.marquesina);
    expect(u.flow.of(FlowStep.datos).any((n) => n.text.contains('Aprendido de tus libros')), isTrue);
    final m = llmUser('barandilla de 5 m para un balcón');
    expect(m, contains('De tus libros'));
    expect(m, contains('0,90 m'));
    expect(knowledgeForLlm('nave de 20 x 40', kb: KnowledgeBase()), isEmpty);
  });

  test('autoaprendizaje, guardado y copias de seguridad', () async {
    final dir = await Directory.systemTemp.createTemp('herrero-kb');
    addTearDown(() => dir.delete(recursive: true));
    final old = KnowledgeBase.active;
    addTearDown(() => KnowledgeBase.active = old);
    final st = KnowledgeStore.instance..dirOverride = dir;
    LearnedExamples.instance.dirOverride = dir;
    KnowledgeBase.active = KnowledgeBase();
    await st.load(force: true);
    final l = await st.readBook(utf8.encode(libro), 'Manual.txt');
    expect(l.terms, isNotEmpty);
    await st.confirm('marquesina para 2 coches de 5 x 5', '{"tipo": "marquesina", "largo_m": 5}');
    await LearnedExamples.instance.add('tejadillo de 3 x 2', '{"tipo": "marquesina"}');
    expect(confirmedExamples('marquesina para 3 coches de 7 x 5'), isNotEmpty);
    expect((await st.backups()), isNotEmpty);
    // exportar, borrar y restaurar
    final (bytes, name) = await st.exportBackup();
    expect(name, startsWith(knowledgeBackupKind));
    await st.clear();
    expect(KnowledgeBase.active.books, isEmpty);
    final r = await st.restore(bytes, replace: true);
    expect(r, contains('1 libros'));
    expect(KnowledgeBase.active.confirmed.single.$1, 'marquesina para 2 coches de 5 x 5');
    expect((await LearnedExamples.instance.load()).any((e) => e.$1 == 'tejadillo de 3 x 2'), isTrue);
    // vuelve a leer del disco
    KnowledgeBase.active = KnowledgeBase();
    await st.load(force: true);
    expect(KnowledgeBase.active.terms, isNotEmpty);
    // el autoaprendizaje se puede apagar
    await st.setAutoLearn(false);
    await st.confirm('otra cosa', '{}');
    expect(KnowledgeBase.active.confirmed.length, 1);
    await expectLater(st.restore(utf8.encode('{"kind": "otra"}')), throwsFormatException);
  });

  testWidgets('pantalla de conocimientos: leer libro, autoaprendizaje y copias', (tester) async {
    final dir = await tester.runAsync(() => Directory.systemTemp.createTemp('herrero-kbw'));
    KnowledgeStore.instance.dirOverride = dir;
    final old = KnowledgeBase.active;
    KnowledgeBase.active = KnowledgeBase()..merge(learnFromText(ExtractedDoc('Manual', 'txt', libro)));
    await tester.runAsync(() => KnowledgeStore.instance.save(backup: false));
    await tester.pumpWidget(const MaterialApp(home: KnowledgeScreen()));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('read-book')), findsOneWidget);
    expect(find.text('Autoaprendizaje'), findsOneWidget);
    expect(find.text('Exportar copia'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Manual'), 200);
    expect(find.text('Manual'), findsOneWidget);
    KnowledgeBase.active = old;
    await tester.runAsync(() => dir!.delete(recursive: true));
  });
}
