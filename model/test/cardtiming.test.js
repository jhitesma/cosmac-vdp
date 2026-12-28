// The card's bus timing model (model/cardtiming.js, Q-28): busworst on the model Elf
// with INPs answered as the card's service would have staged them, against every bench
// run there is (cardtiming.js's BENCH): the three builds measured on the Elf, at each
// clock they ran at. Not only the error rates: which tests fail, how many cycles a
// later drain applies, and the TPB -> entry bins `s` prints, which the first model
// never looked at (it fitted one night's totals and then mispredicted the lean build).
// The bands are wide where the model is known to be off (see the notes at each).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { busworst } from '../../tools/q28-timing.mjs';
import { FW_DIAG, FW_PROFILE, FW_LEAN, FW_LEAN_BELL, BENCH } from '../cardtiming.js';

const FRAMES = 240;
const runs = new Map();
const run = (p, mhz) => {
  const k = p.name + (p.bellSplit ? '+' : '') + mhz;
  if (!runs.has(k)) {
    const r = busworst(mhz * 1e6, p, FRAMES);
    assert.ok(r.rounds >= 8, `${mhz} MHz: ${r.rounds} rounds`);
    runs.set(k, r);
  }
  return runs.get(k);
};
const within = (x, lo, hi, what) => assert.ok(x >= lo && x <= hi, `${what}: ${x.toFixed(3)} not in ${lo} .. ${hi}`);

test('the bench table has every run the model is held to', () => {
  assert.deepEqual(BENCH.map(b => `${b.fw} ${b.mhz}`), ['FW_DIAG 1.8', 'FW_DIAG 4', 'FW_DIAG 4', 'FW_DIAG 5.04', 'FW_DIAG 6',
    'FW_PROFILE 6', 'FW_LEAN 4', 'FW_LEAN 4', 'FW_LEAN 5.04', 'FW_LEAN 6']);
});

test('fbdd85c (diagnostic): clean at 1.8 MHz; at 4 MHz 0.09 %, only in T4, a third of the cycles by a later drain', () => {
  assert.equal(run(FW_DIAG, 1.8).pct, 0);                           // bench: 0 of 2.76M
  const r = run(FW_DIAG, 4);
  within(r.pct, 0.01, 0.4, 'wrong %');                              // bench: 0.092, 0.088
  assert.equal(r.tests[0] + r.tests[1], 0, 'T1 + T2');              // bench: 0 in 680 rounds
  within(r.later, 30, 45, 'by later drain %');                      // bench: 35.8
  within(r.wait[1], 78, 93, 'TPB -> entry 0.3-0.5 us %');           // bench: 83
  within(r.wait[4] + r.wait[5] + r.wait[6], 2.5, 9, 'TPB -> entry over 1 us %');   // bench: 5.9
});

test('fbdd85c at 5.04 MHz: T4 (reads back to back) fails most of its checks, T1 and T2 hardly at all', () => {
  // the run the first rebuilt model missed (it said 3.3 %, T4 1.2 a round): its service
  // polled a whole poll late. A VDATA read's answer is staged ~1.9 us after its TPB, which
  // 4 MHz's budget (2.42 us) allows and 5.04 MHz's (1.92) does not
  const r = run(FW_DIAG, 5.04);
  within(r.pct, 5, 15, 'wrong %');                                  // bench: 7.74; the model: ~10
  within(r.perRound[3], 5, 16, 'T4 errors a round');                // bench: 9.71 of 16
  assert.ok(r.perRound[0] + r.perRound[1] < 2, 'T1 + T2');          // bench: 0.20 + 0.24
  within(r.later, 33, 46, 'by later drain %');                      // bench: 38.1
});

test('fbdd85c at 6 MHz fails (16.6 %), and its profile (fe8eb5b) about doubles that', () => {
  const d = run(FW_DIAG, 6), p = run(FW_PROFILE, 6);
  within(d.pct, 11, 22, 'fbdd85c wrong %');                         // bench: 16.6; the model: ~17
  within(d.later, 33, 46, 'by later drain %');                      // bench: 41.2
  within(p.pct, 22, 42, 'fe8eb5b wrong %');                         // bench: 31.6 (a knife edge: applyFirst)
  assert.ok(p.pct > 1.6 * d.pct, `the profile's cost: ${d.pct.toFixed(1)} -> ${p.pct.toFixed(1)} %`);
});

test('5bd8714 (lean) at 4 MHz is twenty times worse than fbdd85c, in T1 and T2', () => {
  const r = run(FW_LEAN, 4), d = run(FW_DIAG, 4);
  within(r.pct, 1.2, 3.2, 'wrong %');                               // bench: 2.02
  assert.ok(r.pct > 5 * d.pct, `lean ${r.pct.toFixed(2)} %, diagnostic ${d.pct.toFixed(2)} %`);
  within(r.perRound[0], 2, 7, 'T1 errors a round');                 // bench: 3.77
  within(r.perRound[1], 0.5, 4.5, 'T2 errors a round');             // bench: 1.75
  within(r.perRound[3], 0.3, 2.5, 'T4 errors a round');             // bench: 1.02
  assert.equal(r.tests[2], 0, 'T3');                                // bench: 0
  within(r.later, 0, 3, 'by later drain %');                        // bench: 0.9
  within(r.wait[4], 3.5, 7.5, 'TPB -> entry 1-1.5 us %');           // bench: 5.5 (behind the doorbell's lock)
});

test('5bd8714 at 6 MHz: 16 %, a quarter of first cycles entered late behind the handler before', () => {
  const r = run(FW_LEAN, 6);
  within(r.pct, 10, 20, 'wrong %');                                 // bench: 16.4; the model: ~13
  within(r.wait[2], 20, 35, 'TPB -> entry 0.5-0.75 us %');          // bench: 29.2
  within(r.later, 4, 11, 'by later drain %');                       // bench: 7.8
  within(r.perRound[1], 15, 35, 'T2 errors a round');               // bench: 23.8 if the screen's count did not wrap
  assert.ok(r.perRound[3] > 4, 'T4 fails');                         // bench: 16 of 16 (the model: ~8, see the report)
  assert.ok(r.perRound[2] < 0.5, 'T3 holds');                       // bench: 1 in 2445 rounds
});

test('5bd8714 at 5.04 MHz, where a line is 160 host clocks: T1 and T2 go with the starting phase', () => {
  // bench: 10.9 % wrong; T1 15.9, T2 0.75, T4 5.05 a round (one run, one phase)
  // (the model: all or nothing; the Elf had T1 failing and T2 not, which it does not reproduce)
  const at = clocks => busworst(5.04e6, { ...FW_LEAN, phase: clocks / 160 }, 120);
  const quiet = at(0), loud = at(11);
  within(quiet.pct, 3, 8, 'wrong %, lines clear of the selects');
  within(loud.pct, 9, 18, 'wrong %, lines on the selects');
  assert.ok(quiet.perRound[0] + quiet.perRound[1] < 3 && loud.perRound[0] + loud.perRound[1] > 30,
    `T1 + T2 a round: ${(quiet.perRound[0] + quiet.perRound[1]).toFixed(1)} and ${(loud.perRound[0] + loud.perRound[1]).toFixed(1)}`);
  within(quiet.perRound[3], 1.5, 9, 'T4 errors a round');             // bench: 5.05
});

test('what the model blames at 4 MHz: the doorbell\'s interrupts-off raster (a prediction, not a fit)', () => {
  const r = run(FW_LEAN_BELL, 4);
  assert.ok(r.pct < 0.3, `with the lock cut to the drain and restage: ${r.pct.toFixed(2)} %`);
});
