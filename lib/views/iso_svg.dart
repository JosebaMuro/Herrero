// Isométrica de alambre con marcas de despiece y cotas en SVG, sin Flutter: la misma
// vista que IsoPainter (iso_view.dart) para la TUI, el modo servidor y los PDF.
import 'dart:math' as math;

import '../engine/model.dart';

/// Color de cada tipo de barra (el mismo que roleColor de drawing_utils.dart).
String roleHex(MemberRole r) => switch (r) {
      MemberRole.column || MemberRole.stringer => '#1565C0',
      MemberRole.rafter || MemberRole.beam || MemberRole.chordTop => '#C62828',
      MemberRole.haunch => '#AD1457',
      MemberRole.purlin || MemberRole.joist || MemberRole.tread || MemberRole.rail => '#2E7D32',
      MemberRole.tie || MemberRole.chordBottom => '#6A1B9A',
      MemberRole.brace || MemberRole.diagonal || MemberRole.bracket => '#EF6C00',
      MemberRole.gablePost || MemberRole.strut => '#00838F',
      MemberRole.post || MemberRole.handrail || MemberRole.baluster => '#546E7A',
      MemberRole.frame => '#4E342E',
    };

String _f(double v) => v.toStringAsFixed(1);
String _fmt(double v) => v.toStringAsFixed(2).replaceAll('.', ',');
String _esc(String s) => s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');

class _P {
  final double x, y;
  const _P(this.x, this.y);
  _P operator +(_P o) => _P(x + o.x, y + o.y);
  _P operator -(_P o) => _P(x - o.x, y - o.y);
  _P operator *(double k) => _P(x * k, y * k);
  double get len => math.sqrt(x * x + y * y);
}

/// Isométrica en SVG de [width] × [height] px (fondo blanco).
String isoSvg(Design d, {double width = 1100, double height = 760, double yawDeg = -40, bool labels = true}) {
  const elev = 35.264 * math.pi / 180;
  final yaw = yawDeg * math.pi / 180;
  final ca = math.cos(yaw), sa = math.sin(yaw);
  _P proj0(Vec3 p) {
    final u = p.x * ca - p.y * sa;
    final v = p.x * sa + p.y * ca;
    return _P(u, v * math.sin(elev) - p.z * math.cos(elev));
  }

  double depth(Vec3 p) {
    final v = p.x * sa + p.y * ca;
    return v * math.cos(elev) + p.z * math.sin(elev);
  }

  final sb = StringBuffer()
    ..write('<svg xmlns="http://www.w3.org/2000/svg" width="${_f(width)}" height="${_f(height)}" '
        'viewBox="0 0 ${_f(width)} ${_f(height)}" font-family="Roboto, Helvetica, Arial, sans-serif">')
    ..write('<rect width="100%" height="100%" fill="#ffffff"/>');
  if (d.members.isEmpty) {
    sb.write('</svg>');
    return sb.toString();
  }
  var minX = double.infinity, minY = double.infinity, maxX = -double.infinity, maxY = -double.infinity;
  for (final m in d.members) {
    for (final p in [proj0(m.a), proj0(m.b)]) {
      minX = math.min(minX, p.x);
      maxX = math.max(maxX, p.x);
      minY = math.min(minY, p.y);
      maxY = math.max(maxY, p.y);
    }
  }
  const margin = 46.0;
  final sc = math.min((width - 2 * margin) / math.max(maxX - minX, 1e-3), (height - 2 * margin) / math.max(maxY - minY, 1e-3));
  final ox = (width - (maxX - minX) * sc) / 2 - minX * sc;
  final oy = (height - (maxY - minY) * sc) / 2 - minY * sc;
  _P proj(Vec3 p) {
    final o = proj0(p);
    return _P(o.x * sc + ox, o.y * sc + oy);
  }

  void line(_P a, _P b, String color, double w, {String extra = ''}) => sb.write(
      '<line x1="${_f(a.x)}" y1="${_f(a.y)}" x2="${_f(b.x)}" y2="${_f(b.y)}" stroke="$color" stroke-width="${w.toStringAsFixed(2)}"$extra/>');
  void poly(List<_P> ps, String fill, double opacity) => sb.write(
      '<polygon points="${ps.map((p) => '${_f(p.x)},${_f(p.y)}').join(' ')}" fill="$fill" fill-opacity="${opacity.toStringAsFixed(2)}"/>');
  void text(String t, _P at, {double size = 11, String color = '#222222', bool bold = false, double angle = 0, String? bg}) {
    if (bg != null) {
      final w = t.length * size * 0.62 + 6, h = size + 4;
      sb.write('<rect x="${_f(at.x - w / 2)}" y="${_f(at.y - h / 2)}" width="${_f(w)}" height="${_f(h)}" rx="3" fill="$bg"/>');
    }
    final rot = angle == 0 ? '' : ' transform="rotate(${(angle * 180 / math.pi).toStringAsFixed(1)} ${_f(at.x)} ${_f(at.y)})"';
    sb.write('<text x="${_f(at.x)}" y="${_f(at.y + size * 0.35)}" font-size="${_f(size)}" fill="$color" text-anchor="middle"'
        '${bold ? ' font-weight="bold"' : ''}$rot>${_esc(t)}</text>');
  }

  // Suelo: ejes y zapatas
  final lo = Vec3(d.members.expand((m) => [m.a.x, m.b.x]).reduce(math.min), d.members.expand((m) => [m.a.y, m.b.y]).reduce(math.min), 0);
  final hi = Vec3(d.members.expand((m) => [m.a.x, m.b.x]).reduce(math.max), d.members.expand((m) => [m.a.y, m.b.y]).reduce(math.max), 0);
  const dash = ' stroke-dasharray="8 4"';
  for (final x in d.frameX) {
    line(proj(Vec3(x, lo.y - 1, 0)), proj(Vec3(x, hi.y + 1, 0)), '#607D8B', 0.7, extra: '$dash stroke-opacity="0.33"');
  }
  for (final y in d.gridY) {
    line(proj(Vec3(lo.x - 1, y, 0)), proj(Vec3(hi.x + 1, y, 0)), '#607D8B', 0.7, extra: '$dash stroke-opacity="0.33"');
  }
  final fs = d.footingSize > 0 ? d.footingSize : 0.3;
  for (final f in d.footings) {
    poly([
      for (final c in [Vec3(-fs / 2, -fs / 2, 0), Vec3(fs / 2, -fs / 2, 0), Vec3(fs / 2, fs / 2, 0), Vec3(-fs / 2, fs / 2, 0)])
        proj(f + c)
    ], '#546E7A', 0.13);
  }
  final cxm = (lo.x + hi.x) / 2, cym = (lo.y + hi.y) / 2;
  final yNear = depth(Vec3(cxm, lo.y, 0)) > depth(Vec3(cxm, hi.y, 0)) ? lo.y - 1.4 : hi.y + 1.4;
  final xNear = depth(Vec3(lo.x, cym, 0)) > depth(Vec3(hi.x, cym, 0)) ? lo.x - 1.4 : hi.x + 1.4;
  void bubble(_P at, String name) {
    sb.write('<circle cx="${_f(at.x)}" cy="${_f(at.y)}" r="8" fill="#ffffff" stroke="#37474F" stroke-width="1"/>');
    text(name, at, size: 8.8, bold: true);
  }

  for (var i = 0; i < d.frameX.length; i++) {
    bubble(proj(Vec3(d.frameX[i], yNear, 0)), '${i + 1}');
  }
  for (var j = 0; j < d.gridY.length; j++) {
    bubble(proj(Vec3(xNear, d.gridY[j], 0)), String.fromCharCode(65 + j));
  }

  // Superficies en tono suave
  final surf = [...d.surfaces]..sort((a, b) => depth((a.a + a.c) * 0.5).compareTo(depth((b.a + b.c) * 0.5)));
  for (final s in surf) {
    final (c, o) = switch (s.kind) {
      SurfaceKind.roof => ('#90A4AE', 0.13),
      SurfaceKind.wall => ('#A1887F', 0.13),
      SurfaceKind.wood => ('#A1887F', 0.27),
      SurfaceKind.ground => ('#795548', 0.1),
      SurfaceKind.glass => ('#80DEEA', 0.2),
      SurfaceKind.mesh || SurfaceKind.grating => ('#78909C', 0.13),
      _ => ('#78909C', 0.2),
    };
    poly([proj(s.a), proj(s.b), proj(s.c), proj(s.d)], c, o);
  }

  // Barras de atrás hacia delante
  final ms = [...d.members]..sort((a, b) => depth((a.a + a.b) * 0.5).compareTo(depth((b.a + b.b) * 0.5)));
  final scaleW = sc / 40;
  for (final m in ms) {
    final w = math.max(1.0, math.min(7.0, m.profile.h / 1000 * sc * 0.8 + scaleW));
    line(proj(m.a), proj(m.b), roleHex(m.role), w, extra: ' stroke-linecap="round"');
  }
  if (labels) {
    final seen = <String>{};
    for (final m in ms.reversed) {
      if (m.role == MemberRole.baluster || !seen.add(m.mark)) continue;
      text(m.mark, proj((m.a + m.b) * 0.5), size: 10, bold: true, color: '#ffffff', bg: roleHex(m.role));
    }
  }

  // Cotas generales
  void dimLine(_P p1, _P p2, double off, String label) {
    final dd = p2 - p1;
    final len = dd.len;
    if (len < 4) return;
    final u = dd * (1 / len);
    final n = _P(-u.y, u.x);
    final a = p1 + n * off, b = p2 + n * off;
    const c = '#37474F';
    line(p1 + n * (off.sign * 3), a + n * (off.sign * 4), c, 0.8);
    line(p2 + n * (off.sign * 3), b + n * (off.sign * 4), c, 0.8);
    line(a, b, c, 0.8);
    final t = (u + n) * (4 / math.sqrt2);
    line(a - t, a + t, c, 1.4);
    line(b - t, b + t, c, 1.4);
    var ang = math.atan2(u.y, u.x);
    if (ang > math.pi / 2) ang -= math.pi;
    if (ang < -math.pi / 2) ang += math.pi;
    text(label, (a + b) * 0.5 + n * (off.sign * 7), size: 10, color: c, angle: ang);
  }

  final x1 = d.frameX.isEmpty ? hi.x : d.frameX.last;
  final x0 = d.frameX.isEmpty ? lo.x : d.frameX.first;
  final yMax = d.gridY.isEmpty ? hi.y : d.gridY.last;
  final yN = yNear < cym ? 0.0 : yMax;
  final xN = xNear < cxm ? 0.0 : x1;
  final ctr = proj(Vec3(cxm, cym, 0));
  void dim(Vec3 a, Vec3 b, String t) {
    final pa = proj(a), pb = proj(b);
    final mid = (pa + pb) * 0.5;
    final u = pb - pa;
    final n = _P(-u.y, u.x);
    final sign = ((mid - ctr).x * n.x + (mid - ctr).y * n.y) >= 0 ? 1.0 : -1.0;
    dimLine(pa, pb, 30 * sign, t);
  }

  if (x1 - x0 > 0.3) dim(Vec3(x0, yN, 0), Vec3(x1, yN, 0), '${_fmt(x1 - x0)} m');
  if (yMax > 0.3) dim(Vec3(xN, 0, 0), Vec3(xN, yMax, 0), '${_fmt(yMax)} m');
  final pz0 = proj(Vec3(xN, yN, 0)), pz1 = proj(Vec3(xN, yN, d.spec.height));
  dimLine(pz0, pz1, pz0.x < ctr.x ? 30 : -30, '${_fmt(d.spec.height)} m');
  sb.write('</svg>');
  return sb.toString();
}
