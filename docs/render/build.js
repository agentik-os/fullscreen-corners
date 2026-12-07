const { chromium } = require('playwright-core');
const fs = require('fs'), path = require('path');
const OUT = path.join(__dirname, '..');  // docs/
fs.mkdirSync(OUT, { recursive: true });
const here = __dirname;
const W = 2064, H = 1347, BAR = 54, NW = 185, NH = 32, R = 12, BZ = 14;
const pageSrc = s => 'file://' + path.join(here, `page-${s}.png`);

function wedgePath(r) {
  const k = 1.52866483 * r, f = v => (v * r).toFixed(4);
  return `M0,0 L${k.toFixed(4)},0 C${f(1.08849323)},0 ${f(0.86840689)},0 ${f(0.66993427)},${f(0.06549600)} ` +
    `L${f(0.63149399)},${f(0.07491100)} C${f(0.37282392)},${f(0.16905600)} ${f(0.16905600)},${f(0.37282392)} ${f(0.07491100)},${f(0.63149399)} ` +
    `L${f(0.06549600)},${f(0.66993427)} C0,${f(0.86840689)} 0,${f(1.08849323)} 0,${k.toFixed(4)} Z`;
}
// Physical display outline: same continuous curve for the glass corners.
function screen({ after, scheme = 'light' }) {
  const k = 1.52866483 * R;
  const wedge = `<svg width="${k}" height="${k}" viewBox="0 0 ${k} ${k}" style="position:absolute;top:${BAR}px;left:0"><path d="${wedgePath(R)}" fill="#000"/></svg>
  <svg width="${k}" height="${k}" viewBox="0 0 ${k} ${k}" style="position:absolute;top:${BAR}px;right:0;transform:scaleX(-1)"><path d="${wedgePath(R)}" fill="#000"/></svg>`;
  const menu = ['<b>Safari</b>', 'File', 'Edit', 'View', 'History', 'Bookmarks', 'Window', 'Help'].map(t => `<span>${t}</span>`).join('');
  return `<div class="device"><div class="screen">
    <div class="bar"><div class="menu">${menu}</div><div class="clock">Mon Dec 7&nbsp;&nbsp;9:41 PM</div></div>
    <div class="notch"></div>
    <img class="page" src="${pageSrc(scheme)}">
    ${after ? wedge : ''}
  </div></div>`;
}
const fonts = `<link href="https://fonts.googleapis.com/css2?family=Geist:wght@300;400&family=Geist+Mono:wght@400;500&family=Inter:wght@400;500&display=block" rel="stylesheet">`;
const deviceCss = `
.device{position:relative;width:${W + 2 * BZ}px;height:${H + 2 * BZ}px;padding:${BZ}px;box-sizing:border-box;background:#000;border-radius:${R + BZ}px;
  box-shadow:0 0 0 1.5px #9a9aa0, 0 0 0 3px #3a3a3e;}
.screen{position:relative;width:${W}px;height:${H}px;overflow:hidden;border-radius:${R}px;background:#000}
.bar{position:absolute;top:0;left:0;right:0;height:${BAR}px;background:#000;color:#f2f2f2;font:400 13px -apple-system,system-ui,sans-serif;display:flex;align-items:center;justify-content:space-between;padding:0 22px}
.menu span{margin-right:20px}.menu b{font-weight:700}
.notch{position:absolute;top:0;left:${(W - NW) / 2}px;width:${NW}px;height:${NH}px;background:#000;border-radius:0 0 16px 16px;box-shadow:0 0.5px 0 0.5px #1d1d20}
.page{position:absolute;top:${BAR}px;left:0;width:${W}px;height:${H - BAR}px;display:block}`;
const tokens = {
  light: { bg: '#F6F5F3', text: '#0B0B0C', body: '#4A4A4F', muted: '#76767E', hair: '#E6E5E3', signal: '#4F6BFF', surface: '#FFFFFF' },
  dark: { bg: '#0B0B0C', text: '#F6F5F3', body: '#C9C9CF', muted: '#9A9AA2', hair: '#2A2A2E', signal: '#7C92FF', surface: '#1C1C1F' },
};
const doc = (css, body) => `<!doctype html><html><head><meta charset="utf-8">${fonts}<style>*{margin:0}body{background:transparent}${deviceCss}${css}</style></head><body>${body}</body></html>`;

// Zoomed view of a region of the device. Region in device coords (pt incl. bezel).
function loupe({ after, x, y, w, h, s, scheme = 'light' }) {
  return `<div style="position:relative;width:${w * s}px;height:${h * s}px;overflow:hidden">
    <div style="position:absolute;left:0;top:0;transform-origin:0 0;transform:scale(${s}) translate(${-x}px,${-y}px)">${screen({ after, scheme })}</div></div>`;
}

(async () => {
  const b = await chromium.launch({ executablePath: '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome', headless: true });
  async function render(html, file, vw, vh, dsf, selector) {
    const ctx = await b.newContext({ viewport: { width: vw, height: vh }, deviceScaleFactor: dsf });
    const p = await ctx.newPage();
    const f = path.join(here, 'tmp.html'); fs.writeFileSync(f, html);
    await p.goto('file://' + f, { waitUntil: 'networkidle' });
    await p.evaluate(() => document.fonts.ready);
    await p.waitForTimeout(300);
    if (selector) await p.locator(selector).screenshot({ path: path.join(OUT, file), omitBackground: true });
    else await p.screenshot({ path: path.join(OUT, file) });
    await ctx.close(); console.log('wrote', file);
  }
  const DW = W + 2 * BZ, DH = H + 2 * BZ;
  // before / after: full device, light page; plus dark-page variants
  for (const scheme of ['light', 'dark']) {
    const suf = scheme === 'light' ? '' : '-dark';
    await render(doc('body{padding:4px}', screen({ after: false, scheme })), `before${suf}.png`, DW + 8, DH + 8, 2, '.device');
    await render(doc('body{padding:4px}', screen({ after: true, scheme })), `after${suf}.png`, DW + 8, DH + 8, 2, '.device');
  }
  // corner zoom
  for (const theme of ['light', 'dark']) {
    const t = tokens[theme];
    const S = 5, rx = 6, ry = 20, rw = 200, rh = 150;
    const panel = (after, label) => `<div class="col"><div class="lab">${label}</div>
      <div class="frame">${loupe({ after, x: rx, y: ry, w: rw, h: rh, s: S })}</div></div>`;
    const css = `body{background:${t.bg};width:2224px;height:1104px;box-sizing:border-box;padding:88px;font-family:'Geist Mono',monospace}
      .row{display:flex;gap:48px}.lab{font:500 22px 'Geist Mono';letter-spacing:.08em;color:${t.muted};margin-bottom:24px}
      .col:last-child .lab{color:${t.text}}
      .frame{border-radius:16px;overflow:hidden;box-shadow:0 0 0 1px ${t.hair}}
      .foot{margin-top:28px;font:400 20px 'Geist Mono';color:${t.muted};letter-spacing:.04em}`;
    const body = `<div class="row">${panel(false, 'BEFORE')}${panel(true, 'AFTER')}</div>
      <div class="foot">TOP-LEFT CORNER · 5× · CONTINUOUS CURVE, R = 12 PT</div>`;
    await render(doc(css, body), theme === 'light' ? 'corner-zoom.png' : 'corner-zoom-dark.png', 2224, 1104, 1);
  }
  // hero
  for (const theme of ['light', 'dark']) {
    const t = tokens[theme];
    const sw = 760, sc = sw / DW, sh = DH * sc, sx = 1480 - sw, sy = 900 - 120 - sh;
    const cx = sx + (BZ) * sc, cy = sy + (BZ + BAR) * sc;
    const L = 150, ls = 4.5, lx = cx - 40, ly = cy - L - 26;
    const cxDev = BZ + 8, cyDev = BZ + BAR + 8, half = L / ls / 2;
    const css = `body{background:${t.bg};width:1600px;height:900px;overflow:hidden;position:relative;font-family:Inter}
      .eyebrow{position:absolute;left:120px;top:120px;font:500 13px 'Geist Mono';letter-spacing:.08em;color:${t.muted}}
      h1{position:absolute;left:120px;top:262px;width:480px;font:300 60px/1.05 Geist;letter-spacing:-0.03em;color:${t.text}}
      p{position:absolute;left:120px;top:474px;width:440px;font:400 18px/1.55 Inter;letter-spacing:.01em;color:${t.body}}
      .foot{position:absolute;left:120px;bottom:120px;font:500 13px 'Geist Mono';letter-spacing:.08em;color:${t.muted}}
      .dev{position:absolute;left:${sx}px;top:${sy}px;transform-origin:0 0;transform:scale(${sc})}
      .loupe{position:absolute;left:${lx}px;top:${ly}px;width:${L}px;height:${L}px;border-radius:50%;overflow:hidden;box-shadow:0 0 0 2px ${t.signal},0 4px 16px rgba(0,0,0,.08);background:#000}
      .lcap{position:absolute;left:${lx + L + 20}px;top:${ly + L / 2 - 8}px;font:500 13px 'Geist Mono';letter-spacing:.08em;color:${t.muted}}
      svg.lead{position:absolute;left:0;top:0}`;
    const body = `<div class="eyebrow">FULLSCREEN CORNERS · MACOS</div>
      <h1>Rounded corners for full-screen apps</h1>
      <p>A free, invisible helper for MacBooks with a notch. Two tiny black corners, drawn with Apple's continuous curve, at 0.1% CPU.</p>
      <div class="foot">MIT LICENSE · MACOS 14+ · OPEN SOURCE</div>
      <div class="dev">${screen({ after: true })}</div>
      <svg class="lead" width="1600" height="900"><circle cx="${cx}" cy="${cy}" r="5" fill="none" stroke="${t.muted}" stroke-width="1"/>
        <line x1="${cx - 2}" y1="${cy - 4}" x2="${lx + L * 0.27}" y2="${ly + L * 0.94}" stroke="${t.muted}" stroke-width="1"/></svg>
      <div class="loupe">${loupe({ after: true, x: cxDev - half, y: cyDev - half, w: half * 2, h: half * 2, s: ls })}</div>
      <div class="lcap">R = 12 PT</div>`;
    await render(doc(css, body), `hero-${theme}.png`, 1600, 900, 1);
  }
  await b.close();
})();
