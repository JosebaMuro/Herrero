import 'dart:math' as math;

import 'catalog.dart';
import 'material_catalog.dart';
import 'model.dart';
import 'normativa.dart';
import 'profiles.dart';
import 'ral.dart';
import 'site.dart';
import 'steel_sections.dart';
import 'spanish.dart';
import 'vocabulary.dart';

/// Normaliza el texto: minúsculas, sin tildes, coma decimal -> punto.
String normalize(String s) {
  const from = 'áàäâéèëêíìïîóòöôúùüûñç×';
  const to = 'aaaaeeeeiiiioooouuuuncx';
  final sb = StringBuffer();
  for (final ch in s.toLowerCase().split('')) {
    final i = from.indexOf(ch);
    sb.write(i >= 0 ? to[i] : ch);
  }
  return sb
      .toString()
      // separador de miles español: 10.000 -> 10000
      .replaceAllMapped(RegExp(r'(?<![\d.,])(\d{1,3})((?:\.\d{3})+)(?![\d.,])'),
          (m) => '${m[1]}${m[2]!.replaceAll('.', '')}')
      .replaceAllMapped(RegExp(r'(\d),(\d)'), (m) => '${m[1]}.${m[2]}');
}


String _fmt(double v) => v.toStringAsFixed(v % 1 == 0 ? 0 : 2).replaceAll('.', ',');

double _toM(String n, String? unit) {
  final v = double.parse(n);
  switch (unit) {
    case 'mm':
      return v / 1000;
    case 'cm':
      return v / 100;
    default:
      return v;
  }
}

double? _find(String t, List<String> patterns) {
  for (final p in patterns) {
    final m = RegExp(p).firstMatch(t);
    if (m != null) {
      final n = m.namedGroup('n')!;
      final u = m.namedGroup('u');
      return _toM(n, u);
    }
  }
  return null;
}

String _kw(String words) => '(?:$words)';

/// Valor característico de nieve sk (kN/m²) para capitales (CTE DB-SE-AE
/// tabla 3.8, valores redondeados).
const Map<String, double> _snowCities = {
  'madrid': 0.6,
  'barcelona': 0.4,
  'valencia': 0.2,
  'sevilla': 0.2,
  'malaga': 0.2,
  'cadiz': 0.2,
  'murcia': 0.2,
  'alicante': 0.2,
  'bilbao': 0.3,
  'san sebastian': 0.3,
  'donostia': 0.3,
  'santander': 0.3,
  'coruna': 0.3,
  'vigo': 0.2,
  'oviedo': 0.5,
  'gijon': 0.2,
  'vitoria': 0.7,
  'gasteiz': 0.7,
  'pamplona': 0.7,
  'logrono': 0.6,
  'zaragoza': 0.5,
  'huesca': 0.7,
  'teruel': 0.9,
  'burgos': 0.6,
  'leon': 1.2,
  'valladolid': 0.4,
  'salamanca': 0.5,
  'segovia': 0.7,
  'avila': 1.0,
  'soria': 0.9,
  'cuenca': 1.0,
  'guadalajara': 0.6,
  'toledo': 0.5,
  'granada': 0.5,
  'jaen': 0.4,
  'cordoba': 0.2,
  'badajoz': 0.2,
  'caceres': 0.4,
  'lleida': 0.5,
  'lerida': 0.5,
  'girona': 0.4,
  'tarragona': 0.4,
  'castellon': 0.2,
  'palma': 0.2,
  'mallorca': 0.2,
  'tenerife': 0.2,
  'las palmas': 0.2,
  'canarias': 0.2,
};

/// Primera capital reconocida en el texto normalizado (para nieve/viento).
String? cityIn(String t) {
  for (final k in _snowCities.keys) {
    if (RegExp('(?<![a-z])$k(?![a-z])').hasMatch(t)) return k;
  }
  return null;
}

/// Zona eólica C (qb 0,52) para algunas zonas costeras/insulares.
const List<String> _windZoneC = [
  'canarias',
  'tenerife',
  'las palmas',
  'cadiz',
  'tarifa',
  'huelva',
  'coruna',
  'almeria',
];

/// Palabra clave de tipología más fuerte del texto: (tipología, peso, posición).
/// Gana la de más peso y, a igualdad, la que aparece antes (el sustantivo
/// principal suele ir primero). Lo que va como complemento («escalera con
/// barandilla», «nave y altillo») cuenta menos que lo pedido.
(StructureType?, int, int) keywordType(String t) {
  StructureType? best;
  var bestScore = -1e9;
  var weight = 0, at = 1 << 30;
  final component = RegExp(
      r'(?:con|sin|y|e|de|del|para|al|a|sobre|encima de|incluid[oa]s?|lleva|llevara|ademas de|mas)\s+(?:(?:una|un|unos|unas|el|la|los|las|su|sus|mi|mis)\s+)?$');
  for (final ty in typologies) {
    for (final e in ty.keywords.entries) {
      final m = RegExp('(?<![a-z])${RegExp.escape(e.key)}(?![a-z])').firstMatch(t);
      if (m == null) continue;
      final before = t.substring(math.max(0, m.start - 14), m.start);
      // «para depósito», «para polipasto»: la carga que sostiene define la estructura
      final purpose = _purposeKeys.contains(e.key) && RegExp(r'para\s+(?:(?:un|una|el|la|los|las)\s+)?$').hasMatch(before);
      final isPart = m.start > 0 && !purpose && component.hasMatch(before);
      final score = e.value * 1000.0 + e.key.length * 10 - m.start * 0.5 - (isPart ? 6000 : 0);
      if (score > bestScore) {
        bestScore = score;
        best = ty.type;
        weight = isPart ? math.max(1, e.value - 6) : e.value;
        at = m.start;
      }
    }
  }
  return (best, weight, at);
}

const _purposeKeys = {
  'deposito', 'aljibe', 'tanque', 'silo', 'polipasto', 'diferencial', 'cartel', 'letrero', 'bandera', 'rotulo', 'farola', 'antena',
};

/// Elige la tipología por palabras clave (ver [keywordType]).
StructureType detectType(String t, List<String> notes) {
  var (best, _, _) = keywordType(t);
  for (final h in unsupportedHints.entries) {
    if (RegExp('(?<![a-z])${RegExp.escape(h.key)}').hasMatch(t)) {
      notes.add(h.value.$2);
      best ??= h.value.$1;
      break;
    }
  }
  if (best == null) {
    // Sin tipología reconocible: se decide por la forma de la petición
    if (RegExp(r'kg/m|uso|oficina|almacenar').hasMatch(t)) {
      best = StructureType.entreplanta;
    } else if (RegExp(r'coche|vehiculo|sombra').hasMatch(t)) {
      best = StructureType.marquesina;
    } else {
      best = StructureType.nave;
    }
    notes.add('No se reconoce la tipología: se toma «${best.label}». Tipologías disponibles: '
        '${typologies.map((e) => e.type.label).join('; ')}.');
  }
  return best;
}

/// Forma pedida por el usuario en la ficha («variante caracol»), si la hay.
String? _forcedVariant(String t) => RegExp(r'variante ([a-z ]+?)\s*(?:[,.;]|$)').firstMatch(t)?[1]?.trim();

/// Forma de la escalera: recta, en L, en U, zanca central, caracol o escala de gato.
String stairForm(String t) {
  final f = _forcedVariant(t);
  if (f != null && stairForms.contains(f)) return f;
  if (RegExp(r'escala de gato').hasMatch(t)) return 'escala de gato';
  if (RegExp(r'caracol').hasMatch(t)) return 'caracol';
  if (RegExp(r'escalera en l(?![a-z])|(?<![a-z])en l(?![a-z0-9])|cuarto de vuelta|giro de 90').hasMatch(t)) return 'en l';
  if (RegExp(r'escalera en u(?![a-z])|(?<![a-z])en u(?![a-z0-9])|media vuelta|ida y vuelta|giro de 180').hasMatch(t)) return 'en u';
  if (RegExp(r'zanca central').hasMatch(t)) return 'zanca central';
  return 'recta';
}

const stairForms = ['recta', 'en l', 'en u', 'zanca central', 'caracol', 'escala de gato'];

/// Relleno de la barandilla o pasamanos a pared.
String railForm(String t) {
  final f = _forcedVariant(t);
  if (f != null && railForms.contains(f)) return f;
  if (t.contains('pasamanos a pared') ||
      (t.contains('pasamanos') && !RegExp(r'barandilla|antepecho|guardacuerpos|barrotes|montantes|vidrio|cables|peto').hasMatch(t))) {
    return 'pasamanos a pared';
  }
  if (readParapetRail(t) != null) return 'sobre peto';
  if (t.contains('vidrio')) return 'vidrio';
  if (t.contains('cables')) return 'cables';
  if (t.contains('chapa perforada') || RegExp(r'(?<![a-z])chapa(?! lagrimada)').hasMatch(t)) return 'chapa perforada';
  if (RegExp(r'(?<![a-z])lamas?(?![a-z])').hasMatch(t)) return 'lamas';
  if (t.contains('barras horizontales') ||
      RegExp(r'(?:liston(?:es)?|barras?|tubos?|pletinas?|llantas?|travesanos?)(?: [a-z0-9.x]+){0,6} horizontal(?:es)?').hasMatch(t)) {
    return 'barras horizontales';
  }
  return 'barrotes';
}

const railForms = ['barrotes', 'vidrio', 'cables', 'chapa perforada', 'lamas', 'barras horizontales', 'pasamanos a pared', 'sobre peto'];

/// ¿Es una reja de ventana (y no una valla de parcela)?
bool isWindowGrille(String t) {
  final f = _forcedVariant(t);
  if (f != null) return f == 'reja';
  return t.contains('reja de ventana') || (RegExp(r'(?<![a-z])rejas?(?![a-z])').hasMatch(t) && RegExp(r'ventana|balcon').hasMatch(t));
}

/// Interpreta el prompt en lenguaje natural y devuelve la especificación.
/// [type] fija la tipología (p. ej. la que ha decidido la comprensión IA).
StructureSpec parsePrompt(String prompt, {StructureType? type}) {
  final t0 = canonicalize(normalize(prompt));
  final notes = <String>[];
  final fixes = spanishNote(normalize(prompt));
  if (fixes != null) notes.add(fixes);

  // --- Tipo de estructura (catálogo de tipologías con sinónimos) ---------
  type ??= detectType(t0, notes);

  // --- Emplazamiento: terreno y superficie de instalación ------------------
  // (sus cifras se tapan: «desnivel de 1 m» o «muro de 30 cm» no son medidas de la estructura)
  final site = readSite(t0, type: type);
  final t = maskSite(t0, type: type);
  notes.addAll(site.notes);

  // --- Dimensiones ---------------------------------------------------------
  // (sin las secciones de perfil: «llanta de 30x5 mm» no es una medida de la estructura)
  final td = maskSections(t);
  // En una pasarela la «luz» es lo que salva (su largo), no el ancho de paso.
  final spanIsLength = type == StructureType.pasarela;
  final lenKw = spanIsLength ? 'largo|longitud|fondo|profundidad|luz libre|luz|vano libre|vano' : 'largo|longitud|fondo|profundidad';
  final widKw = spanIsLength ? 'ancho util|ancho de paso|ancho|anchura' : 'ancho|anchura|luz|vano libre';
  double? length = _find(td, [
    '${_kw(lenKw)}\\s*(?:total\\s*)?(?:de|:|=)?\\s*(?<n>\\d+(?:\\.\\d+)?)\\s*(?<u>mm|cm|m)?',
    '(?<n>\\d+(?:\\.\\d+)?)\\s*(?<u>mm|cm|m)?(?:etros?|ts?)?\\s*(?:de\\s+)?${_kw(lenKw)}',
  ]);
  double? width = _find(td, [
    '${_kw(widKw)}\\s*(?:de|:|=)?\\s*(?<n>\\d+(?:\\.\\d+)?)\\s*(?<u>mm|cm|m)?',
    '(?<n>\\d+(?:\\.\\d+)?)\\s*(?<u>mm|cm|m)?(?:etros?|ts?)?\\s*(?:de\\s+)?${_kw(spanIsLength ? widKw : "ancho|anchura|luz")}',
  ]);
  double? height = _find(td, [
    '${_kw("altura libre|altura al alero|altura de alero|altura|alto|alero|gálibo|galibo|cota")}\\s*(?:libre\\s*|total\\s*|exterior\\s*|vista\\s*)?(?:de|:|=|a)?\\s*(?<n>\\d+(?:\\.\\d+)?)\\s*(?<u>mm|cm|m)?',
    '(?<n>\\d+(?:\\.\\d+)?)\\s*(?<u>mm|cm|m)?(?:etros?|ts?)?\\s*(?:de\\s+)?${_kw("alto|altura|libres?(?! de ancho)")}',
  ]);

  // Formato "A x B (x C)"
  final dimRe = RegExp(
      r'(\d+(?:\.\d+)?)\s*(mm|cm|m)?(?:etros?|ts?)?\s*(?:x|por|\*)\s*(\d+(?:\.\d+)?)\s*(mm|cm|m)?(?:etros?|ts?)?(?:\s*(?:x|por|\*)\s*(\d+(?:\.\d+)?)\s*(mm|cm|m)?)?');
  final dm = dimRe.firstMatch(td);
  if (dm != null) {
    final u2 = dm[4] ?? dm[2];
    final a = _toM(dm[1]!, dm[2] ?? u2);
    final b = _toM(dm[3]!, u2);
    final big = math.max(a, b), small = math.min(a, b);
    if (length == null && width == null) {
      length = big;
      width = small;
    } else if (length == null) {
      length = (width! - a).abs() < 1e-6 ? b : a;
    } else {
      width ??= (length - a).abs() < 1e-6 ? b : a;
    }
    if (dm[5] != null && height == null) {
      height = _toM(dm[5]!, dm[6] ?? u2);
    }
  }

  // Superficie "de 60 m2" sin dimensiones -> cuadrado aproximado
  final area = RegExp(r'(\d+(?:\.\d+)?)\s*(?:m2|m²|metros cuadrados)').firstMatch(td);
  if (area != null && length == null && width == null) {
    final s = math.sqrt(double.parse(area[1]!));
    final w = (s * 0.8).clamp(2.0, 30.0);
    width = double.parse(w.toStringAsFixed(1));
    length = double.parse((double.parse(area[1]!) / w).toStringAsFixed(1));
    notes.add('Solo se indica superficie: se supone planta de ${length}x$width m.');
  }

  // Cancelas, vallas y barandillas: "A x B" es hueco/longitud x altura
  const linear = [StructureType.cancela, StructureType.valla, StructureType.barandilla];
  if (linear.contains(type) && height == null && width != null && dm != null) {
    height = width;
    width = null;
    // en las rejas de ventana se dice «ancho x alto», en ese orden
    if (type == StructureType.valla && isWindowGrille(t) && length != null) {
      final u2 = dm[4] ?? dm[2];
      length = _toM(dm[1]!, dm[2] ?? u2);
      height = _toM(dm[3]!, u2);
    }
  }
  // Medida suelta "de 3 m" sin palabra clave: según la tipología
  final bare = RegExp(r'(?:de|con|a)\s+(\d+(?:\.\d+)?)\s*(mm|cm|m)(?:etros?|ts?)?\b(?!\s*(?:de\s+)?(?:ancho|anchura|largo|alto|altura|fondo|luz|hueco))')
      .allMatches(td)
      .where((m) => !RegExp(r'(?:altura|alto|exterior|interior)\s*$').hasMatch(td.substring(math.max(0, m.start - 12), m.start)))
      .firstOrNull;
  // en escaleras, la pareja «A x B» suele ser la meseta: la medida suelta sigue siendo la altura
  final stairPair = type == StructureType.escalera &&
      dm != null &&
      RegExp(r'(?:meseta|rellano|descansillo)[a-z ]{0,6}$').hasMatch(td.substring(math.max(0, dm.start - 16), dm.start));
  // en carteles y postes, «de 8x3 a 6 m»: la pareja es el panel y la medida suelta, la altura
  final signPair = type == StructureType.poste && dm != null && height == null;
  if (bare != null && (dm == null || stairPair || signPair)) {
    final v = _toM(bare[1]!, bare[2]);
    switch (type) {
      case StructureType.escalera:
      case StructureType.torre:
      case StructureType.poste:
        height ??= v;
        break;
      case StructureType.estanteria:
        length ??= v;
        break;
      case StructureType.barandilla:
      case StructureType.valla:
      case StructureType.pasarela:
        length ??= v;
        break;
      case StructureType.cancela:
        length ??= v;
        break;
      case StructureType.cercha:
      case StructureType.portico:
        width ??= v;
        break;
      default:
        break;
    }
  }
  // «a 2,8 m» sin más: altura en altillos, pasarelas y torres
  if (height == null && const [StructureType.entreplanta, StructureType.pasarela, StructureType.torre].contains(type)) {
    final a = RegExp(r'(?<![a-z])a\s+(\d+(?:\.\d+)?)\s*(m|cm)?(?:etros?)?(?![\d.x])(?!\s*(?:de\s+)?(?:ancho|largo|fondo|longitud))')
        .firstMatch(td);
    if (a != null) height = _toM(a[1]!, a[2]);
  }
  // marquesinas y naves: «de 20 x 10 a 5 m» al final de la frase o de un inciso
  if (height == null && (type == StructureType.marquesina || type == StructureType.nave)) {
    final a = RegExp(r'(?<![a-z])a\s+(\d+(?:\.\d+)?)\s*(m|cm)(?:etros?)?(?=\s*(?:$|[,;.]|y\s|de\s+(?:altura|alto)))').firstMatch(td);
    if (a != null && !RegExp(r'(?:baja|bajo|alta|alto|distancia|separad[ao]s?|cumbrera|cumbre|alero|cada|caballete)\s*$').hasMatch(td.substring(math.max(0, a.start - 12), a.start))) {
      height = _toM(a[1]!, a[2]);
    }
  }
  final hueco = _find(td, [
    'hueco\\s*(?:libre\\s*)?(?:de|:)?\\s*(?<n>\\d+(?:\\.\\d+)?)\\s*(?<u>mm|cm|m)?',
    '(?<n>\\d+(?:\\.\\d+)?)\\s*(?<u>mm|cm|m)?(?:etros?)?\\s+de\\s+hueco',
  ]);
  if (hueco != null && type == StructureType.cancela) length = hueco;

  final ridge = _find(t, ['cumbrera\\s*(?:de|:|=|a)?\\s*(?<n>\\d+(?:\\.\\d+)?)\\s*(?<u>mm|cm|m)?']);
  final heightGiven = height != null;

  double def(String what, double v) {
    notes.add('Sin $what indicado: se supone ${v.toString().replaceAll('.', ',')} m.');
    return v;
  }

  switch (type) {
    case StructureType.escalera:
      final form = stairForm(t);
      height ??= _find(td, [
        'desnivel\\s*(?:total\\s*)?(?:de|:|=)?\\s*(?<n>\\d+(?:\\.\\d+)?)\\s*(?<u>mm|cm|m)?',
        '(?<n>\\d+(?:\\.\\d+)?)\\s*(?<u>mm|cm|m)?(?:etros?)?\\s+de\\s+desnivel',
        // «para subir 3,5 m», «que sube 2,8 m», «salvar 3 m»
        '(?:subir|sube|suba|bajar|salvar|salva)\\s+(?:unos\\s+)?(?<n>\\d+(?:\\.\\d+)?)\\s*(?<u>mm|cm|m)?(?![\\d.x])',
      ]);
      height ??= def('altura a salvar', 3.0);
      if (form == 'caracol') {
        // en la de caracol, «ancho» es el diámetro total
        final diam = _find(t, [
          'diametro\\s*(?:total\\s*)?(?:de|:|=)?\\s*(?<n>\\d+(?:\\.\\d+)?)\\s*(?<u>mm|cm|m)?',
          '(?<n>\\d+(?:\\.\\d+)?)\\s*(?<u>mm|cm|m)?(?:etros?|ts?)?\\s*de\\s+diametro',
        ]);
        width = diam ?? (width != null && width >= 1.2 && width <= 3 ? width : null);
        if (width == null || width < 1.2 || width > 3) width = def('diámetro', 1.8);
      } else if (form == 'escala de gato') {
        if (width == null || width < 0.35 || width > 0.8) width = def('ancho entre largueros', 0.45);
      } else if (width == null || width > 3) {
        width = def('ancho de paso', 1.0);
      }
      length = 0; // el desarrollo lo calcula el diseño
      break;
    case StructureType.pasarela:
      length ??= def('longitud', 6.0);
      width ??= def('ancho útil', 1.0);
      height ??= def('altura', 3.0);
      break;
    case StructureType.barandilla:
      final wall = railForm(t) == 'pasamanos a pared';
      final peto = readParapetRail(t);
      length ??= def('longitud', wall ? 4.0 : (RegExp(r'balcon|ventana|terraza pequena').hasMatch(t) ? 3.0 : 10.0));
      if (peto != null) {
        height = peto.inner;
        notes.addAll(peto.notes);
        notes.add('Barandilla sobre el peto: sobresale ${_fmtM(peto.outer)} m por fuera, vuela ${_fmtM(peto.depth)} m hacia dentro '
            'y baja ${_fmtM(peto.inner)} m por la cara interior, donde se ancla.');
        if (peto.parapet == null) {
          notes.add('Altura del peto no indicada: con ${_fmtM(peto.outer)} m por encima, el peto debe medir al menos '
              '${_fmtM(math.max(0, 0.9 - peto.outer))} m para llegar a 0,90 m de protección (CTE DB-SUA 1).');
        }
      } else if (wall) {
        if (height == null || height > 1.2 || height < 0.7) {
          height = 0.9;
          notes.add('Pasamanos a 0,90 m sobre la línea de peldaños o el suelo (CTE DB-SUA 1: entre 0,90 y 1,10 m).');
        }
      } else if (height == null || height > 1.5) {
        final fall = height;
        final hr = (fall != null && fall > 6) || RegExp(r'publica|comercial|colegio|1\.1').hasMatch(t) ? 1.1 : 0.9;
        height = hr;
        notes.add('Altura de barandilla ${hr.toStringAsFixed(2).replaceAll('.', ',')} m (CTE DB-SUA 1: 0,90 m si la caída es ≤ 6 m; 1,10 m en el resto).');
      }
      width = 0;
      break;
    case StructureType.cercha:
      width ??= def('luz de cercha', 10.0);
      length ??= def('longitud de cubierta', 12.0);
      height ??= def('altura de apoyo', 3.0);
      break;
    case StructureType.torre:
      length ??= def('lado de la base', 2.0);
      width ??= length;
      height ??= def('altura', 3.0);
      break;
    case StructureType.estanteria:
      final pallets = RegExp(r'pale|palet|paleta|rack|carretilla').hasMatch(t);
      length ??= def('largo', pallets ? 5.6 : 3.0);
      width ??= def('fondo', pallets ? 1.1 : 0.6);
      height ??= def('altura', pallets ? 4.5 : 2.5);
      break;
    case StructureType.cancela:
      length ??= def('hueco libre', RegExp(r'peatonal').hasMatch(t) ? 1.0 : 3.0);
      height ??= def('altura', 2.0);
      width = 0;
      break;
    case StructureType.valla:
      if (isWindowGrille(t)) {
        if (length == null && width != null && width >= 0.3 && width <= 4) length = width;
        length ??= def('ancho del hueco', 1.2);
        height ??= def('alto del hueco', 1.2);
      } else {
        length ??= def('longitud', 20.0);
        height ??= def('altura', 2.0);
      }
      width = 0;
      break;
    case StructureType.portico:
      width ??= def('luz entre patas', 4.0);
      height ??= def('altura bajo viga', 3.0);
      length = 0;
      break;
    case StructureType.poste:
      final sign = RegExp(r'cartel|letrero|publicitari|rotulo|totem|pantalla').hasMatch(t);
      length ??= def(sign ? 'ancho del cartel' : 'ancho de la placa/bandera', sign ? 3.0 : 0.6);
      width ??= def(sign ? 'alto del cartel' : 'alto de la placa/bandera', sign ? 1.5 : 0.4);
      height ??= def('altura libre', sign ? 3.0 : 6.0);
      break;
    case StructureType.nave:
      if (width == null) {
        width = 12;
        notes.add('Sin luz indicada: se supone 12 m.');
      }
      if (length == null) {
        length = 20;
        notes.add('Sin longitud indicada: se supone 20 m.');
      }
      if (height == null) {
        height = 5;
        notes.add('Sin altura indicada: se supone 5 m al alero.');
      }
      break;
    case StructureType.marquesina:
      if (width == null) {
        width = 5;
        notes.add('Sin ancho indicado: se supone 5 m.');
      }
      if (length == null) {
        length = 6;
        notes.add('Sin largo indicado: se supone 6 m.');
      }
      if (height == null) {
        height = 2.5;
        notes.add('Sin altura indicada: se supone 2,5 m libres.');
      }
      break;
    case StructureType.entreplanta:
      if (width == null) {
        width = 4;
        notes.add('Sin ancho indicado: se supone 4 m.');
      }
      if (length == null) {
        length = 6;
        notes.add('Sin largo indicado: se supone 6 m.');
      }
      if (height == null) {
        height = 2.7;
        notes.add('Sin altura indicada: se supone 2,7 m al forjado.');
      }
      break;
  }

  // --- Pendiente ------------------------------------------------------------
  double slope = switch (type) {
    StructureType.nave => 10,
    StructureType.marquesina => 5,
    StructureType.cercha => 20,
    _ => 0,
  };
  final sp = RegExp(r'pendiente\s*(?:de|del)?\s*(\d+(?:\.\d+)?)\s*(%|por ?ciento|grados|º|°)?')
      .firstMatch(t);
  if (sp != null) {
    final v = double.parse(sp[1]!);
    if (sp[2] == 'grados' || sp[2] == 'º' || sp[2] == '°') {
      slope = math.tan(v * math.pi / 180) * 100;
    } else {
      slope = v;
    }
  }
  if (RegExp(r'cubierta plana|techo plano|plana').hasMatch(t) && type.hasRoof) {
    slope = type == StructureType.nave ? 3 : 2;
  }
  if (ridge != null && !heightGiven && type.hasRoof && slope > 0) {
    final rise = (type == StructureType.marquesina ? width : width / 2) * slope / 100;
    height = math.max(2.0, double.parse((ridge - rise).toStringAsFixed(2)));
    notes.removeWhere((n) => n.startsWith('Sin altura'));
    notes.add('Altura a cumbrera ${_fmt(ridge)} m con pendiente ${_fmt(slope)} %: altura al alero ${_fmt(height)} m.');
  }

  // --- Separación entre pórticos ------------------------------------------
  double? bay = _find(t, [
    '${_kw("porticos|pilares|apoyos|cerchas")}\\s*(?:separados\\s*|colocados\\s*)?(?:cada|a)\\s*(?<n>\\d+(?:\\.\\d+)?)\\s*(?<u>mm|cm|m)?',
    '${_kw("separacion|intereje|crujia|modulacion")}\\s*(?:entre\\s+\\w+\\s*)?(?:de|:|=)?\\s*(?<n>\\d+(?:\\.\\d+)?)\\s*(?<u>mm|cm|m)?',
    'cada\\s*(?<n>\\d+(?:\\.\\d+)?)\\s*(?<u>mm|cm|m)?',
  ]);
  final nPort = RegExp(r'(\d+)\s*(porticos|vanos|crujias|modulos)').firstMatch(t);
  if (bay == null && nPort != null) {
    final n = int.parse(nPort[1]!);
    if (nPort[2] == 'porticos' && n > 1) {
      bay = length / (n - 1);
    } else if (n > 0) {
      bay = length / n;
    }
  }

  // --- Materiales por partes ---------------------------------------------------
  final parts = partProfiles(t, notes);
  // Cerramiento lateral: se aparta del texto para no confundirlo con la cubierta
  var cladding = '';
  var tr = t; // texto para detectar la cubierta
  final cl = RegExp(r'(?:cerramientos?|fachadas?|paredes|laterales|cerrada con|cerrado con)(?:\s+laterales?)?\s+(?:de|con|en)?\s*'
          r'(panel sandwich(?:\s+de\s+\d+\s*mm)?|chapa grecada|chapa ondulada|chapa perforada|calaminon(?:es)?|calaminas?|chapa|bloque de hormigon|bloque|ladrillo|policarbonato|vidrio|cristal|malla|lamas)')
      .firstMatch(t);
  if (cl != null) {
    cladding = switch (cl[1]!) {
      final c when c.startsWith('calaminon') => 'chapa grecada (calaminón)',
      final c when c.startsWith('calamina') => 'chapa ondulada (calamina)',
      'cristal' => 'vidrio',
      final c => c.replaceAll('sandwich', 'sándwich').replaceAll('hormigon', 'hormigón'),
    };
    tr = t.replaceRange(cl.start, cl.end, ' ');
    notes.add('Cerramiento lateral: $cladding.');
  }
  // Cubierta indicada expresamente ("cubierta de …", "techo de …")
  final rc = RegExp(r'(?:cubierta|techo|tejado|cubricion)\s+(?:de|con|en)\s+([a-z ]{4,40}?)(?=[,.;]|$| y | sobre | a | en )').firstMatch(tr);
  if (rc != null) tr = '${rc[1]} $tr';

  // --- Cubierta -------------------------------------------------------------
  var roofing = 'chapa grecada';
  final rt = rc != null ? rc[1]! : tr;
  String? mm(String what) {
    final m = RegExp('$what\\D{0,14}?(\\d{1,3}(?:\\.\\d)?)\\s*mm|(\\d{1,3}(?:\\.\\d)?)\\s*mm\\D{0,10}$what').firstMatch(rt);
    return m == null ? null : (m[1] ?? m[2]);
  }
  if (RegExp(r'sandwich').hasMatch(rt)) {
    final e = mm('sandwich');
    final rock = RegExp(r'lana de roca|lana mineral').hasMatch(rt);
    roofing = 'panel sándwich${e != null ? ' $e mm' : ''}${rock ? ' lana de roca' : ''}';
  } else if (RegExp(r'policarbonato').hasMatch(rt)) {
    final e = mm('policarbonato');
    roofing = RegExp(r'compacto').hasMatch(rt)
        ? 'policarbonato compacto${e != null ? ' $e mm' : ''}'
        : 'policarbonato celular${e != null ? ' $e mm' : ''}';
  } else if (RegExp(r'(?<![a-z])tejas?(?![a-z])').hasMatch(rt)) {
    roofing = 'teja sobre panel';
  } else if (RegExp(r'fotovoltaic|placas solares|paneles solares').hasMatch(rt)) {
    roofing = 'paneles fotovoltaicos';
  } else if (RegExp(r'vidrio|cristal').hasMatch(rt) && type.hasRoof) {
    roofing = 'vidrio laminado de seguridad';
  } else if (RegExp(r'fibrocemento|uralita').hasMatch(rt)) {
    roofing = 'placa de fibrocemento sin amianto';
  } else if (RegExp(r'sin cubierta|abierta|lamas|celosia|vegetal|toldo').hasMatch(rt)) {
    roofing = 'sin cubierta (pérgola abierta)';
  } else if (type == StructureType.entreplanta) {
    final e = mm('lagrimada');
    roofing = RegExp(r'tramex|rejilla').hasMatch(rt)
        ? 'rejilla tramex'
        : (RegExp(r'colaborante|hormigon').hasMatch(rt)
            ? 'chapa colaborante + losa de hormigón'
            : (RegExp(r'tablero|madera|fenolico|osb').hasMatch(rt)
                ? 'tablero fenólico/madera'
                : 'chapa lagrimada${e != null ? ' $e mm' : ''}'));
  } else if (_catalogRoof(rt) case final c?) {
    // materiales del catálogo sin regla propia (chapa ondulada, placa asfáltica…)
    final e = mm('chapa|ondulada|asfaltica');
    roofing = '${c.fichaText}${e != null ? ' $e mm' : ''}';
    if (c.id == 'chapa-ondulada' && RegExp(r'calamina').hasMatch(rt)) notes.add('«Calamina» = chapa ondulada galvanizada.');
  } else if (RegExp(r'chapa grecada|chapa|calaminon').hasMatch(rt)) {
    final e = mm('chapa|calaminon');
    roofing = 'chapa grecada${e != null ? ' $e mm' : ''}';
    if (RegExp(r'calaminon').hasMatch(rt)) notes.add('«Calaminón» = chapa grecada (trapezoidal).');
  }

  // --- Nieve ----------------------------------------------------------------
  double snow = 0.4;
  bool snowSet = false;
  for (final e in _snowCities.entries) {
    if (t.contains(e.key)) {
      snow = e.value;
      snowSet = true;
      notes.add('Nieve: sk = ${e.value} kN/m² (capital ${e.key}, CTE DB-SE-AE tabla 3.8).');
      break;
    }
  }
  final alt = RegExp(r'(?:altitud|cota)\s*(?:de)?\s*(\d{3,4})\s*m').firstMatch(t);
  if (alt != null) {
    final h = double.parse(alt[1]!);
    snow = math.max(snow, _snowFromAltitude(h));
    snowSet = true;
    notes.add('Nieve estimada por altitud ${h.toStringAsFixed(0)} m: ${snow.toStringAsFixed(2)} kN/m² (aprox., verificar CTE anejo E).');
  }
  final sn = RegExp(r'nieve\s*(?:de)?\s*(\d+(?:\.\d+)?)\s*(kn|kg)').firstMatch(t);
  if (sn != null) {
    final v = double.parse(sn[1]!);
    snow = sn[2] == 'kg' ? v / 100 : v;
    snowSet = true;
  } else if (!snowSet && RegExp(r'montana|pirineo|sierra|nieva mucho|zona de nieve').hasMatch(t)) {
    snow = 1.5;
    notes.add('Zona de montaña: se toma nieve 1,5 kN/m² (verificar con la altitud real).');
  }
  if (!type.hasRoof) snow = 0;

  // --- Viento ---------------------------------------------------------------
  double wind = 0.45;
  final wz = RegExp(r'zona (?:eolica )?([abc])\b').firstMatch(t);
  if (wz != null) {
    wind = {'a': 0.42, 'b': 0.45, 'c': 0.52}[wz[1]]!;
  } else if (_windZoneC.any(t.contains)) {
    wind = 0.52;
  }
  final indoorType = type == StructureType.entreplanta ||
      type == StructureType.estanteria ||
      (type == StructureType.portico && !t.contains('exterior'));
  if (RegExp(r'interior|dentro de (?:una )?nave|bajo cubierta').hasMatch(t) || indoorType) {
    wind = 0;
  }

  // --- Sobrecarga de uso ---------------------------------------------------
  double live = 0;
  String use = '';
  if (type == StructureType.entreplanta) {
    if (RegExp(r'almacen|stock|estanteria|palet|archivo').hasMatch(t)) {
      live = 5;
      use = 'almacenamiento';
    } else if (RegExp(r'tienda|comercial|publico').hasMatch(t)) {
      live = 5;
      use = 'zona comercial (D)';
    } else if (RegExp(r'trastero').hasMatch(t)) {
      live = 3;
      use = 'trastero (A2)';
    } else if (RegExp(r'oficina|despacho').hasMatch(t)) {
      live = 2;
      use = 'administrativo (B)';
    } else if (RegExp(r'vivienda|dormitorio|habitacion|casa|loft').hasMatch(t)) {
      live = 2;
      use = 'vivienda (A1)';
    } else if (RegExp(r'maquina|instalacion|equipos').hasMatch(t)) {
      live = 5;
      use = 'instalaciones / maquinaria ligera';
    } else {
      live = 3;
      use = 'uso general (supuesto)';
      notes.add('Uso de la entreplanta no indicado: se toman 3 kN/m².');
    }
  } else if (type == StructureType.escalera) {
    final pub = RegExp(r'publica|comercial|industrial|incendio|emergencia|evacuacion|colegio').hasMatch(t);
    live = pub ? 4 : 3;
    use = pub ? 'escalera de uso público / evacuación' : 'escalera de uso privado';
  } else if (type == StructureType.pasarela) {
    if (RegExp(r'peatonal|publica|puente').hasMatch(t)) {
      live = 5;
      use = 'pasarela peatonal pública (aglomeración)';
    } else if (RegExp(r'mantenimiento|inspeccion|acceso a maquina').hasMatch(t)) {
      live = 2;
      use = 'pasarela de mantenimiento (EN ISO 14122-2)';
    } else {
      live = 3;
      use = 'pasarela de acceso (uso general)';
    }
  } else if (type == StructureType.barandilla) {
    if (RegExp(r'estadio|grada|aglomeracion|concierto').hasMatch(t)) {
      live = 3.0;
      use = 'zona de aglomeración (C5)';
    } else if (RegExp(r'publica|comercial|colegio|oficina|industrial|hotel').hasMatch(t)) {
      live = 1.6;
      use = 'zona pública / comercial';
    } else {
      live = 0.8;
      use = 'uso residencial / privado';
    }
  } else if (type == StructureType.torre && RegExp(r'plataforma|mirador|atalaya').hasMatch(t)) {
    live = 3;
    use = 'plataforma accesible';
  } else if (!type.hasRoof) {
    live = 0;
    use = '';
  } else {
    live = 0.4; // G1: cubiertas accesibles solo para conservación
    use = 'cubierta accesible solo para conservación (G1)';
  }
  final q = RegExp(r'(?:carga|sobrecarga|uso de|soportar|aguante)\D{0,20}(\d+(?:\.\d+)?)\s*(kg|kn)\s*/?\s*m(?:2|²)')
      .firstMatch(t);
  if (q != null) {
    final v = double.parse(q[1]!);
    live = q[2] == 'kg' ? v / 100 : v;
    use = '${use.isEmpty ? '' : '$use, '}carga indicada ${live.toStringAsFixed(2)} kN/m²';
  }

  // --- Acero, acabado, barandilla -----------------------------------------
  final given = gradeFromText(t);
  SteelGrade grade = given ?? s275;
  if (given != null) notes.add('Material: ${given.name} – ${given.description}');
  String finish = 'pintado (imprimación + esmalte)';
  final named = RegExp(r'(negro|blanco|gris antracita|antracita|gris|verde|rojo|marron|azul|oxiron|ral ?\d{4})')
      .firstMatch(t)?[1];
  // El color va con su RAL para que el render y la foto IA lo cojan tal cual
  // («lacado en negro (RAL 9005)», «lacado en RAL 7016 (gris antracita)»).
  final ral = ralFromText(t);
  final String? color = ral == null
      ? named
      : (named != null && !named.startsWith('ral') && named != 'oxiron')
          ? '$named (RAL ${ral.code})'
          : 'RAL ${ral.code} (${ral.name.toLowerCase()})';
  if (grade.kind == MaterialKind.aluminium) {
    finish = t.contains('lacad') || color != null ? 'aluminio lacado en ${color ?? 'blanco'}' : 'aluminio anodizado';
  } else if (grade.kind == MaterialKind.stainless) {
    finish = RegExp(r'pulid|brillo|espejo').hasMatch(t) ? 'inox pulido brillante' : 'inox satinado (grano 240)';
  } else if (t.contains('galvaniz')) {
    finish = 'galvanizado en caliente';
    if (t.contains('lacad') || t.contains('pintad')) finish = 'galvanizado + lacado${color != null ? ' en $color' : ''}';
  } else if (t.contains('corten') || grade.kind == MaterialKind.weathering) {
    finish = 'acero corten (pátina natural)';
  } else if (t.contains('oxiron')) {
    finish = 'oxirón (pintura forja) en ${ral == null ? 'negro forja' : 'RAL ${ral.code} (${ral.name.toLowerCase()})'}';
  } else if (t.contains('lacad') || color != null) {
    finish = 'lacado en ${color ?? 'negro'}';
  }
  final noRail = RegExp(r'sin barandilla').hasMatch(t);
  final railing = switch (type) {
    StructureType.entreplanta || StructureType.escalera || StructureType.pasarela || StructureType.barandilla =>
      !noRail || type == StructureType.barandilla,
    StructureType.torre => !noRail && RegExp(r'plataforma|mirador|atalaya|barandilla').hasMatch(t),
    _ => RegExp(r'barandilla').hasMatch(t),
  };

  // --- Cargas concentradas, niveles y subtipo ------------------------------
  double pointLoad = 0;
  final liters = RegExp(r'(\d+(?:\.\d+)?)\s*(litros|l\b|m3|m³|metros cubicos)').firstMatch(t);
  final mass = RegExp(r'(\d+(?:\.\d+)?)\s*(kg|kilos|t\b|tn\b|toneladas)(?!\s*/\s*m)').firstMatch(t);
  final pal = RegExp(r'(\d+)\s*(?:pales|palets|paletas|pale|palet)\s*(?:de\s*)?(\d+(?:\.\d+)?)\s*(kg|t)').firstMatch(t);
  if (pal != null) {
    final kg = double.parse(pal[2]!) * (pal[3] == 't' ? 1000 : 1);
    pointLoad = int.parse(pal[1]!) * kg / 100;
  } else if (liters != null) {
    final v = double.parse(liters[1]!);
    final l = liters[2]!.startsWith('m') ? v * 1000 : v;
    pointLoad = l / 100 * 1.1; // agua + 10 % del propio depósito
    notes.add('Depósito de ${l.toStringAsFixed(0)} l: carga ${(pointLoad).toStringAsFixed(1).replaceAll('.', ',')} kN (agua + 10 % del depósito).');
  } else if (mass != null) {
    final v = double.parse(mass[1]!);
    pointLoad = mass[2]!.startsWith('t') ? v * 10 : v / 100;
  }
  final lv = RegExp(r'(\d+)\s*(niveles|alturas|baldas|estantes|pisos|plantas|tramos)').firstMatch(t);
  int levels = lv != null ? int.parse(lv[1]!) : 0;
  String variant = '';
  String infill() => RegExp(r'chapa|ciega|opaca|panel').hasMatch(t)
      ? 'chapa'
      : (RegExp(r'malla|rejilla|electrosoldada|simple torsion').hasMatch(t) ? 'malla' : 'barrotes');
  switch (type) {
    case StructureType.cancela:
      final sliding = RegExp(r'corred|deslizante|autoportante').hasMatch(t);
      final two = RegExp(r'dos hojas|2 hojas|doble hoja').hasMatch(t) ||
          (!sliding && !RegExp(r'una hoja|1 hoja').hasMatch(t) && length > 2.5);
      variant = '${sliding ? (t.contains('autoportante') ? 'corredera autoportante' : 'corredera') : 'abatible'}'
          '${sliding ? '' : (two ? ' 2 hojas' : ' 1 hoja')} · ${infill()}';
      break;
    case StructureType.valla:
      variant = isWindowGrille(t) ? 'reja · ${infill() == 'chapa' ? 'barrotes' : infill()}' : infill();
      break;
    case StructureType.barandilla:
      final form = railForm(t);
      final toe = form != 'pasamanos a pared' &&
          (t.contains('rodapie') || RegExp(r'industrial|nave|fabrica|mantenimiento|pasarela|plataforma').hasMatch(t));
      final pots = form == 'sobre peto' && (readParapetRail(t)?.pots ?? false);
      variant = '$form${toe ? ' · rodapié' : ''}${pots ? ' · tiestos' : ''}';
      break;
    case StructureType.cercha:
      variant = '${RegExp(r'pilares|columnas|soportes metalicos').hasMatch(t) ? 'sobre pilares' : 'sobre muros'}'
          '${RegExp(r'plana|cordones paralelos|viga celosia|viga en celosia').hasMatch(t) || slope < 8 ? ' · cordones paralelos' : ' · a dos aguas'}';
      break;
    case StructureType.poste:
      variant = RegExp(r'cartel|letrero|publicitari|rotulo|totem|pantalla').hasMatch(t)
          ? 'cartel'
          : (RegExp(r'farola|baculo').hasMatch(t) ? 'farola' : 'mástil');
      break;
    case StructureType.torre:
      variant = RegExp(r'deposito|aljibe|tanque|litros|silo').hasMatch(t)
          ? 'depósito'
          : (RegExp(r'bancada|maquina|mesa|banco').hasMatch(t) ? 'bancada' : 'plataforma');
      if (pointLoad == 0) {
        pointLoad = variant == 'plataforma' ? 0 : 20;
        if (variant != 'plataforma') notes.add('Carga no indicada: se suponen 2000 kg (20 kN).');
      }
      break;
    case StructureType.estanteria:
      final pallets = RegExp(r'pale|palet|paleta|rack|carretilla').hasMatch(t);
      variant = pallets ? 'palés' : 'baldas';
      if (levels == 0) levels = math.max(2, (height / (pallets ? 1.5 : 0.5)).floor());
      if (pointLoad == 0) {
        pointLoad = pallets ? 16 : 1.5;
        notes.add(pallets
            ? 'Carga no indicada: 2 palés de 800 kg por nivel y vano.'
            : 'Carga no indicada: 150 kg por balda.');
      }
      break;
    case StructureType.portico:
      if (pointLoad == 0) {
        pointLoad = 10;
        notes.add('Carga no indicada: polipasto de 1000 kg.');
      }
      break;
    case StructureType.pasarela:
      variant = live <= 2 ? 'mantenimiento' : (live >= 5 ? 'peatonal pública' : 'acceso');
      break;
    case StructureType.escalera:
      variant = '${stairForm(t)}${RegExp(r'exterior|intemperie|fachada').hasMatch(t) ? ' · exterior' : ''}';
      break;
    default:
      break;
  }
  if (type == StructureType.escalera || type == StructureType.pasarela) {
    roofing = RegExp(r'lagrimada|chapa').hasMatch(t) ? 'chapa lagrimada' : 'rejilla tramex';
  } else if (type == StructureType.torre) {
    roofing = variant == 'plataforma' || RegExp(r'tramex|rejilla').hasMatch(t) ? 'rejilla tramex' : '';
  } else if (!type.hasRoof && type != StructureType.entreplanta) {
    roofing = '';
  }

  // --- Validaciones de rango ----------------------------------------------
  if (type == StructureType.cercha && width > 30) {
    notes.add('Luz > 30 m: cercha fuera del rango habitual de taller; requiere cálculo específico y montaje por tramos.');
  }
  if (type == StructureType.nave && width > 30) {
    notes.add('Luz > 30 m: fuera del rango del predimensionado con pórticos de alma llena; considere celosía.');
  }
  if (height > 15) notes.add('Altura > 15 m: el predimensionado pierde fiabilidad.');

  return StructureSpec(
    type: type,
    length: length,
    width: width,
    height: height,
    slopePct: slope,
    bay: bay,
    roofing: roofing,
    cladding: cladding,
    parts: parts,
    snow: snow,
    wind: wind,
    liveLoad: live,
    use: use,
    grade: grade,
    railing: railing,
    finish: finish,
    pointLoad: pointLoad,
    levels: levels,
    variant: variant,
    notes: notes,
    fab: readFabrication(t),
    site: site,
  );
}

/// Aproximación de sk por altitud (interpolación conservadora a partir de las
/// tablas del anejo E del CTE DB-SE-AE para zonas de interior).
double _snowFromAltitude(double h) {
  const pts = [
    [0.0, 0.4],
    [200.0, 0.5],
    [400.0, 0.6],
    [600.0, 0.9],
    [800.0, 1.2],
    [1000.0, 1.6],
    [1200.0, 2.1],
    [1400.0, 2.7],
    [1600.0, 3.4],
    [1800.0, 4.2],
  ];
  if (h <= 0) return 0.4;
  for (var i = 1; i < pts.length; i++) {
    if (h <= pts[i][0]) {
      final f = (h - pts[i - 1][0]) / (pts[i][0] - pts[i - 1][0]);
      return pts[i - 1][1] + f * (pts[i][1] - pts[i - 1][1]);
    }
  }
  return 4.2;
}

// ---------------------------------------------------------------------------
// Perfiles / materiales por partes de la estructura
// ---------------------------------------------------------------------------

const Map<String, String> _partWords = {
  'pilares': r'pilar(?:es)?|columnas?|soportes?|postes?|pies derechos|patas',
  'vigas': r'vigas?(?! de atado)(?! carril)|dinteles?|jacenas?|largueros?',
  'correas': r'correas?',
  'arriostramiento': r'tirantes?|cruces(?: de san andres)?|cruz de san andres|arriostramientos?|contravientos?|diagonales|riostras?',
  'viguetas': r'viguetas?',
  'zancas': r'zancas?',
  'barandilla': r'barandillas?|pasamanos',
  'cordones': r'cordon(?:es)?(?: superior(?:es)?| inferior(?:es)?)?',
};

/// Interpreta la designación de un perfil o familia en un fragmento de texto.
/// Devuelve un perfil exacto ("HEB 220"), un prefijo ("SHS 80x*": espesor a
/// elegir) o una familia (heb, ipe, upn, shs, rhs, tubo, angle, round).
String? _profileIn(String w, List<String> notes) {
  // series con el peso en el nombre: «UB 203x133x25», «UC 203x203x46», «HD 400x216», «IPE 750x147»
  final wt = RegExp(r'(?<![a-z])(ub|uc|hd|ipe)\s*(\d{3})\s*x\s*(\d{2,3})(?:\s*x\s*(\d{2,3}))?(?![\d.])').firstMatch(w);
  if (wt != null) {
    final fam = wt[1]!;
    final name = '${fam.toUpperCase()} ${wt[2]}x${wt[3]}${wt[4] == null ? '' : 'x${wt[4]}'}';
    if (profileByName(name) != null) return name;
    notes.add('$name no está en el catálogo: la app elige el ${fam.toUpperCase()} adecuado.');
    return fam;
  }
  // americanas: «W 8x31», «IPR 10x22» (canto en pulgadas x libras por pie), «IPS 8x18.4»
  final us = RegExp(r'(?<![a-z0-9])(w|wf|ipr|ir|ips)\s*(\d{1,2})\s*x\s*(\d{1,3}(?:\.\d)?)(?![\d.])').firstMatch(w);
  if (us != null) {
    final fam = us[1] == 'ips' ? 'S' : 'W';
    final name = '$fam ${us[2]}x${us[3]}';
    if (profileByName(name) != null) return name;
    notes.add('$name no está en el catálogo: la app elige el perfil $fam adecuado.');
    return fam.toLowerCase();
  }
  // variantes del IPE: «IPE A 200» (aligerado), «IPE O 300» (reforzado)
  final ipx = RegExp(r'(?<![a-z])ipe\s*([ao])\s*(\d{2,3})(?!\d)').firstMatch(w);
  if (ipx != null) {
    final name = 'IPE ${ipx[1]!.toUpperCase()} ${ipx[2]}';
    if (profileByName(name) != null) return name;
    return 'ipe${ipx[1]}';
  }
  final open = RegExp(r'(?<![a-z])(ipe|ipn|heaa|he aa|hea a|heb|hea|hem|upn|upe|uap)\s*(\d{2,4})(?!\d)').firstMatch(w);
  if (open != null) {
    final fam = open[1]!.startsWith('he') && open[1]!.length > 3 ? 'heaa' : open[1]!;
    final n = open[2]!;
    final name = '${fam.toUpperCase()} $n';
    if (profileByName(name) != null) return name;
    notes.add('$name no está en el catálogo: la app elige el ${fam.toUpperCase()} adecuado.');
    return fam;
  }
  // carriles por su nombre («carril A75», «carril 54E1»)
  final rail = RegExp(r'(?<![a-z])(?:carril(?:es)?|riel(?:es)?|rail)\s*(?:de\s+grua\s*)?(a\s?\d{2,3}|s\s?\d{2}|\d{2}\s?e1)(?![a-z0-9])').firstMatch(w);
  if (rail != null) {
    final name = 'Carril ${rail[1]!.replaceAll(' ', '').toUpperCase()}';
    if (profileByName(name) != null) return name;
  }
  // tubo por pulgadas («tubo de 1 1/2 pulgadas», «tubo de 2"»)
  final inch = RegExp(r'(?:tubos?|tuberias?|canos?)\s*(?:redondos?\s*|de\s+hierro\s*|galvanizados?\s*)?(?:de\s*)?(media|\d\s+\d/\d|\d/\d|\d)\s*(?:pulgadas?|"|pulg(?![a-z]))')
      .firstMatch(w);
  if (inch != null) {
    final d = pipeDiameter(inch[1] == 'media' ? '1/2' : inch[1]!);
    if (d != null) {
      for (final p in seriesById('gas')!.profiles) {
        if ((p.h - d).abs() < 0.05) return p.name;
      }
    }
  }
  // chapa plegada sin labios: «U plegada 100x50x3», «angular plegado 40x40x2»
  final uf = RegExp(r'(?<![a-z])(?:perfil(?:es)?\s+)?(?:en\s+)?u\s+(?:plegad[ao]s?|conformad[ao]s?|de chapa)\s*(?:de\s*)?(?:(\d{2,3})\s*x\s*(\d{2,3})\s*x\s*(\d(?:\.\d)?))?(?![\d.])')
      .firstMatch(w);
  if (uf != null) {
    if (uf[1] != null) {
      final name = 'U plegada ${uf[1]}x${uf[2]}x${uf[3]}';
      if (profileByName(name) != null) return name;
    }
    return 'uplegada';
  }
  final lf = RegExp(r'(?<![a-z])(?:angular(?:es)?|angulos?|l)\s+(?:plegad[ao]s?|de chapa)\s*(?:de\s*)?(?:(\d{2,3})\s*x\s*(\d{2,3})\s*x\s*(\d(?:\.\d)?))?(?![\d.])')
      .firstMatch(w);
  if (lf != null) {
    if (lf[1] != null) {
      final a = int.parse(lf[1]!), b = int.parse(lf[2]!);
      final name = 'L plegado ${a > b ? a : b}x${a > b ? b : a}x${lf[3]}';
      if (profileByName(name) != null) return name;
    }
    return 'lplegado';
  }
  final sg = RegExp(r'(?<![a-z])sigmas?\s*(?:de\s*)?(\d{3})?(?:\s*x\s*(\d{2,3})\s*x\s*(\d{1,2})\s*x\s*(\d(?:\.\d)?))?(?![\d.])').firstMatch(w);
  if (sg != null) {
    if (sg[4] != null) {
      final name = 'Sigma ${sg[1]}x${sg[2]}x${sg[3]}x${sg[4]}';
      if (profileByName(name) != null) return name;
    }
    if (sg[1] != null && allProfiles.any((p) => p.name.startsWith('Sigma ${sg[1]}x'))) return 'Sigma ${sg[1]}x*';
    return 'sigma';
  }
  // conformados de chapa plegada: correas C y Z, omegas
  final cz = RegExp(r'(?<![a-z0-9.])(?:perfil(?:es)?\s+(?:en\s+)?)?([cz])\s*(\d{2,3})(?:\s*x\s*(\d{2,3})\s*x\s*(\d{1,2})\s*x\s*(\d(?:\.\d+)?))?(?![\d.])')
      .firstMatch(w);
  if (cz != null) {
    final f = cz[1]!.toUpperCase();
    if (cz[3] != null) {
      final name = '$f ${cz[2]}x${cz[3]}x${cz[4]}x${cz[5]}';
      if (profileByName(name) != null) return name;
    }
    final pre = '$f ${cz[2]}x';
    if (allProfiles.any((p) => p.name.startsWith(pre))) return '$pre*';
    return cz[1]!;
  }
  if (RegExp(r'^\s*(?:de\s+|en\s+|tipo\s+)?(?:perfil(?:es)?\s+(?:en\s+)?)?([cz])(?![a-z0-9])|perfil(?:es)?\s+(?:en\s+)?[cz](?![a-z0-9])|(?<![a-z])zetas?(?![a-z])')
      .hasMatch(w)) {
    final m = RegExp(r'(?<![a-z])([cz])(?![a-z0-9])|zeta').firstMatch(w)!;
    return m[0]!.startsWith('z') ? 'z' : 'c';
  }
  final om = RegExp(r'(?<![a-z])omegas?\s*(?:de\s*)?(\d{2,3})?(?:\s*x\s*(\d{2,3})\s*x\s*(\d(?:\.\d+)?))?').firstMatch(w);
  if (om != null) {
    if (om[3] != null) {
      final name = 'Omega ${om[1]}x${om[2]}x${om[3]}';
      if (profileByName(name) != null) return name;
    }
    if (om[1] != null && allProfiles.any((p) => p.name.startsWith('Omega ${om[1]}x'))) return 'Omega ${om[1]}x*';
    return 'omega';
  }
  final lm = RegExp(r'(?<![a-z])(?:l|angular(?:es)?|angulos?)\s*(?:de\s*)?(\d{2,3})\s*x\s*(?:(\d{2,3})\s*x\s*)?(\d{1,2})(?![\d.])').firstMatch(w);
  if (lm != null) {
    final a = int.parse(lm[1]!), b = lm[2] == null ? a : int.parse(lm[2]!);
    final name = a == b ? 'L ${lm[1]}x${lm[3]}' : 'L ${a > b ? a : b}x${a > b ? b : a}x${lm[3]}';
    return profileByName(name) != null ? name : (a == b ? 'angle' : 'ld');
  }
  final tt = RegExp(r'(?<![a-z])(?:perfil(?:es)?\s+(?:en\s+)?t|tes?|t)\s*(?:de\s*)?(\d{2,3})(?:\s*x\s*(?:\d{2,3}\s*x\s*)?(\d{1,2}(?:\.\d)?))(?![\d.])')
      .firstMatch(w);
  if (tt != null) {
    final name = 'T ${tt[1]}x${tt[2]}';
    return profileByName(name) != null ? name : 't';
  }
  if (RegExp(r'(?<![a-z])perfil(?:es)?\s+(?:en\s+)?t(?![a-z0-9])').hasMatch(w)) return 't';
  // cuadradillo macizo («cuadradillo de 12», «cuadradillo 16x16»); con espesor es tubo
  final sq = RegExp(r'(?<![a-z])cuadradillos?\s*(?:macizos?\s*)?(?:de\s*)?(\d{1,3})(?:\s*x\s*(\d{1,3}))?(?:\s*mm)?(?![\d.]|\s*x)')
      .firstMatch(w);
  if (sq != null && (sq[2] == null || sq[2] == sq[1])) {
    final name = 'Cuadradillo ${sq[1]}';
    if (profileByName(name) != null) return name;
  }
  // llanta / pletina con medidas
  final fl = RegExp(r'(?<![a-z])(?:pletinas?|llantas?|platabandas?|flejes?)\s*(?:de\s*)?(\d{2,3})\s*x\s*(\d{1,2})(?![\d.])').firstMatch(w);
  if (fl != null) {
    final a = int.parse(fl[1]!), b = int.parse(fl[2]!);
    final name = 'Pletina ${a > b ? a : b}x${a > b ? b : a}';
    return profileByName(name) != null ? name : 'flat';
  }
  final tb = RegExp(r'(?:(shs|rhs|tubos?(?: estructural(?:es)?)?(?: cuadrados?| rectangular(?:es)?)?|tubular(?:es)?|cuadradillos?)\s*(?:de\s*)?)?'
          r'(?<![\d.])(\d{2,3})\s*x\s*(\d{1,3}(?:\.\d)?)(?:\s*x\s*(\d{1,2}(?:\.\d)?))?(?![\d.])(?!\s*(?:m|cm)\b)')
      .firstMatch(w);
  if (tb != null) {
    final a = double.parse(tb[2]!), b = double.parse(tb[3]!);
    final t = tb[4] == null ? null : double.parse(tb[4]!);
    String n(double v) => v.toStringAsFixed(v % 1 == 0 ? 0 : 1);
    if (tb[1] != null || (a >= 20 && (b >= 20 || t == null && b <= 12))) {
      if (t == null && b <= 12 && tb[1] != null) {
        // "SHS 100x5" (lado x espesor)
        final name = 'SHS ${n(a)}x${n(b)}';
        return profileByName(name) != null ? name : 'SHS ${n(a)}x*';
      }
      if (b >= 20) {
        final square = a == b;
        if (t != null) {
          final name = square ? 'SHS ${n(a)}x${n(t)}' : 'RHS ${n(math.max(a, b))}x${n(math.min(a, b))}x${n(t)}';
          if (profileByName(name) != null) return name;
        }
        final pre = square ? 'SHS ${n(a)}x' : 'RHS ${n(math.max(a, b))}x${n(math.min(a, b))}x';
        if (allProfiles.any((p) => p.name.startsWith(pre))) return '$pre*';
        notes.add('Tubo ${n(a)}x${n(b)} no está en el catálogo: la app elige el tubo adecuado.');
        return square ? 'shs' : 'rhs';
      }
    }
  }
  // el tubo redondo va antes que el redondo macizo («tubo redondo 48x3» no es un R48)
  final chs = RegExp(r'(?:chs|tubos? (?:redondos?|circular(?:es)?))\s*(?:de\s*)?(?:ø\s*|diametro\s*)?(\d{1,3}(?:\.\d)?)(?:\s*x\s*(\d+(?:\.\d{1,2})?))?')
      .firstMatch(w);
  if (chs != null) {
    final d = double.parse(chs[1]!);
    final t = chs[2] == null ? null : double.parse(chs[2]!);
    // el diámetro comercial más cercano (48 → 48,3) y, si se da, su espesor
    final c = allProfiles
        .where((p) => p.name.startsWith('CHS ') && (p.h - d).abs() < 1.5 && (t == null || (p.tw - t).abs() < 0.2))
        .toList()
      ..sort((a, b) {
        final k = (a.h - d).abs().compareTo((b.h - d).abs());
        return k != 0 ? k : (t == null ? 0 : (a.tw - t).abs().compareTo((b.tw - t).abs()));
      });
    // sin espesor, mejor el diámetro estructural (60 → 60,3) que el de cerrajería
    final st = t == null ? c.where((p) => p.tw >= 2.5).toList() : c;
    if (st.isNotEmpty) return t == null ? '${st.first.name.split('x').first}x*' : st.first.name;
    if (c.isNotEmpty) return t == null ? '${c.first.name.split('x').first}x*' : c.first.name;
    return 'chs';
  }
  if (RegExp(r'(?<![a-z])(chs|tubos? (?:redondos?|circular(?:es)?))(?![a-z])').hasMatch(w)) return 'chs';
  final rd = RegExp(r'(?<![a-z])(?:(?:redondos?|varillas?|barras?|cables?)\s*(?:macizos?\s*)?(?:de\s*)?(?:ø\s*|diametro\s*|d\s*)?|r\s*)(\d{1,3})(?:\s*mm)?(?![\d.x])')
      .firstMatch(w);
  if (rd != null) {
    final name = 'R${rd[1]}';
    return profileByName(name) != null ? name : 'round';
  }
  if (RegExp(r'(?<![a-z])(redondos?|varillas?|barras? macizas?|cables?)(?![a-z])').hasMatch(w)) return 'round';
  if (RegExp(r'(?<![a-z])(angular(?:es)?|angulos?|perfil(?:es)? (?:en )?l)(?![a-z])').hasMatch(w)) return 'angle';
  if (RegExp(r'(?<![a-z])(pletinas?|llantas?|platabandas?)(?![a-z])').hasMatch(w)) return 'flat';
  if (RegExp(r'(?<![a-z])(rhs|tubos? rectangular(?:es)?)(?![a-z])').hasMatch(w)) return 'rhs';
  if (RegExp(r'(?<![a-z])(shs|tubos? cuadrados?|cuadradillos?)(?![a-z])').hasMatch(w)) return 'shs';
  if (RegExp(r'(?<![a-z])(tubos?|tubular(?:es)?)(?![a-z])').hasMatch(w)) return 'tubo';
  final fx = RegExp(r'(?<![a-z])ipe\s*([ao])(?![a-z0-9])\s*$').firstMatch(w.trimRight());
  if (fx != null) return 'ipe${fx[1]}';
  final fam = RegExp(r'(?<![a-z])(ipe|ipn|heaa|heb|hea|hem|upn|upe|uap|ub|uc|hd|ipr|ips)(?![a-z])').firstMatch(w);
  if (fam != null) {
    return switch (fam[1]!) { 'ipr' => 'w', 'ips' => 's', final f => f };
  }
  if (RegExp(r'(?<![a-z])(?:perfil(?:es)?|vigas?)\s+w(?![a-z0-9])').hasMatch(w)) return 'w';
  if (RegExp(r'perfil(?:es)? (?:en )?u(?![a-z])').hasMatch(w)) return 'upn';
  if (RegExp(r'perfil(?:es)? (?:en )?(?:doble t|i)(?![a-z])').hasMatch(w)) return 'ipe';
  if (RegExp(r'perfil(?:es)? (?:en )?h(?![a-z])').hasMatch(w)) return 'heb';
  return null;
}

/// Perfiles o familias que el usuario impone a cada parte de la estructura
/// ("pilares HEB 220, correas de tubo, tirantes de redondo"). Lo no indicado
/// lo elige la app.
Map<String, String> partProfiles(String t, [List<String>? notes]) {
  final out = <String, String>{};
  final ns = notes ?? <String>[];
  final all = RegExp('(?<![a-z])(?:${_partWords.values.join('|')})(?![a-z])');
  for (final e in _partWords.entries) {
    for (final m in RegExp('(?<![a-z])(?:${e.value})(?![a-z])').allMatches(t)) {
      // ventana: hasta la siguiente coma/punto o la siguiente parte
      var end = t.length;
      final stop = RegExp(r'[,;.](?!\d)|\s+(?:y|e)\s+').firstMatch(t.substring(m.end));
      if (stop != null) end = m.end + stop.start;
      final next = all.firstMatch(t.substring(m.end));
      if (next != null && m.end + next.start < end) end = m.end + next.start;
      if (end - m.end > 48) end = m.end + 48;
      final w = t.substring(m.end, end);
      // evita "pilares de 3 m", "barandilla de 1 m de alto"
      final p = _profileIn(w, ns);
      if (p != null) {
        out.putIfAbsent(e.key, () => p);
        break;
      }
    }
  }
  // Forma inversa: "HEB 200 en (los) pilares", "tubo 80x80 para las vigas"
  final inv = RegExp('([a-z0-9 .x]{2,32}?)\\s+(?:en|para)\\s+(?:los\\s+|las\\s+|el\\s+|la\\s+)?(${_partWords.values.join('|')})(?![a-z])');
  for (final m in inv.allMatches(t)) {
    final p = _profileIn(m[1]!, ns);
    if (p == null) continue;
    for (final e in _partWords.entries) {
      if (RegExp('^(?:${e.value})\$').hasMatch(m[2]!)) out.putIfAbsent(e.key, () => p);
    }
  }
  // "estructura de tubo", "todo en tubo": se aplica a pilares y vigas no indicados
  final g = RegExp(r'(?:estructura|todo|toda)\s+(?:de|en|con)\s+(?:perfiles?\s+)?([a-z0-9 .x]{3,30})').firstMatch(t);
  if (g != null) {
    final p = _profileIn(g[1]!, ns);
    if (p != null && !RegExp(r'\d').hasMatch(p)) {
      out.putIfAbsent('pilares', () => p);
      out.putIfAbsent('vigas', () => p);
    }
  }
  return out;
}

/// Cubierta del catálogo de materiales que no tiene regla propia en el
/// intérprete (las de siempre se leen arriba con su espesor).
BuildMaterial? _catalogRoof(String t) {
  const own = {'chapa-grecada', 'panel-sandwich', 'panel-sandwich-teja', 'teja', 'fotovoltaica', 'fibrocemento', 'lamas'};
  for (final m in materialsIn(t, groups: {MatGroup.cubierta})) {
    if (!own.contains(m.id) && !m.id.startsWith('policarbonato') && m.fichaText != null) return m;
  }
  return null;
}

// ---------------------------------------------------------------------------
// Secciones de perfil y barandilla sobre peto
// ---------------------------------------------------------------------------

const _barWords = r'llantas?|pletinas?|platabandas?|liston(?:es)?|tubos?|perfil(?:es)?|angular(?:es)?|angulos?|shs|rhs|chs|'
    r'cuadradillos?|redondos?|chapas?|barrotes?|montantes?|pasamanos|largueros?|travesanos?|barras?|varillas?|ipe|ipn|heb|hea|upn|upe|'
    r'heaa|hem|uap|ub|uc|hd|ipr|ips|sigmas?|omegas?|u plegad[ao]s?|correas?';

/// Tapa en el texto las medidas que son secciones o piezas de perfil
/// («llanta de 30x5 mm», «listones de 20x50 mm», «170 mm de llanta», «tubo
/// 80x80») para que no se lean como medidas de la estructura.
String maskSections(String t) {
  String blank(Match m) => ' ' * m[0]!.length;
  const n = r'\d+(?:\.\d+)?';
  var s = t;
  // perfil + (hasta 30 letras) + AxB(xC)
  s = s.replaceAllMapped(
      RegExp('(?<![a-z])(?:$_barWords)(?![a-z])[a-z ]{0,30}?($n\\s*x\\s*$n(?:\\s*x\\s*$n)?)\\s*(?:mm)?'), (m) {
    final full = m[0]!;
    final i = full.indexOf(m[1]!);
    return '${full.substring(0, i)}${' ' * (full.length - i)}';
  });
  // AxB(xC) mm pequeño (≤ 400 mm): es una sección
  s = s.replaceAllMapped(RegExp('(?<![\\d.])($n)\\s*x\\s*($n)(?:\\s*x\\s*$n)?\\s*mm(?![a-z])'), (m) {
    final a = double.parse(m[1]!), b = double.parse(m[2]!);
    return math.max(a, b) <= 400 ? blank(m) : m[0]!;
  });
  // «170 mm de llanta», «2 m de tubo»: largo de una pieza
  s = s.replaceAllMapped(RegExp('(?<![\\d.])$n\\s*(?:mm|cm)\\s+de\\s+(?:$_barWords)(?![a-z])'), blank);
  return s;
}

/// Barandilla que va encima del peto del balcón (a caballo de la albardilla):
/// montantes de llanta en U invertida con una cara por fuera (altura
/// exterior), un vuelo hacia dentro y otra cara por el interior del peto, donde
/// se ancla. Relleno de listones horizontales y, si se pide, soporte de tiestos.
class ParapetRail {
  final double outer; // m que sobresale por fuera, sobre el peto
  final double inner; // m de la cara interior (de arriba al anclaje)
  final double depth; // m de vuelo hacia el interior (ancho de la albardilla)
  final int slats; // listones horizontales
  final SteelProfile slat;
  final SteelProfile post;
  final int posts; // 0 = según separación
  final bool pots; // soporte de tiestos / jardinera
  final double? parapet; // altura del peto si se da
  final List<String> notes;
  const ParapetRail(this.outer, this.inner, this.depth, this.slats, this.slat, this.post, this.posts, this.pots, this.parapet,
      this.notes);
}

/// Lee una barandilla sobre peto, o null si la petición no lo es.
ParapetRail? readParapetRail(String t) {
  const n = r'(\d+(?:\.\d+)?)\s*(mm|cm|m)?';
  final ext = RegExp('altura\\s+exterior\\s*(?:de|:)?\\s*$n').firstMatch(t);
  final inn = RegExp('(?:altura\\s+)?interior\\s*(?:de|:)?\\s*$n').firstMatch(t);
  final onTop = RegExp(r'sobre (?:el |la |un |una )?(?:peto|albardilla|antepecho|murete)|encima del (?:peto|murete)|a caballo|'
          r'por (?:el )?interior (?:de la fachada|del peto|del balcon|del antepecho)|cara interior del (?:peto|antepecho)')
      .hasMatch(t);
  if (ext == null && !onTop) return null;
  final notes = <String>[];
  // sin unidad: más de 20 son milímetros
  double m(Match x, double def) => _toM(x[1]!, x[2] ?? (double.parse(x[1]!) > 20 ? 'mm' : 'm'));

  // «barandilla de 1,10 m de alto sobre peto de 30 cm»: lo que sobresale del peto
  final pp0 = RegExp('peto\\s*(?:de)?\\s*$n').firstMatch(t);
  final tall = ext == null && inn == null ? RegExp('$n\\s+de\\s+(?:alto|altura)').firstMatch(t) : null;
  final outer = ext != null ? m(ext, 0.4) : tall != null ? _toM(tall[1]!, tall[2] ?? 'm') : 0.4;
  final inner = inn != null && inn.start != ext?.start
      ? m(inn, 0.7)
      : outer + (tall != null && pp0 != null ? m(pp0, 0.3) : 0.3);
  final dep = RegExp('(\\d+(?:\\.\\d+)?)\\s*(mm|cm)\\s+de\\s+(?:llanta|pletina|vuelo)[a-z ]{0,20}?(?:hacia|al|por)(?: el)? interior|'
          '(?:vuelo|fondo|albardilla)\\s*(?:de)?\\s*(\\d+(?:\\.\\d+)?)\\s*(mm|cm)')
      .firstMatch(t);
  final depth = dep == null ? 0.17 : _toM(dep[1] ?? dep[3]!, dep[2] ?? dep[4]);
  if (dep == null) notes.add('Vuelo hacia el interior no indicado: se suponen 170 mm (ancho de albardilla habitual).');
  // listones horizontales: número y sección
  final sl = RegExp('(\\d+)\\s+(?:liston(?:es)?|pletinas?|tubos?|barras?|llantas?|travesanos?)[a-z ]{0,20}?'
          '(?:de\\s+)?(\\d+(?:\\.\\d+)?)\\s*x\\s*(\\d+(?:\\.\\d+)?)(?:\\s*x\\s*(\\d+(?:\\.\\d+)?))?')
      .firstMatch(t);
  var slats = 4;
  SteelProfile slat = rhsOf(50, 20, 2);
  if (sl != null) {
    slats = int.parse(sl[1]!);
    final a = double.parse(sl[2]!), b = double.parse(sl[3]!);
    final big = math.max(a, b), small = math.min(a, b);
    final word = sl[0]!;
    if (sl[4] != null) {
      slat = rhsOf(big, small, double.parse(sl[4]!));
    } else if (small < 12 || RegExp(r'pletina|llanta').hasMatch(word)) {
      slat = flatOf(big, small);
    } else {
      slat = rhsOf(big, small, 2);
      notes.add('Listones de ${_fmtMm(big)}x${_fmtMm(small)} mm sin espesor: se toma tubo ${slat.name} (si son macizos, '
          'escribe «pletina ${_fmtMm(big)}x${_fmtMm(small)}»).');
    }
  } else {
    notes.add('Relleno no indicado: 4 listones de tubo 50x20x2.');
  }
  // montantes de llanta
  final pm = RegExp('(?:llanta|pletina)s?\\s*(?:de\\s*)?(\\d+(?:\\.\\d+)?)\\s*x\\s*(\\d+(?:\\.\\d+)?)').firstMatch(t);
  SteelProfile post = flatOf(40, 8);
  if (pm != null) {
    final a = double.parse(pm[1]!), b = double.parse(pm[2]!);
    post = flatOf(math.max(a, b), math.min(a, b));
  } else {
    notes.add('Montantes no indicados: llanta 40x8.');
  }
  final posts = RegExp(r'extremos y (?:en )?(?:el )?centro|extremos y medio').hasMatch(t) ? 3 : 0;
  final pots = RegExp(r'tiestos?|macetas?|maceteros?|jardinera|flores|plantas').hasMatch(t);
  final pp = RegExp('peto\\s*(?:de)?\\s*$n').firstMatch(t);
  final parapet = pp == null ? null : m(pp, 0.6);
  return ParapetRail(outer, inner, depth, slats, slat, post, posts, pots, parapet, notes);
}

String _fmtMm(double v) => v.toStringAsFixed(v % 1 == 0 ? 0 : 1);

String _fmtM(double v) => v.toStringAsFixed(v * 100 % 1 == 0 ? (v * 100 % 10 == 0 ? 1 : 2) : 3).replaceAll('.', ',');
