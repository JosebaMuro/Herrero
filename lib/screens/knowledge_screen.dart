// «Conocimientos»: Leer libro (txt, doc, docx, pdf, xls, xlsx, epub…), lo que
// la app ha aprendido, autoaprendizaje y copias de seguridad.
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../ai/knowledge_store.dart';
import '../engine/book_reader.dart';
import '../engine/knowledge.dart';
import '../services/export.dart';

class KnowledgeScreen extends StatefulWidget {
  const KnowledgeScreen({super.key});

  @override
  State<KnowledgeScreen> createState() => _KnowledgeScreenState();
}

class _KnowledgeScreenState extends State<KnowledgeScreen> {
  KnowledgeBase? _kb;
  String? _busy;
  BookLesson? _last;
  List<String> _errors = [];

  @override
  void initState() {
    super.initState();
    KnowledgeStore.instance.load().then((kb) {
      if (mounted) setState(() => _kb = kb);
    });
  }

  void _say(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _readBooks() async {
    final files = await FilePicker.pickFiles(
      dialogTitle: 'Elige libros o documentos para leer',
      type: FileType.custom,
      allowedExtensions: bookExtensions,
    );
    if (files.isEmpty) return;
    final errors = <String>[];
    for (final f in files) {
      if (!mounted) return;
      setState(() => _busy = 'Leyendo «${f.name}»…');
      try {
        final bytes = await f.readAsBytes();
        final l = await KnowledgeStore.instance.readBook(bytes, f.name);
        _last = l;
        if (l.info.words < 30) errors.add('«${f.name}»: casi no tiene texto. ${l.info.warnings.join(' ')}');
      } catch (e) {
        errors.add('«${f.name}»: $e');
      }
    }
    if (!mounted) return;
    setState(() {
      _busy = null;
      _errors = errors;
      _kb = KnowledgeBase.active;
    });
  }

  Future<void> _export() async {
    final (bytes, name) = await KnowledgeStore.instance.exportBackup();
    await saveAndShare(Uint8List.fromList(bytes), name, text: 'Copia de los conocimientos de Herrero');
  }

  Future<void> _restore({List<int>? bytes}) async {
    if (bytes == null) {
      final files = await FilePicker.pickFiles(
          dialogTitle: 'Elige una copia de conocimientos (.json)', type: FileType.custom, allowedExtensions: const ['json']);
      if (files.isEmpty) return;
      bytes = await files.first.readAsBytes();
    }
    if (!mounted) return;
    final replace = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Restaurar copia'),
        content: const Text('¿Juntar la copia con lo que ya sabe la app o sustituirlo todo? '
            'Antes se guarda una copia automática de lo que hay ahora.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Sustituir')),
          FilledButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Juntar')),
        ],
      ),
    );
    if (replace == null) return;
    try {
      await KnowledgeStore.instance.autoBackup();
      final r = await KnowledgeStore.instance.restore(bytes, replace: replace);
      _say('Copia restaurada: $r');
    } catch (e) {
      _say('No se pudo restaurar: $e');
    }
    if (mounted) setState(() => _kb = KnowledgeBase.active);
  }

  Future<void> _autoBackups() async {
    final list = await KnowledgeStore.instance.backups();
    if (!mounted) return;
    if (list.isEmpty) return _say('Aún no hay copias automáticas.');
    final f = await showDialog<int>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Copias automáticas'),
        children: [
          for (var i = 0; i < list.length; i++)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, i),
              child: Text(list[i].uri.pathSegments.last.replaceAll('$knowledgeBackupKind-', '').replaceAll('.json', '')),
            ),
        ],
      ),
    );
    if (f == null) return;
    await _restore(bytes: await list[f].readAsBytes());
  }

  @override
  Widget build(BuildContext context) {
    final kb = _kb;
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Conocimientos')),
      body: kb == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(16), children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Leer libro', style: t.titleMedium),
                    const SizedBox(height: 4),
                    Text(
                      'Dale manuales, normas, catálogos o apuntes (${bookExtensions.where((e) => !['text', 'markdown', 'log', 'docm', 'dotx', 'ott', 'xlsm', 'xhtml'].contains(e)).join(', ')}). '
                      'La app los lee, se queda con lo que habla del oficio, saca términos, reglas con cifras y '
                      'descripciones de estructuras, y lo usa al entender tus peticiones. Todo queda en este equipo.',
                      style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
                    ),
                    const SizedBox(height: 12),
                    if (_busy != null)
                      Row(children: [
                        const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                        const SizedBox(width: 10),
                        Expanded(child: Text(_busy!)),
                      ])
                    else
                      FilledButton.icon(
                        key: const ValueKey('read-book'),
                        onPressed: _readBooks,
                        icon: const Icon(Icons.auto_stories),
                        label: const Text('Leer libro'),
                      ),
                    if (_last != null) ...[
                      const SizedBox(height: 12),
                      Text('Aprendido: ${_last!.summary}', style: const TextStyle(fontSize: 13)),
                      for (final w in _last!.info.warnings)
                        Text('•  $w', style: TextStyle(fontSize: 12, color: cs.error)),
                    ],
                    for (final e in _errors) Text('•  $e', style: TextStyle(fontSize: 12, color: cs.error)),
                  ]),
                ),
              ),
              Card(
                child: Column(children: [
                  SwitchListTile(
                    title: const Text('Autoaprendizaje'),
                    subtitle: const Text('Cada ficha que calculas queda como ejemplo confirmado y las más parecidas '
                        'ayudan a leer las peticiones nuevas. Tus correcciones se guardan siempre.'),
                    value: kb.autoLearn,
                    onChanged: (v) async {
                      await KnowledgeStore.instance.setAutoLearn(v);
                      setState(() {});
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.insights),
                    title: Text('${kb.books.length} libros · ${kb.terms.length} términos · ${kb.rules.length} reglas'),
                    subtitle: Text('${kb.chunks.length} párrafos del oficio · ${kb.examples.length} descripciones · '
                        '${kb.confirmed.length} fichas confirmadas'),
                  ),
                ]),
              ),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Copia de seguridad', style: t.titleMedium),
                    const SizedBox(height: 4),
                    Text(
                      'Libros aprendidos, fichas confirmadas y tus correcciones en un solo fichero. La app guarda '
                      'además una copia automática cada vez que aprende algo (las ${KnowledgeFiles.keepBackups} últimas).',
                      style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
                    ),
                    const SizedBox(height: 8),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      FilledButton.tonalIcon(onPressed: _export, icon: const Icon(Icons.save_alt), label: const Text('Exportar copia')),
                      OutlinedButton.icon(onPressed: _restore, icon: const Icon(Icons.restore), label: const Text('Restaurar copia')),
                      OutlinedButton.icon(
                          onPressed: _autoBackups, icon: const Icon(Icons.history), label: const Text('Copias automáticas')),
                    ]),
                  ]),
                ),
              ),
              if (kb.books.isNotEmpty) ...[
                Padding(padding: const EdgeInsets.fromLTRB(4, 12, 4, 4), child: Text('Libros leídos', style: t.titleSmall)),
                for (final b in kb.books.reversed)
                  Card(
                    child: ExpansionTile(
                      leading: const Icon(Icons.menu_book),
                      title: Text(b.title),
                      subtitle: Text('${b.format} · ${b.words} palabras · ${b.terms} términos · ${b.rules} reglas'
                          '${b.mainTopics.isEmpty ? '' : ' · ${b.mainTopics.join(', ')}'}'),
                      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                      expandedCrossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final w in b.warnings) Text('•  $w', style: TextStyle(fontSize: 12, color: cs.error)),
                        for (final term in kb.terms.where((x) => x.source == b.title).take(12))
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Text('${term.term}: ${term.definition}', style: const TextStyle(fontSize: 12)),
                          ),
                        for (final r in kb.rules.where((x) => x.source == b.title).take(8))
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Text('Regla: ${r.text}', style: TextStyle(fontSize: 12, color: cs.primary)),
                          ),
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton.icon(
                            onPressed: () async {
                              await KnowledgeStore.instance.forget(b.title);
                              setState(() => _kb = KnowledgeBase.active);
                            },
                            icon: const Icon(Icons.delete_outline),
                            label: const Text('Olvidar este libro'),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ]),
    );
  }
}
