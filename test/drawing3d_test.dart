// Editor en 3D: nudos con fondo, copiar/pegar/duplicar en el espacio y
// análisis matricial de barras espaciales.
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:herrero/engine/designer.dart';
import 'package:herrero/engine/drawing.dart';
import 'package:herrero/engine/model.dart';
import 'package:herrero/engine/parser.dart';
import 'package:herrero/engine/profiles.dart';
import 'package:herrero/engine/spec_json.dart';

void main() {
  final ipe = profileByName('IPE 200')!;
  const e = 210000.0; // N/mm²

  group('análisis de barras espaciales', () {
    for (final along in ['u', 'w']) {
      test('ménsula a lo largo de $along: flecha PL³/3EI y momento PL', () {
        final dr = StructureDrawing();
        if (along == 'u') {
          dr.addBar(0, 3, 4, 3);
        } else {
          dr.addBar(0, 3, 0, 3, w1: 0, w2: 4);
        }
        dr.nodes[0].support = DrawSupport.fixed;
        dr.nodes[1].support = DrawSupport.none;
        final r = spaceFrameForTest(dr, ipe, nodal: {
          1: [0, -10, 0]
        });
        final ei = e * 1000 * ipe.iy * 1e-8; // kN·m²
        expect(r.unstable, isFalse);
        expect(-r.disp[6 + 1], closeTo(10 * 64 / (3 * ei), 1e-5));
        expect(r.moments.single.$1, closeTo(40, 0.01));
        expect(r.moments.single.$2, closeTo(0, 0.01));
        expect(r.reactions[0][1], closeTo(10, 1e-6));
      });
    }

    test('carga horizontal perpendicular: flexión en el eje débil (Iz)', () {
      final dr = StructureDrawing()..addBar(0, 3, 4, 3);
      dr.nodes[0].support = DrawSupport.fixed;
      final r = spaceFrameForTest(dr, ipe, nodal: {
        1: [0, 0, 5]
      });
      final ei = e * 1000 * ipe.iz * 1e-8;
      expect(r.disp[6 + 2], closeTo(5 * 64 / (3 * ei), 1e-4));
      expect(r.moments.single.$2, closeTo(20, 0.01));
    });

    test('viga biapoyada con carga repartida: qL²/8 y reacciones qL/2', () {
      final dr = StructureDrawing()..addBar(0, 2, 0, 2, w1: 0, w2: 6);
      dr.nodes[0].support = DrawSupport.pinned;
      dr.nodes[1].support = DrawSupport.pinned;
      final r = spaceFrameForTest(dr, ipe, barLoads: {
        0: [0, -4, 0]
      });
      expect(r.moments.single.$1, closeTo(4 * 36 / 8, 0.01));
      expect(r.reactions[0][1], closeTo(12, 1e-6));
      expect(r.reactions[1][1], closeTo(12, 1e-6));
    });

    test('pórtico en L en el espacio: equilibrio de reacciones', () {
      final dr = StructureDrawing()
        ..addBar(0, 0, 0, 3)
        ..addBar(0, 3, 0, 3, w1: 0, w2: 4)
        ..addBar(0, 3, 3, 3, w1: 4, w2: 4);
      final top = dr.nodes.length - 1;
      final r = spaceFrameForTest(dr, ipe, nodal: {
        top: [1, -8, 2]
      });
      final base = dr.nodes.indexWhere((n) => n.support != DrawSupport.none);
      expect(r.reactions[base][0], closeTo(-1, 1e-6));
      expect(r.reactions[base][1], closeTo(8, 1e-6));
      expect(r.reactions[base][2], closeTo(-2, 1e-6));
    });

    test('mecanismo: barra suelta sin apoyos fijos en el plano lateral', () {
      final dr = StructureDrawing()..addBar(0, 0, 0, 3);
      dr.nodes[0].support = DrawSupport.pinned;
      final r = spaceFrameForTest(dr, ipe, nodal: {
        1: [1, 0, 0]
      });
      expect(r.unstable, isTrue);
    });
  });

  test('el dibujo 3D se guarda con el fondo y vuelve igual', () {
    final d = StructureDrawing.gable3d(span: 10, eave: 4, frames: 3, spacing: 5);
    expect(d.is3d, isTrue);
    final back = StructureDrawing.fromJson(d.toJson());
    expect(back.is3d, isTrue);
    expect(back.nodes.length, d.nodes.length);
    expect(back.bars.length, d.bars.length);
    expect(back.wMax, closeTo(10, 1e-9));
    // un dibujo plano antiguo sigue siendo plano
    expect(StructureDrawing.fromJson(StructureDrawing.gable().toJson()).is3d, isFalse);
  });

  test('pasar un pórtico repetido a 3D: copias, correas, atado y cruces', () {
    final d = StructureDrawing.gable(span: 12, eave: 5, frames: 4, spacing: 5);
    final n0 = d.nodes.length, b0 = d.bars.length;
    d.expandTo3d();
    expect(d.frames, 1);
    expect(d.nodes.length, 4 * n0);
    expect(d.bars.where((b) => b.role == MemberRole.purlin).length, 3 * 3); // 3 nudos de faldón x 3 vanos
    expect(d.bars.where((b) => b.role == MemberRole.brace).length, greaterThan(0));
    expect(d.bars.length, greaterThan(4 * b0));
    expect(d.problems(), isEmpty);
  });

  test('copiar y pegar en 3D: un pilar a otro fondo queda unido a la viga', () {
    final d = StructureDrawing()
      ..addBar(0, 0, 0, 3)
      ..addBar(0, 3, 0, 3, w1: 0, w2: 6, role: MemberRole.beam);
    final col = d.bars.first;
    final frag = d.extract(selBars: [col]);
    final r = d.paste(frag, 0, 0, dw: 3);
    expect(r.bars.single.role, MemberRole.column);
    // la viga de fondo se ha partido en el pie del pilar pegado
    expect(d.bars.where((b) => b.role == MemberRole.beam).length, 2);
    expect(d.nodes.where((n) => n.support == DrawSupport.fixed).length, 2);
    expect(d.nodes.any((n) => n.w == 3 && n.v == 0), isTrue);
  });

  test('duplicar un pórtico en fondo uniendo con vigas de atado', () {
    final d = StructureDrawing.platform(span: 6, height: 3, frames: 1);
    final r = d.duplicate(selBars: [...d.bars], du: 0, dv: 0, dw: 4, copies: 2, join: true, joinRole: MemberRole.beam);
    expect(r.bars.length, 3);
    expect(d.is3d, isTrue);
    expect(d.bars.length, 3 * 3 + 2 * 2); // 3 pórticos + vigas de fondo en los 2 nudos altos de cada vano
    expect(d.wMax, closeTo(8, 1e-9));
    expect(d.problems(), isEmpty);
  });

  test('calcula una nave dibujada en 3D y prepara la geometría del diseño', () {
    final dr = StructureDrawing.gable3d(span: 12, eave: 5, slopePct: 10, frames: 5, spacing: 5);
    final s = parsePrompt('nave de 12 x 20 m');
    s.drawing = dr;
    final d = designFromSpec(s, 'nave dibujada en 3D');
    expect(d.members.length, dr.bars.length);
    expect(d.checks, isNotEmpty);
    expect(d.warnings.any((w) => w.contains('mecanismo')), isFalse, reason: d.warnings.join('\n'));
    expect(d.checks.every((c) => c.utilization <= 1.0), isTrue,
        reason: d.checks.where((c) => c.utilization > 1).map((c) => '${c.element} ${c.description} ${c.utilization} ${c.detail}').join('\n'));
    expect(d.spec.length, closeTo(20, 1e-6));
    expect(d.spec.width, closeTo(12, 1e-6));
    expect(d.surfaces.where((x) => x.kind == SurfaceKind.roof), isNotEmpty);
    expect(d.footings.length, 10);
    expect(d.hypotheses.any((h) => h.contains('barras espaciales')), isTrue);
    // los pilares miden lo que el alero
    final cols = d.members.where((m) => m.role == MemberRole.column).toList();
    expect(cols.length, 10);
    expect(cols.every((m) => (m.length - 5).abs() < 1e-6), isTrue);
    // correas a lo largo de x (fondo)
    final pur = d.members.firstWhere((m) => m.role == MemberRole.purlin);
    expect((pur.b - pur.a).x.abs(), closeTo(5, 1e-6));
    // y se guarda en la ficha
    final back = specFromJson(specToJson(d.spec));
    expect(back.drawing?.is3d, isTrue);
  });

  test('entreplanta 3D con vigas en las dos direcciones: el forjado va en una', () {
    final dr = StructureDrawing();
    for (final (u, w) in [(0.0, 0.0), (6.0, 0.0), (0.0, 4.0), (6.0, 4.0)]) {
      dr.addBar(u, 0, u, 3, w1: w, w2: w);
    }
    dr.addBar(0, 3, 6, 3, w1: 0, w2: 0, role: MemberRole.beam);
    dr.addBar(0, 3, 6, 3, w1: 4, w2: 4, role: MemberRole.beam);
    dr.addBar(0, 3, 0, 3, w1: 0, w2: 4, role: MemberRole.beam);
    dr.addBar(6, 3, 6, 3, w1: 0, w2: 4, role: MemberRole.beam);
    final s = parsePrompt('entreplanta de 6 x 4 m');
    s.drawing = dr;
    final d = designFromSpec(s, '');
    expect(d.members.length, 8);
    expect(d.surfaces.where((x) => x.kind == SurfaceKind.floor).length, 1);
    expect(d.checks.every((c) => c.utilization <= 1.0), isTrue);
    expect(d.hypotheses.any((h) => h.contains('en 2 barras')), isTrue, reason: d.hypotheses.join('\n'));
    expect(math.max(d.spec.length, d.spec.width), closeTo(6, 1e-6));
  });
}
