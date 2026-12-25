// Chapter 5, Arithmetic in D: every program on the page, and every claim
// and number the text makes about them.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { elf, example, examples, lib, build, checkListings, BOOK, ROOT, MC_PER_S, MC_US } from './harness.mjs';

const S = 'ch05-arithmetic';
const src = name => example(S, name);
const IT_PER_S = MC_PER_S / 2;
const PROLOGUE = '        .org 0\n        LDI HIGH(STACK)\n        PHI R2\n        LDI LOW(STACK)\n        PLO R2\n        SEX R2\n';

// A program with its data poked in place of the source's .db values
function withData(name, label, bytes) {
  const e = elf(src(name));
  e.poke(label, ...bytes);
  return e;
}
// Run to the first display value, press IN, return both values and Q
function twoShows(e) {
  e.run({ frames: 2 });
  const first = e.hex, q = e.q;
  e.pressIN();
  return { first, second: e.hex, q, idle: e.idle };
}
// Mini programs for the instruction facts: run `body` from 0, stop at IDL
function snippet(body) {
  const e = elf('STACK   = 0x7FFF\n' + PROLOGUE + body + '\n        IDL\n');
  assert.ok(e.untilIdle({ frames: 2 }));
  return e;
}

test('every example assembles inside 32K, has the header and prologue, and leaves the Q terminal empty', () => {
  const files = examples(S);
  assert.deepEqual(files, ['add16.asm', 'decimal.asm', 'ex4-sub16.asm', 'ex5-todec.asm', 'ex7-divide.asm',
    'mul8.asm', 'signed.asm', 'xorshift.asm']);
  for (const f of files) {
    const s = src(f);
    build(s);
    assert.ok(s.startsWith(`; ${f} (chapter 5`), f);
    assert.ok(s.includes('STACK   = 0x7FFF\n\n' + PROLOGUE), `${f}: the chapter 2-7 prologue`);
    assert.ok(!/\t/.test(s), `${f}: tabs`);
    for (const line of s.split('\n')) {
      if (line.startsWith(';') || !line.includes(';')) continue;
      assert.equal(line.indexOf(';'), 32, `${f}: comment column: ${line}`);
    }
    const e = elf(s);
    e.run({ frames: 4 }); e.pressIN(); e.run({ s: 2 });
    assert.equal(e.outside, 0, f);
    assert.equal(e.term, '', f);
  }
});

test('table 5.1: opcodes, 2 machine cycles each, and which instructions change DF', () => {
  const ops = { LDX: 0xF0, OR: 0xF1, AND: 0xF2, XOR: 0xF3, ADD: 0xF4, SD: 0xF5, SHR: 0xF6, SM: 0xF7,
    ORI: 0xF9, ANI: 0xFA, XRI: 0xFB, ADI: 0xFC, SDI: 0xFD, SHL: 0xFE, SMI: 0xFF,
    ADC: 0x74, SDB: 0x75, SHRC: 0x76, SMB: 0x77, ADCI: 0x7C, SDBI: 0x7D, SHLC: 0x7E, SMBI: 0x7F };
  const imm = new Set(['ORI', 'ANI', 'XRI', 'ADI', 'SDI', 'SMI', 'ADCI', 'SDBI', 'SMBI']);
  for (const [op, code] of Object.entries(ops)) {
    const text = `        .org 0\n        ${op}${imm.has(op) ? ' 0x5A' : ''}\n        IDL\n`;
    const { out } = build(text);
    assert.equal(out.get(0), code, op);
    const e = elf(text);
    e.step();
    assert.equal(e.mc, 2, `${op}: machine cycles`);
  }
  // bit 3 picks the immediate form, except in column 6 (the shifts)
  for (const [m, i] of [['LDX', 'LDI'], ['OR', 'ORI'], ['AND', 'ANI'], ['XOR', 'XRI'], ['ADD', 'ADI'],
    ['SD', 'SDI'], ['SM', 'SMI'], ['ADC', 'ADCI'], ['SDB', 'SDBI'], ['SMB', 'SMBI']]) {
    assert.equal((ops[i] ?? 0xF8) - ops[m], 8, m);
  }
  // logic, loads and moves leave DF; LDX = LDN R2 with X = 2
  for (const df of [0, 1]) {
    const e = snippet(`        LDI ${df ? 0xFF : 0}\n        SHL\n        LDI 0x3C\n        STR R2\n        LDX\n        ORI 0x81\n        ANI 0x0F\n        XRI 0xFF\n        OR\n        AND\n        XOR\n        PHI R7\n        GLO R7\n        INC R7\n        DEC R7\n        LDN R2`);
    assert.equal(e.df, df);
    assert.equal(e.d, 0x3C);
  }
});

test('the add of 0x9C and 0xF7, and the excerpts\' claims', () => {
  let e = snippet('        LDI 0xF7\n        STR R2\n        LDI 0x9C\n        ADD');
  assert.deepEqual([e.d, e.df], [0x93, 1]);
  e = snippet('        LDI 0xE5\n        STR R2\n        LDI 0x3A\n        SMI 0\n        ADC');   // DF = 1 from SMI 0
  assert.deepEqual([e.d, e.df], [0x20, 1]);
  // adding 0x0140 to R7 with immediates: 6 instruction times
  e = elf('STACK   = 0x7FFF\n' + PROLOGUE + '        LDI 0x12\n        PHI R7\n        LDI 0xF0\n        PLO R7\nA:      GLO R7\n        ADI 0x40\n        PLO R7\n        GHI R7\n        ADCI 0x01\n        PHI R7\nB:      IDL\n');
  assert.equal(e.cyclesBetween('A', 'B') / 2, 6);
  assert.equal(e.r(7), 0x12F0 + 0x0140);
  // 0xFF + 0x03 = 0x02, DF = 1; 0x70 + 0x20 = 0x90
  e = snippet('        LDI 0x03\n        STR R2\n        LDI 0xFF\n        ADD');
  assert.deepEqual([e.d, e.df], [0x02, 1]);
  e = snippet('        LDI 0x20\n        STR R2\n        LDI 0x70\n        ADD');
  assert.deepEqual([e.d, e.df], [0x90, 0]);
  // 0x05 - 0x07 and 0x07 - 0x05; SDI 100 = 100 - x
  e = snippet('        LDI 0x05\n        SMI 0x07');
  assert.deepEqual([e.d, e.df], [0xFE, 0]);
  e = snippet('        LDI 0x07\n        SMI 0x05');
  assert.deepEqual([e.d, e.df], [0x02, 1]);
  e = snippet('        LDI 30\n        SDI 100');
  assert.equal(e.d, 70);
  // -56 is 0xC8, by SDI 0 and by XRI 0xFF / ADI 1
  e = snippet('        LDI 56\n        SDI 0');
  assert.equal(e.d, 0xC8);
  e = snippet('        LDI 56\n        XRI 0xFF\n        ADI 1');
  assert.equal(e.d, 0xC8);
  // 10x by shifts: x * 2, saved, x * 8, added
  e = snippet('        LDI 23\n        SHL\n        STR R2\n        SHL\n        SHL\n        ADD');
  assert.equal(e.d, 230);
  // the comparison table: after SM, BZ / BDF / BNF
  for (const [a, b] of [[5, 5], [9, 5], [5, 9], [0, 255], [255, 0]]) {
    e = snippet(`        LDI ${b}\n        STR R2\n        LDI ${a}\n        SM`);
    assert.equal(e.d === 0, a === b);
    assert.equal(e.df, a >= b ? 1 : 0);
  }
});

test('add16.asm: 20 then 93 with Q lit; ten instruction times from SUM; other sums', () => {
  let e = elf(src('add16.asm'));
  const r = twoShows(e);
  assert.deepEqual([r.first, r.q, r.second, r.idle], [0x20, 1, 0x93, true]);
  e = elf(src('add16.asm'));
  e.untilPC('SUM');
  const t0 = e.mc;
  for (let i = 0; i < 10; i++) e.step();
  assert.equal(e.mc - t0, 20);
  assert.equal(e.peek(e.pc), 0x3B);                       // BNF, right after PHI R7
  // 0x00FF + 0x0001 shows 01, 00, Q dark
  e = withData('add16.asm', 'NUMA', [0x00, 0xFF, 0x00, 0x01]);
  assert.deepEqual(Object.values(twoShows(e)).slice(0, 3), [0x01, 0x00, 0]);
  for (const [a, b] of [[0x1234, 0x4321], [0xFFFF, 0x0001], [0x8000, 0x8000], [0x0F0F, 0x00F1], [0, 0]]) {
    e = withData('add16.asm', 'NUMA', [a >> 8, a & 255, b >> 8, b & 255]);
    const s = a + b, v = twoShows(e);
    assert.deepEqual([v.first, v.second, v.q], [(s >> 8) & 255, s & 255, s > 0xFFFF ? 1 : 0]);
  }
});

test('signed.asm: 0B with Q for -112 against 48, and the other pairs the text gives', () => {
  const run = (a, b) => {
    const e = withData('signed.asm', 'NUMA', [a, b]);
    assert.ok(e.untilIdle({ frames: 2 }));
    return [e.hex, e.q];
  };
  assert.deepEqual(run(0x90, 0x30), [0x0B, 1]);
  assert.deepEqual(run(0x7F, 0x80), [0x0A, 1]);
  assert.deepEqual(run(0xFF, 0xFE), [0x0A, 0]);
  assert.deepEqual(run(0x30, 0x30), [0x00, 0]);
  const sv = x => (x & 0x80 ? x - 256 : x);
  for (let a = 0; a < 256; a += 7) for (let b = 0; b < 256; b += 11) {
    const want = sv(a) > sv(b) ? 0x0A : sv(a) < sv(b) ? 0x0B : 0;
    const unsignedDisagrees = (a > b) !== (sv(a) > sv(b)) || (a < b) !== (sv(a) < sv(b));
    assert.deepEqual(run(a, b), [want, unsignedDisagrees ? 1 : 0], `${a} ${b}`);
    assert.equal(unsignedDisagrees, ((a ^ b) & 0x80) !== 0);
  }
});

test('decimal.asm: 00 to 99 in BCD, 112,012 instruction times a count, a lap of 100.136 s', () => {
  const e = elf(src('decimal.asm'));
  e.run({ s: 102 });
  const L = e.hexLog;
  const bcd = n => ((Math.floor(n / 10) % 10) << 4) | (n % 10);
  for (let i = 0; i < 102; i++) assert.equal(L[i].v, bcd(i % 100), `count ${i}`);
  const gap = i => (L[i + 1].mc - L[i].mc) / 2;
  for (let i = 0; i < 100; i++) {
    const want = i === 99 ? 112_019 : i % 10 === 9 ? 112_017 : 112_012;
    assert.equal(gap(i), want, `after ${i}`);
  }
  assert.equal(2 + 256 * 3 + 2 + 115 * 3 + 3, 1120);
  assert.equal((1120 / IT_PER_S * 1e3).toFixed(2), '10.01');
  assert.equal(Math.round(IT_PER_S), 111_861);
  assert.equal((112_012 / IT_PER_S).toFixed(5), '1.00135');
  assert.equal(((112_012 / IT_PER_S - 1) * 100).toFixed(3), '0.135');
  const lap = (L[100].mc - L[0].mc) / 2;
  assert.equal(lap, 11_201_252);
  assert.equal((lap / IT_PER_S).toFixed(3), '100.136');
  assert.equal(Math.round((112_012 / IT_PER_S - 1) * 86400 / 60), 2);       // minutes a day
});

test('mul8.asm: 60 then 18; 96 + 3k instruction times; products of many pairs', () => {
  let e = elf(src('mul8.asm'));
  const r = twoShows(e);
  assert.deepEqual([r.first, r.second, r.idle], [0x60, 0x18, true]);
  assert.equal(200 * 123, 0x6018);
  const ones = x => x.toString(2).split('').filter(c => c === '1').length;
  e = elf(src('mul8.asm'));
  assert.equal(e.cyclesBetween('ML1', 'DONE') / 2, 114);
  assert.equal(ones(123), 6);
  assert.equal((114 * 2 * MC_US / 1000).toFixed(2), '1.02');
  for (const [a, b] of [[255, 255], [13, 11], [0, 77], [77, 0], [1, 1], [128, 2], [99, 201], [17, 255]]) {
    e = withData('mul8.asm', 'MCAND', [a, b]);
    const t = e.cyclesBetween('ML1', 'DONE') / 2;
    assert.equal(t, 96 + 3 * ones(b), `${a} x ${b}`);
    e.run({ frames: 2 });
    const hi = e.hex; e.pressIN();
    assert.equal(hi * 256 + e.hex, a * b, `${a} x ${b}`);
  }
  e = withData('mul8.asm', 'MCAND', [255, 255]);
  const v = twoShows(e);
  assert.deepEqual([v.first, v.second], [0xFE, 0x01]);
  assert.equal(255 * 255, 65_025);
  // the trace table for 13 x 11: R7 after each pass
  e = withData('mul8.asm', 'MCAND', [13, 11]);
  const after = [];
  e.untilPC('ML1');
  for (let p = 0; p < 8; p++) {
    e.step();
    assert.ok(e.until(x => x.pc === e.sym('ML1') || x.pc === e.sym('DONE'), { frames: 1 }));
    after.push(e.r(7));
  }
  assert.deepEqual(after, [0x0685, 0x09C2, 0x04E1, 0x08F0, 0x0478, 0x023C, 0x011E, 0x008F]);
  assert.equal(13 * 11, 0x8F);
});

function xorshift(seed, n) {
  let x = seed; const out = [];
  for (let i = 0; i < n; i++) {
    x ^= (x << 7) & 0xFFFF; x ^= x >> 9; x ^= (x << 8) & 0xFFFF;
    out.push(x);
  }
  return out;
}

test('xorshift.asm: the xorshift16 sequence from AC E1, 26 instruction times a step, period 65,535', () => {
  const e = elf(src('xorshift.asm'));
  const want = xorshift(0xACE1, 300);
  assert.deepEqual(want.slice(0, 8).map(x => x & 255), [0x0F, 0xA5, 0x34, 0x72, 0x51, 0x8E, 0xF5, 0x09]);
  for (let i = 0; i < 300; i++) {
    e.pressIN(1, 1);
    assert.equal(e.hex, want[i] & 255, `press ${i + 1}`);
    assert.equal(e.r(7), want[i], `state ${i + 1}`);
  }
  // the step's cost
  const f = elf(src('xorshift.asm'));
  f.untilPC('PRESS'); f.holdIN(); f.run({ frames: 1 }); f.holdIN(false);
  assert.equal(f.cyclesBetween('STEP', 'SHOW') / 2, 26);
  assert.equal(Math.round(26 * 2 * MC_US), 232);
  // the period: every nonzero state once
  let x = 0xACE1, n = 0;
  do { x = xorshift(x, 1)[0]; n++; } while (x !== 0xACE1 && n < 70000);
  assert.equal(n, 65_535);
  // RAND's 26 lines of arithmetic, with RE renamed R7
  const lines = lib('rand').split('\n');
  const a = lines.findIndex(l => l.includes('; high ^= (high << 7 | low >> 1)'));
  const b = lines.findIndex(l => l.includes('; store the state'));
  const core = lines.slice(a, b).map(l => l.replace(/\bRE\b/g, 'R7'));
  assert.equal(core.length, 26);
  assert.ok(src('xorshift.asm').includes('\n' + ['STEP:   ' + core[0].slice(8), ...core.slice(1)].join('\n') + '\n'));
});

test('exercise 1: D and DF after the sequences', () => {
  const t = (body, d, df) => { const e = snippet(body); assert.deepEqual([e.d, e.df], [d, df], body); };
  t('        LDI 0x80\n        ADI 0x80', 0x00, 1);
  t('        LDI 0x05\n        SMI 0x07', 0xFE, 0);
  t('        LDI 0x05\n        SDI 0x07', 0x02, 1);
  t('        LDI 0x00\n        SMI 0x00', 0x00, 1);
  t('        LDI 0x81\n        SHL', 0x02, 1);
  t('        LDI 0x81\n        SHL\n        SHRC', 0x81, 0);
  t('        LDI 0x05\n        SMI 0x07\n        LDI 0xFF\n        ANI 0x0F', 0x0F, 0);
});

test('exercise 2: two\'s complements; 0x80 is its own, with DF = 0', () => {
  for (const [n, c] of [[1, 0xFF], [64, 0xC0], [56, 0xC8], [128, 0x80]]) {
    const e = snippet(`        LDI ${n}\n        SDI 0`);
    assert.equal(e.d, c, String(n));
    if (n === 128) assert.equal(e.df, 0);
  }
  assert.equal(0xC8 - 256, -56);
});

test('exercise 4, sub16: BB then BC with Q lit; other differences', () => {
  let e = elf(src('ex4-sub16.asm'));
  const r = twoShows(e);
  assert.deepEqual([r.first, r.second, r.q, r.idle], [0xBB, 0xBC, 1, true]);
  for (const [a, b] of [[0x5678, 0x1234], [0x1000, 0x0001], [0xFFFF, 0xFFFF], [0, 1], [0x8000, 0x7FFF]]) {
    e = withData('ex4-sub16.asm', 'NUMA', [a >> 8, a & 255, b >> 8, b & 255]);
    const d = (a - b) & 0xFFFF, v = twoShows(e);
    assert.deepEqual([v.first, v.second, v.q], [d >> 8, d & 255, a < b ? 1 : 0], `${a} - ${b}`);
  }
});

test('exercise 5, todec: 255 shows 02 then 55; every byte', () => {
  for (let n = 0; n < 256; n++) {
    const e = withData('ex5-todec.asm', 'NUM', [n]);
    const v = twoShows(e);
    const t = n % 100;
    assert.deepEqual([v.first, v.second, v.idle], [Math.floor(n / 100), (Math.floor(t / 10) << 4) | (t % 10), true], String(n));
  }
});

test('exercise 6: zero seed gives 00 for ever', () => {
  const e = elf(src('xorshift.asm'));
  assert.equal(e.peek(8), 0xAC); assert.equal(e.peek(11), 0xE1);
  e.poke(8, 0); e.poke(11, 0);
  for (let i = 0; i < 5; i++) { e.pressIN(1, 1); assert.equal(e.hex, 0); assert.equal(e.r(7), 0); }
  assert.equal(e.hexLog.length, 5);
});

test('exercise 7, divide: 200 / 7 shows 1C then 04; many pairs', () => {
  let e = elf(src('ex7-divide.asm'));
  const r = twoShows(e);
  assert.deepEqual([r.first, r.second, r.idle], [0x1C, 0x04, true]);
  for (let a = 0; a < 256; a += 3) for (const b of [1, 2, 3, 7, 10, 100, 127, 128, 129, 200, 255]) {
    e = withData('ex7-divide.asm', 'DIVIDEND', [a, b]);
    const v = twoShows(e);
    assert.deepEqual([v.first, v.second], [Math.floor(a / b), a % b], `${a} / ${b}`);
  }
});

test('what the text says about SNAKE: seed AC E1 high byte first, ORI 1 on the high byte, the grid steps', () => {
  const s = readFileSync(join(ROOT, 'web', 'examples', 'snake.asm'), 'utf8');
  assert.match(s, /LDI V_RNGH\n\s+PLO RD\n\s+LDI 0xAC\n\s+STR RD\n\s+INC RD\n\s+LDI 0xE1\n/);
  assert.match(s, /LDI V_RNGH\n\s+PLO RD\n\s+LDN RD\n\s+XOR\n\s+ORI 1\n\s+STR RD\n/);
  assert.match(s, /DTAB:\s+\.db 0xC0, 0x01, 0x40, 0xFF\s+; grid step, low: up right down left\n\s+\.db 0xFF, 0x00, 0x00, 0xFF/);
  const v = name => Number(s.match(new RegExp('^' + name + '\\s*=\\s*(\\d+)', 'm'))[1]);
  assert.equal(v('V_RNGL'), v('V_RNGH') + 1);
});

test('the page\'s listings are the example files', { skip: !existsSync(join(BOOK, 'out', S + '.html')) }, () => {
  assert.equal(checkListings(S), 13);
});
