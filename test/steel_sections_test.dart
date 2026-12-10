import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:herrero/engine/designer.dart';
import 'package:herrero/engine/model.dart';
import 'package:herrero/engine/parser.dart';
import 'package:herrero/engine/profiles.dart';
import 'package:herrero/engine/steel_sections.dart';
import 'package:herrero/engine/vocabulary.dart';
import 'package:herrero/screens/catalog_screen.dart';

void main() {
  void near(double got, double want, String what, [double tol = 0.03]) =>
      expect((got - want).abs() / want, lessThan(tol), reason: '$what: $got frente a $want');

  test('la geometría da las propiedades del prontuario (IPE, HEB, UPN)', () {
    for (final (p, r) in [(profileByName('IPE 300')!, 15.0), (profileByName('HEB 200')!, 18.0), (profileByName('IPE 160')!, 9.0)]) {
      final g = iSection('x', p.family, p.h, p.b, p.tw, p.tf, r);
      near(g.area, p.area, '${p.name} A');
      near(g.iy, p.iy, '${p.name} Iy');
      near(g.wply, p.wply, '${p.name} Wpl');
      near(g.iz, p.iz, '${p.name} Iz', 0.05);
    }
    final u = profileByName('UPN 200')!;
    final g = uSection('x', u.h, u.b, u.tw, u.tf, 11.5);
    near(g.area, u.area, 'UPN A');
    near(g.iy, u.iy, 'UPN Iy', 0.04);
  });

  test('series nuevas con valores de prontuario', () {
    final hea = profileByName('HEA 200')!;
    near(hea.area, 53.8, 'HEA 200 A');
    near(hea.iy, 3692, 'HEA 200 Iy');
    near(hea.kgm, 42.3, 'HEA 200 kg/m');
    final hem = profileByName('HEM 200')!;
    near(hem.area, 131, 'HEM 200 A');
    near(hem.iy, 10640, 'HEM 200 Iy');
    final ipn = profileByName('IPN 200')!;
    near(ipn.area, 33.4, 'IPN 200 A');
    near(ipn.iy, 2140, 'IPN 200 Iy', 0.05);
    final upe = profileByName('UPE 200')!;
    near(upe.area, 29.0, 'UPE 200 A');
    near(upe.iy, 1910, 'UPE 200 Iy');
    near(profileByName('L 100x50x8')!.area, 11.4, 'L 100x50x8 A', 0.04);
    near(profileByName('T 50x6')!.area, 5.66, 'T 50 A', 0.04);
    near(profileByName('Cuadradillo 12')!.kgm, 1.13, 'cuadradillo 12');
    near(profileByName('C 200x70x20x3')!.area, 11.0, 'C 200 A', 0.06);
    expect(profileByName('Z 200x70x20x2.5'), isNotNull);
    expect(profileByName('Omega 40x40x1.5'), isNotNull);
    expect(profileByName('CHS 48.3x4'), isNotNull);
    expect(profileByName('Pletina 100x10'), isNotNull);
  });

  test('todas las series tienen perfiles válidos y nombres únicos', () {
    final names = <String>{};
    for (final s in sectionSeries) {
      expect(s.profiles, isNotEmpty, reason: s.name);
      for (final p in s.profiles) {
        expect(p.area > 0 && p.iy > 0 && p.iz > 0 && p.kgm > 0, isTrue, reason: p.name);
        final free = {SectionShape.t, SectionShape.omega, SectionShape.l, SectionShape.flat, SectionShape.rail};
        expect(p.iy >= p.iz * 0.99 || free.contains(s.shape) || s.id == 'uplegada' || s.id == 'alu', isTrue,
            reason: '${p.name} eje fuerte');
      }
    }
    for (final p in allProfiles) {
      expect(names.add(p.name.toUpperCase()), isTrue, reason: 'repetido ${p.name}');
    }
    expect(allProfiles.length, greaterThan(1800));
    // la búsqueda por nombre no distingue espacios ni puntos: tampoco puede haber dos iguales así
    final keys = <String>{};
    for (final p in allProfiles) {
      expect(keys.add(p.name.toUpperCase().replaceAll(RegExp(r'[\s.]'), '')), isTrue, reason: 'clave repetida ${p.name}');
    }
    for (final s in sectionSeries) {
      expect(sectionGroups.any((g) => g.$1 == s.group), isTrue, reason: 'grupo de ${s.id}');
    }
  });

  test('prontuario ampliado: el peso calculado coincide con el del nombre', () {
    // UB, UC, HD e IPE 750 llevan los kg/m en el nombre; W y S, las libras por pie
    for (final id in ['ub', 'uc', 'hd', 'w', 's']) {
      for (final p in seriesById(id)!.profiles) {
        var m = double.parse(p.name.split('x').last);
        if (id == 'w' || id == 's') m *= 1.48816;
        near(p.kgm, m, '${p.name} kg/m', 0.02);
      }
    }
    for (final p in seriesById('ipe')!.profiles.where((p) => p.name.startsWith('IPE 750'))) {
      near(p.kgm, double.parse(p.name.split('x').last), p.name, 0.02);
    }
  });

  test('prontuario ampliado: valores de prontuario', () {
    near(profileByName('IPE A 200')!.kgm, 18.4, 'IPE A 200');
    near(profileByName('IPE A 200')!.iy, 1591, 'IPE A 200 Iy');
    near(profileByName('IPE O 300')!.kgm, 49.3, 'IPE O 300');
    near(profileByName('IPE O 300')!.iy, 9994, 'IPE O 300 Iy');
    near(profileByName('HEAA 200')!.kgm, 34.6, 'HEAA 200');
    near(profileByName('HEAA 200')!.iy, 2944, 'HEAA 200 Iy');
    near(profileByName('UAP 150')!.kgm, 17.9, 'UAP 150');
    near(profileByName('UB 305x165x40')!.iy, 8503, 'UB 305x165x40 Iy');
    near(profileByName('UC 203x203x46')!.iy, 4568, 'UC 203x203x46 Iy');
    near(profileByName('W 8x31')!.iy, 110 * 41.623, 'W 8x31 Ix');
    // angulares: Iy del eje paralelo al ala e Iz = eje de menor inercia (v)
    near(profileByName('L 100x8')!.iy, 145, 'L 100x8 Iy', 0.04);
    near(profileByName('L 100x8')!.iz, 59.9, 'L 100x8 Iv', 0.04);
    near(profileByName('L 150x100x10')!.iz, 112, 'L 150x100x10 Iv', 0.05);
    near(profileByName('L 100x50x8')!.iz, 12.8, 'L 100x50x8 Iv', 0.05);
    expect(profileByName('L 50x5')!.wply, greaterThan(0));
    // tubería de pulgadas, cerrajería, macizos y llantas
    near(profileByName('CHS 48.3x3.25')!.kgm, 3.61, 'tubo 1 1/2"');
    expect(pipeDiameter('1 1/2'), 48.3);
    near(profileByName('SHS 20x1')!.kgm, 0.60, 'tubo 20x20x1', 0.04);
    near(profileByName('R100')!.kgm, 61.7, 'redondo 100');
    near(profileByName('Pletina 400x50')!.kgm, 157, 'pletina 400x50');
    near(profileByName('Cuadradillo 100')!.kgm, 78.5, 'cuadradillo 100');
    // inoxidable y aluminio con su densidad
    near(profileByName('Alu SHS 40x2')!.kgm / profileByName('SHS 40x2')!.kgm, 2700 / 7850, 'aluminio');
    near(profileByName('Inox SHS 40x2')!.kgm / profileByName('SHS 40x2')!.kgm, 7900 / 7850, 'inox', 0.001);
    // carriles (modelo de tres rectángulos) frente al peso nominal
    for (final (n, kg) in [('A45', 22.1), ('A75', 56.2), ('A120', 100.0), ('S20', 19.8), ('S49', 49.4), ('60E1', 60.2)]) {
      near(profileByName('Carril $n')!.kgm, kg, 'carril $n', 0.08);
    }
    near(profileByName('Carril A75')!.iy, 531, 'carril A75 Iy', 0.06);
    // conformados y celosía
    final sg = profileByName('Sigma 200x70x20x2')!, c = profileByName('C 200x70x20x2')!;
    expect(sg.area, greaterThan(c.area));
    expect(profileByName('U plegada 100x50x3')!.kgm, closeTo(4.57, 0.1));
    final j = profileByName('Celosía 400 2L40x4')!;
    expect(j.iy, greaterThan(profileByName('IPE 200')!.iy));
    expect(j.kgm, lessThan(profileByName('IPE 200')!.kgm));
    // tramex: más canto de pletina, más luz; el peso ronda el comercial
    const g = GratingType(34, 38, 30, 2);
    expect(g.kgM2, closeTo(19.5, 2));
    expect(const GratingType(34, 38, 40, 3).maxSpan(5), greaterThan(g.maxSpan(5)));
    expect(g.maxSpan(2), greaterThan(g.maxSpan(5)));
  });

  test('prontuario ampliado: se piden por su nombre y por regionalismos', () {
    Map<String, String> pp(String t) => partProfiles(canonicalize(normalize(t)));
    expect(pp('pilares UC 203x203x46 y vigas UB 305x165x40'), {'pilares': 'UC 203x203x46', 'vigas': 'UB 305x165x40'});
    expect(pp('vigas IPR 10x22 y pilares W 8x31'), {'vigas': 'W 10x22', 'pilares': 'W 8x31'});
    expect(pp('vigas IPE A 200 y pilares HEAA 160'), {'vigas': 'IPE A 200', 'pilares': 'HEAA 160'});
    expect(pp('pilares HD 400x216, vigas IPE 750x147'), {'pilares': 'HD 400x216', 'vigas': 'IPE 750x147'});
    expect(pp('correas de montén')['correas'], 'c');
    expect(pp('pilares de PTR 100x100x4')['pilares'], 'SHS 100x4');
    expect(pp('pasamanos de tubo de 1 1/2 pulgadas')['barandilla'], 'CHS 48.3x3.25');
    expect(pp('pasamanos de caño de 2 pulgadas')['barandilla'], 'CHS 60.3x3.65');
    // «tubo redondo 48x3» es un tubo, no un redondo macizo de 48
    expect(pp('postes de tubo redondo 48x3')['pilares'], 'CHS 48.3x3');
    expect(pp('pilares de tubo redondo de 60')['pilares'], 'CHS 60.3x*');
    expect(pp('zancas UAP 200')['zancas'], 'UAP 200');
    expect(pp('correas sigma 200')['correas'], 'Sigma 200x*');
    expect(pp('vigas de U plegada 100x50x3')['vigas'], 'U plegada 100x50x3');
    expect(pp('tirantes de fierro redondo 36')['arriostramiento'], 'R36');
    // sin espesor no se elige tubo de cerrajería, aunque esté en el catálogo
    final d = designFromPrompt('Marquesina de 4 x 3 m con pilares de tubo 40x40');
    final cols = d.members.where((m) => m.role == MemberRole.column).map((m) => m.profile).toSet();
    expect(cols.every((p) => p.tw >= 1.5), isTrue, reason: '$cols');
    // con una serie nueva la estructura se calcula igual
    final n = designFromPrompt('Nave de 20 x 12 m, 6 m de alto, pilares UC 254x254x73 y correas sigma');
    expect(n.members.where((m) => m.role == MemberRole.column).map((m) => m.profile.name).toSet(), {'UC 254x254x73'});
    expect(n.members.where((m) => m.role == MemberRole.purlin).every((m) => m.profile.name.startsWith('Sigma ')), isTrue);
  });

  test('si la serie de cálculo se queda corta, la app sigue con los tamaños mayores del prontuario', () {
    final d = designFromPrompt('nave de 60 x 30 m y 10 m de alto');
    final rafters = d.members.where((m) => m.role == MemberRole.rafter).map((m) => m.profile.name).toSet();
    expect(rafters.single, startsWith('IPE 750'));
    expect(d.checks.where((c) => c.element.startsWith('Dintel')).every((c) => c.ok), isTrue);
    // lo que ya cumplía con la serie de siempre no cambia
    final m = designFromPrompt('Marquesina para 2 coches de 5,5 x 5 m y 2,4 m de alto, panel sándwich, galvanizada');
    expect(m.checks.every((c) => c.ok), isTrue);
    // peldaño de tramex con más pletina cuando la escalera es ancha o de uso público
    final e = designFromPrompt('escalera de emergencia exterior de 9 m de altura en U');
    expect(e.checks.where((c) => c.element.startsWith('Peldaño')).every((c) => c.ok), isTrue);
  });

  test('estructuras grandes: dintel de gran canto y placas con más pernos', () {
    // 50 m de luz: tras el IPE 750, las H de gran canto
    final n = designFromPrompt('nave de 200 x 50 x 15');
    expect(n.checks.where((c) => c.element.startsWith('Dintel')).every((c) => c.ok), isTrue,
        reason: n.checks.where((c) => !c.ok).map((c) => '${c.element} ${c.utilization}').join('; '));
    // cartel: «de 8x3 a 6 m» es un panel de 8 x 3 a 6 m de altura, y su placa cumple
    final v = designFromPrompt('valla publicitaria de 8x3 a 6 m');
    expect(v.spec.height, 6);
    expect(v.spec.length, 8);
    expect(v.checks.every((c) => c.ok), isTrue,
        reason: v.checks.where((c) => !c.ok).map((c) => '${c.element} ${c.utilization}').join('; '));
    final pernos = v.bolts.firstWhere((b) => b.description.startsWith('Pernos'));
    expect(pernos.qty, greaterThanOrEqualTo(8));
    // torre alta: la placa crece hasta que el hormigón aguanta la presión
    final t = designFromPrompt('torre de 30 m');
    expect(t.checks.where((c) => c.element.startsWith('Placa')).every((c) => c.ok), isTrue);
    // una placa corriente no cambia
    final m = designFromPrompt('Marquesina para 2 coches de 5,5 x 5 m y 2,4 m de alto, panel sándwich, galvanizada');
    expect(m.bolts.where((b) => b.spec.contains('M27') || b.spec.contains('M30') || b.spec.contains('M36')), isEmpty);
  });

  testWidgets('pestaña Perfiles en pantalla de móvil: sin desbordes', (tester) async {
    tester.view.physicalSize = const Size(360, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: CatalogScreen()));
    await tester.ensureVisible(find.text('Perfiles'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Perfiles'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '80x40');
    await tester.pumpAndSettle();
    expect(find.textContaining('perfiles coinciden'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('el usuario pide cualquier serie por su nombre', () {
    final n = <String>[];
    final parts = partProfiles(normalize('nave con pilares HEA 240, vigas IPN 300, correas C 160x60x20x2.5, '
        'zancas UPE 200, tirantes de redondo 22 y montantes de angular 80x40x6'), n);
    expect(parts['pilares'], 'HEA 240');
    expect(parts['vigas'], 'IPN 300');
    expect(parts['correas'], 'C 160x60x20x2.5');
    expect(parts['zancas'], 'UPE 200');
    expect(parts['arriostramiento'], 'R22');
    final d = designFromPrompt('Nave de 20 x 12 m, 6 m de alto, pilares HEM 300, correas Z');
    final cols = d.members.where((m) => m.role == MemberRole.column).map((m) => m.profile.name).toSet();
    expect(cols, {'HEM 300'});
    final purl = d.members.where((m) => m.role == MemberRole.purlin).map((m) => m.profile.name).toSet();
    expect(purl.every((x) => x.startsWith('Z ')), isTrue, reason: '$purl');
  });

  test('aceros y aleaciones nuevos', () {
    expect(gradeFromText('nave en s460')!.fy, 460);
    expect(gradeFromText('acero s420m')!.fy, 420);
    expect(gradeFromText('tubo s355j2h')!.name, contains('S355J2H'));
    expect(gradeFromText('chapa s350gd')!.name, contains('S350GD'));
    expect(gradeFromText('inox 304l')!.name, contains('1.4307'));
    expect(gradeFromText('inox 316l')!.name, contains('1.4404'));
    expect(gradeFromText('acero duplex')!.name, contains('1.4462'));
    expect(gradeFromText('inox ferritico 430')!.name, contains('1.4016'));
    expect(gradeFromText('aluminio 6063')!.name, contains('6063'));
    expect(gradeFromText('aluminio 6061')!.name, contains('6061'));
    expect(gradeFromText('aluminio 5083 naval')!.name, contains('5083'));
    expect(gradeFromText('aluminio')!.name, contains('6060'));
    expect(gradeFromText('acero s275')!.name, 'S275JR');
  });

  testWidgets('pestaña Perfiles con buscador', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: CatalogScreen()));
    await tester.tap(find.text('Perfiles'));
    await tester.pumpAndSettle();
    expect(find.textContaining('HEA · H de alas anchas'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'upe');
    await tester.pumpAndSettle();
    expect(find.textContaining('UPE · U de alas paralelas'), findsOneWidget);
    expect(find.textContaining('HEA · H de alas anchas'), findsNothing);
    await tester.tap(find.textContaining('UPE · U de alas paralelas'));
    await tester.pumpAndSettle();
    expect(find.textContaining('UPE 200  ·'), findsOneWidget);
  });

  testWidgets('pestaña Perfiles: filtros por grupo y búsqueda por medidas', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: CatalogScreen()));
    await tester.tap(find.text('Perfiles'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Perfiles U'));
    await tester.pumpAndSettle();
    expect(find.textContaining('UAP · U de alas paralelas'), findsOneWidget);
    expect(find.textContaining('HEA · H de alas anchas'), findsNothing);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Todos'));
    await tester.pumpAndSettle();
    // por designación: las coincidencias salen a la vista, sin abrir la serie
    await tester.enterText(find.byType(TextField), 'ub 305x165');
    await tester.pumpAndSettle();
    expect(find.textContaining('3 perfiles coinciden'), findsOneWidget);
    expect(find.textContaining('UB 305x165x40  ·'), findsOneWidget);
    // por regionalismo
    await tester.enterText(find.byType(TextField), 'ipr');
    await tester.pumpAndSettle();
    expect(find.textContaining('W · vigas americanas'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'tramex');
    await tester.pumpAndSettle();
    expect(find.text('Tramex y chapa lagrimada'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'zzzz');
    await tester.pumpAndSettle();
    expect(find.textContaining('No hay ningún perfil'), findsOneWidget);
  });
}
