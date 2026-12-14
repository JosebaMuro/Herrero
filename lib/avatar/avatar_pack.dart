// Avatares animados de Infinito Avatares (paquetes «Muse»), en Dart puro para
// la app y la TUI.
//
// El formato es el de Infinito (JosebaMuro/9000-tokens, avatar.go): una carpeta
// con avatar.json, la imagen fija (avatar.png | avatar.webp) y un clip por
// estado del asistente en animations/<estado-con-guiones>.<ext>, con variantes
// oscuras opcionales (<estado>-dark.<ext>). Herrero importa los mismos paquetes
// (ZIP o archivos sueltos, también los de la comunidad), los exporta igual para
// que Infinito los lea y puede usar directamente los avatares que haya en la
// carpeta de Infinito del mismo equipo.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// Versión del formato y de la compatibilidad con Infinito Avatares.
const avatarFormat = 'muse-avatar';
const infinitoAvatarsVersion = '1.9.0.a';

/// Estados del avatar, en el orden de Muse.
const avatarStates = [
  'waking',
  'idle',
  'connecting',
  'working',
  'waiting_for_subagents',
  'making_something',
  'milestone_level_up',
];

/// Qué clip se usa si falta el de un estado (como en Muse e Infinito).
const avatarFallback = {
  'connecting': 'idle',
  'waking': 'idle',
  'waiting_for_subagents': 'working',
  'working': 'idle',
  'making_something': 'working',
  'milestone_level_up': 'idle',
};

/// Nombre en castellano de cada estado.
const avatarStateLabel = {
  'waking': 'despertando',
  'idle': 'en reposo',
  'connecting': 'conectando',
  'working': 'pensando',
  'waiting_for_subagents': 'esperando',
  'making_something': 'creando algo',
  'milestone_level_up': '¡hecho!',
};

const _imageExts = {'.webp', '.png', '.jpg', '.jpeg', '.gif'};
const _clipExts = {'.mp4', '.webm', '.m4v', '.mov', '.gif', '.webp'};

/// Clips que Flutter anima sin reproductor de vídeo.
bool isAnimatedImageClip(String rel) {
  final e = _ext(rel);
  return e == '.gif' || e == '.webp';
}

/// Clips de vídeo (MP4, WebM…): la app los sustituye por la imagen fija
/// animada con el mismo movimiento que usa Infinito para crearlos.
bool isVideoClip(String rel) => const {'.mp4', '.webm', '.m4v', '.mov'}.contains(_ext(rel));

const maxAvatarFile = 200 << 20;
const maxAvatarTotal = 1 << 30;

String _ext(String p) {
  final b = _base(p);
  final i = b.lastIndexOf('.');
  return i <= 0 ? '' : b.substring(i).toLowerCase();
}

String _base(String p) {
  final s = p.replaceAll('\\', '/');
  final i = s.lastIndexOf('/');
  return i < 0 ? s : s.substring(i + 1);
}

String _dir(String p) {
  final s = p.replaceAll('\\', '/');
  final i = s.lastIndexOf('/');
  return i < 0 ? '.' : s.substring(0, i);
}

/// Un avatar: manifiesto `avatar.json` y la carpeta donde están sus archivos.
class AvatarPack {
  AvatarPack({
    required this.id,
    required this.name,
    this.still = '',
    Map<String, String>? states,
    Map<String, String>? dark,
    this.source = '',
    DateTime? created,
    this.dir = '',
    this.fromInfinito = false,
  }) : states = states ?? {},
       dark = dark ?? {},
       created = created ?? DateTime.now().toUtc();

  String id;
  String name;
  String still;
  final Map<String, String> states;
  final Map<String, String> dark;
  String source;
  DateTime created;

  /// Carpeta del avatar (no se guarda en el manifiesto).
  String dir;

  /// Está en la carpeta de Infinito: se usa tal cual, sin copiarlo.
  bool fromInfinito;

  /// Clave única para elegirlo: `infinito:<id>` si es de Infinito.
  String get key => fromInfinito ? 'infinito:$id' : id;

  /// Clip del estado con los respaldos de Muse; vacío si no hay ninguno
  /// (entonces se usa la imagen fija).
  String clip(String state, {bool darkMode = false}) {
    final seen = <String>{};
    var s = state;
    while (s.isNotEmpty && seen.add(s)) {
      if (darkMode && (dark[s] ?? '').isNotEmpty) return dark[s]!;
      if ((states[s] ?? '').isNotEmpty) return states[s]!;
      s = avatarFallback[s] ?? '';
    }
    return '';
  }

  /// Ruta absoluta de un archivo del avatar, sin salir nunca de su carpeta.
  String? file(String rel) {
    if (rel.isEmpty || dir.isEmpty) return null;
    final clean = rel.replaceAll('\\', '/');
    if (clean.startsWith('/') || clean.contains(':') || clean.split('/').any((p) => p == '..')) return null;
    return '$dir${Platform.pathSeparator}${clean.replaceAll('/', Platform.pathSeparator)}';
  }

  Map<String, dynamic> toJson() => {
    'format': avatarFormat,
    'version': 1,
    'id': id,
    'name': name,
    if (still.isNotEmpty) 'still': still,
    'states': states,
    if (dark.isNotEmpty) 'dark': dark,
    if (source.isNotEmpty) 'source': source,
    'created': created.toUtc().toIso8601String(),
  };

  static AvatarPack? fromJson(Map<String, dynamic> j, {String dir = '', bool fromInfinito = false}) {
    if (j['format'] != avatarFormat) return null;
    Map<String, String> m(Object? o) => {
      if (o is Map)
        for (final e in o.entries)
          if (avatarStates.contains(e.key) && e.value is String && (e.value as String).isNotEmpty)
            e.key as String: e.value as String,
    };
    return AvatarPack(
      id: (j['id'] as String?) ?? _base(dir),
      name: (j['name'] as String?) ?? 'Avatar',
      still: (j['still'] as String?) ?? '',
      states: m(j['states']),
      dark: m(j['dark']),
      source: (j['source'] as String?) ?? '',
      created: DateTime.tryParse((j['created'] as String?) ?? ''),
      dir: dir,
      fromInfinito: fromInfinito,
    );
  }
}

/// Reconoce los estados que nombra un archivo: «idle.mp4»,
/// «making-something.mp4», «idle-and-connecting.mp4», «working_dark.mp4»…
/// (la misma regla que `statesFromName` de Infinito).
(List<String>, bool) statesFromName(String name) {
  var n = _base(name).toLowerCase();
  final dot = n.lastIndexOf('.');
  if (dot > 0) n = n.substring(0, dot);
  n = n.replaceAll(RegExp(r'[^a-z0-9]+'), '_');
  final words = n.split('_').toSet();
  final dark = words.contains('dark') || words.contains('night') || words.contains('oscuro');
  final states = <String>[];
  void add(String s) {
    if (!states.contains(s)) states.add(s);
  }

  bool has(List<String> ws) => ws.any((w) => words.contains(w) || (w.length > 6 && n.contains(w)));
  if (has(['milestone', 'levelup', 'level_up', 'celebrate', 'celebration', 'logro']) ||
      (words.contains('level') && words.contains('up'))) {
    add('milestone_level_up');
  }
  if (has(['making', 'something', 'creating', 'creando', 'making_something'])) add('making_something');
  if (has(['working', 'thinking', 'pensando', 'trabajando'])) add('working');
  if (has(['waiting', 'subagents', 'subagent', 'esperando'])) add('waiting_for_subagents');
  if (has(['waking', 'wake', 'wakeup', 'despertando', 'intro'])) add('waking');
  if (has(['connecting', 'conectando'])) add('connecting');
  if (has(['idle', 'reposo', 'loop', 'default'])) add('idle');
  return (states, dark);
}

/// Un archivo de un paquete por importar.
class AvatarFile {
  AvatarFile(this.rel, this.bytes);
  final String rel;
  final Uint8List bytes;
}

String _groupKey(String rel) {
  final dir = _dir(rel);
  if (dir == '.') return '';
  switch (_base(dir).toLowerCase()) {
    case 'animations':
    case 'animaciones':
    case 'states':
    case 'estados':
    case 'clips':
    case 'videos':
    case 'vídeos':
    case 'dark':
    case 'oscuro':
      final d = _dir(dir);
      return d == '.' ? '' : d;
  }
  return dir;
}

bool _isAnimated(Uint8List b) {
  if (b.length > 4 && ascii.decode(b.sublist(0, 4), allowInvalid: true) == 'GIF8') {
    var n = 0;
    for (var i = 0; i + 2 < b.length; i++) {
      if (b[i] == 0x21 && b[i + 1] == 0xF9 && b[i + 2] == 0x04 && ++n > 1) return true;
    }
    return false;
  }
  if (b.length > 30 &&
      ascii.decode(b.sublist(0, 4), allowInvalid: true) == 'RIFF' &&
      ascii.decode(b.sublist(8, 12), allowInvalid: true) == 'WEBP') {
    final head = ascii.decode(b.sublist(0, b.length < 4096 ? b.length : 4096), allowInvalid: true);
    return head.contains('ANIM');
  }
  return false;
}

/// Lee un ZIP de avatares (paquete de Infinito o de la comunidad).
List<AvatarFile> filesFromZip(Uint8List zip) {
  final a = ZipDecoder().decodeBytes(zip);
  final out = <AvatarFile>[];
  var total = 0;
  for (final f in a.files) {
    if (!f.isFile) continue;
    if (f.size > maxAvatarFile) throw const FormatException('Un archivo del paquete pasa de 200 MB');
    total += f.size;
    if (total > maxAvatarTotal) throw const FormatException('El paquete pasa de 1 GB');
    out.add(AvatarFile(f.name, f.readBytes() ?? Uint8List(0)));
  }
  return out;
}

/// Avatares de la app (y, de solo lectura, los de Infinito).
class AvatarStore {
  AvatarStore(this.dirProvider, {this.infinitoDir});

  /// Carpeta `avatares` de Herrero.
  final Future<String> Function() dirProvider;

  /// Carpeta `avatares` de Infinito en este equipo (o null).
  final String? Function()? infinitoDir;

  String get _sep => Platform.pathSeparator;

  Future<Directory> _root() async {
    final d = Directory(await dirProvider());
    await d.create(recursive: true);
    return d;
  }

  /// Todos los avatares: primero los de Herrero, después los de Infinito.
  Future<List<AvatarPack>> list({bool includeInfinito = true}) async {
    final out = <AvatarPack>[...await _scan((await _root()).path, false)];
    final inf = includeInfinito ? infinitoDir?.call() : null;
    if (inf != null) out.addAll(await _scan(inf, true));
    return out;
  }

  Future<List<AvatarPack>> _scan(String root, bool infinito) async {
    final d = Directory(root);
    if (!await d.exists()) return const [];
    final out = <AvatarPack>[];
    await for (final e in d.list(followLinks: false)) {
      if (e is! Directory) continue;
      final a = await _load(e.path, infinito);
      if (a != null) out.add(a);
    }
    out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return out;
  }

  Future<AvatarPack?> _load(String dir, bool infinito) async {
    try {
      final j = jsonDecode(await File('$dir${_sep}avatar.json').readAsString());
      final a = AvatarPack.fromJson(j as Map<String, dynamic>, dir: dir, fromInfinito: infinito);
      if (a != null) a.id = _base(dir);
      return a;
    } catch (_) {
      return null;
    }
  }

  /// Avatar por su clave (`id` o `infinito:id`).
  Future<AvatarPack?> byKey(String key) async {
    if (key.isEmpty) return null;
    if (key.startsWith('infinito:')) {
      final inf = infinitoDir?.call();
      final id = key.substring(9);
      if (inf == null || !_validId(id)) return null;
      return _load('$inf$_sep$id', true);
    }
    if (!_validId(key)) return null;
    return _load('${(await _root()).path}$_sep$key', false);
  }

  static bool _validId(String id) => RegExp(r'^[a-z0-9][a-z0-9_-]{0,63}$').hasMatch(id);

  Future<String> _newId(String name) async {
    var base = name.toLowerCase();
    const from = 'áàäâéèëêíìïîóòöôúùüûñç';
    const to = 'aaaaeeeeiiiioooouuuunc';
    for (var i = 0; i < from.length; i++) {
      base = base.replaceAll(from[i], to[i]);
    }
    base = base.replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');
    if (base.isEmpty) base = 'avatar';
    if (base.length > 40) base = base.substring(0, 40);
    final root = (await _root()).path;
    var id = base;
    for (var n = 2; await Directory('$root$_sep$id').exists(); n++) {
      id = '$base-$n';
    }
    return id;
  }

  Future<void> _save(AvatarPack a) =>
      File('${a.dir}${_sep}avatar.json').writeAsString(const JsonEncoder.withIndent('  ').convert(a.toJson()));

  /// Importa los archivos de un paquete. Un ZIP con varias carpetas da un
  /// avatar por carpeta (como en Infinito).
  Future<List<AvatarPack>> importFiles(List<AvatarFile> files, {String name = ''}) async {
    final groups = <String, List<AvatarFile>>{};
    for (final f in files) {
      final rel = f.rel.replaceAll('\\', '/');
      final base = _base(rel);
      if (base.startsWith('.') || rel.contains('__MACOSX')) continue;
      final e = _ext(base);
      if (!_imageExts.contains(e) && !_clipExts.contains(e) && base != 'avatar.json') continue;
      groups.putIfAbsent(_groupKey(rel), () => []).add(AvatarFile(rel, f.bytes));
    }
    final keys = groups.keys.toList()..sort();
    final out = <AvatarPack>[];
    final errs = <String>[];
    for (final k in keys) {
      var n = name;
      if (n.isEmpty || keys.length > 1) {
        n = k.isEmpty ? name : _base(k);
      }
      if (n.isEmpty) n = 'Avatar';
      try {
        out.add(await _importGroup(groups[k]!, k, n));
      } catch (e) {
        errs.add(k.isEmpty ? '$e' : '$k: $e');
      }
    }
    if (out.isEmpty) {
      throw FormatException(
        errs.isNotEmpty
            ? errs.join('; ')
            : 'No encontré imágenes ni clips de avatar (.webp, .png, .jpg, .gif, .mp4, .webm)',
      );
    }
    return out;
  }

  /// Importa un ZIP.
  Future<List<AvatarPack>> importZip(Uint8List zip, {String name = ''}) => importFiles(filesFromZip(zip), name: name);

  Future<AvatarPack> _importGroup(List<AvatarFile> files, String prefix, String name) async {
    String rel(AvatarFile f) => prefix.isEmpty ? f.rel : f.rel.substring(prefix.length + 1);
    final byRel = {for (final f in files) rel(f): f};
    final a = AvatarPack(id: '', name: name, source: 'importado');
    final man = byRel['avatar.json'];
    AvatarPack? m;
    if (man != null) {
      try {
        m = AvatarPack.fromJson(jsonDecode(utf8.decode(man.bytes)) as Map<String, dynamic>);
      } catch (_) {}
    }
    if (m != null) {
      if (m.name.isNotEmpty) a.name = m.name;
      a.still = m.still;
      a.states.addAll(m.states);
      a.dark.addAll(m.dark);
      if (m.source.isNotEmpty) a.source = m.source;
    } else {
      final stills = <String>[], unnamed = <String>[];
      for (final r in byRel.keys) {
        if (_base(r) == 'avatar.json') continue;
        final e = _ext(r);
        final (states, dark) = statesFromName(r);
        final inClips = r.contains('/');
        final isImage = _imageExts.contains(e) && e != '.gif';
        if (states.isEmpty) {
          if ((isImage && !inClips) || (e == '.gif' && !inClips && r.toLowerCase().contains('avatar'))) {
            stills.add(r);
          } else if (_clipExts.contains(e)) {
            unnamed.add(r);
          }
          continue;
        }
        if (isImage && !inClips && !_isAnimated(byRel[r]!.bytes)) {
          stills.add(r);
          continue;
        }
        for (final s in states) {
          final m2 = dark ? a.dark : a.states;
          final old = m2[s];
          if (old == null || r.length < old.length) m2[s] = r;
        }
      }
      stills.sort();
      unnamed.sort();
      for (final r in stills) {
        final b = _base(r).toLowerCase();
        if (b.contains('avatar') || b.contains('main') || b.contains('still') || b.contains('portrait')) {
          a.still = r;
          break;
        }
      }
      if (a.still.isEmpty && stills.isNotEmpty) a.still = stills.first;
      for (final r in unnamed) {
        for (final s in const ['idle', 'working', 'making_something', 'milestone_level_up', 'waking']) {
          if ((a.states[s] ?? '').isEmpty) {
            a.states[s] = r;
            break;
          }
        }
      }
    }
    if (a.still.isEmpty && a.states.isEmpty) throw const FormatException('no tiene imagen ni clips');
    a.id = await _newId(a.name);
    a.dir = '${(await _root()).path}$_sep${a.id}';
    final dir = Directory(a.dir);
    await Directory('${a.dir}${_sep}animations').create(recursive: true);
    try {
      final copied = <String, String>{};
      Future<String> put(String src, String dst) async {
        if (copied[src] != null) return copied[src]!;
        final f = byRel[src];
        if (f == null) throw FormatException('falta $src');
        final out = '$dst${_ext(src)}';
        await File('${a.dir}$_sep${out.replaceAll('/', _sep)}').writeAsBytes(f.bytes);
        return copied[src] = out;
      }

      if (a.still.isNotEmpty) a.still = await put(a.still, 'avatar');
      for (final (m2, suff) in [(a.states, ''), (a.dark, '-dark')]) {
        // en el orden de Muse: un clip compartido (idle-and-connecting) se llama como el primero
        for (final s in avatarStates.where(m2.containsKey)) {
          m2[s] = await put(m2[s]!, 'animations/${s.replaceAll('_', '-')}$suff');
        }
      }
      // sin imagen fija: el primer fotograma de un GIF sirve (la vista lo decodifica)
      if (a.still.isEmpty) {
        final gif = a.clip('idle');
        if (_ext(gif) == '.gif') a.still = gif;
      }
      await _save(a);
    } catch (_) {
      await dir.delete(recursive: true).catchError((_) => dir);
      rethrow;
    }
    return a;
  }

  /// Crea un avatar con una imagen fija (PNG ya recortado en cuadrado): la
  /// app lo anima en directo con los movimientos de Infinito, sin IA.
  Future<AvatarPack> createFromStill(String name, Uint8List png, {String ext = '.png'}) async {
    final id = await _newId(name.trim().isEmpty ? 'Avatar' : name.trim());
    final a = AvatarPack(
      id: id,
      name: name.trim().isEmpty ? 'Avatar' : name.trim(),
      source: 'creado en Herrero (sin IA)',
    );
    a.dir = '${(await _root()).path}$_sep$id';
    await Directory('${a.dir}${_sep}animations').create(recursive: true);
    a.still = 'avatar$ext';
    await File('${a.dir}$_sep${a.still}').writeAsBytes(png);
    await _save(a);
    return a;
  }

  /// Copia un avatar de Infinito a Herrero (para editarlo o borrarlo aquí).
  Future<AvatarPack> copyFromInfinito(AvatarPack src) async {
    final files = <AvatarFile>[];
    for (final rel in {src.still, ...src.states.values, ...src.dark.values}) {
      final p = src.file(rel);
      if (p != null && await File(p).exists()) files.add(AvatarFile(rel, await File(p).readAsBytes()));
    }
    files.add(AvatarFile('avatar.json', Uint8List.fromList(utf8.encode(jsonEncode(src.toJson())))));
    return (await importFiles(files, name: src.name)).first;
  }

  Future<void> rename(AvatarPack a, String name) async {
    if (a.fromInfinito) throw StateError('Los avatares de Infinito se cambian en Infinito Avatares');
    a.name = name.trim().isEmpty ? a.name : name.trim();
    await _save(a);
  }

  Future<void> delete(AvatarPack a) async {
    if (a.fromInfinito) throw StateError('Los avatares de Infinito se borran en Infinito Avatares');
    final d = Directory(a.dir);
    if (await d.exists()) await d.delete(recursive: true);
  }

  /// Pone un clip propio en un estado (`.gif`, `.webp` animado, `.mp4`…).
  Future<void> setClip(AvatarPack a, String state, String fileName, Uint8List bytes, {bool dark = false}) async {
    if (a.fromInfinito) throw StateError('Cópialo antes a Herrero');
    if (!avatarStates.contains(state)) throw ArgumentError(state);
    final e = _ext(fileName);
    if (!_clipExts.contains(e)) throw const FormatException('Usa .gif, .webp, .mp4 o .webm');
    final rel = 'animations/${state.replaceAll('_', '-')}${dark ? '-dark' : ''}$e';
    await Directory('${a.dir}${_sep}animations').create(recursive: true);
    await File(a.file(rel)!).writeAsBytes(bytes);
    (dark ? a.dark : a.states)[state] = rel;
    await _save(a);
  }

  /// Quita el clip de un estado: pasa a usar el de respaldo.
  Future<void> removeClip(AvatarPack a, String state, {bool dark = false}) async {
    if (a.fromInfinito) throw StateError('Cópialo antes a Herrero');
    final m = dark ? a.dark : a.states;
    final rel = m.remove(state);
    await _save(a);
    final inUse = {a.still, ...a.states.values, ...a.dark.values};
    if (rel != null && !inUse.contains(rel)) {
      final p = a.file(rel);
      if (p != null) await File(p).delete().catchError((_) => File(p));
    }
  }

  /// Exporta el avatar como paquete Muse (.zip) que Infinito importa.
  Future<Uint8List> exportZip(AvatarPack a) async {
    final ar = Archive();
    final seen = <String>{};
    for (final rel in [
      a.still,
      for (final s in avatarStates) ...[a.states[s] ?? '', a.dark[s] ?? ''],
    ]) {
      if (rel.isEmpty || !seen.add(rel)) continue;
      final p = a.file(rel);
      if (p == null || !await File(p).exists()) continue;
      final b = await File(p).readAsBytes();
      ar.add(ArchiveFile(rel, b.length, b)..compression = CompressionType.none);
    }
    final man = utf8.encode(const JsonEncoder.withIndent('  ').convert(a.toJson()));
    ar.add(ArchiveFile('avatar.json', man.length, man));
    return ZipEncoder().encodeBytes(ar);
  }
}

/// Carpeta de avatares de Infinito (junto a su config.json), si existe.
String? infinitoAvatarsDirFrom(String? configPath) {
  if (configPath == null) return null;
  final d = '${_dir(configPath).replaceAll('/', Platform.pathSeparator)}${Platform.pathSeparator}avatares';
  return Directory(d).existsSync() ? d : null;
}

/// Avatar de la IA que tiene elegido Infinito (`avatar_ia` en su config.json).
String? infinitoChosenAvatar(String? configPath) {
  if (configPath == null) return null;
  try {
    final j = jsonDecode(File(configPath).readAsStringSync());
    final id = j is Map ? j['avatar_ia'] : null;
    return id is String && id.isNotEmpty ? id : null;
  } catch (_) {
    return null;
  }
}
