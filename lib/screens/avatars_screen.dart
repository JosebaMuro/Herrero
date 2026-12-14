// Ajustes → Avatares animados: el avatar de la IA con paquetes de Infinito
// Avatares (formato Muse). Importar, crear desde una imagen, elegir, ver los
// estados, poner clips propios, exportar y usar los avatares de Infinito.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../avatar/avatar_pack.dart';
import '../avatar/avatar_view.dart';
import '../services/export.dart';

const infinitoAvatarsReleases = 'https://github.com/JosebaMuro/9000-tokens/releases';

class AvatarsScreen extends StatefulWidget {
  const AvatarsScreen({super.key});
  @override
  State<AvatarsScreen> createState() => _AvatarsScreenState();
}

class _AvatarsScreenState extends State<AvatarsScreen> {
  final _app = AppAvatars.instance;
  List<AvatarPack> _all = const [];
  bool _loaded = false;
  String? _busy;
  String _preview = 'idle';

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    List<AvatarPack> all;
    try {
      all = await _app.store.list();
    } catch (_) {
      all = const [];
    }
    await _app.refresh();
    if (mounted) {
      setState(() {
        _all = all;
        _loaded = true;
      });
    }
  }

  void _say(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _run(String label, Future<void> Function() job) async {
    setState(() => _busy = label);
    try {
      await job();
    } catch (e) {
      _say('$e'.replaceFirst('Exception: ', '').replaceFirst('FormatException: ', '').replaceFirst('Bad state: ', ''));
    }
    if (mounted) setState(() => _busy = null);
    await _reload();
  }

  Future<void> _import() async {
    final files = await FilePicker.pickFiles(
      dialogTitle: 'Paquete de avatar (.zip) o la imagen y los clips',
      type: FileType.custom,
      allowedExtensions: const ['zip', 'webp', 'png', 'jpg', 'jpeg', 'gif', 'mp4', 'webm', 'json'],
    );
    if (files.isEmpty) return;
    await _run('Importando…', () async {
      final out = <AvatarPack>[];
      final loose = <AvatarFile>[];
      for (final f in files) {
        final b = await f.readAsBytes();
        if (f.name.toLowerCase().endsWith('.zip')) {
          out.addAll(await _app.store.importZip(b));
        } else {
          loose.add(AvatarFile(f.name, b));
        }
      }
      if (loose.isNotEmpty) out.addAll(await _app.store.importFiles(loose));
      if (out.isNotEmpty && _app.key.isEmpty) await _app.use(out.first.key);
      _say(out.length == 1 ? 'Importado «${out.first.name}».' : 'Importados ${out.length} avatares.');
    });
  }

  Future<String?> _askName(String title, String initial) {
    final c = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          key: const ValueKey('avatar-nombre'),
          controller: c,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Nombre'),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('Aceptar')),
        ],
      ),
    );
  }

  Future<void> _create() async {
    final files = await FilePicker.pickFiles(
      dialogTitle: 'Elige una foto o un dibujo',
      type: FileType.custom,
      allowedExtensions: const ['png', 'jpg', 'jpeg', 'webp', 'gif'],
    );
    if (files.isEmpty || !mounted) return;
    final f = files.first;
    final base = f.name.contains('.') ? f.name.substring(0, f.name.lastIndexOf('.')) : f.name;
    final name = await _askName('Crear avatar', base);
    if (name == null) return;
    await _run('Creando…', () async {
      final png = await squareAvatarPng(await f.readAsBytes());
      final a = await _app.store.createFromStill(name, png);
      if (_app.key.isEmpty) await _app.use(a.key);
      _say('Creado «${a.name}». Se anima solo en cada estado; puedes poner clips propios en «Estados».');
    });
  }

  Future<void> _export(AvatarPack a) async {
    final zip = await _app.store.exportZip(a);
    final path = await saveAndShare(zip, 'avatar-${a.id}.zip', text: 'Avatar «${a.name}» (Infinito Avatares)');
    if (mounted && !(Platform.isAndroid || Platform.isIOS)) _say('Guardado en $path');
  }

  Future<void> _menu(AvatarPack a, String action) async {
    switch (action) {
      case 'use':
        await _app.use(a.key);
        setState(() {});
      case 'states':
        await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => AvatarStatesScreen(pack: a)));
        await _reload();
      case 'rename':
        final n = await _askName('Renombrar', a.name);
        if (n != null) await _run('Guardando…', () => _app.store.rename(a, n));
      case 'export':
        await _run('Exportando…', () => _export(a));
      case 'copy':
        await _run('Copiando…', () async {
          final c = await _app.store.copyFromInfinito(a);
          if (_app.key == a.key) await _app.use(c.key);
          _say('Copiado a Herrero como «${c.name}».');
        });
      case 'delete':
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text('¿Borrar «${a.name}»?'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Borrar')),
            ],
          ),
        );
        if (ok != true) return;
        await _run('Borrando…', () async {
          await _app.store.delete(a);
          if (_app.key == a.key) await _app.use('');
        });
    }
  }

  Widget _tile(AvatarPack a) {
    final selected = _app.key == a.key;
    final clips = {...a.states.keys, ...a.dark.keys}.length;
    return ListTile(
      key: ValueKey('avatar-${a.key}'),
      leading: AnimatedAvatar(pack: a, state: selected ? _preview : 'idle', size: 48),
      title: Text(a.name),
      subtitle: Text(
        [
          if (a.fromInfinito) 'de Infinito',
          clips == 0 ? 'imagen animada por Herrero' : '$clips ${clips == 1 ? 'clip' : 'clips'}',
          if (a.source.isNotEmpty && !a.fromInfinito) a.source,
        ].join(' · '),
      ),
      selected: selected,
      onTap: () => _menu(a, 'use'),
      trailing: PopupMenuButton<String>(
        tooltip: 'Opciones',
        onSelected: (v) => _menu(a, v),
        itemBuilder: (_) => [
          const PopupMenuItem(value: 'use', child: Text('Usar para la IA')),
          const PopupMenuItem(value: 'states', child: Text('Estados y clips')),
          const PopupMenuItem(value: 'export', child: Text('Exportar (.zip para Infinito)')),
          if (a.fromInfinito)
            const PopupMenuItem(value: 'copy', child: Text('Copiar a Herrero'))
          else ...[
            const PopupMenuItem(value: 'rename', child: Text('Renombrar')),
            const PopupMenuItem(value: 'delete', child: Text('Borrar')),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final own = _all.where((a) => !a.fromInfinito).toList();
    final inf = _all.where((a) => a.fromInfinito).toList();
    final hasInfinito = inf.isNotEmpty;
    return Scaffold(
      appBar: AppBar(title: const Text('Avatares animados')),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            ValueListenableBuilder<AvatarPack?>(
                              valueListenable: _app.chosen,
                              builder: (_, p, _) => AnimatedAvatar(pack: p, state: _preview, size: 96),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  ValueListenableBuilder<AvatarPack?>(
                                    valueListenable: _app.chosen,
                                    builder: (_, p, _) => Text(p?.name ?? 'Herrero (de serie)', style: t.titleMedium),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'El avatar de la IA cambia con lo que hace Herrero: pensando mientras lee tu petición, '
                                    'creando algo con la foto IA o al leer un plano, conectando al arrancar FreeLLMAPI y '
                                    '¡hecho! al terminar. Usa los paquetes de Infinito Avatares (formato Muse).',
                                    style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final s in avatarStates)
                              ChoiceChip(
                                label: Text(avatarStateLabel[s]!),
                                selected: _preview == s,
                                onSelected: (_) => setState(() => _preview = s),
                              ),
                          ],
                        ),
                        ValueListenableBuilder<bool>(
                          valueListenable: _app.enabled,
                          builder: (_, on, _) => SwitchListTile(
                            key: const ValueKey('avatar-mostrar'),
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Mostrar el avatar de la IA'),
                            value: on,
                            onChanged: (v) => _app.setEnabled(v),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (_busy != null) ...[const SizedBox(height: 8), LinearProgressIndicator(), Text(_busy!)],
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      key: const ValueKey('avatar-importar'),
                      onPressed: _busy == null ? _import : null,
                      icon: const Icon(Icons.file_open_outlined),
                      label: const Text('Importar paquete'),
                    ),
                    OutlinedButton.icon(
                      key: const ValueKey('avatar-crear'),
                      onPressed: _busy == null ? _create : null,
                      icon: const Icon(Icons.add_photo_alternate_outlined),
                      label: const Text('Crear desde una imagen'),
                    ),
                    TextButton.icon(
                      onPressed: () =>
                          launchUrl(Uri.parse(infinitoAvatarsReleases), mode: LaunchMode.externalApplication),
                      icon: const Icon(Icons.open_in_new),
                      label: const Text('Infinito Avatares (editor con clips y poses IA)'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Card(
                  child: Column(
                    children: [
                      ListTile(
                        key: const ValueKey('avatar-serie'),
                        leading: AnimatedAvatar(pack: null, state: _app.key.isEmpty ? _preview : 'idle', size: 48),
                        title: const Text('Herrero (de serie)'),
                        subtitle: const Text('Un herrero con casco, animado en cada estado'),
                        selected: _app.key.isEmpty,
                        onTap: () async {
                          await _app.use('');
                          setState(() {});
                        },
                      ),
                      if (hasInfinito)
                        ListTile(
                          key: const ValueKey('avatar-infinito'),
                          leading: const Icon(Icons.all_inclusive, size: 40),
                          title: const Text('El mismo que Infinito'),
                          subtitle: const Text('Sigue al avatar de la IA que elijas en Infinito'),
                          selected: _app.key == 'infinito',
                          onTap: () async {
                            await _app.use('infinito');
                            setState(() {});
                          },
                        ),
                      for (final a in own) _tile(a),
                    ],
                  ),
                ),
                if (hasInfinito) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 12, 4, 4),
                    child: Text('Avatares de Infinito en este equipo', style: t.titleSmall),
                  ),
                  Card(child: Column(children: [for (final a in inf) _tile(a)])),
                ],
                if (own.isEmpty && !hasInfinito)
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(
                      'Aún no tienes avatares. Importa un paquete (.zip exportado por Infinito Avatares o uno de la '
                      'comunidad con idle.mp4, working.gif…) o crea uno con una foto.',
                      style: t.bodySmall,
                    ),
                  ),
              ],
            ),
    );
  }
}

/// Estados de un avatar: ver cada uno, poner un clip propio o quitarlo.
class AvatarStatesScreen extends StatefulWidget {
  const AvatarStatesScreen({super.key, required this.pack});
  final AvatarPack pack;
  @override
  State<AvatarStatesScreen> createState() => _AvatarStatesScreenState();
}

class _AvatarStatesScreenState extends State<AvatarStatesScreen> {
  AvatarPack get a => widget.pack;
  final _store = AppAvatars.instance.store;

  Future<void> _setClip(String s, {bool dark = false}) async {
    final files = await FilePicker.pickFiles(
      dialogTitle: 'Clip para «${avatarStateLabel[s]}»',
      type: FileType.custom,
      allowedExtensions: const ['gif', 'webp', 'mp4', 'webm'],
    );
    if (files.isEmpty) return;
    try {
      await _store.setClip(a, s, files.first.name, await files.first.readAsBytes(), dark: dark);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
    await AppAvatars.instance.refresh();
    if (mounted) setState(() {});
  }

  Future<void> _remove(String s, {bool dark = false}) async {
    await _store.removeClip(a, s, dark: dark);
    await AppAvatars.instance.refresh();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(a.name)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          Text(
            a.fromInfinito
                ? 'Avatar de Infinito: aquí solo se ve. Para cambiarlo, cópialo a Herrero o ábrelo en Infinito Avatares.'
                : 'Los GIF y WebP animados se ven tal cual. Los vídeos (MP4, WebM) se guardan para exportarlos a '
                      'Infinito y la app enseña la imagen fija con el movimiento del estado. Sin clip, usa el de respaldo '
                      '(como Muse) o anima la imagen.',
            style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 8),
          for (final s in avatarStates)
            Card(
              child: ListTile(
                leading: AnimatedAvatar(pack: a, state: s, size: 56),
                title: Text(avatarStateLabel[s]!),
                subtitle: Text(
                  (a.states[s] ?? '').isNotEmpty
                      ? '${a.states[s]}${(a.dark[s] ?? '').isNotEmpty ? ' · oscuro: ${a.dark[s]}' : ''}'
                      : (a.clip(s).isEmpty ? 'imagen animada' : 'usa ${a.clip(s)}'),
                ),
                trailing: a.fromInfinito
                    ? null
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'Poner un clip',
                            icon: const Icon(Icons.add),
                            onPressed: () => _setClip(s),
                          ),
                          if ((a.states[s] ?? '').isNotEmpty)
                            IconButton(
                              tooltip: 'Quitar el clip',
                              icon: const Icon(Icons.remove_circle_outline),
                              onPressed: () => _remove(s),
                            ),
                        ],
                      ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Recorta la imagen en un cuadrado (en retratos, centrado algo arriba, como
/// Infinito) de 480 px como mucho y la devuelve en PNG.
Future<Uint8List> squareAvatarPng(Uint8List bytes, {int maxSide = 480}) async {
  final codec = await ui.instantiateImageCodec(bytes);
  final img = (await codec.getNextFrame()).image;
  final w = img.width.toDouble(), h = img.height.toDouble();
  final side = w < h ? w : h;
  final left = (w - side) / 2;
  final top = h > w ? (h - side) * .3 : (h - side) / 2;
  final out = side > maxSide ? maxSide.toDouble() : side;
  final rec = ui.PictureRecorder();
  ui.Canvas(rec).drawImageRect(
    img,
    ui.Rect.fromLTWH(left, top, side, side),
    ui.Rect.fromLTWH(0, 0, out, out),
    ui.Paint()..filterQuality = ui.FilterQuality.high,
  );
  final pic = await rec.endRecording().toImage(out.round(), out.round());
  final data = await pic.toByteData(format: ui.ImageByteFormat.png);
  img.dispose();
  pic.dispose();
  return data!.buffer.asUint8List();
}
