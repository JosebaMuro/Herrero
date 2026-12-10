// Lo aprendido en la app: libros leídos, fichas confirmadas y correcciones,
// en la carpeta de la app, con copias de seguridad.
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'knowledge_files.dart';
import 'learned_examples.dart';

export 'knowledge_files.dart';

class KnowledgeStore extends KnowledgeFiles {
  KnowledgeStore._() : super(() async => _override ?? await getApplicationSupportDirectory()) {
    corrections = () => LearnedExamples.instance.load();
    restoreCorrections = (c, replace) async {
      if (replace) await LearnedExamples.instance.clear();
      for (final (q, a) in c) {
        await LearnedExamples.instance.add(q, a);
      }
    };
  }
  static final instance = KnowledgeStore._();
  static Directory? _override;

  /// Para pruebas: carpeta donde guardar en lugar de la de la app.
  // ignore: unnecessary_getters_setters
  set dirOverride(Directory? d) => _override = d;
  // ignore: unnecessary_getters_setters
  Directory? get dirOverride => _override;
}
