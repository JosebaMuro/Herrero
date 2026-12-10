import 'dart:math' as math;
import 'dart:typed_data';

/// Guarda de fidelidad de la foto IA.
///
/// La foto debe ganar realismo sin cambiar nada de lo dibujado: ni la geometría,
/// ni las proporciones, ni el número de piezas, ni su posición. Para eso la foto
/// se monta en tres partes:
///
/// 1. **Fondo**: se quita la estructura del render ([removeStructure]) y la IA
///    genera un entorno fotográfico a partir de ese fondo vacío, con un prompt que
///    no habla de la estructura. Así no puede inventar otra barandilla ni mover
///    pilares: no hay ninguna que copiar.
/// 2. **Sombras**: las sombras que la estructura proyecta en el render se pasan al
///    fondo generado ([shadowRatio]).
/// 3. **Estructura**: se pega encima la del render, píxel a píxel, con su máscara
///    exacta ([composite]); después un paso suave de la IA unifica luz y color, y
///    [guard] devuelve la forma del render: de la pasada de la IA solo se queda la
///    luz y el color (baja frecuencia); los bordes y detalles son los del render.
///
/// [checkFidelity] mide al final que los bordes de la estructura siguen donde
/// estaban y que el suelo bajo la estructura no ha cambiado de sitio.
///
/// Las imágenes son RGB entrelazado (size x size x 3) en Float32 0..255, salvo
/// donde se dice RGBA en Uint8.

/// RGBA Uint8 → RGB Float32.
Float32List rgbOf(Uint8List rgba) {
  final n = rgba.length ~/ 4;
  final out = Float32List(n * 3);
  for (var i = 0; i < n; i++) {
    out[i * 3] = rgba[i * 4].toDouble();
    out[i * 3 + 1] = rgba[i * 4 + 1].toDouble();
    out[i * 3 + 2] = rgba[i * 4 + 2].toDouble();
  }
  return out;
}

/// RGB Float32 → RGBA Uint8 opaco.
Uint8List rgbaOf(Float32List rgb) {
  final n = rgb.length ~/ 3;
  final out = Uint8List(n * 4);
  for (var i = 0; i < n; i++) {
    out[i * 4] = rgb[i * 3].round().clamp(0, 255);
    out[i * 4 + 1] = rgb[i * 3 + 1].round().clamp(0, 255);
    out[i * 4 + 2] = rgb[i * 3 + 2].round().clamp(0, 255);
    out[i * 4 + 3] = 255;
  }
  return out;
}

/// Desenfoque de caja separable aplicado tres veces (≈ gaussiano de σ ≈ r),
/// con los bordes repetidos.
Float32List blur(Float32List img, int w, int h, int ch, int r) {
  if (r <= 0) return Float32List.fromList(img);
  var a = Float32List.fromList(img);
  var b = Float32List(img.length);
  final k = 1 / (2 * r + 1);
  for (var pass = 0; pass < 3; pass++) {
    // horizontal a → b
    for (var y = 0; y < h; y++) {
      final row = y * w;
      for (var c = 0; c < ch; c++) {
        var s = 0.0;
        for (var i = -r; i <= r; i++) {
          s += a[(row + math.min<int>(math.max<int>(i, 0), w - 1)) * ch + c];
        }
        for (var x = 0; x < w; x++) {
          b[(row + x) * ch + c] = s * k;
          s += a[(row + math.min<int>(x + r + 1, w - 1)) * ch + c] - a[(row + math.max<int>(x - r, 0)) * ch + c];
        }
      }
    }
    // vertical b → a
    for (var x = 0; x < w; x++) {
      for (var c = 0; c < ch; c++) {
        var s = 0.0;
        for (var i = -r; i <= r; i++) {
          s += b[(math.min(math.max(i, 0), h - 1) * w + x) * ch + c];
        }
        for (var y = 0; y < h; y++) {
          a[(y * w + x) * ch + c] = s * k;
          s += b[(math.min(y + r + 1, h - 1) * w + x) * ch + c] - b[(math.max(y - r, 0) * w + x) * ch + c];
        }
      }
    }
  }
  return a;
}

/// Dilatación de la máscara con una ventana cuadrada de lado 2r+1.
Uint8List dilate(Uint8List m, int w, int h, int r) {
  if (r <= 0) return Uint8List.fromList(m);
  final t = Uint8List(m.length);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      var v = 0;
      for (var i = math.max(0, x - r); i <= math.min(w - 1, x + r) && v < 255; i++) {
        if (m[y * w + i] > v) v = m[y * w + i];
      }
      t[y * w + x] = v;
    }
  }
  final out = Uint8List(m.length);
  for (var x = 0; x < w; x++) {
    for (var y = 0; y < h; y++) {
      var v = 0;
      for (var j = math.max(0, y - r); j <= math.min(h - 1, y + r) && v < 255; j++) {
        if (t[j * w + x] > v) v = t[j * w + x];
      }
      out[y * w + x] = v;
    }
  }
  return out;
}

/// Rellena los píxeles con peso 0 a partir de los vecinos (pirámide push-pull).
/// [weight] 0..1 por píxel.
Float32List pushPull(Float32List img, Float32List weight, int w, int h, int ch) {
  if (w <= 1 || h <= 1) return Float32List.fromList(img);
  final w2 = w ~/ 2, h2 = h ~/ 2;
  final low = Float32List(w2 * h2 * ch);
  final lw = Float32List(w2 * h2);
  for (var y = 0; y < h2; y++) {
    for (var x = 0; x < w2; x++) {
      var ws = 0.0;
      final acc = List<double>.filled(ch, 0);
      for (var dy = 0; dy < 2; dy++) {
        for (var dx = 0; dx < 2; dx++) {
          final p = (2 * y + dy) * w + 2 * x + dx;
          final q = weight[p];
          ws += q;
          for (var c = 0; c < ch; c++) {
            acc[c] += img[p * ch + c] * q;
          }
        }
      }
      final o = y * w2 + x;
      lw[o] = math.min(1, ws);
      if (ws > 0) {
        for (var c = 0; c < ch; c++) {
          low[o * ch + c] = acc[c] / ws;
        }
      }
    }
  }
  final filled = pushPull(low, lw, w2, h2, ch);
  final out = Float32List(img.length);
  for (var y = 0; y < h; y++) {
    final ly = math.min(y ~/ 2, h2 - 1);
    for (var x = 0; x < w; x++) {
      final lx = math.min(x ~/ 2, w2 - 1);
      final p = y * w + x;
      final q = weight[p];
      for (var c = 0; c < ch; c++) {
        out[p * ch + c] = img[p * ch + c] * q + filled[(ly * w2 + lx) * ch + c] * (1 - q);
      }
    }
  }
  return out;
}

/// Render sin la estructura: los píxeles de la estructura (máscara dilatada 1 px,
/// para no dejar el borde antialias) se rellenan con el fondo de alrededor. Las
/// sombras que proyecta, que son fondo, se quedan.
Float32List removeStructure(Float32List rgb, Uint8List mask, int size) {
  final hard = dilate(mask, size, size, 1);
  final wgt = Float32List(size * size);
  for (var i = 0; i < wgt.length; i++) {
    wgt[i] = hard[i] > 0 ? 0 : 1;
  }
  return pushPull(rgb, wgt, size, size, 3);
}

/// Cuánto oscurece la sombra cada píxel del fondo del render (0,25..1): luminancia
/// del píxel frente a la de su entorno iluminado. [bg] es el render sin estructura.
Float32List shadowRatio(Float32List bg, int size) {
  final n = size * size;
  final lum = Float32List(n);
  for (var i = 0; i < n; i++) {
    lum[i] = (bg[i * 3] + bg[i * 3 + 1] + bg[i * 3 + 2]) / 3;
  }
  // máximo local amplio (≈ 25 px): lo iluminado de alrededor
  var mx = Float32List.fromList(lum);
  for (var it = 0; it < 4; it++) {
    final t = Float32List(n);
    for (var y = 0; y < size; y++) {
      for (var x = 0; x < size; x++) {
        var v = mx[y * size + x];
        for (final (dx, dy) in const [(-3, 0), (3, 0), (0, -3), (0, 3)]) {
          final xx = (x + dx).clamp(0, size - 1), yy = (y + dy).clamp(0, size - 1);
          v = math.max(v, mx[yy * size + xx]);
        }
        t[y * size + x] = v;
      }
    }
    mx = t;
  }
  final lit = Float32List(n);
  for (var i = 0; i < n; i++) {
    lit[i] = lum[i] > 0.9 * mx[i] ? 1 : 0;
  }
  final l0 = pushPull(lum, lit, size, size, 1);
  final r = Float32List(n);
  for (var i = 0; i < n; i++) {
    r[i] = (lum[i] / math.max(l0[i], 1)).clamp(0.25, 1.0);
  }
  return r; // sin desenfocar: las sombras de los barrotes tienen 1–2 px
}

/// Baja frecuencia de [img] calculada por separado a cada lado de la silueta:
/// la estructura solo promedia con estructura y el fondo con fondo, así el color
/// de uno no se corre al otro y el borde queda donde dice la máscara.
Float32List _sidedBlur(Float32List img, Float32List alpha, int size, int r) {
  final n = size * size;
  final a3 = Float32List(n * 3), b3 = Float32List(n * 3);
  final wa = Float32List(n), wb = Float32List(n);
  for (var i = 0; i < n; i++) {
    final a = alpha[i];
    wa[i] = a;
    wb[i] = 1 - a;
    for (var c = 0; c < 3; c++) {
      a3[i * 3 + c] = img[i * 3 + c] * a;
      b3[i * 3 + c] = img[i * 3 + c] * (1 - a);
    }
  }
  final ba = blur(a3, size, size, 3, r), bb = blur(b3, size, size, 3, r);
  final bwa = blur(wa, size, size, 1, r), bwb = blur(wb, size, size, 1, r);
  final out = Float32List(n * 3);
  for (var i = 0; i < n; i++) {
    final a = alpha[i];
    for (var c = 0; c < 3; c++) {
      final s = bwa[i] > 1e-4 ? ba[i * 3 + c] / bwa[i] : img[i * 3 + c];
      final f = bwb[i] > 1e-4 ? bb[i * 3 + c] / bwb[i] : img[i * 3 + c];
      out[i * 3 + c] = s * a + f * (1 - a);
    }
  }
  return out;
}

/// Sombra exacta: el render con sombras frente al mismo render sin ellas (los
/// dos sin la estructura). 0,25..1 por píxel.
Float32List shadowBetween(Float32List lit, Float32List unshadowed) {
  final n = lit.length ~/ 3;
  final r = Float32List(n);
  for (var i = 0; i < n; i++) {
    final a = lit[i * 3] + lit[i * 3 + 1] + lit[i * 3 + 2];
    final b = unshadowed[i * 3] + unshadowed[i * 3 + 1] + unshadowed[i * 3 + 2];
    r[i] = b <= 3 ? 1 : (a / b).clamp(0.25, 1.0);
  }
  return r;
}

/// Grano y manchas suaves sobre el fondo vacío antes de dárselo a la IA: sobre
/// una losa de color liso la IA devuelve una losa lisa; con algo de textura de
/// partida la convierte en hormigón, césped o grava de verdad. Determinista.
Float32List seedTexture(Float32List rgb, int size, {int seed = 1, double fine = 10, double coarse = 14}) {
  final rnd = math.Random(seed);
  final n = size * size;
  final f = Float32List(n), c = Float32List(n);
  for (var i = 0; i < n; i++) {
    f[i] = rnd.nextDouble() * 2 - 1;
    c[i] = rnd.nextDouble() * 2 - 1;
  }
  final cb = blur(c, size, size, 1, 4);
  // el desenfoque reduce la amplitud: se normaliza
  var m = 1e-6;
  for (final v in cb) {
    m = math.max(m, v.abs());
  }
  final out = Float32List(rgb.length);
  for (var i = 0; i < n; i++) {
    // el cielo (azul claro dominante) apenas lleva grano: si no, sale con ruido
    final r = rgb[i * 3], g = rgb[i * 3 + 1], b = rgb[i * 3 + 2];
    final sky = b > r + 20 && b > g && b > 150;
    final d = (f[i] * fine + cb[i] / m * coarse) * (sky ? 0.15 : 1);
    for (var k = 0; k < 3; k++) {
      out[i * 3 + k] = (rgb[i * 3 + k] + d).clamp(0, 255);
    }
  }
  return out;
}

/// Fondo generado + sombras del render + estructura del render con su alfa exacto.
Float32List composite(Float32List render, Uint8List mask, Float32List background, Float32List shadow) {
  final n = mask.length;
  final out = Float32List(n * 3);
  for (var i = 0; i < n; i++) {
    final a = mask[i] / 255;
    final s = shadow[i];
    for (var c = 0; c < 3; c++) {
      out[i * 3 + c] = background[i * 3 + c] * s * (1 - a) + render[i * 3 + c] * a;
    }
  }
  return out;
}

/// Devuelve la forma del render tras la pasada de armonizado de la IA: alrededor
/// de la estructura (máscara dilatada [reach] px, con borde suave) se queda la
/// baja frecuencia de [harmonized] (luz, color, reflejos amplios) y la alta
/// frecuencia de [base] (bordes, perfiles, barrotes). Lejos de la estructura se
/// queda [base] tal cual, con la textura fotográfica del fondo generado. El cambio
/// de luz se limita a ±[maxShift] niveles para que una pasada que haya movido algo
/// no apague los bordes del render.
Float32List guard(Float32List base, Float32List harmonized, Uint8List mask, int size,
    {int radius = 2, int reach = 6, double maxShift = 40}) {
  final alpha = Float32List(size * size);
  for (var i = 0; i < alpha.length; i++) {
    alpha[i] = mask[i] / 255;
  }
  final lfH = _sidedBlur(harmonized, alpha, size, radius);
  final lfB = _sidedBlur(base, alpha, size, radius);
  final near8 = dilate(mask, size, size, reach);
  final nearF = Float32List(size * size);
  for (var i = 0; i < nearF.length; i++) {
    nearF[i] = near8[i] / 255;
  }
  final near = blur(nearF, size, size, 1, 2);
  final out = Float32List(base.length);
  for (var i = 0; i < near.length; i++) {
    final k = near[i];
    for (var c = 0; c < 3; c++) {
      final j = i * 3 + c;
      // la IA puede cambiar luz y color, pero sin borrar el contraste del render
      final inner = base[j] + (lfH[j] - lfB[j]).clamp(-maxShift, maxShift);
      out[j] = (inner * k + base[j] * (1 - k)).clamp(0, 255);
    }
  }
  return out;
}

/// Resultado de la comprobación final.
class FidelityReport {
  /// Parte de la estructura que casa con el render salvo un cambio de luz (0..1).
  final double structure;

  /// Diferencia media de color/luz en el suelo pegado a la estructura (0..255):
  /// si es grande, la IA ha movido la losa o el terreno de debajo.
  final double contact;
  const FidelityReport(this.structure, this.contact);

  /// Umbrales: los bordes deben coincidir casi del todo y el suelo bajo la
  /// estructura seguir en su sitio.
  bool get ok => structure >= 0.9 && contact <= 45;

  @override
  String toString() =>
      'estructura ${(structure * 100).toStringAsFixed(0)} % · contacto ${contact.toStringAsFixed(0)}';
}

double _lum(Float32List rgb, int i) => 0.299 * rgb[i * 3] + 0.587 * rgb[i * 3 + 1] + 0.114 * rgb[i * 3 + 2];

/// Compara la foto con el render. Estructura: en los píxeles que son de lleno
/// estructura (alfa ≥ 200), la foto debe seguir el dibujo del render salvo un
/// cambio de luz común (ajuste lineal); si una pieza se mueve, falta o sobra, ahí
/// aparece fondo y el píxel no casa. Contacto: el suelo pegado a la estructura no
/// debe cambiar de sitio.
FidelityReport checkFidelity(Float32List render, Uint8List mask, Float32List photo, int size) {
  var n = 0;
  var sx = 0.0, sy = 0.0, sxx = 0.0, sxy = 0.0;
  for (var i = 0; i < mask.length; i++) {
    if (mask[i] < 200) continue;
    final x = _lum(render, i), y = _lum(photo, i);
    sx += x;
    sy += y;
    sxx += x * x;
    sxy += x * y;
    n++;
  }
  double structure = 1;
  if (n > 0) {
    final den = n * sxx - sx * sx;
    var a = den.abs() < 1e-6 ? 1.0 : (n * sxy - sx * sy) / den;
    a = a.clamp(0.5, 1.5); // un cambio de luz, no un negativo ni un borrado
    final b = (sy - a * sx) / n;
    var good = 0;
    for (var i = 0; i < mask.length; i++) {
      if (mask[i] < 200) continue;
      if ((_lum(photo, i) - (a * _lum(render, i) + b)).abs() < 28) good++;
    }
    structure = good / n;
  }
  // suelo pegado a la estructura: anillo entre 3 y 10 px
  final inner = dilate(mask, size, size, 3), outer = dilate(mask, size, size, 10);
  final br = blur(render, size, size, 3, 4), bp = blur(photo, size, size, 3, 4);
  var sum = 0.0;
  var ring = 0;
  for (var i = 0; i < inner.length; i++) {
    if (outer[i] == 0 || inner[i] > 0) continue;
    sum += ((br[i * 3] - bp[i * 3]).abs() + (br[i * 3 + 1] - bp[i * 3 + 1]).abs() + (br[i * 3 + 2] - bp[i * 3 + 2]).abs()) / 3;
    ring++;
  }
  return FidelityReport(structure, ring == 0 ? 0 : sum / ring);
}

/// Último paso de la foto fiel: guarda sobre la pasada de armonizado y
/// comprobación. Si aun así los bordes no coinciden (la pasada movió piezas), se
/// devuelve la composición sin armonizar, que tiene la estructura exacta.
(Float32List, FidelityReport) finishFaithful(
    Float32List render, Uint8List mask, Float32List comp, Float32List harmonized, int size) {
  // los radios están pensados para 512 px: a 768–1024 px (SANA) crecen con la imagen
  final k = size / 512;
  final out = k <= 1 ? guard(comp, harmonized, mask, size) : guard(comp, harmonized, mask, size, radius: (2 * k).round(), reach: (6 * k).round());
  final rep = checkFidelity(render, mask, out, size);
  if (rep.ok) return (out, rep);
  return (comp, checkFidelity(render, mask, comp, size));
}

/// Foto fiel a partir de una imagen editada fuera del dispositivo (endpoint con
/// `/images/edits`): el servicio puede haber redibujado la estructura un poco
/// movida, así que alrededor de ella ([reach] px) el fondo se rellena desde fuera
/// (con las sombras del render), la estructura se pega exacta y de la imagen
/// remota solo se toma la luz. Devuelve null si el suelo bajo la estructura ya
/// no coincide con el render (el servicio ha cambiado el encuadre).
(Float32List, FidelityReport)? faithfulFromEdit(Float32List render, Uint8List mask, Float32List edited, int size,
    {int reach = 4}) {
  final band = dilate(mask, size, size, reach);
  final wgt = Float32List(size * size);
  for (var i = 0; i < wgt.length; i++) {
    wgt[i] = band[i] > 0 ? 0 : 1;
  }
  final bg = pushPull(edited, wgt, size, size, 3);
  final shadow = shadowRatio(removeStructure(render, mask, size), size);
  for (var i = 0; i < shadow.length; i++) {
    if (band[i] == 0) shadow[i] = 1;
  }
  final comp = composite(render, mask, bg, shadow);
  if (checkFidelity(render, mask, comp, size).contact > 45) return null;
  return finishFaithful(render, mask, comp, edited, size);
}
