// SPEC.md §4.7 through an 1802: a program asks the card for a clock with CLKOUT and reads
// back what the card measures in HOSTCLK; with cardClock the machine runs at that speed.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { assemble } from '../asm1802.js';
import { Machine } from '../machine.js';

const SRC = `
        .org 0
        LDI 0x02
        PHI R2
        LDI 0x00
        PLO R2              ; R2 = 0x0200, X
        SEX R2
        LDI 0x0F            ; select CLKOUT
        STR R2
        OUT 3
        DEC R2
        LDI 32              ; 3.2 MHz
        STR R2
        OUT 2
        DEC R2
wait:   B2 wait             ; /FLAG is VBLANK: wait for the end of this blank,
w2:     BN2 w2              ; then for the next one, which measured the new clock
w3:     B2 w3
w4:     BN2 w4
        LDI 0x70            ; select HOSTCLK
        STR R2
        OUT 3
        DEC R2
        INP 2               ; low byte (latches the high byte) to 0x0200
        INC R2
        INP 2               ; high byte to 0x0201
        IDL
`;

function run(opts) {
  const m = new Machine(opts);
  for (const [a, b] of assemble(SRC).out) m.mem[a] = b;
  m.runFrames(4);
  return m;
}

test('cardClock: CLKOUT sets the 1802 speed and HOSTCLK reports it (§4.7)', () => {
  const m = run({ cardClock: true });
  assert.equal(m.clockHz, 3_200_000);
  assert.deepEqual([m.mem[0x200], m.mem[0x201]], [320 & 255, 320 >> 8]);
});

test('a host with its own clock: CLKOUT changes nothing there, HOSTCLK still measures it (§4.7)', () => {
  const m = run({ clockHz: 1_789_773 });
  assert.equal(m.clockHz, 1_789_773);
  assert.deepEqual([m.mem[0x200], m.mem[0x201]], [179, 0]);
  assert.equal(m.vdp.clkout, 32, 'the register holds the request');
});

test('cardClock starts at 1.8 MHz (§4.7)', () => {
  const m = new Machine({ cardClock: true });
  assert.equal(m.clockHz, 1_800_000);
});
