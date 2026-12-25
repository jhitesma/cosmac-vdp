// Chapter 12, Talking to the card: every program, and every claim and
// number the page makes about them.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { existsSync } from 'node:fs';
import { join } from 'node:path';
import { FONT16 } from '../../model/fonts.js';
import { elf, example, examples, lib, build, checkListings, assertLib, BOOK, FRAME_IT } from './harness.mjs';

const S = 'ch12-card';
const src = n => example(S, n);
const LIBS = {
  'id.asm': ['scrt'],
  'hello.asm': ['card', 'scrt', 'vram'],
  'colors.asm': ['card', 'scrt', 'vram'],
  'step.asm': ['card', 'scrt', 'wregs'],
  'slowclear.asm': ['card', 'scrt', 'vram'],
  'clear.asm': ['card', 'scrt', 'vram'],
  'typer.asm': ['card', 'scrt', 'vram', 'keyed'],
  'regs.asm': ['card', 'scrt', 'vram', 'wregs'],
  'ex4-box.asm': ['card', 'scrt', 'vram'],
  'ex5-chars.asm': ['card', 'scrt', 'vram'],
  'ex6-scroll.asm': ['card', 'scrt', 'vram', 'wregs'],
};
const attr = (e, row, col) => e.vram[row * 160 + col * 2 + 1];
const blankExcept = (e, rows) => {   // every other cell of rows 1-29 is still a power-on space
  for (let r = 1; r < 30; r++) if (!rows.includes(r)) assert.equal(e.screenText(r).trim(), '', `row ${r}`);
};

test('every example assembles, fits in 32K, copies the shared routines exactly, leaves Q off', () => {
  assert.deepEqual(examples(S), Object.keys(LIBS).sort());
  for (const [n, libs] of Object.entries(LIBS)) {
    const s = src(n);
    build(s);
    for (const l of libs) assertLib(s, l);
    const e = elf(s);
    e.run({ frames: 40 });
    assert.equal(e.outside, 0, n);
    assert.equal(e.term, '', n);
    assert.equal(e.q, 0, n);
  }
});

// The same WRITE, HEXCH, CELL and AIM wherever they appear
test('the chapter\'s own routines are copied unchanged between programs', () => {
  const block = (s, from, to) => { const a = s.indexOf(from); return s.slice(a, s.indexOf(to, a)); };
  const write = block(src('hello.asm'), '; WRITE:', 'WT9:');
  for (const n of ['colors.asm', 'regs.asm']) assert.ok(src(n).includes(write), n);
  const hexch = block(src('colors.asm'), '; HEXCH:', 'HC1:');
  for (const n of ['typer.asm', 'ex6-scroll.asm']) assert.ok(src(n).includes(hexch), n);
  const cell = block(src('typer.asm'), '; CELL:', '\n\n');
  assert.ok(src('ex6-scroll.asm').includes(cell));
  const aim = block(src('ex4-box.asm'), '; AIM:', '\n\n');
  assert.ok(src('ex5-chars.asm').includes(aim));
});

test('id.asm: CVDP, version 2, 256 KB, blitter and DVI, port 2; the selection ends at CTRL', () => {
  const e = elf(src('id.asm'));
  assert.ok(e.untilIdle());
  assert.deepEqual(e.peek('IDBUF', 8), [0x43, 0x56, 0x44, 0x50, 0x02, 0x04, 0x03, 0x02]);
  assert.equal(String.fromCharCode(...e.peek('IDBUF', 4)), 'CVDP');
  assert.equal(e.hex, 0x02);
  assert.equal(e.vdp.sel, 0x08);
  assert.equal(e.r(2), 0x7FFF);
  // INP 3 is STATUS whatever is selected, and leaves the selection alone
  const st = elf(src('id.asm').replace('ID1:    INP 2', 'ID1:    INP 3'));
  st.untilIdle();
  assert.equal(st.vdp.sel, 0x00);
  for (const b of st.peek('IDBUF', 8)) assert.equal(b & 0x07, 0);
});

test('hello.asm: HELLO, VIDEO at row 2, column 4, attribute 0x4B; nothing else changes', () => {
  const e = elf(src('hello.asm'));
  assert.ok(e.untilIdle());
  assert.equal(e.screenText(2, 4, 12), 'HELLO, VIDEO');
  for (let c = 4; c < 16; c++) assert.equal(attr(e, 2, c), 0x4B);
  assert.equal(attr(e, 2, 3), 0x47);
  assert.equal(attr(e, 2, 16), 0x47);
  assert.equal(e.screenText(0, 0, 21), 'COSMAC VDP v0.2  256K');
  blankExcept(e, [2]);
  assert.equal(2 * 160 + 4 * 2, 0x148);
  // yellow 11 is ffff00, blue 4 is 0000ee: look at the picture
  const seen = new Set();
  for (let y = 32; y < 48; y++) for (let x = 32; x < 40; x++) seen.add(e.pixel(x, y).join(','));
  assert.deepEqual([...seen].sort(), ['0,0,238', '255,255,0']);
});

test('colors.asm: 256 cells, each showing its own attribute; the time it takes', () => {
  const e = elf(src('colors.asm'));
  const it = e.cyclesBetween('MAIN', 'DONE', { frames: 100 }) / 2;
  assert.equal(it, 64_414);
  assert.equal(it, 16 * 16 * 245 + 16 * (55 + 8) + 10 + 33 + 1 + 54 + 58 * 10 + 2 + 6);
  assert.equal((it / FRAME_IT).toFixed(1), '34.5');
  assert.equal(e.screenText(3, 8, 58), 'EACH CELL SHOWS ITS ATTRIBUTE: BACKGROUND, THEN FOREGROUND');
  for (let a = 0; a < 256; a++) {
    const row = 6 + (a >> 4), col = 8 + 4 * (a & 15);
    assert.equal(e.screenText(row, col, 4), ' ' + a.toString(16).toUpperCase().padStart(2, '0') + ' ');
    for (let i = 0; i < 4; i++) assert.equal(attr(e, row, col + i), a);
  }
  // per cell: four PAIR calls of 40, two HEXCH calls of 36, 13 more
  assert.equal(4 * (33 + 7) + 2 * (33 + 3) + 13, 245);
});

test('step.asm: one WREGS table sets ADDR0 and STEP0 and runs on into VDATA0', () => {
  const e = elf(src('step.asm'));
  assert.ok(e.untilIdle());
  const across = 'ACROSS, STEP0 = 2', down = 'DOWN, STEP0 = 160';
  assert.equal(e.screenText(4, 10, 17), across);
  const cols = [0x49, 0x4A, 0x4B, 0x4C, 0x4D, 0x4E, 0x4F, 0x4F, 0x4F, 0x4F, 0x4E, 0x4D, 0x4C, 0x4B, 0x4A, 0x49, 0x49];
  for (let i = 0; i < 17; i++) assert.equal(attr(e, 4, 10 + i), cols[i]);
  for (let i = 0; i < 17; i++) {
    assert.equal(e.screenText(6 + i, 10, 1), down[i]);
    assert.equal(attr(e, 6 + i, 10), 0x47);        // the attributes were never written
  }
  assert.equal(e.vdp.sel, 0x15);                    // still on VDATA0
  assert.equal(e.reg(0x13), 2);
  assert.equal(e.reg(0x14), 0);
  assert.equal(e.reg(0x10) | e.reg(0x11) << 8, 4 * 160 + 10 * 2 + 1 + 17 * 2);
});

test('slowclear.asm and clear.asm: the screen cleared, and what each costs', () => {
  const slow = elf(src('slowclear.asm'));
  const a = slow.cyclesBetween('CLEAR', 'DONE', { frames: 100 }) / 2;
  const fast = elf(src('clear.asm'));
  const fill = fast.cyclesBetween('MAIN', 'CLEAR') / 2;
  const b = fast.cyclesBetween('CLEAR', 'DONE', { frames: 100 }) / 2;
  for (const e of [slow, fast]) {
    for (let i = 0; i < 4800; i++) assert.equal(e.vram[i], i & 1 ? 0x07 : 0x20);
    assert.equal(e.vram[4800], 0);
  }
  // SETADDR's call 54; the count 4; 2,400 passes of 11; 10 more tests of RB.1
  assert.equal(33 + 21, 54);
  assert.equal(a, 54 + 4 + 2400 * 11 + 10 * 2);
  assert.equal(a, 26_478);
  assert.equal((a / FRAME_IT).toFixed(1), '14.2');
  // SETADDR 54, the row count 2, and per row: 8 loads, 33 the call, 1 + 20 x 13 + 1 in STREAM, 3 the loop
  assert.equal(b, 54 + 2 + 30 * (8 + 33 + 1 + 20 * 13 + 1 + 3));
  assert.equal(b, 9_236);
  assert.equal((b / FRAME_IT).toFixed(2), '4.95');
  assert.equal(fill, 729);
  assert.equal((a / b).toFixed(2), '2.87');
  // the floor: 4,800 OUTs and nothing else
  assert.equal((4800 / FRAME_IT).toFixed(2), '2.57');
});

test('STREAM: 13 instruction times per eight bytes under 256 groups, 11 above; 48 with one OUT a pass', () => {
  const prog = (n) => elf(lib('card') + '\n' + lib('scrt') + `
MAIN:   LDI 0
        PHI RC
        PLO RC
        SEP R4
        .db HIGH(SETADDR), LOW(SETADDR)
        LDI 0
        PHI RA
        PLO RA
        LDI HIGH(${n})
        PHI RB
        LDI LOW(${n})
        PLO RB
GO:     SEP R4
        .db HIGH(STREAM), LOW(STREAM)
BACK:   IDL
` + lib('vram'));
  const t = n => prog(n).cyclesBetween('GO', 'BACK', { frames: 100 }) / 2 - 33 - 2;
  assert.equal(t(20), 20 * 13);
  assert.equal(t(300), 44 * 11 + 256 * 13);
  // the loop rolled up: OUT, DEC RB, GHI RB, BNZ, GLO RB, BNZ per byte
  assert.equal(8 * 6, 48);
});

test('typer.asm: keys at the cursor, IN a new line, 29 wraps to 1, the keypad\'s blind spots', () => {
  const e = elf(src('typer.asm'));
  e.run({ frames: 3 });
  assert.equal(e.screenText(1, 0, 1), '_');
  e.keys('1802');
  assert.equal(e.screenText(1, 0, 5), '1802_');
  for (let c = 0; c < 4; c++) assert.equal(attr(e, 1, c), 0x4F);
  e.pressIN();
  assert.equal(e.screenText(1, 0, 5), '1802 ');
  assert.equal(e.screenText(2, 0, 1), '_');
  e.keys('777');                                    // the third 7 does not change the byte
  assert.equal(e.screenText(2, 0, 3), '77_');
  // a 0 pressed first is invisible too: the byte was already 0x00
  const z = elf(src('typer.asm'));
  z.run({ frames: 3 });
  z.keys('01');
  assert.equal(z.screenText(1, 0, 2), '1_');
  // a full line runs on to the next
  e.pressIN();
  e.keys('12'.repeat(40));
  assert.equal(e.screenText(3, 0, 80), '12'.repeat(40));
  assert.equal(e.screenText(4, 0, 1), '_');
  // from row 4, 25 more lines reach row 29; the next is row 1, cleared
  for (let i = 0; i < 25; i++) e.pressIN();
  assert.equal(e.screenText(29, 0, 1), '_');
  assert.equal(e.screenText(1, 0, 4), '1802');
  e.pressIN();
  assert.equal(e.screenText(1, 0, 80), '_' + ' '.repeat(79));
  for (let c = 1; c < 80; c++) assert.equal(attr(e, 1, c), 0x47);
  assert.equal(e.screenText(2, 0, 2), '77');
  assert.equal(e.screenText(0, 0, 21), 'COSMAC VDP v0.2  256K');
  assert.equal(e.r(2), 0x7FFF);
});

test('typer.asm: .page keeps STREAM in one page', () => {
  const t = src('typer.asm');                       // PUTAT keeps its character in R8.0, not RE or RF
  assert.ok(!/R[EF]/.test(t.slice(t.indexOf('\nPUTAT:'), t.indexOf('; NEWLN'))));
  assert.throws(() => build(src('typer.asm').replace(/^        \.page.*\n/m, '')),
    { message: 'line 273: short branch BNZ ST1 from 0100 to 00F3 crosses page' });
  assert.throws(() => build(src('ex4-box.asm').replace(/^        \.page.*\n/m, '')), /crosses page/);
});

test('regs.asm: LOOK and PLAIN; WREGS costs 125, the same writes inline 72', () => {
  const e = elf(src('regs.asm'));
  assert.ok(e.untilPC('RG3'));
  // the shadowed registers wait for the vertical blank
  assert.equal(e.reg(0x28), 40);
  assert.equal(e.active(0x28), 0);
  e.run({ frames: 2 });
  const w16 = (f, a) => f(a) | f(a + 1) << 8, act = a => e.active(a);
  assert.deepEqual([0x28, 0x2A, 0x2C, 0x2E].map(a => w16(act, a)), [40, 48, 560, 384]);
  assert.equal(act(0x0E), 0x58);
  assert.equal(w16(act, 0x47), 160);
  assert.equal(act(0x4D), 8);
  assert.deepEqual(e.pixel(0, 0), [0x87, 0, 0]);            // backdrop 0x58
  assert.deepEqual(e.pixel(600, 400), [0x87, 0, 0]);
  assert.deepEqual(e.pixel(300, 300), [0x5C, 0x5C, 0xFF]);  // background 4 + 8 = 12
  assert.equal(e.screenText(2, 2, 52), 'IN SWITCHES BETWEEN THE TABLE LOOK AND A PLAIN RESET');
  // the map row 2 appears at y = 48 + 32: its text in color 7 + 8 = 15
  const seen = new Set();
  for (let y = 80; y < 96; y++) for (let x = 56; x < 64; x++) seen.add(e.pixel(x, y).join(','));
  assert.deepEqual([...seen].sort(), ['255,255,255', '92,92,255']);
  const vram = e.vram.slice(0, 4800);
  e.pressIN();                                      // PLAIN: the defaults
  e.run({ frames: 2 });
  assert.deepEqual([0x28, 0x2A, 0x2C, 0x2E].map(a => w16(act, a)), [0, 0, 640, 480]);
  assert.equal(act(0x0E), 4);
  assert.equal(w16(act, 0x47), 0);
  assert.equal(act(0x4D), 0);
  assert.deepEqual(e.pixel(0, 0), [0, 0, 0xEE]);
  assert.deepEqual(e.vram.slice(0, 4800), vram);    // a reset leaves VRAM alone
  e.pressIN();                                      // and LOOK again
  e.run({ frames: 2 });
  assert.equal(act(0x0E), 0x58);
  // the cost of the table
  const m = elf(src('regs.asm'));
  const t = m.cyclesBetween('RG2', 'RG3') / 2;
  assert.equal(t, 125);
  assert.equal(t, 33 + 1 + 5 * 7 + 13 * 4 + 3 + 1);
  // the same writes inline: per group LDI, STR, OUT 3, DEC; per byte LDI, STR, OUT 2, DEC
  const table = [[0x08, [0x80]], [0x0E, [0x58]], [0x28, [40, 0, 48, 0, 0x30, 2, 0x80, 1]], [0x47, [160, 0]], [0x4D, [8]]];
  let code = '';
  for (const [r, bytes] of table) {
    code += `        LDI ${r}\n        STR R2\n        OUT 3\n        DEC R2\n`;
    for (const b of bytes) code += `        LDI ${b}\n        STR R2\n        OUT 2\n        DEC R2\n`;
  }
  const inl = elf(lib('scrt') + '\nMAIN:\nGO:\n' + code + 'BACK:   IDL\n');
  const ti = inl.cyclesBetween('GO', 'BACK') / 2;
  assert.equal(ti, 72);
  inl.untilIdle();
  for (const a of [0x0E, 0x28, 0x29, 0x2A, 0x2C, 0x2D, 0x2E, 0x2F, 0x47, 0x4D]) assert.equal(inl.reg(a), m.reg(a));
  // bytes: the inline code 90; the table 24, WREGS 18, loading RA and the call 9
  assert.equal(inl.syms.BACK - inl.syms.GO, 90);
  assert.equal(m.sym('PLAIN') - m.sym('LOOK'), 24);
  assert.equal(m.sym('WR9') + 2 - m.sym('WREGS'), 18);
  assert.equal(m.sym('RG3') - m.sym('RG1'), 9);
});

test('regs.asm without its STRIDE group: natural stride 140, the text slants', () => {
  const cut = src('regs.asm').replace(/^        \.db L1 \+ STRIDE, 2\n        \.db 160, 0.*\n/m, '');
  assert.notEqual(cut, src('regs.asm'));
  const e = elf(cut);
  e.run({ frames: 3 });
  assert.equal(e.active(0x47), 0);
  assert.equal(2 * Math.ceil(560 / 8), 140);
  assert.equal(2 * 160 + 2 * 2, 2 * 140 + 2 * 22);            // map byte 324: picture row 2, column 22
  const white = (x0, y0) => { for (let y = y0; y < y0 + 16; y++) for (let x = x0; x < x0 + 8; x++) if (e.pixel(x, y)[0] === 255) return true; return false; };
  assert.ok(white(40 + 22 * 8, 48 + 2 * 16));               // the I of IN
  assert.ok(!white(40 + 2 * 8, 48 + 2 * 16));               // where it was
});

test('after CTRL.RESET the selection is register 0x00 again', () => {
  const e = elf(lib('scrt') + `
MAIN:   LDI 0x08
        STR R2
        OUT 3
        DEC R2
        LDI 0x80
        STR R2
        OUT 2
        DEC R2
        INP 2
        IDL
`);
  e.untilIdle();
  assert.equal(e.d, 0x43);                         // 'C', register 0x00
  assert.equal(e.vdp.sel, 0x01);
});

test('exercise 1: the selection after a run of OUTs and INPs', () => {
  const e = elf(lib('card') + '\n' + lib('scrt') + `
MAIN:   LDI 0
        PHI RC
        LDI 0x10
        PLO RC
        LDI 0
        SEP R4
        .db HIGH(SETADDR), LOW(SETADDR)
        LDI HIGH(BYTES)
        PHI RA
        LDI LOW(BYTES)
        PLO RA
        SEX RA
        OUT 3
        OUT 2
        OUT 2
        OUT 2
        OUT 2
        SEX R2
        LDI HIGH(SEL)
        PHI R7
        LDI LOW(SEL)
        PLO R7
        LDI 0x05
        STR R2
        OUT 3
        DEC R2
        SEX R7
        INP 2
        INC R7
        INP 2
        INC R7
        INP 2
        INC R7
        SEX R2
        IDL
BYTES:  .db 0x13, 0x01, 0x00, 0x41, 0x42
SEL:    .db 0, 0, 0
` + lib('vram'));
  e.untilIdle();
  assert.equal(e.reg(0x13), 1);
  assert.equal(e.reg(0x14), 0);
  assert.equal(e.vram[0x10], 0x41);
  assert.equal(e.vram[0x11], 0x42);
  assert.deepEqual(e.peek('SEL', 3), [0x04, 0x03, 0x02]);
  assert.equal(e.vdp.sel, 0x08);
});

test('exercise 2: a VDATA0 read right after ADDR0 is set returns the byte there', () => {
  const e = elf(lib('card') + '\n' + lib('scrt') + `
MAIN:   LDI 0
        PHI RC
        PLO RC
        SEP R4
        .db HIGH(SETADDR), LOW(SETADDR)
        LDI HIGH(GOT)
        PHI RA
        LDI LOW(GOT)
        PLO RA
        SEX RA
        INP 2
        INC RA
        INP 2
        SEX R2
        IDL
GOT:    .db 0, 0
` + lib('vram'));
  e.untilIdle();
  assert.deepEqual(e.peek('GOT', 2), [0x43, 0x47]);  // 'C' of the banner, then its attribute
  assert.equal(e.reg(0x10), 2);
});

test('exercise 3: a WREGS that ends at 0x00 saves an instruction time a group, and one at the end', () => {
  const zero = src('regs.asm').replace('        XRI 0xFF\n', '').replace(/\.db 0xFF\n/g, '.db 0x00\n');
  assert.notEqual(zero, src('regs.asm'));
  const e = elf(zero);
  assert.equal(e.cyclesBetween('RG2', 'RG3') / 2, 125 - 6);
  e.run({ frames: 2 });
  assert.equal(e.active(0x0E), 0x58);
});

test('exercise 4: the box', () => {
  const e = elf(src('ex4-box.asm'));
  assert.ok(e.untilIdle());
  const ch = (r, c) => e.vram[r * 160 + c * 2];
  assert.equal(ch(5, 16), 0xDA); assert.equal(ch(5, 63), 0xBF);
  assert.equal(ch(20, 16), 0xC0); assert.equal(ch(20, 63), 0xD9);
  for (let c = 17; c < 63; c++) { assert.equal(ch(5, c), 0xC4); assert.equal(ch(20, c), 0xC4); }
  for (let r = 6; r < 20; r++) {
    assert.equal(ch(r, 16), 0xB3); assert.equal(ch(r, 63), 0xB3);
    assert.equal(e.screenText(r, 17, 46).trim(), '');
  }
  for (let i = 1; i < 4800; i += 2) assert.equal(e.vram[i], 0x47);
});

test('exercise 5: the 256 character codes', () => {
  // the seven codes that look empty: the space, NUL and 0xFF, and four unscii has no 8 x 16 glyph for
  const blank = [];
  for (let c = 0; c < 256; c++) if (FONT16.slice(c * 16, c * 16 + 16).every(b => b === 0)) blank.push(c);
  assert.deepEqual(blank, [0, 15, 32, 127, 169, 249, 255]);
  const e = elf(src('ex5-chars.asm'));
  assert.ok(e.untilIdle());
  for (let c = 0; c < 256; c++) {
    const r = 7 + (c >> 4), col = 24 + 2 * (c & 15);
    assert.equal(e.vram[r * 160 + col * 2], c);
    assert.equal(e.vram[r * 160 + col * 2 + 2], 0x20);
  }
  for (let i = 1; i < 4800; i += 2) assert.equal(e.vram[i], 0x47);
});

test('exercise 6: scrolling by reading and writing VRAM, and its cost', () => {
  const e = elf(src('ex6-scroll.asm'));
  assert.ok(e.untilPC('MA3', { frames: 50 }));
  const rows = () => e.screenLines();
  for (let r = 1; r < 30; r++) assert.equal(rows()[r], 'ROW ' + r.toString(16).toUpperCase().padStart(2, '0'));
  e.holdIN(true);
  const t = e.cyclesBetween('MA3', 'MA4', { frames: 50 }) / 2;
  e.holdIN(false);
  e.run({ frames: 2 });
  assert.equal(t, 20_073);
  assert.equal((t / FRAME_IT).toFixed(1), '10.8');
  for (let r = 1; r < 29; r++) assert.equal(rows()[r], 'ROW ' + (r + 1).toString(16).toUpperCase().padStart(2, '0'));
  assert.equal(rows()[29], '');
  for (let i = 1; i < 4800; i += 2) assert.equal(e.vram[i], 0x47);
  assert.equal(rows()[0], 'COSMAC VDP v0.2  256K');
  e.pressIN(3, 12);                                 // a scroll is longer than pressIN's 6 frames
  assert.equal(rows()[1], 'ROW 03');
  assert.equal(rows()[27], 'ROW 1D');
  assert.equal(rows()[28], '');
});

test('the smaller claims: CTRL at power-on, times in seconds, sizes and addresses', () => {
  const e = elf(lib('scrt') + `
MAIN:   LDI 0x08
        STR R2
        OUT 3
        DEC R2
        INP 2
        IDL
`);
  e.untilIdle();
  assert.equal(e.d, 0x06);                         // CTRL: AUTO and DISPLAY
  const IT_S = 1_789_773 / 16;
  assert.equal(Math.round(IT_S), 111_861);
  assert.equal((64_414 / IT_S).toFixed(3), '0.576');   // colors.asm: a little over half a second
  assert.equal((26_478 / IT_S).toFixed(2), '0.24');    // slowclear.asm: about a quarter of a second
  assert.equal(30 * 46, 1380);
  assert.equal((9_236 / 4800).toFixed(2), '1.92');      // within a factor of two of the floor
  assert.equal(125 - 72, 53);
  assert.equal(2400 - 12, 2388);
  assert.equal(256 * 1024 - 4096, 0x3F000);
  assert.equal(80 * 30 * 2 - 1, 0x12BF);
  assert.equal(2 ** 18, 256 * 1024);
  assert.deepEqual([560 / 8, 384 / 16], [70, 24]);
  // step.asm's table
  const st = elf(src('step.asm'));
  assert.equal([...st.out.keys()].filter(a => a >= st.sym('TABLE')).length, 73);
  // typer.asm: STREAM would start the loop at 0x00F3 without .page; the routines at 0x00DA
  const t = build(src('typer.asm'));
  assert.equal(t.syms.SETADDR, 0x100);
  assert.equal(t.syms.HEXCH + 10, 0xDA);
  assert.equal(0x100 - 0xDA, 38);
  assert.equal(0xDA + 24 + 1, 0xF3);                    // SETADDR is 24 bytes, then SEX RA, then ST1
  assert.equal(t.syms.ST1 - t.syms.SETADDR, 25);
  // the chapter's opcodes
  const ops = build('        .org 0\n        OUT 2\n        OUT 3\n        INP 2\n        INP 3\n        IRX\n').out;
  assert.deepEqual([...ops.values()], [0x62, 0x63, 0x6A, 0x6B, 0x60]);
});

test('step.asm with a count one short: WREGS loses its place, wanders 46.8 s and returns at the table\'s 0xFF', () => {
  const e = elf(src('step.asm').replace('.db ADDR0, 5 + 17, LOW(A1)', '.db ADDR0, 5 + 16, LOW(A1)'));
  const sel = [];
  let data = 0;
  e.m.io = (k, n, v) => { if (k === 'out' && n === 3) sel.push(v); if (k === 'out' && n === 2) data++; };
  e.run({ frames: 120 });
  assert.equal(sel[0], 0x10);
  assert.equal(sel[1], 0x32);                       // the '2' taken as a register
  assert.ok(!e.idle);
  assert.ok(e.outside > 0);                         // reading on past 0x7FFF
  assert.ok(e.reg(0x32) !== 0 || e.reg(0x40) !== 0x12);
  let f = 120;
  while (!e.idle && f < 4000) { e.run({ frames: 1 }); f++; }
  assert.ok(e.idle);
  assert.equal((f / 59.94).toFixed(1), '46.8');
  assert.equal(e.r(10), e.sym('TABLE') + 72);       // RA at the table's own 0xFF
  assert.equal((data / 1e6).toFixed(1), '1.3');     // bytes sent through the data port
});

test('the page\'s listings are the example files', { skip: !existsSync(join(BOOK, 'out', S + '.html')) }, () => {
  assert.ok(checkListings(S) >= 11);
});
