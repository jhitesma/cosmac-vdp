#!/usr/bin/env node
// Q-28: busworst on the reference model with the card's bus timing (model/cardtiming.js),
// beside the bench (cardtiming.js's BENCH): the share of INPs answered stale, busworst's
// own errors per round, and the card's meters as `s` prints them.
//   node tools/q28-timing.mjs                 every bench run, model against bench
//   node tools/q28-timing.mjs --fw FW_LEAN --mhz 4,5,6 [--frames N] [--set key=value,...]
import { readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { assemble } from '../model/asm1802.js';
import { Machine } from '../model/machine.js';
import * as T from '../model/cardtiming.js';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
let prog;

// busworst for nframes frames at hz. Returns the card's checker (wrong of inps), the
// program's own errors per round and the model's meters.
// The card's CLKOUT is clk_sys / n (hostclk.c): the clock nearest to hz that it can make.
// It matters: at 5.04 MHz (252 / 50) a line is exactly 160 host clocks, so busworst's loops
// (T1 272 clocks, T2 528) meet the line at only ten phases, and T1 / T2's errors are all
// or nothing with where those fall; at 4.0 (/ 63: 126.98 clocks a line) and 6.0 (/ 42:
// 190.48) they sweep every phase.
export const cardClock = hz => T.SYS_HZ / Math.round(T.SYS_HZ / hz);

// busworst over `phases` starting phases of the line against the program (the model's one
// free initial condition), averaged; min / max of the wrong % in `range`.
export function busworstPhases(hz, params, nframes, phases = 4) {
  const rs = [];
  for (let i = 0; i < phases; i++) rs.push(busworst(hz, { ...params, phase: i / phases + 0.037 * i }, nframes));
  const avg = f => rs.reduce((a, r) => a + f(r), 0) / rs.length;
  return {
    rounds: Math.round(avg(r => r.rounds)), pct: avg(r => r.pct), range: [Math.min(...rs.map(r => r.pct)), Math.max(...rs.map(r => r.pct))],
    perRound: [0, 1, 2, 3, 4].map(i => avg(r => r.perRound[i])), wrongPerRound: avg(r => r.wrongPerRound),
    perRoundRange: [0, 1, 2, 3, 4].map(i => [Math.min(...rs.map(r => r.perRound[i])), Math.max(...rs.map(r => r.perRound[i]))]),
    later: avg(r => r.later), mid: avg(r => r.mid), wait: rs[0].wait.map((_, i) => avg(r => r.wait[i])),
  };
}

export function busworst(hz, params, nframes) {
  hz = cardClock(hz);
  prog ||= assemble(readFileSync(join(root, 'bringup', 'hwtest', 'busworst.asm'), 'utf8'));
  const { out, syms: S } = prog;
  const timing = new T.CardTiming(params);
  const m = new Machine({ clockHz: hz, timing });
  m.vdp.renderLine = () => {};
  for (const [a, b] of out) m.mem[a] = b;          // the rest 00, as a DMA load leaves it
  m.runFrames(nframes);
  const t = m.mem.slice(S.TOT, S.TOT + 12);
  const word = i => t[2 * i] << 8 | t[2 * i + 1];
  const rounds = word(5), mt = timing.m;
  const first = mt.wait.reduce((a, b) => a + b, 0);
  return {
    m, timing, rounds, tests: [0, 1, 2, 3, 4].map(word),
    pct: m.inpCard ? 100 * m.inpWrong / m.inpCard : 0,
    perRound: [0, 1, 2, 3, 4].map(i => (rounds ? word(i) / rounds : 0)),
    wrongPerRound: rounds ? m.inpWrong / (m.inpCard / 1536) : 0,
    later: 100 * mt.path[2] / (mt.ours || 1), mid: 100 * mt.mid / (mt.ours || 1),
    wait: mt.wait.map(x => 100 * x / (first || 1)),
  };
}

const f2 = x => (x == null ? '   ?' : x.toFixed(2).padStart(6));
const pcts = a => a.map(x => x.toFixed(1)).join(' / ');

if (import.meta.url === `file://${process.argv[1]}`) {
  const args = process.argv.slice(2);
  const opt = (k, d) => { const i = args.indexOf(k); return i >= 0 ? args[i + 1] : d; };
  const frames = +opt('--frames', 240);
  const set = Object.fromEntries((opt('--set', '') || '').split(',').filter(Boolean)
    .map(kv => { const [k, v] = kv.split('='); return [k, +v]; }));
  const show = (name, mhz, b) => {
    const r = busworstPhases(mhz * 1e6, { ...T[name], ...set }, frames, +opt('--phases', 4));
    console.log(`${name} at ${(cardClock(mhz * 1e6) / 1e6).toFixed(3)} MHz (${r.rounds} rounds a phase)`);
    console.log(`  wrong INPs  model ${f2(r.pct)} % (by phase ${r.range.map(x => x.toFixed(2)).join(' .. ')})` + (b ? `   bench ${f2(b.pct)} %   (${b.note})` : ''));
    console.log(`  per round T1-T5   model ${r.perRound.map(f2).join(' ')}` +
      (b?.tests ? `\n                    bench ${b.tests.map(f2).join(' ')}` : ''));
    console.log(`  later drain / landed in a service   model ${f2(r.later)} / ${f2(r.mid)} %` +
      (b?.later != null ? `   bench ${f2(b.later)} / ${f2(b.mid)} %` : ''));
    console.log(`  TPB -> entry %   model ${pcts(r.wait)}`);
    if (b?.wait) { const n = b.wait.reduce((x, y) => x + y, 0); console.log(`                   bench ${pcts(b.wait.map(x => 100 * x / n))}`); }
  };
  if (opt('--fw')) for (const f of opt('--mhz', '1.8,4,5,6,6.46').split(',')) show(opt('--fw'), +f, null);
  else for (const b of T.BENCH) show(b.fw, b.mhz, b);
}
