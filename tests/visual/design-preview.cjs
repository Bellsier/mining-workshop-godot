const assert = require('node:assert/strict');
const { mkdir, writeFile } = require('node:fs/promises');
const path = require('node:path');
const { setTimeout: delay } = require('node:timers/promises');
const { chromium, devices } = require('playwright');
const { PNG } = require('pngjs');
const { serve, position, ready } = require('./browser.cjs');
const { SLOT, raw, read, replace, legacy } = require('../web-save/store.cjs');
const fixture = require('./world-seed-42.json');

const baseline = 'mining-workshop-godot';
const design = baseline + '-village-design-preview';
const baselineDir = '/userfs/godot/app_userdata/Mining Workshop - Godot trial';
const designDir = '/userfs/godot/app_userdata/Mining Workshop - Village Design Preview';
const [web, output] = process.argv.slice(2);
const spawn = { x: 128, y: 0, scene: 'WorldMap' };
const fixedSave = {
  ...fixture, gold: 10, inventory: {},
  position: { ...spawn, scene: 'res://scenes/world/world_map.tscn' },
};

async function openGame(page, origin, variant) {
  await page.goto(origin + '/' + variant + '/index.html');
  await ready(page);
}

async function waitForSave(page, database, predicate) {
  for (let attempt = 0; attempt < 100; attempt++) {
    const saved = await read(page, database);
    if (saved && predicate(saved.state)) return saved;
    await delay(200);
  }
  throw new Error('Expected the running game to write a save in ' + database);
}

async function verifyIsolation(browser, origin) {
  const context = await browser.newContext();
  try {
    const fixturePage = await context.newPage();
    await fixturePage.goto(origin + '/__qa_fixture');
    await replace(fixturePage, { ...fixedSave, gold: 357 }, baseline);
    const original = await raw(fixturePage, 'get', SLOT, undefined, baseline);
    const originalLegacy = { version: 1, state: { ...fixedSave, gold: 428 } };
    await legacy(fixturePage, baselineDir, originalLegacy);
    await fixturePage.evaluate(database => new Promise(resolve => {
      void navigator.locks.request(database + ':slot:main', () => {
        resolve();
        return new Promise(() => {});
      });
    }), baseline);
    assert.equal(await read(fixturePage, design), undefined);
    const game = await context.newPage();
    await openGame(game, origin, 'design');
    const first = await waitForSave(game, design, state => state.gold === 0);
    assert.equal(first.migratedFrom ?? '', '');
    assert.equal(await game.evaluate(() => window.miningWorkshopSave.state.legacyKeys[0]), designDir);
    await game.close();
    assert.deepEqual(await raw(fixturePage, 'get', SLOT, undefined, baseline), original);
    assert.deepEqual(await legacy(fixturePage, baselineDir), originalLegacy);
    await replace(fixturePage, fixedSave, design);
    const restored = await context.newPage();
    await openGame(restored, origin, 'design');
    await restored.waitForFunction(() => window.miningWorkshopSave?.state.lockHeld);
    assert.equal(await restored.evaluate(() => window.miningWorkshopSave.state.legacyKeys[0]), designDir);
    await restored.close();
    assert.deepEqual(await raw(fixturePage, 'get', SLOT, undefined, baseline), original);
    console.log('Web save isolation PASS (same origin, separate locks and stores, original legacy and current records intact)');
  } finally {
    await context.close();
  }
}

async function capture(browser, origin, variant, view) {
  const mobile = view.name === 'mobile-day';
  const context = await browser.newContext({
    ...(mobile ? devices['Pixel 7'] : {}), viewport: view.viewport, screen: view.viewport,
    deviceScaleFactor: 1, locale: 'ko-KR',
  });
  try {
    await context.route('**/*', route => route.request().url().startsWith(origin + '/') ?
      route.continue() : route.abort());
    await context.addInitScript(clock => { Date.now = () => clock; }, view.clock);
    const page = await context.newPage();
    const errors = [];
    page.on('pageerror', error => errors.push(String(error)));
    page.on('console', message => {
      if (message.type() === 'error') errors.push(message.text());
    });
    const database = variant === 'baseline' ? baseline : design;
    await page.goto(origin + '/__qa_fixture');
    await replace(page, fixedSave, database);
    await openGame(page, origin, variant);
    await page.waitForFunction(() => window.miningWorkshopSave?.state.lockHeld);
    await delay(800);
    assert.deepEqual(await position(page), spawn);
    assert.deepEqual(errors, []);
    const shot = await page.screenshot({ path: path.join(output, variant + '-' + view.name + '.png') });
    return PNG.sync.read(shot);
  } finally {
    await context.close();
  }
}

async function main() {
  await mkdir(output, { recursive: true });
  const server = await serve(path.resolve(web));
  const browser = await chromium.launch({
    headless: true, executablePath: process.env.VISUAL_QA_CHROMIUM,
    args: ['--use-gl=angle', '--use-angle=swiftshader', '--enable-unsafe-swiftshader'],
  });
  try {
    let isolationFailure;
    try {
      await verifyIsolation(browser, server.origin);
    } catch (error) {
      isolationFailure = error;
      console.error('Web save isolation failed:', error);
    }
    for (const view of [
      { name: 'desktop-day', viewport: { width: 960, height: 540 }, clock: 0 },
      { name: 'desktop-dusk', viewport: { width: 960, height: 540 }, clock: 240000 },
      { name: 'mobile-day', viewport: { width: 568, height: 320 }, clock: 0 },
    ]) {
      const before = await capture(browser, server.origin, 'baseline', view);
      const after = await capture(browser, server.origin, 'design', view);
      assert.equal(before.width, after.width);
      assert.equal(before.height, after.height);
      assert.notDeepEqual(before.data, after.data);
      const comparison = new PNG({ width: before.width * 2, height: before.height });
      PNG.bitblt(before, comparison, 0, 0, before.width, before.height, 0, 0);
      PNG.bitblt(after, comparison, 0, 0, after.width, after.height, before.width, 0);
      await writeFile(path.join(output, view.name + '-comparison.png'), PNG.sync.write(comparison));
      console.log('Matched real capture PASS: ' + view.name);
    }
    if (isolationFailure) throw isolationFailure;
  } finally {
    await browser.close();
    server.close();
  }
}

main().catch(error => { console.error(error); process.exitCode = 1; });
