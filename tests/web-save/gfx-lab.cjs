// GRAPHICS LAB in the exported game (docs/art/gfx-lab.md), Chromium, model off.
//   SAVE_QA_WEB=<export dir> node gfx-lab.cjs
// 1. A fresh origin opened with ?lab=1 creates no browser save store at all (no IndexedDB database, nothing in
//    localStorage), and reports itself as the lab: render B at the window's size, person 72 px at zoom 72.
// 2. zoom=48 and zoom=96 give a 48 / 96 px person in 960x540; F2 cycles the zoom in place. size=96 draws the
//    artisan 96 px tall with the camera at 1 (picture size, not zoom); F6 cycles it. zoom=72 with size 48 / 64 is
//    the designer's 72 / 96 px figure; char=player the game's own protagonist sheet. F7 / F8 / F9 switch the
//    person, the workshop picture (same feet line) and the yard in place. Round 2 environment art is loaded.
// 3. The player walks in four directions with the keyboard (facing and position change), and the lab walls keep
//    them inside the workshop area.
// 4. Phone 568x320 with touch: the lab opens, the action button and the bag stay on screen.
// 5. The normal game on the same origin then saves to slot:main as always, and opening the lab again leaves that
//    record byte for byte as it was.
const assert = require('node:assert/strict');
const path = require('node:path');
const { setTimeout: delay } = require('node:timers/promises');
const { chromium } = require('playwright');
const { serve, ready, untilSaved } = require('../visual/browser.cjs');
const store = require('./store.cjs');

const lab = async page => page.evaluate(() => { window.__trial_lab(); return JSON.parse(window.__trial_lab_out); });
const hud = async page => page.evaluate(() => { window.__trial_hud('hud'); return JSON.parse(window.__trial_hud_out); });
const databases = async page => page.evaluate(async () => (await indexedDB.databases()).map(d => d.name));

async function untilLab(page, test, message, timeout = 20000) {
  const deadline = Date.now() + timeout;
  let last;
  while (Date.now() < deadline) {
    last = await page.evaluate(() => {
      if (typeof window.__trial_lab !== 'function') return null;
      window.__trial_lab();
      return JSON.parse(window.__trial_lab_out);
    });
    if (last && test(last)) return last;
    await delay(200);
  }
  throw new Error(message + ' ' + JSON.stringify(last));
}

async function open(browser, origin, query, viewport, touch = false) {
  const context = await browser.newContext({ viewport, isMobile: touch, hasTouch: touch, deviceScaleFactor: 1 });
  const page = await context.newPage();
  const errors = [];
  page.on('pageerror', e => errors.push(String(e)));
  await page.goto(origin + '/' + query);
  await ready(page);
  return { context, page, errors };
}

async function main() {
  const server = await serve(path.resolve(process.env.SAVE_QA_WEB));
  const browser = await chromium.launch({ executablePath: process.env.CHROMIUM_EXECUTABLE,
    args: ['--use-angle=swiftshader', '--enable-unsafe-swiftshader'] });
  try {
    // 1 + 3. Desktop lab, fresh origin.
    let { context, page, errors } = await open(browser, server.origin, '?lab=1&gfx=B&zoom=72', { width: 960, height: 540 });
    let r = await untilLab(page, s => s.active, 'the lab reports itself');
    assert.equal(r.gfx, 'B');
    assert.equal(r.render, 'window');
    assert.equal(r.camera_zoom, 1.5);
    assert.equal(r.person_screen_px, 72);
    assert.equal(r.temporary_art, true, 'the hand-off art is experimental: marked temporary');
    assert.equal(r.manifest.loaded, true, 'the hand-off manifest is in the export: ' + JSON.stringify(r.manifest));
    assert.deepEqual(r.manifest.errors, []);
    assert.ok(r.manifest.env && r.manifest.path.includes('workshop-forest-r2'), 'round 2 environment art: ' + r.manifest.path);
    assert.ok(r.player_art.startsWith('temporary artisan'), 'the player wears the temporary artisan marker: ' + r.player_art);
    assert.ok(r.lab_ground && r.lab_canopy, 'hand-off ground cells and canopy layer are on');
    assert.equal(r.ground_cells.scene_cells, 6, 'the 6 workshop cells: ' + JSON.stringify(r.ground_cells));
    assert.ok(r.ground_cells.trees > 50 && r.ground_cells.standing > 100, 'edge forest and understory: ' + JSON.stringify(r.ground_cells));
    assert.deepEqual([r.char, r.base, r.yard], ['artisan', 'slot', 'round']);
    assert.equal(await page.evaluate(() => window.__trial_save_status), 'idle', 'the lab does not save');
    console.log('PASS lab B, zoom 72: person 72 px, render at window size, save idle', JSON.stringify({ fps: r.fps, texture_mb: r.texture_mb }));

    const start = r.player;
    const facings = new Set();
    for (const key of ['ArrowLeft', 'ArrowDown', 'ArrowRight', 'ArrowUp']) {
      await page.keyboard.down(key);
      await delay(500);
      facings.add(await page.evaluate(() => window.__trial_facing));
      await page.keyboard.up(key);
    }
    r = await lab(page);
    assert.deepEqual([...facings].sort(), ['down', 'left', 'right', 'up'], 'four directions: ' + [...facings]);
    assert.notDeepEqual(r.player, start, 'the player walked');
    console.log('PASS four-direction walk', JSON.stringify({ from: start, to: r.player }));

    // Walk right for a long time: the lab wall stops the player at the area's edge (16 units = 1024 px from the base).
    await page.keyboard.down('ArrowRight');
    await delay(9000);
    await page.keyboard.up('ArrowRight');
    r = await lab(page);
    const baseX = start[0];
    assert.ok(r.player[0] < baseX + 16 * 64 + 1, 'the wall holds the player inside: ' + JSON.stringify(r.player));
    console.log('PASS the lab wall holds the player inside', JSON.stringify(r.player));

    await page.keyboard.press('F2');
    r = await untilLab(page, s => s.camera_zoom === 2, 'F2 cycles 72 -> 96');
    assert.equal(r.person_screen_px, 96);
    console.log('PASS F2: zoom 96, person 96 px');
    // F7 person, F8 workshop picture, F9 yard: each switches in place and back.
    const footBefore = r.base_rect[4];
    await page.keyboard.press('F7');
    r = await untilLab(page, s => s.char === 'player', 'F7: the protagonist sheet');
    assert.ok(r.player_art.startsWith('protagonist'), r.player_art);
    await page.keyboard.press('F8');
    r = await untilLab(page, s => s.base === 'large', 'F8: the large workshop picture');
    assert.deepEqual([r.base_rect[2], r.base_rect[3], r.base_rect[4]], [76, 69, footBefore], 'large picture, same feet line: ' + r.base_rect);
    await page.keyboard.press('F9');
    r = await untilLab(page, s => s.yard === 'square' && s.ground_cells.scene_cells === 0, 'F9: the generic yard');
    await page.keyboard.press('F8');
    r = await untilLab(page, s => s.base === 'blueprint', 'F8: the designer\'s workshop candidate');
    assert.deepEqual([r.base_rect[2], r.base_rect[3], r.base_rect[4]], [64, 58, footBefore], 'blueprint in the 64x58 frame, same feet line: ' + r.base_rect);
    for (const key of ['F7', 'F8', 'F9']) await page.keyboard.press(key);
    r = await untilLab(page, s => s.char === 'artisan' && s.base === 'slot' && s.yard === 'round' && s.ground_cells.scene_cells === 6, 'back to the defaults');
    console.log('PASS F7 / F8 / F9 switch the person, the workshop picture and the yard in place');
    // LANDSCAPE LAB: plan B groves by default (mid), linear filter; F10 / __trial_lab('land') cycles the plans.
    assert.equal(r.filter, 'linear', 'the landscape lab starts with the linear filter');
    assert.deepEqual([r.land, r.grove_density], ['B', 'mid']);
    assert.ok(r.grove.trees > 20 && ['ok', 'trimmed'].includes(r.grove.status) && r.grove.reach.ok, 'plan B groves: ' + JSON.stringify(r.grove));
    const mid = r.grove.trees;
    const firstRemoved = r.grove.removed_live;
    const cycle = async () => page.evaluate(() => { window.__trial_lab('land'); return JSON.parse(window.__trial_lab_out); });
    const high = await cycle();
    const planA = await cycle();
    const low = await cycle();
    assert.deepEqual([high.land, high.grove_density, planA.land, low.land, low.grove_density], ['B', 'high', 'A', 'B', 'low']);
    assert.ok(high.grove.trees > mid && planA.grove.trees === 0 && low.grove.trees > 0 && low.grove.trees < mid,
      'densities: ' + JSON.stringify([low.grove.trees, mid, high.grove.trees, planA.grove.trees]));
    await page.keyboard.press('F10');
    r = await untilLab(page, s => s.land === 'B' && s.grove_density === 'mid' && s.grove.trees > low.grove.trees
      && s.grove.trees < high.grove.trees, 'F10 back to B mid', 60000);
    // The first plan is laid at load; if the village settles after it, trees in its zones are only taken away
    // (removed_live), so the first count may be a little below a fresh plan's.
    assert.equal(firstRemoved, 0, 'no tree was laid where the village was about to stand');
    assert.equal(mid, r.grove.trees, 'the first plan is the fresh plan');
    console.log('INFO first B mid', JSON.stringify({ first: mid, fresh: r.grove.trees, removed_live: firstRemoved }));
    console.log('PASS landscape: B mid by default, F10 cycles low / mid / high / A', JSON.stringify({ low: low.grove.trees, mid: r.grove.trees, high: high.grove.trees, ms: r.grove.ms, draw_calls: r.draw_calls }));
    // The engine's own file system store (/userfs) may exist; the game's save store must not.
    const dbs = await databases(page);
    assert.ok(!dbs.includes('mining-workshop-godot'), 'the lab created no game save store: ' + JSON.stringify(dbs));
    const keys = await page.evaluate(() => Object.keys(localStorage));
    assert.ok(!keys.some(k => /mining|workshop|slot/i.test(k)), 'the lab wrote no save to localStorage: ' + JSON.stringify(keys));
    console.log('INFO browser stores after the lab', JSON.stringify({ indexedDB: dbs, localStorage: keys }));
    assert.deepEqual(errors, []);
    console.log('PASS no browser save store was created');
    await context.close();

    // 2b. Picture size instead of camera zoom: size=96 at zoom 48 is a 96-px artisan with camera 1; F6 cycles it.
    ({ context, page, errors } = await open(browser, server.origin, '?lab=1&size=96', { width: 960, height: 540 }));
    r = await untilLab(page, s => s.active, 'lab size 96');
    assert.equal(r.camera_zoom, 1);
    assert.equal(r.person_screen_px, 96);
    await page.keyboard.press('F6');
    r = await untilLab(page, s => s.size_px === 48, 'F6 cycles 96 -> 48');
    assert.equal(r.person_screen_px, 48);
    assert.deepEqual(errors, []);
    console.log('PASS size=96: 96 px artisan at camera 1; F6 back to 48');
    await context.close();

    // 2c. The designer's 72 / 96 px figures at camera x1.5: size 48 / 64; the protagonist sheet at the same size.
    for (const [query, px, who] of [['zoom=72&size=64', 96, 'artisan'], ['zoom=72&size=48&char=player', 72, 'player']]) {
      ({ context, page, errors } = await open(browser, server.origin, '?lab=1&' + query, { width: 960, height: 540 }));
      r = await untilLab(page, s => s.active, 'lab ' + query);
      assert.equal(r.person_screen_px, px, query);
      assert.equal(r.char, who);
      assert.deepEqual(errors, []);
      console.log(`PASS ${query}: ${who} ${px} px`);
      await context.close();
    }

    // 2. Zoom options from the address.
    for (const [zoom, px] of [['48', 48], ['96', 96]]) {
      ({ context, page, errors } = await open(browser, server.origin, `?lab=1&zoom=${zoom}`, { width: 960, height: 540 }));
      r = await untilLab(page, s => s.active, 'lab zoom ' + zoom);
      assert.equal(r.person_screen_px, px);
      assert.deepEqual(errors, []);
      console.log(`PASS zoom=${zoom}: person ${px} px`);
      await context.close();
    }

    // 4. Phone.
    ({ context, page, errors } = await open(browser, server.origin, '?lab=1&zoom=72', { width: 568, height: 320 }, true));
    r = await untilLab(page, s => s.active, 'lab on a phone');
    const controls = await hud(page);
    const dpr = await page.evaluate(() => window.devicePixelRatio);
    for (const id of ['action', 'bag']) {
      const c = controls.find(x => x.id === id);
      assert.ok(c, id + ' is shown');
      const [x, y, w, h] = c.rect.map(v => v / dpr);
      assert.ok(x >= 0 && y >= 0 && x + w <= 568 + 0.5 && y + h <= 320 + 0.5, id + ' stays on screen: ' + c.rect);
    }
    assert.deepEqual(errors, []);
    console.log('PASS phone 568x320: action and bag on screen', JSON.stringify({ person: r.person_screen_px }));
    await context.close();

    // 5. The normal game still saves, and the lab leaves its record alone.
    ({ context, page, errors } = await open(browser, server.origin, '', { width: 960, height: 540 }));
    await untilSaved(page, s => s.world && s.gold === 0, 'the normal game saves');
    await page.goto(server.origin + '/__qa_fixture');
    const before = JSON.stringify(await store.raw(page, 'get', store.SLOT));
    assert.ok(before !== 'null' && before !== undefined, 'slot:main exists');
    await page.goto(server.origin + '/?lab=1');
    await ready(page);
    await untilLab(page, s => s.active, 'lab again');
    await delay(3000);
    await page.goto(server.origin + '/__qa_fixture');
    assert.equal(JSON.stringify(await store.raw(page, 'get', store.SLOT)), before, 'slot:main is byte for byte the same after the lab');
    assert.deepEqual(await store.raw(page, 'keys'), [store.SLOT], 'no other record was added');
    assert.deepEqual(errors, []);
    console.log('PASS the normal game saves to slot:main; the lab left it byte for byte');
    await context.close();
    console.log('GFX LAB WEB PASS');
  } finally {
    await browser.close();
    server.close();
  }
}

main().catch(e => { console.error(e); process.exitCode = 1; });
