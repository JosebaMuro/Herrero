import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

import '../engine/pricing.dart';
import 'geo.dart';

/// Bases de datos B2B abiertas y gratuitas (sin clave ni pago) para buscar
/// distribuidores de acero y seguir la evolución del precio del material,
/// según el país del dispositivo. OpenStreetMap se consulta siempre; el resto
/// se añade cuando cubre ese país.
///
/// Solo se envían las coordenadas, el radio y los códigos de actividad.

const _ua = {'User-Agent': 'Herrero/4.3 (app de oficina tecnica de estructuras metalicas)', 'Accept': 'application/json'};

/// Una fuente abierta de empresas o de precios.
class OpenSource {
  final String id;
  final String name;

  /// Países que cubre (ISO 3166-1 alfa-2, en minúsculas). Vacío = toda Europa.
  final Set<String> countries;
  final String license;
  final String what;
  final bool prices;
  const OpenSource(this.id, this.name, this.countries, this.license, this.what, {this.prices = false});

  bool covers(String cc) => countries.isEmpty ? europe.contains(cc) || cc.isEmpty : countries.contains(cc);
}

/// Países europeos (UE, EEE, Suiza, Reino Unido y Balcanes) en los que se
/// consultan las fuentes de ámbito europeo.
const europe = {
  'es', 'pt', 'fr', 'it', 'de', 'at', 'be', 'nl', 'lu', 'ie', 'dk', 'se', 'fi', 'ee', 'lv', 'lt', 'pl', 'cz', 'sk', 'hu', //
  'si', 'hr', 'ro', 'bg', 'gr', 'cy', 'mt', 'no', 'is', 'li', 'ch', 'gb', 'ad', 'mc', 'sm', 'rs', 'me', 'mk', 'al', 'ba', 'tr',
};

/// Países con índice de precios industriales en Eurostat (código Eurostat).
const _eurostatGeo = {
  'es': 'ES', 'pt': 'PT', 'fr': 'FR', 'it': 'IT', 'de': 'DE', 'at': 'AT', 'be': 'BE', 'nl': 'NL', 'lu': 'LU', 'ie': 'IE', //
  'dk': 'DK', 'se': 'SE', 'fi': 'FI', 'ee': 'EE', 'lv': 'LV', 'lt': 'LT', 'pl': 'PL', 'cz': 'CZ', 'sk': 'SK', 'hu': 'HU',
  'si': 'SI', 'hr': 'HR', 'ro': 'RO', 'bg': 'BG', 'gr': 'EL', 'cy': 'CY', 'mt': 'MT', 'no': 'NO', 'rs': 'RS', 'mk': 'MK',
  'me': 'ME', 'al': 'AL', 'ba': 'BA', 'tr': 'TR', 'ch': 'CH',
};

const openSources = <OpenSource>[
  OpenSource('osm', 'OpenStreetMap', {}, 'ODbL 1.0', 'almacenes de hierros, ferralla, galvanizadores y suministros industriales'),
  OpenSource('wikidata', 'Wikidata', {}, 'CC0', 'fabricantes y almacenes siderúrgicos con sede y web'),
  OpenSource('sirene', 'SIRENE · Annuaire des entreprises', {'fr'}, 'Licence Ouverte 2.0',
      'establecimientos activos con código NAF de comercio de metales, siderurgia, tubo y galvanizado'),
  OpenSource('brreg', 'Enhetsregisteret (Brønnøysund) + Kartverket', {'no'}, 'NLOD 2.0',
      'empresas activas con código NACE de comercio de metales, siderurgia y galvanizado'),
  OpenSource('eurostat', 'Eurostat · precios industriales (sts_inppd_m)', {}, 'CC BY 4.0',
      'índice mensual de precios del acero y los productos metálicos del país', prices: true),
];

/// Fuentes que se consultan para un país.
List<OpenSource> sourcesFor(String cc) {
  final c = cc.toLowerCase();
  return [
    for (final s in openSources)
      if (s.id == 'osm' || (s.id == 'eurostat' ? _eurostatGeo.containsKey(c) : s.covers(c))) s,
  ];
}

/// País a partir del idioma del sistema («es_ES», «fr-FR», «nb_NO.UTF-8»…),
/// cuando no hay ubicación.
String countryFromLocale(String localeName) {
  final m = RegExp(r'^[a-zA-Z]{2,3}[_-]([a-zA-Z]{2})\b').firstMatch(localeName);
  if (m != null) return m.group(1)!.toLowerCase();
  const byLang = {'es': 'es', 'pt': 'pt', 'fr': 'fr', 'it': 'it', 'de': 'de', 'nl': 'nl', 'nb': 'no', 'nn': 'no', 'no': 'no', 'da': 'dk', 'sv': 'se', 'fi': 'fi', 'pl': 'pl', 'cs': 'cz'};
  return byLang[localeName.split(RegExp('[_.-]')).first.toLowerCase()] ?? '';
}

// ---------------------------------------------------------------- Wikidata

String wikidataQuery(GeoPoint p, double radiusKm) => '''
SELECT ?item ?itemLabel ?coord ?web ?city WHERE {
  SERVICE wikibase:around { ?item wdt:P625 ?coord .
    bd:serviceParam wikibase:center "Point(${p.lon.toStringAsFixed(5)} ${p.lat.toStringAsFixed(5)})"^^geo:wktLiteral .
    bd:serviceParam wikibase:radius "${radiusKm.clamp(1, 150).round()}" . }
  ?item wdt:P452 ?ind . ?ind rdfs:label ?il .
  FILTER(LANG(?il) = "en" && REGEX(?il, "steel|metal|iron|galvaniz", "i"))
  FILTER NOT EXISTS { ?item wdt:P576 [] }
  FILTER NOT EXISTS { ?item wdt:P582 [] }
  OPTIONAL { ?item wdt:P856 ?web }
  OPTIONAL { ?item wdt:P131 ?c . ?c rdfs:label ?city . FILTER(LANG(?city) = "es" || LANG(?city) = "en") }
  SERVICE wikibase:label { bd:serviceParam wikibase:language "es,en,fr,de,it,pt". }
} LIMIT 150''';

List<Supplier> parseWikidata(String body) {
  final j = jsonDecode(body) as Map;
  final out = <String, Supplier>{};
  for (final b in ((j['results'] as Map?)?['bindings'] as List?) ?? const []) {
    final m = b as Map;
    String v(String k) => '${(m[k] as Map?)?['value'] ?? ''}';
    final q = v('item').split('/').last;
    final name = v('itemLabel');
    if (q.isEmpty || name.isEmpty || RegExp(r'^Q\d+$').hasMatch(name)) continue;
    final pt = RegExp(r'Point\(([-\d.eE]+) ([-\d.eE]+)\)').firstMatch(v('coord'));
    if (pt == null) continue;
    out.putIfAbsent(
        q,
        () => Supplier(
              id: 'wd$q',
              name: name,
              address: v('city'),
              location: GeoPoint(double.parse(pt.group(2)!), double.parse(pt.group(1)!)),
              web: v('web'),
              source: SupplierSource.mapa,
              origin: 'Wikidata',
            ));
  }
  return out.values.toList();
}

// ------------------------------------------------------------ SIRENE (FR)

/// Códigos NAF: comercio al por mayor de metales, ferretería industrial,
/// siderurgia, tubos, perfilado en frío y tratamiento/galvanizado.
const sireneNaf = ['46.72Z', '46.74A', '24.10Z', '24.20Z', '24.33Z', '25.61Z'];

Uri sireneUri(GeoPoint p, double radiusKm, int page) => Uri.https('recherche-entreprises.api.gouv.fr', '/near_point', {
      'lat': p.lat.toStringAsFixed(5),
      'long': p.lon.toStringAsFixed(5),
      'radius': '${radiusKm.clamp(1, 50).round()}',
      'activite_principale': sireneNaf.join(','),
      'etat_administratif': 'A',
      'per_page': '25',
      'page': '$page',
    });

final _notSteel = RegExp(r"\bor\b|gold|bijou|pr[eé]cieux|cash|monnaie|num[ií]smat", caseSensitive: false);

List<Supplier> parseSirene(String body) {
  final j = jsonDecode(body) as Map;
  final out = <Supplier>[];
  for (final r in (j['results'] as List?) ?? const []) {
    final e = r as Map;
    final siren = '${e['siren'] ?? ''}';
    final company = '${e['nom_complet'] ?? e['nom_raison_sociale'] ?? ''}'.trim();
    final places = [...((e['matching_etablissements'] as List?) ?? const []), if (e['siege'] != null) e['siege']];
    final seen = <String>{};
    for (final pl in places) {
      final s = pl as Map;
      if ('${s['etat_administratif'] ?? 'A'}' != 'A') continue;
      final naf = '${s['activite_principale'] ?? e['activite_principale'] ?? ''}';
      if (naf.isNotEmpty && !sireneNaf.contains(naf)) continue;
      final lat = double.tryParse('${s['latitude']}'), lon = double.tryParse('${s['longitude']}');
      if (lat == null || lon == null) continue;
      final siret = '${s['siret'] ?? siren}';
      if (!seen.add(siret)) continue;
      final ens = (s['liste_enseignes'] as List?)?.whereType<String>().toList() ?? const [];
      final name = '${s['nom_commercial'] ?? ''}'.trim().isNotEmpty ? '${s['nom_commercial']}'.trim() : (ens.isNotEmpty ? ens.first : company);
      if (name.isEmpty || _notSteel.hasMatch('$name $company')) continue;
      out.add(Supplier(
        id: 'fr$siret',
        name: name == company || company.isEmpty ? name : '$name ($company)',
        cif: siren,
        address: '${s['adresse'] ?? ''}'.trim(),
        location: GeoPoint(lat, lon),
        source: SupplierSource.mapa,
        origin: 'SIRENE',
      ));
    }
  }
  return out;
}

// ---------------------------------------------------- Brønnøysund (NO)

/// Códigos NACE (SN2007) equivalentes.
const brregNace = ['46.720', '46.740', '24.100', '24.200', '24.330', '25.110', '25.610'];

Uri brregUri(Iterable<String> kommuner, int page) => Uri.https('data.brreg.no', '/enhetsregisteret/api/enheter', {
      'naeringskode': brregNace.join(','),
      'kommunenummer': kommuner.join(','),
      'konkurs': 'false',
      'underAvvikling': 'false',
      'size': '100',
      'page': '$page',
    });

/// Empresas del registro (sin coordenadas: se sitúan después con Kartverket).
List<Supplier> parseBrreg(String body) {
  final j = jsonDecode(body) as Map;
  final out = <Supplier>[];
  for (final r in ((j['_embedded'] as Map?)?['enheter'] as List?) ?? const []) {
    final e = r as Map;
    if (e['slettedato'] != null || e['konkurs'] == true || e['underAvvikling'] == true) continue;
    final a = (e['forretningsadresse'] as Map?) ?? (e['postadresse'] as Map?) ?? const {};
    final street = ((a['adresse'] as List?) ?? const []).join(' ').trim();
    final city = [a['postnummer'], a['poststed']].where((v) => v != null && '$v'.isNotEmpty).join(' ');
    out.add(Supplier(
      id: 'no${e['organisasjonsnummer']}',
      name: '${e['navn'] ?? ''}'.trim(),
      cif: '${e['organisasjonsnummer'] ?? ''}',
      address: [street, city].where((v) => v.isNotEmpty).join(', '),
      phone: '${e['telefon'] ?? e['mobil'] ?? ''}',
      email: '${e['epostadresse'] ?? ''}',
      web: '${e['hjemmeside'] ?? ''}',
      source: SupplierSource.mapa,
      origin: 'Brønnøysund',
    ));
  }
  return out.where((s) => s.name.isNotEmpty).toList();
}

/// Puntos alrededor de [p] para saber qué municipios caen dentro del radio.
List<GeoPoint> ringPoints(GeoPoint p, double radiusKm) {
  final pts = [p];
  for (final f in [0.5, 1.0]) {
    final dLat = radiusKm * f / 111.0;
    final dLon = dLat / max(0.2, cos(p.lat * pi / 180));
    for (var k = 0; k < 8; k++) {
      final a = k * pi / 4;
      pts.add(GeoPoint(p.lat + dLat * sin(a), p.lon + dLon * cos(a)));
    }
  }
  return pts;
}

// ------------------------------------------------------------- Eurostat

/// Evolución del precio industrial del acero y de los productos metálicos.
class SteelPriceIndex {
  final String country; // código Eurostat
  final String nace; // C24 (metales básicos) o C25 (productos metálicos)
  final List<(String, double)> months; // («2026-10», 125.0), en orden
  const SteelPriceIndex(this.country, this.nace, this.months);

  String get lastMonth => months.last.$1;
  double get last => months.last.$2;

  /// Variación en % respecto a hace [n] meses (null si no hay dato).
  double? changeOver(int n) => months.length > n ? (last / months[months.length - 1 - n].$2 - 1) * 100 : null;

  /// Factor para llevar un precio del mes [ym] («2026-03») al último mes.
  double? factorSince(String ym) {
    for (final (m, v) in months) {
      if (m == ym) return last / v;
    }
    return null;
  }

  String get label => nace == 'C24' ? 'Acero y metales básicos' : 'Productos metálicos (estructura, perfil, tubo)';
}

Uri eurostatUri(String geo, String nace) =>
    Uri.https('ec.europa.eu', '/eurostat/api/dissemination/statistics/1.0/data/sts_inppd_m', {
      'geo': geo,
      'nace_r2': nace,
      'unit': 'I21',
      's_adj': 'NSA',
      'indic_bt': 'PRC_PRR_DOM',
      'lastTimePeriod': '13',
    });

SteelPriceIndex? parseEurostat(String body, String geo, String nace) {
  final j = jsonDecode(body) as Map;
  final values = (j['value'] as Map?) ?? const {};
  final time = (((j['dimension'] as Map?)?['time'] as Map?)?['category'] as Map?)?['index'] as Map?;
  if (time == null || values.isEmpty) return null;
  final months = <(String, double)>[];
  final byPos = {for (final e in time.entries) (e.value as num).toInt(): '${e.key}'};
  for (final i in (byPos.keys.toList()..sort())) {
    final v = values['$i'];
    if (v is num) months.add((byPos[i]!, v.toDouble()));
  }
  return months.isEmpty ? null : SteelPriceIndex(geo, nace, months);
}

/// Índices de precios del país (vacío si Eurostat no lo publica).
Future<List<SteelPriceIndex>> steelPriceIndices(String cc, {http.Client? client}) async {
  final geo = _eurostatGeo[cc.toLowerCase()];
  if (geo == null) return const [];
  final c = client ?? http.Client();
  try {
    final out = <SteelPriceIndex>[];
    for (final nace in ['C24', 'C25']) {
      try {
        final r = await c.get(eurostatUri(geo, nace), headers: _ua).timeout(const Duration(seconds: 25));
        if (r.statusCode != 200) continue;
        final idx = parseEurostat(utf8.decode(r.bodyBytes), geo, nace);
        if (idx != null) out.add(idx);
      } catch (_) {}
    }
    return out;
  } finally {
    if (client == null) c.close();
  }
}

// ------------------------------------------------------------- Búsqueda

/// Resultado de la búsqueda en todas las fuentes del país.
class OpenSearchResult {
  final List<Supplier> suppliers;
  final Map<String, int> found; // fuente -> nº de resultados
  final Map<String, String> failed; // fuente -> motivo
  const OpenSearchResult(this.suppliers, this.found, this.failed);

  String get summary => [
        for (final e in found.entries) '${e.key}: ${e.value}',
        for (final e in failed.entries) '${e.key}: sin respuesta',
      ].join(' · ');
}

String _key(String name) => name
    .toLowerCase()
    .replaceAll(RegExp(r'\b(s\.?\s?l\.?u?|s\.?\s?a\.?|sas|sarl|sasu|as|asa|gmbh|ltd|bv|srl|spa)\b\.?'), '')
    .replaceAll(RegExp(r'[^a-z0-9áéíóúñçæøåäöü]'), '');

/// Junta las listas sin repetir: el mismo nombre a menos de 1 km es la misma
/// empresa (se completan los datos que falten con los de la otra fuente).
List<Supplier> mergeSuppliers(GeoPoint here, Iterable<List<Supplier>> lists) {
  final out = <Supplier>[];
  for (final list in lists) {
    for (final s in list) {
      final k = _key(s.name);
      final dup = out.where((o) {
        if (o.id == s.id) return true;
        final ok = _key(o.name);
        if (k.isEmpty || ok.isEmpty || !(ok.contains(k) || k.contains(ok))) return false;
        if (o.location == null || s.location == null) return true;
        return o.location!.distanceTo(s.location!) < 1.0;
      }).firstOrNull;
      if (dup == null) {
        out.add(s);
        continue;
      }
      if (dup.cif.isEmpty) dup.cif = s.cif;
      if (dup.address.isEmpty) dup.address = s.address;
      if (dup.phone.isEmpty) dup.phone = s.phone;
      if (dup.email.isEmpty) dup.email = s.email;
      if (dup.web.isEmpty) dup.web = s.web;
      dup.location ??= s.location;
      if (!dup.origin.contains(s.origin)) dup.origin = [dup.origin, s.origin].where((v) => v.isNotEmpty).join(' + ');
    }
  }
  double d(Supplier s) => s.location == null ? 1e9 : here.distanceTo(s.location!);
  out.sort((a, b) => d(a).compareTo(d(b)));
  return out;
}

Future<List<Supplier>> _wikidata(http.Client c, GeoPoint p, double r) async {
  final res = await c.post(Uri.https('query.wikidata.org', '/sparql'),
      headers: {..._ua, 'Accept': 'application/sparql-results+json', 'Content-Type': 'application/x-www-form-urlencoded'},
      body: {'query': wikidataQuery(p, r), 'format': 'json'}).timeout(const Duration(seconds: 50));
  if (res.statusCode != 200) throw 'HTTP ${res.statusCode}';
  return parseWikidata(utf8.decode(res.bodyBytes));
}

Future<List<Supplier>> _sirene(http.Client c, GeoPoint p, double r) async {
  final out = <Supplier>[];
  for (var page = 1; page <= 4; page++) {
    final res = await c.get(sireneUri(p, r, page), headers: _ua).timeout(const Duration(seconds: 25));
    if (res.statusCode == 429) break; // límite de 7 peticiones/s: lo que haya
    if (res.statusCode != 200) throw 'HTTP ${res.statusCode}';
    final body = utf8.decode(res.bodyBytes);
    out.addAll(parseSirene(body));
    final j = jsonDecode(body) as Map;
    if (page >= ((j['total_pages'] as num?)?.toInt() ?? 1)) break;
  }
  return out.where((s) => p.distanceTo(s.location!) <= r).toList();
}

Future<List<Supplier>> _brreg(http.Client c, GeoPoint p, double r) async {
  final kommuner = <String>{};
  await Future.wait(ringPoints(p, r).map((q) async {
    try {
      final res = await c.get(
          Uri.https('ws.geonorge.no', '/kommuneinfo/v1/punkt', {'nord': '${q.lat}', 'ost': '${q.lon}', 'koordsys': '4258'}),
          headers: _ua).timeout(const Duration(seconds: 15));
      if (res.statusCode == 200) {
        final k = (jsonDecode(utf8.decode(res.bodyBytes)) as Map)['kommunenummer'];
        if (k != null) kommuner.add('$k');
      }
    } catch (_) {}
  }));
  if (kommuner.isEmpty) return const [];
  final res = await c.get(brregUri(kommuner, 0), headers: _ua).timeout(const Duration(seconds: 25));
  if (res.statusCode != 200) throw 'HTTP ${res.statusCode}';
  final list = parseBrreg(utf8.decode(res.bodyBytes)).take(60).toList();
  // Situar cada dirección con el registro de direcciones de Kartverket.
  await Future.wait(list.map((s) async {
    final parts = s.address.split(', ');
    if (parts.length < 2) return;
    final pc = RegExp(r'^\d{4}').firstMatch(parts.last)?.group(0);
    try {
      final g = await c.get(
          Uri.https('ws.geonorge.no', '/adresser/v1/sok',
              {'sok': parts.first, 'postnummer': ?pc, 'treffPerSide': '1', 'utkoordsys': '4258'}),
          headers: _ua).timeout(const Duration(seconds: 15));
      if (g.statusCode != 200) return;
      final a = ((jsonDecode(utf8.decode(g.bodyBytes)) as Map)['adresser'] as List?) ?? const [];
      final rp = a.isEmpty ? null : (a.first as Map)['representasjonspunkt'] as Map?;
      if (rp != null) s.location = GeoPoint((rp['lat'] as num).toDouble(), (rp['lon'] as num).toDouble());
    } catch (_) {}
  }));
  return list.where((s) => s.location == null || p.distanceTo(s.location!) <= r).toList();
}

/// Distribuidores cerca de [p] en OpenStreetMap y en todas las bases abiertas
/// que cubren el país [cc]. Las fuentes se consultan a la vez; si alguna no
/// responde, se devuelve lo de las demás y se dice cuál falló.
Future<OpenSearchResult> nearbyOpenSuppliers(GeoPoint p, double radiusKm, String cc, {http.Client? client}) async {
  final c = client ?? http.Client();
  try {
    final tasks = <String, Future<List<Supplier>>>{};
    for (final s in sourcesFor(cc)) {
      switch (s.id) {
        case 'osm':
          tasks[s.name] = nearbyDistributors(p, radiusKm, client: c).then((l) => [for (final x in l) x..origin = 'OpenStreetMap']);
        case 'wikidata':
          tasks[s.name] = _wikidata(c, p, radiusKm);
        case 'sirene':
          tasks['SIRENE'] = _sirene(c, p, radiusKm);
        case 'brreg':
          tasks['Brønnøysund'] = _brreg(c, p, radiusKm);
      }
    }
    final found = <String, int>{}, failed = <String, String>{};
    final lists = <List<Supplier>>[];
    await Future.wait(tasks.entries.map((e) async {
      try {
        final l = await e.value;
        found[e.key] = l.length;
        lists.add(l);
      } catch (err) {
        failed[e.key] = '$err';
      }
    }));
    if (lists.isEmpty) throw 'No respondió ninguna base de datos (${failed.values.join('; ')}). Comprueba la conexión.';
    // OpenStreetMap primero: es la que suele traer teléfono y web.
    lists.sort((a, b) => (a.firstOrNull?.origin == 'OpenStreetMap' ? 0 : 1).compareTo(b.firstOrNull?.origin == 'OpenStreetMap' ? 0 : 1));
    return OpenSearchResult(mergeSuppliers(p, lists), found, failed);
  } finally {
    if (client == null) c.close();
  }
}

/// Texto de atribución de las fuentes usadas (obligatorio en ODbL y CC BY).
String attributionFor(String cc) => [
      for (final s in sourcesFor(cc))
        switch (s.id) {
          'osm' => '© colaboradores de OpenStreetMap (ODbL)',
          'wikidata' => 'Wikidata (CC0)',
          'sirene' => 'Insee SIRENE / annuaire-entreprises.data.gouv.fr (Licence Ouverte 2.0)',
          'brreg' => 'Brønnøysundregistrene y Kartverket (NLOD 2.0)',
          'eurostat' => '© Unión Europea, Eurostat (CC BY 4.0)',
          _ => s.name,
        }
    ].join(' · ');
