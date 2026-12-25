// Chapter 3, Registers, P and X: every program in book/examples/ch03-registers/
// does what the page says, and every number the page quotes is measured here.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { existsSync } from 'node:fs';
import { join } from 'node:path';
import { elf, example, examples, build, checkListings, listings, BOOK, MC_PER_S } from './harness.mjs';

const SLUG = 'ch03-registers';
const PAGE = join(BOOK, 'out', SLUG + '.html');
const ex = name => example(SLUG, name);
const changes = log => log.filter((h, i) => i === 0 || h.v !== log[i - 1].v);

test('every example assembles, stays in 32K and prints nothing on Q', () => {
  const names = examples(SLUG);
  assert.deepEqual(names, ['count16.asm', 'ex5-down.asm', 'ex8-turns.asm', 'pcreg.asm',
    'ring.asm', 'swap.asm', 'twopc.asm', 'walk3.asm']);
  for (const n of names) {
    const e = elf(ex(n));
    e.run({ frames: 30 });
    assert.equal(e.outside, 0, n);
    assert.equal(e.term, '', n);
    assert.equal(e.qLog.length, 0, n);
  }
});

test('the prologue: 7 bytes, 5 instruction times; a 16-bit constant: 6 bytes, 4', () => {
  const src = ex('count16.asm');
  const e = elf(src);
  // The prologue ends at the LDI 0 that starts clearing R7, at address 7
  assert.equal(e.sym('LOOP'), 7 + 2 + 1 + 1);
  e.until(x => x.pc === 7);
  assert.equal(e.it, 5);
  const r = build('        .org 0\n        LDI 0x12\n        PHI R7\n        LDI 0x34\n        PLO R7\n        IDL\n');
  assert.equal(r.out.size, 7);
  const f = elf('        .org 0\n        LDI 0x12\n        PHI R7\n        LDI 0x34\n        PLO R7\n        IDL\n');
  f.until(x => x.pc === 6);
  assert.equal(f.it, 4);
  assert.equal(f.r(7), 0x1234);
});

test('count16: 6 instruction times a pass, 1,536 a display step, 3.5 s a round', () => {
  const e = elf(ex('count16.asm'));
  assert.equal(e.cyclesBetween('LOOP', 'LOOP') / 2, 6);
  e.run({ s: 4 });
  const ch = changes(e.hexLog);
  // the first write shows 00 (R7 = 0x0001); then a change every 256 passes
  assert.equal(ch[0].v, 0x00);
  for (let i = 1; i < ch.length; i++) {
    assert.equal(ch[i].v, i & 0xFF);
    if (i > 1) assert.equal(ch[i].mc - ch[i - 1].mc, 1536 * 2);
  }
  assert.ok(ch.length > 257);
  // 01 to the next 01: 65,536 passes
  assert.equal((ch[257].mc - ch[1].mc) / 2, 393216);
  assert.equal((393216 * 2 / MC_PER_S).toFixed(1), '3.5');
  // steps a second, and the step in ms
  assert.equal((MC_PER_S / 2 / 1536).toFixed(1), '72.8');
  assert.equal((1536 * 2 / MC_PER_S * 1000).toFixed(1), '13.7');
  // R7.0 changes every pass: 6 instruction times, 53.6 us
  assert.equal((6 * 2 / MC_PER_S * 1e6).toFixed(1), '53.6');
  assert.equal(Math.round(MC_PER_S / 2), 111861);
});

test('walk3: 11 22 33 44, then 44 33 22 11, and R7 back at TABLE', () => {
  const e = elf(ex('walk3.asm'));
  assert.ok(e.untilIdle());
  assert.deepEqual(e.hexLog.map(h => h.v), [0x11, 0x22, 0x33, 0x44, 0x44, 0x33, 0x22, 0x11]);
  assert.equal(e.r(7), e.sym('TABLE'));
  assert.equal(e.r(2), 0x7FFF);
});

test('swap: R7 and R8 change places, the display shows AB', () => {
  const e = elf(ex('swap.asm'));
  assert.ok(e.untilIdle());
  assert.equal(e.r(7), 0xABCD);
  assert.equal(e.r(8), 0x1234);
  assert.equal(e.hex, 0xAB);
  assert.equal(e.r(2), 0x7FFF);
  // the swap proper: 12 instructions, 12 bytes, 12 instruction times
  const src = ex('swap.asm').split('\n');
  const a = src.findIndex(l => l.includes('park R7.1'));
  const body = src.slice(a, a + 12);
  assert.ok(body[11].trim().startsWith('PLO R8'));
  const r = build('        .org 0\n' + body.join('\n') + '\n');
  assert.equal(r.out.size, 12);
  // the same with R9 instead of the stack byte: also 12 bytes
  const r9 = build(`        .org 0
        GHI R7
        PHI R9
        GLO R7
        PLO R9
        GHI R8
        PHI R7
        GLO R8
        PLO R7
        GHI R9
        PHI R8
        GLO R9
        PLO R8
`);
  assert.equal(r9.out.size, 12);
});

test('twopc: 01 31 02 32 03; R0 stands still while R3 runs; a SEP is one instruction time', () => {
  const e = elf(ex('twopc.asm'));
  const seen = [];
  let r0 = null, frozen = true, switches = 0, lastP = 0, sepIt = [];
  while (!e.idle) {
    const before = e.it, op = e.mem[e.pc];
    e.step();
    if ((op & 0xF0) === 0xD0) sepIt.push(e.it - before);
    if (e.cpu.p !== lastP) { switches++; lastP = e.cpu.p; if (lastP === 3) r0 = e.r(0); }
    if (e.cpu.p === 3 && e.r(0) !== r0) frozen = false;
  }
  assert.deepEqual(e.hexLog.map(h => h.v), [0x01, 0x31, 0x02, 0x32, 0x03]);
  assert.ok(frozen);
  assert.equal(switches, 4);
  assert.deepEqual(sepIt, [1, 1, 1, 1]);
  assert.equal(e.cpu.p, 0);
});

test('pcreg: GLO R0 reads 08, INC R0 skips the SEQ, LDA R0 loads 5A, DEC R0 loops on itself', () => {
  const e = elf(ex('pcreg.asm'));
  e.run({ it: 50 });
  assert.deepEqual(e.hexLog.map(h => h.v), [0x08, 0x5A]);
  assert.equal(e.q, 0);
  assert.equal(e.qLog.length, 0);
  // the GLO R0 sits at 0x0007
  assert.equal(e.mem[7], 0x80);
  const stop = e.sym('STOP');
  assert.equal(e.pc, stop);
  assert.ok(!e.idle);
  const t = e.it;
  e.step();
  assert.equal(e.pc, stop);
  assert.equal(e.it - t, 1);
  // LDA R0 and LDI do the same when P = 0, in the same time
  const a = elf('        .org 0\n        .db 0x40, 0x5A\n        IDL\n');
  const b = elf('        .org 0\n        LDI 0x5A\n        IDL\n');
  a.untilIdle(); b.untilIdle();
  assert.equal(a.d, 0x5A); assert.equal(b.d, 0x5A);
  assert.equal(a.it, b.it);
});

test('ex5-down: 03 for one pass, then 02 01 00 FF, 1,536 instruction times each', () => {
  const e = elf(ex('ex5-down.asm'));
  assert.equal(e.cyclesBetween('DN1', 'DN1') / 2, 6);
  e.run({ ms: 80 });
  const ch = changes(e.hexLog);
  assert.deepEqual(ch.slice(0, 5).map(h => h.v), [0x03, 0x02, 0x01, 0x00, 0xFF]);
  assert.equal(ch[1].mc - ch[0].mc, 6 * 2);
  for (let i = 2; i < 5; i++) assert.equal(ch[i].mc - ch[i - 1].mc, 1536 * 2);
  // and the order matters: decrement first and 03 is never shown
  const f = elf(ex('ex5-down.asm').replace(/^DN1:    GHI R8.*\n        STR R2\n        OUT 4\n        DEC R2\n        DEC R8.*$/m,
    'DN1:    DEC R8\n        GHI R8\n        STR R2\n        OUT 4\n        DEC R2'));
  f.run({ ms: 10 });
  assert.equal(f.hexLog[0].v, 0x02);
});

test('ex8-turns: the display alternates, 14 instruction times a round', () => {
  const e = elf(ex('ex8-turns.asm'));
  assert.equal(e.cyclesBetween('UP', 'UP') / 2, 13);     // the first round: R3 starts at DOWN
  assert.equal(e.cyclesBetween('UP', 'UP') / 2, 14);
  e.run({ ms: 100 });
  const v = e.hexLog.map(h => h.v);
  assert.deepEqual(v.slice(0, 6), [0x00, 0xFF, 0x00, 0xFF, 0x00, 0xFF]);
  // R7.1 (the even writes) steps every 256 rounds
  const up = e.hexLog.filter((h, i) => i % 2 === 0);
  const ch = changes(up);
  assert.equal(ch[1].v, 0x01); assert.equal(ch[2].v, 0x02);
  assert.equal(ch[2].mc - ch[1].mc, 3584 * 2);
  // R8.1 (the odd writes): FF for 256 rounds, then FE
  const dn = changes(e.hexLog.filter((h, i) => i % 2 === 1));
  assert.deepEqual(dn.slice(0, 3).map(h => h.v), [0xFF, 0xFE, 0xFD]);
  // each side parks on its BR: R3 after SEP R0, R0 after SEP R3
  e.untilPC('DOWN');
  assert.equal(e.mem[e.r(0)], 0x30);            // R0 waits at BR UP
});

test('the opcode map: 11 groups take a register in N, 176 opcodes', () => {
  const ops = ['LDN', 'INC', 'DEC', 'LDA', 'STR', 'GLO', 'GHI', 'PLO', 'PHI', 'SEP', 'SEX'];
  const codes = new Set();
  for (const m of ops) for (let n = 0; n < 16; n++) {
    if (m === 'LDN' && n === 0) { codes.add(0x00); continue; }
    const r = build(`        .org 0\n        ${m} R${n.toString(16).toUpperCase()}\n`);
    codes.add(r.out.get(0));
  }
  assert.equal(codes.size, 176);
  assert.equal(new Set([...codes].map(c => c >> 4)).size, 11);
  assert.throws(() => build('        .org 0\n        LDN R0\n'), /LDN R0 is IDL/);
});

test('exercise 1: the registers after the sequence', () => {
  const page = existsSync(PAGE) ? listings(SLUG).find(l => l.kind === 'other' && l.text.includes('PHI R9')) : null;
  const text = page ? page.text : null;
  const seq = `        LDI 0x7F
        PHI R9
        PLO R9
        INC R9
        GLO R9
        PHI RA
        DEC R9
        GHI R9
        PLO RA`;
  if (text) assert.equal(text, seq);
  const e = elf('        .org 0\n' + seq + '\n        IDL\n');
  e.untilIdle();
  assert.equal(e.d, 0x7F); assert.equal(e.r(9), 0x7F7F); assert.equal(e.r(10), 0x807F);
});

test('exercise 2: F8 3C A7 17 87 D3', () => {
  const e = elf('        .org 0\n        .db 0xF8, 0x3C, 0xA7, 0x17, 0x87, 0xD3\n');
  e.run({ it: 5 });
  assert.equal(e.d, 0x3D); assert.equal(e.r(7) & 0xFF, 0x3D); assert.equal(e.cpu.p, 3);
  assert.equal(e.r(0), 6);
  // on the model R3 starts at 0: the same six bytes run again with R3 as
  // the program counter (the second SEP R3 changes nothing), then 0x00 at
  // 0x0006 is IDL
  assert.ok(e.untilIdle());
  assert.equal(e.cpu.p, 3); assert.equal(e.r(3), 7); assert.equal(e.r(0), 6);
  assert.equal(e.d, 0x3D); assert.equal(e.r(7), 0x003D);
});

test('twopc: the registers at each handover, and the hero figure', () => {
  const e = elf(ex('twopc.asm'));
  e.untilPC('OTHER');
  assert.equal(e.cpu.p, 3); assert.equal(e.cpu.x, 2);
  assert.equal(e.r(0), 0x0013); assert.equal(e.r(2), 0x7FFF); assert.equal(e.r(3), 0x001F);
  assert.equal(e.d, 0x01); assert.equal(e.df, 0); assert.equal(e.q, 0);
  assert.equal(e.cpu.ie, 1); assert.equal(e.cpu.t, 0);
  for (const n of [1, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15]) assert.equal(e.r(n), 0);
  e.until(x => x.cpu.p === 0);
  assert.equal(e.pc, 0x0013); assert.equal(e.r(3), 0x0025);
  e.until(x => x.cpu.p === 3);
  assert.equal(e.r(0), 0x0019); assert.equal(e.pc, 0x0025);
  e.untilIdle();
  assert.equal(e.r(3), 0x002B); assert.equal(e.r(0), 0x001F);
  assert.equal(e.mem[0x002B], 0x00);
});

test('SEP to the register P already names changes nothing; INC and DEC leave D and DF alone', () => {
  const e = elf('        .org 0\n        SEP R0\n        LDI 0x77\n        IDL\n');
  e.untilIdle();
  assert.equal(e.d, 0x77); assert.equal(e.cpu.p, 0);
  const f = elf('        .org 0\n        LDI 0xFF\n        PHI R7\n        PLO R7\n        INC R7\n        IDL\n');
  f.cpu.df = 1;
  f.untilIdle();
  assert.equal(f.r(7), 0); assert.equal(f.d, 0xFF); assert.equal(f.df, 1);
  f.cpu.idle = false; f.poke(f.pc, 0x27, 0x00);   // DEC R7: back to 0xFFFF
  f.untilIdle();
  assert.equal(f.r(7), 0xFFFF); assert.equal(f.df, 1);
});

test('exercise 6: R7.0 on the display changes 18,643 times a second', () => {
  assert.equal(Math.floor(MC_PER_S / 2 / 6), 18643);
  const e = elf(ex('count16.asm').replace('        GHI R7\n', '        GLO R7\n'));
  e.run({ ms: 10 });
  const ch = changes(e.hexLog);
  for (let i = 1; i < 20; i++) assert.equal(ch[i].mc - ch[i - 1].mc, 12);
});

test('the page shows the example files exactly', { skip: !existsSync(PAGE) }, () => {
  assert.ok(checkListings(SLUG) >= 7);
});

test('swap: a half at a time, AB34 / 12CD after six instructions', () => {
  const e = elf(ex('swap.asm'));
  // the swap starts after the prologue (7 bytes) and the two constants (12 bytes)
  e.until(x => x.pc === 19);
  assert.equal(e.mem[19], 0x97);                 // GHI R7
  for (let i = 0; i < 6; i++) e.step();
  assert.equal(e.r(7), 0xAB34); assert.equal(e.r(8), 0x12CD);
  for (let i = 0; i < 6; i++) e.step();
  assert.equal(e.r(7), 0xABCD); assert.equal(e.r(8), 0x1234);
});

test('count16 without DEC R2: the second pass stores at 0x8000', () => {
  const e = elf(ex('count16.asm').replace('        DEC R2                  ; OUT moved R2 on: put it back\n', ''));
  e.untilPC('LOOP'); e.step(); e.untilPC('LOOP');
  assert.equal(e.outside, 0);
  assert.equal(e.r(2), 0x8000);
  e.step(); e.step(); e.step();                  // INC, GHI, STR
  assert.equal(e.outside, 1);
  // and the high digit of count16's display: 72.8 / 16 a second
  assert.equal((MC_PER_S / 2 / 1536 / 16).toFixed(2), '4.55');
});

test('exercise 3: INC R8 / GLO R8 / PLO R7 wraps R7.0 alone', () => {
  const e = elf(`        .org 0
        LDI 0x12
        PHI R7
        LDI 0xFF
        PLO R7
        PLO R8
        INC R8
        GLO R8
        PLO R7
        IDL
`);
  e.untilIdle();
  assert.equal(e.r(7), 0x1200);
  assert.equal(e.r(8), 0x0100);
});

test('addresses the text quotes', () => {
  const w = elf(ex('walk3.asm'));
  assert.equal(w.sym('TABLE'), 0x0032);
  const p = elf(ex('pcreg.asm'));
  assert.equal(p.mem[0x000B], 0x10);            // INC R0
  assert.equal(p.mem[0x000C], 0x7B);            // SEQ
  assert.equal(p.mem[0x000D], 0x40);            // LDA R0
  assert.equal(p.sym('STOP'), 0x0012);
  const t = elf(ex('twopc.asm'));
  assert.equal(t.sym('OTHER'), 0x001F);
  assert.equal(t.mem[0x0013], 0xF8); assert.equal(t.mem[0x0014], 0x02);   // LDI 0x02
  assert.equal(t.mem[0x0025], 0xF8); assert.equal(t.mem[0x0026], 0x32);   // LDI 0x32
});

test('swap takes 12 instruction times; the halves of one register swap in 6', () => {
  const e = elf(ex('swap.asm'));
  e.until(x => x.pc === 19);
  const t = e.it;
  for (let i = 0; i < 12; i++) e.step();
  assert.equal(e.it - t, 12);
  const f = elf(`        .org 0
        LDI 0x7F
        PHI R2
        LDI 0xFF
        PLO R2
        LDI 0x12
        PHI R7
        LDI 0x34
        PLO R7
ROT:    GHI R7
        STR R2
        GLO R7
        PHI R7
        LDN R2
        PLO R7
        IDL
`);
  f.untilPC('ROT');
  const u = f.it;
  f.untilIdle();
  assert.equal(f.it - u - 1, 6);             // the IDL itself is the last one
  assert.equal(f.r(7), 0x3412);
});

test('ring: 11 22 33 44 round again, R7 at 001C 0022 0019 001F, 11 instruction times a pass', () => {
  const e = elf(ex('ring.asm'));
  assert.equal(e.cyclesBetween('LOOP', 'LOOP') / 2, 11);
  assert.deepEqual([e.sym('N3'), e.sym('N1'), e.sym('N4'), e.sym('N2')], [0x19, 0x1C, 0x1F, 0x22]);
  const f = elf(ex('ring.asm')), seen = [];
  for (let i = 0; i < 5; i++) { f.untilPC('LOOP'); seen.push(f.r(7)); f.step(); }
  assert.deepEqual(seen, [0x1C, 0x22, 0x19, 0x1F, 0x1C]);
  e.run({ ms: 5 });
  assert.deepEqual(e.hexLog.slice(0, 9).map(h => h.v), [0x11, 0x22, 0x33, 0x44, 0x11, 0x22, 0x33, 0x44, 0x11]);
});

test('exercise 7: a fifth node, 11 22 55 33 44, the code unchanged', () => {
  const nodes = listings(SLUG).find(l => l.kind === 'other' && l.text.includes('N5:'));
  assert.ok(nodes);
  const src = ex('ring.asm');
  const code = src.slice(0, src.indexOf('N3:'));
  const e = elf(code + nodes.text + '\n');
  e.run({ ms: 5 });
  assert.deepEqual(e.hexLog.slice(0, 6).map(h => h.v), [0x11, 0x22, 0x55, 0x33, 0x44, 0x11]);
  assert.equal(e.outside, 0);
  assert.deepEqual([...build(code + nodes.text + '\n').out.keys()].length - [...build(src).out.keys()].length, 3);
});
