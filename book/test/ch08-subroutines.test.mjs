// Chapter 8, Subroutines without a call instruction: every program on the
// page, and every number the prose quotes.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { existsSync } from 'node:fs';
import { join } from 'node:path';
import { elf, example, examples, build, checkListings, assertLib, BOOK, MC_PER_S } from './harness.mjs';

const S = 'ch08-subroutines';
const IT_PER_S = MC_PER_S / 2;                  // 111,861 instruction times a second
const src = name => example(S, name);
const hexes = e => e.hexLog.map(h => h.v);
const gaps = e => e.hexLog.slice(1).map((h, i) => (h.mc - e.hexLog[i].mc) / 2);
// The address of `SEP R4 / .db HIGH(name), LOW(name)` between two addresses
function callSite(e, name, from, to) {
  const t = e.sym(name);
  for (let a = from; a < to; a++)
    if (e.mem[a] === 0xD4 && e.mem[a + 1] === t >> 8 && e.mem[a + 2] === (t & 255)) return a;
  throw new Error(`no call of ${name}`);
}
// Run to IDL from MAIN, tracking the lowest R2 and the SCRT calls made
function runDeep(e, frames = 1200) {
  assert.ok(e.untilPC('MAIN'));
  let min = e.r(2), calls = 0, lastP = e.cpu.p, deepest = null, r6 = null;
  e.until(x => {
    if (x.r(2) < min) { min = x.r(2); deepest = x.peek(min, 0x8000 - min); r6 = x.r(6); }
    if (x.cpu.p === 4 && lastP !== 4) calls++;
    lastP = x.cpu.p;
    return x.idle;
  }, { frames });
  return { min, calls, deepest, r6 };
}

test('every example assembles inside 32K, starts with SCRT and copies lib exactly', () => {
  const files = examples(S);
  assert.deepEqual(files, ['chain.asm', 'echoes.asm', 'ex4-sum2.asm', 'ex5-hanoi.asm',
    'fastcall.asm', 'inline.asm', 'libdemo.asm', 'nested.asm']);
  for (const f of files) {
    const s = src(f);
    build(s);
    assert.ok(s.startsWith(`; ${f} (chapter 8`), f);
    assertLib(s, 'scrt');
    assert.ok(!s.includes('\t'), `${f} has a tab`);
  }
  for (const f of ['nested.asm', 'inline.asm', 'libdemo.asm', 'echoes.asm', 'ex5-hanoi.asm']) assertLib(src(f), 'delay');
  for (const f of ['libdemo.asm', 'echoes.asm']) { assertLib(src(f), 'keyed'); assertLib(src(f), 'rand'); }
});

test('fastcall.asm: 11 22 33 44, 56,009 instruction times apart, R7 left at SHOW', () => {
  const e = elf(src('fastcall.asm'));
  assert.ok(e.untilIdle({ frames: 300 }));
  assert.deepEqual(hexes(e), [0x11, 0x22, 0x33, 0x44]);
  assert.deepEqual(gaps(e), [56009, 56009, 56009]);
  assert.equal((56009 / IT_PER_S).toFixed(4), '0.5007');
  assert.equal(e.r(7), e.sym('SHOW'));
  assert.equal(e.mem[e.sym('SHOW') - 1], 0xD3);          // SEP R3 just before the entry
  // figure 8.1: D3 at 0x0050, SHOW = 0x0051 (52 64 ...), BR SHOW-1 = 30 50 at 0x0069
  assert.equal(e.sym('SHOW'), 0x0051);
  assert.deepEqual(e.peek(0x0050, 3), [0xD3, 0x52, 0x64]);
  assert.deepEqual(e.peek(0x0069, 2), [0x30, 0x50]);
  assert.equal(e.out.size, 0x6B);
  assert.equal(e.term, '');
  assert.equal(e.outside, 0);
  // a call costs SEP R7, BR SHOW-1 and SEP R3 on top of SHOW's own work
  const f = elf(src('fastcall.asm'));
  const at = f.sym('MAIN') + 8;                          // the first SEP R7
  assert.equal(f.mem[at], 0xD7);
  assert.equal(f.cyclesBetween(at, at + 1) / 2, 3 + 5 + 56000);
});

test('chain.asm: SHOW calls PAUSE; R7 and R8 both left at their entries', () => {
  const e = elf(src('chain.asm'));
  assert.ok(e.untilIdle({ frames: 300 }));
  assert.deepEqual(hexes(e), [0x11, 0x22, 0x33, 0x44]);
  assert.equal(e.r(7), e.sym('SHOW'));
  assert.equal(e.r(8), e.sym('PAUSE'));
  assert.deepEqual(gaps(e), [56012, 56012, 56012]);
  assert.equal(e.term, '');
});

test('exercise 2: PAUSE returning with SEP R3 loses 22 and 44', () => {
  const s = src('chain.asm').replace('        SEP R7                  ; back to SHOW, not to MAIN', '        SEP R3');
  assert.notEqual(s, src('chain.asm'));
  const e = elf(s);
  assert.ok(e.untilIdle({ frames: 300 }));
  assert.deepEqual(hexes(e), [0x11, 0x33]);
});

test('chain.asm with MAIN calling PAUSE directly: 00 appears, then 22 33 44', () => {
  const s = src('chain.asm').replace('        LDI 0x11\n        SEP R7', '        LDI 0x11\n        SEP R8');
  assert.notEqual(s, src('chain.asm'));
  const e = elf(s);
  assert.ok(e.untilIdle({ frames: 300 }));
  assert.deepEqual(hexes(e), [0x00, 0x22, 0x33, 0x44]);
});

test('nested.asm: 11 22 33 22 11 00, R2 back at 0x7FFF, 11 bytes of stack at most, 15 calls', () => {
  const e = elf(src('nested.asm'));
  const { min, calls, deepest } = runDeep(e, 600);
  const h = elf(src('nested.asm'));                       // R6 inside DELAY: back into SHOWD
  assert.ok(h.untilPC('DELAY'));
  assert.equal(h.r(6), callSite(h, 'DELAY', h.sym('SHOWD'), h.sym('DELAY')) + 3);
  assert.equal(h.r(6), 0x0073);
  assert.ok(e.idle);
  assert.deepEqual(hexes(e), [0x11, 0x22, 0x33, 0x22, 0x11, 0x00]);
  assert.equal(e.r(2), 0x7FFF);
  assert.equal(min, 0x7FF4);
  assert.equal(calls, 15);
  assert.equal(calls * 33, 495);
  assert.equal((495 / IT_PER_S * 1000).toFixed(1), '4.4');
  // exercise 1: one part in about 680 of the run from MAIN to IDL
  const g = elf(src('nested.asm'));
  assert.ok(g.untilPC('MAIN'));
  const t0 = g.it;
  assert.ok(g.untilIdle({ frames: 600 }));
  assert.equal(Math.round((g.it - t0) / 495 / 10) * 10, 680);
  assert.equal(((g.it - t0) / IT_PER_S).toFixed(1), '3.0');
  // the stack at its deepest (figure 8.2): 0x7FF5 up to 0x7FFF
  const at = a => deepest[a - min];
  const word = a => (at(a) << 8) | at(a - 1);            // high byte pushed first, at the higher address
  const after = (name, from, to) => callSite(e, name, e.sym(from), e.sym(to)) + 3;
  assert.equal(word(0x7FFD), after('LEV1', 'MAIN', 'LEV1'));       // 0x0042
  assert.equal(word(0x7FFB), after('LEV2', 'LEV1', 'LEV2'));       // 0x0050
  assert.equal(word(0x7FF9), after('LEV3', 'LEV2', 'LEV3'));       // 0x005E
  assert.equal(at(0x7FF7), 0x33);
  assert.equal(word(0x7FF6), after('SHOWD', 'LEV3', 'SHOWD'));     // 0x0069
  assert.deepEqual([word(0x7FFD), word(0x7FFB), word(0x7FF9), word(0x7FF6)], [0x0042, 0x0050, 0x005E, 0x0069]);
  assert.equal(e.term, '');
});

test('the startup leaves R0 at the SEP R3 before CALL; ECHOES stirs RAND at 73 a pass', () => {
  const e = elf(src('fastcall.asm'));
  assert.ok(e.untilPC('MAIN'));
  assert.equal(e.r(0), e.sym('CALL') - 1);
  assert.equal(e.cpu.ie, 0);
  assert.equal(e.cpu.x, 2);
  assert.equal(e.r(2), 0x7FFF);
  const g = elf(src('echoes.asm'));
  assert.equal(g.cyclesBetween('WAITIN', 'WAITIN') / 2, 73);
  assert.equal(Math.round(IT_PER_S / 73), 1532);
  // DELAY with D = 60, as ECHOES plays a key: 1 + 60 x 1,120 + 1
  assert.equal(1 + 60 * 1120 + 1, 67202);
});

test('SCRT: 18 instruction times in, 15 out, as nested.asm measures them', () => {
  const e = elf(src('nested.asm'));
  const at = callSite(e, 'LEV3', e.sym('LEV2'), e.sym('LEV3'));
  assert.equal(e.cyclesBetween(at, 'LEV3') / 2, 18);
  const ret = e.sym('SHOWD') - 1;                         // LEV3's SEP R5
  assert.equal(e.mem[ret], 0xD5);
  assert.equal(e.cyclesBetween(ret, at + 3) / 2, 15);
});

test('inline.asm: 03 02 01 00 round and round; times from the inline bytes', () => {
  const e = elf(src('inline.asm'));
  e.run({ s: 7 });
  assert.deepEqual(hexes(e).slice(0, 9), [3, 2, 1, 0, 3, 2, 1, 0, 3]);
  const g = gaps(e);
  assert.deepEqual(g.slice(0, 4), [112072, 112072, 112072, 28073]);
  assert.equal((112072 / IT_PER_S).toFixed(3), '1.002');
  assert.equal(e.term, '');
  // five bytes a call with inline arguments; eight with LDI / PLO R7 / LDI
  const a = build('        SEP R4\n        .db 0x01, 0x23\n        .db 0x03, 100\n').out.size;
  const b = build('        LDI 0x03\n        PLO R7\n        LDI 100\n        SEP R4\n        .db 0x01, 0x23\n').out.size;
  assert.deepEqual([a, b], [5, 8]);
});

test('inline.asm with SHOWN reading one byte: the time byte runs as OUT 4 and the countdown goes on', () => {
  const s = src('inline.asm').replace('        LDA R6                  ; the time; R6 is now the return address', '        LDI 50');
  assert.notEqual(s, src('inline.asm'));
  const e = elf(s);
  e.run({ s: 5 });
  const v = hexes(e);
  // 03, a stray byte, 02, a stray byte, 01, a stray byte, 00 (25 is INC R9), 03 ...
  assert.deepEqual([v[0], v[2], v[4], v[6], v[7]], [3, 2, 1, 0, 3]);
  assert.deepEqual([v[1], v[3], v[5]], [0, 0, 0]);   // the stray value is 00
  assert.ok(v.length >= 10);
  assert.equal(e.mem[e.sym('MAIN') + 4], 100);
  assert.equal(e.mem[e.sym('MAIN') + 19], 25);           // the last call's time byte
  assert.ok(e.outside > 0);                              // the stack has left the ELF II's 32K
  // after the first stray OUT 4, R2 is 0x8000; it climbs 3 a pass round the loop
  const f = elf(s);
  assert.ok(f.until(x => x.hexLog.length >= 2));
  f.run({ mc: 4 });
  assert.equal(f.r(2), 0x8000);
  const g = elf(s), at = [];
  for (let i = 0; i < 3; i++) { assert.ok(g.untilPC('MAIN', { frames: 600 })); at.push(g.r(2)); g.run({ mc: 2 }); }
  assert.deepEqual(at, [0x7FFF, 0x8002, 0x8005]);
});

test('libdemo.asm: 4 shows 0F then 04, 7 shows A5 then 07; RAND costs 72 with its call', () => {
  const e = elf(src('libdemo.asm'));
  e.run({ frames: 3 });
  e.key(4); e.run({ frames: 3 });
  assert.equal(e.hex, 0x0F);
  e.run({ s: 1.05 });
  assert.equal(e.hex, 0x04);
  e.key(7); e.run({ frames: 3 });
  assert.equal(e.hex, 0xA5);
  e.run({ s: 1.05 });
  assert.equal(e.hex, 0x07);
  assert.equal(e.term, '');
  const f = elf(src('libdemo.asm'));
  const at = callSite(f, 'RAND', f.sym('MN1'), f.sym('KEYED'));
  f.run({ frames: 2 }); f.key(4);
  assert.equal(f.cyclesBetween(at, at + 3) / 2, 72);
});

// ECHOES: wait for the player's turn, read what the display played
function playback(e) {
  const n = e.hexLog.length;
  assert.ok(e.untilPC('RD2', { frames: 3000 }), 'never reached the player\'s turn');
  return e.hexLog.slice(n).map(h => h.v);
}

test('echoes.asm: rounds played right, then a mistake shows EE and the round', () => {
  const e = elf(src('echoes.asm'));
  e.run({ frames: 30 });
  assert.equal(e.hex, 0xEC);
  e.pressIN();
  const seq = [];
  for (let round = 1; round <= 6; round++) {
    const shown = playback(e);
    assert.equal(shown.length, round);
    shown.forEach((v, i) => assert.equal(v >> 4, (i + 1) & 15));
    const keys = shown.map(v => v & 15);
    assert.deepEqual(keys.slice(0, round - 1), seq);
    seq.push(keys[round - 1]);
    assert.deepEqual([e.peek(0x7000, round)].flat(), seq);
    // no key equals the one before it, and the first is not the key the
    // keypad held at the start (0 at power-on)
    assert.notEqual(seq[0], 0);
    for (let i = 1; i < seq.length; i++) assert.notEqual(seq[i], seq[i - 1]);
    for (let i = 0; i < round; i++) {
      e.key(seq[i]); e.run({ frames: 6 });
      assert.equal(e.hex, (((i + 1) & 15) << 4) | seq[i]);
    }
  }
  // the gap between keys in the playback: 0.6 s
  const p = e.hexLog.length;
  playback(e);
  const g = e.hexLog.slice(p).slice(1).map((h, i) => (h.mc - e.hexLog[p + i].mc) / MC_PER_S);
  for (const t of g) assert.equal(t.toFixed(2), '0.60');
  // a wrong first key: not the one wanted, and not the one last pressed
  const want = e.peek(0x7000);
  const wrong = [...Array(16).keys()].find(k => k !== want && k !== seq[seq.length - 1]);
  e.key(wrong); e.run({ frames: 6 });
  assert.deepEqual(hexes(e).slice(-2), [0x10 | wrong, 0xEE]);     // EE at once
  e.run({ s: 1.1 });
  assert.equal(e.hex, 7);                     // the seventh round reached
  // IN starts again: a new sequence, a key long
  e.pressIN();
  assert.equal(playback(e).length, 1);
  assert.equal(e.term, '');
  assert.equal(e.outside, 0);
});

test('echoes.asm with MAXLEN = 3: the whole game shows CC', () => {
  const s = src('echoes.asm').replace('MAXLEN  = 32', 'MAXLEN  = 3');
  assert.notEqual(s, src('echoes.asm'));
  const e = elf(s);
  e.run({ frames: 10 });
  e.pressIN();
  for (let round = 1; round <= 3; round++) {
    const keys = playback(e).map(v => v & 15);
    for (const k of keys) { e.key(k); e.run({ frames: 6 }); }
  }
  e.run({ frames: 6 });
  assert.equal(e.hex, 0xCC);
});

test('exercise 6: the first key pressed twice during the playback is invisible at the turn', () => {
  const e = elf(src('echoes.asm'));
  e.run({ frames: 10 });
  e.pressIN();
  const k0 = playback(e)[0] & 15;
  e.key(k0); e.run({ frames: 6 });
  assert.ok(e.untilPC('RD1', { frames: 300 }));        // round 2 is playing
  const first = e.peek(0x7000);
  e.key(first); e.run({ frames: 3 }); e.key(first); e.run({ frames: 3 });
  assert.ok(e.untilPC('RD2', { frames: 600 }));
  const n = e.hexLog.length;
  e.key(first); e.run({ frames: 30 });
  assert.equal(e.hexLog.length, n);                      // the press did nothing
  e.key(first ^ 1); e.run({ frames: 12 });               // any other key is a mistake
  assert.equal(e.hex, 0xEE);
});

test('exercise 4: SUM2 shows 38, then 32 with Q on for the carry', () => {
  const e = elf(src('ex4-sum2.asm'));
  e.run({ frames: 5 });
  assert.equal(e.hex, 0x38);
  assert.equal(e.q, 0);
  e.pressIN();
  assert.ok(e.untilIdle());
  assert.equal(e.hex, 0x32);
  assert.equal(e.q, 1);
  assert.equal(e.term, '');
});

test('exercise 5: Hanoi, 15 moves, 18 bytes of stack, R7 and R8 restored', () => {
  const e = elf(src('ex5-hanoi.asm'));
  const { min, calls } = runDeep(e, 1200);
  assert.ok(e.idle);
  const moves = [];
  (function h(n, f, t) { if (!n) return; const v = 6 - f - t; h(n - 1, f, v); moves.push(f * 16 + t); h(n - 1, v, t); })(4, 1, 3);
  assert.deepEqual(hexes(e), [...moves, 0x0F]);
  assert.equal(moves.length, 15);
  assert.equal(min, 0x7FFF - 18);
  assert.equal(e.r(2), 0x7FFF);
  assert.equal(e.r(7) & 0xFF, 4);
  assert.equal(e.r(8), 0x0103);
  assert.equal(calls, 1 + 30 + 15);          // MAIN's, two in each of 15 HANOIs with disks, a DELAY a move
});

test('exercise 3: RET sets X back to 2 whatever the subroutine left', () => {
  const s = src('ex4-sum2.asm').replace('        DEC R2\n        SEP R5', '        DEC R2\n        SEX RA\n        SEP R5');
  assert.notEqual(s, src('ex4-sum2.asm'));
  const e = elf(s);
  assert.ok(e.untilPC('MN1'));
  assert.equal(e.cpu.x, 2);
});

test('the page: every listing is its example file', { skip: !existsSync(join(BOOK, 'out', S + '.html')) }, () => {
  assert.ok(checkListings(S) >= 8);
});
