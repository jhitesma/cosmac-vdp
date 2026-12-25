// The harness itself: a three-byte program on the hex display, the keypad
// byte, IN, Q, and the duplicate-label check.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { elf, build, FRAME_IT, MC_PER_S } from './harness.mjs';

test('OUT 4 with X = P = 0 shows the byte after it, then IDL stops', () => {
  const e = elf('        .org 0\n        .db 0x64, 0x42, 0x00\n');
  e.run({ it: 10 });
  assert.equal(e.hex, 0x42);
  assert.ok(e.idle);
});

test('keypad, IN and Q', () => {
  const e = elf(`
        .org 0
        SEX R2                  ; X = 2, and R2 at BUF
        LDI HIGH(BUF)
        PHI R2
        LDI LOW(BUF)
        PLO R2
WAIT:   BN4 WAIT                ; until IN
        SEQ
        INP 4                   ; the keypad byte, to M(R2) and D
        OUT 4                   ; and on to the display
        IDL
BUF:    .db 0
`);
  e.keys('46');
  assert.equal(e.hex, 0);
  e.pressIN();
  assert.equal(e.hex, 0x46);
  assert.equal(e.q, 1);
  assert.equal(e.qLog.length, 1);
  assert.equal(e.outside, 0);
});

test('timing constants', () => {
  assert.equal(Math.round(FRAME_IT), 1866);
  assert.equal(Math.round(MC_PER_S / 2), 111861);
});

test('a label defined twice is refused', () => {
  assert.throws(() => build('A:     NOP\nA:     NOP\n'), /already defined/);
  assert.throws(() => build('        .org 0x8000\n        NOP\n'), /outside 32K/);
});

test('work(): instruction times outside the wait, frame by frame', () => {
  const e = elf(`
        .org 0
        LDI HIGH(BUF)
        PHI R2
        LDI LOW(BUF)
        PLO R2
        SEX R2
LOOP:   LDI 100                 ; 100 x 3 + 2 of work a frame
        PLO R7
BUSY:   DEC R7
        GLO R7
        BNZ BUSY
WAIT:   INP 3                   ; then wait for the next blank
        SHL
        BDF WAIT
W2:     INP 3
        SHL
        BNF W2
        BR LOOP
DONE:
BUF:    .db 0
`);
  e.run({ frames: 2 });
  const w = e.work({ waitFrom: 'WAIT', waitTo: 'DONE', frames: 5 });
  for (const x of w) assert.ok(Math.abs(x - 303) <= 3, String(x));
});
