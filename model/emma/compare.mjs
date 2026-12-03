// Compare model/cpu1802.js with Emma 02's CPU (the emma1802 binary built from shim.cpp),
// step by step: every register, D, DF, X, P, T, Q, IE, idle, cycle count, and every
// OUT, INP and memory write, in order.
//
// usage: node compare.mjs EMMA_BIN WORK_DIR [runs] [steps] [prog.json ...]
//
// Random runs: a random 64 KiB image, with EF lines and the INP bus random every step and
// INT asserted in random bursts. Directed runs: assembled programs (asm1802.py JSON) at
// 0000, rest of memory 00, INT pulsed regularly. Fails on the first difference in any run,
// or if some opcode never executed.
//
// Known accounting difference, allowed here: Emma counts the IDL instruction as 3 cycles
// (S0, S1, and one idle S1 in cpuCycleFinalize); the model counts it as 2 and each later
// idle S1 as 1. Both then count 1 per idle cycle.

import { execFileSync } from 'node:child_process';
import { readFileSync, writeFileSync, mkdirSync } from 'node:fs';
import { join } from 'node:path';
import { CPU1802 } from '../cpu1802.js';

const [emma, work, runsArg = '1000', stepsArg = '4000', ...progs] = process.argv.slice(2);
const RUNS = +runsArg, STEPS = +stepsArg;
mkdirSync(work, { recursive: true });

let seed = 0x1802;
const rnd = () => { seed = (Math.imul(seed, 1103515245) + 12345) >>> 0; return seed >>> 16 & 0xFF; };

function randomStim(steps, intChance, intMax) {
  const s = new Uint8Array(steps * 4);
  let held = 0;
  for (let k = 0; k < steps; k++) {
    if (held === 0 && rnd() < intChance) held = 1 + rnd() % intMax;
    s[k * 4] = rnd() & 15; s[k * 4 + 1] = rnd(); s[k * 4 + 2] = held > 0 ? 1 : 0;
    if (held > 0) held--;
  }
  return s;
}

const seen = new Uint32Array(256);
const tally = { steps: 0, interrupts: 0, idleWakes: 0, pageEdge: 0, op68: 0 };

function run(name, image, stim) {
  writeFileSync(join(work, 'image.bin'), image);
  writeFileSync(join(work, 'stim.bin'), stim);
  const lines = execFileSync(emma, [join(work, 'image.bin'), join(work, 'stim.bin')],
    { maxBuffer: 1 << 30 }).toString().split('\n');

  const mem = image.slice(), ev = [];
  let k = 0;
  const bus = {
    read: a => mem[a],
    write: (a, v) => { mem[a] = v; ev.push(`w ${a} ${v}`); },
    out: (n, v) => ev.push(`o ${n} ${v}`),
    inp: n => { const v = stim[k * 4 + 1]; ev.push(`i ${n} ${v}`); return v; },
    ef: n => (stim[k * 4] >> (n - 1)) & 1,
  };
  const cpu = new CPU1802(bus);
  let li = 0;
  for (k = 0; k < stim.length / 4; k++) {
    cpu.int = stim[k * 4 + 2] !== 0;
    const intNow = cpu.int && cpu.ie, wasIdle = cpu.idle, pc = cpu.r[cpu.p], op = mem[pc];
    ev.length = 0;
    const c = cpu.step();
    const isInstr = !intNow && !wasIdle;
    if (intNow) { tally.interrupts++; if (wasIdle) tally.idleWakes++; }
    if (isInstr) {
      seen[op]++;
      if (op === 0x68) tally.op68++;
      if ((op >> 4) === 3 && op !== 0x38 && (pc & 0xFF) === 0xFE) tally.pageEdge++;
    }
    tally.steps++;

    const want = [];
    while (li < lines.length && lines[li] && lines[li][0] !== 's') want.push(lines[li++]);
    const sline = lines[li++];
    if (!sline) fail(name, k, `Emma's trace ended early`);
    const e = sline.split(' ').slice(1).map(Number);
    const emmaCycles = e[0] - (isInstr && op === 0x00 ? 1 : 0);
    const st = cpu.state();
    const got = [c, st.d, st.df, st.x, st.p, st.t, st.q, st.ie, st.idle, ...st.r];
    const wantSt = [emmaCycles, ...e.slice(1)];
    if (got.join(' ') !== wantSt.join(' ') || ev.join('|') !== want.join('|')) {
      const what = intNow ? 'interrupt response' : wasIdle ? 'idle cycle' :
        `op ${op.toString(16).padStart(2, '0')} at ${pc.toString(16).padStart(4, '0')}`;
      fail(name, k, `${what}\n  model: ${fmt(got)}  [${ev.join(', ')}]\n  emma:  ${fmt(wantSt)}  [${want.join(', ')}]`);
    }
  }
}

function fmt(a) {
  const [c, d, df, x, p, t, q, ie, idle, ...r] = a;
  return `c=${c} D=${d} DF=${df} X=${x} P=${p} T=${t} Q=${q} IE=${ie} idle=${idle} R=${r.map(v => v.toString(16)).join(',')}`;
}
function fail(name, k, msg) { console.log(`FAIL ${name}, step ${k}: ${msg}`); process.exit(1); }

for (let n = 0; n < RUNS; n++) {
  const image = new Uint8Array(65536);
  for (let i = 0; i < image.length; i++) image[i] = rnd();
  run(`random run ${n}`, image, randomStim(STEPS, 4, 24));
}
for (const p of progs) {
  const image = new Uint8Array(65536);
  image.set(JSON.parse(readFileSync(p, 'utf8')).rom);
  const stim = randomStim(STEPS * 4, 0, 1);
  for (let k = 0; k < STEPS * 4; k++) stim[k * 4 + 2] = k % 97 < 3 ? 1 : 0;   // INT pulses
  run(p, image, stim);
}

const missing = [...seen.keys()].filter(o => seen[o] === 0);
if (missing.length) fail('coverage', 0, `opcodes never executed: ${missing.map(o => o.toString(16)).join(' ')}`);
console.log(`ok   CPU matches Emma 02: ${RUNS} random runs + ${progs.length} programs, ${tally.steps} steps, ` +
  `all 256 opcodes, ${tally.interrupts} interrupts (${tally.idleWakes} from IDL), ` +
  `${tally.pageEdge} short branches at xxFE, ${tally.op68} x 68`);
