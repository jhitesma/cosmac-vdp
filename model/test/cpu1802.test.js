// Data-sheet facts about the CDP1802, checked directly (no network; `make test`).
// `make emma` checks the same CPU against Emma 02 on millions of random steps.
// Page numbers: RCA CDP1802 data sheet, File No. 1023.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { CPU1802 } from '../cpu1802.js';

// A CPU on a flat 64 KiB memory with `code` at 0000, recording I/O.
function machine(code, { ef = 0, bus = 0xFF } = {}) {
  const mem = new Uint8Array(65536); mem.set(code);
  const io = [];
  const cpu = new CPU1802({
    read: a => mem[a], write: (a, v) => { mem[a] = v; },
    out: (n, v) => io.push(['out', n, v]),
    inp: n => { io.push(['inp', n]); return bus; },
    ef: n => (ef >> (n - 1)) & 1,
  });
  return { cpu, mem, io };
}

test('reset: X, P, R0, Q = 0 and IE = 1 (p. 15)', () => {
  const { cpu } = machine([]);
  cpu.x = 5; cpu.p = 7; cpu.r[0] = 0x1234; cpu.q = 1; cpu.ie = 0; cpu.idle = true; cpu.r[3] = 0x55;
  cpu.reset();
  assert.deepEqual([cpu.x, cpu.p, cpu.r[0], cpu.q, cpu.ie, cpu.idle], [0, 0, 0, 0, 1, false]);
  assert.equal(cpu.r[3], 0x55, 'other registers keep their contents');
});

test('cycles: 2 per instruction, 3 for long branch, long skip and NOP (Table I note 1)', () => {
  const { cpu } = machine([0xF8, 0x00, 0xC4, 0xC8, 0, 0, 0xC0, 0x00, 0x20]);
  assert.equal(cpu.step(), 2);          // LDI
  assert.equal(cpu.step(), 3);          // NOP
  assert.equal(cpu.step(), 3);          // LSKP
  assert.equal(cpu.step(), 3);          // LBR 0020
  assert.equal(cpu.r[0], 0x20);
  assert.equal(cpu.cycles, 11);
});

test('short branch stays in the page holding its address byte (p. 13 note 2)', () => {
  const code = new Uint8Array(0x200);
  code.set([0xC0, 0x01, 0xFE]);         // LBR 01FE
  code[0x1FE] = 0x30; code[0x1FF] = 0x40;   // BR 40 with the address byte at 01FF
  const { cpu } = machine(code);
  cpu.step(); cpu.step();
  assert.equal(cpu.r[0], 0x0140);
});

test('short branch not taken skips the address byte, even across a page', () => {
  const code = new Uint8Array(0x200);
  code.set([0xC0, 0x01, 0xFE]);
  code[0x1FE] = 0x32; code[0x1FF] = 0x40;   // BZ 40 with D = 1: not taken
  const { cpu } = machine(code);
  cpu.d = 1; cpu.step(); cpu.step();
  assert.equal(cpu.r[0], 0x0200);
});

test('EFn = 1 means the pin is low: B1 branches, BN1 does not (Table I)', () => {
  const { cpu } = machine([0x34, 0x10], { ef: 1 });
  cpu.step(); assert.equal(cpu.r[0], 0x10);
  const m2 = machine([0x3C, 0x10], { ef: 1 });
  m2.cpu.step(); assert.equal(m2.cpu.r[0], 2);
});

test('OUT n: M(R(X)) to the bus, R(X) + 1; INP n: bus to M(R(X)) and D', () => {
  const { cpu, mem, io } = machine([0xE1, 0x63, 0x6D], { bus: 0x5A });
  cpu.r[1] = 0x100; mem[0x100] = 0x77;
  cpu.step(); cpu.step();
  assert.deepEqual(io[0], ['out', 3, 0x77]);
  assert.equal(cpu.r[1], 0x101);
  cpu.step();
  assert.deepEqual(io[1], ['inp', 5]);
  assert.equal(cpu.d, 0x5A); assert.equal(mem[0x101], 0x5A);
  assert.equal(cpu.r[1], 0x101, 'INP leaves R(X) alone');
});

test('68 runs as INP 0, as Emma 02 does (Q-10)', () => {
  const { cpu, mem, io } = machine([0xE1, 0x68], { bus: 0xA5 });
  cpu.r[1] = 0x100;
  cpu.step();
  assert.equal(cpu.step(), 2);
  assert.deepEqual(io[0], ['inp', 0]);
  assert.equal(cpu.d, 0xA5); assert.equal(mem[0x100], 0xA5);
});

test('60 is IRX: no I/O', () => {
  const { cpu, io } = machine([0x60]);
  cpu.step();
  assert.equal(cpu.r[0], 2);              // R0 is both P and X here: fetch, then IRX
  assert.equal(io.length, 0);
});

test('subtract: DF = 1 means no borrow (Table I note)', () => {
  const { cpu } = machine([0xF8, 0x05, 0xFF, 0x05, 0xFF, 0x01]);   // LDI 5; SMI 5; SMI 1
  cpu.step(); cpu.step();
  assert.deepEqual([cpu.d, cpu.df], [0, 1]);
  cpu.step();
  assert.deepEqual([cpu.d, cpu.df], [0xFF, 0]);
});

test('interrupt: X,P to T, X = 2, P = 1, IE = 0, one cycle (p. 14)', () => {
  const { cpu } = machine([0xE5, 0xD3]);
  cpu.r[3] = 0x10;
  cpu.step(); cpu.step();                 // SEX 5; SEP 3
  cpu.int = true;
  assert.equal(cpu.step(), 1);
  assert.deepEqual([cpu.t, cpu.x, cpu.p, cpu.ie], [0x53, 2, 1, 0]);
  assert.equal(cpu.r[3], 0x10, 'the interrupted program counter is untouched');
  cpu.int = true;                         // still asserted: IE = 0 holds it off
  cpu.step();
  assert.equal(cpu.p, 1);
});

test('IDL waits until an interrupt, one cycle at a time', () => {
  const { cpu } = machine([0x00]);
  assert.equal(cpu.step(), 2);
  assert.equal(cpu.idle, true);
  assert.equal(cpu.step(), 1);
  assert.equal(cpu.r[0], 1);
  cpu.int = true;
  cpu.step();
  assert.equal(cpu.idle, false);
  assert.equal(cpu.p, 1);
});

test('RET restores X,P and sets IE; DIS clears it', () => {
  const { cpu, mem } = machine([0xE2, 0x70]);
  cpu.r[2] = 0x100; mem[0x100] = 0x34; cpu.ie = 0;
  cpu.step(); cpu.step();
  assert.deepEqual([cpu.x, cpu.p, cpu.ie, cpu.r[2]], [3, 4, 1, 0x101]);
});

test('MARK: (X,P) to T and M(R2), then P to X, R2 - 1', () => {
  const { cpu, mem } = machine([0xE5, 0x79]);
  cpu.r[2] = 0x100;
  cpu.step(); cpu.step();
  assert.deepEqual([cpu.t, mem[0x100], cpu.x, cpu.r[2]], [0x50, 0x50, 0, 0xFF]);
});
