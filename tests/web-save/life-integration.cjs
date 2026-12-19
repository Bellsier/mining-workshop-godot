// LIFE INTEGRATION candidate in the exported game under ?astra=1 (the start village slice, which saves nothing),
// Chromium, model off:  node life-integration.cjs <export dir> [out dir]
// Desktop 960x540 (keyboard) and phone 568x320 (touch):
// - the village life props are drawn (window.__trial_hud "props") and stand clear of the HUD;
// - every building name drawn is inside the screen and clear of the top HUD corners ("names"); the ones moved
//   under their building are listed;
// - game time runs to 12:00, when the merchant walks from the plaza to the garden (half an hour, about 19 s; the
//   slice starts at 6:00 and an hour is 37.5 s): walk frames ("residents" walk) in more than one column while
//   moving, and the standing picture once arrived;
// - no page errors; frames per second.
// Screenshots go to the out dir. No save is read or written.
const path = require('node:path');
const fs = require('node:fs');
const { createServer } = require('node:http');
const { setTimeout: delay } = require('node:timers/promises');
const { chromium } = require('playwright');

const root = path.resolve(process.argv[2]);
const out = path.resolve(process.argv[3] || 'results/life-integration');
fs.mkdirSync(out, { recursive: true });
const hud = (page, command) => page.evaluate(c => { window.__trial_hud(c, ''); return JSON.parse(window.__trial_hud_out); }, command);
const checks = [];
function check(ok, what, details) {
  checks.push({ ok: !!ok, what });
  console.log((ok ? 'PASS ' : 'FAIL ') + what + (details === undefined ? '' : ' ' + JSON.stringify(details)));
}

async function run(browser, origin, w, h) {
  const phone = w < 700;
  const tag = phone ? 'phone' : 'PC';
  const ctx = await browser.newContext({ viewport: { width: w, height: h }, hasTouch: phone, isMobile: phone, deviceScaleFactor: 1 });
  const page = await ctx.newPage();
  const errors = [];
  page.on('pageerror', e => errors.push(String(e)));
  await page.goto(origin + '/?astra=1');
  await page.waitForFunction(() => window.__trial_scene === 'WorldMap', undefined, { timeout: 120000 });
  await delay(3000);
  const props = await hud(page, 'props');
  check(props.length >= 2 && props.some(p => p.id === 'life:herbLogs') && props.some(p => p.id === 'life:repairTray'),
    `${tag}: the workshop's life props are drawn`, props);
  check(props.every(p => p.y < h * 0.8), `${tag}: the props stand above the bottom HUD`, props.map(p => [p.id, Math.round(p.x), Math.round(p.y)]));
  await page.screenshot({ path: path.join(out, `props-${w}x${h}.png`) });
  const names = await hud(page, 'names');
  const inside = names.every(n => n.y - 9 * (h / 270) >= 0 && n.y <= h * 0.8);
  check(inside, `${tag}: every building name drawn is inside the screen`, names.map(n => [n.text, Math.round(n.x), Math.round(n.y), n.below]));
  const corner = names.filter(n => n.y < h * 0.23 && (n.x < w * 0.3 || n.x > w * 0.8));
  check(corner.length === 0, `${tag}: no name under the top HUD corners`, corner);
  // Let the day run until the merchant walks (12:00 is 225 s after 6:00).
  const frames = new Set();
  let shot = false;
  let stillAfter = false;
  const end = Date.now() + 290000;
  while (Date.now() < end) {
    const m = (await hud(page, 'residents')).find(r => r.id === 'merchant');
    if (m && m.walk && m.walk.row !== undefined) {
      frames.add(m.walk.row + ':' + m.walk.column);
      if (!shot) {
        // keep the merchant in view: the camera follows the player, so this only records what is on screen
        await page.screenshot({ path: path.join(out, `merchant-walk-${w}x${h}.png`) });
        shot = true;
      }
    } else if (m && frames.size > 0) {
      stillAfter = true;
      if (frames.size >= 3) break;
    }
    await delay(60);
  }
  const columns = new Set([...frames].map(f => f.split(':')[1]));
  check(frames.size > 0 && columns.size >= 2, `${tag}: the merchant walks with the sheet (row:column frames seen)`, [...frames]);
  check(stillAfter, `${tag}: and stands with the standing picture once still or out of the route`);
  const fps = await page.evaluate(() => new Promise(r => { let n = 0; const t0 = performance.now(); const f = () => { n++; if (performance.now() - t0 < 3000) requestAnimationFrame(f); else r(n / 3); }; requestAnimationFrame(f); }));
  check(errors.length === 0, `${tag}: no page errors`, errors);
  console.log(`${tag} fps ${fps.toFixed(1)}`);
  await ctx.close();
}

(async () => {
  const mime = { '.html': 'text/html', '.js': 'text/javascript', '.wasm': 'application/wasm', '.png': 'image/png' };
  const server = createServer((req, res) => {
    const route = new URL(req.url, 'http://x').pathname;
    const file = path.resolve(root, '.' + (route === '/' ? '/index.html' : route));
    fs.readFile(file, (err, b) => {
      if (err) { res.writeHead(404); res.end(); return; }
      res.setHeader('Content-Type', mime[path.extname(file)] || 'application/octet-stream');
      res.end(b);
    });
  });
  await new Promise(r => server.listen(0, '127.0.0.1', r));
  const origin = 'http://127.0.0.1:' + server.address().port;
  const browser = await chromium.launch({ executablePath: process.env.CHROMIUM_EXECUTABLE });
  try {
    await run(browser, origin, 960, 540);
    await run(browser, origin, 568, 320);
  } finally {
    await browser.close();
    server.close();
  }
  const failed = checks.filter(c => !c.ok).length;
  console.log(failed ? `LIFE INTEGRATION WEB FAIL ${failed}` : `LIFE INTEGRATION WEB PASS (${checks.length} checks)`);
  process.exit(failed ? 1 : 0);
})().catch(e => { console.error(e); process.exit(1); });
