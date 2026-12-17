// Cara viva del avatar: parpadeo y labios sobre la imagen fija, la misma
// deformación que Infinito Avatares 1.12.0.a (avatar_face.go: blinkEye y
// openMouth; gui/index.html: lfEye y lfMouth). Dart puro, sobre un búfer RGBA
// cuadrado de [size] píxeles, para poder probarlo sin pantalla.
import 'dart:math' as math;
import 'dart:typed_data';

import 'avatar_motion.dart' show smoothstep;
import 'avatar_pack.dart' show FaceMarks;

/// Lado del cuadrado en que se deforma la cara (como `LF.S` de Infinito).
const faceSize = 256;

void _sample(Uint8List p, int s, double fx, double fy, List<double> o) {
  final x0 = fx.floor(), y0 = fy.floor();
  final ax = fx - x0, ay = fy - y0;
  o[0] = o[1] = o[2] = o[3] = 0;
  for (var q = 0; q < 4; q++) {
    final dx = q & 1, dy = q >> 1;
    final w = (dx == 1 ? ax : 1 - ax) * (dy == 1 ? ay : 1 - ay);
    final x = x0 + dx, y = y0 + dy;
    if (x < 0 || y < 0 || x >= s || y >= s) continue;
    final i = (y * s + x) * 4;
    o[0] += p[i] * w;
    o[1] += p[i + 1] * w;
    o[2] += p[i + 2] * w;
    o[3] += p[i + 3] * w;
  }
}

void _put(Uint8List d, int i, double r, double g, double b, double a) {
  d[i] = r.round().clamp(0, 255);
  d[i + 1] = g.round().clamp(0, 255);
  d[i + 2] = b.round().clamp(0, 255);
  d[i + 3] = a.round().clamp(0, 255);
}

void _mix(Uint8List d, int s, int x, int y, double r, double g, double b, double a, double k) {
  if (k <= 0) return;
  final i = (y * s + x) * 4;
  _put(d, i, d[i] + (r - d[i]) * k, d[i + 1] + (g - d[i + 1]) * k, d[i + 2] + (b - d[i + 2]) * k, d[i + 3] + (a - d[i + 3]) * k);
}

/// Cierra el ojo de centro ([cx], [cy]) hasta [open] (1 = abierto): estira la
/// piel del párpado hacia abajo, la oscurece un poco y dibuja las pestañas.
void blinkEye(Uint8List d, Uint8List p, int s, double cx, double cy, double iod, double open) {
  final ew = .26 * iod, eh = .115 * iod, up = .35 * eh;
  final o = List<double>.filled(4, 0);
  for (var x = (cx - ew - 1).floor(); x <= cx + ew + 1; x++) {
    if (x < 0 || x >= s) continue;
    final u = (x + .5 - cx) / ew;
    if (u.abs() >= 1) continue;
    final pr = math.sqrt(1 - u * u);
    final top = cy - eh * pr, bot = cy + eh * .75 * pr;
    final lid = top + (1 - open) * (bot - top), a0 = top - up;
    final edge = smoothstep(1, .7, u.abs());
    for (var y = a0.floor(); y <= lid + 2; y++) {
      if (y < 0 || y >= s) continue;
      final fy = y + .5;
      if (fy > lid + 1) break;
      _sample(p, s, x.toDouble(), a0 + (fy - a0) * (top - a0) / math.max(1, lid - a0) - .5, o);
      final sh = 1 - .18 * smoothstep(top - up * .3, lid, fy) * (1 - open);
      _mix(d, s, x, y, o[0] * sh, o[1] * sh, o[2] * sh, o[3], edge * (1 - smoothstep(lid - .3, lid + 1, fy)));
      if (open < .8) {
        _mix(d, s, x, y, o[0] * .2, o[1] * .18, o[2] * .18, o[3],
            (1 - smoothstep(0, math.max(1, .035 * iod), (fy - lid).abs())) * edge * smoothstep(.8, .3, open) * .8);
      }
    }
  }
}

/// Abre la boca de centro ([mx], [my]) hasta [m] (0..1): baja el labio
/// inferior y la mandíbula, sube un poco el superior y pinta el hueco (con
/// dientes si se abre mucho).
void openMouth(Uint8List d, Uint8List p, int s, double mx, double my, double iod, double m) {
  final mw = .32 * iod, drop = m * .17 * iod, lift = m * .04 * iod, reach = 1.1 * iod;
  final o = List<double>.filled(4, 0);
  for (var x = (mx - mw * 1.9).floor(); x <= mx + mw * 1.9; x++) {
    if (x < 0 || x >= s) continue;
    final u = (x + .5 - mx) / mw, au = u.abs();
    final lip = au < 1 ? math.pow(1 - u * u, .8).toDouble() : 0.0;
    final jaw = smoothstep(1.9, .8, au);
    final cav = drop * .7 * lip, low = cav + drop * .3 * jaw, upm = lift * lip;
    for (var y = (my - .3 * iod).floor(); y <= my + reach; y++) {
      if (y < 0 || y >= s) continue;
      final fy = y + .5, i = (y * s + x) * 4;
      double sy;
      if (fy < my) {
        if (upm <= 0) continue;
        sy = math.min(my, fy + upm * (1 - smoothstep(0, .3 * iod, my - fy)));
      } else if (cav > .5 && fy < my + cav) {
        final t = (fy - my) / cav;
        double r = 26, g = 12, b = 13;
        if (m > .45 && t < .28 && au < .6) {
          final k = smoothstep(.28, .1, t) * smoothstep(.6, .3, au) * .45;
          r += (225 - r) * k;
          g += (220 - g) * k;
          b += (215 - b) * k;
        }
        _sample(p, s, x.toDouble(), t > .5 ? my + .5 : my - .5, o);
        _put(d, i, o[0], o[1], o[2], o[3]);
        _mix(d, s, x, y, r, g, b, o[3], smoothstep(0, .2, lip) * smoothstep(0, .08, t) * smoothstep(1, .85, t));
        continue;
      } else {
        sy = math.max(my, fy - low * (1 - smoothstep(0, reach, fy - my - low)));
        if (sy == fy) continue;
      }
      _sample(p, s, x.toDouble(), sy - .5, o);
      _put(d, i, o[0], o[1], o[2], o[3]);
    }
  }
}

/// Fotograma de la cara: copia [base] (RGBA de [s]×[s]) con los ojos abiertos
/// hasta [open] y la boca abierta [mouth].
Uint8List faceFrame(Uint8List base, int s, FaceMarks f, double open, double mouth) {
  final d = Uint8List.fromList(base);
  final iod = f.iod * s;
  if (open < .98) {
    blinkEye(d, base, s, f.lx * s, f.ly * s, iod, open);
    blinkEye(d, base, s, f.rx * s, f.ry * s, iod, open);
  }
  if (mouth > .02) openMouth(d, base, s, f.mx * s, f.my * s, iod, mouth);
  return d;
}
