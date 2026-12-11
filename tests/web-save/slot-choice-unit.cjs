// The page address alone picks the web save slot (no browser):  node slot-choice-unit.cjs
// Only "?world=1024" opens the development world's own slot; every other address keeps "slot:main".
'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const source = fs.readFileSync(path.join(__dirname, '..', '..', 'scripts', 'workshop_web_save.js'), 'utf8');
const slotFor = search => {
  const context = { location: search === undefined ? undefined : { search }, URLSearchParams };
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
let failed = 0;
for (const [name, search, expected] of cases) {
  try { assert.equal(slotFor(search), expected); console.log('PASS', name, '->', expected); }
  catch (error) { failed++; console.error('FAIL', name, error.message); }
}
if (failed) { console.error(`SLOT CHOICE UNIT FAIL ${failed}`); process.exit(1); }
console.log('SLOT CHOICE UNIT PASS');
