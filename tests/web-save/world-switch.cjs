// The in-game world switch in a real browser: one click on the save tab's button saves, then reopens the
// page at the other world; a failed save keeps the player where they are.
//   SAVE_QA_WEB=<export dir> SAVE_QA_BROWSER=chromium|firefox|webkit node world-switch.cjs
// Fresh browser context on a loopback origin. Fault hooks only make the game's own save writes fail; they
// never edit save data. Checks:
//   1. a write failure, then a quota refusal, during the switch: the address and world stay, no 1024 record
//   2. one click from the main world opens "?world=1024" (other parameters and the fragment kept), a new
//      1024 world in its own record and lock; the main record stays byte for byte while the 1024 world runs
//   3. one click back opens the main world where it was left; the 1024 record stays byte for byte
//   4. no backup or other record appears: only "slot:main" and "slot:preview-1024"
const assert = require('node:assert/strict');
const fs = require('node:fs/promises');
const path = require('node:path');
const { setTimeout: delay } = require('node:timers/promises');
const playwright = require('playwright');
const { serve, ready } = require('../visual/browser.cjs');
const store = require('./store.cjs');

const engine = process.env.SAVE_QA_BROWSER || 'chromium';
const out = path.resolve(process.env.SAVE_QA_OUTPUT || path.join(__dirname, 'results'), engine);
const MAIN = 'slot:main';
const PREVIEW = 'slot:preview-1024';
const SAVED = ['saved', 'saved_basic'];

// Arm with window.qaSwitch.fail / .quota = true; every write of a save slot then fails until disarmed.
function installFaults() {
  window.qaSwitch = { fail: false, quota: false, refused: 0 };
  const put = IDBObjectStore.prototype.put;
  IDBObjectStore.prototype.put = function (value, key) {
    const fault = window.qaSwitch;
    if (this.transaction.db.name === 'mining-workshop-godot' && (key === 'slot:main' || key === 'slot:preview-1024')) {
      if (fault.quota) {
        fault.refused++;
        throw new DOMException('qa quota', 'QuotaExceededError');
      }
      if (fault.fail) {
        fault.refused++;
        const tx = this.transaction;
        const request = put.call(this, value, key);
        queueMicrotask(() => tx.abort());
        return request;
      }
    }
    return put.call(this, value, key);
  };
}

const status = page => page.evaluate(() => window.__trial_save_status);
const waitStatus = (page, wanted, timeout = 30000) => page.waitForFunction(w =>
  w.includes(window.__trial_save_status) && window.__trial_scene === 'WorldMap', wanted, { timeout });

async function hud(page, command, argument = '') {
  return page.evaluate(([c, a]) => { window.__trial_hud(c, a); return JSON.parse(window.__trial_hud_out); }, [command, argument]);
}

// The world switch button, scrolled into view with the wheel as a player would.
async function worldButton(page) {
  assert.equal(await hud(page, 'open', 'save'), true, 'the save tab opens');
  const dpr = await page.evaluate(() => window.devicePixelRatio);
  for (let i = 0; i < 40; i++) {
    const found = (await hud(page, 'controls')).find(c => c.id === 'world_choice');
    assert.ok(found, 'the save tab shows the world switch button');
    const [x, y, w, h] = found.rect.map(v => v / dpr);
    const view = (await hud(page, 'view')).rect.map(v => v / dpr);
    if (y >= view[1] + 2 && y + h <= view[1] + view[3] - 2) return { ...found, x: x + w / 2, y: y + h / 2 };
    await page.mouse.move(view[0] + view[2] / 2, view[1] + view[3] / 2);
    await page.mouse.wheel(0, y < view[1] ? -40 : 40);
    await delay(120);
  }
  throw new Error('the world switch button never came into view');
}

const record = (page, key) => store.raw(page, 'get', key);
const keys = page => store.raw(page, 'keys');
const parsed = r => JSON.parse(r.text).state;

async function until(check, message, timeout = 30000) {
  const deadline = Date.now() + timeout;
  for (;;) {
    const value = await check();
    if (value) return value;
    if (Date.now() > deadline) throw new Error(message);
    await delay(250);
  }
}

// A click while a fault is armed: the page must not move and nothing may be written for the 1024 world.
async function refusedSwitch(page, fault, expected) {
  const before = page.url();
  await page.evaluate(f => { window.qaSwitch[f] = true; window.qaSwitch.refused = 0; }, fault);
  const button = await worldButton(page);
  await page.mouse.click(button.x, button.y);
  await waitStatus(page, [expected]);
  await delay(3000);
  assert.equal(page.url(), before, fault + ': the address stays');
  assert.equal(await page.evaluate(() => window.__trial_scene), 'WorldMap', fault + ': the world stays open');
  assert.ok(await page.evaluate(() => window.qaSwitch.refused) >= 1, fault + ': the switch tried to save');
  assert.equal(await record(page, PREVIEW), undefined, fault + ': no 1024 record was made');
  await page.evaluate(f => { window.qaSwitch[f] = false; }, fault);
  // The ordinary autosave retry (not the switch) saves again later; the switch itself is never retried.
  await waitStatus(page, SAVED, 60000);
  assert.equal(page.url(), before, fault + ': no automatic switch after the save recovered');
}

async function main() {
  await fs.mkdir(out, { recursive: true });
  const server = await serve(path.resolve(process.env.SAVE_QA_WEB));
  const type = playwright[engine];
  assert.ok(type, 'Unknown browser ' + engine);
  const args = engine === 'chromium' ? ['--use-angle=swiftshader', '--enable-unsafe-swiftshader'] : [];
  const firefoxUserPrefs = engine === 'firefox' ? {
    'webgl.force-enabled': true, 'webgl.disabled': false, 'webgl.enable-webgl2': true, 'gfx.webrender.software': true,
  } : undefined;
  const browser = await type.launch({ executablePath: engine === 'chromium' ? process.env.SAVE_QA_CHROMIUM : undefined,
    headless: process.env.SAVE_QA_HEADED !== '1', args, firefoxUserPrefs });
  const context = await browser.newContext({ viewport: { width: 960, height: 540 }, deviceScaleFactor: 1 });
  await context.addInitScript(installFaults);
  const page = await context.newPage();
  const errors = [];
  page.on('pageerror', e => errors.push(e.message));
  const result = { engine, status: 'RUNNING', checks: [] };
  const note = what => { result.checks.push(what); console.log('PASS', what); };
  try {
    const start = server.origin + '/index.html?lang=ko#qa';
    await page.goto(start);
    await ready(page);
    await waitStatus(page, SAVED);
    const main0 = await until(() => record(page, MAIN), 'the main world saved');
    assert.notEqual(parsed(main0).world.size, 1024, 'the default start is the main world');

    await refusedSwitch(page, 'fail', 'failed');
    note('a failed write during the switch keeps the main world and address');
    await refusedSwitch(page, 'quota', 'quota');
    note('a quota refusal during the switch keeps the main world and address');

    // One click: the game saves, then reopens the page at the 1024 world.
    let button = await worldButton(page);
    assert.match(button.text, /1024/);
    await page.mouse.click(button.x, button.y);
    await page.waitForURL(u => new URL(u).searchParams.get('world') === '1024', { timeout: 30000 });
    const there = new URL(page.url());
    assert.equal(there.searchParams.get('lang'), 'ko', 'other parameters stay');
    assert.equal(there.hash, '#qa', 'the fragment stays');
    await ready(page);
    const mainLeft = await record(page, MAIN);
    const preview = parsed(await until(() => record(page, PREVIEW), 'the 1024 world saved'));
    assert.equal(preview.world.size, 1024, 'the opened world is 1024 cells');
    assert.equal(preview.gold, 0, 'the 1024 world starts fresh');
    const locks = await page.evaluate(async () => navigator.locks ? (await navigator.locks.query()).held.map(l => l.name) : null);
    if (locks) {
      assert.ok(locks.includes('mining-workshop-godot:' + PREVIEW), 'the 1024 world holds its own lock');
      assert.ok(!locks.includes('mining-workshop-godot:' + MAIN), 'the main lock is free');
    }
    note('one click opened the 1024 world with its own record and lock; address kept');
    // Play on in the 1024 world for a while: its autosaves never touch the main record.
    await delay(17000);
    await waitStatus(page, SAVED);
    assert.deepEqual(await record(page, MAIN), mainLeft, 'the main record stays byte for byte');
    note('the main record stayed byte for byte while the 1024 world ran');

    button = await worldButton(page);
    assert.match(button.text, /기본 월드/);
    await page.mouse.click(button.x, button.y);
    await page.waitForURL(u => !new URL(u).searchParams.has('world'), { timeout: 30000 });
    const back = new URL(page.url());
    assert.equal(back.searchParams.get('lang'), 'ko', 'other parameters stay on the way back');
    assert.equal(back.hash, '#qa', 'the fragment stays on the way back');
    const previewLeft = await record(page, PREVIEW);
    await ready(page);
    await waitStatus(page, SAVED);
    const mainBack = parsed(await record(page, MAIN));
    assert.notEqual(mainBack.world.size, 1024, 'back in the main world');
    assert.equal(mainBack.world.layoutSeed, parsed(mainLeft).world.layoutSeed, 'the same main world continues');
    assert.equal(mainBack.gold, parsed(mainLeft).gold, 'the main world continues where it was left');
    await delay(3000);
    assert.deepEqual(await record(page, PREVIEW), previewLeft, 'the 1024 record stays byte for byte');
    note('one click back opened the main world where it was left; the 1024 record stayed');

    const all = (await keys(page)).filter(k => typeof k === 'string' && k.startsWith('slot:')).sort();
    assert.deepEqual(all, [MAIN, PREVIEW], 'only the two world records exist');
    note('no backup or stray record: ' + all.join(', '));
    assert.deepEqual(errors, []);
    result.status = 'PASS';
    console.log('WORLD SWITCH WEB PASS', engine);
  } catch (error) {
    result.status = 'FAIL';
    result.failure = error.stack;
    await page.screenshot({ path: path.join(out, 'world-switch-failure.png') }).catch(() => {});
    throw error;
  } finally {
    await fs.writeFile(path.join(out, 'world-switch.json'), JSON.stringify(result, null, 2));
    await browser.close();
    server.close();
  }
}
main().catch(e => { console.error(e); process.exitCode = 1; });
