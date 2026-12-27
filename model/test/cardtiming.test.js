// The card's bus timing model (model/cardtiming.js, Q-28): busworst on the model Elf
// with INPs answered as the card's service would have staged them. Its costs are
// fitted to the bench (2026-12-27): these keep the fit where the bench put it, and
// keep the candidate designs' predictions in view.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { busworst } from '../../tools/q28-timing.mjs';
import { FW_2026_12_27, FW_LEAN, FW_LEAN_AHEAD_DMA } from '../cardtiming.js';

const wrong = (mhz, p, frames = 30) => {
  const { m, rounds } = busworst(mhz * 1e6, p, frames);
  assert.ok(rounds >= 2, `${mhz} MHz: ${rounds} rounds`);
  return 100 * m.inpWrong / m.inpCard;
};

test('fitted to the bench: tonight\'s firmware is clean at 1.79 MHz, nearly at 4, fails at 6', () => {
  assert.equal(wrong(1.79, FW_2026_12_27), 0);           // bench: 0
  assert.ok(wrong(4, FW_2026_12_27) < 1);                // bench: 0.09 %
  const w6 = wrong(6, FW_2026_12_27);                    // bench: 16.6 %
  assert.ok(w6 > 8 && w6 < 25, `6 MHz: ${w6.toFixed(2)} %`);
  // the profile build: ~55 more cycles before staging, ~20 after (bench: 31.6 %)
  const prof = { ...FW_2026_12_27, pre: FW_2026_12_27.pre + 55, post: FW_2026_12_27.post + 20 };
  const wp = wrong(6, prof);
  assert.ok(wp > w6 && wp < 50, `6 MHz, profile: ${wp.toFixed(2)} %`);
});

test('the lean PIO path (Q-28 fixes 1 + 3) is clean to 5 MHz in the model', () => {
  for (const mhz of [1.79, 3.2, 4, 5]) assert.equal(wrong(mhz, FW_LEAN), 0, `${mhz} MHz`);
  assert.ok(wrong(6.46, FW_LEAN) < 2);
});

test('with the next answer staged ahead and selects by DMA (fixes 4 + 5): clean to 8 MHz', () => {
  for (const mhz of [4, 6.46, 8]) assert.equal(wrong(mhz, FW_LEAN_AHEAD_DMA), 0, `${mhz} MHz`);
});
