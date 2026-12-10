// The active play clock across a page reload: kept, and moved forward only by about the time the reload took.
// Used by run.cjs (verifyReload); reload-clock-unit.cjs checks that a real regression still fails.
'use strict';
const assert = require('node:assert/strict');

const MAX_RELOAD_SECONDS = 60;

function clockOf(record, which) {
  const value = record && record.state ? record.state.active_seconds : undefined;
  if (value === undefined && which === 'expected') return 0; // saves from before the clock existed
  assert.ok(typeof value === 'number' && Number.isFinite(value) && value >= 0,
    which + ' active_seconds is a finite number >= 0 (got ' + JSON.stringify(value) + ')');
  return value;
}

// Throws unless reloaded.active_seconds - expected.active_seconds is within 0..maxSeconds.
function checkReloadClock(expected, reloaded, maxSeconds = MAX_RELOAD_SECONDS) {
  const moved = clockOf(reloaded, 'reloaded') - clockOf(expected, 'expected');
  assert.ok(moved >= 0, 'active play clock went backwards across reload (' + moved + ' s)');
  assert.ok(moved <= maxSeconds, 'active play clock jumped ' + moved + ' s across reload (limit ' + maxSeconds + ' s)');
  return moved;
}

module.exports = { checkReloadClock, MAX_RELOAD_SECONDS };
