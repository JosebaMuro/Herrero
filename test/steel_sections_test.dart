import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:herrero/engine/designer.dart';
import 'package:herrero/engine/model.dart';
import 'package:herrero/engine/parser.dart';
import 'package:herrero/engine/profiles.dart';
import 'package:herrero/engine/steel_sections.dart';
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
        expect(p.iy >= p.iz * 0.99 || s.shape == SectionShape.t || s.shape == SectionShape.omega || s.shape == SectionShape.l || s.shape == SectionShape.flat, isTrue, reason: '${p.name} eje fuerte');
      }
    }
    for (final p in allProfiles) {
      expect(names.add(p.name.toUpperCase()), isTrue, reason: 'repetido ${p.name}');
    }
    expect(allProfiles.length, greaterThan(500));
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
}
