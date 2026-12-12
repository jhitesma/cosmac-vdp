// The model's Q terminal (model/qterm.js, SPEC §3.5): web/examples/qterm.asm's
// serial text lands in the card's text map; tekdemo.asm's Tek mode is checked
// against the firmware's frame in make test (firmware/test/tek_model_frame.mjs).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { assemble } from '../asm1802.js';
import { Machine } from '../machine.js';
import { QTerminal, SerialDecoder, Tek } from '../qterm.js';
import { VDP } from '../vdp.js';

const root = join(dirname(fileURLToPath(import.meta.url)), '..', '..');
function run(file, seconds) {
  const r = assemble(readFileSync(join(root, 'web', 'examples', file), 'utf8'));
  const m = new Machine({ clockHz: 3_579_545 / 2, qterm: true });
  for (const [a, b] of r.out) m.mem[a] = b;
  while (m.us() < seconds * 1e6) m.run(10000);
  return m;
}
const row = (vdp, y) => String.fromCharCode(...Array.from({ length: 80 }, (_, x) => vdp.vram[(y * 80 + x) * 2]));

test('qterm.asm: its lines in the text map, no framing errors', () => {
  const m = run('qterm.asm', 0.6);
  assert.equal(m.qterm.serial.errors, 0);
  assert.match(row(m.vdp, 0), /^COSMAC ELF II ON Q, LINE 00 +$/);
  assert.match(row(m.vdp, 1), /^COSMAC ELF II ON Q, LINE 01 +$/);
  assert.equal(m.vdp.vram[1], 0x47);
});

test('Tek: off until GS; ESC ETX restores the power-on registers', () => {
  const v = new VDP(), t = new Tek(v);
  assert.equal(t.byte(0x41), false);
  assert.equal(t.byte(0x1D), true);
  assert.equal(v.active[0x30], 0x21);
  assert.equal(v.active[0x40], 0);
  t.byte(0x1B); t.byte(0x03);
  assert.equal(t.on, false);
  assert.equal(v.active[0x40], 0x12);
});

test('tekdemo.asm: 84 vectors at 1200 baud', () => {
  const m = run('tekdemo.asm', 8);
  assert.equal(m.qterm.serial.errors, 0);
  assert.equal(m.qterm.tek.vectors, 84);
});

test('regisdemo.asm: 4800 baud found by itself, ReGIS drawn, text over it', () => {
  const m = run('regisdemo.asm', 3.2);
  assert.equal(m.qterm.serial.errors, 0);
  assert.equal(m.qterm.serial.baud, 4800);
  assert.equal(m.qterm.inRegis, false);
  assert.equal(m.vdp.active[0x30], 0x09);         // L0: the 4 bpp picture
  assert.equal(m.vdp.active[0x40], 0x32);         // L1: text, transparent
  assert.match(row(m.vdp, 0), /^TEXT OVER THE PICTURE, AS ON A VT340 +$/);
  assert.equal(m.vdp.vram[1], 0x07);
});

// as firmware/test/qterm_test.c: each rate found from 1200, +-3 %, nothing lost
function send(d, str, bit, t0) {
  const out = []; let t = t0, level = 0;
  for (const c of str) {
    const bits = [1, ...Array.from({ length: 8 }, (_, i) => (c.charCodeAt(0) >> i & 1) ? 0 : 1), 0];
    for (const b of bits) { if (b !== level) { level = b; d.edge(level, Math.trunc(t), out); } t += bit; }
    t += bit / 2;
  }
  d.poll(Math.trunc(t + 2 * bit), out);
  return { text: String.fromCharCode(...out), t };
}
test('serial: 2400, 4800 and 9600 found by itself; 4800 straight on to 9600', () => {
  for (const baud of [2400, 4800, 9600])
    for (const sp of [0.97, 1, 1.03])
      for (const s of ['\x1bP1p', 'P[100,200]V[300]']) {
        const d = new SerialDecoder();
        assert.equal(send(d, s, 1e6 / baud * sp, 5000).text, s);
        assert.equal(d.errors, 0);
        assert.equal(d.baud, baud);
      }
  const d = new SerialDecoder();
  const a = send(d, '\x1bPp', 1e6 / 4800, 1000);
  const b = send(d, 'P[100,200]V[300]', 1e6 / 9600, a.t);
  assert.equal(a.text + b.text, '\x1bPpP[100,200]V[300]');
  assert.equal(d.baud, 9600);
  assert.equal(d.errors, 0);
});

test('ReGIS: a register reset from outside starts the terminal again (§3.5)', () => {
  const v = new VDP(), t = new QTerminal(v);
  const px = (x, y) => (v.vram[0x10000 + y * 320 + (x >> 1)] >> ((x & 1) ? 0 : 4)) & 15;
  t.emit(Buffer.from('\x1bP1pS(E)W(I1)P[0,10]V[799,10]\x1b\\', 'latin1'));
  assert.equal(v.regs[0x30], 0x09);                // L0: the 4 bpp picture
  assert.equal(px(320, 10), 1);
  v.writeControl(0x08); v.writeData(0x80);         // CTRL.RESET, as a host program or /CLEAR would
  assert.equal(v.regs[0x30], 0);                   // the picture's layer is off
  t.emit(Buffer.from('\x1bP1pW(I2)P[0,20]V[799,20]\x1b\\', 'latin1'));
  assert.equal(v.regs[0x30], 0x09);                // set up again before drawing
  assert.equal(px(320, 10), 0);                    // and the old picture erased
  assert.equal(px(320, 20), 2);
  t.emit(Buffer.from('\x1bP1pW(I3)P[0,30]V[799,30]\x1bc', 'latin1'));   // its own ESC c still works
  assert.equal(v.regs[0x30], 0);
});

test('ReGIS: cell-unit fills tile exactly (64 x 32 cells of 10 x 15 pixels)', () => {
  const v = new VDP(), t = new QTerminal(v);
  const cell = 'F(V[+1][,+1][-1][,-1])';
  t.emit(Buffer.from(`\x1bP1pS(A[0,0][63,31])S(E)W(I1)P[3,2]${cell}W(I2)P[4,2]${cell}W(I3)P[3,3]${cell}W(E)P[4,2]${cell}\x1b\\`, 'latin1'));
  const px = (x, y) => (v.vram[0x10000 + y * 320 + (x >> 1)] >> ((x & 1) ? 0 : 4)) & 15;
  const count = {};
  for (let y = 0; y < 480; y++) for (let x = 0; x < 640; x++) count[px(x, y)] = (count[px(x, y)] || 0) + 1;
  assert.equal(count[1], 150);
  assert.equal(count[3], 150);
  assert.equal(count[2], undefined);               // erased, and its neighbour untouched
  assert.equal(px(30, 30), 1); assert.equal(px(39, 44), 1); assert.equal(px(40, 30), 0); assert.equal(px(30, 45), 3);
});
