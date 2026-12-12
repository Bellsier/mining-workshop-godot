// The page address alone picks the web save slot (no browser):  node slot-choice-unit.cjs
// Only "?world=1024" opens the development world's own slot; every other address keeps "slot:main".
// The switch address changes only the "world" parameter.
'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const source = fs.readFileSync(path.join(__dirname, '..', '..', 'scripts', 'workshop_web_save.js'), 'utf8');
const slotFor = search => {
  const context = { location: search === undefined ? undefined : { search }, URLSearchParams, URL };
  context.globalThis = context;
  vm.runInNewContext(source, context);
  return context.miningWorkshopSave.slotName();
};
const cases = [
  ['no address (worker or test page)', undefined, 'slot:main'], ['plain page', '', 'slot:main'],
  ['other query', '?debug=1', 'slot:main'], ['world=1024', '?world=1024', 'slot:preview-1024'],
  ['world=1024 with others', '?x=1&world=1024', 'slot:preview-1024'], ['other world value', '?world=512', 'slot:main'],
  ['case differs', '?World=1024', 'slot:main'], ['empty value', '?world=', 'slot:main'],
];
const api = (() => {
  const context = { location: { search: '' }, URLSearchParams, URL };
  context.globalThis = context;
  vm.runInNewContext(source, context);
  return context.miningWorkshopSave;
})();
// Switching worlds changes only "world"; other parameters and the fragment survive both ways.
const urls = [
  ['open from plain', 'http://127.0.0.1:8061/', true, 'http://127.0.0.1:8061/?world=1024'],
  ['open keeps others', 'http://127.0.0.1:8061/index.html?lang=ko#top', true, 'http://127.0.0.1:8061/index.html?lang=ko&world=1024#top'],
  ['open replaces another world value', 'http://h/?world=512&a=1', true, 'http://h/?world=1024&a=1'],
  ['back keeps others', 'http://h/?a=1&world=1024&b=2#x', false, 'http://h/?a=1&b=2#x'],
  ['back from only world', 'http://h/?world=1024', false, 'http://h/'],
];
let failed = 0;
for (const [name, href, to1024, expected] of urls) {
  try { assert.equal(api.worldUrl(href, to1024), expected); console.log('PASS url', name); }
  catch (error) { failed++; console.error('FAIL url', name, error.message); }
}
for (const [name, search, expected] of cases) {
  try { assert.equal(slotFor(search), expected); console.log('PASS', name, '->', expected); }
  catch (error) { failed++; console.error('FAIL', name, error.message); }
}
if (failed) { console.error(`SLOT CHOICE UNIT FAIL ${failed}`); process.exit(1); }
console.log('SLOT CHOICE UNIT PASS');
