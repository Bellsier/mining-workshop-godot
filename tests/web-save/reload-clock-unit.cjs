// Regression cases for the reload clock tolerance (no browser):  node reload-clock-unit.cjs
// The tolerance must accept the few seconds a reload takes and still catch a clock that goes back,
// jumps, resets, disappears or turns into something that is not a number.
'use strict';
const assert = require('node:assert/strict');
const { checkReloadClock } = require('./reload-clock.cjs');

const rec = value => ({ state: value === undefined ? {} : { active_seconds: value } });
const passes = [
  ['unchanged', 120, 120], ['+2 s while the page booted', 120, 122], ['fractional', 10.25, 10.75],
  ['exactly at the limit', 100, 160], ['old save without the clock', undefined, 3],
];
const fails = [
  ['went back 1 s', 120, 119], ['reset to 0', 900, 0], ['jumped 61 s', 100, 161], ['jumped an hour', 100, 3700],
  ['missing after reload', 120, undefined], ['string', 120, '122'], ['NaN', 120, NaN], ['Infinity', 120, Infinity],
  ['negative', 0, -5], ['null', 120, null],
];
let failed = 0;
for (const [name, before, after] of passes) {
  try { checkReloadClock(rec(before), rec(after)); console.log('PASS accepts', name); }
  catch (e) { failed++; console.log('FAIL should accept', name, '-', e.message); }
}
for (const [name, before, after] of fails) {
  try { checkReloadClock(rec(before), rec(after)); failed++; console.log('FAIL should reject', name); }
  catch (e) { assert.ok(e instanceof assert.AssertionError); console.log('PASS rejects', name); }
}
if (failed) { console.log('RELOAD CLOCK UNIT FAIL', failed); process.exit(1); }
console.log('RELOAD CLOCK UNIT PASS');
