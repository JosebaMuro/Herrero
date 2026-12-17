// Genera todos los iconos de Herrero (Android, iOS, Windows, Linux y la app)
// a partir de assets/branding/hefesto.svg. Uso: node scripts/iconos_hefesto.js
// Necesita Playwright con Chromium e ImageMagick (convert) para el .ico.
const { chromium } = require('playwright');
const fs = require('fs');
const path = require('path');
const { execFileSync } = require('child_process');

const root = path.resolve(__dirname, '..');
const src = fs.readFileSync(path.join(root, 'assets/branding/hefesto.svg'), 'utf8');
const art = src.slice(src.indexOf('<!--ART-->'), src.indexOf('<!--/ART-->'));
const bgRects = src.match(/<rect x="0" y="0"[^>]*\/>/g).join('\n');

// mode: full (fondo + dibujo), round (redondo, dibujo algo más pequeño), bg (solo fondo), fg (solo dibujo, reducido a la zona segura del icono adaptable)
function svg(mode, rx, size) {
  let body = src.replace(/__RX__/g, rx).replace('width="1024" height="1024"', `width="${size}" height="${size}"`);
  if (mode === 'bg') body = body.replace(art, '');
  if (mode === 'round') body = body.replace(art, `<g transform="translate(512 512) scale(0.82) translate(-512 -512)">${art}</g>`);
  if (mode === 'fg') {
    body = body.replace(bgRects.replace(/__RX__/g, rx), '')
      .replace(art, `<g transform="translate(512 512) scale(0.6) translate(-512 -512)">${art}</g>`);
  }
  return body;
}

(async () => {
  const browser = await chromium.launch();
  const page = await browser.newPage();
  async function png(out, size, { mode = 'full', rx = 0.195, opaque = false } = {}) {
    await page.setViewportSize({ width: size, height: size });
    await page.setContent(`<html><body style="margin:0;background:transparent">${svg(mode, Math.round(1024 * rx), size)}</body></html>`);
    fs.mkdirSync(path.dirname(out), { recursive: true });
    await page.screenshot({ path: out, omitBackground: !opaque, clip: { x: 0, y: 0, width: size, height: size } });
    if (opaque) execFileSync('convert', [out, '-background', '#0E0907', '-alpha', 'remove', '-alpha', 'off', out]);
  }

  // Android: icono clásico (redondeado) y adaptable (fondo + primer plano, 108 dp).
  const dens = { mdpi: 1, hdpi: 1.5, xhdpi: 2, xxhdpi: 3, xxxhdpi: 4 };
  const res = path.join(root, 'android/app/src/main/res');
  for (const [d, k] of Object.entries(dens)) {
    await png(`${res}/mipmap-${d}/ic_launcher.png`, 48 * k);
    await png(`${res}/mipmap-${d}/ic_launcher_round.png`, 48 * k, { mode: 'round', rx: 0.5 });
    await png(`${res}/mipmap-${d}/ic_launcher_background.png`, 108 * k, { mode: 'bg', rx: 0 });
    await png(`${res}/mipmap-${d}/ic_launcher_foreground.png`, 108 * k, { mode: 'fg', rx: 0 });
  }

  // iOS: cuadrado y opaco (el sistema redondea las esquinas).
  const ios = path.join(root, 'ios/Runner/Assets.xcassets/AppIcon.appiconset');
  for (const im of JSON.parse(fs.readFileSync(`${ios}/Contents.json`, 'utf8')).images) {
    const px = Math.round(parseFloat(im.size) * parseInt(im.scale));
    await png(`${ios}/${im.filename}`, px, { rx: 0, opaque: true });
  }

  // Linux (.deb, .AppImage) y la propia app (Acerca de).
  await png(path.join(root, 'assets/branding/hefesto-512.png'), 512);

  // Windows: .ico con varios tamaños.
  const tmp = fs.mkdtempSync('/tmp/hefesto-ico-');
  const sizes = [16, 24, 32, 48, 64, 128, 256];
  for (const s of sizes) await png(`${tmp}/${s}.png`, s, { rx: s <= 24 ? 0.14 : 0.195 });
  execFileSync('convert', [...sizes.map((s) => `${tmp}/${s}.png`), path.join(root, 'windows/runner/resources/app_icon.ico')]);
  fs.rmSync(tmp, { recursive: true });

  await browser.close();
})();
