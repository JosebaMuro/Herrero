// Embedding del oficio: tipología por el significado sin modelos.
import 'package:flutter_test/flutter_test.dart';
import 'package:herrero/engine/comprehension_aids.dart';
import 'package:herrero/engine/domain_embedding.dart';
import 'package:herrero/engine/model.dart';

import 'comprehension_bench_test.dart' as bench;

/// Peticiones que no nombran la estructura (no están en los prototipos).
const held = <(String, StructureType)>[
  ('necesito dar sombra a los coches de la empresa', StructureType.marquesina),
  ('quiero poner placas solares encima de las plazas de aparcamiento', StructureType.marquesina),
  ('unir las dos naves por arriba para pasar a pie', StructureType.pasarela),
  ('ganar espacio en el local poniendo oficinas encima', StructureType.entreplanta),
  ('aprovechar la doble altura del garaje para un trastero', StructureType.entreplanta),
  ('colocar las cajas de la tienda en baldas metálicas', StructureType.estanteria),
  ('mover piezas de 2 t con un diferencial', StructureType.portico),
  ('elevar el depósito de agua de 5000 litros a 4 m', StructureType.torre),
  ('anunciar la tienda en la carretera con un letrero alto', StructureType.poste),
  ('entrada de vehículos a la parcela de 4 m que se abra sola', StructureType.cancela),
  ('sujetar el tejado del almacén con cuchillos de tubo', StructureType.cercha),
  ('peldaños para llegar al altillo', StructureType.escalera),
  ('proteger el hueco de la escalera para que nadie se caiga', StructureType.barandilla),
  ('separar mi parcela de la del vecino', StructureType.valla),
  ('una puerta corrediza para el almacén', StructureType.cancela),
  ('poner la bandera del ayuntamiento a 10 m', StructureType.poste),
  ('un soporte alto para el aljibe', StructureType.torre),
  ('un emparrado para el jardín', StructureType.marquesina),
  ('una tejavana para el coche', StructureType.marquesina),
];

void main() {
  test('reconoce la tipología sin nombrarla', () {
    var ok = 0;
    final fails = <String>[];
    for (final (p, t) in held) {
      final r = domainRank(p);
      if (r.isNotEmpty && r.first.$1 == t) {
        ok++;
      } else {
        fails.add('$p → ${r.isEmpty ? '-' : r.first.$1.name}');
      }
    }
    // ignore: avoid_print
    print('Embedding del oficio, peticiones sin nombre de estructura: $ok / ${held.length}\n${fails.join('\n')}');
    expect(ok / held.length, greaterThanOrEqualTo(0.9));
  });

  test('tipología del banco solo con el embedding del oficio', () {
    var ok = 0;
    for (final c in bench.cases) {
      final r = domainRank(c.prompt);
      if (r.isNotEmpty && r.first.$1 == c.type) ok++;
    }
    // ignore: avoid_print
    print('Banco, tipología solo con el embedding del oficio: $ok / ${bench.cases.length}');
    // con e5-small solo, 106 / 155
    expect(ok / bench.cases.length, greaterThanOrEqualTo(0.95));
  });

  test('sinónimos y regionalismos se parecen más que otra estructura', () {
    expect(domainSimilarity('tejavana para el coche', 'marquesina para aparcar'),
        greaterThan(domainSimilarity('tejavana para el coche', 'barandilla de balcon')));
    expect(domainSimilarity('pasamanos de la escalera', 'barandal de escalera'),
        greaterThan(domainSimilarity('pasamanos de la escalera', 'valla de la finca')));
    expect(domainConceptNames('calaminón sobre la cochera'), containsAll(['chapa', 'vehiculo']));
    expect(domainRank('hola buenas'), isEmpty);
  });

  test('con un modelo, el oficio solo desempata', () {
    const model = [(StructureType.valla, 0.900), (StructureType.barandilla, 0.899)];
    final fused = fuseRankings(model, domainRank('para que no se caigan los niños del balcón'));
    expect(fused.first.$1, StructureType.barandilla);
    const clear = [(StructureType.valla, 0.95), (StructureType.barandilla, 0.85)];
    expect(fuseRankings(clear, domainRank('para que no se caigan los niños del balcón')).first.$1, StructureType.valla);
    expect(fuseRankings(const [], domainRank('rack de palets')).first.$1, StructureType.estanteria);
  });

  test('las correcciones guardadas se buscan también por significado', () {
    const pool = [
      ('barandilla de 3 m para el balcón', '{"tipo": "barandilla"}'),
      ('valla de 20 m para la finca', '{"tipo": "valla"}'),
      ('estantería de 4 niveles', '{"tipo": "estanteria"}'),
    ];
    expect(nearestExamples('antepecho de terraza de 2 m', pool, k: 1).single.$1, contains('balcón'));
  });
}
