import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:herrero/engine/pricing.dart';
import 'package:herrero/services/open_b2b.dart';

void main() {
  group('país y fuentes', () {
    test('país desde el idioma del sistema', () {
      expect(countryFromLocale('es_ES'), 'es');
      expect(countryFromLocale('fr-FR'), 'fr');
      expect(countryFromLocale('nb_NO.UTF-8'), 'no');
      expect(countryFromLocale('de'), 'de');
      expect(countryFromLocale('C'), '');
    });

    test('cada país consulta sus bases abiertas', () {
      List<String> ids(String cc) => [for (final s in sourcesFor(cc)) s.id];
      expect(ids('es'), ['osm', 'wikidata', 'eurostat']);
      expect(ids('fr'), ['osm', 'wikidata', 'sirene', 'eurostat']);
      expect(ids('no'), ['osm', 'wikidata', 'brreg', 'eurostat']);
      expect(ids('us'), ['osm']); // fuera de Europa: solo OpenStreetMap
      expect(attributionFor('es'), contains('OpenStreetMap (ODbL)'));
      expect(attributionFor('es'), contains('Eurostat (CC BY 4.0)'));
    });

    test('todas las fuentes son de licencia abierta', () {
      for (final s in openSources) {
        expect(s.license, matches(RegExp(r'ODbL|CC0|CC BY|Licence Ouverte|NLOD')));
      }
    });
  });

  group('lectores', () {
    test('Wikidata: coordenadas, web y sin repetir', () {
      final body = jsonEncode({
        'results': {
          'bindings': [
            for (var i = 0; i < 2; i++)
              {
                'item': {'value': 'http://www.wikidata.org/entity/Q8203400'},
                'itemLabel': {'value': 'ArcelorMittal Sestao'},
                'coord': {'value': 'Point(-3.0000604 43.3071403)'},
                'web': {'value': 'https://spain.arcelormittal.com/'},
              },
            {
              'item': {'value': 'http://www.wikidata.org/entity/Q1'},
              'itemLabel': {'value': 'Q1'},
              'coord': {'value': 'Point(0 0)'},
            },
          ]
        }
      });
      final l = parseWikidata(body);
      expect(l, hasLength(1));
      expect(l.first.id, 'wdQ8203400');
      expect(l.first.location!.lat, closeTo(43.307, 1e-3));
      expect(l.first.location!.lon, closeTo(-3.0, 1e-3));
      expect(l.first.origin, 'Wikidata');
    });

    test('SIRENE: establecimientos activos de metal, sin compraventa de oro', () {
      final body = jsonEncode({
        'total_pages': 1,
        'results': [
          {
            'siren': '123456789',
            'nom_complet': 'ACIERS DU RHONE',
            'activite_principale': '46.72Z',
            'matching_etablissements': [
              {'siret': '12345678900011', 'activite_principale': '46.72Z', 'etat_administratif': 'A', 'adresse': '1 RUE DU FER 69000 LYON', 'latitude': '45.76', 'longitude': '4.83'},
              {'siret': '12345678900029', 'activite_principale': '46.72Z', 'etat_administratif': 'F', 'latitude': '45.7', 'longitude': '4.8'},
            ],
            'siege': {'siret': '12345678900011', 'activite_principale': '46.72Z', 'latitude': '45.76', 'longitude': '4.83'},
          },
          {
            'siren': '512412628',
            'nom_complet': "L'OR EN CASH",
            'matching_etablissements': [
              {'siret': '51241262801408', 'activite_principale': '46.72Z', 'nom_commercial': "L'OR EN CASH", 'latitude': '48.8', 'longitude': '2.3'},
            ],
          },
        ]
      });
      final l = parseSirene(body);
      expect(l, hasLength(1));
      expect(l.first.name, 'ACIERS DU RHONE');
      expect(l.first.cif, '123456789');
      expect(l.first.address, contains('LYON'));
      expect(l.first.origin, 'SIRENE');
    });

    test('Brønnøysund: dirección, teléfono y sin empresas en quiebra', () {
      final body = jsonEncode({
        '_embedded': {
          'enheter': [
            {
              'organisasjonsnummer': '916591144',
              'navn': 'STÅL AS',
              'telefon': '22 76 44 00',
              'epostadresse': 'post@stal.no',
              'forretningsadresse': {'adresse': ['Rosenholmveien 12'], 'postnummer': '1252', 'poststed': 'OSLO'},
            },
            {'organisasjonsnummer': '1', 'navn': 'KONKURS AS', 'konkurs': true},
          ]
        }
      });
      final l = parseBrreg(body);
      expect(l, hasLength(1));
      expect(l.first.address, 'Rosenholmveien 12, 1252 OSLO');
      expect(l.first.phone, '22 76 44 00');
      expect(l.first.location, isNull);
    });

    test('Eurostat: índice del acero y variación', () {
      final body = jsonEncode({
        'value': {'0': 107.7, '3': 112.2, '12': 125.0},
        'dimension': {
          'time': {
            'category': {
              'index': {for (var i = 0; i < 13; i++) '20${i < 2 ? '25' : '26'}-${((i + 10) % 12 + 1).toString().padLeft(2, '0')}': i}
            }
          }
        }
      });
      final idx = parseEurostat(body, 'ES', 'C24')!;
      expect(idx.months, hasLength(3));
      expect(idx.lastMonth, '2026-11');
      expect(idx.last, 125.0);
      expect(idx.changeOver(2), closeTo((125 / 107.7 - 1) * 100, 1e-9));
      expect(idx.factorSince('2026-02'), closeTo(125 / 112.2, 1e-9));
      expect(idx.changeOver(5), isNull);
    });
  });

  test('las consultas piden lo justo', () {
    const p = GeoPoint(48.85, 2.35);
    final u = sireneUri(p, 300, 1);
    expect(u.queryParameters['radius'], '50'); // máximo de la API
    expect(u.queryParameters['activite_principale'], contains('46.72Z'));
    expect(brregUri(['0301', '3201'], 0).queryParameters['kommunenummer'], '0301,3201');
    expect(wikidataQuery(p, 40), contains('Point(2.35000 48.85000)'));
    expect(ringPoints(p, 20), hasLength(17));
  });

  test('juntar fuentes sin repetir y completando datos', () {
    const here = GeoPoint(43.26, -2.93);
    final osm = [Supplier(id: 'osmn1', name: 'Hierros Bilbao S.L.', location: const GeoPoint(43.27, -2.93), phone: '944000000', origin: 'OpenStreetMap')];
    final wd = [
      Supplier(id: 'wdQ1', name: 'Hierros Bilbao', location: const GeoPoint(43.2705, -2.9302), web: 'https://hb.es', origin: 'Wikidata'),
      Supplier(id: 'wdQ2', name: 'Aceros Lejos', location: const GeoPoint(43.5, -2.9), origin: 'Wikidata'),
    ];
    final m = mergeSuppliers(here, [osm, wd]);
    expect(m, hasLength(2));
    expect(m.first.web, 'https://hb.es');
    expect(m.first.phone, '944000000');
    expect(m.first.origin, 'OpenStreetMap + Wikidata');
    expect(m.last.name, 'Aceros Lejos');
  });

  test('el proveedor guarda su fuente', () {
    final s = Supplier(id: 'x', name: 'A', origin: 'SIRENE');
    expect(Supplier.fromJson(s.toJson()).origin, 'SIRENE');
  });
}
