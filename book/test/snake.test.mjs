// Chapter 18, Inside SNAKE: the listings against snake.asm, and every
// number the page quotes, measured on the model the way the page says.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { elf, example, checkListings, BOOK, ROOT, FRAME_IT } from './harness.mjs';

const S = 'snake';
const SRC = example(S, 'snake.asm');
const VARS = 0x7800, V_DEMO = 27;

// SNAKE as the page discusses it is web/examples/snake.asm, byte for byte
test('book/examples/snake/snake.asm is web/examples/snake.asm', () => {
  assert.equal(SRC, readFileSync(join(ROOT, 'web/examples/snake.asm'), 'utf8'));
});

// Run `frames` frames from power-on, timing every call from the call
// instruction to the return to the caller (SCRT: SEP R4 ... SEP R5 and
// RET; fast: SEP R1 or SEP R0 ... SEP R3), and the work of each frame
// outside WAITVB's two loops.
function profile(src, frames, { onCall } = {}) {
  const e = elf(src);
  const names = {};
  for (const [k, v] of Object.entries(e.syms)) names[v] ??= k;
  const calls = {}, frameLog = [], stack = [];
  const W0 = e.sym('WAITVB'), W1 = e.sym('WV2') + 4;
  let called = new Set(), t0 = e.mc, wait = 0, f = e.frames;
  const end = e.frames + frames;
  while (e.frames < end) {
    const cpu = e.cpu, pc = e.pc, op = e.mem[pc];
    if (cpu.p === 3 && op === 0xD4) {
      const name = names[(e.mem[pc + 1] << 8) | e.mem[pc + 2]];
      stack.push({ name, ret: pc + 3, t0: e.mc, r2: cpu.r[2], info: onCall?.(name, e) });
    } else if (cpu.p === 3 && (op === 0xD1 || op === 0xD0))
      stack.push({ name: op === 0xD1 ? 'DRAWP' : 'NEXTP', ret: pc + 1, t0: e.mc, r2: cpu.r[2] });
    const c = e.step();
    if (pc >= W0 && pc < W1) wait += c;
    while (stack.length) {
      const t = stack[stack.length - 1];
      if (!(cpu.p === 3 && e.pc === t.ret && cpu.r[2] === t.r2)) break;
      stack.pop();
      (calls[t.name] ??= []).push({ it: (e.mc - t.t0) / 2, info: t.info, inner: t.inner ?? 0 });
      if (stack.length && t.name === 'THINK') stack[stack.length - 1].inner = (e.mc - t.t0) / 2;
      called.add(t.name);
    }
    if (e.frames !== f) {
      f = e.frames;
      frameLog.push({ it: (e.mc - t0 - wait) / 2, demo: e.mem[VARS + V_DEMO], called });
      called = new Set(); t0 = e.mc; wait = 0;
    }
  }
  return { e, calls, frameLog };
}
const its = (p, n) => p.calls[n].map(c => c.it);
const max = a => Math.max(...a), min = a => Math.min(...a);
const median = a => { const s = a.slice().sort((x, y) => x - y); return s[s.length >> 1]; };
const mean = a => a.reduce((x, y) => x + y, 0) / a.length;
const pct = it => Math.round(it / FRAME_IT * 100);

// The string TEXT is about to draw: R8 -> attribute, characters, 0
const textLen = (name, e) => {
  if (name !== 'TEXT') return;
  let a = e.r(8) + 1, n = 0;
  while (e.mem[a + n]) n++;
  return n;
};

// 8,000 frames from power-on: the title, then the demo from frame 600
const P = profile(SRC, 8000, { onCall: textLen });
// frames of the demo's play loop (no level start, no iris, no game over)
const LEVELWORK = ['IRIS', 'STATUS', 'WRECTS', 'TEXTS', 'CLEARL1'];
const PLAYF = P.frameLog.filter(f => f.demo === 1 && f.called.has('WAITVB') && !LEVELWORK.some(n => f.called.has(n)));
const QUIET = ['MOVE', 'SHIMSTEP', 'SPAWN', 'STATUS1', 'DRAWP'];

test('the cost bars: each routine with its call and return', () => {
  const one = n => { const v = new Set(its(P, n)); assert.equal(v.size, 1, `${n}: ${[...v]}`); return [...v][0]; };
  assert.equal(one('KEYED'), 43);
  assert.equal(one('FLOORSC'), 58);
  assert.equal(one('DRAWP'), 69);
  assert.equal(one('NEXTP'), 20);
  assert.equal(one('CLEARL1'), 262);
  assert.equal(one('TAILMV'), 259);
  assert.equal(one('SHIMSTEP'), 450);
  assert.equal(one('RAND'), 72);
  assert.equal(max(its(P, 'STATUS1')), 523);
  assert.equal(max(its(P, 'SPAWN')), 829);
  assert.equal(one('CARDINIT'), 13694);
  assert.equal(one('BWAIT'), 36);
  assert.deepEqual([...new Set(its(P, 'WREGS'))].filter(v => v === 88 || v === 61).sort(), [61, 88]);
  assert.ok(its(P, 'PALW').includes(122));
  // TEXT of a full 80-character line, the status bar's
  const t80 = P.calls.TEXT.filter(c => c.info === 80).map(c => c.it);
  assert.ok(t80.length);
  assert.equal(max(t80), 2430);
  assert.equal(max(its(P, 'TEXT')), 2430);
  // a move, less the demo's thinking (THINK with its call)
  const own = P.calls.MOVE.map(c => c.it - c.inner);
  assert.ok(P.calls.MOVE.every(c => c.inner > 0));
  assert.equal(median(own), 643);
  assert.equal(Math.round(mean(its(P, 'THINK')) / 10) * 10, 560);
  // the clear by OUT, computed: 9,600 OUTs of one instruction time each
  assert.equal(9600 / FRAME_IT > 5, true);
});

test('frames of play: quiet 11 %, a move 75 % at the median, the worst 93 %', () => {
  const quiet = PLAYF.filter(f => !QUIET.some(n => f.called.has(n))).map(f => f.it);
  const moves = PLAYF.filter(f => f.called.has('MOVE')).map(f => f.it);
  assert.ok(quiet.length > 1000 && moves.length > 500);
  assert.equal(median(quiet), 204.5);
  assert.equal(pct(median(quiet)), 11);
  assert.equal(median(moves), 1399);
  assert.equal(pct(median(moves)), 75);
  assert.equal(max(moves), 1735);
  assert.equal(pct(max(moves)), 93);
  assert.ok(max(PLAYF.map(f => f.it)) < FRAME_IT, 'a frame of play ran late');
});

test('boot: what CARDINIT streams, and the time it takes', () => {
  const e = elf(SRC);
  assert.equal(e.sym('NTILES') * 32, 6752);
  assert.equal(e.sym('STACK'), 0x7FF0);
  assert.equal(SRC.replace(/\n$/, '').split('\n').length, 3174);
  const marker = SRC.split('\n').findIndex(l => l.startsWith('; ==== generated by tools/snake.py'));
  assert.ok(3174 - marker > 690 && 3174 - marker < 710);
  assert.equal(e.sym('DTAB'), 0x0E00);            // 3.5 KB of code before the tables
  assert.equal(e.sym('DATAEND'), 0x3B60);
  assert.equal([...e.out.keys()].length, 14057);
  assert.equal(e.sym('NTILES'), 211);
  assert.equal(e.sym('V_SPAWN') + 1, 42);          // variables
  assert.equal(160 * 8, 1280);                     // METAD: 5 x 32 metacells of 8 bytes
  assert.equal(12 * 48, 576);
  assert.equal(13694 / 111861 > 0.12 && 13694 / 111861 < 0.125, true);
});

test('DRAWP: 67 instructions against TRAIL\'s 75', () => {
  const body = s => { const a = s.indexOf('\nDRAWP:'), b = s.indexOf('BR DRAWP-1', a); return s.slice(a + 1, s.indexOf('\n', b)).split('\n').length; };
  assert.equal(body(SRC), 67);
  assert.equal(body(example('ch17-budget', 'trail.asm')), 75);
});

test('exercise 5: a shimmer of 240 palette bytes costs 528', () => {
  const src = SRC.replace('        LDI 192 / 8\n', '        LDI 240 / 8\n');
  assert.notEqual(src, SRC);
  const p = profile(src, 1500);
  assert.deepEqual([...new Set(its(p, 'SHIMSTEP'))], [528]);
});

test('exercise 4: the walls pulse, and no frame of play runs late', () => {
  const src = example(S, 'ex4-walls.asm');
  const p = profile(src, 3000);
  const e = p.e, PAL0 = e.sym('PAL0'), WALLB = e.sym('WALLB');
  const lit = e.peek(WALLB, 48), dim = e.peek(PAL0 + 7 * 48, 48);
  // bank 7 is one of the two, and both were shown during the demo
  const seen = new Set();
  const e2 = elf(src);
  e2.run({ frames: 700 });
  for (let i = 0; i < 200; i++) {
    e2.run({ frames: 1 });
    const b = Array.from(e2.pal.subarray(7 * 48, 8 * 48));
    if (b.join() === lit.join()) seen.add('lit');
    else if (b.join() === dim.join()) seen.add('dim');
    else assert.fail('bank 7 is neither');
  }
  assert.deepEqual([...seen].sort(), ['dim', 'lit']);
  const play = p.frameLog.filter(f => f.demo === 1 && f.called.has('WAITVB') && !LEVELWORK.some(n => f.called.has(n)));
  assert.ok(max(play.map(f => f.it)) < FRAME_IT);
});

test('the page\'s listings are runs of snake.asm', { skip: !existsSync(join(BOOK, 'out', 'snake.html')) }, () => {
  assert.ok(checkListings(S) >= 4);
});
