part of 'designer.dart';

// ===========================================================================
// ESTRUCTURA DIBUJADA EN 3D (editor gráfico)
//
// Cuando los nudos del dibujo están a distinto fondo, el dibujo es la
// estructura completa en el espacio. Se calcula con un análisis matricial
// elástico de primer orden de barras espaciales (6 grados de libertad por
// nudo: 3 desplazamientos y 3 giros), con barras rígidas o articuladas y
// apoyos articulados o empotrados, y se dimensiona cada grupo de barras con
// EC3 (pandeo, flexión esviada, cortante, flecha).
//
// Ejes del dibujo: u = ancho, v = altura, w = fondo. En el diseño 3D de la
// app: x = fondo (w), y = ancho (u), z = altura (v).
// ===========================================================================

/// Momento resistente elástico en el eje débil (kN·m).
double _mRdWeak(SteelProfile p, double fy) => (p.iz * 20 / math.max(p.b, 1)) * fy / gammaM0 / 1000;

/// Módulo de torsión aproximado (cm⁴).
double _torsionJ(SteelProfile p) {
  switch (p.family) {
    case ProfileFamily.chs:
    case ProfileFamily.round:
      return 2 * p.iy;
    case ProfileFamily.shs:
    case ProfileFamily.rhs:
      final t = p.tw, h = p.h - t, b = p.b - t;
      return 2 * t * h * h * b * b / math.max(h + b, 1) / 1e4;
    case ProfileFamily.angle:
    case ProfileFamily.flat:
      return (p.h + p.b) * math.pow(p.tw, 3) / 3 / 1e4;
    default:
      return (2 * p.b * math.pow(p.tf, 3) + (p.h - 2 * p.tf) * math.pow(p.tw, 3)) / 3 / 1e4;
  }
}

/// Ejes locales de una barra: x a lo largo, z = dirección del alma (eje
/// fuerte: flexión en el plano x-z con Iy), y = z × x (eje débil, con Iz).
/// El alma se pone vertical (en el plano vertical de la barra); en barras
/// verticales, en la dirección del ancho (plano de los pórticos).
({List<double> ex, List<double> ey, List<double> ez, double l}) _axes3(DrawNode a, DrawNode b) {
  final d = [b.u - a.u, b.v - a.v, b.w - a.w];
  final l = math.max(1e-3, math.sqrt(d[0] * d[0] + d[1] * d[1] + d[2] * d[2]));
  final ex = [d[0] / l, d[1] / l, d[2] / l];
  final ref = ex[1].abs() > 0.95 ? const [1.0, 0.0, 0.0] : const [0.0, 1.0, 0.0];
  final dot = ref[0] * ex[0] + ref[1] * ex[1] + ref[2] * ex[2];
  var ez = [ref[0] - dot * ex[0], ref[1] - dot * ex[1], ref[2] - dot * ex[2]];
  final lz = math.max(1e-9, math.sqrt(ez[0] * ez[0] + ez[1] * ez[1] + ez[2] * ez[2]));
  ez = [ez[0] / lz, ez[1] / lz, ez[2] / lz];
  final ey = [ez[1] * ex[2] - ez[2] * ex[1], ez[2] * ex[0] - ez[0] * ex[2], ez[0] * ex[1] - ez[1] * ex[0]];
  return (ex: ex, ey: ey, ez: ez, l: l);
}

/// Un caso de carga 3D: carga repartida por barra (kN por metro de barra, en
/// ejes globales u, v, w) y fuerzas en nudos (kN).
class _Case3 {
  final List<List<double>> bar;
  final List<List<double>> node;
  _Case3(int nb, int nn)
      : bar = List.generate(nb, (_) => [0.0, 0.0, 0.0]),
        node = List.generate(nn, (_) => [0.0, 0.0, 0.0]);
}

class _Result3 {
  final List<_BarForces> forces;
  final List<double> disp; // 6 por nudo (u, v, w, θu, θv, θw)
  final List<List<double>> reactions; // 6 por nudo (fuerzas y momentos)
  final List<List<double>> endLocal; // 12 por barra (fuerzas de extremo locales)
  final List<List<double>> loadLocal; // (px, py, pz) por barra
  _Result3(this.forces, this.disp, this.reactions, this.endLocal, this.loadLocal);
}

/// Análisis matricial de barras espaciales para varios casos de carga con una
/// sola factorización (Cholesky en banda con los nudos ordenados por
/// Cuthill-McKee inverso). Devuelve un resultado por caso y si es un mecanismo.
(List<_Result3>, bool) _analyze3(StructureDrawing dr, List<SteelProfile> prof, List<_Case3> cases, double eKn) {
  final nodes = dr.nodes, bars = dr.bars;
  final n = nodes.length, nb = bars.length;
  final gKn = eKn / 2.6;

  // orden de los nudos (ancho de banda pequeño)
  final adj = List.generate(n, (_) => <int>{});
  for (final b in bars) {
    adj[b.a].add(b.b);
    adj[b.b].add(b.a);
  }
  final order = <int>[];
  final seen = List<bool>.filled(n, false);
  while (order.length < n) {
    var start = -1;
    for (var i = 0; i < n; i++) {
      if (!seen[i] && (start < 0 || adj[i].length < adj[start].length)) start = i;
    }
    final queue = [start];
    seen[start] = true;
    for (var q = 0; q < queue.length; q++) {
      final c = queue[q];
      order.add(c);
      final next = adj[c].where((x) => !seen[x]).toList()..sort((x, y) => adj[x].length.compareTo(adj[y].length));
      for (final x in next) {
        seen[x] = true;
        queue.add(x);
      }
    }
  }
  final pos = List<int>.filled(n, 0);
  for (var i = 0; i < n; i++) {
    pos[order[n - 1 - i]] = i;
  }
  // grados de libertad libres
  final dofIdx = List<int>.filled(6 * n, -1);
  var m = 0;
  for (var p = 0; p < n; p++) {
    final node = order[n - 1 - p];
    final sp = nodes[node].support;
    for (var j = 0; j < 6; j++) {
      final fixed = (sp != DrawSupport.none && j < 3) || sp == DrawSupport.fixed;
      if (!fixed) dofIdx[6 * node + j] = m++;
    }
  }
  var bw = 6;
  for (final b in bars) {
    final ds = [for (var j = 0; j < 6; j++) ...[dofIdx[6 * b.a + j], dofIdx[6 * b.b + j]]].where((x) => x >= 0).toList();
    if (ds.isEmpty) continue;
    bw = math.max(bw, ds.reduce(math.max) - ds.reduce(math.min));
  }
  bw = math.min(bw, math.max(0, m - 1));
  final band = List.generate(m, (_) => List<double>.filled(bw + 1, 0));
  void addK(int r, int c, double v) {
    if (r < 0 || c < 0 || c < r) return;
    band[r][c - r] += v;
  }

  final rhs = List.generate(cases.length, (_) => List<double>.filled(m, 0));
  final local = <List<List<double>>>[]; // kl por barra
  final rot = <List<List<double>>>[]; // R (3x3) por barra
  final fes = List.generate(cases.length, (_) => <List<double>>[]);
  final loadLocal = List.generate(cases.length, (_) => <List<double>>[]);
  var refK = 1.0;
  for (var i = 0; i < nb; i++) {
    final b = bars[i];
    final ax = _axes3(nodes[b.a], nodes[b.b]);
    final l = ax.l;
    final p = prof[i];
    final ea = eKn * p.area * 1e-4;
    final eiy = b.hinged ? 0.0 : eKn * p.iy * 1e-8;
    final eiz = b.hinged ? 0.0 : eKn * p.iz * 1e-8;
    final gj = b.hinged ? 0.0 : gKn * _torsionJ(p) * 1e-8;
    refK = math.max(refK, eiy / l);
    final k = List.generate(12, (_) => List<double>.filled(12, 0));
    void s(int r, int c, double v) {
      k[r][c] = v;
      k[c][r] = v;
    }

    s(0, 0, ea / l);
    s(6, 6, ea / l);
    s(0, 6, -ea / l);
    s(3, 3, gj / l);
    s(9, 9, gj / l);
    s(3, 9, -gj / l);
    if (eiz > 0) {
      final a = 12 * eiz / (l * l * l), c = 6 * eiz / (l * l);
      s(1, 1, a);
      s(7, 7, a);
      s(1, 7, -a);
      s(1, 5, c);
      s(1, 11, c);
      s(5, 7, -c);
      s(7, 11, -c);
      s(5, 5, 4 * eiz / l);
      s(11, 11, 4 * eiz / l);
      s(5, 11, 2 * eiz / l);
    }
    if (eiy > 0) {
      final a = 12 * eiy / (l * l * l), c = 6 * eiy / (l * l);
      s(2, 2, a);
      s(8, 8, a);
      s(2, 8, -a);
      s(2, 4, -c);
      s(2, 10, -c);
      s(4, 8, c);
      s(8, 10, c);
      s(4, 4, 4 * eiy / l);
      s(10, 10, 4 * eiy / l);
      s(4, 10, 2 * eiy / l);
    }
    local.add(k);
    final r = [ax.ex, ax.ey, ax.ez];
    rot.add(r);
    // K global = Tᵀ k T (T = diag(R, R, R, R))
    final dofs = [for (var j = 0; j < 6; j++) 6 * b.a + j, for (var j = 0; j < 6; j++) 6 * b.b + j];
    for (var bi = 0; bi < 4; bi++) {
      for (var bj = 0; bj < 4; bj++) {
        // bloque 3x3: Rᵀ k_ij R
        for (var p0 = 0; p0 < 3; p0++) {
          for (var q0 = 0; q0 < 3; q0++) {
            var sum = 0.0;
            for (var a0 = 0; a0 < 3; a0++) {
              final rp = r[a0][p0];
              if (rp == 0) continue;
              for (var c0 = 0; c0 < 3; c0++) {
                sum += rp * k[3 * bi + a0][3 * bj + c0] * r[c0][q0];
              }
            }
            if (sum == 0) continue;
            final gr = dofIdx[dofs[3 * bi + p0]], gc = dofIdx[dofs[3 * bj + q0]];
            if (gr >= 0 && gc >= 0 && gc >= gr) addK(gr, gc, sum);
          }
        }
      }
    }
    // cargas repartidas -> fuerzas de empotramiento (locales) y nodales
    for (var c = 0; c < cases.length; c++) {
      final g = cases[c].bar[i];
      final px = g[0] * r[0][0] + g[1] * r[0][1] + g[2] * r[0][2];
      final py = g[0] * r[1][0] + g[1] * r[1][1] + g[2] * r[1][2];
      final pz = g[0] * r[2][0] + g[1] * r[2][1] + g[2] * r[2][2];
      final fe = List<double>.filled(12, 0);
      fe[0] = fe[6] = px * l / 2;
      fe[1] = fe[7] = py * l / 2;
      fe[2] = fe[8] = pz * l / 2;
      if (eiz > 0) {
        fe[5] = py * l * l / 12;
        fe[11] = -py * l * l / 12;
      }
      if (eiy > 0) {
        fe[4] = -pz * l * l / 12;
        fe[10] = pz * l * l / 12;
      }
      fes[c].add(fe);
      loadLocal[c].add([px, py, pz]);
      for (var blk = 0; blk < 4; blk++) {
        for (var q0 = 0; q0 < 3; q0++) {
          var sum = 0.0;
          for (var a0 = 0; a0 < 3; a0++) {
            sum += r[a0][q0] * fe[3 * blk + a0];
          }
          final gi = dofIdx[dofs[3 * blk + q0]];
          if (gi >= 0) rhs[c][gi] += sum;
        }
      }
    }
  }
  for (var i = 0; i < n; i++) {
    for (var j = 3; j < 6; j++) {
      addK(dofIdx[6 * i + j], dofIdx[6 * i + j], refK * 1e-7);
    }
    for (var c = 0; c < cases.length; c++) {
      for (var j = 0; j < 3; j++) {
        final gi = dofIdx[6 * i + j];
        if (gi >= 0) rhs[c][gi] += cases[c].node[i][j];
      }
    }
  }
  // Cholesky en banda (U, triangular superior)
  var diagMax = 0.0;
  for (var i = 0; i < m; i++) {
    diagMax = math.max(diagMax, band[i][0].abs());
  }
  var unstable = false;
  for (var i = 0; i < m; i++) {
    for (var j = i; j <= math.min(m - 1, i + bw); j++) {
      var sum = band[i][j - i];
      for (var k = math.max(0, j - bw); k < i; k++) {
        final uki = band[k][i - k];
        if (uki == 0) continue;
        sum -= uki * band[k][j - k];
      }
      if (j == i) {
        if (sum <= diagMax * 1e-10) {
          unstable = true;
          sum = math.max(diagMax, 1.0);
        }
        band[i][0] = math.sqrt(sum);
      } else {
        band[i][j - i] = sum / band[i][0];
      }
    }
  }
  final results = <_Result3>[];
  for (var c = 0; c < cases.length; c++) {
    final y = rhs[c];
    for (var i = 0; i < m; i++) {
      var s = y[i];
      for (var k = math.max(0, i - bw); k < i; k++) {
        s -= band[k][i - k] * y[k];
      }
      y[i] = s / band[i][0];
    }
    for (var i = m - 1; i >= 0; i--) {
      var s = y[i];
      for (var j = i + 1; j <= math.min(m - 1, i + bw); j++) {
        s -= band[i][j - i] * y[j];
      }
      y[i] = s / band[i][0];
    }
    final d = List<double>.filled(6 * n, 0);
    for (var i = 0; i < 6 * n; i++) {
      if (dofIdx[i] >= 0) d[i] = y[dofIdx[i]];
      // un mecanismo solo lo sujetan los muelles de giro: se mueve sin límite
      if (d[i].abs() > (i % 6 < 3 ? 5.0 : 1.0)) unstable = true;
    }
    final forces = <_BarForces>[];
    final react = List.generate(n, (_) => List<double>.filled(6, 0));
    final ends = <List<double>>[];
    for (var i = 0; i < nb; i++) {
      final b = bars[i];
      final r = rot[i];
      final k = local[i];
      final l = _axes3(nodes[b.a], nodes[b.b]).l;
      final dg = [for (var j = 0; j < 6; j++) d[6 * b.a + j], for (var j = 0; j < 6; j++) d[6 * b.b + j]];
      final dl = List<double>.filled(12, 0);
      for (var blk = 0; blk < 4; blk++) {
        for (var a0 = 0; a0 < 3; a0++) {
          dl[3 * blk + a0] = r[a0][0] * dg[3 * blk] + r[a0][1] * dg[3 * blk + 1] + r[a0][2] * dg[3 * blk + 2];
        }
      }
      final fe = fes[c][i];
      final fl = List<double>.filled(12, 0);
      for (var p0 = 0; p0 < 12; p0++) {
        var sum = 0.0;
        for (var q0 = 0; q0 < 12; q0++) {
          sum += k[p0][q0] * dl[q0];
        }
        fl[p0] = sum - fe[p0];
      }
      ends.add(fl);
      // reacciones: fuerzas de barra en ejes globales
      for (var blk = 0; blk < 4; blk++) {
        final node = blk < 2 ? b.a : b.b;
        for (var q0 = 0; q0 < 3; q0++) {
          var sum = 0.0;
          for (var a0 = 0; a0 < 3; a0++) {
            sum += r[a0][q0] * fl[3 * blk + a0];
          }
          react[node][(blk % 2) * 3 + q0] += sum;
        }
      }
      final ld = loadLocal[c][i];
      final px = ld[0], py = ld[1], pz = ld[2];
      final bf = _BarForces();
      for (var j = 0; j <= 10; j++) {
        final xx = l * j / 10;
        final nx = -fl[0] - px * xx;
        if (nx < 0) bf.nComp = math.max(bf.nComp, -nx);
        if (nx > 0) bf.nTens = math.max(bf.nTens, nx);
        final my = fl[4] + fl[2] * xx + pz * xx * xx / 2; // eje fuerte
        final mzz = -fl[5] + fl[1] * xx + py * xx * xx / 2; // eje débil
        bf.m = math.max(bf.m, my.abs());
        bf.mz = math.max(bf.mz, mzz.abs());
        final vy = fl[1] + py * xx, vz = fl[2] + pz * xx;
        bf.v = math.max(bf.v, math.sqrt(vy * vy + vz * vz));
      }
      forces.add(bf);
    }
    final reactions = <List<double>>[];
    for (var i = 0; i < n; i++) {
      final sp = nodes[i].support;
      if (sp == DrawSupport.none) {
        reactions.add(List<double>.filled(6, 0));
      } else {
        reactions.add([
          for (var j = 0; j < 3; j++) react[i][j] - cases[c].node[i][j],
          for (var j = 3; j < 6; j++) sp == DrawSupport.fixed ? react[i][j] : 0.0,
        ]);
      }
    }
    results.add(_Result3(forces, d, reactions, ends, loadLocal[c]));
  }
  return (results, unstable);
}

Design _designDrawing3d(StructureSpec s, String prompt) {
  final dr = s.drawing!;
  final g = s.grade, fy = g.fy;
  final eKn = _youngE * 1000;
  final checks = <Check>[];
  final warnings = <String>[...s.notes];
  final nodes = dr.nodes, bars = dr.bars;
  final nb = bars.length;
  final u0 = dr.uMin, u1 = dr.uMax, w0 = dr.wMin, w1 = dr.wMax, vTop = dr.vMax;

  // planta de una barra: dirección (unitaria) y longitud en planta
  (double, double, double) plan(DrawBar b) {
    final du = nodes[b.b].u - nodes[b.a].u, dw = nodes[b.b].w - nodes[b.a].w;
    final l = math.sqrt(du * du + dw * dw);
    return l < 1e-6 ? (0.0, 0.0, 0.0) : (du / l, dw / l, l);
  }

  final explicitRoof = bars.any((b) => b.role == MemberRole.rafter || b.role == MemberRole.chordTop || b.role == MemberRole.purlin);
  bool isRoofBar(DrawBar b) =>
      b.role == MemberRole.rafter ||
      b.role == MemberRole.chordTop ||
      b.role == MemberRole.purlin ||
      (!explicitRoof && s.type.hasRoof && b.role == MemberRole.beam);
  final hasRoof = bars.any(isRoofBar);
  final hasFloor = bars.any((b) => b.role == MemberRole.joist) ||
      (s.type == StructureType.entreplanta || s.type == StructureType.pasarela) && bars.any((b) => b.role == MemberRole.beam);
  bool isFloorBar(DrawBar b) => !isRoofBar(b) && (b.role == MemberRole.joist || (hasFloor && b.role == MemberRole.beam));
  final noRoof = s.roofing.contains('sin cubierta');
  final gRoof = hasRoof && !noRoof ? _roofingWeight(s.roofing) + 0.10 : 0.0;
  final qRoof = hasRoof ? math.max(s.snow, 0.4) : 0.0;
  final gFloor = hasFloor ? 0.6 : 0.0;
  final qFloor = hasFloor ? (s.liveLoad > 0 ? s.liveLoad : 3.0) : 0.0;
  final railLine = s.type == StructureType.barandilla ? (s.liveLoad > 0 ? s.liveLoad : 0.8) : 0.0;
  final hMax = math.max(1.0, vTop);
  final qw = s.wind * _ce(hMax);

  // barras que reciben la carga de superficie (forjado o cubierta en una
  // dirección): las correas o viguetas si las hay; si no, las de la dirección
  // de menor luz.
  List<int> carriers(bool Function(DrawBar) inGroup, MemberRole secondary) {
    final all = [for (var i = 0; i < nb; i++) if (inGroup(bars[i]) && plan(bars[i]).$3 > 0.05) i];
    final sec = all.where((i) => bars[i].role == secondary).toList();
    if (sec.isNotEmpty) return sec;
    final alongU = all.where((i) => plan(bars[i]).$1.abs() >= plan(bars[i]).$2.abs()).toList();
    final alongW = all.where((i) => plan(bars[i]).$1.abs() < plan(bars[i]).$2.abs()).toList();
    if (alongU.isEmpty || alongW.isEmpty) return all;
    double avg(List<int> l) => l.fold(0.0, (t, i) => t + dr.barLength(bars[i])) / l.length;
    return avg(alongU) <= avg(alongW) ? alongU : alongW;
  }

  // ancho de carga: mitad de la distancia en planta a las barras paralelas vecinas
  Map<int, double> tributary(List<int> group) {
    final out = <int, double>{};
    for (final i in group) {
      final (cu, cw, li) = plan(bars[i]);
      final mi = ((nodes[bars[i].a].u + nodes[bars[i].b].u) / 2, (nodes[bars[i].a].w + nodes[bars[i].b].w) / 2);
      double sOf(DrawNode p) => p.u * cu + p.w * cw;
      final si0 = math.min(sOf(nodes[bars[i].a]), sOf(nodes[bars[i].b])), si1 = si0 + li;
      double? left, right;
      for (final j in group) {
        if (j == i) continue;
        final (ju, jw, _) = plan(bars[j]);
        if ((ju * cu + jw * cw).abs() < 0.97) continue; // no paralela
        final sj0 = math.min(sOf(nodes[bars[j].a]), sOf(nodes[bars[j].b])), sj1 = math.max(sOf(nodes[bars[j].a]), sOf(nodes[bars[j].b]));
        if (math.min(si1, sj1) - math.max(si0, sj0) < 0.1) continue; // no se solapan
        final mj = ((nodes[bars[j].a].u + nodes[bars[j].b].u) / 2, (nodes[bars[j].a].w + nodes[bars[j].b].w) / 2);
        final dist = (mj.$1 - mi.$1) * -cw + (mj.$2 - mi.$2) * cu;
        if (dist.abs() < 0.05) continue;
        if (dist > 0) {
          right = right == null ? dist : math.min(right, dist);
        } else {
          left = left == null ? -dist : math.min(left, -dist);
        }
      }
      out[i] = left != null && right != null ? (left + right) / 2 : (left ?? right ?? 2.0) / 2;
    }
    return out;
  }

  final roofCarriers = hasRoof ? carriers(isRoofBar, MemberRole.purlin) : <int>[];
  final floorCarriers = hasFloor ? carriers(isFloorBar, MemberRole.joist) : <int>[];
  final trib = {...tributary(roofCarriers), ...tributary(floorCarriers)};
  final roofSet = roofCarriers.toSet(), floorSet = floorCarriers.toSet();

  // pilares de fachada (para el viento) por dirección: 0 = viento según u, 2 = según w
  List<(int, double)> windColumns(int dir) {
    final cols = [for (var i = 0; i < nb; i++) if (bars[i].role == MemberRole.column || bars[i].role == MemberRole.post) i];
    double posOf(int i) => (nodes[bars[i].a].at(dir) + nodes[bars[i].b].at(dir)) / 2;
    final lo = dir == 0 ? u0 : w0, hi = dir == 0 ? u1 : w1;
    if (hi - lo < 0.1) return const [];
    final out = <(int, double)>[];
    for (final face in [(lo, 0.8), (hi, 0.5)]) {
      final onFace = cols.where((i) => (posOf(i) - face.$1).abs() < 0.05).toList();
      final other = dir == 0 ? 2 : 0;
      final xs = [for (final i in onFace) (nodes[bars[i].a].at(other) + nodes[bars[i].b].at(other)) / 2]..sort();
      for (final i in onFace) {
        final x = (nodes[bars[i].a].at(other) + nodes[bars[i].b].at(other)) / 2;
        final k = xs.indexWhere((v) => (v - x).abs() < 1e-6);
        final prev = k > 0 ? x - xs[k - 1] : null, next = k + 1 < xs.length ? xs[k + 1] - x : null;
        final t = prev != null && next != null ? (prev + next) / 2 : ((prev ?? next) ?? 2.0) / 2;
        out.add((i, face.$2 * qw * t));
      }
    }
    return out;
  }

  final windU = windColumns(0), windW = windColumns(2);

  // perfiles
  final fixedP = [for (final b in bars) dr.fixedProfile(b)];
  for (var i = 0; i < nb; i++) {
    if (bars[i].profile.isNotEmpty && fixedP[i] == null) {
      warnings.add('Perfil «${bars[i].profile}» desconocido en la barra ${i + 1}: lo elige la app.');
    }
  }
  List<SteelProfile> candsOf(MemberRole r) =>
      r == MemberRole.purlin ? [...rhsTable, ...ipeTable, ...shsTable] : (r == MemberRole.tie ? [...shsTable, ...rhsTable] : _drawCands(r));
  final cands = <MemberRole, List<SteelProfile>>{};
  for (final b in bars) {
    cands.putIfAbsent(b.role, () => [...candsOf(b.role)]..sort((a, c) => a.kgm.compareTo(c.kgm)));
  }
  final prof = [for (var i = 0; i < nb; i++) fixedP[i] ?? cands[bars[i].role]!.first];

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

  _Case3 caseFor(double kG, double kQ, double kW, int windDir) {
    final c = _Case3(nb, nodes.length);
    for (var i = 0; i < nb; i++) {
      final b = bars[i];
      final l = dr.barLength(b);
      final (_, _, lp) = plan(b);
      var qv = kG * _self(prof[i]); // kN/m de barra
      if (roofSet.contains(i)) qv += (kG * gRoof + kQ * qRoof) * (trib[i] ?? 1) * lp / l;
      if (floorSet.contains(i)) qv += (kG * gFloor + kQ * qFloor) * (trib[i] ?? 1) * lp / l;
      c.bar[i][1] -= qv;
    }
    if (kW > 0) {
      for (final (i, q) in windDir == 0 ? windU : windW) {
        final b = bars[i];
        final l = dr.barLength(b);
        c.bar[i][windDir] += kW * q * (nodes[b.b].v - nodes[b.a].v).abs() / l;
      }
    }
    if (railLine > 0 && kQ > 0) {
      for (var i = 0; i < nb; i++) {
        if (bars[i].role != MemberRole.handrail) continue;
        final (cu, cw, lp) = plan(bars[i]);
        if (lp < 0.05) continue;
        for (final nn in [bars[i].a, bars[i].b]) {
          c.node[nn][0] += kQ * railLine * lp / 2 * -cw;
          c.node[nn][2] += kQ * railLine * lp / 2 * cu;
        }
      }
    }
    if (s.pointLoad > 0 && kQ > 0) {
      final loaded = [for (var i = 0; i < nb; i++) if (loadedRoles.contains(bars[i].role) || bars[i].role == MemberRole.purlin) i];
      if (loaded.isNotEmpty) {
        final i = loaded.reduce((x, y) => dr.barLength(bars[x]) >= dr.barLength(bars[y]) ? x : y);
        for (final nn in [bars[i].a, bars[i].b]) {
          c.node[nn][1] -= kQ * s.pointLoad / 2;
        }
      }
    }
    return c;
  }

  final combos = [
    for (final dir in [0, 2]) ...[(1.35, 1.5, 0.9, dir), (1.35, 0.75, 1.5, dir), (0.8, 0.0, 1.5, dir)],
  ];
  late List<_BarForces> env;
  late _Result3 els;
  late List<_Result3> ulsAll;
  var unstable = false;

  void runAll() {
    final cases = [for (final (kG, kQ, kW, dir) in combos) caseFor(kG, kQ, kW, dir), caseFor(1, 1, 0, 0)];
    final (res, unst) = _analyze3(dr, prof, cases, eKn);
    unstable = unst;
    env = [for (var i = 0; i < nb; i++) _BarForces()];
    for (var c = 0; c < combos.length; c++) {
      for (var i = 0; i < nb; i++) {
        env[i].envelope(res[c].forces[i]);
      }
    }
    ulsAll = res.sublist(0, combos.length);
    els = res.last;
  }

  // flecha (mm) de una barra cargada en ELS
  double deflOf(int i) {
    final b = bars[i];
    if (b.hinged) return 0;
    final p = prof[i];
    final fl = els.endLocal[i];
    final l = dr.barLength(b);
    final ld = els.loadLocal[i];
    double one(double q, double ma, double mb, double ei) =>
        ei <= 0 ? 0 : (5 * q.abs() * math.pow(l, 4) / (384 * ei) - (ma.abs() + mb.abs()) * l * l / (16 * ei)).abs();
    final cantilever = degree[b.a] == 1 || degree[b.b] == 1;
    if (cantilever) {
      final ax = _axes3(nodes[b.a], nodes[b.b]);
      final da = [els.disp[6 * b.a], els.disp[6 * b.a + 1], els.disp[6 * b.a + 2]];
      final db = [els.disp[6 * b.b], els.disp[6 * b.b + 1], els.disp[6 * b.b + 2]];
      final rel = [db[0] - da[0], db[1] - da[1], db[2] - da[2]];
      final tz = rel[0] * ax.ez[0] + rel[1] * ax.ez[1] + rel[2] * ax.ez[2];
      final ty = rel[0] * ax.ey[0] + rel[1] * ax.ey[1] + rel[2] * ax.ey[2];
      return math.sqrt(tz * tz + ty * ty) * 1000;
    }
    final strong = one(ld[2], fl[4], fl[10], eKn * p.iy * 1e-8);
    final weak = one(ld[1], fl[5], fl[11], eKn * p.iz * 1e-8);
    return math.max(strong, weak) * 1000;
  }

  double deflLimitOf(int i) {
    final b = bars[i];
    final cantilever = degree[b.a] == 1 || degree[b.b] == 1;
    final base = b.role == MemberRole.rafter || b.role == MemberRole.purlin ? 250.0 : (b.role == MemberRole.handrail ? 100.0 : 300.0);
    return cantilever ? base / 2 : base;
  }

  bool loadedBar(int i) =>
      roofSet.contains(i) || floorSet.contains(i) || loadedRoles.contains(bars[i].role) || bars[i].role == MemberRole.handrail;

  List<Check> checksOf(int i, SteelProfile p) {
    final b = bars[i];
    final l = dr.barLength(b);
    final what = '${b.role.label} ${i + 1}';
    return _drawChecks(what, p, env[i], lkOf(i), fy,
        defl: loadedBar(i) ? deflOf(i) * prof[i].iy / math.max(p.iy, 1e-6) : 0, deflLimit: deflLimitOf(i), l: l);
  }

  if (nb > 0) runAll();
  for (var it = 0; it < 14 && nb > 0; it++) {
    var changed = false;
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
    warnings.add('La estructura 3D es un mecanismo (se mueve sin deformar las barras): añade apoyos, empotra los pies, '
        'une los pórticos con vigas de atado o pon cruces de arriostramiento. Los esfuerzos calculados no son fiables.');
  }

  // geometría del diseño: x = fondo, y = ancho, z = altura
  Vec3 at(int node) => Vec3(nodes[node].w - w0, nodes[node].u - u0, nodes[node].v);
  final members = <Member>[];
  for (var i = 0; i < nb; i++) {
    final b = bars[i];
    final ax = _axes3(nodes[b.a], nodes[b.b]);
    var web = Vec3(ax.ez[2], ax.ez[0], ax.ez[1]);
    if (web.z < 0) web = web * -1;
    members.add(Member(role: b.role, profile: prof[i], a: at(b.a), b: at(b.b), webDir: web));
  }
  final supports = [for (var i = 0; i < nodes.length; i++) if (nodes[i].support != DrawSupport.none) i];
  final footings = [for (final n in supports) at(n)];

  // superficies: entre barras de cubierta o suelo paralelas y desplazadas en horizontal
  final surfaces = <Surface>[];
  final done = <String>{};
  final liftRoof = (bars.where((b) => b.role == MemberRole.purlin).isEmpty ? 0.12 : 0.0) + 0.02;
  for (var i = 0; i < nb; i++) {
    final bi = bars[i];
    final roof = isRoofBar(bi) && bi.role != MemberRole.purlin && !noRoof;
    final floor = isFloorBar(bi) && (nodes[bi.a].v - nodes[bi.b].v).abs() < 0.05;
    if (!roof && !floor) continue;
    final (cu, cw, lp) = plan(bi);
    if (lp < 0.05) continue;
    int? best;
    (DrawNode, DrawNode)? pair;
    var bd = double.infinity;
    for (var j = 0; j < nb; j++) {
      if (j == i || bars[j].role != bi.role) continue;
      final bj = bars[j];
      final a = nodes[bi.a], b = nodes[bi.b];
      for (final (pa, pb) in [(nodes[bj.a], nodes[bj.b]), (nodes[bj.b], nodes[bj.a])]) {
        final tu = pa.u - a.u, tv = pa.v - a.v, tw = pa.w - a.w;
        if (tv.abs() > 0.05) continue;
        if ((pb.u - b.u - tu).abs() > 0.05 || (pb.v - b.v - tv).abs() > 0.05 || (pb.w - b.w - tw).abs() > 0.05) continue;
        final side = tu * -cw + tw * cu;
        final dist = math.sqrt(tu * tu + tw * tw);
        if (side <= 0.05 || dist >= bd) continue;
        bd = dist;
        best = j;
        pair = (pa, pb);
      }
    }
    if (best == null || bd > 12) continue;
    final key = i < best ? '$i-$best' : '$best-$i';
    if (!done.add(key)) continue;
    final a = nodes[bi.a], b = nodes[bi.b];
    final pa = pair!;
    final lift = roof ? liftRoof : 0.05;
    Vec3 v3(DrawNode p) => Vec3(p.w - w0, p.u - u0, p.v + lift);
    // el mismo paño visto desde las vigas de la otra dirección no se repite
    final corners = ([a, b, pa.$1, pa.$2].map((p) => '${_r3(p.u)},${_r3(p.v)},${_r3(p.w)}').toList()..sort()).join(';');
    if (!done.add(corners)) continue;
    surfaces.add(Surface(v3(a), v3(b), v3(pa.$2), v3(pa.$1),
        roof ? SurfaceKind.roof : (s.type == StructureType.pasarela ? SurfaceKind.grating : SurfaceKind.floor)));
  }

  // reacción pésima, placas base y zapatas
  var worstN = 0.0, worstM = 0.0, worstV = 0.0;
  SteelProfile baseProf = prof.isEmpty ? shsTable.first : prof.first;
  for (final r in ulsAll) {
    for (final n in supports) {
      final re = r.reactions[n];
      final v = re[1], h = math.sqrt(re[0] * re[0] + re[2] * re[2]), mm = math.sqrt(re[3] * re[3] + re[5] * re[5]);
      if (v.abs() + mm * 3 >= worstN.abs() + worstM * 3) {
        worstN = v;
        worstM = mm;
        worstV = h;
        final at0 = [for (var i = 0; i < nb; i++) if (bars[i].a == n || bars[i].b == n) prof[i]];
        if (at0.isNotEmpty) baseProf = at0.reduce((x, y) => x.kgm >= y.kgm ? x : y);
      }
    }
  }
  final plates = <PlatePiece>[];
  final bolts = <BoltItem>[];
  final welds = <WeldSpec>[];
  final nSup = supports.length;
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
      final nk = worstN.abs() / 1.4;
      final mk = worstM.abs() / 1.4;
      final area = nk / 150;
      fSize = math.max(0.6, _roundUp(math.max(math.sqrt(area) * 1.2, math.pow(mk / 8 + 0.01, 1 / 3).toDouble()), 0.1));
    }
  }
  // uniones soldadas en los nudos (cada barra a la principal del nudo)
  final jointByProfile = <String, (SteelProfile, SteelProfile, int)>{};
  for (var n = 0; n < nodes.length; n++) {
    final at0 = [for (var i = 0; i < nb; i++) if ((bars[i].a == n || bars[i].b == n) && bars[i].role != MemberRole.purlin) prof[i]];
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
      count: c,
    ));
  }
  final purlinBars = [for (var i = 0; i < nb; i++) if (bars[i].role == MemberRole.purlin) i];
  if (purlinBars.isNotEmpty) {
    final hp = purlinBars.map((i) => prof[i].h).reduce(math.max);
    plates.add(PlatePiece(mark: 'EJ', description: 'Ejión de apoyo de correa', w: 80, h: math.max(80, _roundUp(hp, 10)), t: 8, qty: 2 * purlinBars.length));
    bolts.add(BoltItem('Correas – ejiones', 'M12 x 35 8.8', 4 * purlinBars.length, 'EJ'));
    welds.add(WeldSpec(joint: 'Ejiones – faldón', type: 'En ángulo', throat: 4, lengthPerJoint: 2 * 80, count: 2 * purlinBars.length));
  }
  final braces = [for (var i = 0; i < nb; i++) if (bars[i].role == MemberRole.brace && bars[i].hinged) i];
  if (braces.isNotEmpty) {
    plates.add(PlatePiece(mark: 'CR', description: 'Orejeta de arriostramiento', w: 80, h: 120, t: 8, qty: 2 * braces.length));
  }

  // cotas de la ficha
  final colTops = [for (final b in bars) if (b.role == MemberRole.column) math.max(nodes[b.a].v, nodes[b.b].v)];
  final eave = colTops.isEmpty ? vTop : colTops.reduce(math.min);
  s.length = w1 - w0;
  s.width = u1 - u0;
  s.height = eave;
  final ws = {for (final n in supports) _r3(nodes[n].w - w0)}.toList()..sort();
  if (ws.length >= 2) {
    var gap = 0.0;
    for (var i = 1; i < ws.length; i++) {
      gap = math.max(gap, ws[i] - ws[i - 1]);
    }
    s.bay = gap;
  }
  final rafters = bars.where((b) => b.role == MemberRole.rafter).toList();
  if (rafters.isNotEmpty) {
    s.slopePct = rafters
        .map((b) => (nodes[b.b].v - nodes[b.a].v).abs() / math.max(0.01, plan(b).$3) * 100)
        .reduce(math.max);
  }
  final us = {for (final n in supports) _r3(nodes[n].u - u0)}.toList()..sort();
  final frameX = ws.length >= 2 ? ws : [0.0, math.max(0.3, w1 - w0)];
  final gridY = us.length >= 2 ? us : [0.0, math.max(0.3, u1 - u0)];

  final hyp = [
    ..._commonHypotheses(s),
    'Estructura dibujada en 3D en el editor gráfico: $nb barras y ${nodes.length} nudos '
        '(${_f(u1 - u0, 2)} m de ancho, ${_f(w1 - w0, 2)} m de fondo y ${_f(vTop, 2)} m de alto).',
    'Análisis elástico de primer orden de barras espaciales (método matricial, 6 grados de libertad por nudo): '
        'nudos rígidos salvo barras articuladas; apoyos ${supports.map((n) => nodes[n].support == DrawSupport.fixed ? 'empotrados' : 'articulados').toSet().join(' y ')}.',
    if (hasRoof) 'Cubierta ${s.roofing}: G = ${_f(gRoof, 2)} kN/m², nieve / mantenimiento ${_f(qRoof, 2)} kN/m², '
        'repartida en ${roofCarriers.length} barras por su ancho de carga (mitad de la distancia a las paralelas vecinas).',
    if (hasFloor) 'Suelo: G = ${_f(gFloor, 2)} kN/m², sobrecarga de uso ${_f(qFloor, 2)} kN/m², en ${floorCarriers.length} barras.',
    if (railLine > 0) 'Empuje horizontal en el pasamanos ${_f(railLine, 2)} kN/m (CTE DB-SE-AE 3.2).',
    if (s.pointLoad > 0) 'Carga puntual de ${_f(s.pointLoad, 1)} kN en el centro de la barra cargada más larga.',
    'Viento qb = ${_f(s.wind, 2)} kN/m² (ce = ${_f(_ce(hMax), 1)}) en las dos direcciones sobre los pilares de fachada: presión 0,8 y succión 0,5.',
    'Combinaciones ELU con viento en cada dirección: 1,35G + 1,5Q + 0,9W; 1,35G + 0,75Q + 1,5W; 0,8G + 1,5W. ELS: G + Q.',
    'Flexión esviada (eje fuerte y débil) y pandeo con Lk = L entre nudos (2L en ménsulas) y radio de giro mínimo; perfiles unificados por función.',
    if (fSize > 0) 'Zapatas orientativas ${_f(fSize, 1)} x ${_f(fSize, 1)} m (150 kN/m² admisibles; sin estudio geotécnico).',
  ];
  final assembly = [
    'Replanteo de apoyos y colocación de pernos con plantilla.',
    'Armado en taller de los pórticos o tramos sobre mesa, con las barras punteadas y comprobación de diagonales.',
    'Soldadura de los nudos según el cuadro de soldaduras y acabado (${s.finish}).',
    'Izado, aplomado y arriostramiento provisional; montaje de vigas de atado, correas y cruces.',
    if (hasRoof && !noRoof) 'Colocación de la cubierta (${s.roofing}).',
    'Retacado de placas base con mortero sin retracción y repaso del acabado en uniones.',
  ];
  warnings.add('Estructura dibujada a mano en 3D: el cálculo es un predimensionado elástico de primer orden. '
      'Revisa los apoyos, las uniones y la estabilidad global (pandeo lateral y efectos de segundo orden).');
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
  d.hypotheses.add('Reacción pésima en apoyos (ELU): V = ${_f(worstN.abs())} kN, H = ${_f(worstV.abs())} kN, M = ${_f(worstM.abs(), 2)} kN·m.');
  return d;
}

double _r3(double v) => (v * 1000).roundToDouble() / 1000;

/// Para pruebas: análisis de barras espaciales de [dr] con un mismo perfil
/// [p] en todas las barras, cargas en nudos [nodal] (kN, ejes u, v, w) y
/// cargas repartidas [barLoads] (kN/m de barra, ejes globales). Devuelve los
/// desplazamientos (6 por nudo, m y rad), las reacciones (6 por nudo) y los
/// momentos máximos por barra (eje fuerte, eje débil) en kN·m.
({List<double> disp, List<List<double>> reactions, List<(double, double)> moments, bool unstable}) spaceFrameForTest(
    StructureDrawing dr, SteelProfile p,
    {Map<int, List<double>> nodal = const {}, Map<int, List<double>> barLoads = const {}, double e = 210000}) {
  final c = _Case3(dr.bars.length, dr.nodes.length);
  nodal.forEach((k, v) => c.node[k] = [...v]);
  barLoads.forEach((k, v) => c.bar[k] = [...v]);
  final (res, unstable) = _analyze3(dr, [for (final _ in dr.bars) p], [c], e * 1000);
  final r = res.single;
  return (
    disp: r.disp,
    reactions: r.reactions,
    moments: [for (final f in r.forces) (f.m, f.mz)],
    unstable: unstable,
  );
}
