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
//
// Desde Infinito Avatares 1.10.0.a el manifiesto puede traer estados propios
// (`custom_states`: escenas, situaciones, estados de ánimo y sentimientos, con
// su clip `animations/x-<id>.<ext>` y su pose `poses/<id>.png`) y desde 1.12.0.a
// los puntos de la cara (`face`: ojos y boca) para parpadear y mover los labios.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'avatar_motion.dart';

/// Versión del formato y de la compatibilidad con Infinito Avatares.
const avatarFormat = 'muse-avatar';
const infinitoAvatarsVersion = '1.13.0.b';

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

/// Tipos de estado propio (Infinito Avatares 1.10.0.a).
const customKinds = {
  'animo': 'Estado de ánimo',
  'sentimiento': 'Sentimiento',
  'situacion': 'Situación',
  'escena': 'Escena',
};

final _customIdRe = RegExp(r'^[a-z0-9][a-z0-9-]{0,40}$');
bool validCustomId(String id) => _customIdRe.hasMatch(id);

/// Escena, situación, estado de ánimo o sentimiento propio de un avatar,
/// además de los siete estados de Muse. Su nombre de estado es `x-<id>`.
class CustomState {
  CustomState({
    required this.id,
    required this.name,
    this.kind = 'animo',
    this.description = '',
    this.action = '',
    this.motion = 'calma',
    List<String>? triggers,
    this.clip = '',
    this.pose = '',
  }) : triggers = triggers ?? [];

  String id;
  String name;
  String kind;
  String description;

  /// Acción que representa (el prompt con que Infinito dibuja la pose).
  String action;

  /// Clave de [customMotions].
  String motion;

  /// Palabras que lo activan.
  List<String> triggers;

  /// Clip (`animations/x-<id>.<ext>`) o vacío: entonces se anima la pose o la
  /// imagen fija con [motion].
  String clip;

  /// Imagen de la pose dibujada por la IA (`poses/<id>.png`) o vacío.
  String pose;

  String get state => 'x-$id';

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'kind': kind,
    if (description.isNotEmpty) 'description': description,
    if (action.isNotEmpty) 'action': action,
    'motion': motion,
    if (triggers.isNotEmpty) 'triggers': triggers,
    if (clip.isNotEmpty) 'clip': clip,
    if (pose.isNotEmpty) 'pose': pose,
  };

  static CustomState? fromJson(Object? o) {
    if (o is! Map) return null;
    final id = o['id'];
    if (id is! String || !validCustomId(id)) return null;
    String s(String k) => o[k] is String ? o[k] as String : '';
    return CustomState(
      id: id,
      name: s('name').isEmpty ? id : s('name'),
      kind: customKinds.containsKey(s('kind')) ? s('kind') : 'animo',
      description: s('description'),
      action: s('action'),
      motion: s('motion').isEmpty ? 'calma' : s('motion'),
      triggers: [
        if (o['triggers'] is List)
          for (final t in o['triggers'] as List)
            if (t is String && t.trim().isNotEmpty) t,
      ],
      clip: s('clip'),
      pose: s('pose'),
    );
  }
}

/// Palabras clave de un estado propio: en minúsculas, sin repetir, de 3
/// letras o más, 20 como mucho, y el nombre también (como `cleanTriggers`).
List<String> cleanTriggers(List<String> l, String name) {
  final seen = <String>{};
  final out = <String>[];
  for (var w in [...l, name]) {
    w = w.trim().toLowerCase();
    if (w.runes.length < 3 || !seen.add(w) || out.length >= 20) continue;
    out.add(w.runes.length > 40 ? String.fromCharCodes(w.runes.take(40)) : w);
  }
  return out;
}

/// Ojos y boca del avatar, en fracciones del cuadrado de la imagen fija
/// (Infinito Avatares 1.12.0.a, `face` en avatar.json).
class FaceMarks {
  const FaceMarks({
    required this.lx,
    required this.ly,
    required this.rx,
    required this.ry,
    required this.mx,
    required this.my,
    this.source = 'manual',
  });

  final double lx, ly, rx, ry, mx, my;

  /// `detectada` (Infinito la busca sola) o `manual`.
  final String source;

  /// Distancia entre los ojos.
  double get iod => math.sqrt((rx - lx) * (rx - lx) + (ry - ly) * (ry - ly));

  bool get valid {
    for (final v in [lx, ly, rx, ry, mx, my]) {
      if (v.isNaN || v < 0 || v > 1) return false;
    }
    final d = iod;
    return d > .03 && d < .8 && my > math.min(ly, ry);
  }

  Map<String, dynamic> toJson() => {'lx': lx, 'ly': ly, 'rx': rx, 'ry': ry, 'mx': mx, 'my': my, 'source': source};

  static FaceMarks? fromJson(Object? o) {
    if (o is! Map) return null;
    double? d(String k) => o[k] is num ? (o[k] as num).toDouble() : null;
    final v = [d('lx'), d('ly'), d('rx'), d('ry'), d('mx'), d('my')];
    if (v.contains(null)) return null;
    final f = FaceMarks(
      lx: v[0]!,
      ly: v[1]!,
      rx: v[2]!,
      ry: v[3]!,
      mx: v[4]!,
      my: v[5]!,
      source: o['source'] is String ? o['source'] as String : 'manual',
    );
    return f.valid ? f : null;
  }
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
    List<CustomState>? custom,
    this.face,
    this.faceChecked = false,
    this.rev = 0,
    Map<String, dynamic>? extra,
  }) : states = states ?? {},
       dark = dark ?? {},
       custom = custom ?? [],
       extra = extra ?? {},
       created = created ?? DateTime.now().toUtc();

  String id;
  String name;
  String still;
  final Map<String, String> states;
  final Map<String, String> dark;
  String source;
  DateTime created;

  /// Estados propios (`custom_states`, Infinito Avatares 1.10.0.a).
  final List<CustomState> custom;

  /// Ojos y boca (`face`, Infinito Avatares 1.12.0.a) o null.
  FaceMarks? face;

  /// Infinito ya buscó la cara (aunque no la encontrara).
  bool faceChecked;

  /// Cambia cada vez que Infinito lo guarda.
  int rev;

  /// Campos del manifiesto que Herrero no usa: se conservan al guardar y al
  /// exportar para no perder nada de versiones nuevas de Infinito.
  final Map<String, dynamic> extra;

  /// Carpeta del avatar (no se guarda en el manifiesto).
  String dir;

  /// Está en la carpeta de Infinito: se usa tal cual, sin copiarlo.
  bool fromInfinito;

  /// Clave única para elegirlo: `infinito:<id>` si es de Infinito.
  String get key => fromInfinito ? 'infinito:$id' : id;

  /// Clip del estado con los respaldos de Muse; vacío si no hay ninguno
  /// (entonces se usa la imagen fija).
  String clip(String state, {bool darkMode = false}) {
    if (state.startsWith('x-')) return customState(state)?.clip ?? '';
    final seen = <String>{};
    var s = state;
    while (s.isNotEmpty && seen.add(s)) {
      if (darkMode && (dark[s] ?? '').isNotEmpty) return dark[s]!;
      if ((states[s] ?? '').isNotEmpty) return states[s]!;
      s = avatarFallback[s] ?? '';
    }
    return '';
  }

  /// Estado propio por su nombre de estado (`x-<id>`) o null.
  CustomState? customState(String state) {
    if (!state.startsWith('x-')) return null;
    final id = state.substring(2);
    for (final c in custom) {
      if (c.id == id) return c;
    }
    return null;
  }

  /// Todos los archivos que usa el avatar.
  Set<String> get files => {
    still,
    ...states.values,
    ...dark.values,
    for (final c in custom) ...[c.clip, c.pose],
  }..remove('');

  /// Ruta absoluta de un archivo del avatar, sin salir nunca de su carpeta.
  String? file(String rel) {
    if (rel.isEmpty || dir.isEmpty) return null;
    final clean = rel.replaceAll('\\', '/');
    if (clean.startsWith('/') || clean.contains(':') || clean.split('/').any((p) => p == '..')) return null;
    return '$dir${Platform.pathSeparator}${clean.replaceAll('/', Platform.pathSeparator)}';
  }

  static const _known = {
    'format', 'version', 'id', 'name', 'still', 'states', 'dark', 'source', 'created', //
    'rev', 'custom_states', 'face', 'face_checked',
  };

  Map<String, dynamic> toJson() => {
    ...extra,
    'format': avatarFormat,
    'version': 1,
    'id': id,
    'name': name,
    if (still.isNotEmpty) 'still': still,
    'states': states,
    if (dark.isNotEmpty) 'dark': dark,
    if (source.isNotEmpty) 'source': source,
    'created': created.toUtc().toIso8601String(),
    if (rev != 0) 'rev': rev,
    if (custom.isNotEmpty) 'custom_states': [for (final c in custom) c.toJson()],
    if (face != null) 'face': face!.toJson(),
    if (faceChecked) 'face_checked': true,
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
      custom: [
        if (j['custom_states'] is List)
          for (final c in j['custom_states'] as List) ?CustomState.fromJson(c),
      ],
      face: FaceMarks.fromJson(j['face']),
      faceChecked: j['face_checked'] == true,
      rev: j['rev'] is num ? (j['rev'] as num).toInt() : 0,
      extra: {
        for (final e in j.entries)
          if (!_known.contains(e.key)) e.key: e.value,
      },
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

/// Quita tildes y eñes (como `asciiFold` de Infinito).
String asciiFold(String s) {
  const from = 'áàäâéèëêíìïîóòöôúùüûñçÁÀÄÂÉÈËÊÍÌÏÎÓÒÖÔÚÙÜÛÑÇ';
  const to = 'aaaaeeeeiiiioooouuuuncaaaaeeeeiiiioooouuuunc';
  final b = StringBuffer();
  for (final ch in s.split('')) {
    final i = from.indexOf(ch);
    b.write(i < 0 ? ch : to[i]);
  }
  return b.toString();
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
    case 'poses':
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

  static String _slug(String name, int max) {
    var base = asciiFold(name.toLowerCase());
    base = base.replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');
    if (base.length > max) base = base.substring(0, max).replaceAll(RegExp(r'-+$'), '');
    return base;
  }

  Future<String> _newId(String name) async {
    var base = _slug(name, 40);
    if (base.isEmpty) base = 'avatar';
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
      // estados propios cuyo clip viene en el paquete (o sin clip: se animan)
      for (final c in m.custom) {
        if (c.clip.isNotEmpty && !byRel.containsKey(c.clip)) continue;
        if (c.pose.isNotEmpty && !byRel.containsKey(c.pose)) c.pose = '';
        if (a.custom.any((o) => o.id == c.id)) continue;
        a.custom.add(c);
      }
      // Herrero no detecta caras: se queda con la del paquete
      a.face = m.face;
      a.faceChecked = m.faceChecked;
      a.rev = m.rev;
      a.extra.addAll(m.extra);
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
      for (final c in a.custom) {
        if (c.clip.isNotEmpty) c.clip = await put(c.clip, 'animations/x-${c.id}');
        if (c.pose.isNotEmpty) {
          await Directory('${a.dir}${_sep}poses').create(recursive: true);
          c.pose = await put(c.pose, 'poses/${c.id}');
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
    for (final rel in src.files) {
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
    if (rel != null && !a.files.contains(rel)) {
      final p = a.file(rel);
      if (p != null) await File(p).delete().catchError((_) => File(p));
    }
  }

  /// Crea o cambia un estado propio sin IA (la app lo anima con su
  /// movimiento; la pose con IA se hace en Infinito Avatares). [motion] vacío
  /// o `auto`: el que mejor encaje con el nombre, la descripción y la acción.
  Future<CustomState> saveCustom(
    AvatarPack a, {
    String id = '',
    required String name,
    String kind = 'animo',
    String description = '',
    String action = '',
    String motion = 'auto',
    List<String> triggers = const [],
  }) async {
    if (a.fromInfinito) throw StateError('Cópialo antes a Herrero');
    name = name.trim();
    if (name.isEmpty) throw const FormatException('Ponle un nombre');
    if (!customKinds.containsKey(kind)) kind = 'animo';
    var c = id.isEmpty ? null : a.customState('x-$id');
    if (id.isNotEmpty && c == null) throw FormatException('No existe el estado $id');
    if (c == null) {
      var base = _slug(name, 30);
      if (base.isEmpty) base = 'estado';
      var nid = base;
      for (var n = 2; a.customState('x-$nid') != null; n++) {
        nid = '$base-$n';
      }
      c = CustomState(id: nid, name: name);
      a.custom.add(c);
    }
    c
      ..name = name
      ..kind = kind
      ..description = description.trim()
      ..action = action.trim()
      ..motion = customMotionIds.contains(motion) ? motion : guessCustomMotion(kind, '$name $description $action')
      ..triggers = cleanTriggers(triggers, name);
    await _save(a);
    return c;
  }

  /// Borra un estado propio y sus archivos.
  Future<void> removeCustom(AvatarPack a, String id) async {
    if (a.fromInfinito) throw StateError('Cópialo antes a Herrero');
    final c = a.customState('x-$id');
    if (c == null) return;
    a.custom.remove(c);
    await _save(a);
    for (final rel in [c.clip, c.pose]) {
      if (rel.isEmpty || a.files.contains(rel)) continue;
      final p = a.file(rel);
      if (p != null) await File(p).delete().catchError((_) => File(p));
    }
  }

  /// Pone un clip propio en un estado propio.
  Future<void> setCustomClip(AvatarPack a, String id, String fileName, Uint8List bytes) async {
    if (a.fromInfinito) throw StateError('Cópialo antes a Herrero');
    final c = a.customState('x-$id');
    if (c == null) throw FormatException('No existe el estado $id');
    final e = _ext(fileName);
    if (!_clipExts.contains(e)) throw const FormatException('Usa .gif, .webp, .mp4 o .webm');
    final rel = 'animations/x-$id$e';
    await Directory('${a.dir}${_sep}animations').create(recursive: true);
    final old = c.clip;
    await File(a.file(rel)!).writeAsBytes(bytes);
    c.clip = rel;
    await _save(a);
    if (old.isNotEmpty && old != rel && !a.files.contains(old)) {
      final p = a.file(old);
      if (p != null) await File(p).delete().catchError((_) => File(p));
    }
  }

  /// Marca a mano los ojos y la boca (o los quita con null).
  Future<void> setFace(AvatarPack a, FaceMarks? f) async {
    if (a.fromInfinito) throw StateError('Cópialo antes a Herrero');
    if (f != null && !f.valid) throw const FormatException('Marca los dos ojos y, debajo, la boca');
    a.face = f;
    a.faceChecked = true;
    await _save(a);
  }

  /// Exporta el avatar como paquete Muse (.zip) que Infinito importa.
  Future<Uint8List> exportZip(AvatarPack a) async {
    final ar = Archive();
    final seen = <String>{};
    for (final rel in [
      a.still,
      for (final s in avatarStates) ...[a.states[s] ?? '', a.dark[s] ?? ''],
      for (final c in a.custom) ...[c.clip, c.pose],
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

/// Estado propio (`x-<id>`) cuyas palabras clave salen más en [text], o ''
/// (como `avMood` de Infinito: palabras enteras o comienzos de palabra, sin
/// tildes). Herrero anima también los que no tienen clip.
String moodState(AvatarPack? a, String text) {
  if (a == null || text.isEmpty || a.custom.isEmpty) return '';
  String norm(String s) => asciiFold(s.toLowerCase()).replaceAll(RegExp(r'[^a-z0-9ñ]+'), ' ');
  final t = ' ${norm(text)} ';
  var best = '';
  var bn = 0;
  for (final c in a.custom) {
    var n = 0;
    for (final w in c.triggers.isEmpty ? [c.name] : c.triggers) {
      final k = norm(w).trim();
      if (k.isNotEmpty && t.contains(' $k')) n++;
    }
    if (n > bn) {
      bn = n;
      best = c.state;
    }
  }
  return best;
}
