// Ficheros de lo aprendido (libros leídos y fichas confirmadas) en una
// carpeta, con copias de seguridad automáticas y exportables. Dart puro: lo
// usan la app (KnowledgeStore) y la TUI con la misma carpeta de datos.
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import '../engine/book_reader.dart';
import '../engine/knowledge.dart';
import '../engine/understanding.dart';

/// Copia de seguridad: todo lo aprendido en un JSON.
const knowledgeBackupKind = 'herrero-conocimiento';

class KnowledgeFiles {
  KnowledgeFiles(this._dirFn);
  final Future<Directory> Function() _dirFn;

  /// Correcciones del usuario que van también en la copia (la app las da).
  Future<List<(String, String)>> Function() corrections = () async => const [];

  /// Guarda las correcciones de una copia restaurada ([replace]: borra antes).
  Future<void> Function(List<(String, String)> c, bool replace) restoreCorrections = (_, _) async {};

  /// Copias automáticas que se conservan.
  static const keepBackups = 10;

  bool _loaded = false;
  DateTime? _lastAutoBackup;

  Future<Directory> _dir() => _dirFn();

  Future<File> _file() async => File('${(await _dir()).path}${Platform.pathSeparator}knowledge.json');

  /// Carpeta de las copias automáticas.
  Future<Directory> backupDir() async =>
      Directory('${(await _dir()).path}${Platform.pathSeparator}copias-conocimiento');

  /// Carga lo aprendido y lo deja activo para la comprensión.
  Future<KnowledgeBase> load({bool force = false}) async {
    if (_loaded && !force) return KnowledgeBase.active;
    try {
      final f = await _file();
      if (await f.exists()) {
        KnowledgeBase.active = KnowledgeBase.fromJson(jsonDecode(await f.readAsString()) as Map<String, dynamic>);
      }
    } catch (_) {
      // fichero dañado: se intenta la última copia
      final last = (await backups()).firstOrNull;
      if (last != null) {
        try {
          final j = jsonDecode(await last.readAsString()) as Map<String, dynamic>;
          KnowledgeBase.active = KnowledgeBase.fromJson(j['knowledge'] as Map<String, dynamic>);
        } catch (_) {}
      }
    }
    _loaded = true;
    return KnowledgeBase.active;
  }

  Future<void> save({bool backup = true}) async {
    final f = await _file();
    await f.parent.create(recursive: true);
    // escribir aparte y renombrar: un corte no deja el fichero a medias
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(jsonEncode(KnowledgeBase.active.toJson()));
    await tmp.rename(f.path);
    if (backup) await autoBackup();
  }

  /// Lee un documento, lo entiende y aprende de él (en segundo plano).
  Future<BookLesson> readBook(List<int> bytes, String name) async {
    await load();
    final lesson = await Isolate.run(() {
      final doc = extractText(bytes, name);
      return learnFromText(doc, describe: describeType);
    });
    KnowledgeBase.active.merge(lesson);
    await save();
    return lesson;
  }

  Future<void> forget(String title) async {
    await load();
    KnowledgeBase.active.forget(title);
    await save();
  }

  /// Autoaprendizaje: la ficha que se calcula queda como ejemplo confirmado.
  Future<void> confirm(String prompt, String ficha) async {
    await load();
    if (!KnowledgeBase.active.autoLearn) return;
    KnowledgeBase.active.confirm(prompt, ficha);
    await save(backup: false);
    // copia automática como mucho una vez por hora por las fichas
    final now = DateTime.now();
    if (_lastAutoBackup == null || now.difference(_lastAutoBackup!) > const Duration(hours: 1)) await autoBackup();
  }

  Future<void> setAutoLearn(bool on) async {
    await load();
    KnowledgeBase.active.autoLearn = on;
    await save(backup: false);
  }

  /// Todo lo aprendido (con las correcciones) en el formato de copia.
  Future<Map<String, Object?>> snapshot() async {
    await load();
    return {
      'kind': knowledgeBackupKind,
      'version': 1,
      'date': DateTime.now().toIso8601String(),
      'knowledge': KnowledgeBase.active.toJson(),
      'corrections': [
        for (final (q, a) in await corrections()) {'peticion': q, 'ficha': a}
      ],
    };
  }

  String _stamp(DateTime d) =>
      '${d.year}${_two(d.month)}${_two(d.day)}-${_two(d.hour)}${_two(d.minute)}${_two(d.second)}';
  String _two(int n) => n.toString().padLeft(2, '0');

  /// Copia automática en la carpeta de la app (se conservan las [keepBackups] últimas).
  Future<File?> autoBackup() async {
    try {
      final dir = await backupDir();
      await dir.create(recursive: true);
      final now = DateTime.now();
      final f = File('${dir.path}${Platform.pathSeparator}$knowledgeBackupKind-${_stamp(now)}.json');
      await f.writeAsString(jsonEncode(await snapshot()));
      _lastAutoBackup = now;
      final all = await backups();
      for (final old in all.skip(keepBackups)) {
        await old.delete();
      }
      return f;
    } catch (_) {
      return null;
    }
  }

  /// Copias automáticas, de la más nueva a la más antigua.
  Future<List<File>> backups() async {
    final dir = await backupDir();
    if (!await dir.exists()) return const [];
    final l = [
      for (final e in dir.listSync())
        if (e is File && e.path.endsWith('.json') && e.path.contains(knowledgeBackupKind)) e
    ]..sort((a, b) => b.path.compareTo(a.path));
    return l;
  }

  /// Copia para guardar fuera o compartir (bytes del JSON) y su nombre.
  Future<(List<int>, String)> exportBackup() async =>
      (utf8.encode(const JsonEncoder.withIndent(' ').convert(await snapshot())), '$knowledgeBackupKind-${_stamp(DateTime.now())}.json');

  /// Restaura una copia. Con [replace] se sustituye lo aprendido; si no, se
  /// junta con lo que ya hay. Devuelve un resumen.
  Future<String> restore(List<int> bytes, {bool replace = false}) async {
    await load();
    final j = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    if (j['kind'] != knowledgeBackupKind) throw const FormatException('No es una copia de conocimientos de Herrero.');
    final kb = KnowledgeBase.fromJson(j['knowledge'] as Map<String, dynamic>);
    if (replace) {
      KnowledgeBase.active = kb;
    } else {
      KnowledgeBase.active.absorb(kb);
    }
    final corr = [for (final c in (j['corrections'] as List? ?? const [])) ('${(c as Map)['peticion']}', '${c['ficha']}')];
    await restoreCorrections(corr, replace);
    await save();
    final k = KnowledgeBase.active;
    return '${k.books.length} libros, ${k.terms.length} términos, ${k.rules.length} reglas, '
        '${k.confirmed.length} fichas confirmadas y ${corr.length} correcciones.';
  }

  /// Borra todo lo aprendido de los libros y las fichas confirmadas (no las correcciones).
  Future<void> clear() async {
    await autoBackup();
    KnowledgeBase.active = KnowledgeBase();
    await save(backup: false);
  }
}

