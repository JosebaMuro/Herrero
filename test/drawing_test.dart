import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:herrero/engine/designer.dart';
import 'package:herrero/engine/drawing.dart';
import 'package:herrero/engine/model.dart';
import 'package:herrero/engine/parser.dart';
import 'package:herrero/engine/spec_json.dart';

StructureSpec _spec(StructureType t, StructureDrawing d, {String roofing = 'chapa grecada'}) =>
    StructureSpec(type: t, length: 1, width: 1, height: 1, roofing: roofing, drawing: d);

void main() {
  test('pórtico a dos aguas dibujado: calcula, despieza y reparte esfuerzos', () {
    final dr = StructureDrawing.gable(span: 12, eave: 5, slopePct: 10, frames: 5, spacing: 5);
    final d = designFromSpec(_spec(StructureType.nave, dr), '');
    expect(d.spec.width, closeTo(12, 0.01));
    expect(d.spec.length, closeTo(20, 0.01));
    expect(d.spec.height, closeTo(5, 0.01));
    expect(d.spec.slopePct, closeTo(10, 0.1));
    expect(d.pieces, isNotEmpty);
    expect(d.checks, isNotEmpty);
    expect(d.warnings.join(' '), isNot(contains('mecanismo')));
    expect(d.maxUtilization, lessThanOrEqualTo(1.0));
    expect(d.members.where((m) => m.role == MemberRole.column).length, 10);
    expect(d.members.where((m) => m.role == MemberRole.purlin), isNotEmpty);
    expect(d.members.where((m) => m.role == MemberRole.brace), isNotEmpty);
    expect(d.surfaces.where((s) => s.kind == SurfaceKind.roof).length, 2);
    expect(d.footings.length, 10);
    final col = d.members.firstWhere((m) => m.role == MemberRole.column).profile;
    final raf = d.members.firstWhere((m) => m.role == MemberRole.rafter).profile;
    // una nave de 12 m con pórticos cada 5 m: perfiles de un orden razonable
    expect(col.kgm, inInclusiveRange(15, 120));
    expect(raf.kgm, inInclusiveRange(15, 120));
    // ignore: avoid_print
    print('pilar ${col.name}, dintel ${raf.name}, ${d.steelKg.toStringAsFixed(0)} kg, η ${d.maxUtilization.toStringAsFixed(2)}');
  });

  test('viga biapoyada: el análisis matricial da qL²/8', () {
    final dr = StructureDrawing(frames: 3, spacing: 1, link: false, bracing: false);
    dr.addBar(0, 3, 6, 3, role: MemberRole.joist);
    dr.nodes[0].support = DrawSupport.pinned;
    dr.nodes[1].support = DrawSupport.pinned;
    final s = _spec(StructureType.entreplanta, dr)..liveLoad = 3;
    final d = designFromSpec(s, '');
    final c = d.checks.firstWhere((c) => c.description.startsWith('Flexión'));
    // q = 1 m · (1,35·0,6 + 1,5·3) + peso propio -> M ≈ q·36/8
    final m = double.parse(RegExp(r'MEd = ([\d,]+)').firstMatch(c.detail)![1]!.replaceAll(',', '.'));
    expect(m, greaterThan(5.31 * 36 / 8));
    expect(m, lessThan(5.31 * 36 / 8 * 1.1));
  });

  test('cercha sobre dos apoyos y barandilla en un plano', () {
    final t = designFromSpec(_spec(StructureType.cercha, StructureDrawing.truss()), '');
    expect(t.warnings.join(' '), isNot(contains('mecanismo')));
    expect(t.members.any((m) => m.role == MemberRole.diagonal), isTrue);
    final r = designFromSpec(_spec(StructureType.barandilla, StructureDrawing.railing(length: 3)), '');
    expect(r.members.every((m) => m.a.y == 0 && m.b.y == 0), isTrue);
    expect(r.spec.length, closeTo(3, 0.01));
    expect(r.members.any((m) => m.role == MemberRole.baluster), isTrue);
    expect(r.welds, isNotEmpty);
  });

  test('mecanismo: avisa', () {
    final dr = StructureDrawing(frames: 1);
    dr.addBar(0, 0, 0, 3, role: MemberRole.column);
    dr.addBar(4, 0, 4, 3, role: MemberRole.column);
    dr.addBar(0, 3, 4, 3, role: MemberRole.beam);
    for (final n in dr.nodes) {
      if (n.support != DrawSupport.none) n.support = DrawSupport.pinned;
    }
    for (final b in dr.bars) {
      b.hinged = true;
    }
    final d = designFromSpec(_spec(StructureType.portico, dr), '');
    expect(d.warnings.join(' '), contains('mecanismo'));
  });

  test('dibujo: partir barras, quitar, longitud y problemas', () {
    final dr = StructureDrawing();
    dr.addBar(0, 0, 0, 4);
    expect(dr.bars.single.role, MemberRole.column);
    expect(dr.nodes.first.support, DrawSupport.fixed);
    dr.addBar(0, 2, 3, 2); // nace en mitad del pilar: lo parte
    expect(dr.bars.length, 3);
    expect(dr.problems(), isEmpty);
    final beam = dr.bars.firstWhere((b) => b.role == MemberRole.beam);
    dr.setBarLength(beam, 4);
    expect(dr.barLength(beam), closeTo(4, 1e-9));
    dr.removeBar(beam);
    expect(dr.nodes.length, 3);
    dr.addBar(10, 5, 11, 5);
    expect(dr.problems().join(' '), contains('sin unión'));
  });

  test('se guarda en el proyecto y se recupera igual', () {
    final dr = StructureDrawing.canopy();
    dr.bars.first.profile = 'SHS 100x4';
    final s = _spec(StructureType.marquesina, dr);
    final back = specFromJson(specToJson(s));
    expect(back.drawing, isNotNull);
    expect(back.drawing!.bars.length, 3);
    expect(back.drawing!.bars.first.profile, 'SHS 100x4');
    expect(back.drawing!.frames, dr.frames);
    final d1 = designFromSpec(s, ''), d2 = designFromSpec(back, '');
    expect(d2.steelKg, closeTo(d1.steelKg, 0.01));
    expect(d2.members.where((m) => m.role == MemberRole.column).first.profile.name, 'SHS 100x4');
  });

  test('del diseño calculado al dibujo (nave y barandilla)', () {
    final nave = designFromPrompt('Nave a dos aguas de 20 x 12 m, 5 m al alero, pórticos cada 5 m');
    final dr = StructureDrawing.fromDesign(nave);
    expect(dr.frames, nave.frameX.length);
    expect(dr.uMax - dr.uMin, closeTo(12, 0.3));
    expect(dr.bars.any((b) => b.role == MemberRole.column), isTrue);
    expect(dr.nodes.any((n) => n.support != DrawSupport.none), isTrue);
    final again = designFromSpec(parsePrompt('nave')..drawing = dr, '');
    expect(again.members, isNotEmpty);
    // la marquesina de Joseba pasada al editor da un peso del mismo orden
    final mq = designFromPrompt('Marquesina para 2 coches de 5,5 x 5 m y 2,4 m de alto, panel sándwich, galvanizada');
    final drq = StructureDrawing.fromDesign(mq);
    expect(drq.problems(), isEmpty);
    for (final b in drq.bars) {
      b.profile = '';
    }
    final mq2 = designFromSpec(mq.spec..drawing = drq, mq.prompt);
    expect(mq2.surfaces.any((s) => s.kind == SurfaceKind.roof), isTrue);
    expect(mq2.steelKg, inInclusiveRange(mq.steelKg * 0.5, mq.steelKg * 2));
    // ignore: avoid_print
    print('marquesina: ${mq.steelKg.toStringAsFixed(0)} kg por tipología, ${mq2.steelKg.toStringAsFixed(0)} kg dibujada');
    final bar = designFromPrompt('Barandilla de 4 m de largo y 1,1 m de alto');
    final dr2 = StructureDrawing.fromDesign(bar);
    expect(dr2.frames, 1);
    expect(dr2.uMax - dr2.uMin, greaterThan(3));
    expect(math.max(0, dr2.vMax), greaterThan(0.9));
  });

  test('partir una barra en tramos y mover nudos fundiéndolos', () {
    final dr = StructureDrawing()..addBar(0, 3, 6, 3);
    final beam = dr.bars.single;
    final r = dr.splitBar(beam, 3);
    expect(dr.bars.length, 3);
    expect(r.nodes.length, 2);
    expect(dr.barLength(beam), closeTo(2, 1e-9));
    expect(dr.nodes[r.nodes.first].u, closeTo(2, 1e-9));
    expect(dr.bars.every((b) => b.role == beam.role), isTrue);
    // un pilar suelto que se lleva bajo el primer nudo intermedio queda unido
    dr.addBar(5, 0, 5, 2.5);
    final top = dr.nodes.indexWhere((n) => n.u == 5 && n.v == 2.5);
    final foot = dr.nodes.indexWhere((n) => n.u == 5 && n.v == 0);
    final ids = dr.moveNodes([top, foot], -3, 0.5);
    expect(dr.nodes.length, 5); // 4 de la viga partida + el pie (la cabeza se fundió)
    expect(dr.nodes[ids[top]!].u, closeTo(2, 1e-9));
    expect(dr.nodes[ids[top]!].v, closeTo(3, 1e-9));
    expect(dr.barsAt(ids[top]!).length, 3);
    expect(dr.problems(), isEmpty);
  });
}
