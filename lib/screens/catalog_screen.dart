import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../engine/catalog.dart';
import '../engine/formacion.dart';
import '../engine/material_catalog.dart';
import '../engine/model.dart';
import '../engine/normativa.dart';
import '../engine/parser.dart';
import '../engine/profiles.dart';
import '../engine/steel_sections.dart';
import '../engine/vocabulary.dart';

/// Consulta de lo que la app entiende: tipologías, materiales y vocabulario.
class CatalogScreen extends StatelessWidget {
  /// Si se indica, al tocar un ejemplo se devuelve ese texto a la pantalla anterior.
  const CatalogScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 6,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Qué entiende Herrero'),
          bottom: const TabBar(isScrollable: true, tabAlignment: TabAlignment.center, tabs: [
            Tab(text: 'Estructuras', icon: Icon(Icons.foundation)),
            Tab(text: 'Materiales', icon: Icon(Icons.layers)),
            Tab(text: 'Perfiles', icon: Icon(Icons.view_column)),
            Tab(text: 'Vocabulario', icon: Icon(Icons.menu_book)),
            Tab(text: 'Normativa', icon: Icon(Icons.gavel)),
            Tab(text: 'Formación', icon: Icon(Icons.school)),
          ]),
        ),
        body: const TabBarView(children: [_Typologies(), _Materials(), _Sections(), _Glossary(), _Norms(), _Training()]),
      ),
    );
  }
}

class _Typologies extends StatelessWidget {
  const _Typologies();
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ListView(padding: const EdgeInsets.all(12), children: [
      for (final t in typologies)
        Card(
          child: ExpansionTile(
            title: Text(t.type.label, style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text(t.description, maxLines: 2, overflow: TextOverflow.ellipsis),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(t.description),
              const SizedBox(height: 8),
              Text('Calcula', style: TextStyle(color: cs.primary, fontWeight: FontWeight.w600)),
              for (final c in t.computes) Text('•  $c'),
              const SizedBox(height: 8),
              Text('Datos que conviene indicar', style: TextStyle(color: cs.primary, fontWeight: FontWeight.w600)),
              Text(t.data),
              const SizedBox(height: 8),
              Text('Normativa', style: TextStyle(color: cs.primary, fontWeight: FontWeight.w600)),
              Text(t.norm),
              const SizedBox(height: 8),
              Text('También se reconoce como', style: TextStyle(color: cs.primary, fontWeight: FontWeight.w600)),
              Text(t.keywords.keys.take(24).join(', '), style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12)),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(color: cs.surfaceContainerHighest, borderRadius: BorderRadius.circular(6)),
                child: SelectableText('Ejemplo: ${t.example}', style: const TextStyle(fontStyle: FontStyle.italic)),
              ),
            ],
          ),
        ),
    ]);
  }
}

class _Materials extends StatefulWidget {
  const _Materials();
  @override
  State<_Materials> createState() => _MaterialsState();
}

class _MaterialsState extends State<_Materials> {
  String _q = '';
  static String _n(double v) => v.toStringAsFixed(v % 1 == 0 ? 0 : 1).replaceAll('.', ',');

  bool _hit(BuildMaterial m, String q) =>
      q.isEmpty ||
      normalize(m.name).contains(q) ||
      normalize(m.description).contains(q) ||
      m.aka.any((a) => a.contains(q)) ||
      m.uses.any((u) => normalize(u).contains(q));

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final q = normalize(_q.trim());
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
        child: TextField(
          decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search), hintText: 'Buscar material (calaminón, llanta, policarbonato…)'),
          onChanged: (v) => setState(() => _q = v),
        ),
      ),
      Expanded(
        child: ListView(padding: const EdgeInsets.all(12), children: [
          if (q.isEmpty) ...[
            Text('Por defecto se usa S275JR. Escribe el material en la descripción (p. ej. «en S355», «inox 316», '
                '«aluminio», «corten») o pon perfiles por partes: «pilares HEB 220, correas de tubo, tirantes de redondo 16».',
                style: TextStyle(color: cs.onSurfaceVariant)),
            const SizedBox(height: 8),
            for (final g in allGrades)
              Card(
                child: ListTile(
                  title: Text('${g.name}  ·  ${g.norm}', style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text('${g.description}\n'
                      'fy ${_n(g.fy)} · fu ${_n(g.fu)} N/mm² · E ${_n(g.e / 1000)} GPa · ${_n(g.density)} kg/m³\n'
                      'Soldadura: ${g.weld}\n${g.bolts}'),
                  isThreeLine: true,
                ),
              ),
            const SizedBox(height: 8),
            Text('Los materiales de esta lista se entienden en la descripción por cualquiera de sus nombres, '
                'dan el peso propio al cálculo y el aspecto al render y a la foto IA.',
                style: TextStyle(color: cs.onSurfaceVariant)),
          ],
          for (final g in MatGroup.values)
            if (materialCatalog.any((m) => m.group == g && _hit(m, q))) ...[
              Padding(
                padding: const EdgeInsets.only(top: 12, bottom: 4),
                child: Text(g.label, style: TextStyle(color: cs.primary, fontWeight: FontWeight.w700)),
              ),
              for (final m in materialCatalog.where((m) => m.group == g && _hit(m, q)))
                Card(
                  child: ExpansionTile(
                    leading: m.look == null
                        ? Icon(Icons.straighten, color: cs.primary)
                        : Container(
                            width: 28,
                            height: 28,
                            decoration: BoxDecoration(
                              color: Color(m.look!.argb).withValues(alpha: m.look!.alpha.clamp(0.35, 1.0)),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: cs.outlineVariant),
                            ),
                          ),
                    title: Text(m.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text(m.description, maxLines: 2, overflow: TextOverflow.ellipsis),
                    childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    expandedCrossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(m.description),
                      if (m.uses.isNotEmpty) Text('\nUsos: ${m.uses.join(', ')}.'),
                      if (m.sizesText.isNotEmpty) Text('Medidas: ${m.sizesText}'),
                      if (m.weight.isNotEmpty) Text('Peso: ${m.weight}.'),
                      Text('En la ficha: ${m.group.fichaField}.'),
                      Text('También se entiende: ${m.aka.join(', ')}.', style: TextStyle(color: cs.onSurfaceVariant)),
                    ],
                  ),
                ),
            ],
        ]),
      ),
    ]);
  }
}

/// Prontuario: todas las series de perfiles con sus propiedades.
class _Sections extends StatefulWidget {
  const _Sections();
  @override
  State<_Sections> createState() => _SectionsState();
}

class _SectionsState extends State<_Sections> {
  String _q = '';
  String? _group;
  static String _f(double v, [int d = 1]) => v.toStringAsFixed(v >= 1000 ? 0 : d).replaceAll('.', ',');
  static String _sq(String s) => s.replaceAll(' ', '');

  /// La serie se llama así (título, nombre o alguna de sus formas de decirlo).
  bool _seriesHit(SectionSeries s, String q) =>
      normalize(s.title).contains(q) || s.aka.any((a) => a.contains(q)) || s.id == q;

  /// El perfil tiene esa designación o esas medidas («hea 200», «80x40», «48.3»).
  bool _profileHit(SteelProfile p, String q) => _sq(normalize(p.name)).contains(_sq(q));

  String _line(SteelProfile p) =>
      '${p.name}  ·  ${_f(p.kgm, p.kgm < 1 ? 2 : 1)} kg/m · A ${_f(p.area, p.area < 1 ? 2 : 1)} · Iy ${_f(p.iy, p.iy < 1 ? 2 : 1)} · '
      'Iz ${_f(p.iz, p.iz < 1 ? 2 : 1)} · Wpl ${_f(p.wply, p.wply < 1 ? 2 : 1)}';

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final q = normalize(_q.trim());
    const mono = TextStyle(fontFeatures: [FontFeature.tabularFigures()], fontSize: 12.5);
    final inGroup = sectionSeries.where((s) => _group == null || s.group == _group).toList();
    final list = inGroup
        .where((s) => q.isEmpty || _seriesHit(s, q) || s.profiles.any((p) => _profileHit(p, q)))
        .toList();
    // búsqueda por designación o medidas: las coincidencias, a la vista
    final byName = q.isNotEmpty && !inGroup.any((s) => _seriesHit(s, q));
    final hits = <SteelProfile>[];
    if (byName) {
      final seen = <String>{};
      for (final s in list) {
        for (final p in s.profiles) {
          if (_profileHit(p, q) && seen.add(p.name)) hits.add(p);
        }
      }
    }
    final showGratings = (_group == null || _group == 'otros') &&
        (q.isEmpty || RegExp('tramex|rejilla|paso|peldano|lagrimada|estriada').hasMatch(q));
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
        child: TextField(
          decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search), hintText: 'Buscar perfil (HEA 200, UPE, correa Z, 80x40…)'),
          onChanged: (v) => setState(() => _q = v),
        ),
      ),
      SizedBox(
        height: 44,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
          for (final (id, label) in [(null, 'Todos'), ...sectionGroups.map((g) => (g.$1 as String?, g.$2))])
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(
                label: Text(label),
                selected: _group == id,
                onSelected: (_) => setState(() => _group = id),
              ),
            ),
        ]),
      ),
      Expanded(
        child: ListView(padding: const EdgeInsets.all(12), children: [
          if (q.isEmpty)
            Text('${allProfiles.length} perfiles en ${sectionSeries.length} series. Pídelos por su nombre en la descripción '
                '(«pilares HEA 240», «correas Z 200x70x20x2,5», «zancas UPE 200», «tubo de 1 1/2 pulgadas») y la app los calcula. '
                'A cm² · Iy, Iz cm⁴ · Wpl,y cm³ · peso kg/m.',
                style: TextStyle(color: cs.onSurfaceVariant)),
          if (q.isNotEmpty && list.isEmpty && !showGratings)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text('No hay ningún perfil que se llame así${_group == null ? '' : ' en este grupo'}. '
                  'Prueba con la serie (IPE, tubo, angular…) o con las medidas (80x40).'),
            ),
          if (hits.isNotEmpty)
            Card(
              color: cs.secondaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${hits.length} ${hits.length == 1 ? 'perfil coincide' : 'perfiles coinciden'}',
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  for (final p in hits.take(40)) Text(_line(p), style: mono),
                  if (hits.length > 40)
                    Text('… y ${hits.length - 40} más: abre la serie o afina la búsqueda.',
                        style: TextStyle(color: cs.onSurfaceVariant)),
                ]),
              ),
            ),
          for (final s in list)
            Card(
              child: ExpansionTile(
                title: Text(s.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text('${s.profiles.length} medidas · ${s.norm} · ${s.range}',
                    maxLines: 2, overflow: TextOverflow.ellipsis),
                childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                expandedCrossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(s.description),
                  Text('Usos: ${s.uses.join(', ')}.'),
                  Text('También se entiende: ${s.aka.join(', ')}.', style: TextStyle(color: cs.onSurfaceVariant)),
                  const SizedBox(height: 6),
                  for (final p in s.profiles)
                    if (q.isEmpty || _seriesHit(s, q) || _profileHit(p, q)) Text(_line(p), style: mono),
                ],
              ),
            ),
          if (showGratings)
            Card(
              child: ExpansionTile(
                title: const Text('Tramex y chapa lagrimada', style: TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text('${gratingTypes.length} rejillas · peso y luz máxima entre apoyos',
                    maxLines: 2, overflow: TextOverflow.ellipsis),
                childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                expandedCrossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Rejilla de pletinas portantes (malla = separación de portantes x transversales). '
                      'Luz máxima entre apoyos para 5 kN/m² (uso público) y 2 kN/m² (mantenimiento), con flecha L/200. '
                      'Orientativo: pide la tabla de cargas al fabricante.'),
                  const SizedBox(height: 6),
                  for (final g in gratingTypes)
                    Text('${g.name}  ·  ${_f(g.kgM2)} kg/m² · luz ${_f(g.maxSpan(5), 2)} m (5 kN/m²) · '
                        '${_f(g.maxSpan(2), 2)} m (2 kN/m²)', style: mono),
                  const SizedBox(height: 6),
                  Text('Chapa lagrimada: ${[for (final t in [3.0, 4.0, 5.0, 6.0, 8.0, 10.0]) '${_f(t, 0)} mm ${_f(checkerPlateKgM2(t))} kg/m²'].join(' · ')}.',
                      style: mono),
                ],
              ),
            ),
        ]),
      ),
    ]);
  }
}

class _Glossary extends StatefulWidget {
  const _Glossary();
  @override
  State<_Glossary> createState() => _GlossaryState();
}

class _GlossaryState extends State<_Glossary> {
  String _q = '';
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final q = normalize(_q.trim());
    bool hit(TradeTerm t) =>
        q.isEmpty ||
        normalize(t.term).contains(q) ||
        normalize(t.meaning).contains(q) ||
        t.aka.any((a) => normalize(a).contains(q));
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
        child: TextField(
          decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Buscar término (jácena, cartela, tramex…)'),
          onChanged: (v) => setState(() => _q = v),
        ),
      ),
      Expanded(
        child: ListView(padding: const EdgeInsets.all(12), children: [
          for (final c in glossaryCategories)
            if (glossary.any((t) => t.category == c && hit(t))) ...[
              Padding(
                padding: const EdgeInsets.only(top: 10, bottom: 4),
                child: Text(c, style: TextStyle(color: cs.primary, fontWeight: FontWeight.w700)),
              ),
              for (final t in glossary.where((t) => t.category == c && hit(t)))
                ListTile(
                  dense: true,
                  title: Text(t.term, style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(t.aka.isEmpty ? t.meaning : '${t.meaning}\nTambién: ${t.aka.join(', ')}'),
                ),
            ],
        ]),
      ),
    ]);
  }
}

/// Normativa de soldadura, estructura, herrería y calderería (resúmenes propios).
class _Norms extends StatefulWidget {
  const _Norms();
  @override
  State<_Norms> createState() => _NormsState();
}

class _NormsState extends State<_Norms> {
  String _q = '';
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final q = normalize(_q.trim());
    bool hit(Norm n) =>
        q.isEmpty ||
        normalize(n.code).contains(q) ||
        normalize(n.title).contains(q) ||
        normalize(n.summary).contains(q) ||
        n.points.any((p) => normalize(p).contains(q));
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
        child: TextField(
          decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Buscar norma (5817, TIG, galvanizado, EXC…)'),
          onChanged: (v) => setState(() => _q = v),
        ),
      ),
      Expanded(
        child: ListView(padding: const EdgeInsets.all(12), children: [
          Text('Resúmenes orientativos con la referencia de cada norma. Para proyecto, consulta la edición vigente '
              '(AENOR, BOE). Escribe en la descripción lo que necesites: «soldadura TIG», «calidad B», «EXC3», '
              '«radiografiado», «junto al mar», «cordones continuos», «soldado en obra»…',
              style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13)),
          for (final a in normAreas)
            if (normLibrary.any((n) => n.area == a && hit(n))) ...[
              Padding(
                padding: const EdgeInsets.only(top: 12, bottom: 4),
                child: Text(a, style: TextStyle(color: cs.primary, fontWeight: FontWeight.w700)),
              ),
              for (final n in normLibrary.where((n) => n.area == a && hit(n)))
                Card(
                  child: ExpansionTile(
                    title: Text(n.code, style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text(n.title),
                    childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    expandedCrossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(n.summary),
                      for (final p in n.points)
                        Padding(padding: const EdgeInsets.only(top: 4), child: Text('•  $p')),
                    ],
                  ),
                ),
            ],
        ]),
      ),
    ]);
  }
}

/// Formación reglada y acreditación en calderería, soldadura y estructuras
/// metálicas, con enlaces a las fuentes oficiales.
class _Training extends StatefulWidget {
  const _Training();
  @override
  State<_Training> createState() => _TrainingState();
}

class _TrainingState extends State<_Training> {
  String _q = '';

  Future<void> _open(SourceLink l) async {
    final messenger = ScaffoldMessenger.of(context);
    var ok = false;
    try {
      ok = await launchUrl(Uri.parse(l.url), mode: LaunchMode.externalApplication);
    } catch (_) {}
    if (!ok) {
      await Clipboard.setData(ClipboardData(text: l.url));
      messenger.showSnackBar(SnackBar(content: Text('No se pudo abrir. Enlace copiado: ${l.url}')));
    }
  }

  Future<void> _copy(SourceLink l) async {
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: l.url));
    messenger.showSnackBar(SnackBar(content: Text('Enlace copiado: ${l.url}')));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final q = normalize(_q.trim());
    bool hit(Training t) =>
        q.isEmpty ||
        normalize(t.code).contains(q) ||
        normalize(t.title).contains(q) ||
        normalize(t.level).contains(q) ||
        normalize(t.summary).contains(q) ||
        t.points.any((p) => normalize(p).contains(q));
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
        child: TextField(
          decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search), hintText: 'Buscar (TIG, calderería, FMEC0208, 9606, grado superior…)'),
          onChanged: (v) => setState(() => _q = v),
        ),
      ),
      Expanded(
        child: ListView(padding: const EdgeInsets.all(12), children: [
          Text('Títulos de FP, certificados profesionales, cualificaciones, homologación del soldador y diplomas '
              'de soldadura, resumidos con enlace a la fuente oficial (TodoFP, INCUAL, SEPE, BOE, CESOL). Horas y '
              'módulos pueden variar por comunidad autónoma: manda la fuente. Toca un enlace para abrirlo; '
              'mantenlo pulsado para copiarlo.',
              style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13)),
          for (final a in trainingAreas)
            if (trainingLibrary.any((t) => t.area == a && hit(t))) ...[
              Padding(
                padding: const EdgeInsets.only(top: 12, bottom: 4),
                child: Text(a, style: TextStyle(color: cs.primary, fontWeight: FontWeight.w700)),
              ),
              for (final t in trainingLibrary.where((t) => t.area == a && hit(t)))
                Card(
                  child: ExpansionTile(
                    title: Text(t.code, style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text([t.title, if (t.level.isNotEmpty) t.level, if (t.hours.isNotEmpty) t.hours].join(' · ')),
                    childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    expandedCrossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(t.summary),
                      for (final p in t.points)
                        Padding(padding: const EdgeInsets.only(top: 4), child: Text('•  $p')),
                      if (t.links.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Wrap(spacing: 8, runSpacing: 4, children: [
                          for (final l in t.links)
                            Tooltip(
                              message: l.url,
                              child: InkWell(
                                onLongPress: () => _copy(l),
                                child: ActionChip(
                                  avatar: const Icon(Icons.open_in_new, size: 16),
                                  label: Text(l.label),
                                  onPressed: () => _open(l),
                                ),
                              ),
                            ),
                        ]),
                      ],
                    ],
                  ),
                ),
            ],
        ]),
      ),
    ]);
  }
}
