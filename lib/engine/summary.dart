// Resumen de lo entendido en una frase («Barandilla de barrotes, 4,2 m,
// 1,10 m de alto, sobre peto de 30 cm») para revisarlo antes de dibujar.
// Cada trozo lleva el campo de la ficha que lo fija: en la pantalla se toca
// para corregirlo y la corrección se guarda como ejemplo.
import 'model.dart';
import 'parser.dart' show cityIn, normalize;
import 'understanding.dart';

/// Trozo del resumen. [field] es el campo de la ficha que se edita al
/// tocarlo (null: texto de unión o dato que no se edita aquí).
class SummaryPart {
  final String text;
  final String? field;
  final DataSource? source;
  const SummaryPart(this.text, [this.field, this.source]);

  @override
  String toString() => text;
}

String _f(double v) => v.toStringAsFixed(v % 1 == 0 ? 0 : 2).replaceAll('.', ',');

const _short = {
  StructureType.nave: 'Nave',
  StructureType.marquesina: 'Marquesina',
  StructureType.entreplanta: 'Altillo',
  StructureType.escalera: 'Escalera',
  StructureType.pasarela: 'Pasarela',
  StructureType.barandilla: 'Barandilla',
  StructureType.cercha: 'Cubierta de cerchas',
  StructureType.torre: 'Torre',
  StructureType.estanteria: 'Estantería',
  StructureType.cancela: 'Cancela',
  StructureType.valla: 'Valla',
  StructureType.portico: 'Pórtico',
  StructureType.poste: 'Poste',
};

/// Nombre corto de la forma tal como se dice («en L», «de vidrio»).
String formPhrase(StructureType t, String variant) {
  final f = variant.split(' · ').first.trim();
  if (f.isEmpty) return '';
  return switch (f) {
    'recta' => 'recta',
    'en l' => 'en L',
    'en u' => 'en U',
    'zanca central' => 'de zanca central',
    'caracol' => 'de caracol',
    'escala de gato' => '(escala de gato)',
    'pasamanos a pared' => '(pasamanos a pared)',
    'sobre peto' => 'sobre peto',
    'reja' => '(reja de ventana)',
    'corredera' || 'abatible' || 'basculante' => f,
    _ when t == StructureType.barandilla || t == StructureType.valla => 'de $f',
    _ => '',
  };
}

/// Frase de lo entendido, trozo a trozo.
List<SummaryPart> summarize(Understanding u, {String? city}) {
  final s = u.spec;
  final t = u.type;
  final src = u.sources;
  final out = <SummaryPart>[];
  void sep() => out.add(const SummaryPart(', '));
  void part(String text, String field) => out.add(SummaryPart(text, field, src[field]));

  final main = u.composition.main;
  final on = main == null ? null : u.composition.of(main.kind).where((r) => r.kind == 'sobre').firstOrNull;
  var form = formPhrase(t, s.variant);
  if (form == 'sobre peto' && on != null) form = '';
  out.add(SummaryPart(_short[t] ?? t.label, 'type', u.typeSource));
  if (form.isNotEmpty) {
    out.add(const SummaryPart(' '));
    part(form, 'variant');
  }
  final f = s.variant.split(' · ').first.trim();
  // medidas, cada una con su nombre del oficio
  final dims = switch (t) {
    StructureType.nave => [('width', '${_f(s.width)} m de luz'), ('length', '${_f(s.length)} m de fondo'),
        ('height', '${_f(s.height)} m al alero')],
    StructureType.marquesina || StructureType.entreplanta || StructureType.estanteria => [
        ('length', '${_f(s.length)} m de largo'),
        ('width', '${_f(s.width)} m de fondo'),
        ('height', t == StructureType.entreplanta ? 'a ${_f(s.height)} m del suelo' : '${_f(s.height)} m de alto'),
      ],
    StructureType.escalera when f == 'caracol' => [('height', 'sube ${_f(s.height)} m'), ('width', '${_f(s.width)} m de diámetro')],
    StructureType.escalera => [('height', 'sube ${_f(s.height)} m'), ('width', '${_f(s.width)} m de ancho')],
    StructureType.pasarela => [('length', '${_f(s.length)} m de largo'), ('width', '${_f(s.width)} m de ancho'),
        ('height', 'a ${_f(s.height)} m de altura')],
    StructureType.barandilla when f == 'sobre peto' => [('length', '${_f(s.length)} m'), ('height', '${_f(s.height)} m de alto por dentro')],
    StructureType.barandilla || StructureType.valla => [('length', '${_f(s.length)} m'), ('height', '${_f(s.height)} m de alto')],
    StructureType.cancela => [('length', '${_f(s.length)} m de hueco'), ('height', '${_f(s.height)} m de alto')],
    StructureType.portico => [('width', '${_f(s.width)} m de luz'), ('height', '${_f(s.height)} m bajo viga')],
    StructureType.torre => [('length', '${_f(s.length)} m de base'), ('height', '${_f(s.height)} m de alto')],
    StructureType.cercha => [('width', '${_f(s.width)} m de luz'), ('length', '${_f(s.length)} m de largo')],
    StructureType.poste => [('height', '${_f(s.height)} m de alto')],
  };
  for (final (field, text) in dims) {
    sep();
    part(text, field);
  }
  // sobre qué va: lo dice la composición («sobre peto de 30 cm») o el sitio
  if (on != null) {
    sep();
    part(on.text, 'site');
  } else if (!s.site.isEmpty) {
    sep();
    part(s.site.summary, 'site');
  }
  final roofed = t == StructureType.nave || t == StructureType.marquesina || t == StructureType.cercha;
  final floored = t == StructureType.entreplanta || t == StructureType.pasarela || t == StructureType.escalera;
  if ((roofed || floored) && s.roofing.isNotEmpty && src['roofing'] != DataSource.assumed) {
    sep();
    part(roofed ? 'cubierta de ${s.roofing}' : 'suelo de ${s.roofing}', 'roofing');
  }
  if ((floored || t == StructureType.estanteria) && src['liveLoad'] != DataSource.assumed && s.liveLoad > 0) {
    sep();
    part('${_f(s.liveLoad * 100)} kg/m²', 'liveLoad');
  }
  if (src['finish'] != DataSource.assumed) {
    sep();
    part(s.finish.split(' (').first, 'finish');
  }
  final c = city ?? cityIn(normalize(u.prompt));
  if (c != null && src['city'] != DataSource.assumed) {
    sep();
    part('en ${c[0].toUpperCase()}${c.substring(1)}', 'city');
  }
  // las otras piezas, con su sitio
  for (final p in u.composition.pieces.where((p) => !p.main)) {
    final rs = u.composition.of(p.kind).where((r) => r.kind != 'parte de').map((r) => r.text);
    sep();
    out.add(SummaryPart('con ${p.name}${rs.isEmpty ? '' : ' ${rs.join(' ')}'}', 'pieces'));
  }
  return out;
}

/// El resumen como texto.
String summaryText(Understanding u, {String? city}) => summarize(u, city: city).join();
