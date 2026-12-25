// Chapter 7, Memory, tables and the stack: every program on the page, and
// every number the text quotes, checked on the model.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { elf, example, examples, build, checkListings, BOOK, MC_PER_S } from './harness.mjs';

const S = 'ch07-memory';
const src = name => example(S, name);
const IT_US = 2e6 / MC_PER_S;                      // one instruction time, in us
const popcount = n => n.toString(2).split('').filter(c => c === '1').length;

test('every program assembles inside 32K with no duplicate names', () => {
  const files = examples(S);
  assert.deepEqual(files, ['copy.asm', 'ex2-pushpop.asm', 'ex5-squares2.asm', 'ex6-largest.asm',
    'ex7-tape.asm', 'grid.asm', 'ones.asm', 'squares.asm', 'stack.asm', 'sum.asm']);
  for (const f of files) {
    const s = src(f);
    build(s);
    assert.ok(s.startsWith(`; ${f} (chapter 7`), `${f}: header comment`);
    assert.ok(!/\t/.test(s), `${f}: tabs`);
  }
});

test('sum.asm: 0x7354, high byte then low; 11 instruction times an entry', () => {
  const e = elf(src('sum.asm'));
  const after = e.sym('SM3') - 5;                  // the SEX R2 after the loop
  assert.equal(e.cyclesBetween('SM1', after) / 2, 110);
  e.untilPC('SM3');
  assert.equal(e.hex, 0x73);
  assert.equal(e.df, 0);
  e.run({ frames: 10 });
  assert.equal(e.hex, 0x73);                       // waits for IN
  e.pressIN();
  assert.ok(e.idle);
  assert.equal(e.hex, 0x54);
  assert.equal([1, 3, 9, 27, 81, 243, 729, 2187, 6561, 19683].reduce((a, b) => a + b), 0x7354);
  // the table is low byte first
  assert.deepEqual(e.peek('POWERS', 4), [1, 0, 3, 0]);
  assert.deepEqual(e.peek(e.sym('POWERS') + 18, 2), [19683 & 255, 19683 >> 8]);
  assert.equal(e.outside, 0);
  assert.equal(e.term, '');
});

test('exercise 3: an eleventh power, 59,049, overflows: 59 then FD, DF = 1', () => {
  const s = src('sum.asm').replace('COUNT   = 10', 'COUNT   = 11')
    .replace('        .db LOW(19683), HIGH(19683)', '        .db LOW(19683), HIGH(19683)\n        .db LOW(59049), HIGH(59049)');
  const e = elf(s);
  e.untilPC('SM3');
  assert.equal(e.hex, 0x59);
  assert.equal(e.df, 1);
  e.pressIN();
  assert.equal(e.hex, 0xFD);
  assert.equal(29524 + 59049, 88573);
  assert.equal(88573, 0x159FD);
});

test('copy.asm: both copies right, 00; forward 1,804, reversed 1,504, 7,580 in all', () => {
  const e = elf(src('copy.asm'));
  assert.equal(e.cyclesBetween('CP1', e.sym('CP1') + 10) / 2, 1804);   // 10 bytes of loop
  assert.equal(e.cyclesBetween('CP2', e.sym('CP2') + 9) / 2, 1504);
  e.untilIdle();
  assert.equal(e.hex, 0x00);
  assert.equal(e.it, 7580);
  assert.ok(Math.abs(e.it * IT_US / 1000 - 67.8) < 0.05);
  const orig = e.peek(0, 300);
  assert.deepEqual(e.peek(0x6000, 300), orig);
  assert.deepEqual(e.peek(0x6200, 300), orig.slice().reverse());
  assert.equal(e.peek(0x612C), 0);                 // nothing past the copy
  assert.equal(e.r(9), 0x6200 - 1);                // STXD went one below the block
  assert.equal(e.outside, 0);
  // the program is in what it copies: 136 bytes, the rest 00
  assert.equal(Math.max(...e.out.keys()) + 1, 136);
});

test('copy.asm, exercise 4: REV + LENGTH instead of REV + LENGTH - 1 shows 87', () => {
  const s = src('copy.asm').replace(
    '        LDI HIGH(REV + LENGTH - 1)\n        PHI R9\n        LDI LOW(REV + LENGTH - 1)\n        PLO R9                  ; R9 = the last',
    '        LDI HIGH(REV + LENGTH)\n        PHI R9\n        LDI LOW(REV + LENGTH)\n        PLO R9                  ; R9 = the last');
  assert.notEqual(s, src('copy.asm'));
  const e = elf(s);
  e.untilIdle();
  assert.equal(e.hex, 0x87);
  const orig = e.peek(0, 300);
  assert.deepEqual(e.peek(0x6201, 300), orig.slice().reverse());
  // the second check compares DST[i] with SRC[i + 1], and DST[299] with 00
  let bad = 0;
  for (let i = 0; i < 300; i++) if (orig[i] !== (i < 299 ? orig[i + 1] : 0)) bad++;
  assert.equal(bad, 0x87);
  assert.equal(bad, 135);
});

test('squares.asm: every key shows its square; F shows E1; 8 instruction times a pass', () => {
  const e = elf(src('squares.asm'));
  assert.equal(e.sym('SQUARES') & 0xFF, 0);
  assert.equal(e.sym('SQUARES'), 0x0100);
  e.run({ frames: 2 });
  assert.equal(e.hex, 0x00);
  for (let k = 0; k < 16; k++) { e.keys(k.toString(16)); assert.equal(e.hex, k * k); }
  e.keys('F');
  assert.equal(e.hex, 0xE1);
  assert.equal(e.cyclesBetween('SQ1', 'SQ1') / 2, 8);
  assert.equal(e.term, '');
});

test('ones.asm: the table is right; 46 shows 03; 9 an entry, 2,307 to the display loop', () => {
  const e = elf(src('ones.asm'));
  assert.equal(e.cyclesBetween(0, 'ON2') / 2, 2307);
  assert.ok(Math.abs(2307 * IT_US / 1000 - 20.6) < 0.05);
  assert.equal((2307 - 12) / 255, 9);
  for (let n = 0; n < 256; n++) assert.equal(e.peek(0x0100 + n), popcount(n));
  e.keys('46');
  assert.equal(e.hex, 3);
  e.switches(0xFF); e.run({ frames: 2 });
  assert.equal(e.hex, 8);
  e.switches(0b10000001); e.run({ frames: 2 });
  assert.equal(e.hex, 2);
  e.switches(0); e.run({ frames: 2 });
  assert.equal(e.hex, 0);
});

test('stack.asm: 1 2 3 4 5 and IN give 5 4 3 2 1 a second apart; R2 back at 0x7FFF', () => {
  const e = elf(src('stack.asm'));
  e.run({ frames: 3 });
  for (const k of [1, 2, 3, 4, 5]) { e.keys(String(k), { gap: 10 }); assert.equal(e.hex, k); }
  assert.equal(e.r(2), 0x7FFF - 5);
  assert.deepEqual(e.peek(0x7FFB, 5), [5, 4, 3, 2, 1]);
  const n0 = e.hexLog.length;
  e.pressIN();
  e.run({ s: 5 });
  const pops = e.hexLog.slice(n0);
  assert.deepEqual(pops.map(p => p.v), [5, 4, 3, 2, 1]);
  for (let i = 1; i < 5; i++) assert.equal((pops[i].mc - pops[i - 1].mc) / 2, 112012);
  assert.ok(Math.abs(112012 / 111861 - 1.0013) < 0.00005);
  assert.equal(112012 - 112000, 12);
  assert.equal(e.r(2), 0x7FFF);
  assert.equal(e.pc >= e.sym('ST2') && e.pc < e.sym('ST3'), true);   // entering again
  // the third 7 in a row is not seen: 7 7 7 pushes two
  e.keys('777', { gap: 10 });
  assert.equal(e.r(2), 0x7FFF - 2);
  e.pressIN();
  e.run({ s: 3 });
  assert.deepEqual(e.hexLog.slice(-2).map(p => p.v), [7, 7]);
  assert.equal(e.r(2), 0x7FFF);
  assert.equal(e.term, '');
  assert.equal(e.outside, 0);
});

test('grid.asm: moves, edges, marks and the grid bytes', () => {
  const e = elf(src('grid.asm'));
  // fill the rows' unused bytes and the cells with junk: the clear loop
  // writes the 64 cells only
  for (let a = 0x7000; a < 0x7200; a++) e.poke(a, 0xAA);
  e.run({ frames: 3 });
  for (let r = 0; r < 8; r++) for (let c = 0; c < 64; c++)
    assert.equal(e.peek(0x7000 + 64 * r + c), c < 8 ? 0 : 0xAA);
  assert.equal(e.hex, 0x00);
  const go = (keys, want) => { e.keys(keys, { gap: 10 }); assert.equal(e.hex, want, keys); };
  go('4', 0x00); go('9', 0x00);                    // edges: nothing moves
  go('6', 0x01); go('6', 0x02); go('1', 0x12); go('9', 0x02);
  e.pressIN(4, 10);
  assert.equal(e.peek(0x7002), 1);
  assert.equal(e.q, 1);
  // 1 1 1 1: only two are changes of the keypad byte
  go('1111', 0x22);
  assert.equal(e.q, 0);
  // exercise 1: (5,3) is 0x7143, (3,7) 0x70C7, (7,7) 0x71C7, 0x7085 is (2,5)
  // a key the keypad byte would not show (the same key a third time) is
  // made visible by pressing 5 first, which moves nothing
  const press = k => {
    if (e.io.byte === (k << 4 | k)) e.keys('5', { gap: 10 });
    e.keys(k.toString(16), { gap: 10 });
  };
  const moveTo = (r, c) => {
    while ((e.hex >> 4) < r) press(1);
    while ((e.hex >> 4) > r) press(9);
    while ((e.hex & 15) < c) press(6);
    while ((e.hex & 15) > c) press(4);
    assert.equal(e.hex, (r << 4) | c);
  };
  for (const [r, c, a] of [[5, 3, 0x7143], [3, 7, 0x70C7], [7, 7, 0x71C7], [2, 5, 0x7085]]) {
    assert.equal(0x7000 + 64 * r + c, a);
    moveTo(r, c);
    assert.equal(e.r(8), a);
    e.pressIN(4, 10);
    assert.equal(e.peek(a), 1);
  }
  go('6', 0x26); go('6', 0x27); go('1', 0x37); go('6', 0x37);   // the right edge
  moveTo(7, 0); go('1', 0x70); go('4', 0x70);
  const marked = [];
  for (let r = 0; r < 8; r++) for (let c = 0; c < 8; c++) if (e.peek(0x7000 + 64 * r + c)) marked.push(0x7000 + 64 * r + c);
  assert.deepEqual(marked, [0x7002, 0x7085, 0x70C7, 0x7143, 0x71C7]);
  for (let r = 0; r < 8; r++) for (let c = 8; c < 64; c++) assert.equal(e.peek(0x7000 + 64 * r + c), 0xAA);
  // the 0x88 test: every move from every cell agrees with a plain bounds check
  for (let p = 0; p < 0x80; p++) {
    if (p & 0x88) continue;
    for (const d of [0x10, 0xFF, 0x01, 0xF0]) {
      const r = p >> 4, c = p & 7, n = (p + d) & 0xFF;
      const dr = d === 0x10 ? 1 : d === 0xF0 ? -1 : 0, dc = d === 1 ? 1 : d === 0xFF ? -1 : 0;
      const inside = r + dr >= 0 && r + dr < 8 && c + dc >= 0 && c + dc < 8;
      assert.equal((n & 0x88) === 0, inside);
    }
  }
  assert.equal(e.sym('MOVES') & 0xFF, 0);
  assert.equal(e.term, '');
  assert.equal(e.outside, 0);
});

test('exercise 2: ex2-pushpop.asm leaves D = 44, R2 = 0x7FFE, 33 22 44 at 0x7FFD', () => {
  const e = elf(src('ex2-pushpop.asm'));
  e.untilIdle();
  assert.equal(e.d, 0x44);
  assert.equal(e.r(2), 0x7FFE);
  assert.deepEqual(e.peek(0x7FFD, 3), [0x33, 0x22, 0x44]);
  // stopping after the LDXA: D = 22 and R2 = 0x7FFF, pointing at the 11
  const f = elf(src('ex2-pushpop.asm'));
  assert.deepEqual(f.peek(20, 2), [0xF8, 0x44]);   // LDI 0x44 is at 0x0014
  f.untilPC(20);
  assert.equal(f.d, 0x22);
  assert.equal(f.r(2), 0x7FFF);
  assert.equal(f.peek(0x7FFF), 0x11);
});

test('exercise 5: ex5-squares2.asm works across a page; 12 instruction times a pass', () => {
  const e = elf(src('ex5-squares2.asm'));
  assert.equal(e.sym('SQUARES'), 0x00F8);
  for (let k = 0; k < 16; k++) { e.keys(k.toString(16)); assert.equal(e.hex, k * k); }
  e.keys('F');
  assert.equal(e.hex, 0xE1);
  assert.equal(e.cyclesBetween('SQ1', 'SQ1') / 2, 12);
});

test('exercise 6: ex6-largest.asm shows C8, and agrees with Math.max on random tables', () => {
  const e = elf(src('ex6-largest.asm'));
  e.untilIdle();
  assert.equal(e.hex, 0xC8);
  let seed = 12345;
  const rnd = () => (seed = (seed * 1103515245 + 12345) & 0x7FFFFFFF) >> 16 & 255;
  for (let t = 0; t < 50; t++) {
    const f = elf(src('ex6-largest.asm'));
    const tab = Array.from({ length: 12 }, rnd);
    f.poke('TABLE', tab);
    f.untilIdle();
    assert.equal(f.hex, Math.max(...tab));
  }
});

test('exercise 7: ex7-tape.asm plays the keys back with their timing', () => {
  const e = elf(src('ex7-tape.asm'));
  e.run({ frames: 3 });
  assert.equal(e.cyclesBetween('TP1', 'TP1') / 2, 1120);
  const gaps = [30, 50, 100, 20, 140, 12];        // frames after each key
  const keys = '37A3E5';
  const pressed = [];
  for (let i = 0; i < keys.length; i++) {
    e.key(parseInt(keys[i], 16)); pressed.push(e.mc); e.run({ frames: gaps[i] });
  }
  const rec = e.hexLog.slice();
  assert.deepEqual(rec.map(x => x.v), [...keys].map(c => parseInt(c, 16)));
  // the tape: key, hundredths since the one before, 255 for 2.55 s and more
  const tape = e.peek(0x0200, 13);
  for (let i = 1; i < keys.length; i++) {
    const h = tape[2 * i + 1], dt = (rec[i].mc - rec[i - 1].mc) / 2;
    assert.ok(Math.abs(dt - h * 1120) < 40, `gap ${i}`);
    // within a hundredth of the presses' own spacing
    assert.ok(Math.abs((pressed[i] - pressed[i - 1]) / 2 - h * 1120) <= 1120 + 40);
  }
  e.pressIN();
  assert.equal(e.peek(0x0200 + 2 * keys.length), 0xFF);
  e.run({ s: 6 });
  const play = e.hexLog.slice(rec.length);
  assert.deepEqual(play.map(x => x.v), rec.map(x => x.v));
  // every played gap is 5 instruction times (45 us) shorter than the recorded one
  for (let i = 1; i < play.length; i++)
    assert.equal(((play[i].mc - play[i - 1].mc) - (rec[i].mc - rec[i - 1].mc)) / 2, -5);
  assert.equal(Math.round(5 * IT_US), 45);
  assert.equal(1 + 4 + 5 + 3 * (256 + 114), 1120);
  // IN again: again
  const n = e.hexLog.length;
  e.pressIN(); e.run({ s: 6 });
  assert.deepEqual(e.hexLog.slice(n).map(x => x.v), rec.map(x => x.v));
  // a gap of 3 seconds is kept as 2.55
  const f = elf(src('ex7-tape.asm'));
  f.run({ frames: 3 }); f.key(1); f.run({ s: 3 }); f.key(2); f.run({ frames: 5 });
  assert.equal(f.peek(0x0203), 255);
  assert.equal(e.term, '');
  assert.equal(e.outside, 0);
});

test('the opening section: LDA R0 is LDI while R0 is the PC; the fixed-address read', () => {
  const a = elf('        .org 0\n        .db 0x40, 0x42\n        IDL\n');
  const b = elf('        .org 0\n        LDI 0x42\n        IDL\n');
  a.untilIdle(); b.untilIdle();
  assert.equal(a.d, 0x42); assert.equal(b.d, 0x42);
  assert.equal(a.r(0), b.r(0));
  assert.equal(a.it, b.it);
  const r = build('        .org 0\n        LDI HIGH(0x1234)\n        PHI R7\n        LDI LOW(0x1234)\n        PLO R7\n        LDN R7                  ; D = the byte at 0x1234\n        IDL\n');
  assert.equal(r.out.size, 8);                      // seven bytes and the IDL
  const e = elf('        .org 0\n        LDI HIGH(0x1234)\n        PHI R7\n        LDI LOW(0x1234)\n        PLO R7\n        LDN R7\n        IDL\n');
  e.poke(0x1234, 0x5A); e.untilIdle();
  assert.equal(e.d, 0x5A);
});

test('sum.asm details: E3 4C for 19,683; the X = 2 loop is 13 an entry; where things are', () => {
  const r = build(src('sum.asm'));
  assert.equal(r.syms.POWERS, 0x002D);
  assert.deepEqual([r.out.get(0x2D + 18), r.out.get(0x2D + 19)], [0xE3, 0x4C]);
  assert.equal(Math.max(...r.out.keys()), 0x0040);
  const x2 = src('sum.asm').replace(`        SEX R7                  ; X = R7: ADD and ADC read the table
SM1:    GLO R8
        ADD                     ; the entry's low byte
        PLO R8
        IRX
        GHI R8
        ADC                     ; its high byte, plus the carry
        PHI R8
        IRX
`, `SM1:    LDA R7
        STR R2
        GLO R8
        ADD
        PLO R8
        LDA R7
        STR R2
        GHI R8
        ADC
        PHI R8
`);
  assert.notEqual(x2, src('sum.asm'));
  const e = elf(x2);
  assert.equal(e.cyclesBetween('SM1', e.sym('SM3') - 5) / 2, 130);
  e.untilPC('SM3'); assert.equal(e.hex, 0x73);
});

test('the memory map table, and SNAKE layout the text quotes', () => {
  const top = (f, below = 0x10000) => Math.max(...[...build(src(f)).out.keys()].filter(a => a < below));
  assert.equal(top('copy.asm'), 0x0087);
  assert.equal(top('stack.asm'), 0x003F);
  assert.equal(top('squares.asm', 0x100), 0x0013);
  assert.equal(0x100 - 0x14, 236);
  assert.equal(top('squares.asm'), 0x010F);
  assert.equal(top('ones.asm'), 0x0022);
  assert.equal(top('grid.asm', 0x100), 0x0069);
  assert.equal(top('grid.asm'), 0x010F);
  assert.equal(build(src('grid.asm')).syms.MOVES, 0x0100);
  // stack.asm: 32,704 pushes reach down to 0x0040
  assert.equal(0x7FFF - 32704 + 1, 0x0040);
  // SNAKE: grid at 0x7000 in 64-byte rows, 30 of them; variables 0x7800; stack 0x7FF0
  const snake = readFileSync(join(BOOK, '..', 'web', 'examples', 'snake.asm'), 'utf8');
  assert.match(snake, /^GRID    = 0x7000/m);
  assert.match(snake, /^VARS    = 0x7800/m);
  assert.match(snake, /^STACK   = 0x7FF0/m);
  assert.equal(0x7000 + 30 * 64 - 1, 0x777F);
  assert.equal(8 * 64 - 64, 448);
});

test('grid.asm: 5 between repeats makes the third press count; Q comes back on a marked cell', () => {
  const e = elf(src('grid.asm'));
  e.run({ frames: 3 });
  e.keys('11', { gap: 10 }); assert.equal(e.hex, 0x20);
  e.keys('1', { gap: 10 }); assert.equal(e.hex, 0x20);   // not seen
  e.keys('51', { gap: 10 }); assert.equal(e.hex, 0x30);
  e.pressIN(4, 10); assert.equal(e.q, 1);
  e.keys('6', { gap: 10 }); assert.equal(e.q, 0);
  e.keys('4', { gap: 10 }); assert.equal(e.q, 1); assert.equal(e.hex, 0x30);
  assert.equal(e.term, '');
});

test('ones.asm: switches up one at a time count 01 to 08', () => {
  const e = elf(src('ones.asm'));
  e.run({ frames: 3 });
  for (let i = 1; i <= 8; i++) { e.switches((1 << i) - 1); e.run({ frames: 2 }); assert.equal(e.hex, i); }
});

test('the page: every listing is its example file', { skip: !existsSync(join(BOOK, 'out', S + '.html')) }, () => {
  assert.ok(checkListings(S) >= 10);
});
