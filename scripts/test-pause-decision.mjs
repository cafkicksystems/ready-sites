/* OP-1P: the pause decision is one pure function (pause.js). This proves its edges,
   including the one that matters most: a pause whose date has passed stops hiding the shop
   without anyone running a job or writing an extra audit row. */
import { pauseDecision } from '../pause.js';

const now = Date.parse('2026-12-21T12:00:00Z');
const cases = [
  ['not paused',              { paused: false },                                        false, false],
  ['paused, open ended',      { paused: true, reason: 'x' },                             true, false],
  ['paused, until in future', { paused: true, reason: 'x', until: '2026-12-22T00:00:00Z' }, true, false],
  ['paused, until passed',    { paused: true, reason: 'x', until: '2026-12-20T00:00:00Z' }, false, true],
  ['paused, until unreadable',{ paused: true, reason: 'x', until: 'not-a-date' },         true, false],
  ['no state at all',         null,                                                      false, false]
];
let bad = 0;
for (const [name, state, wantPaused, wantExpired] of cases) {
  const d = pauseDecision(state, now);
  const ok = d.paused === wantPaused && d.expired === wantExpired;
  if (!ok) bad++;
  console.log((ok ? 'PASS' : 'FAIL') + '  ' + name + '  ' + JSON.stringify(d));
}
console.log(bad ? 'FAILED: ' + bad + ' case(s)' : 'all ' + cases.length + ' cases pass');
process.exit(bad ? 1 : 0);
