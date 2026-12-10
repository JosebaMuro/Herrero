part of 'designer.dart';

// ===========================================================================
// ESTRUCTURA DIBUJADA A MANO (editor gráfico)
//
// El dibujo es un pórtico plano (o un alzado) que se repite cada cierta
// separación. Se calcula con un análisis matricial elástico de primer orden
// del plano (barras rígidas o articuladas, apoyos articulados o empotrados) y
// se dimensiona cada grupo de barras con las comprobaciones de EC3
// (pandeo por flexión, flexión, interacción lineal, flecha). Las correas,
// vigas de atado y cruces entre pórticos se predimensionan aparte.
// ===========================================================================

/// Resultado de un análisis del plano: esfuerzos por barra.
class _BarForces {
  double nComp = 0; // compresión máxima (kN, positiva)
  double nTens = 0; // tracción máxima (kN, positiva)
  double m = 0; // momento máximo en valor absoluto, eje fuerte (kN·m)
  double mz = 0; // momento máximo, eje débil (solo en 3D) (kN·m)
  double v = 0; // cortante máximo (kN)
  void envelope(_BarForces o) {
    nComp = math.max(nComp, o.nComp);
    nTens = math.max(nTens, o.nTens);
    m = math.max(m, o.m);
    mz = math.max(mz, o.mz);
    v = math.max(v, o.v);
  }
}

class _Analysis {
  final List<_BarForces> forces;
  final List<double> disp; // desplazamientos (u, v, θ) por nudo
  final List<(double, double, double)> reactions; // (H, V, M) por nudo
  final List<(double, double, double, double)> endMoments; // (Ma, Mb, p⊥, L) por barra (ELS)
  final bool unstable;
  _Analysis(this.forces, this.disp, this.reactions, this.endMoments, this.unstable);
}

/// Carga de una barra: q vertical por metro de proyección horizontal (kN/m,
/// hacia abajo) y q horizontal por metro de proyección vertical (kN/m).
class _BarLoad {
  double qv = 0;
  double qh = 0;
}

_Analysis _analyze(StructureDrawing dr, List<SteelProfile> prof, List<_BarLoad> loads, List<double> selfF,
    List<(double, double)> nodal, double eKn) {
  final n = dr.nodes.length;
  final ndof = 3 * n;
  final k = List.generate(ndof, (_) => List<double>.filled(ndof, 0));
  final f = List<double>.filled(ndof, 0);
  final fixedEnd = <List<double>>[]; // fuerzas de empotramiento perfecto locales por barra
  final geo = <(double, double, double)>[]; // (c, s, L)
  var refK = 1.0;
  for (var i = 0; i < dr.bars.length; i++) {
    final b = dr.bars[i];
    final pa = dr.nodes[b.a], pb = dr.nodes[b.b];
    final dx = pb.u - pa.u, dy = pb.v - pa.v;
    final l = math.max(1e-3, math.sqrt(dx * dx + dy * dy));
    final c = dx / l, s = dy / l;
    geo.add((c, s, l));
    final p = prof[i];
    final ea = eKn * p.area * 1e-4;
    final ei = b.hinged ? 0.0 : eKn * p.iy * 1e-8;
    refK = math.max(refK, ei / l);
    final kl = List.generate(6, (_) => List<double>.filled(6, 0));
    kl[0][0] = kl[3][3] = ea / l;
    kl[0][3] = kl[3][0] = -ea / l;
    if (ei > 0) {
      final a = 12 * ei / (l * l * l), bb = 6 * ei / (l * l), cc = 4 * ei / l, dd = 2 * ei / l;
      kl[1][1] = kl[4][4] = a;
      kl[1][4] = kl[4][1] = -a;
      kl[1][2] = kl[2][1] = kl[1][5] = kl[5][1] = bb;
      kl[4][2] = kl[2][4] = kl[4][5] = kl[5][4] = -bb;
      kl[2][2] = kl[5][5] = cc;
      kl[2][5] = kl[5][2] = dd;
    }
    // carga repartida (global) -> por metro de barra, componentes locales
    final ld = loads[i];
    final wy = -(ld.qv * dx.abs() / l + selfF[i]); // global y (kN/m de barra)
    final wx = ld.qh * dy.abs() / l; // global x
    final px = wx * c + wy * s; // local axial
    final py = -wx * s + wy * c; // local transversal
    final fe = List<double>.filled(6, 0);
    fe[0] = fe[3] = px * l / 2;
    fe[1] = fe[4] = py * l / 2;
    if (ei > 0) {
      fe[2] = py * l * l / 12;
      fe[5] = -py * l * l / 12;
    }
    fixedEnd.add(fe);
    // T^T k T y T^T fe
    final t = [
      [c, s, 0.0, 0.0, 0.0, 0.0],
      [-s, c, 0.0, 0.0, 0.0, 0.0],
      [0.0, 0.0, 1.0, 0.0, 0.0, 0.0],
      [0.0, 0.0, 0.0, c, s, 0.0],
      [0.0, 0.0, 0.0, -s, c, 0.0],
      [0.0, 0.0, 0.0, 0.0, 0.0, 1.0],
    ];
    final dofs = [3 * b.a, 3 * b.a + 1, 3 * b.a + 2, 3 * b.b, 3 * b.b + 1, 3 * b.b + 2];
    for (var r = 0; r < 6; r++) {
      var fg = 0.0;
      for (var q = 0; q < 6; q++) {
        fg += t[q][r] * fe[q];
        var sum = 0.0;
        for (var m = 0; m < 6; m++) {
          if (t[m][r] == 0) continue;
          for (var o = 0; o < 6; o++) {
            if (t[o][q] == 0) continue;
            sum += t[m][r] * kl[m][o] * t[o][q];
          }
        }
        k[dofs[r]][dofs[q]] += sum;
      }
      f[dofs[r]] += fg;
    }
  }
  for (var i = 0; i < n; i++) {
    f[3 * i] += nodal[i].$1;
    f[3 * i + 1] += nodal[i].$2;
    // pequeño muelle a giro: nudos unidos solo con barras articuladas
    k[3 * i + 2][3 * i + 2] += refK * 1e-7;
  }
  // apoyos
  final fixed = List<bool>.filled(ndof, false);
  for (var i = 0; i < n; i++) {
    final sp = dr.nodes[i].support;
    if (sp != DrawSupport.none) {
      fixed[3 * i] = fixed[3 * i + 1] = true;
      if (sp == DrawSupport.fixed) fixed[3 * i + 2] = true;
    }
  }
  final free = [for (var i = 0; i < ndof; i++) if (!fixed[i]) i];
  final m = free.length;
  final a = List.generate(m, (r) => List<double>.generate(m + 1, (q) => q < m ? k[free[r]][free[q]] : f[free[r]]));
  var unstable = false;
  var diagMax = 0.0;
  for (var i = 0; i < m; i++) {
    diagMax = math.max(diagMax, a[i][i].abs());
  }
  for (var col = 0; col < m; col++) {
    var piv = col;
    for (var r = col + 1; r < m; r++) {
      if (a[r][col].abs() > a[piv][col].abs()) piv = r;
    }
    if (a[piv][col].abs() < diagMax * 1e-10) {
      unstable = true;
      a[piv][col] = diagMax; // evita la división por cero (resultado sin sentido físico)
    }
    if (piv != col) {
      final tmp = a[piv];
      a[piv] = a[col];
      a[col] = tmp;
    }
    final pv = a[col][col];
    for (var r = col + 1; r < m; r++) {
      final fct = a[r][col] / pv;
      if (fct == 0) continue;
      for (var q = col; q <= m; q++) {
        a[r][q] -= fct * a[col][q];
      }
    }
  }
  final x = List<double>.filled(m, 0);
  for (var r = m - 1; r >= 0; r--) {
    var s = a[r][m];
    for (var q = r + 1; q < m; q++) {
      s -= a[r][q] * x[q];
    }
    x[r] = s / a[r][r];
  }
  final d = List<double>.filled(ndof, 0);
  for (var i = 0; i < m; i++) {
    d[free[i]] = x[i];
  }
  // esfuerzos en barras
  final forces = <_BarForces>[];
  final react = List.generate(n, (_) => [0.0, 0.0, 0.0]);
  final ends = <(double, double, double, double)>[];
  for (var i = 0; i < dr.bars.length; i++) {
    final b = dr.bars[i];
    final (c, s, l) = geo[i];
    final p = prof[i];
    final ea = eKn * p.area * 1e-4;
    final ei = b.hinged ? 0.0 : eKn * p.iy * 1e-8;
    final dg = [d[3 * b.a], d[3 * b.a + 1], d[3 * b.a + 2], d[3 * b.b], d[3 * b.b + 1], d[3 * b.b + 2]];
    final dl = [
      c * dg[0] + s * dg[1], -s * dg[0] + c * dg[1], dg[2],
      c * dg[3] + s * dg[4], -s * dg[3] + c * dg[4], dg[5],
    ];
    final fe = fixedEnd[i];
    final fl = List<double>.filled(6, 0);
    fl[0] = ea / l * (dl[0] - dl[3]);
    fl[3] = -fl[0];
    if (ei > 0) {
      final a12 = 12 * ei / (l * l * l), a6 = 6 * ei / (l * l), a4 = 4 * ei / l, a2 = 2 * ei / l;
      fl[1] = a12 * (dl[1] - dl[4]) + a6 * (dl[2] + dl[5]);
      fl[4] = -fl[1];
      fl[2] = a6 * (dl[1] - dl[4]) + a4 * dl[2] + a2 * dl[5];
      fl[5] = a6 * (dl[1] - dl[4]) + a2 * dl[2] + a4 * dl[5];
    }
    for (var q = 0; q < 6; q++) {
      fl[q] -= fe[q]; // fuerzas que el nudo ejerce sobre la barra
    }
    // reacciones: suma de las fuerzas de barra en los nudos apoyados
    final fg = [
      c * fl[0] - s * fl[1], s * fl[0] + c * fl[1], fl[2],
      c * fl[3] - s * fl[4], s * fl[3] + c * fl[4], fl[5],
    ];
    for (var q = 0; q < 3; q++) {
      react[b.a][q] += fg[q];
      react[b.b][q] += fg[3 + q];
    }
    // esfuerzos internos a lo largo de la barra
    final px = 2 * fe[0] / l, py = 2 * fe[1] / l;
    final bf = _BarForces();
    var mMax = 0.0, vMax = 0.0;
    for (var j = 0; j <= 10; j++) {
      final xx = l * j / 10;
      final nx = -fl[0] - px * xx; // tracción positiva
      if (nx < 0) bf.nComp = math.max(bf.nComp, -nx);
      if (nx > 0) bf.nTens = math.max(bf.nTens, nx);
      final mx = -fl[2] + fl[1] * xx + py * xx * xx / 2;
      mMax = math.max(mMax, mx.abs());
      vMax = math.max(vMax, (fl[1] + py * xx).abs());
    }
    bf.m = ei > 0 ? mMax : 0;
    bf.v = vMax;
    forces.add(bf);
    ends.add((fl[2], fl[5], py, l));
  }
  final reactions = <(double, double, double)>[];
  for (var i = 0; i < n; i++) {
    final sp = dr.nodes[i].support;
    reactions.add(sp == DrawSupport.none
        ? (0.0, 0.0, 0.0)
        : (react[i][0] - nodal[i].$1, react[i][1] - nodal[i].$2, sp == DrawSupport.fixed ? react[i][2] : 0.0));
  }
  return _Analysis(forces, d, reactions, ends, unstable);
}

/// Candidatos según la función de la barra.
List<SteelProfile> _drawCands(MemberRole r) => switch (r) {
      MemberRole.column || MemberRole.gablePost => [...shsTable, ...rhsTable, ...hebTable],
      MemberRole.beam || MemberRole.rafter || MemberRole.joist || MemberRole.haunch =>
        [...ipeTable, ...rhsTable, ...shsTable, ...hebTable],
      MemberRole.chordTop || MemberRole.chordBottom || MemberRole.stringer => [...shsTable, ...rhsTable, ...upnTable],
      MemberRole.diagonal || MemberRole.strut || MemberRole.brace || MemberRole.tie => [...shsTable, ...angleTable],
      MemberRole.baluster => [...roundTable, ...shsTable],
      MemberRole.post || MemberRole.handrail || MemberRole.rail || MemberRole.frame || MemberRole.bracket =>
        [...shsTable, ...rhsTable, ...chsTable],
      _ => [...shsTable, ...rhsTable, ...ipeTable],
    };

/// Comprobaciones de una barra con unos esfuerzos dados.
List<Check> _drawChecks(String what, SteelProfile p, _BarForces f, double lk, double fy,
    {double defl = 0, double deflLimit = 300, double l = 0}) {
  final out = <Check>[];
  final rMin = math.min(p.ry, p.rz);
  final slender = lk * 100 / math.max(rMin, 1e-6);
  final weak = f.mz > 0.01;
  final mzTerm = weak ? f.mz / _mRdWeak(p, fy) : 0.0;
  final mzTxt = weak ? ', Mz,Ed = ${_f(f.mz, 2)} kN·m' : '';
  if (f.nComp > 0.05) {
    final lb = _lambdaBar(lk * 1000, rMin, fy);
    final nb = _chi(lb, _alphaWeak(p)) * p.area * fy / gammaM1 / 10;
    final mc = _mRd(p, fy);
    final u = f.nComp / nb + (f.m > 0.01 ? f.m / mc : 0) + mzTerm;
    out.add(Check('$what ${p.name}',
        weak ? 'Flexocompresión esviada N/Nb,Rd + My/Mc,y + Mz/Mc,z ≤ 1' : (f.m > 0.01 ? 'Flexocompresión N/Nb,Rd + M/Mc,Rd ≤ 1' : 'Pandeo N/Nb,Rd ≤ 1'), u,
        'NEd = ${_f(f.nComp)} kN${f.m > 0.01 ? ', MEd = ${_f(f.m, 2)} kN·m' : ''}$mzTxt, Lk = ${_f(lk, 2)} m, λrel = ${_f(lb, 2)}, Nb,Rd = ${_f(nb)} kN'));
    out.add(Check('$what ${p.name}', 'Esbeltez λ ≤ 200 (barra comprimida)', slender / 200, 'λ = ${_f(slender, 0)}'));
  } else {
    final u = f.nTens / (_nPl(p, fy) * 0.85) + (f.m > 0.01 ? f.m / _mRd(p, fy) : 0) + mzTerm;
    if (f.nTens > 0.05 || f.m > 0.01 || weak) {
      out.add(Check('$what ${p.name}', weak ? 'Flexión esviada N/Nt + My/Mc,y + Mz/Mc,z ≤ 1' : (f.m > 0.01 ? (f.nTens > 0.05 ? 'Flexotracción N/Nt,Rd + M/Mc,Rd ≤ 1' : 'Flexión M/Mc,Rd ≤ 1') : 'Tracción (sección neta ≈ 85 %)'), u,
          '${f.nTens > 0.05 ? 'NEd = ${_f(f.nTens)} kN' : ''}${f.nTens > 0.05 && f.m > 0.01 ? ', ' : ''}${f.m > 0.01 ? 'MEd = ${_f(f.m, 2)} kN·m' : ''}$mzTxt'));
    }
    out.add(Check('$what ${p.name}', 'Esbeltez λ ≤ 300 (barra traccionada o secundaria)', slender / 300, 'λ = ${_f(slender, 0)}'));
  }
  if (f.v > 0.05) {
    final av = p.isHollow ? p.area * p.h / (p.h + p.b) : (p.family == ProfileFamily.ipe || p.family == ProfileFamily.heb || p.family == ProfileFamily.upn ? p.h * p.tw / 100 : p.area * 0.5);
    final vRd = av * fy / math.sqrt(3) / gammaM0 / 10;
    out.add(Check('$what ${p.name}', 'Cortante V/Vpl,Rd', f.v / vRd, 'VEd = ${_f(f.v)} kN'));
  }
  if (defl > 0 && l > 0) {
    out.add(Check('$what ${p.name}', 'Flecha ELS ≤ L/${deflLimit.toStringAsFixed(0)}', defl / (l * 1000 / deflLimit), 'δ = ${_f(defl)} mm'));
  }
  return out;
}

Design _designDrawing(StructureSpec s, String prompt) {
  final dr = s.drawing!;
  if (dr.is3d) return _designDrawing3d(s, prompt);
  final g = s.grade, fy = g.fy;
  final eKn = _youngE * 1000;
  final checks = <Check>[];
  final warnings = <String>[...s.notes];
  final nodes = dr.nodes, bars = dr.bars;
  final nb = bars.length;
  final u0 = dr.uMin, u1 = dr.uMax, vTop = dr.vMax;
  final frames = math.max(1, dr.frames);
  final sp = frames > 1 ? dr.spacing : 1.0;
  // ancho que carga cada pórtico (pórtico interior)
  final trib = frames >= 3 ? sp : (frames == 2 ? sp / 2 : 1.0);
  // faldones: dintel o cordón superior; en marquesinas/naves sin dintel dibujado,
  // las vigas hacen de faldón
  final explicitRoof = bars.any((b) => b.role == MemberRole.rafter || b.role == MemberRole.chordTop);
  bool isRoofBar(DrawBar b) =>
      b.role == MemberRole.rafter ||
      b.role == MemberRole.chordTop ||
      (!explicitRoof && s.type.hasRoof && b.role == MemberRole.beam);
  final hasRoof = bars.any(isRoofBar);
  final hasFloor = bars.any((b) => b.role == MemberRole.joist) ||
      (s.type == StructureType.entreplanta || s.type == StructureType.pasarela) && bars.any((b) => b.role == MemberRole.beam);
  final noRoof = s.roofing.contains('sin cubierta');
  final gRoof = hasRoof && !noRoof ? _roofingWeight(s.roofing) + 0.10 : 0.0; // + correas
  final qRoof = hasRoof ? math.max(s.snow, 0.4) : 0.0; // nieve o mantenimiento (G1)
  final gFloor = hasFloor ? 0.6 : 0.0; // forjado de chapa / tramex + vigas secundarias
  final qFloor = hasFloor ? (s.liveLoad > 0 ? s.liveLoad : 3.0) : 0.0;
  final railLine = s.type == StructureType.barandilla ? (s.liveLoad > 0 ? s.liveLoad : 0.8) : 0.0;
  final hMax = math.max(1.0, vTop);
  final qw = s.wind * _ce(hMax); // kN/m² (presión exterior total ≈ 0,8 + 0,5 → 1,3·qe)

  // cargas características por barra
  List<_BarLoad> loadsFor(double kG, double kQ, double kW, {bool leeward = false}) {
    final out = <_BarLoad>[];
    for (final b in bars) {
      final ld = _BarLoad();
      final isRoof = isRoofBar(b);
      final isFloor = !isRoof && (b.role == MemberRole.joist || (hasFloor && b.role == MemberRole.beam));
      if (isRoof) ld.qv = (kG * gRoof + kQ * qRoof) * trib;
      if (isFloor) ld.qv = (kG * gFloor + kQ * qFloor) * trib;
      // viento lateral sobre los pilares de los extremos (barlovento + sotavento)
      if (kW > 0 && b.role == MemberRole.column) {
        final pa = nodes[b.a], pb = nodes[b.b];
        final mid = (pa.u + pb.u) / 2;
        if ((mid - u0).abs() < 0.05) ld.qh = kW * 0.8 * qw * trib;
        if ((mid - u1).abs() < 0.05) ld.qh = kW * 0.5 * qw * trib;
      }
      out.add(ld);
    }
    return out;
  }

  // carga puntual (polipasto, depósito…) en el centro de la barra cargada más larga
  final nodal0 = List<(double, double)>.filled(nodes.length, (0.0, 0.0));

  List<(double, double)> nodalFor(double kQ) {
    final out = [...nodal0];
    if (railLine > 0 && kQ > 0) {
      for (final b in bars.where((b) => b.role == MemberRole.handrail)) {
        final l = dr.barLength(b);
        for (final n in [b.a, b.b]) {
          out[n] = (out[n].$1 + kQ * railLine * l / 2, out[n].$2);
        }
      }
    }
    if (s.pointLoad > 0 && kQ > 0) {
      final loaded = [for (final b in bars) if (loadedRoles.contains(b.role)) b];
      if (loaded.isNotEmpty) {
        final b = loaded.reduce((x, y) => dr.barLength(x) >= dr.barLength(y) ? x : y);
        for (final n in [b.a, b.b]) {
          out[n] = (out[n].$1, out[n].$2 - kQ * s.pointLoad / 2);
        }
      }
    }
    return out;
  }

  // perfiles: fijados a mano o elegidos por la app (por grupos de función)
  final fixedP = [for (final b in bars) dr.fixedProfile(b)];
  for (var i = 0; i < nb; i++) {
    if (bars[i].profile.isNotEmpty && fixedP[i] == null) {
      warnings.add('Perfil «${bars[i].profile}» desconocido en la barra ${i + 1}: lo elige la app.');
    }
  }
  final cands = <MemberRole, List<SteelProfile>>{};
  for (final b in bars) {
    cands.putIfAbsent(b.role, () => [..._drawCands(b.role)]..sort((a, c) => a.kgm.compareTo(c.kgm)));
  }
  final prof = [for (var i = 0; i < nb; i++) fixedP[i] ?? cands[bars[i].role]!.first];

  // longitud de pandeo: en ménsula (extremo libre) 2·L
  final degree = List<int>.filled(nodes.length, 0);
  for (final b in bars) {
    degree[b.a]++;
    degree[b.b]++;
  }
  double lkOf(int i) {
    final b = bars[i];
    final l = dr.barLength(b);
    final freeEnd = (degree[b.a] == 1 && nodes[b.a].support == DrawSupport.none) ||
        (degree[b.b] == 1 && nodes[b.b].support == DrawSupport.none);
    return freeEnd ? 2 * l : l;
  }

  final combos = [
    (1.35, 1.5, 0.9), // nieve / uso principal + viento
    (1.35, 0.75, 1.5), // viento principal + nieve
    (0.8, 0.0, 1.5), // succión / vuelco con poco peso
  ];
  late List<_BarForces> env;
  late _Analysis els;
  late _Analysis uls;
  var unstable = false;

  List<double> selfOf(double kG) => [for (var i = 0; i < nb; i++) kG * _self(prof[i])];

  void runAll() {
    env = [for (var i = 0; i < nb; i++) _BarForces()];
    unstable = false;
    for (final (kG, kQ, kW) in combos) {
      final an = _analyze(dr, prof, loadsFor(kG, kQ, kW), selfOf(kG), nodalFor(kQ), eKn);
      unstable |= an.unstable;
      for (var i = 0; i < nb; i++) {
        env[i].envelope(an.forces[i]);
      }
      if (kQ == 1.5) uls = an;
    }
    els = _analyze(dr, prof, loadsFor(1, 1, 0), selfOf(1), nodalFor(1), eKn);
  }

  // flecha de una barra cargada (mm): biapoyada con momentos en extremos + desplome relativo
  double deflOf(int i) {
    final b = bars[i];
    final (ma, mb, py, l) = els.endMoments[i];
    final p = prof[i];
    final ei = eKn * p.iy * 1e-8;
    if (ei <= 0 || b.hinged) return 0;
    final local = (5 * py.abs() * math.pow(l, 4) / (384 * ei) - (ma.abs() + mb.abs()) * l * l / (16 * ei)).abs();
    final c = dr.nodes[b.b].u - dr.nodes[b.a].u, s0 = dr.nodes[b.b].v - dr.nodes[b.a].v;
    final ll = math.max(1e-6, math.sqrt(c * c + s0 * s0));
    final ta = -s0 / ll * els.disp[3 * b.a] + c / ll * els.disp[3 * b.a + 1];
    final tb = -s0 / ll * els.disp[3 * b.b] + c / ll * els.disp[3 * b.b + 1];
    final cantilever = degree[b.a] == 1 || degree[b.b] == 1;
    return (cantilever ? (ta - tb).abs() : local) * 1000;
  }

  double deflLimitOf(int i) {
    final b = bars[i];
    final cantilever = degree[b.a] == 1 || degree[b.b] == 1;
    final base = b.role == MemberRole.rafter ? 250.0 : (b.role == MemberRole.handrail ? 100.0 : 300.0);
    return cantilever ? base / 2 : base;
  }

  bool loadedBar(int i) => loadedRoles.contains(bars[i].role) || bars[i].role == MemberRole.handrail;

  List<Check> checksOf(int i, SteelProfile p) {
    final b = bars[i];
    final l = dr.barLength(b);
    final what = '${b.role.label} ${i + 1}';
    return _drawChecks(what, p, env[i], lkOf(i), fy,
        defl: loadedBar(i) ? deflOf(i) * prof[i].iy / math.max(p.iy, 1e-6) : 0, deflLimit: deflLimitOf(i), l: l);
  }

  runAll();
  for (var it = 0; it < 14; it++) {
    var changed = false;
    // lo que necesita cada barra con los esfuerzos actuales
    final need = <MemberRole, SteelProfile>{};
    for (var i = 0; i < nb; i++) {
      if (fixedP[i] != null) continue;
      final role = bars[i].role;
      SteelProfile pick = cands[role]!.last;
      for (final p in cands[role]!) {
        if (checksOf(i, p).every((c) => c.utilization <= _limit)) {
          pick = p;
          break;
        }
      }
      final cur = need[role];
      if (cur == null || pick.kgm > cur.kgm) need[role] = pick;
    }
    for (var i = 0; i < nb; i++) {
      if (fixedP[i] != null) continue;
      final p = need[bars[i].role]!;
      if (p.name != prof[i].name) {
        prof[i] = p;
        changed = true;
      }
    }
    if (!changed) break;
    runAll();
  }

  // comprobaciones: la barra pésima de cada grupo (función + perfil)
  final groups = <String, int>{};
  for (var i = 0; i < nb; i++) {
    final key = '${bars[i].role.index}|${prof[i].name}';
    final cur = groups[key];
    if (cur == null) {
      groups[key] = i;
    } else {
      double worst(int j) => checksOf(j, prof[j]).fold(0.0, (m, c) => math.max(m, c.utilization));
      if (worst(i) > worst(cur)) groups[key] = i;
    }
  }
  for (final i in groups.values) {
    final cs = checksOf(i, prof[i]);
    checks.addAll(cs);
    if (fixedP[i] != null && cs.any((c) => c.utilization > 1)) {
      warnings.add('${bars[i].role.label} ${i + 1}: el perfil ${prof[i].name} fijado a mano no cumple. Auméntalo o déjalo en automático.');
    }
  }
  if (unstable) {
    warnings.add('El dibujo es un mecanismo (se mueve sin deformar las barras): añade apoyos, empotra los pies o pon diagonales. '
        'Los esfuerzos calculados no son fiables.');
  }

  // geometría 3D
  final members = <Member>[];
  final footings = <Vec3>[];
  final surfaces = <Surface>[];
  Vec3 at(int node, int frame) {
    final p = nodes[node];
    return frames > 1 ? Vec3(frame * sp, p.u - u0, p.v) : Vec3(p.u - u0, 0, p.v);
  }

  final webOut = frames > 1 ? const Vec3(0, 1, 0) : const Vec3(1, 0, 0);
  for (var k = 0; k < frames; k++) {
    for (var i = 0; i < nb; i++) {
      final b = bars[i];
      final pa = at(b.a, k), pb = at(b.b, k);
      final dir = (pb - pa).normalized;
      // alma en el plano del pórtico, perpendicular a la barra
      final vertical = dir.z.abs() > 0.95;
      final web = vertical ? webOut : (dir.cross(frames > 1 ? const Vec3(1, 0, 0) : const Vec3(0, 1, 0))).normalized;
      members.add(Member(role: b.role, profile: prof[i], a: pa, b: pb, webDir: web.z < 0 ? web * -1 : web));
    }
  }
  final supports = [for (var i = 0; i < nodes.length; i++) if (nodes[i].support != DrawSupport.none) i];
  for (var k = 0; k < frames; k++) {
    for (final n in supports) {
      footings.add(at(n, k));
    }
  }

  // entre pórticos: correas, vigas de atado y cruces de arriostramiento
  SteelProfile? purlin, tieP, crossP;
  var purlinLines = 0, tieLines = 0, crossCount = 0;
  if (frames > 1 && dr.link) {
    final roofNodes = <int>{}, tieNodes = <int>{};
    final roofTrib = <int, double>{};
    for (var i = 0; i < nodes.length; i++) {
      if (nodes[i].support != DrawSupport.none || degree[i] == 0) continue;
      final at0 = dr.barsAt(i);
      final roofBars = at0.where(isRoofBar).toList();
      if (roofBars.isNotEmpty) {
        roofNodes.add(i);
        roofTrib[i] = roofBars.fold(0.0, (t, b) => t + (nodes[b.b].u - nodes[b.a].u).abs() / 2);
      } else if (at0.any((b) => b.role == MemberRole.column || b.role == MemberRole.beam || b.role == MemberRole.joist)) {
        tieNodes.add(i);
      }
    }
    // correas intermedias sobre faldones largos (cada ~1,5 m)
    final extraPurlins = <(double, double)>[]; // (u, v)
    var maxTrib = roofTrib.values.fold(0.0, math.max);
    for (final b in bars.where(isRoofBar)) {
      final l = dr.barLength(b);
      final nInt = math.max(0, (l / 1.5).ceil() - 1);
      if (nInt == 0) continue;
      maxTrib = math.max(maxTrib, (nodes[b.b].u - nodes[b.a].u).abs() / (nInt + 1));
      for (var j = 1; j <= nInt; j++) {
        final t = j / (nInt + 1);
        final u = nodes[b.a].u + (nodes[b.b].u - nodes[b.a].u) * t;
        final v = nodes[b.a].v + (nodes[b.b].v - nodes[b.a].v) * t;
        extraPurlins.add((u - u0, v));
      }
    }
    if (roofNodes.isNotEmpty && gRoof + qRoof > 0) {
      final tw = math.max(0.5, maxTrib);
      purlin = _beamFor([...rhsTable, ...ipeTable, ...shsTable], 'Correa', (1.35 * gRoof + 1.5 * qRoof) * tw, (gRoof + qRoof) * tw, sp, fy, checks,
          defl: 250);
      final lift = purlin.h / 2000;
      for (var k = 0; k + 1 < frames; k++) {
        for (final n in roofNodes) {
          final a = at(n, k), b = at(n, k + 1);
          members.add(Member(role: MemberRole.purlin, profile: purlin, a: Vec3(a.x, a.y, a.z + lift), b: Vec3(b.x, b.y, b.z + lift)));
        }
        for (final (y, z) in extraPurlins) {
          members.add(Member(role: MemberRole.purlin, profile: purlin, a: Vec3(k * sp, y, z + lift), b: Vec3((k + 1) * sp, y, z + lift)));
        }
      }
      purlinLines = roofNodes.length + extraPurlins.length;
    }
    if (tieNodes.isNotEmpty) {
      tieP = _columnFor(shsTable.where((p) => p.b >= 60).toList(), 'Viga de atado', 1.5 * qw * hMax * (u1 - u0) / 4 + 2, 0, sp, fy, checks);
      for (var k = 0; k + 1 < frames; k++) {
        for (final n in tieNodes) {
          members.add(Member(role: MemberRole.tie, profile: tieP, a: at(n, k), b: at(n, k + 1)));
        }
      }
      tieLines = tieNodes.length;
    }
    if (dr.bracing && frames >= 3) {
      final diag = math.sqrt(sp * sp + math.pow(math.max(1.0, hMax), 2));
      final nEd = 1.5 * qw * hMax * (u1 - u0) / 4 * diag / sp;
      crossP = _tieFor('Cruz de San Andrés', nEd, fy, checks, cands: roundTable);
      final bays = {0, frames - 2};
      for (final k in bays) {
        for (final b in bars.where((b) => isRoofBar(b) || b.role == MemberRole.column)) {
          if (b.role == MemberRole.column && !((nodes[b.a].u - u0).abs() < 0.05 || (nodes[b.a].u - u1).abs() < 0.05)) continue;
          final a0 = at(b.a, k), b0 = at(b.b, k), a1 = at(b.a, k + 1), b1 = at(b.b, k + 1);
          members.add(Member(role: MemberRole.brace, profile: crossP, a: a0, b: b1));
          members.add(Member(role: MemberRole.brace, profile: crossP, a: b0, b: a1));
          crossCount += 2;
        }
      }
    }
  }

  // superficies: cubierta sobre los faldones y suelo sobre las vigas de forjado
  if (frames > 1) {
    final x1 = (frames - 1) * sp;
    for (final b in bars) {
      final pa = nodes[b.a], pb = nodes[b.b];
      final isRoof = isRoofBar(b);
      final isFloor = !isRoof && (b.role == MemberRole.joist || (hasFloor && b.role == MemberRole.beam && (pa.v - pb.v).abs() < 0.05));
      if (!(isRoof && !noRoof) && !isFloor) continue;
      final lift = isRoof ? (purlin?.h ?? 100) / 1000 + 0.02 : 0.05;
      final ya = pa.u - u0, yb = pb.u - u0;
      surfaces.add(Surface(Vec3(-0.1, ya, pa.v + lift), Vec3(x1 + 0.1, ya, pa.v + lift), Vec3(x1 + 0.1, yb, pb.v + lift),
          Vec3(-0.1, yb, pb.v + lift), isRoof ? SurfaceKind.roof : (s.type == StructureType.pasarela ? SurfaceKind.grating : SurfaceKind.floor)));
    }
  }

  // placas base, anclajes y zapatas
  var worstN = 0.0, worstM = 0.0, worstV = 0.0;
  SteelProfile baseProf = prof.isEmpty ? shsTable.first : prof.first;
  for (final n in supports) {
    final (h, v, m) = uls.reactions[n];
    if (v.abs() + m.abs() * 3 >= worstN.abs() + worstM.abs() * 3) {
      worstN = v;
      worstM = m;
      worstV = h;
      final at0 = [for (var i = 0; i < nb; i++) if (bars[i].a == n || bars[i].b == n) prof[i]];
      if (at0.isNotEmpty) baseProf = at0.reduce((x, y) => x.kgm >= y.kgm ? x : y);
    }
  }
  final plates = <PlatePiece>[];
  final bolts = <BoltItem>[];
  final welds = <WeldSpec>[];
  final nSup = supports.length * frames;
  double fSize = 0;
  if (supports.isNotEmpty) {
    final pa = _basePlate(baseProf, worstN.abs(), worstM.abs(), fy, checks, 'PA1',
        minW: s.type == StructureType.barandilla || s.type == StructureType.valla ? 100 : 150);
    plates.add(PlatePiece(mark: 'PA1', description: 'Placa base de apoyo', w: pa.w, h: pa.w, t: pa.t, qty: nSup,
        notes: '${pa.bolts} anclajes ${pa.anchor}'));
    bolts.add(BoltItem('Anclajes de placas base', '${pa.anchor} 8.8 (químico o embebido) con tuerca y arandela', pa.bolts * nSup, 'PA1'));
    welds.add(WeldSpec(joint: 'Pie de barra – placa base', type: 'En ángulo perimetral', throat: weldThroat(baseProf.tMin, pa.t, g),
        lengthPerJoint: baseProf.isHollow ? 2 * (baseProf.h + baseProf.b) : 2 * (2 * baseProf.b + baseProf.h), count: nSup));
    if (s.type != StructureType.barandilla && s.type != StructureType.valla && s.type != StructureType.cancela) {
      // zapata aislada orientativa (150 kN/m² admisibles, vuelco con 1,5)
      final nk = worstN.abs() / 1.4;
      final mk = worstM.abs() / 1.4;
      final area = nk / 150;
      fSize = math.max(0.6, _roundUp(math.max(math.sqrt(area) * 1.2, math.pow(mk / 8 + 0.01, 1 / 3).toDouble()), 0.1));
    }
  }
  // uniones soldadas de los nudos del dibujo (una por barra que llega a la principal)
  final jointByProfile = <String, (SteelProfile, SteelProfile, int)>{};
  for (var n = 0; n < nodes.length; n++) {
    final at0 = [for (var i = 0; i < nb; i++) if (bars[i].a == n || bars[i].b == n) prof[i]];
    if (at0.length < 2) continue;
    at0.sort((a, b) => b.kgm.compareTo(a.kgm));
    final main = at0.first;
    for (final p in at0.skip(1)) {
      final key = '${p.name}|${main.name}';
      final cur = jointByProfile[key];
      jointByProfile[key] = (p, main, (cur?.$3 ?? 0) + 1);
    }
  }
  for (final e in jointByProfile.values) {
    final (p, main, c) = e;
    welds.add(WeldSpec(
      joint: 'Nudo ${p.name} a ${main.name}',
      type: p.isHollow ? 'En ángulo perimetral' : 'En ángulo (alas y alma)',
      throat: weldThroat(p.tMin, main.tMin, g),
      lengthPerJoint: p.isHollow ? 2 * (p.h + p.b) * 1.1 : 2 * (2 * p.b + p.h),
      count: c * frames,
    ));
  }
  if (purlin != null) {
    plates.add(PlatePiece(mark: 'EJ', description: 'Ejión de apoyo de correa', w: 80, h: math.max(80, _roundUp(purlin.h, 10)), t: 8, qty: purlinLines * frames));
    bolts.add(BoltItem('Correas – ejiones', 'M12 x 35 8.8', 2 * purlinLines * (frames - 1) * 2, 'EJ'));
    welds.add(WeldSpec(joint: 'Ejiones – faldón', type: 'En ángulo', throat: 4, lengthPerJoint: 2 * 80, count: purlinLines * frames));
  }
  if (tieP != null) {
    welds.add(WeldSpec(joint: 'Vigas de atado – pórticos', type: 'En ángulo perimetral', throat: weldThroat(tieP.tMin, baseProf.tMin, g),
        lengthPerJoint: 4 * tieP.b, count: 2 * tieLines * (frames - 1)));
  }
  if (crossP != null && crossCount > 0) {
    plates.add(PlatePiece(mark: 'CR', description: 'Orejeta de cruz de arriostramiento', w: 80, h: 120, t: 8, qty: 2 * crossCount));
    bolts.add(BoltItem('Tensores de cruces', 'Tensor de horquilla ${crossP.name.replaceAll('Ø', 'M')}', crossCount, 'Cruces'));
  }

  // cotas de la ficha
  final colTops = [for (final b in bars) if (b.role == MemberRole.column) math.max(nodes[b.a].v, nodes[b.b].v)];
  final eave = colTops.isEmpty ? vTop : colTops.reduce(math.min);
  if (frames > 1) {
    s.length = (frames - 1) * sp;
    s.width = u1 - u0;
    s.bay = sp;
  } else {
    s.length = u1 - u0;
  }
  s.height = eave;
  final rafters = bars.where((b) => b.role == MemberRole.rafter).toList();
  if (rafters.isNotEmpty) {
    final slopes = [
      for (final b in rafters)
        (nodes[b.b].v - nodes[b.a].v).abs() / math.max(0.01, (nodes[b.b].u - nodes[b.a].u).abs()) * 100,
    ];
    s.slopePct = slopes.reduce(math.max);
  }
  final supportsY = {for (final n in supports) nodes[n].u - u0}.toList()..sort();
  final frameX = frames > 1 ? [for (var k = 0; k < frames; k++) k * sp] : [0.0, u1 - u0];
  final gridY = frames > 1 ? (supportsY.length >= 2 ? supportsY : [0.0, u1 - u0]) : const [0.0, 0.3];

  final hyp = [
    ..._commonHypotheses(s),
    'Estructura dibujada en el editor gráfico: $nb barras y ${nodes.length} nudos en el plano'
        '${frames > 1 ? ', repetido en $frames pórticos cada ${_f(sp, 2)} m (${_f(s.length, 2)} m en total)' : ''}.',
    'Análisis elástico de primer orden del plano (método matricial): nudos rígidos salvo barras articuladas; '
        'apoyos ${supports.map((n) => nodes[n].support == DrawSupport.fixed ? 'empotrados' : 'articulados').toSet().join(' y ')}.',
    if (frames > 1) 'Ancho de carga por pórtico interior ${_f(trib, 2)} m.' else 'Plano único: cargas repartidas por metro de ancho (1 m).',
    if (hasRoof) 'Cubierta ${s.roofing}: G = ${_f(gRoof, 2)} kN/m² (con correas), nieve / mantenimiento ${_f(qRoof, 2)} kN/m².',
    if (hasFloor) 'Suelo: G = ${_f(gFloor, 2)} kN/m², sobrecarga de uso ${_f(qFloor, 2)} kN/m².',
    if (railLine > 0) 'Empuje horizontal en el pasamanos ${_f(railLine, 2)} kN/m (CTE DB-SE-AE 3.2).',
    if (s.pointLoad > 0) 'Carga puntual de ${_f(s.pointLoad, 1)} kN en el centro de la barra cargada más larga.',
    'Viento qb = ${_f(s.wind, 2)} kN/m² (ce = ${_f(_ce(hMax), 1)}) sobre los pilares extremos: presión 0,8 y succión 0,5.',
    'Combinaciones ELU: 1,35G + 1,5Q + 0,9W; 1,35G + 0,75Q + 1,5W; 0,8G + 1,5W. ELS: G + Q.',
    'Pandeo con Lk = L entre nudos (2L en ménsulas) y radio de giro mínimo; perfiles unificados por función de barra.',
    if (purlin != null) 'Correas ${purlin.name} biapoyadas entre pórticos ($purlinLines líneas).',
    if (crossP != null) 'Arriostramiento con cruces de San Andrés ${crossP.name} en los vanos extremos (cubierta y fachadas).',
    if (fSize > 0) 'Zapatas orientativas ${_f(fSize, 1)} x ${_f(fSize, 1)} m (150 kN/m² admisibles; sin estudio geotécnico).',
  ];
  final assembly = [
    'Replanteo de apoyos y colocación de pernos con plantilla.',
    'Armado en taller de ${frames > 1 ? 'cada pórtico' : 'la estructura'} sobre mesa, con las barras punteadas y comprobación de diagonales.',
    'Soldadura de los nudos según el cuadro de soldaduras y acabado (${s.finish}).',
    if (frames > 1) 'Izado de los pórticos, aplomado y arriostramiento provisional.',
    if (frames > 1 && (purlin != null || tieP != null)) 'Montaje de vigas de atado, correas y cruces; tensado de los tensores.',
    if (hasRoof && !noRoof) 'Colocación de la cubierta (${s.roofing}).',
    'Retacado de placas base con mortero sin retracción y repaso del acabado en uniones.',
  ];
  warnings.add('Estructura dibujada a mano: el cálculo es un predimensionado del plano. '
      'Revisa los apoyos, las uniones y la estabilidad fuera del plano.');
  warnings.add(_warnValidate());
  final d = Design(
    spec: s,
    prompt: prompt,
    members: members,
    plates: plates,
    bolts: bolts,
    welds: welds,
    checks: checks,
    hypotheses: hyp,
    assembly: assembly,
    warnings: warnings,
    footings: footings,
    footingSize: fSize,
    frameX: frameX,
    gridY: gridY,
    ridgeHeight: vTop,
    surfaces: surfaces,
  );
  // reacciones por apoyo (para el informe)
  d.hypotheses.add('Reacción pésima en apoyos (ELU): V = ${_f(worstN.abs())} kN, H = ${_f(worstV.abs())} kN, M = ${_f(worstM.abs(), 2)} kN·m.');
  return d;
}
