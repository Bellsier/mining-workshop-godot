// HUD LAB in the exported game (docs/art/hud-compass-lab.md), Chromium, model off.
//   SAVE_QA_WEB=<export dir> node hud-compass.cjs
// Desktop 960x540 (keyboard, mouse) and phone 568x320 (touch), small world and 1024. A destination is chosen on the
// map, the player walks where the blue needle points until it is reached. The trial makes no save store, and a normal
// save on the same origin stays byte for byte as it was.
const assert = require('node:assert/strict');
const { mkdirSync } = require('node:fs');
const path = require('node:path');
const { setTimeout: delay } = require('node:timers/promises');
const { chromium } = require('playwright');
const { serve, ready, untilSaved } = require('../visual/browser.cjs');
const store = require('./store.cjs');

const out = path.resolve(process.env.SAVE_QA_OUTPUT || 'results', 'hud-compass');
const look = page => page.evaluate(() => { window.__trial_compass(); return JSON.parse(window.__trial_compass_out); });
const middle = r => [r[0] + r[2] / 2, r[1] + r[3] / 2];
const turn = (a, b) => Math.abs(Math.atan2(Math.sin(a - b), Math.cos(a - b)));

async function until(page, test, message, timeout = 20000) {
  const end = Date.now() + timeout;
  let last;
  while (Date.now() < end) {
    last = await page.evaluate(() => typeof window.__trial_compass === 'function').catch(() => false) ? await look(page) : null;
    if (last && test(last)) return last;
    await delay(150);
  }
  throw new Error(message + ' ' + JSON.stringify(last));
}

async function open(browser, origin, query, viewport, touch) {
  const context = await browser.newContext({ viewport, isMobile: touch, hasTouch: touch, deviceScaleFactor: 1 });
  const page = await context.newPage();
  const errors = [];
  page.on('pageerror', e => errors.push(String(e)));
  await page.goto(origin + '/' + query);
  await ready(page);
  const press = async r => {
    assert.ok(r, 'the control is on screen');
    await (touch ? page.touchscreen.tap(...middle(r)) : page.mouse.click(...middle(r)));
    await delay(300);
  };
  return { context, page, errors, press };
}

function inside(r, viewport, what) {
  assert.ok(r && r[0] >= -1 && r[1] >= -1 && r[0] + r[2] <= viewport.width + 1 && r[1] + r[3] <= viewport.height + 1, `${what} on screen: ${r}`);
}

// Holds the arrow key(s) the blue needle points along, until the goal clears.
async function follow(page, timeout = 40000) {
  const end = Date.now() + timeout;
  let held = [];
  let s = await look(page);
  while (s.goal && Date.now() < end) {
    const x = Math.sin(s.needle), y = -Math.cos(s.needle), want = [];
    if (Math.abs(x) > 0.35) want.push(x > 0 ? 'KeyD' : 'KeyA');
    if (Math.abs(y) > 0.35) want.push(y > 0 ? 'KeyS' : 'KeyW');
    for (const k of held) if (!want.includes(k)) await page.keyboard.up(k);
    for (const k of want) if (!held.includes(k)) await page.keyboard.down(k);
    held = want;
    await delay(60);
    s = await look(page);
  }
  for (const k of held) await page.keyboard.up(k);
  return s;
}

async function main() {
  mkdirSync(out, { recursive: true });
  const server = await serve(path.resolve(process.env.SAVE_QA_WEB));
  const browser = await chromium.launch({ executablePath: process.env.CHROMIUM_EXECUTABLE,
    args: ['--use-angle=swiftshader', '--enable-unsafe-swiftshader'] });
  try {
    for (const world of ['small', '1024']) for (const touch of [false, true]) {
      const viewport = touch ? { width: 568, height: 320 } : { width: 960, height: 540 };
      const name = `${world}-${touch ? 'phone' : 'desktop'}`;
      const { context, page, errors, press } = await open(browser, server.origin, `?hud=lab&world=${world}`, viewport, touch);
      let s = await until(page, r => r.rects.map, 'the trial HUD is up');
      assert.equal(s.persistence, false);
      assert.equal(s.world, world === '1024' ? 1024 : 0);
      assert.equal(s.minimap, false, 'no minimap');
      assert.deepEqual([s.north, s.extend, s.goal], [0, 0, ''], 'red north only');
      for (const k of ['compass', 'bag', 'map', 'torch']) inside(s.rects[k], viewport, k);
      assert.ok(s.rects.compass[0] > viewport.width * 0.8 && s.rects.compass[1] < viewport.height * 0.1, 'compass top right');
      if (touch) assert.ok(s.rects.bag[0] >= viewport.width / 2 - 2, 'slots clear of the stick half: ' + s.rects.bag);
      await page.screenshot({ path: path.join(out, name + '-north.png') });

      // bag and torch slots
      await press(s.rects.bag);
      const tab = await page.evaluate(() => { window.__trial_hud('view'); return JSON.parse(window.__trial_hud_out).tab; });
      assert.equal(tab, 0, 'the bag opens');
      const close = await page.evaluate(() => { window.__trial_hud('close'); return JSON.parse(window.__trial_hud_out); });
      await press(close);

      // choose the coal vein on the map, clear it, choose it again in the list
      const coal = 'mine:mine_start_coal';
      s = await look(page);
      await press(s.rects.map);
      s = await until(page, r => r.map_open, 'the map opens');
      for (const k of ['chart', 'close', 'clear']) inside(s.rects[k], viewport, k);
      await page.screenshot({ path: path.join(out, name + '-map.png') });
      await press(s.rows[coal]);
      s = await until(page, r => r.goal === coal, 'the vein is chosen');
      await press(s.rects.clear);
      s = await until(page, r => r.goal === '' && r.extend === 0, 'cleared and folded');
      await press(s.rows[coal]);
      s = await until(page, r => r.goal === coal, 'chosen again');
      await press(s.rects.close);
      s = await until(page, r => !r.map_open && r.extend === 1 && turn(r.needle, r.bearing) < 0.05, 'the blue needle is out and settled');
      const target = s.targets.find(t => t.id === coal);
      assert.ok(turn(s.needle, Math.atan2(target.x - s.player[0], s.player[1] - target.y)) < 0.06, 'it points at the vein');
      assert.equal(s.north, 0);
      await page.screenshot({ path: path.join(out, name + '-goal.png') });

      if (touch) {
        // the stick (left half) walks; a press on a slot does not
        const cdp = await context.newCDPSession(page);
        const at = { x: 90, y: 230 };
        await cdp.send('Input.dispatchTouchEvent', { type: 'touchStart', touchPoints: [at] });
        await cdp.send('Input.dispatchTouchEvent', { type: 'touchMove', touchPoints: [{ x: 130, y: 230 }] });
        await delay(700);
        await cdp.send('Input.dispatchTouchEvent', { type: 'touchEnd', touchPoints: [] });
        const after = await look(page);
        assert.ok(after.player[0] > s.player[0] + 0.5, 'the stick walks east: ' + [s.player, after.player]);
        s = await until(page, r => turn(r.needle, r.bearing) < 0.05, 'the needle follows the walk');
      } else {
        s = await look(page);
        // step out from under the workshop first, then go where the needle points
        await page.keyboard.down('KeyS'); await delay(350); await page.keyboard.up('KeyS');
        await page.keyboard.down('KeyA'); await delay(700); await page.keyboard.up('KeyA');
        s = await follow(page);
        assert.equal(s.goal, '', 'the needle led to the vein: ' + JSON.stringify(s.player));
        assert.ok(Math.hypot(s.player[0] - target.x, s.player[1] - target.y) < 1.3, 'at the vein');
        s = await until(page, r => r.extend === 0 && r.caption === '', 'arrival folds the needle');
        await page.screenshot({ path: path.join(out, name + '-arrived.png') });
        await page.keyboard.press('KeyM');
        await until(page, r => r.map_open, 'M opens the map');
        await page.keyboard.press('Escape');
        await until(page, r => !r.map_open, 'Esc closes it');
      }
      // The engine's own file system store (/userfs) may exist; the game's save store must not.
      const stores = await page.evaluate(async () => (await indexedDB.databases()).map(d => d.name));
      assert.ok(!stores.includes('mining-workshop-godot'), 'no game save store: ' + stores);
      const keys = await page.evaluate(() => Object.keys(localStorage));
      assert.ok(!keys.some(k => /mining|workshop|slot/i.test(k)), 'no save in localStorage: ' + keys);
      assert.deepEqual(errors, []);
      await context.close();
      console.log('PASS ' + name);
    }
    // A normal game's save on this origin is not touched by the trial.
    const { context, page } = await open(browser, server.origin, '', { width: 960, height: 540 }, false);
    await untilSaved(page, s => s.world, 'the normal game saves');
    assert.equal(await page.evaluate(() => typeof window.__trial_compass), 'undefined', 'the normal game has no trial HUD');
    await page.goto(server.origin + '/__qa_fixture');
    const before = JSON.stringify(await store.read(page));
    await page.goto(server.origin + '/?hud=lab&world=1024');
    await ready(page);
    await delay(6000);
    await page.goto(server.origin + '/__qa_fixture');
    assert.equal(JSON.stringify(await store.read(page)), before, 'slot:main unchanged');
    await context.close();
    console.log('HUD COMPASS WEB PASS');
  } finally {
    await browser.close();
    server.close();
  }
}

main().catch(e => { console.error(e); process.exit(1); });
