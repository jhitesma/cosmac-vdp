// Chapter 6, the keypad and the IN button: every program on the page, and
// every claim and number the text makes about them.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { existsSync } from 'node:fs';
import { join } from 'node:path';
import { elf, example, examples, build, checkListings, BOOK, MC_PER_S, MC_US } from './harness.mjs';

const SLUG = 'ch06-keypad';
const src = name => example(SLUG, name);
const IT_US = 2 * MC_US;                      // one instruction time, us
const IT_PER_S = MC_PER_S / 2;                // 111,861 instruction times a second

// A change of the hex display after the start: the values in order
const shown = e => e.hexLog.map(h => h.v);

test('every example assembles inside 32K, and the listings match', () => {
  const names = examples(SLUG);
  assert.ok(names.length >= 10);
  for (const n of names) build(src(n));
  const page = join(BOOK, 'out', SLUG + '.html');
  if (existsSync(page)) assert.ok(checkListings(SLUG) >= 10);
});

test('the INP 4 opcodes and the table: INP n is 0x68 + n, OUT n 0x60 + n', () => {
  for (let n = 1; n <= 7; n++) {
    assert.equal(build(`        .org 0\n        INP ${n}\n`).out.get(0), 0x68 + n);
    assert.equal(build(`        .org 0\n        OUT ${n}\n`).out.get(0), 0x60 + n);
  }
  // the assembler refuses port 0
  assert.throws(() => build('        .org 0\n        INP 0\n'));
  // XRI 9 ^ 4 is XRI 0x0D, and so on
  const r = build(src('cross.asm'));
  const bytes = [...r.out.entries()].sort((a, b) => a[0] - b[0]).map(x => x[1]);
  const at = bytes.findIndex((b, i) => b === 0xFB && bytes[i + 1] === 9);
  assert.deepEqual(bytes.slice(at, at + 12), [0xFB, 9, 0x32, r.syms.CRU & 0xFF, 0xFB, 0x0D, 0x32, r.syms.CRL & 0xFF,
    0xFB, 0x02, 0x32, r.syms.CRR & 0xFF]);
});

test('echo.asm: 4 then 6 shows 46; switches set the same byte; 4 instruction times a pass', () => {
  const e = elf(src('echo.asm'));
  e.run({ frames: 2 });
  assert.equal(e.hex, 0x00);
  e.keys('46');
  assert.equal(e.hex, 0x46);
  e.keys('6');
  assert.equal(e.hex, 0x66);
  e.keys('6');
  assert.equal(e.hex, 0x66);
  e.switches(e.io.byte ^ 0x80); e.run({ frames: 2 });   // the switch marked 7
  assert.equal(e.hex, 0xE6);
  e.switches(0x81); e.run({ frames: 2 });
  assert.equal(e.hex, 0x81);
  e.keys('A');                               // a key shifts the switches' byte too
  assert.equal(e.hex, 0x1A);
  assert.equal(e.cyclesBetween('EC1', 'EC1') / 2, 4);
  assert.equal(Math.floor(IT_PER_S / 4), 27965);
  // INP wrote the byte at M(R2) = 0x7FFF, and R2 is back there
  assert.equal(e.peek(0x7FFF), 0x1A);
  assert.equal(e.r(2), 0x7FFF);
  assert.equal(e.outside, 0);
  assert.equal(e.term, '');
});

test('echo.asm without SEX R2: INP writes over the OUT that follows it', () => {
  const bad = src('echo.asm').replace('        SEX R2\n', '');
  const e = elf(bad);
  const ec1 = e.sym('EC1');
  e.run({ frames: 2 });
  assert.ok(e.idle);                              // the 00 went over OUT 4 and ran as IDL
  assert.equal(e.peek(ec1 + 1), 0x00);
  assert.equal(e.pc, ec1 + 2);                    // IDL at EC1 + 1 has been fetched
  const e2 = elf(bad, { switches: 0x7B });        // 7B over the OUT: SEQ
  e2.run({ frames: 2 });
  assert.equal(e2.peek(ec1 + 1), 0x7B);
  assert.equal(e2.q, 1);
  assert.ok(!e2.idle);                            // it loops, running SEQ in place of OUT
  assert.equal(e2.hexLog.length, 0);              // and never writes the display
  assert.ok(e2.untilPC('EC1', { frames: 1 }));
  const r2 = e2.r(2);
  assert.ok(r2 < 0x7FFF);                         // DEC R2 with no OUT: R2 walks down
  e2.step(); e2.step(); e2.step(); e2.step();
  assert.equal(e2.r(2), r2 - 1);
});

test('xzero.asm: the keypad byte becomes the next instruction', () => {
  const a = elf(src('xzero.asm'), { switches: 0x7B });
  a.run({ frames: 30 });
  assert.equal(a.q, 1);
  assert.ok(a.idle);
  assert.equal(a.peek(1), 0x7B);
  assert.equal(a.pc, 3);                           // stopped at the IDL at 0x0002
  // Q held on prints nothing on the Q terminal
  assert.equal(a.term, '');
  const b = elf(src('xzero.asm'));
  b.run({ frames: 2 });
  assert.ok(b.idle);
  assert.equal(b.q, 0);
  assert.equal(b.pc, 2);                           // stopped at 0x0001
  // in the emulator: press 7 then B on a byte of 00
  const c = elf(src('xzero.asm'), { switches: 0x00 });
  c.key(7); c.key(0xB);
  c.run({ frames: 2 });
  assert.equal(c.q, 1);
  // with the source's own C4 left in place (any byte not 00): a NOP, then IDL
  assert.equal(build(src('xzero.asm')).out.get(1), 0xC4);
});

test('keycount.asm: 7 three times counts two; 0 first from 00 is invisible', () => {
  const e = elf(src('keycount.asm'));
  e.run({ frames: 2 });
  assert.deepEqual(shown(e), [0]);
  e.keys('777');
  assert.equal(e.hex, 2);
  e.keys('5');
  assert.equal(e.hex, 3);
  e.keys('7');                       // 75 -> 57
  assert.equal(e.hex, 4);
  // from a byte of 00 a first 0 changes nothing
  const z = elf(src('keycount.asm'));
  z.run({ frames: 2 }); z.keys('0');
  assert.equal(z.hex, 0);
  z.keys('0'); assert.equal(z.hex, 0);
  z.keys('1'); assert.equal(z.hex, 1);
  // the starting byte is not a press, whatever it is
  const s = elf(src('keycount.asm'), { switches: 0x46 });
  s.run({ frames: 5 });
  assert.equal(s.hex, 0);
  // a switch flipped is a change, so it counts
  s.switches(0x47); s.run({ frames: 2 });
  assert.equal(s.hex, 1);
  // a pass with no change: 8 instruction times, 71.5 us
  assert.equal(s.cyclesBetween('KC1', 'KC1') / 2, 8);
  assert.equal((8 * IT_US).toFixed(1), '71.5');
  assert.equal(s.term, '');
});

test('exercise 1: 3 A A 5 1 1 1 from 00', () => {
  const bytes = [];
  let b = 0;
  for (const k of [3, 0xA, 0xA, 5, 1, 1, 1]) { b = ((b << 4) | k) & 0xFF; bytes.push(b); }
  assert.deepEqual(bytes, [0x03, 0x3A, 0xAA, 0xA5, 0x51, 0x11, 0x11]);
  const e = elf(src('keycount.asm'));
  e.run({ frames: 2 });
  e.keys('3AA5111');
  assert.equal(e.hex, 6);
  // a press is invisible exactly when the byte is kk and the key is k
  for (let byte = 0; byte < 256; byte++) for (let k = 0; k < 16; k++) {
    const after = ((byte << 4) | k) & 0xFF;
    assert.equal(after === byte, byte === (k << 4 | k));
  }
});

test('exercise 5: the 4-instruction-time poll counts the same', () => {
  const e = elf(src('ex5-poll.asm'));
  e.run({ frames: 2 });
  e.keys('777'); assert.equal(e.hex, 2);
  e.keys('3AA5111'); assert.equal(e.hex, 8);
  assert.equal(e.cyclesBetween('KC1', 'KC1') / 2, 4);
  assert.equal((4 * IT_US).toFixed(1), '35.8');
  const s = elf(src('ex5-poll.asm'), { switches: 0x99 });
  s.run({ frames: 3 }); assert.equal(s.hex, 0);
  s.keys('9'); assert.equal(s.hex, 0);
  s.keys('1'); assert.equal(s.hex, 1);
});

test('enter.asm: bytes stored from 0x0100, counted, then played back a second each', () => {
  const e = elf(src('enter.asm'));
  e.run({ frames: 2 });
  assert.equal(e.hex, 0);
  e.keys('3F'); e.pressIN();
  assert.equal(e.hex, 1);
  e.keys('46'); e.pressIN();
  assert.equal(e.hex, 2);
  e.keys('4646'); e.pressIN();           // the same byte again: 4 6 4 6 are all changes
  assert.equal(e.hex, 3);
  e.keys('1E5'); e.pressIN();            // only the last two keys count
  assert.equal(e.hex, 4);
  assert.deepEqual(e.peek(0x0100, 4), [0x3F, 0x46, 0x46, 0xE5]);
  // IN with no key: the playback starts
  const n = e.hexLog.length;
  e.holdIN(true);
  assert.ok(e.untilPC('PLAY', { frames: 5 }));
  e.holdIN(false);
  assert.ok(e.untilIdle({ frames: 400 }));
  const play = e.hexLog.slice(n);
  assert.deepEqual(play.map(h => h.v), [0x3F, 0x46, 0x46, 0xE5]);
  assert.equal(e.hex, 0xE5);
  assert.equal(e.r(8), 0x0104);
  const r = build(src('enter.asm'));
  assert.equal(r.out.size, 111);
  assert.equal(Math.max(...r.out.keys()), 0x006E);
  // one byte every 112,002 instruction times plus the loop around it
  const gaps = play.slice(1).map((h, i) => (h.mc - play[i].mc) / 2);
  // OUT, DEC R2, the delay, DEC R7, BR, GLO, BZ, LDA, STR
  for (const g of gaps) assert.equal(g, 112010);
  assert.equal(e.outside, 0);
  assert.equal(e.term, '');
});

test('enter.asm: the delay loop is 112,002 instruction times, 1.3 ms over a second', () => {
  const e = elf(src('enter.asm'));
  e.run({ frames: 2 }); e.keys('12'); e.pressIN();
  e.holdIN(true); assert.ok(e.untilPC('PLAY', { frames: 5 })); e.holdIN(false);
  // from the LDI 100 (two instructions before PL2) to the DEC R7 after the loop
  const start = e.sym('PL2') - 3;
  assert.ok(e.untilPC(start));
  const t0 = e.mc;
  // DEC R7 is the instruction after BNZ PL2
  const decR7 = e.sym('PL9') - 3;
  assert.ok(e.untilPC(decR7, { frames: 100 }));
  assert.equal((e.mc - t0) / 2, 112002);
  assert.equal(((112002 * IT_US / 1e3) - 1000).toFixed(1), '1.3');
});

test('the settling pause after an edge of IN is 770 instruction times', () => {
  const e = elf(src('enter.asm'));
  e.run({ frames: 2 }); e.keys('12');
  e.holdIN(true);
  const en4 = e.sym('EN4');
  assert.equal(e.cyclesBetween(en4 - 3, en4 + 4) / 2, 770);
  e.holdIN(false);
  const h = elf(src('hilo.asm'));
  h.holdIN(true);
  const hl7 = h.sym('HL7');
  assert.equal(h.cyclesBetween(hl7 - 3, hl7 + 4) / 2, 770);
});

test('exercise 3: 44 twice needs a third key in front', () => {
  const e = elf(src('enter.asm'));
  e.run({ frames: 2 });
  e.keys('44'); e.pressIN();
  assert.equal(e.hex, 1);
  e.keys('44');                     // invisible: the byte stays 44
  e.pressIN();                      // so this IN ends the entry
  assert.ok(e.untilIdle({ frames: 200 }));
  assert.deepEqual(e.peek(0x0100, 2), [0x44, 0x00]);
  const f = elf(src('enter.asm'));
  f.run({ frames: 2 });
  f.keys('44'); f.pressIN();
  f.keys('144'); f.pressIN();
  assert.equal(f.hex, 2);
  assert.deepEqual(f.peek(0x0100, 2), [0x44, 0x44]);
  // a key pressed while IN is held counts towards the next byte
  const h = elf(src('enter.asm'));
  h.run({ frames: 2 });
  h.keys('12'); h.holdIN(true); h.run({ frames: 3 });
  h.keys('3'); h.holdIN(false); h.run({ frames: 3 });
  assert.equal(h.hex, 1);
  h.keys('4'); h.pressIN();
  assert.equal(h.hex, 2);
  h.pressIN();
  assert.ok(h.untilIdle({ frames: 200 }));
  assert.deepEqual(h.peek(0x0100, 2), [0x12, 0x34]);
  // and an IN at the start with no key ends at once, nothing stored
  const g = elf(src('enter.asm'), { switches: 0x55 });
  g.run({ frames: 2 }); g.pressIN();
  assert.ok(g.untilIdle({ frames: 10 }));
  assert.equal(g.hex, 0);
});

// The number hilo.asm draws from a seed in R9, as the formula says
function hiloNumber(r9) {
  let x = (r9 | 1) & 0xFFFF;
  x ^= (x << 7) & 0xFFFF; x ^= x >> 9; x ^= (x << 8) & 0xFFFF;
  return x & 0xFF;
}

function playHilo(e, strategy) {
  // returns the display after each guess
  const out = [];
  let lo = 0, hi = 255;
  for (let i = 0; i < 20; i++) {
    const g = strategy(lo, hi, i);
    const h = g.toString(16).padStart(2, '0');
    e.keys(h); e.pressIN();
    out.push({ g, hex: e.hex, q: e.q });
    if (e.q) break;
    if ((e.hex & 15) === 0xA) hi = g - 1; else lo = g + 1;
  }
  return out;
}

test('hilo.asm: the seed, the number, and a binary search', () => {
  for (const wait of [37, 200, 611]) {
    const e = elf(src('hilo.asm'));
    e.run({ frames: wait });
    assert.equal(e.hex, 0);
    e.holdIN(true);
    assert.ok(e.untilPC('HL2', { frames: 2 }));
    const secret = e.r(8) & 0xFF;
    assert.equal(secret, hiloNumber(e.r(9)));
    e.holdIN(false); e.run({ frames: 3 });
    const log = playHilo(e, (lo, hi) => (lo + hi) >> 1);
    let misses = 0;
    for (const s of log) {
      if (s.g === secret) { assert.equal(s.hex, secret); assert.equal(s.q, 1); }
      else {
        misses++;
        assert.equal(s.hex, (misses << 4) | (s.g > secret ? 0xA : 0xB));
        assert.equal(s.q, 0);
      }
    }
    assert.equal(log.at(-1).g, secret);
    assert.ok(log.length <= 9);
    assert.equal(e.term, '');
    // Q held on for a few seconds prints nothing on the Q terminal
    e.run({ s: 3 });
    assert.equal(e.q, 1);
    assert.equal(e.term, '');
    // IN again: a new game, Q off and the display at 00
    e.pressIN();
    assert.equal(e.q, 0);
    assert.equal(e.hex, 0);
  }
});

test('hilo.asm: the seed loop is 2 instruction times; R9 wraps in 1.17 s', () => {
  const e = elf(src('hilo.asm'));
  assert.equal(e.cyclesBetween('HL1', 'HL1') / 2, 2);
  assert.equal((65536 * 2 / IT_PER_S).toFixed(2), '1.17');
  assert.equal((2 * IT_US).toFixed(1), '17.9');
});

test('hilo.asm: misses stop at F, and 255 takes nine guesses by halving', () => {
  // every number takes at most nine guesses by halving, 255 among the nine
  const guesses = n => { let lo = 0, hi = 255, k = 0; for (;;) { const g = (lo + hi) >> 1; k++; if (g === n) return k; if (g > n) hi = g - 1; else lo = g + 1; } };
  let worst = 0, nines = 0;
  for (let n = 0; n < 256; n++) { worst = Math.max(worst, guesses(n)); if (guesses(n) === 9) nines++; }
  assert.equal(worst, 9);
  assert.equal([...Array(256).keys()].filter(n => guesses(n) === 8).length, 128);
  assert.equal(guesses(0x7F), 1);
  assert.equal(guesses(255), 9);
  assert.equal(nines, 1);
  // force the number to 255 and play: the last miss shows 8B
  const e = elf(src('hilo.asm'));
  e.run({ frames: 10 });
  e.holdIN(true); assert.ok(e.untilPC('HL2', { frames: 2 }));
  e.cpu.r[8] = (e.r(8) & 0xFF00) | 0xFF;
  e.holdIN(false); e.run({ frames: 3 });
  const log = playHilo(e, (lo, hi) => (lo + hi) >> 1);
  assert.deepEqual(log.map(s => s.g), [127, 191, 223, 239, 247, 251, 253, 254, 255]);
  assert.equal(log[7].hex, 0x8B);
  assert.equal(log[8].hex, 0xFF);
  // seventeen wrong guesses of 00 against 255: the count stops at F
  const f = elf(src('hilo.asm'));
  f.run({ frames: 10 });
  f.holdIN(true); assert.ok(f.untilPC('HL2', { frames: 2 }));
  f.cpu.r[8] = (f.r(8) & 0xFF00) | 0xFF;
  f.holdIN(false); f.run({ frames: 3 });
  f.keys('00');
  const seen = [];
  for (let i = 0; i < 17; i++) { f.pressIN(); seen.push(f.hex); }
  assert.equal(seen[0], 0x1B);
  assert.equal(seen[14], 0xFB);
  assert.equal(seen[16], 0xFB);
});

test('cross.asm: moves, edges, and the third press', () => {
  const e = elf(src('cross.asm'));
  e.run({ frames: 2 });
  assert.equal(e.hex, 0x11);
  const seq = (keys, want) => { e.keys(keys); assert.equal(e.hex, want, `after ${keys}`); };
  seq('9', 0x01);
  seq('9', 0x01);                  // the edge: seen, but no move
  seq('4', 0x00);
  seq('1', 0x10);
  seq('1', 0x20);
  seq('1', 0x20);                  // 11 -> 11: the third 1 is invisible
  seq('6', 0x21);
  seq('6', 0x22);
  seq('6', 0x22);                  // invisible again
  seq('5', 0x22);                  // not a direction
  seq('6', 0x23);                  // 66 -> 65 -> 56: seen
  seq('7C', 0x23);
  // the starting byte does not move the dot, even if it ends in 6
  const s = elf(src('cross.asm'), { switches: 0x46 });
  s.run({ frames: 5 });
  assert.equal(s.hex, 0x11);
  assert.equal(s.term, '');
});

test('exercise 6: the sum of two entered bytes, Q for the carry', () => {
  const run = (a, b) => {
    const e = elf(src('ex6-sum.asm'));
    e.run({ frames: 2 });
    e.keys(a.toString(16).padStart(2, '0')); e.pressIN();
    assert.equal(e.hex, a);
    e.keys(b.toString(16).padStart(2, '0')); e.pressIN();
    assert.ok(e.idle);
    return [e.hex, e.q, e.term];
  };
  assert.deepEqual(run(0x12, 0x34), [0x46, 0, '']);
  assert.deepEqual(run(0xC8, 0x64), [0x2C, 1, '']);
  assert.deepEqual(run(0xFF, 0x01), [0x00, 1, '']);
  assert.deepEqual(run(0x77, 0x77), [0xEE, 0, '']);   // repeats do not matter here
});

test('exercise 7: 5 repeats the last key', () => {
  const e = elf(src('ex7-again.asm'));
  e.run({ frames: 2 });
  assert.equal(e.hex, 0x11);
  const seq = (keys, want) => { e.keys(keys); assert.equal(e.hex, want, `after ${keys}`); };
  seq('4', 0x10);
  seq('665', 0x13);
  seq('9', 0x03);
  seq('1', 0x13);
  seq('15', 0x33);
  seq('5', 0x33);                  // the edge
  seq('4', 0x32);
  seq('5', 0x31);
  seq('5', 0x30);                  // 45 -> 55: the second 5 is seen
  seq('6', 0x31);
  seq('5', 0x32);
  seq('5', 0x33);                  // 6 5 5 moves three
  seq('7', 0x33);                  // 7 is no move, and 5 after it repeats 7
  seq('5', 0x33);
  assert.equal(e.term, '');
});

test('exercise 8: four digits by change alone', () => {
  // from 00: EE, then any key starts the entry
  const e = elf(src('ex8-four.asm'));
  e.run({ frames: 2 });
  assert.equal(e.hex, 0xEE);
  e.keys('0'); assert.equal(e.hex, 0xEE);          // 00 -> 00: unseen
  e.keys('1'); assert.equal(e.hex, 0x00);
  const want = [0x01, 0x10, 0x11, 0x20, 0x21, 0x30, 0x31, 0x77];
  '78787878'.split('').forEach((k, i) => { e.keys(k); assert.equal(e.hex, want[i], `key ${i}`); });
  assert.deepEqual(e.peek('RES', 2), [0x77, 0x77]);
  // then the two bytes alternate, a second each
  e.run({ s: 1.2 });
  assert.equal(e.hex, 0x77);
  // 0F0F from a byte whose digits differ: no EE
  const f = elf(src('ex8-four.asm'), { switches: 0x12 });
  f.run({ frames: 2 });
  assert.equal(f.hex, 0x00);
  f.keys('0F'); assert.equal(f.hex, 0x10);
  f.keys('35'); assert.equal(f.hex, 0x1E);         // 3 then 5: not a pair
  f.keys('F0'); assert.equal(f.hex, 0x20);
  f.keys('0FF0');
  assert.deepEqual(f.peek('RES', 2), [0x0F, 0x0F]);
  const n = f.hexLog.length;
  f.run({ s: 3.1 });
  assert.deepEqual(f.hexLog.slice(n).map(h => h.v).slice(0, 3), [0x0F, 0x0F, 0x0F]);
  // A123: keys A 5, 1 E, 2 D, 3 C
  const g = elf(src('ex8-four.asm'), { switches: 0x12 });
  g.run({ frames: 2 });
  g.keys('A51E2D3C');
  assert.deepEqual(g.peek('RES', 2), [0xA1, 0x23]);
  const m = g.hexLog.length;
  g.run({ s: 2.1 });
  assert.deepEqual(g.hexLog.slice(m - 1).map(h => h.v).slice(0, 3), [0xA1, 0x23, 0xA1]);
  // the digit-plus-position scheme the text rejects loses 8 then 7
  const keysFor = ds => ds.map((d, i) => (d + i) & 15);
  assert.deepEqual(keysFor([8, 7, 6]), [8, 8, 8]);
  // the mistake the text admits: 7 7 is E with the byte at 77, so a retry's 7 is lost
  const m2 = elf(src('ex8-four.asm'), { switches: 0x12 });
  m2.run({ frames: 2 });
  m2.keys('77'); assert.equal(m2.hex, 0x0E);
  m2.keys('7'); assert.equal(m2.hex, 0x0E);      // invisible
  m2.keys('8'); assert.equal(m2.hex, 0x01);      // 8 taken as a new digit
  // every press of the pair scheme changes the byte, for all 65,536 inputs
  // starting from a byte with two different digits
  for (let v = 0; v < 65536; v++) {
    const ds = [v >> 12, (v >> 8) & 15, (v >> 4) & 15, v & 15];
    let b = 0x12;
    for (const d of ds) for (const k of [d, 15 - d]) {
      const nb = ((b << 4) | k) & 0xFF; assert.notEqual(nb, b); b = nb;
    }
  }
  assert.equal(e.term, '');
});
