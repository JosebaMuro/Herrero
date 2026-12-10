// Embedding de estructuras metálicas: un vector de significado propio del
// oficio, sin modelos ni descargas, que funciona en cualquier dispositivo.
//
// Cada petición se lleva a un espacio de «conceptos» del oficio (qué se
// construye, para qué, qué protege, dónde va, con qué perfiles y materiales)
// reconociendo sinónimos, regionalismos, faltas y diminutivos con el
// diccionario de castellano ([canonicalize]). Junto a los conceptos van las
// raíces de las palabras (hash), para que dos frases parecidas se parezcan
// aunque usen palabras que el léxico no conoce.
//
// Los prototipos de cada tipología salen de los datos de la app (frases de
// ejemplo de [typeIntents], palabras clave, descripción y ejemplo de cada
// [Typology]); el peso de cada concepto sale de en cuántas tipologías aparece
// (los que solo aparecen en una pesan más). Así distingue «algo para que no
// se mojen las motos» (marquesina) de «algo para que no se caigan los niños
// del balcón» (barandilla) aunque no se nombre la estructura.
//
// Se usa solo cuando no hay modelo de embeddings y, con jina/e5, sumado a su
// parecido ([fuseRankings]); también ayuda a elegir ejemplos y correcciones
// guardadas parecidas ([domainSimilarity]).
import 'dart:math' as math;

import 'catalog.dart';
import 'intents.dart';
import 'model.dart';
import 'parser.dart' show normalize;
import 'vocabulary.dart' show canonicalize;

/// Concepto del oficio: [re] son raíces o expresiones (texto normalizado y ya
/// canónico) que lo activan.
class DomainConcept {
  final String id;
  final String re;
  const DomainConcept(this.id, this.re);
}

/// Conceptos del oficio. Raíces: casan al principio de palabra.
const domainConcepts = <DomainConcept>[
  // --- qué se construye ---------------------------------------------------
  DomainConcept('nave', r'naves?\b|cerrad[oa]s?\b|sitio cerrado|hangar|pabellon|almacen(?!aj)|taller|polideportivo|invernadero|edificio industrial|edificio metalico|picadero|caseta'),
  DomainConcept('dos aguas', r'dos aguas|un agua|cumbrera|hastial|faldon|limatesa|limahoya|alero'),
  DomainConcept('granja', r'granja|establo|cuadras?\b|gallinero|aprisco|redil|corral|ganad|vacas|ovejas|cabras|cerdos|caballos|gallinas|animales|pienso|cosecha|aperos|paja|forraje'),
  DomainConcept('cubrir', r'cubri|cubierta|tejad|techad|techo|tejadillo|toldo|tapar|cobij|resguard'),
  DomainConcept('marquesina', r'marquesina|pergola|porche|tejavana|cenador|carport|gazebo|soportal|cobertizo|lenero|sombraje|parasol|visera'),
  DomainConcept('sombra', r'sombra|sol\b|solano|calor|achicharr'),
  DomainConcept('lluvia', r'lluvia|llueva|llueve|moj|granizo|intemperie|agua de lluvia|goteras?|humedad'),
  DomainConcept('vehiculo', r'coches?\b|vehicul|motos?\b|bicis?\b|bicicletas?|aparca|parking|cochera|garaje|furgonet|caravana|autocaravana|tractor|camion|turismo|plazas de aparcamiento'),
  DomainConcept('solar', r'solar(?:es)?\b|fotovoltaic|paneles solares|placas solares|autoconsumo'),
  DomainConcept('vivienda', r'jardin|patio|chalet|casa\b|vivienda|parcela|finca|huert|adosado|unifamiliar|terraza(?! cubierta)'),
  DomainConcept('altillo', r'altillo|entreplanta|mezzanine|piso intermedio|planta intermedia|doble altura|sobrado|desvan|buhardilla|altell'),
  DomainConcept('forjado', r'forjado|viguetas?|colaborante|tablero|tarima|suelo elevado|suelo de chapa'),
  DomainConcept('ganar espacio', r'ganar (?:espacio|sitio|metros)|aprovechar|oficinas?\b|trastero|despacho|vestuario'),
  DomainConcept('plataforma', r'plataforma|tarima|bancada|plataformas?'),
  DomainConcept('escalera', r'escaler|escalinata|peldan|zanca|caracol|huella|contrahuella|mamperlan|escala de gato|escalas?\b|meseta|descansillo'),
  DomainConcept('subir', r'subi|suba|sube|bajar|acced|acceso|llegar arriba|salvar|planta de arriba|primera planta|azotea|tejado de arriba|piso de arriba|planta alta'),
  DomainConcept('terreno', r'desnivel|ladera|pendiente del terreno|talud|terreno inclinado|escalonad|bancal|cuesta|rasante'),
  DomainConcept('pasarela', r'pasarela|puente|pasillo elevado|paso elevado|pasadizo|pasillo volado'),
  DomainConcept('cruzar', r'cruza|atraves|salvar (?:un|el) (?:rio|arroyo|barranco|canal|regata|zanja)|rio\b|arroyo|regata|barranco|riachuelo|acequia|canal\b|entre dos (?:naves|edificios|bloques)|unir (?:las |los )?dos|conectar|comunicar|a pie\b|andando|caminando|peatonal|pas(?:ar|en|e|a) por encima|por encima de la (?:carretera|calle|via|autovia)'),
  DomainConcept('barandilla', r'barandill|baranda|antepecho|pasamanos|guardacuerpos|quitamiedos|barandal|balaustr|pretil|rodapie'),
  DomainConcept('caida', r'caer|caida|caiga|caigan|asomar|apoyarse|agarr|asidero|proteccion de borde|borde|vacio|hueco de escalera|ninos'),
  DomainConcept('balcon', r'balcon|terraza|azotea|mirador|ventanal|peto|albardilla|galeria'),
  DomainConcept('relleno', r'barrotes|vidrio|cristal|cables|lamas|chapa perforada|metal desplegado|malla|barras horizontales|listones'),
  DomainConcept('cercha', r'cercha|celosia|armadura|triangul|warren|pratt|howe|cordon|cuchillo|tijera'),
  DomainConcept('gran luz', r'gran luz|luz grande|mucha luz|sin pilares|diafan|sin columnas|vano grande'),
  DomainConcept('torre', r'torre|castillete|torreta|atalaya|mirador de|andamio|elevar el deposito|en alto|soporte alto'),
  DomainConcept('deposito', r'deposito|aljibe|tanque|silo|cisterna|bidon|litros|agua\b|deposito de agua|gasoil|riego'),
  DomainConcept('maquina', r'maquina|maquinaria|bancada|compresor|climatizacion|aire acondicionado|enfriadora|equipos?\b|bomba|grupo electrogeno|banco de trabajo|mesa de trabajo'),
  DomainConcept('estanteria', r'estanteri|rack|baldas?|estantes?|paletiz|pales?\b|palets?|paletas|cantilever|almacenaje|niveles|cajas|mercancia|picking'),
  DomainConcept('cancela', r'cancela|se abra|abrir|apertura|puertas?\b|porton|portalon|portillo|cancilla|hojas?\b|abatible|corredera|bisagra|pernio|cerradura|cerrojo|automatic|motoriz'),
  DomainConcept('entrada', r'entrada|acceso a la finca|acceso a la parcela|paso de (?:coches|vehiculos)|entrar|salir'),
  DomainConcept('valla', r'valla|vallado|cerrar (?:la|el|las|los|mi|nuestra) (?:finca|parcela|terreno|huerto|huerta|jardin|obra|campo|prado)|jabali|animales salvajes|cerca\b|cercad|cerramiento|empalizada|alambrada|perimetr|linde|lindero|tapia|delimitar|separar (?:la|las|el|los) (?:finca|parcela|terreno)'),
  DomainConcept('reja', r'reja|enrejado|rejeria|ventanas?\b|ladrones|robo|antirrobo|intrus'),
  DomainConcept('seguridad', r'seguridad|proteger|proteccion|que no (?:entren|salgan|pasen)|impedir'),
  DomainConcept('elevar', r'polipasto|grua|diferencial|izar|elevar (?:cargas|peso|piezas|motores)|levantar (?:el |los |las |un )?(?:peso|cargas?|motor|motores|piezas)|mover (?:piezas|cargas)|cabria|monorrail|viga carril|carga colgada|colgar|motor del coche|tecle|aparejo'),
  DomainConcept('poste', r'postes?\b|mastil|carteles?\b|letrero|rotulo|totem|banderola|bandera|farola|baculo|antena|senal|valla publicitaria|anuncio|publicidad|senaletica'),
  DomainConcept('publico', r'publico|peatones|gente|personas|aforo|vecinos|clientes|colegio|parque'),
  DomainConcept('mantenimiento', r'mantenimiento|revision|operario|inspeccion|limpieza'),
  DomainConcept('viento', r'viento|vendaval|temporal'),
  DomainConcept('nieve', r'nieve|nevad|montana|pirineo|altitud'),
  // --- piezas de la estructura ---------------------------------------------
  DomainConcept('pilar', r'pilar|columna|soporte|pie derecho|puntal|pata'),
  DomainConcept('viga', r'viga|dintel|jacena|larguero|travesano'),
  DomainConcept('correa', r'correa|rastrel'),
  DomainConcept('arriostramiento', r'tirante|cruz de san andres|cruces|arriostr|contraviento|riostra|diagonal'),
  DomainConcept('anclaje', r'anclaje|placa de anclaje|perno|taco quimico|zapata|cimentacion|dado|hormigon'),
  DomainConcept('soldadura', r'soldad|soldar|cordon de soldadura|electrodo|mig\b|mag\b|tig\b'),
  DomainConcept('tornillo', r'tornill|atornill|remach'),
  // --- perfiles y materiales ----------------------------------------------
  DomainConcept('perfil h', r'heb|hea|hem|perfil h|viga h'),
  DomainConcept('perfil i', r'ipe|ipn|doble t'),
  DomainConcept('perfil u', r'upn|upe|perfil u|perfil en u|canal u'),
  DomainConcept('tubo', r'tubo|tubular|shs|rhs|chs|cuadradillo'),
  DomainConcept('angular', r'angular|angulo|perfil l|cantonera|perfil t'),
  DomainConcept('llanta', r'llanta|pletina|platabanda|fleje'),
  DomainConcept('redondo', r'redondo|varilla|barra roscada|corrugado'),
  DomainConcept('conformado', r'perfil c|perfil z|correa z|correa c|omega|conformado|plegad'),
  DomainConcept('chapa', r'chapa|palastro|plancha|calamin|minionda|grecada|ondulada|trapezoidal'),
  DomainConcept('sandwich', r'sandwich|panel aislante|panel de poliuretano'),
  DomainConcept('policarbonato', r'policarbonato|traslucid|lucernario|claraboya'),
  DomainConcept('vidrio', r'vidrio|cristal|laminado|acristal'),
  DomainConcept('tramex', r'tramex|rejilla|chapa lagrimada|lagrimada|estriada|damero'),
  DomainConcept('madera', r'madera|tablero|tarima|osb|fenolico|aglomerado'),
  DomainConcept('galvanizado', r'galvaniz|zinc'),
  DomainConcept('pintura', r'lacad|pintad|pintura|esmalte|imprimacion|oxiron|ral\b'),
  DomainConcept('inox', r'inox|duplex|aisi'),
  DomainConcept('aluminio', r'aluminio|alu\b|anodizad'),
  DomainConcept('corten', r'corten|patinable'),
];

const _stop = {
  'para', 'como', 'con', 'una', 'unos', 'unas', 'que', 'del', 'las', 'los', 'por', 'sobre', 'entre', 'desde', 'hasta',
  'quiero', 'necesito', 'hacer', 'algo', 'metros', 'metro', 'alto', 'ancho', 'largo', 'tiene', 'tenga', 'lleve',
  'estructura', 'metalica', 'metalico', 'acero', 'hierro', 'medida', 'medidas', 'mas', 'muy', 'pero', 'cada',
  'esta', 'este', 'todo', 'toda', 'poner', 'quede', 'donde', 'cuando', 'tambien',
};

const _hashDims = 512;
const _headBoost = 1.8;
const _tailWeight = 0.8;

final _connector = RegExp(r'(?<![a-z])(?:con|sin|y|e|para|sobre|encima|junto|bajo|tras|en|anclad[ao]s?|incluid[ao]s?|ademas|que|a)(?![a-z])');

/// Fin de la parte que nombra lo que se pide: hasta el primer con/sin/para…
/// después de la primera palabra con significado.
int _headEnd(String t) {
  final first = RegExp(r'[a-z]{4,}').firstMatch(t);
  if (first == null) return t.length;
  final c = _connector.firstMatch(t.substring(first.end));
  return c == null ? t.length : first.end + c.start;
}
const _hashWeight = 0.35;

final List<RegExp> _conceptRe = [
  for (final c in domainConcepts) RegExp('(?<![a-z])(?:${c.re})'),
];

/// Vector disperso (índice → valor), normalizado.
typedef DomainVector = Map<int, double>;

/// Conceptos que aparecen en [text] (sin pesos).
Set<int> domainConceptsIn(String text) {
  final t = _prep(text);
  return {
    for (var i = 0; i < _conceptRe.length; i++)
      if (_conceptRe[i].hasMatch(t)) i
  };
}

/// Nombres de los conceptos que aparecen en [text] (para la pantalla y las pruebas).
List<String> domainConceptNames(String text) => [for (final i in domainConceptsIn(text)) domainConcepts[i].id];

final Map<String, String> _prepCache = {};
String _prep(String text) {
  final hit = _prepCache[text];
  if (hit != null) return hit;
  final n = normalize(text);
  final c = canonicalize(n);
  final out = c == n ? n : '$n $c';
  if (_prepCache.length > 4000) _prepCache.clear();
  return _prepCache[text] = out;
}

int _hash(String s) {
  var h = 0x811c9dc5;
  for (final c in s.codeUnits) {
    h = ((h ^ c) * 0x01000193) & 0xffffffff;
  }
  return h;
}

/// Vector de significado del oficio de [text] (vacío si no dice nada del oficio).
DomainVector embedDomain(String text) {
  final t = _prep(text);
  final v = <int, double>{};
  final idf = _idf();
  // lo que se nombra primero es lo que se pide («escalera con barandilla»):
  // pesa más que lo que va detrás de con/sin/para/sobre/en…
  final head = _headEnd(t);
  for (var i = 0; i < _conceptRe.length; i++) {
    final m = _conceptRe[i].firstMatch(t);
    if (m != null) v[i] = idf[i] * (m.start < head ? _headBoost : _tailWeight);
  }
  var pos = 0;
  for (final w in t.split(RegExp(r'[^a-z]+'))) {
    final at = t.indexOf(w, pos);
    pos = at < 0 ? pos : at + w.length;
    if (w.length < 4 || _stop.contains(w)) continue;
    final root = w.length > 5 ? w.substring(0, 5) : w;
    final k = domainConcepts.length + _hash(root) % _hashDims;
    v[k] = math.max(v[k] ?? 0, _hashWeight * (at >= 0 && at < head ? 1.3 : 1));
  }
  final norm = math.sqrt(v.values.fold<double>(0, (a, b) => a + b * b));
  if (norm == 0) return v;
  return {for (final e in v.entries) e.key: e.value / norm};
}

/// Coseno entre dos vectores normalizados.
double domainCosine(DomainVector a, DomainVector b) {
  if (a.isEmpty || b.isEmpty) return 0;
  final (s, l) = a.length <= b.length ? (a, b) : (b, a);
  var d = 0.0;
  s.forEach((k, x) {
    final y = l[k];
    if (y != null) d += x * y;
  });
  return d;
}

/// Parecido de significado de dos textos del oficio (0–1).
double domainSimilarity(String a, String b) => domainCosine(embedDomain(a), embedDomain(b));

/// Frases que definen cada tipología: ejemplos, palabras clave, nombre,
/// descripción y ejemplo de la ficha.
Map<StructureType, List<String>> get _protoTexts => {
      for (final ty in StructureType.values)
        ty: [
          ty.label,
          ...?typeIntents[ty],
          ...?_extraProtos[ty],
          for (final k in typologies.where((x) => x.type == ty)) ...[
            k.description,
            k.example,
            for (final e in k.keywords.entries)
              if (e.value >= 6) e.key,
          ],
        ],
    };

/// Frases de oficio que completan los ejemplos de [typeIntents] (solo para
/// este embedding): rellenos, piezas y usos que se confunden entre tipologías.
const _extraProtos = <StructureType, List<String>>{
  StructureType.barandilla: [
    'barandilla de chapa perforada',
    'barandilla de cables de inox con tensores',
    'barandilla de vidrio con pasamanos de tubo redondo',
    'barandilla de barrotes de cuadradillo',
    'barandilla de lamas o barras horizontales',
    'antepecho de terraza para que no se caigan los ninos',
    'pasamanos para la escalera de la comunidad',
  ],
  StructureType.valla: [
    'valla de malla simple torsion con postes de tubo',
    'cerramiento de parcela con chapa ciega',
    'reja de cuadradillo para la ventana del bajo',
  ],
  StructureType.marquesina: [
    'tejadillo de policarbonato sobre la puerta',
    'marquesina de parada de autobus',
    'cobertizo para la lena',
  ],
  StructureType.pasarela: [
    'pasarela de tramex para cruzar por encima de la maquina',
    'puente peatonal sobre el arroyo',
  ],
  StructureType.estanteria: [
    'estanteria de palets para el almacen',
    'rack de carga con largueros y puntales',
  ],
  StructureType.portico: [
    'portico con polipasto de 1000 kg para el taller',
  ],
  StructureType.poste: [
    'poste con cartel publicitario',
    'mastil para la bandera',
  ],
};

List<double>? _idfCache;

/// Peso de cada concepto: más cuanto menos tipologías lo usan.
List<double> _idf() {
  if (_idfCache != null) return _idfCache!;
  final df = List<int>.filled(domainConcepts.length, 0);
  final texts = _protoTexts;
  for (final l in texts.values) {
    final seen = <int>{};
    for (final x in l) {
      final t = _prep(x);
      for (var i = 0; i < _conceptRe.length; i++) {
        if (_conceptRe[i].hasMatch(t)) seen.add(i);
      }
    }
    for (final i in seen) {
      df[i]++;
    }
  }
  final n = texts.length;
  return _idfCache = [for (final d in df) 0.5 + math.log((n + 1) / (d + 1))];
}

List<(StructureType, DomainVector)>? _index;

List<(StructureType, DomainVector)> get _protoIndex => _index ??= [
      for (final e in _protoTexts.entries)
        for (final x in e.value) (e.key, embedDomain(x)),
    ];

/// Tipologías ordenadas por parecido con [prompt] según el embedding del
/// oficio: media de las dos frases de cada tipología que más se parecen (como
/// con los embeddings de los modelos). Vacío si el texto no dice nada del oficio.
List<(StructureType, double)> domainRank(String prompt) {
  final q = embedDomain(prompt);
  if (!q.keys.any((k) => k < domainConcepts.length)) return const [];
  final sims = <StructureType, List<double>>{};
  for (final (t, v) in _protoIndex) {
    sims.putIfAbsent(t, () => []).add(domainCosine(q, v));
  }
  final out = <(StructureType, double)>[];
  sims.forEach((t, l) {
    l.sort((a, b) => b.compareTo(a));
    final k = math.min(2, l.length);
    out.add((t, l.take(k).reduce((a, b) => a + b) / k));
  });
  out.sort((a, b) => b.$2.compareTo(a.$2));
  return out;
}

/// Junta el parecido de un modelo (jina/e5 o el endpoint) con el del oficio:
/// a cada tipología se le suma [weight] veces su parecido del oficio. Con
/// [weight] pequeño el modelo manda y el oficio desempata.
List<(StructureType, double)> fuseRankings(List<(StructureType, double)> model, List<(StructureType, double)> domain,
    {double weight = 0.06}) {
  if (model.isEmpty) return domain;
  if (domain.isEmpty) return model;
  final d = {for (final (t, s) in domain) t: s};
  final out = [for (final (t, s) in model) (t, s + weight * (d[t] ?? 0))]..sort((a, b) => b.$2.compareTo(a.$2));
  return out;
}
