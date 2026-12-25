// The shared routines in book/lib, which the chapters copy unchanged.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { elf, lib, MC_PER_S, FRAME_MC } from './harness.mjs';

const prog = (main, ...libs) => lib('scrt') + '\nMAIN:\n' + main + '\n' + libs.map(lib).join('\n');

test('SCRT: nested calls, D passed both ways, R2 balanced', () => {
  const e = elf(prog(`
        LDI 0x10
        SEP R4
        .db HIGH(ADD1), LOW(ADD1)
        STR R2
        OUT 4
        DEC R2
        IDL
ADD1:   ADI 1
        SEP R4
        .db HIGH(ADD2), LOW(ADD2)
        SEP R5
ADD2:   ADI 2
        SEP R5
`));
  e.untilIdle();
  assert.equal(e.hex, 0x13);
  assert.equal(e.r(2), 0x7FFF);
  assert.equal(e.outside, 0);
});

test('PUTC, PRINT, PUTS, PUTHEX reach the Q terminal; every bit is 93 instruction times', () => {
  const e = elf(prog(`
        SEP R4
        .db HIGH(PRINT), LOW(PRINT)
        .db "HELLO ", 0
        LDI 0x3A
        SEP R4
        .db HIGH(PUTHEX), LOW(PUTHEX)
        LDI HIGH(MSG)
        PHI R8
        LDI LOW(MSG)
        PLO R8
        SEP R4
        .db HIGH(PUTS), LOW(PUTS)
        IDL
MSG:    .db " OK", 13, 10, 0
`, 'putc', 'print', 'puthex'));
  e.untilIdle({ frames: 120 });
  e.run({ ms: 2 });
  assert.equal(e.term, 'HELLO 3A OK\r\n');
  assert.equal(e.screenText(0, 0, 11), 'HELLO 3A OK');
  // inside a character every edge is a whole number of bits (186 machine
  // cycles) after the one before; only a start bit follows a longer stop
  for (let i = 1; i < e.qLog.length; i++) {
    const dt = e.qLog[i].mc - e.qLog[i - 1].mc;
    assert.ok(dt >= 186);
    if (e.qLog[i].q === 0) assert.equal(dt % 186, 0);
  }
  assert.equal(e.r(2), 0x7FFF);
});

test('DELAY: D hundredths of a second, 1,120 instruction times each', () => {
  const e = elf(prog(`
        LDI 100
        SEP R4
        .db HIGH(DELAY), LOW(DELAY)
        IDL
`, 'delay'));
  e.untilPC('DELAY');
  const t0 = e.mc;
  e.until(e => e.cpu.p === 5);          // through its SEP R5, into RET
  assert.equal((e.mc - t0) / 2, 1 + 100 * 1120 + 1);
  assert.ok(Math.abs((e.mc - t0) / MC_PER_S - 1.0012) < 0.0005);
});

test('KEYED: a change of the keypad byte is a key', () => {
  const e = elf(prog(`
LOOP:   SEP R4
        .db HIGH(KEYED), LOW(KEYED)
        BZ LOOP
        SMI 1
        STR R2
        OUT 4
        DEC R2
        BR LOOP
`, 'keyed'));
  e.run({ frames: 2 });
  e.key(7); e.run({ frames: 2 });
  assert.equal(e.hex, 7);
  e.key(7); e.run({ frames: 2 });      // a second 7: the byte goes 07 -> 77
  assert.equal(e.hexLog.length, 2);
  e.key(7); e.run({ frames: 2 });      // a third: 77 -> 77, no change, no key
  assert.equal(e.hexLog.length, 2);
});

test('RAND: xorshift16 from AC E1, as SNAKE', () => {
  const e = elf(prog(`
        LDI HIGH(BUF)
        PHI R7
        LDI LOW(BUF)
        PLO R7
        LDI 20
        PLO R8
LOOP:   SEP R4
        .db HIGH(RAND), LOW(RAND)
        STR R7
        INC R7
        DEC R8
        GLO R8
        BNZ LOOP
        IDL
BUF     = 0x7000
`, 'rand'));
  e.untilIdle();
  let x = 0xACE1;
  const want = [];
  for (let i = 0; i < 20; i++) {
    x ^= (x << 7) & 0xFFFF; x ^= x >> 9; x ^= (x << 8) & 0xFFFF;
    want.push(x & 0xFF);
  }
  assert.deepEqual(e.peek('BUF', 20), want);
});

test('the card: WREGS, SETADDR, STREAM, WAITVB, BWAIT', () => {
  const e = elf(prog(`
        LDI HIGH(REGS)
        PHI RA
        LDI LOW(REGS)
        PLO RA
        SEP R4
        .db HIGH(WREGS), LOW(WREGS)
        LDI 0
        PHI RC
        LDI 2
        PLO RC
        LDI 0
        SEP R4
        .db HIGH(SETADDR), LOW(SETADDR)
        LDI HIGH(TEXT)
        PHI RA
        LDI LOW(TEXT)
        PLO RA
        LDI 0
        PHI RB
        LDI 2
        PLO RB
        SEP R4
        .db HIGH(STREAM), LOW(STREAM)
        SEP R4
        .db HIGH(BWAIT), LOW(BWAIT)
        SEP R4
        .db HIGH(WAITVB), LOW(WAITVB)
        IDL
REGS:   .db BACKDROP, 1, 0x10
        .db 0xFF
TEXT:   .db "H", 0x1F, "I", 0x1F, " ", 0x1F, " ", 0x1F, " ", 0x1F, " ", 0x1F, " ", 0x1F, " ", 0x1F
`, 'card', 'wregs', 'vram', 'waitvb'));
  e.untilIdle({ frames: 3 });
  assert.equal(e.reg(0x0E), 0x10);
  assert.equal(e.screenText(0, 1, 2), 'HI');
  assert.equal(e.vram[3], 0x1F);
  assert.ok(Math.floor(e.vdp.dot / 800) >= 480);   // stopped in the blank
  assert.ok(e.mc < 2 * FRAME_MC);
});

test('INCD: ASCII digits count, carrying left', () => {
  const e = elf(prog(`
        LDI 0
        PLO R7
        PHI R7
LOOP:   LDI HIGH(DIGITS + 3)
        PHI RA
        LDI LOW(DIGITS + 3)
        PLO RA
        SEP R4
        .db HIGH(INCD), LOW(INCD)
        INC R7
        GHI R7
        XRI HIGH(1005)
        BNZ LOOP
        GLO R7
        XRI LOW(1005)
        BNZ LOOP
        IDL
DIGITS: .db "0995"
`, 'incd'));
  e.untilIdle({ frames: 300 });
  assert.equal(String.fromCharCode(...e.peek('DIGITS', 4)), '2000');
});
