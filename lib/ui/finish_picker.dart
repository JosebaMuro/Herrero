import 'package:material_ui/material_ui.dart';

import '../views/render_view.dart';

Color ralSwatch(RalColor c) => Color(0xFF000000 | c.rgb);

/// Selector del render: acabado/material en una fila y color RAL en otra.
/// Elegir un color sobre un material natural (galvanizado, aluminio…) lo pasa a
/// su versión lacada; «Natural» quita la pintura.
class FinishPicker extends StatelessWidget {
  final Finish finish;
  final ValueChanged<Finish> onChanged;
  const FinishPicker({super.key, required this.finish, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final color = finish.color;
    final favs = [for (final code in ralFavorites) ralByCode(code)!];
    if (color != null && !favs.contains(color)) favs.insert(0, color);
    final small = TextStyle(fontSize: 12, color: cs.onSurfaceVariant);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Row(children: [
        SizedBox(width: 64, child: Text('Acabado', style: small)),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final c in Coating.values)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(c.label),
                    selected: finish.coating == c,
                    onSelected: (_) => onChanged(finish.withCoating(c)),
                  ),
                ),
            ]),
          ),
        ),
      ]),
      const SizedBox(height: 4),
      Row(children: [
        SizedBox(width: 64, child: Text('Color', style: small)),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  label: const Text('Natural'),
                  tooltip: 'Color propio del material, sin pintura',
                  selected: color == null,
                  onSelected: (_) => onChanged(finish.withColor(null)),
                ),
              ),
              for (final c in favs)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: _Swatch(c, selected: c == color, onTap: () => onChanged(finish.withColor(c))),
                ),
              TextButton.icon(
                icon: const Icon(Icons.palette_outlined, size: 18),
                label: const Text('Más RAL…'),
                onPressed: () async {
                  final c = await pickRal(context, current: color);
                  if (c != null) onChanged(finish.withColor(c));
                },
              ),
            ]),
          ),
        ),
      ]),
      Padding(
        padding: const EdgeInsets.only(left: 64, top: 2),
        child: Text(color == null ? '${finish.coating.label} · color natural' : finish.label, style: small),
      ),
    ]);
  }
}

class _Swatch extends StatelessWidget {
  final RalColor c;
  final bool selected;
  final VoidCallback onTap;
  const _Swatch(this.c, {required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Tooltip(
      message: c.label,
      child: InkResponse(
        onTap: onTap,
        radius: 22,
        child: Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: ralSwatch(c),
            shape: BoxShape.circle,
            border: Border.all(color: selected ? cs.primary : cs.outlineVariant, width: selected ? 3 : 1),
          ),
          child: selected
              ? Icon(Icons.check, size: 18, color: c.luminance > 0.5 ? Colors.black : Colors.white)
              : null,
        ),
      ),
    );
  }
}

/// Carta RAL completa con buscador (código o nombre). Un código que no está en
/// la tabla se acepta con un color aproximado de su familia.
Future<RalColor?> pickRal(BuildContext context, {RalColor? current}) {
  return showDialog<RalColor>(
    context: context,
    builder: (ctx) {
      var q = '';
      return StatefulBuilder(builder: (ctx, setState) {
        final typed = ralFromText(q.trim().isEmpty ? '' : (RegExp(r'^\d{4}$').hasMatch(q.trim()) ? 'RAL $q' : q));
        final list = ralColors
            .where((c) => q.isEmpty || '${c.code} ${c.name}'.toLowerCase().contains(q.toLowerCase()))
            .toList();
        if (typed != null && !list.contains(typed)) list.insert(0, typed);
        return AlertDialog(
          title: const Text('Color RAL'),
          content: SizedBox(
            width: 380,
            height: 420,
            child: Column(children: [
              TextField(
                autofocus: true,
                decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search), hintText: 'Código (9005) o nombre (antracita)'),
                onChanged: (v) => setState(() => q = v),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: ListView(children: [
                  for (final c in list)
                    ListTile(
                      dense: true,
                      leading: CircleAvatar(backgroundColor: ralSwatch(c), radius: 14),
                      title: Text(c.label),
                      selected: c == current,
                      onTap: () => Navigator.pop(ctx, c),
                    ),
                ]),
              ),
            ]),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar'))],
        );
      });
    },
  );
}
