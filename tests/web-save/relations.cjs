// LIFE AND RELATIONS (candidate) in the exported game, Chromium, model off:
//   SAVE_QA_WEB=<export dir> node relations.cjs
// Desktop 960x540 with the keyboard: walk to the gardener (a close friend in the fixture save) and press E; the
// relation menu opens and walking stops; the arrow keys and Enter choose "마음 전하기"; the answer and the title
// card show; Esc closes it; the save holds the relationship; a reload keeps it. A plain friend still gets the
// one-line talk (no menu). Phone 568x320 with touch: the action button opens the menu, a tap on a date counts it.
// Only the fixture record of a fresh context is written (no real save is read or touched).
const assert = require('node:assert/strict');
const { mkdirSync } = require('node:fs');
const path = require('node:path');
const { setTimeout: delay } = require('node:timers/promises');
const { chromium } = require('playwright');
const { serve, ready, readSave, untilSaved, prepareSave } = require('../visual/browser.cjs');

const out = path.resolve(process.env.SAVE_QA_OUTPUT || 'results', 'relations');
const UNIT = 64;
const hud = (page, command) => page.evaluate(c => { window.__trial_hud(c, ''); return JSON.parse(window.__trial_hud_out); }, command);
const pos = page => page.evaluate(() => ({ x: window.__trial_x / 64, y: window.__trial_y / 64 }));
const middle = r => [ r[0] + r[2] / 2, r[1] + r[3] / 2 ];
const checks = [];
function check(ok, what, details) {
  checks.push({ ok: !!ok, what });
  console.log((ok ? 'PASS ' : 'FAIL ') + what + (details === undefined ? '' : ' ' + JSON.stringify(details)));
}

async function until(test, timeout = 6000) {
  const end = Date.now() + timeout;
  let last;
  while (Date.now() < end) { last = await test(); if (last) return last; await delay(120); }
  return last;
}

// Spots (village_residents.gd _anchor): with no village district every place falls back to the workshop anchor,
// base + (0.9, 0.95), plus each resident's own offset.
const SPOT = { gardener: [ -0.32, -0.26 ], merchant: [ 0.96, -0.26 ] };
const spot = (base, id) => ({ x: base.x + 0.9 + SPOT[id][0], y: base.y + 0.95 + SPOT[id][1] });

async function fixture(browser, origin, viewport, touch) {
  const context = await browser.newContext({ viewport, isMobile: touch, hasTouch: touch, deviceScaleFactor: 1 });
  const page = await context.newPage();
  const errors = [];
  page.on('pageerror', e => errors.push(String(e)));
  await page.goto(origin + '/');
  await ready(page);
  const fresh = await untilSaved(page, s => s.world && s.gold === 0, 'fresh save');
  const state = JSON.parse(JSON.stringify(fresh));
  const base = state.world.base;
  const g = spot(base, 'gardener');
  state.active_seconds = 900 * 6 + 150; // day 6, 10 o'clock: everyone is out
  state.residents = { gardener: { days: 5, last: 5, talks: 9 } };
  state.position = { x: (g.x + 0.42) * UNIT, y: g.y * UNIT }; // just right of the gardener
  await prepareSave(page, origin, state);
  await delay(600);
  return { context, page, errors, base };
}

async function desktop(browser, origin) {
  const { context, page, errors, base } = await fixture(browser, origin, { width: 960, height: 540 }, false);
  await page.keyboard.down('ArrowLeft'); await delay(40); await page.keyboard.up('ArrowLeft'); // face the gardener
  await delay(300);
  await page.keyboard.press('KeyE');
  const menu = await until(() => hud(page, 'relations'));
  check(menu && menu.buttons.some(b => b.text === '마음 전하기' && !b.disabled), 'PC: E next to a close friend opens the relation menu', menu && menu.buttons.map(b => b.text));
  await page.screenshot({ path: path.join(out, 'pc-960-menu.png') });
  const before = await pos(page);
  await page.keyboard.down('ArrowRight'); await delay(400); await page.keyboard.up('ArrowRight');
  const after = await pos(page);
  check(Math.hypot(after.x - before.x, after.y - before.y) < 0.01, 'PC: the player does not walk while the menu is open');
  // Focus starts on 이야기하기; ArrowRight moved it to 마음 전하기 (the grid's next cell). Enter chooses it.
  await page.keyboard.press('Enter');
  const answered = await until(async () => { const m = await hud(page, 'relations'); return m && m.card ? m : null; });
  check(answered && answered.card.includes('고백') && answered.title.includes('연인'), 'PC: the arrow keys and Enter confess; title card and new stage', answered);
  await page.screenshot({ path: path.join(out, 'pc-960-card.png') });
  const saved = await untilSaved(page, s => s.relations && s.relations.partner === 'gardener', 'relationship saved');
  check(saved.relations.stage === 'dating', 'PC: the save holds the relationship', saved.relations);
  await page.keyboard.press('Escape');
  check(await until(async () => (await hud(page, 'relations')) === null), 'PC: Esc closes the menu');
  await page.keyboard.down('ArrowRight'); await delay(300); await page.keyboard.up('ArrowRight');
  const moved = await pos(page);
  check(Math.hypot(moved.x - after.x, moved.y - after.y) > 0.05, 'PC: walking works again after closing');
  // A plain friend: the merchant gets the one-line talk, no menu.
  const m = spot(base, 'merchant');
  await walk(page, m.x + 0.42, m.y);
  await page.keyboard.down('ArrowLeft'); await delay(40); await page.keyboard.up('ArrowLeft');
  await delay(300);
  await page.keyboard.press('KeyE');
  await delay(500);
  const talked = await untilSaved(page, s => s.residents && s.residents.merchant, 'merchant talk saved');
  check((await hud(page, 'relations')) === null && talked.residents.merchant.talks >= 1, 'PC: a new friend gets the plain talk (no menu)');
  await page.reload();
  await ready(page);
  await delay(800);
  const again = await readSave(page);
  check(again.relations && again.relations.partner === 'gardener', 'PC: a reload keeps the relationship');
  check(errors.length === 0, 'PC: no page errors', errors);
  await context.close();
}

async function walk(page, tx, ty) {
  for (let i = 0; i < 60; i++) {
    const p = await pos(page);
    const dx = tx - p.x, dy = ty - p.y;
    if (Math.hypot(dx, dy) < 0.12) return;
    const key = Math.abs(dx) > Math.abs(dy) ? (dx > 0 ? 'ArrowRight' : 'ArrowLeft') : (dy > 0 ? 'ArrowDown' : 'ArrowUp');
    await page.keyboard.down(key);
    await delay(Math.max(30, Math.min(300, Math.max(Math.abs(dx), Math.abs(dy)) * 300)));
    await page.keyboard.up(key);
    await delay(40);
  }
}

async function phone(browser, origin) {
  const { context, page, errors } = await fixture(browser, origin, { width: 568, height: 320 }, true);
  const action = await until(async () => (await hud(page, 'hud')).find(c => c.id === 'action' && /솔/.test(c.text)));
  check(action, 'phone: the action button names the gardener', action && action.text);
  if (action) await page.touchscreen.tap(...middle(action.rect));
  let menu = await until(() => hud(page, 'relations'));
  check(menu, 'phone: a tap on the action button opens the relation menu', menu && menu.buttons.map(b => b.text));
  const confess = menu && menu.buttons.find(b => b.text === '마음 전하기');
  if (confess) await page.touchscreen.tap(...middle(confess.rect));
  menu = await until(async () => { const m = await hud(page, 'relations'); return m && m.title.includes('연인') ? m : null; });
  const walkButton = menu && menu.buttons.find(b => b.text === '광장 산책');
  check(walkButton && !walkButton.disabled, 'phone: a tap confesses and dates open', menu && menu.buttons.map(b => b.text));
  if (walkButton) await page.touchscreen.tap(...middle(walkButton.rect));
  const dated = await untilSaved(page, s => s.relations && s.relations.dates === 1, 'date saved');
  check(dated.relations.memories.some(m => m.kind === 'first_date'), 'phone: a tap on a date counts it and remembers the first date');
  await page.screenshot({ path: path.join(out, 'phone-568-menu.png') });
  check(errors.length === 0, 'phone: no page errors', errors);
  await context.close();
}

(async () => {
  const root = path.resolve(process.env.SAVE_QA_WEB || process.argv[2]);
  mkdirSync(out, { recursive: true });
  const server = await serve(root);
  const browser = await chromium.launch({ executablePath: process.env.CHROMIUM_EXECUTABLE || undefined });
  try {
    await desktop(browser, server.origin);
    await phone(browser, server.origin);
  } finally {
    await browser.close();
    server.close();
  }
  const failed = checks.filter(c => !c.ok).length;
  console.log(failed ? `RELATIONS WEB FAIL (${failed} of ${checks.length})` : `RELATIONS WEB PASS (${checks.length} checks)`);
  process.exit(failed ? 1 : 0);
})().catch(e => { console.error(e); process.exit(1); });
