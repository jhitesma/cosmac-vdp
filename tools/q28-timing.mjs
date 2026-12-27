#!/usr/bin/env node
// Q-28: busworst on the reference model with the card's bus timing (model/cardtiming.js),
// at each host clock: the share of INPs answered stale, busworst's own totals, and the
// staging time's bins as the card's `s` prints them. Compare with the bench.
//   node tools/q28-timing.mjs [--frames N] [--mhz 1.79,4,6] [--set key=value,...] [--fw NAME]
import { readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { assemble } from '../model/asm1802.js';
import { Machine } from '../model/machine.js';
import * as T from '../model/cardtiming.js';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const args = process.argv.slice(2);
const opt = (k, d) => { const i = args.indexOf(k); return i >= 0 ? args[i + 1] : d; };
const frames = +opt('--frames', 30);
const mhz = opt('--mhz', '1.79,3.19,4,6,6.46').split(',').map(Number);
const fw = T[opt('--fw', 'FW_2026_12_27')];
const set = Object.fromEntries((opt('--set', '') || '').split(',').filter(Boolean)
  .map(kv => { const [k, v] = kv.split('='); return [k, +v]; }));

export function busworst(hz, params, nframes) {
  const { out, syms: S } = assemble(readFileSync(join(root, 'bringup', 'hwtest', 'busworst.asm'), 'utf8'));
  const timing = new T.CardTiming(params);
  const m = new Machine({ clockHz: hz, timing });
  m.vdp.renderLine = () => {};
  for (const [a, b] of out) m.mem[a] = b;          // the rest 00, as a DMA load leaves it
  m.runFrames(nframes);
  const t = m.mem.slice(S.TOT, S.TOT + 12);
  const word = i => t[2 * i] << 8 | t[2 * i + 1];
  return { m, timing, tests: [0, 1, 2, 3, 4].map(word), rounds: word(5) };
}

const bounds = [500, 1000, 1400, 2000, 5000, 10000];
if (import.meta.url === `file://${process.argv[1]}`) {
  console.log('params', JSON.stringify({ ...fw, ...set }));
  for (const f of mhz) {
    const { m, timing, tests, rounds } = busworst(f * 1e6, { ...fw, ...set }, frames);
    const bins = new Array(7).fill(0);
    for (const l of timing.lat) { let b = 0; while (b < 6 && l > bounds[b]) b++; bins[b]++; }
    const pct = (a, b) => (b ? (100 * a / b).toFixed(2) : '-') + ' %';
    console.log(`${f.toFixed(2)} MHz: ${rounds} rounds, T1-T5 ${tests.join(' / ')}; INP wrong ${m.inpWrong} of ${m.inpCard}` +
      ` (${pct(m.inpWrong, m.inpCard)}); staging ${bins.join(' / ')}, within 1.4 us ${pct(bins[0] + bins[1] + bins[2], timing.lat.length)};` +
      ` landed in a service ${pct(timing.inService, timing.lat.length)}`);
  }
}
