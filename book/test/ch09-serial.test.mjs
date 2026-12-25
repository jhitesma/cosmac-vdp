// Chapter 9, "Bits down a wire: serial on Q": every program of the chapter
// on the model, and every number the page quotes.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { existsSync } from 'node:fs';
import { join } from 'node:path';
import { elf, example, examples, lib, build, checkListings, assertLib, BOOK, MC_PER_S, MC_US } from './harness.mjs';

const SLUG = 'ch09-serial';
const src = name => example(SLUG, name);
const IT_PER_S = MC_PER_S / 2;                       // 111,861.3

// Intervals between changes of Q, in instruction times
const gaps = e => e.qLog.slice(1).map((x, i) => (x.mc - e.qLog[i].mc) / 2);
// Run a program that ends in IDL, and let the terminal finish
function done(e, frames = 600) {
  assert.ok(e.untilIdle({ frames }), 'the program never reached IDL');
  e.itIdle = e.it;                                   // instruction times to the IDL
  e.run({ ms: 20 });
  assert.equal(e.outside, 0);
  return e;
}
// hello.asm with another BITN, or with pads taken out
const helloWith = (bitn, edit = s => s) =>
  edit(src('hello.asm')).replace(/^BITN    = 27$/m, `BITN    = ${bitn}`);
// The machine cycles at which each character's start bit began, for bits of `bit` cycles
function starts(e, bit) {
  const out = [];
  let next = -Infinity;
  for (const x of e.qLog) if (x.q === 1 && x.mc >= next) { out.push(x.mc); next = x.mc + 9 * bit; }
  return out;
}
const HELLO = 'HELLO FROM THE ELF II\r\n';
const BANNER = 'COSMAC VDP v0.2  256K';

test('every example assembles inside 32K, with the shared routines copied exactly', () => {
  const files = examples(SLUG);
  assert.deepEqual(files, ['ascii.asm', 'ex4-backwards.asm', 'ex5-putc2400.asm', 'ex6-putc9600.asm',
    'hello.asm', 'keyecho.asm', 'lines.asm', 'onechar.asm', 'wrongbaud.asm']);
  for (const f of files) {
    const s = src(f);
    build(s);
    assertLib(s, 'scrt');
    assert.ok(s.startsWith(`; ${f} (chapter 9`), `${f}: header`);
    assert.ok(!/\t/.test(s), `${f}: a tab`);
  }
  for (const f of ['hello.asm', 'ascii.asm', 'lines.asm', 'keyecho.asm', 'ex4-backwards.asm']) {
    assertLib(src(f), 'putc'); assertLib(src(f), 'print');
  }
  assertLib(src('lines.asm'), 'delay');
  assertLib(src('keyecho.asm'), 'keyed');
  assertLib(src('ex5-putc2400.asm'), 'print');
  assertLib(src('ex6-putc9600.asm'), 'print');
  // HEXCH is the same in the three programs that have it
  const hexch = s => s.slice(s.indexOf('; HEXCH:'), s.indexOf('SEP R5', s.indexOf('HX1:')) + 6);
  assert.equal(hexch(src('lines.asm')), hexch(src('ascii.asm')));
  assert.equal(hexch(src('keyecho.asm')), hexch(src('ascii.asm')));
  // wrongbaud.asm is hello.asm with BITN 25 (and its own header)
  const tail = (t, n) => t.split('\n').slice(n).join('\n');
  assert.equal(tail(src('wrongbaud.asm'), 4), tail(helloWith(25), 3));
});

test('the bit and the baud rate: 93 instruction times, 831.4 us, 1,202.8 baud, 0.2 % fast', () => {
  const bit = 12 + 3 * 27;
  assert.equal(bit, 93);
  assert.equal((bit * 2 * MC_US).toFixed(1), '831.4');
  assert.equal((IT_PER_S / bit).toFixed(1), '1202.8');
  assert.equal(((IT_PER_S / bit / 1200 - 1) * 100).toFixed(1), '0.2');
  // 1200 baud is 93.2 instruction times a bit; 9600 is 11.65, 4800 23.3, 2400 46.6
  assert.equal((IT_PER_S / 1200).toFixed(1), '93.2');
  assert.equal((IT_PER_S / 2400).toFixed(1), '46.6');
  assert.equal((IT_PER_S / 4800).toFixed(1), '23.3');
  assert.equal((IT_PER_S / 9600).toFixed(2), '11.65');
  // 10 bits of a character take 8.3 ms at 1200 baud: 120 characters a second at most
  assert.equal((10 / 1200 * 1000).toFixed(1), '8.3');
});

test('onechar.asm: A, with every bit 93 instruction times', () => {
  const e = elf(src('onechar.asm'));
  assert.equal(e.screenText(0, 0, 21), BANNER);
  done(e);
  assert.equal(e.term, 'A');
  assert.equal(e.screenText(0, 0, 2), 'A ');
  assert.equal(e.screenLines().join(''), 'A');       // the banner is gone
  // start, bit 0 (1), bits 1-5 (0), bit 6 (1), bit 7 (0), then the stop bit
  assert.deepEqual(gaps(e), [93, 93, 465, 93, 93]);
  assert.equal(e.qLog.length, 6);
  assert.equal(e.q, 0);
  assert.equal(6 + 3 * 29, 93);
  assert.equal(e.itIdle, 954);
});

test('hello.asm: the line, 960 instruction times a character through PRINT', () => {
  const e = done(elf(src('hello.asm')));
  assert.equal(e.term, HELLO);
  assert.deepEqual(e.screenLines().slice(0, 2), ['HELLO FROM THE ELF II', '']);
  // inside a character every Q off comes a whole number of bits after the edge before
  e.qLog.forEach((x, i) => { if (i && x.q === 0) assert.equal((x.mc - e.qLog[i - 1].mc) % 186, 0); });
  const s = starts(e, 186);
  assert.equal(s.length, 23);
  for (let i = 1; i < s.length; i++) assert.equal((s[i] - s[i - 1]) / 2, 960);
  const h = gaps(e);
  assert.equal(h[5], 123);                          // H's stop bit, until E's start
  // H = 0x48: start + three 0s, a 1, two 0s, a 1, a 0
  assert.deepEqual(h.slice(0, 6), [372, 93, 186, 93, 93, 123]);
  // the whole program: 0.2 s
  assert.equal(e.itIdle, 22135);
  assert.equal((e.itIdle / IT_PER_S).toFixed(3), '0.198');
});

test('PUTC costs 957 instruction times with its call; PRINT adds 3 a character', () => {
  const p = lib('scrt') + `
MAIN:   LDI 0x41
P0:     SEP R4
        .db HIGH(PUTC), LOW(PUTC)
P1:     LDI HIGH(S80)
        PHI R8
        LDI LOW(S80)
        PLO R8
P2:     SEP R4
        .db HIGH(PUTS), LOW(PUTS)
P3:     IDL
S80:    .db "${'0123456789'.repeat(8)}", 13, 10, 0
` + lib('putc') + lib('print');
  const e = elf(p);
  assert.equal(e.cyclesBetween('P0', 'P1') / 2, 957);
  assert.equal(957 - 18 - 15, 924);
  assert.equal(elf(p).cyclesBetween('MAIN', 'P1') / 2, 958);   // with the LDI in front
  assert.equal((957 * 2 * MC_US / 1000).toFixed(2), '8.56');
  assert.equal(e.cyclesBetween('P2', 'P3') / 2, 78755);
  assert.equal(18 + 82 * 960 + 2 + 15, 78755);
  assert.equal(82 * 960, 78720);
  assert.equal((78755 / IT_PER_S).toFixed(2), '0.70');
  // a little under 117 characters a second by PUTC, 116 by PRINT
  assert.equal(Math.floor(IT_PER_S / 957), 116);
  assert.equal((IT_PER_S / 957).toFixed(1), '116.9');
  assert.equal((IT_PER_S / 960).toFixed(1), '116.5');
  e.run({ ms: 20 });
  assert.equal(e.term, 'A' + '0123456789'.repeat(8) + '\r\n');
  assert.equal(e.screenText(0, 0, 80), 'A' + '0123456789'.repeat(7) + '012345678');
  assert.equal(e.screenText(1, 0, 2), '9 ');       // the 81st character wrapped
});

test('the Q terminal: CR, LF, BS, TAB, wrap, other control codes', () => {
  const e = done(elf(lib('scrt') + `
MAIN:   SEP R4
        .db HIGH(PRINT), LOW(PRINT)
        .db "AB", 8, "C", 13, "D", 10, "E", 9, "F", 10, 7, 0
        IDL
` + lib('putc') + lib('print')));
  assert.deepEqual(e.screenLines().slice(0, 4), ['DC', 'E       F', '\x07', '']);
});

test('the tolerance at 1200: BITN 26 to 28 work, 25 and 29 do not, 30 gives nothing', () => {
  const got = {};
  for (let n = 24; n <= 30; n++) {
    const e = done(elf(helloWith(n)));
    got[n] = e;
  }
  for (const n of [26, 27, 28]) assert.equal(got[n].term, HELLO, `BITN ${n}`);
  for (const n of [24, 25, 29, 30]) assert.notEqual(got[n].term, HELLO, `BITN ${n}`);
  // 26: 90 instruction times (3.6 % fast at 1200's 93.2); 28: 96 (2.9 % slow)
  assert.equal(((IT_PER_S / 90 / 1200 - 1) * 100).toFixed(1), '3.6');
  assert.equal(((IT_PER_S / 96 / 1200 - 1) * 100).toFixed(1), '-2.9');
  assert.equal(((IT_PER_S / 87 / 1200 - 1) * 100).toFixed(1), '7.1');
  assert.equal(((IT_PER_S / 99 / 1200 - 1) * 100).toFixed(1), '-5.8');
  assert.equal(((IT_PER_S / 102 / 1200 - 1) * 100).toFixed(1), '-8.6');
  assert.equal(((IT_PER_S / 84 / 1200 - 1) * 100).toFixed(1), '11.0');
  assert.equal(got[24].term, '\x15');
  // half a bit in the nine and a half to the stop bit's sample
  assert.equal((0.5 / 9.5 * 100).toFixed(1), '5.3');
  // 30: every character a framing error; nothing printed, the banner stays
  assert.equal(got[30].term, '');
  assert.equal(got[30].m.qterm.serial.errors, 23);
  assert.equal(got[30].screenText(0, 0, 21), BANNER);
  assert.equal(got[29].term, '');
  assert.equal(got[29].screenText(0, 0, 21), BANNER);
  // as lengths of a bit against 93.2: 90 is 3.5 % short and 96 3.0 % long (both work), 87 6.7 % short, 99 6.2 % long, 102 9.4 % long
  const len = it => Math.abs(it / (IT_PER_S / 1200) - 1) * 100;
  assert.deepEqual([90, 96, 87, 99, 102].map(x => len(x).toFixed(1)), ['3.5', '3.0', '6.7', '6.2', '9.4']);
});

test('wrongbaud.asm: each character arrives as (c AND 0x3F) OR 0x80', () => {
  const e = done(elf(src('wrongbaud.asm')));
  const want = [...HELLO].map(c => (c.charCodeAt(0) & 0x3F) | 0x80);
  assert.deepEqual(e.termBytes, want);
  assert.deepEqual(want.slice(0, 5), [0x88, 0x85, 0x8C, 0x8C, 0x8F]);
  assert.equal(e.m.qterm.serial.errors, 0);
  assert.equal(e.m.qterm.serial.baud, 1200);
  // one line of 23 CP437 characters, CR and LF among them, so no new line
  for (let i = 0; i < 23; i++) assert.equal(e.vram[i * 2], want[i]);
  assert.equal(e.screenText(1, 0, 1), ' ');
  // bit 6 is sampled 7.5 bits after the start edge at 1200: 8.02 bits of 87
  assert.ok(6.5 * (IT_PER_S / 1200) / 87 < 7);
  assert.equal((7.5 * (IT_PER_S / 1200) / 87).toFixed(2), '8.04');
  // and at BITN 30 the stop bit's sample, 9.5 bits, falls in bit 7
  assert.equal((9.5 * (IT_PER_S / 1200) / 102).toFixed(2), '8.68');
});

test('faster with PUTC: BITN 4 gives 4800 (24 a bit), BITN 1 nothing usable, BITN 0 is 256', () => {
  const e4 = done(elf(helloWith(4)));
  assert.equal(e4.term, HELLO);
  assert.equal(e4.m.qterm.serial.baud, 4800);
  assert.equal(((IT_PER_S / 24 / 4800 - 1) * 100).toFixed(1), '-2.9');
  for (const n of [1, 2, 3, 5]) assert.notEqual(done(elf(helloWith(n))).term, HELLO, `BITN ${n}`);
  assert.equal(((IT_PER_S / 21 / 4800 - 1) * 100).toFixed(1), '11.0');
  assert.equal(((IT_PER_S / 27 / 4800 - 1) * 100).toFixed(1), '-13.7');
  assert.equal(3 / 24, 1 / 8);
  assert.equal(Math.round(IT_PER_S / 15), 7457);
  const e0 = elf(helloWith(0));
  e0.run({ ms: 30 });
  assert.equal(gaps(e0)[0], 4 * (12 + 3 * 256));     // H: start and three 0s
  assert.equal(12 + 3 * 256, 780);
});

test("PUTC's pads: without the start bit's five, 1200 and 4800 still work; 9600 without its 6.5 does not", () => {
  const noPads = s => s.replace(`        SEQ                     ; start bit
        GLO RF                  ; 5 pads: the start bit is 93 too
        GLO RF
        GLO RF
        GLO RF
        GLO RF
`, `        SEQ                     ; start bit
`);
  assert.notEqual(noPads(src('hello.asm')), src('hello.asm'));
  const a = done(elf(noPads(helloWith(27))));
  assert.equal(a.term, HELLO);
  assert.equal(gaps(a)[0], 4 * 93 - 5);
  const b = done(elf(noPads(helloWith(4))));
  assert.equal(b.term, HELLO);
  const s6 = src('ex6-putc9600.asm');
  const t6 = s6.replace(/(        SEQ                     ; start bit\n)        NOP.*\n(        GLO RF\n){5}/, '$1');
  assert.notEqual(t6, s6);
  const c = done(elf(t6));
  assert.notEqual(c.term, HELLO);
  assert.ok(c.term.length > 0);                    // garbage, not nothing
  assert.equal(gaps(c)[0], 4 * 11.5 - 6.5);
  assert.equal(((5 / 24) * 100).toFixed(0), '21');
  assert.equal(((5 / 93) * 100).toFixed(1), '5.4');
});

test('ascii.asm: the table, 0x20 to 0x7E, 16 a line', () => {
  const e = done(elf(src('ascii.asm')), 2000);
  const rows = ['    0123456789ABCDEF'];
  for (let r = 2; r < 8; r++) {
    let s = `${r}0  `;
    for (let c = 0; c < 16; c++) if (r * 16 + c < 0x7F) s += String.fromCharCode(r * 16 + c);
    rows.push(s);
  }
  assert.deepEqual(e.screenLines().slice(0, 8), [...rows, '']);
  assert.equal(e.term.length, 20 + 6 * 4 + 95 + 7 * 2);
  assert.equal((e.itIdle / IT_PER_S).toFixed(2), '1.33');
});

test('lines.asm: a line every 112,024 instruction times, the count on the display, then scrolling', () => {
  const e = elf(src('lines.asm'));
  e.run({ s: 3.5 });
  assert.deepEqual(e.screenLines().slice(0, 5),
    ['ELF II ON Q, LINE 00', 'ELF II ON Q, LINE 01', 'ELF II ON Q, LINE 02', 'ELF II ON Q, LINE 03', '']);
  assert.deepEqual(e.hexLog.map(h => h.v), [0, 1, 2, 3]);
  const d = e.hexLog.slice(1).map((h, i) => (h.mc - e.hexLog[i].mc) / 2);
  assert.deepEqual(d, [112024, 112024, 112024]);
  // with LDI 80 a pass measures 110,904
  const e80 = elf(src('lines.asm').replace('        LDI 81                  ; the rest', '        LDI 80                  ; the rest'));
  e80.run({ s: 2.5 });
  assert.deepEqual(e80.hexLog.slice(1).map((h, i) => (h.mc - e80.hexLog[i].mc) / 2), [110904, 110904]);
  // the print and the loop: 21,269 of it; the DELAY call 33 + 1 + 81 x 1,120 + 1
  assert.equal(112024 - (33 + 1 + 81 * 1120 + 1), 21269);
  assert.equal(21269 + 33 + 1 + 80 * 1120 + 1, 110904);
  assert.equal(((111861 - 21269 - 35) / 1120).toFixed(2), '80.85');
  assert.equal((112024 / IT_PER_S).toFixed(4), '1.0015');
  assert.equal(((112024 / IT_PER_S - 1) * 100).toFixed(2), '0.15');
  assert.equal(((112024 / IT_PER_S - 1) * 3600).toFixed(1), '5.3');
  // of a PUTC call's 957, the delay loops (with their LDI and PLO) are 830
  assert.equal(8 * (2 + 3 * 27) + 2 * (2 + 3 * 27), 830);
  // 22 characters a line: 18 of the string, two digits, CR LF
  assert.equal('ELF II ON Q, LINE '.length, 18);
  // after 0x20 lines the top row holds line 0x03 and the cursor's row is blank
  e.until(x => x.hexLog.length === 0x20, { frames: 2400 });
  e.run({ ms: 100 });
  const l = e.screenLines();
  assert.equal(l[0], 'ELF II ON Q, LINE 03');
  assert.equal(l[28], 'ELF II ON Q, LINE 1F');
  assert.equal(l[29], '');
  assert.equal(e.hex, 0x1F);
});

test('keyecho.asm: keys print as hex digits, a third 7 prints nothing, IN a new line', () => {
  const e = elf(src('keyecho.asm'));
  e.run({ frames: 3 });
  e.keys('46777');
  assert.equal(e.term, '4677');
  e.pressIN();
  e.keys('1A');
  e.holdIN(true); e.run({ frames: 30 }); e.holdIN(false); e.run({ frames: 3 });
  e.keys('F');
  assert.equal(e.term, '4677\r\n1A\r\nF');
  assert.deepEqual(e.screenLines().slice(0, 4), ['4677', '1A', 'F', '']);
  assert.equal(e.outside, 0);
});

test('keyecho.asm: without the wait for IN to be let go, a CR LF every pass, about 2,000 apart', () => {
  const s = src('keyecho.asm').replace('MA3:    B4 MA3                  ; wait for IN to be let go\n', '');
  assert.notEqual(s, src('keyecho.asm'));
  const e = elf(s);
  e.run({ frames: 3 });
  e.holdIN(true); e.run({ frames: 60 }); e.holdIN(false);
  // the start bits of the CRs, two characters a pass
  const st = starts(e, 186);
  const passes = st.filter((_, i) => i % 2 === 0);
  const d = new Set(passes.slice(1).map((m, i) => (m - passes[i]) / 2));
  assert.equal(d.size, 1);
  const per = [...d][0];
  assert.ok(Math.abs(per - 2000) < 50, per);
});

test('keyecho.asm: two keys within one PUTC: only the second is printed', () => {
  const e = elf(src('keyecho.asm'));
  e.run({ frames: 3 });
  e.key(4); e.run({ ms: 2 }); e.key(6); e.run({ ms: 2 }); e.key(9); e.run({ frames: 6 });
  assert.equal(e.term, '49');
});

test('exercise 1: the bits of K, 0x4B, on Q', () => {
  const e = done(elf(lib('scrt') + `
MAIN:   LDI 0x4B
        SEP R4
        .db HIGH(PUTC), LOW(PUTC)
        IDL
` + lib('putc')));
  assert.equal(e.term, 'K');
  // start (on), 1 1 (off), 0 (on), 1 (off), 0 0 (on), 1 (off), 0 (on), stop (off)
  assert.deepEqual(gaps(e), [93, 186, 93, 93, 186, 93, 93]);
  assert.deepEqual(e.qLog.map(x => x.q), [1, 0, 1, 0, 1, 0, 1, 0]);
});

test('exercise 4: the alphabet backwards', () => {
  const e = done(elf(src('ex4-backwards.asm')));
  assert.equal(e.term, 'ZYXWVUTSRQPONMLKJIHGFEDCBA\r\n');
});

test('exercise 5: PUTC at 2400 baud, 46.5 instruction times a bit', () => {
  const e = done(elf(src('ex5-putc2400.asm')));
  assert.equal(e.term, HELLO);
  assert.equal(e.m.qterm.serial.baud, 2400);
  assert.equal(e.itIdle, 11405.5);
  assert.equal(e.m.qterm.serial.errors, 0);
  for (const g of gaps(e)) assert.ok(g >= 46.5);
  e.qLog.forEach((x, i) => { if (i && x.q === 0) assert.equal((x.mc - e.qLog[i - 1].mc) % 93, 0); });
  assert.equal(12 + 3 * 11 + 1.5, 46.5);
  assert.equal((46.5 * 2 * MC_US).toFixed(1), '415.7');
  assert.equal((IT_PER_S / 46.5).toFixed(1), '2405.6');
  assert.equal(((IT_PER_S / 46.5 / 2400 - 1) * 100).toFixed(1), '0.2');
  // with BITN 11 alone, 45: 3.6 % fast; with 12, 48: 2.9 % slow
  assert.equal(((IT_PER_S / 45 / 2400 - 1) * 100).toFixed(1), '3.6');
  assert.equal(((IT_PER_S / 48 / 2400 - 1) * 100).toFixed(1), '-2.9');
});

test('exercise 6: PUTC at 9600 baud with no delay loop, 11.5 a bit', () => {
  const e = done(elf(src('ex6-putc9600.asm')));
  assert.equal(e.term, HELLO);
  assert.equal(e.m.qterm.serial.baud, 9600);
  assert.equal(e.m.qterm.serial.errors, 0);
  e.qLog.forEach((x, i) => { if (i && x.q === 0) assert.equal((x.mc - e.qLog[i - 1].mc) % 23, 0); });
  assert.deepEqual(gaps(e).slice(0, 5), [46, 11.5, 23, 11.5, 11.5]);
  assert.equal((11.5 * 2 * MC_US).toFixed(1), '102.8');
  assert.equal(Math.round(IT_PER_S / 11.5), 9727);
  assert.equal(((IT_PER_S / 11.5 / 9600 - 1) * 100).toFixed(1), '1.3');
  assert.equal(((IT_PER_S / 12 / 9600 - 1) * 100).toFixed(1), '-2.9');
  // start bits 143.5 instruction times apart through PRINT; the whole program 3,355.5 against 22,135
  const s = starts(e, 23);
  const per = new Set(s.slice(1).map((m, i) => (m - s[i]) / 2));
  assert.deepEqual([...per], [143.5]);
  const h = done(elf(src('hello.asm')));
  assert.equal(h.itIdle, 22135);
  assert.equal(e.itIdle, 3355.5);
  // a character through PRINT at 9600: 143.5, the start and data bits 103.5, the stop bit 40
  assert.equal(143.5 - 9 * 11.5, 40);
  assert.equal(gaps(e)[5], 40);
  assert.equal((22135 / 3355.5).toFixed(1), '6.6');
});

test('the page: every listing matches its example', { skip: !existsSync(join(BOOK, 'out', SLUG + '.html')) }, () => {
  assert.ok(checkListings(SLUG) >= 9);
});
