// Ui's dialog window in the exported game, with real keyboard, mouse and touch input (model off).
//   SAVE_QA_WEB=<export dir> node npc-dialog.cjs
// A fresh context on a loopback origin; the only fixture write puts the player next to Ui in a 1024 world.
// Desktop 960x540: E opens the window on top of everything (the world action button, key hint and place line
// are hidden), a click beside the window reaches nothing, keys do not move the player, Korean typed with an
// input method plus Enter sends a "talk" request and a reply is shown, 인사 asks again, 닫기 and Esc close and the
// world controls come back. Phone 568x320 touch: the action button opens it, the stick hides, 닫기 closes.
const assert = require('node:assert/strict');
const path = require('node:path');
const { setTimeout: delay } = require('node:timers/promises');
const { chromium } = require('playwright');
const { serve, ready, untilSaved, position } = require('../visual/browser.cjs');
const store = require('./store.cjs');

// Ui stands at the water rest's stop (76, 76) + (-1.3, 0.6). The player starts just above her: a loaded game
// faces down, so Ui is straight ahead and no turn is needed (key taps are unreliable on the slow CI page).
const UI = { x: 74.7, y: 76.6 };
const SPOT = { x: UI.x * 64, y: (UI.y - 0.55) * 64 };

const hud = async page => page.evaluate(() => { window.__trial_hud('hud'); return JSON.parse(window.__trial_hud_out); });
const dialog = async page => page.evaluate(() => { window.__trial_dialog(); return JSON.parse(window.__trial_dialog_out); });
const centre = async (page, rect) => {
  const dpr = await page.evaluate(() => window.devicePixelRatio);
  const [x, y, w, h] = rect.map(v => v / dpr);
  return { x: x + w / 2, y: y + h / 2 };
};

// Commits Korean the way a browser input method does: composition events on the focused element. Godot's web
// build reads typed Korean only from its hidden input-method field (div.ime), which has the focus while the
// text box is being edited; the check that it has the focus is part of the test.
async function typeKorean(page, text) {
  // The game opens the field on its next frame after the click, which is slow on a software-rendered page.
  await page.waitForFunction(() => document.activeElement?.classList.contains('ime'), undefined, { timeout: 8000 })
    .catch(async () => { throw new Error('the input-method field never took the focus; focused: ' +
      await page.evaluate(() => document.activeElement?.outerHTML.slice(0, 120)) + ' ' + JSON.stringify(await dialog(page))); });
  const focused = await page.evaluate(text => {
    const ime = document.activeElement;
    if (!ime || !ime.classList.contains('ime')) return false;
    for (const [type, data] of [['compositionstart', ''], ['compositionupdate', text], ['compositionend', text]])
      ime.dispatchEvent(new CompositionEvent(type, { data, bubbles: true }));
    return true;
  }, text);
  assert.ok(focused, 'the input-method field has the focus while typing in the text box');
}

async function untilDialog(page, test, message, timeout = 15000) {
  const deadline = Date.now() + timeout;
  let last;
  while (Date.now() < deadline) {
    last = await dialog(page);
    if (test(last)) return last;
    await delay(150);
  }
  throw new Error(message + ' ' + JSON.stringify(last));
}

// Like visual/browser.cjs prepareSave, but the spot beside Ui touches a fence: the game nudges the player a few
// pixels out of it on load, so the restored spot is checked within 16 px instead of exactly.
async function placeBesideUi(page, origin, state) {
  await untilSaved(page, s => s.world && s.gold === 0, 'fresh save missing');
  await page.goto(origin + '/__qa_fixture');
  const current = (await store.read(page))?.state;
  if (!current || current.gold !== 0) throw new Error('Fresh test record was not found');
  await store.replace(page, state);
  await page.goto(origin);
  await ready(page);
  await page.waitForFunction(({ x, y }) => Math.hypot(window.__trial_x - x, window.__trial_y - y) < 16,
    { x: state.position.x, y: state.position.y }, { timeout: 20000 });
}

// Waits for the world action to offer talking to Ui.
async function talkAction(page) {
  {
    const deadline = Date.now() + 15000;
    while (Date.now() < deadline) {
      const action = (await hud(page)).find(c => c.id === 'action');
      if (action && action.text.includes('우이')) return action;
      await delay(200);
    }
  }
  throw new Error('the action never offered talking to Ui: ' + JSON.stringify(await hud(page)));
}

async function verify(browser, origin, touch) {
  const viewport = touch ? { width: 568, height: 320 } : { width: 960, height: 540 };
  const context = await browser.newContext({ viewport, isMobile: touch, hasTouch: touch, deviceScaleFactor: 1 });
  const page = await context.newPage();
  const errors = [];
  page.on('pageerror', e => errors.push(e.message));
  page.on('console', m => { if (m.type() === 'error' && !/WebGL|GL_|glBlit/.test(m.text())) errors.push(m.text()); });
  try {
    await page.goto(origin);
    await ready(page);
    const state = await untilSaved(page, s => !!s.world, 'new game');
    Object.assign(state.world, { seed: 12345, size: 1024, generatorVersion: 2, chunkEditsVersion: 1, chunkEdits: {} });
    state.position = { scene: 'res://scenes/world/world_map.tscn', x: SPOT.x, y: SPOT.y };
    await placeBesideUi(page, origin, state);
    const tag = touch ? 'phone 568x320 touch' : 'desktop 960x540';

    const action = await talkAction(page);
    if (touch) {
      const at = await centre(page, action.rect);
      await page.touchscreen.tap(at.x, at.y);
    } else {
      await page.keyboard.press('e');
    }
    let d = await untilDialog(page, s => s.open && !s.pending && s.shown >= 1, 'the window opens with a greeting');
    assert.equal(d.last_event, 'greet');
    const shown = await hud(page);
    assert.ok(!shown.some(c => c.id === 'action'), tag + ': the world action button is hidden behind nothing: ' + JSON.stringify(shown));
    assert.equal(d.stick_visible, false, tag + ': the stick is hidden while talking');
    console.log('PASS', tag, 'opened with a greeting; world controls hidden');

    // A click or tap beside the window, on the world, does nothing; the player stays put.
    const before = await position(page);
    if (touch) await page.touchscreen.tap(viewport.width * 0.25, viewport.height * 0.3);
    else await page.mouse.click(viewport.width * 0.25, viewport.height * 0.3);
    if (!touch) {
      await page.mouse.click(viewport.width * 0.5, viewport.height * 0.2); // takes focus off the text box
      for (const key of ['d', 's', 'ArrowLeft']) { await page.keyboard.down(key); await delay(250); await page.keyboard.up(key); }
    }
    await delay(300);
    const after = await position(page);
    assert.ok(Math.hypot(after.x - before.x, after.y - before.y) < 0.5, tag + ': the player does not move while talking');
    d = await dialog(page);
    assert.ok(d.open, tag + ': a click beside the window keeps it open');
    if (!touch) {
      // The click beside the window took the focus off the text box, so the keys typed nothing into it either.
      assert.equal(d.entry_focused, false, tag + ': a click beside the window takes the focus off the text box');
      assert.equal(d.entry_length, 0, tag + ': the movement keys typed nothing');
    }

    if (!touch) {
      // Type Korean the way an input method commits it, then Enter.
      await page.mouse.click(...Object.values(await centre(page, d.rects.entry)));
      await typeKorean(page, '물가는 어때요');
      await untilDialog(page, s => s.entry_length === 7, 'the Korean words arrive in the text box');
      await page.keyboard.press('Enter');
      d = await untilDialog(page, s => s.last_event === 'talk' && !s.pending && s.shown >= 2, 'Enter sends a talk request and a reply is shown');
      assert.equal(d.last_words_length, 7);
      assert.equal(d.entry_length, 0, 'the box is cleared after sending');
      console.log('PASS', tag, 'Korean + Enter sent "talk" (7 characters); reply shown:', JSON.stringify(d.text));
      // The box stays in editing mode after Enter: the next Korean line goes in without clicking it again.
      await typeKorean(page, '고마워요');
      await untilDialog(page, s => s.entry_length === 4, 'Korean typed right after a reply arrives in the text box');
      // 보내기 with a click.
      await page.mouse.click(...Object.values(await centre(page, d.rects.send)));
      d = await untilDialog(page, s => s.last_event === 'talk' && s.last_words_length === 4 && !s.pending && s.shown >= 3, 'the send button sends');
      console.log('PASS', tag, 'the send button sent "talk"; reply shown:', JSON.stringify(d.text));
    }
    const count = d.shown;
    const greet = await centre(page, d.rects.greet);
    if (touch) await page.touchscreen.tap(greet.x, greet.y); else await page.mouse.click(greet.x, greet.y);
    d = await untilDialog(page, s => s.last_event === 'greet' && !s.pending && s.shown === count + 1, 'the greet button asks again');
    console.log('PASS', tag, '인사 asked again');

    const close = await centre(page, d.rects.close);
    if (touch) await page.touchscreen.tap(close.x, close.y); else await page.mouse.click(close.x, close.y);
    await untilDialog(page, s => !s.open, 'the close button closes the window');
    const back = await talkAction(page);
    assert.ok(back, tag + ': the world action button is back');
    if (touch) assert.equal((await dialog(page)).stick_visible, true, tag + ': the stick is back');
    console.log('PASS', tag, '닫기 closed it; world controls back');

    if (!touch) {
      await page.keyboard.press('e');
      await untilDialog(page, s => s.open && !s.pending, 'E opens it again');
      await page.keyboard.press('Escape');
      await untilDialog(page, s => !s.open, 'Esc closes the window');
      console.log('PASS', tag, 'Esc closed it');
    }
    assert.deepEqual(errors, []);
    console.log('NPC DIALOG WEB PASS', tag);
  } finally {
    await context.close();
  }
}

async function main() {
  const server = await serve(path.resolve(process.env.SAVE_QA_WEB));
  try {
    const browser = await chromium.launch({ executablePath: process.env.CHROMIUM_EXECUTABLE,
      args: ['--use-angle=swiftshader', '--enable-unsafe-swiftshader'] });
    try {
      await verify(browser, server.origin, false);
      await verify(browser, server.origin, true);
    } finally {
      await browser.close();
    }
  } finally {
    server.close();
  }
}
main().catch(e => { console.error(e); process.exitCode = 1; });
