import 'dart:math' as math;

import '../engine/material_catalog.dart';
import '../engine/model.dart';
import '../engine/profiles.dart';
import '../views/render_view.dart';

/// Ambiente de la foto IA.
enum PhotoScene { sunny, sunset, overcast, construction }

extension PhotoSceneLabel on PhotoScene {
  String get label {
    switch (this) {
      case PhotoScene.sunny:
        return 'Día soleado';
      case PhotoScene.sunset:
        return 'Atardecer';
      case PhotoScene.overcast:
        return 'Nublado';
      case PhotoScene.construction:
        return 'En obra';
    }
  }

  String get english {
    switch (this) {
      case PhotoScene.sunny:
        return 'bright sunny day, clear blue sky, crisp shadows';
      case PhotoScene.sunset:
        return 'golden hour, warm sunset light, long shadows';
      case PhotoScene.overcast:
        return 'overcast sky, soft diffuse light';
      case PhotoScene.construction:
        return 'construction site, steel erection in progress, mobile crane, workers with helmets, gravel ground';
    }
  }
}

/// Acabado y color en inglés para el prompt (CLIP entiende el nombre del color,
/// no el código RAL).
String finishEnglish(Finish f) {
  final c = f.color?.english;
  switch (f.coating) {
    case Coating.galvanizado:
      return 'hot-dip galvanized steel with silver zinc finish';
    case Coating.corten:
      return 'corten weathering steel with orange rust patina';
    case Coating.inox:
      return 'brushed stainless steel with satin metallic finish';
    case Coating.aluminio:
      return 'anodized aluminium profiles with silver satin finish';
    case Coating.imprimacion:
      return '$c primer painted steel';
    case Coating.oxiron:
      return 'textured $c wrought iron paint on steel';
    case Coating.lacado:
      return '${f.color!.luminance < 0.05 ? 'matte ' : ''}$c powder coated steel';
    case Coating.galvaLacado:
      return '$c powder coated galvanized steel';
    case Coating.aluminioLacado:
      return '$c powder coated aluminium profiles';
  }
}

String _roof(String roofing) {
  final r = roofing.toLowerCase();
  if (r.contains('sin cubierta')) return 'open frame without roof';
  final cat = photoOf(roofing, groups: roofGroups);
  if (cat != null) return cat;
  if (r.contains('sándwich') || r.contains('sandwich')) return 'insulated sandwich panel roof';
  if (r.contains('policarbonato')) return 'translucent polycarbonate roof sheets';
  if (r.contains('teja')) return 'tiled roof';
  if (r.contains('fotovolt')) return 'solar photovoltaic panels on the roof';
  if (r.contains('tramex') || r.contains('rejilla')) return 'steel grating deck';
  if (r.contains('chapa')) return 'corrugated metal roof sheets';
  return 'metal roof';
}

/// Descripción en inglés de la tipología (el codificador CLIP entiende mejor el inglés).
String structureEnglish(StructureSpec s) => s.type.english;

/// El acabado es muy claro (blanco, aluminio, inox): la losa del render para la IA
/// se oscurece para que el acero no se funda con el suelo. El galvanizado no entra:
/// con sus caras en sombra sale en el render más oscuro que una losa clara.
///
/// Va por la luminancia del color elegido, así que un lacado claro (blanco, marfil,
/// gris luminoso) también lleva losa oscura y un lacado oscuro, losa clara.
bool lightFinish(Finish f) {
  final a = f.albedo;
  return 0.2126 * a.x + 0.7152 * a.y + 0.0722 * a.z > 0.72;
}

/// El color del acero se confunde con el césped del fondo (verdes): detrás se pone
/// grava para que la estructura no se pierda.
bool lawnClash(Finish f) {
  final a = f.albedo;
  const lawn = [0.12, 0.26, 0.06];
  final d = (a.x - lawn[0]).abs() + (a.y - lawn[1]).abs() + (a.z - lawn[2]).abs();
  // Verde de verdad (no un gris verdoso como el antracita).
  final greenish = a.y - math.max(a.x, a.z) > 0.04;
  return greenish && d < 0.6;
}

/// Fondo del render que sirve de base a la foto IA. Cielo, terreno y losa tienen
/// colores que el generador reconoce sin dudar y que coinciden con lo que dice el
/// prompt ([photoSetting]), y la losa contrasta con el acabado del acero.
ZBackdrop aiBackdrop(PhotoScene scene, Finish f) {
  final slab = lightFinish(f) ? const [0.20, 0.19, 0.17] : const [0.68, 0.65, 0.60];
  final lawn = lawnClash(f) ? const [0.42, 0.37, 0.30] : const [0.12, 0.26, 0.06];
  switch (scene) {
    case PhotoScene.sunny:
      return ZBackdrop(
          skyTop: const [0.22, 0.45, 0.80], skyHorizon: const [0.66, 0.80, 0.95], ground: lawn, slab: slab);
    case PhotoScene.sunset:
      return ZBackdrop(
          skyTop: const [0.30, 0.34, 0.60], skyHorizon: const [0.98, 0.68, 0.40], ground: lawn, slab: slab);
    case PhotoScene.overcast:
      return ZBackdrop(
          skyTop: const [0.80, 0.82, 0.86],
          skyHorizon: const [0.93, 0.94, 0.95],
          ground: lawn,
          slab: slab,
          shadow: 0.12);
    case PhotoScene.construction:
      return ZBackdrop(
          skyTop: const [0.28, 0.50, 0.82],
          skyHorizon: const [0.72, 0.83, 0.94],
          ground: const [0.36, 0.29, 0.20],
          slab: slab);
  }
}

/// Lo que se ve alrededor de la estructura en el render para la IA, dicho en el
/// prompt para que el generador no tenga que adivinarlo (si no, convierte el suelo
/// liso en un muro, el cielo en mar o la losa en otra barandilla).
String photoSetting(PhotoScene scene, Finish f) {
  final slab = lightFinish(f) ? 'dark grey concrete slab' : 'light concrete slab';
  if (scene == PhotoScene.construction) return 'standing on a $slab, gravel ground';
  return lawnClash(f) ? 'standing on a $slab, beige gravel ground behind' : 'standing on a $slab, green lawn behind';
}

/// Prompt en inglés para la foto IA a partir del diseño. [textOnly]: el generador
/// no recibe el render (endpoint de texto a imagen) y hay que contarle el encuadre.
String photoPrompt(Design d, Finish f, PhotoScene scene, {bool roof = true, bool textOnly = false}) {
  final s = d.spec;
  final rail = s.type == StructureType.barandilla;
  // CLIP solo lee 77 tokens: primero lo que define la forma (tipología, detalles
  // de la barandilla y acabado) y al final el ambiente.
  final parts = <String>[
    'professional architectural photograph of a ${structureEnglish(s)}',
    ...railingDetails(d),
    finishEnglish(f),
    if (!rail) 'welded steel profiles, bolted connections, concrete footings',
    if (s.type.hasRoof) (roof ? _roof(s.roofing) : 'exposed steel skeleton frame without cladding'),
    ...materialDetails(s, roof: roof),
    ...siteDetails(s),
    if (s.railing && !rail) 'steel safety railing',
    if (textOnly) 'three-quarter view from slightly above, whole structure in frame',
    photoSetting(scene, f),
    scene.english,
    'photorealistic, sharp focus, 35mm lens',
  ];
  return parts.join(', ');
}

/// Prompt del entorno sin la estructura, para generar el fondo de la foto fiel:
/// si el prompt no nombra la estructura, la IA no puede inventar otra ni copiar
/// la del render deformada. La estructura se pega luego tal cual del render.
String backgroundPrompt(Finish f, PhotoScene scene) {
  // textura real en la losa: si no, la IA la deja lisa como en el render
  final setting = photoSetting(scene, f)
      .replaceFirst('standing on a ', '')
      .replaceFirst('concrete slab', 'concrete slab with rough weathered concrete texture');
  return [
    'professional architectural photograph of an empty $setting',
    // sin «steel erection»: el fondo no debe sugerir otra estructura de acero
    scene == PhotoScene.construction ? 'construction site, mobile crane in the distance' : scene.english,
    'natural textures, realistic materials, photorealistic, sharp focus, 35mm lens',
  ].join(', ');
}

/// Terreno y superficie de instalación que se ven en la foto (uno como mucho).
List<String> siteDetails(StructureSpec s) {
  final site = s.site;
  if (site.profile == 'escalonado') return const ['on terraced sloping ground with retaining walls'];
  if (site.profile == 'escalon') return const ['on ground with a step between two levels'];
  if (site.profile == 'pendiente') {
    final fence = s.type == StructureType.valla || s.type == StructureType.barandilla;
    return [fence && site.fence == 'escalonada' ? 'stepped panels on sloping ground' : 'on sloping hillside ground'];
  }
  return switch ((site.base, site.mount)) {
    ('muro', 'coronacion') => const ['mounted on top of a low masonry wall'],
    ('muro', 'lateral') => const ['fixed to the facade wall of a house'],
    ('forjado', 'lateral') => const ['side-mounted on the slab edge'],
    ('forjado', _) => const ['on a rooftop terrace'],
    ('cubierta', _) => const ['on an existing building roof'],
    ('pavimento', _) => const ['on paved cobblestone ground'],
    ('madera', _) => const ['on a wooden deck'],
    _ => const [],
  };
}

/// Detalles de barandilla que se ven en el diseño (tubo redondo, doble pasamanos,
/// relleno), para que la foto no se quede en la barandilla genérica.
List<String> railingDetails(Design d) {
  final rails = d.members.where((m) => m.role == MemberRole.handrail).toList();
  if (rails.isEmpty) return const [];
  final round = rails.every((m) => m.profile.family == ProfileFamily.chs || m.profile.family == ProfileFamily.round);
  final heights = {for (final m in rails) (m.a.z * 10).round()};
  final bars = d.members.where((m) => m.role == MemberRole.baluster).toList();
  return [
    if (round) 'round tube posts and handrails',
    if (heights.length >= 2) 'double handrail at two heights',
    if (bars.isNotEmpty) 'thin vertical ${bars.first.profile.family == ProfileFamily.round ? 'round ' : ''}bars',
  ];
}

/// Materiales del catálogo que se ven en la foto además de la cubierta: suelo
/// (altillo, pasarela, escalera), relleno de barandilla, cerramiento y perfil
/// de los pilares si se ha pedido. Como mucho dos, para no pasar de 77 tokens.
List<String> materialDetails(StructureSpec s, {bool roof = true}) {
  final out = <String>[];
  if (!s.type.hasRoof && s.roofing.isNotEmpty) {
    final f = photoOf(s.roofing, groups: {MatGroup.suelo, MatGroup.chapa});
    if (f != null) out.add(f);
  }
  if (s.type == StructureType.barandilla && s.variant.startsWith('sobre peto')) {
    out.add('horizontal flat steel slats mounted on top of a balcony parapet wall');
    if (s.variant.contains('tiestos')) {
      out.add('flower pots resting on inner rods');
    }
  } else if (s.type == StructureType.barandilla && s.variant.isNotEmpty && s.variant != 'barrotes') {
    final f = photoOf(s.variant, groups: {MatGroup.vidrio, MatGroup.relleno});
    if (f != null) out.add('$f infill');
  }
  if (roof && s.cladding.isNotEmpty) {
    final f = photoOf(s.cladding, groups: {MatGroup.cerramiento}) ??
        photoOf(s.cladding)?.replaceAll(RegExp(r'\s*roof( sheets)?'), ' sheets');
    if (f != null) out.add('$f side walls'.replaceAll(' walls side walls', ' side walls'));
  }
  final col = s.parts['pilares'];
  if (col != null) {
    final f = photoOf(col, groups: {MatGroup.perfil});
    if (f != null) out.add('$f columns'.replaceAll(' columns columns', ' columns'));
  }
  return out.take(2).toList();
}
