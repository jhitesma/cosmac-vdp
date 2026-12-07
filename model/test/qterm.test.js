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
import { Tek } from '../qterm.js';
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
