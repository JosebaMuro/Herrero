import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:pdf/widgets.dart' as pw;

import '../engine/budget.dart';
import '../engine/model.dart';
import '../views/drawing_utils.dart';
import '../views/iso_view.dart';
import '../views/render_view.dart';
import 'sections_pdf_core.dart';

export 'sections_pdf_core.dart';

Future<Uint8List> _png(ui.Image img) async {
  final bd = await img.toByteData(format: ui.ImageByteFormat.png);
  img.dispose();
  return bd!.buffer.asUint8List();
}

/// Genera un PDF con los apartados pedidos, cada uno empezando en página
/// nueva con su cabecera y su propia numeración («Soldadura · pág. 2 de 3»).
Future<Uint8List> buildSectionsPdf(
  Design d,
  List<ProjectSection> sections, {
  Finish finish = Finish.galvanizado,
  Uint8List? aiPhoto,
  Budget? budget,
  ProjectInfo info = const ProjectInfo(),
  bool budgetDetail = true,
}) async {
  final reg = pw.Font.ttf(await rootBundle.load('assets/fonts/Roboto-Regular.ttf'));
  final bold = pw.Font.ttf(await rootBundle.load('assets/fonts/Roboto-Bold.ttf'));
  // Imágenes solo si algún apartado las usa, y se sueltan al acabar.
  Uint8List? render, iso;
  if (aiPhoto == null && sections.any((s) => s.needsRender)) {
    final (_, img) = await renderHq(d, finish, OrbitCamera(), width: 1200, height: 800, ss: 2);
    render = await _png(img);
  }
  if (sections.any((s) => s.needsIso)) {
    iso = await _png(await paintToImage((c, s) => IsoPainter(d).paint(c, s), const Size(1100, 760), 2));
  }
  return buildSectionsPdfWith(d, sections,
      regular: reg, bold: bold, render: render, iso: iso, aiPhoto: aiPhoto, budget: budget, info: info,
      budgetDetail: budgetDetail);
}
