// START VILLAGE SLICE in the exported game (docs/art/village-slice.md), Chromium, model off.
//   SAVE_QA_WEB=<export dir> node village-slice.cjs
// Desktop 960x540 with keyboard and mouse: choose the iron and the coal on the map, walk where the needle points,
// secure and mine with E, craft and sell steel at the workshop, go home, in and out. Phone 568x320 with touch: the
// same village, slots, map and stick. No save store is made and a normal save on this origin stays as it was.
const assert = require('node:assert/strict');
const { mkdirSync } = require('node:fs');
const path = require('node:path');
const { setTimeout: delay } = require('node:timers/promises');
const { chromium } = require('playwright');
const { serve, ready, untilSaved } = require('../visual/browser.cjs');
const store = require('./store.cjs');

const out = path.resolve(process.env.SAVE_QA_OUTPUT || 'results', 'village-slice');
const trial = process.env.ASTRA_QA === '1' ? '?astra=1' : '?slice=1';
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

const lab = page => page.evaluate(() => { window.__trial_lab(); return JSON.parse(window.__trial_lab_out); });
const hud = (page, command, argument = '') => page.evaluate(([c, a]) => { window.__trial_hud(c, a); return JSON.parse(window.__trial_hud_out); }, [command, argument]);
const scene = page => page.evaluate(() => window.__trial_scene);
const keysFor = (x, y) => [...(Math.abs(x) > 0.35 ? [x > 0 ? 'KeyD' : 'KeyA'] : []), ...(Math.abs(y) > 0.35 ? [y > 0 ? 'KeyS' : 'KeyW'] : [])];

// Walks where the blue needle points until it is stowed; steps aside for a moment when something is in the way.
async function follow(page, timeout = 60000) {
  const end = Date.now() + timeout;
  let held = [], last = null, still = 0, aside = 0, side = 1;
  const hold = async want => {
    for (const k of held) if (!want.includes(k)) await page.keyboard.up(k);
    for (const k of want) if (!held.includes(k)) await page.keyboard.down(k);
    held = want;
  };
  let s = await look(page);
  while (s.goal && Date.now() < end) {
    const x = Math.sin(s.bearing), y = -Math.cos(s.bearing);
    still = last && Math.hypot(s.player[0] - last[0], s.player[1] - last[1]) < 0.02 ? still + 1 : 0;
    last = s.player;
    if (still > 6) { aside = 12; side = -side; still = 0; }
    await hold(aside-- > 0 ? keysFor(-y * side, x * side) : keysFor(x, y));
    await delay(60);
    s = await look(page);
  }
  await hold([]);
  return s;
}

async function walkTo(page, x, y, reach = 0.35) {
  for (let i = 0; i < 60; i++) {
    const s = await look(page);
    const dx = x - s.player[0], dy = y - s.player[1];
    if (Math.hypot(dx, dy) < reach) return;
    const key = Math.abs(dx) > Math.abs(dy) ? (dx > 0 ? 'KeyD' : 'KeyA') : (dy > 0 ? 'KeyS' : 'KeyW');
    await page.keyboard.down(key); await delay(70); await page.keyboard.up(key); await delay(40);
  }
  throw new Error(`not at ${x}, ${y}: ${(await look(page)).player}`);
}

async function choose(page, press, id) {
  let s = await look(page);
  await press(s.rects.map);
  s = await until(page, r => r.map_open && r.rows[id], 'the map opens with ' + id);
  // the list is longer than the window: wheel down to the line, as a player does
  for (let i = 0; i < 20 && middle(s.rows[id])[1] > s.rects.chart[1] + s.rects.chart[3] - 20; i++) {
    await page.mouse.move(s.rows[id][0] + s.rows[id][2] / 2, middle(s.rects.chart)[1]);
    await page.mouse.wheel(0, 120);
    await delay(150);
    s = await look(page);
  }
  await press(s.rows[id]);
  s = await until(page, r => r.goal === id, 'chosen: ' + id);
  await press(s.rects.close);
  return until(page, r => !r.map_open && r.extend === 1, 'the blue needle is out');
}

async function click(page, id) {
  const c = (await hud(page, 'controls')).find(v => v.id === id);
  assert.ok(c, 'no control ' + id);
  await page.mouse.click(...middle(c.rect));
  await delay(300);
}

async function inScene(page, name) {
  const end = Date.now() + 15000;
  while (Date.now() < end) { if (await scene(page) === name) return; await delay(100); }
  throw new Error(`not in ${name}: ${await scene(page)}`);
}

async function main() {
  mkdirSync(out, { recursive: true });
  const server = await serve(path.resolve(process.env.SAVE_QA_WEB));
  const browser = await chromium.launch({ executablePath: process.env.CHROMIUM_EXECUTABLE,
    args: ['--use-angle=swiftshader', '--enable-unsafe-swiftshader'] });
  try {
    for (const touch of [false, true]) {
      const viewport = touch ? { width: 568, height: 320 } : { width: 960, height: 540 };
      const name = touch ? 'phone' : 'desktop';
      const { context, page, errors, press } = await open(browser, server.origin, trial, viewport, touch);
      const shot = what => page.screenshot({ path: path.join(out, `${name}-${what}.png`) });
      let s = await until(page, r => r.rects.map, 'the HUD is up');
      const r = await lab(page);
      assert.equal(s.persistence, false);
      assert.equal(s.minimap, false);
      assert.deepEqual(r.manifest.errors, [], 'no picture refused');
      assert.equal(r.manifest.slice.walk, 'hero');
      assert.match(r.player_art, /^hero candidate/);
      assert.equal(r.grove.status, 'ok');
      assert.ok(r.ground_cells.tracks >= 1 && r.ground_cells.props.length === 4, 'roads and props: ' + JSON.stringify(r.ground_cells));
      for (const k of ['compass', 'bag', 'map', 'torch']) inside(s.rects[k], viewport, k);
      await shot('workshop');
      if (touch) {
        s = await choose(page, press, 'mine:mine_start_coal');
        const cdp = await context.newCDPSession(page);
        await cdp.send('Input.dispatchTouchEvent', { type: 'touchStart', touchPoints: [{ x: 90, y: 230 }] });
        await cdp.send('Input.dispatchTouchEvent', { type: 'touchMove', touchPoints: [{ x: 130, y: 230 }] });
        await delay(400);
        await shot('walk');
        await cdp.send('Input.dispatchTouchEvent', { type: 'touchEnd', touchPoints: [] });
        const after = await look(page);
        assert.ok(after.player[0] > s.player[0] + 0.3, 'the stick walks east');
        s = await look(page);
        await press(s.rects.map);
        s = await until(page, v => v.map_open, 'the map opens');
        await shot('map');
        await press(s.rects.clear);
        await until(page, v => v.goal === '' && v.extend === 0, 'cleared');
      } else {
        await page.keyboard.down('KeyS'); await delay(350); await page.keyboard.up('KeyS');
        for (const [id, count] of [['mine:mine_start_iron', 8], ['mine:mine_start_coal', 5]]) {
          await choose(page, press, id);
          s = await follow(page);
          assert.equal(s.goal, '', 'reached ' + id + ' ' + JSON.stringify(s.player));
          await until(page, v => v.extend === 0, 'the needle is stowed');
          for (let i = 0; i < count; i++) { await page.keyboard.press('KeyE'); await delay(120); }
          await shot(id.split('_').pop());
        }
        await choose(page, press, 'base');
        s = await follow(page);
        assert.equal(s.goal, '', 'back at the workshop');
        await page.keyboard.press('KeyE');
        await delay(500);
        await click(page, 'tab:제작');
        await click(page, 'steel');
        assert.match((await hud(page, 'view')).note, /제작/, 'steel crafted');
        await shot('crafted');
        await click(page, 'tab:판매');
        await click(page, 'steel');
        assert.match((await hud(page, 'view')).note, /판매 \+5(\.0)? G/, 'sold at 5 G');
        await page.keyboard.press('Escape');
        await page.keyboard.down('KeyD'); await delay(700); await page.keyboard.up('KeyD');
        await choose(page, press, 'house');
        s = await follow(page);
        assert.equal(s.goal, '', 'home: ' + JSON.stringify(s.player));
        // The needle is stowed within 1.2 cells, where another thing may be nearer: go on to the door step.
        const door = s.targets.find(t => t.id === 'house');
        // Approach the front first when the compass stops beside the wall.
        if (s.player[1] < door.y + 0.15) await walkTo(page, s.player[0], door.y + 0.55, 0.24);
        await walkTo(page, door.x, door.y + 0.3);
        await shot('home');
        await page.keyboard.press('KeyE');
        await inScene(page, 'House');
        await delay(500);
        await shot('inside');
        await page.keyboard.down('KeyS');
        await inScene(page, 'WorldMap');
        await page.keyboard.up('KeyS');
        await until(page, v => v.rects.map && v.goal === '', 'the HUD is back outside');
      }
      const stores = await page.evaluate(async () => (await indexedDB.databases()).map(d => d.name));
      assert.ok(!stores.includes('mining-workshop-godot'), 'no game save store: ' + stores);
      const keys = await page.evaluate(() => Object.keys(localStorage));
      assert.ok(!keys.some(k => /mining|workshop|slot/i.test(k)), 'no save in localStorage: ' + keys);
      assert.deepEqual(errors, []);
      await context.close();
      console.log('PASS ' + name);
    }
    const { context, page } = await open(browser, server.origin, '', { width: 960, height: 540 }, false);
    await untilSaved(page, s => s.world, 'the normal game saves');
    assert.equal(await page.evaluate(() => typeof window.__trial_lab), 'undefined', 'the normal game has no lab');
    await page.goto(server.origin + '/__qa_fixture');
    const before = JSON.stringify(await store.read(page));
    await page.goto(server.origin + '/' + trial);
    await ready(page);
    await delay(6000);
    await page.goto(server.origin + '/__qa_fixture');
    assert.equal(JSON.stringify(await store.read(page)), before, 'slot:main unchanged');
    await context.close();
    console.log('VILLAGE SLICE WEB PASS');
  } finally {
    await browser.close();
    server.close();
  }
}

main().catch(e => { console.error(e); process.exit(1); });
