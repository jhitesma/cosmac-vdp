// LIFE-5 (web/examples/life5.asm): colour Life in ReGIS over Q, on the model's
// Elf with the card's Q terminal. Each generation against a reference Life,
// and each cell on the card's picture against it: dead cells in the
// background, live ones in the index their age gives (1-8 by birth
// generation through the rotating colour map, 9 aqua from age 9, 10 white
// from 16). Also the birth slots wrapping (254 -> 1) and the keypad.
// The card's lines aren't drawn (time): everything is read from VRAM.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { assemble } from '../asm1802.js';
import { Machine } from '../machine.js';

const root = join(dirname(fileURLToPath(import.meta.url)), '..', '..');
const { out, syms: S } = assemble(readFileSync(join(root, 'web', 'examples', 'life5.asm'), 'utf8'));
const V = S.VARS;

function elf() {
  const keys = { key: 0, held: false };
  const host = { inp: n => (n === 4 ? keys.key : undefined), ef: n => n === 4 && keys.held };
  const m = new Machine({ clockHz: 3_579_545 / 2, qterm: true, host });
  m.vdp.renderLine = () => {};
  for (const [a, b] of out) m.mem[a] = b;
  m.keys = keys;
  return m;
}
const gen = m => +String.fromCharCode(...m.mem.slice(V + S.V_GEN, V + S.V_GEN + 4));
const cells = m => {
  const hi = m.mem[V + S.V_CUR], a = new Uint8Array(2048);
  for (let y = 0; y < 32; y++) for (let x = 0; x < 64; x++)
    a[y * 64 + x] = (m.mem[(hi << 8) + (y + 1) * 10 + 1 + (x >> 3)] >> (7 - (x & 7))) & 1;
  return a;
};
const life = a => {
  const o = new Uint8Array(2048);
  for (let y = 0; y < 32; y++) for (let x = 0; x < 64; x++) {
    let n = 0;
    for (let dy = -1; dy <= 1; dy++) for (let dx = -1; dx <= 1; dx++)
      if (dx || dy) n += a[((y + dy + 32) % 32) * 64 + (x + dx + 64) % 64];
    o[y * 64 + x] = n === 3 || (n === 2 && a[y * 64 + x]) ? 1 : 0;
  }
  return o;
};
// a cell's index on the card: its centre pixel in the 4 bpp picture
const index = (m, x, y) => {
  const px = x * 10 + 5, py = y * 15 + 7;
  return (m.vdp.vram[0x10000 + py * 320 + (px >> 1)] >> (px & 1 ? 0 : 4)) & 15;
};
const atLoop = m => m.cpu.p === 3 && m.cpu.r[3] === S.LOOP;
function until(m, f, maxUs = 60e6) {
  const end = m.us() + maxUs;
  while (m.us() < end) { m.step(); if (f()) return true; }
  return false;
}
// to the end of a generation's sending, the last byte decoded
function nextGen(m) {
  assert.ok(until(m, () => atLoop(m)), 'reaches LOOP');
  m.qterm.poll(m.us() + 10000);
}
// the picture against the field and the ages kept alongside
function checkPicture(m, cur, ages) {
  const phase = m.mem[V + S.V_PHASE];
  for (let i = 0; i < 2048; i++) {
    let want = 0;
    if (cur[i]) want = ages[i] <= 8 ? (((phase - (ages[i] - 1)) % 8) + 8) % 8 + 1 : ages[i] < 16 ? 9 : 10;
    const got = index(m, i % 64, i >> 6);
    if (got !== want) assert.fail(`gen ${gen(m)} cell (${i % 64},${i >> 6}): index ${got}, want ${want} (age ${ages[i]})`);
  }
}
function run(m, gens, onGen = () => {}) {
  nextGen(m);                                         // the soup, as generation 0
  let cur = cells(m), ages = cur.slice();
  checkPicture(m, cur, ages);
  for (let g = 1; g <= gens; g++) {
    nextGen(m);
    const now = cells(m);
    assert.deepEqual(now, life(cur), `generation ${gen(m)} is Life's`);
    ages = ages.map((a, i) => (now[i] ? a + 1 : 0));
    cur = now;
    assert.equal(gen(m), g);
    checkPicture(m, cur, ages);
    onGen(m, g);
  }
  assert.equal(m.qterm.serial.errors, 0);
  assert.equal(m.qterm.serial.baud, 4800);
  return { cur, ages };
}

test('LIFE-5: 40 generations of Life on the card, every cell in its age colour', () => {
  const m = elf();
  const { ages } = run(m, 40);
  assert.ok(ages.some(a => a >= 9 && a < 16), 'some cells aqua');
  assert.ok(ages.some(a => a >= 16), 'some cells white');
  // the counter on the text layer over the picture, its last digits on the hex display
  const row0 = String.fromCharCode(...Array.from({ length: 4 }, (_, x) => m.vdp.vram[x * 2]));
  assert.equal(row0, '0040');
});

test('LIFE-5: birth slots wrap from 254 to 1 and the ages stay right', () => {
  const m = elf();
  // the soup's cells born in slot 250: generations 4 on use slots 254, 1, 2 ...
  assert.ok(until(m, () => m.cpu.p === 3 && m.cpu.r[3] === S.SENDGEN));
  m.mem[V + S.V_SLOT] = 250;                          // SENDGEN reads it next
  run(m, 20);
});

test('LIFE-5: keys 0-3 (counter, new soup, background, colour)', () => {
  const m = elf();
  const regis = m.qterm.regis;
  const press = k => {
    m.keys.key = k; m.keys.held = true;
    m.run(Math.round(1.79e6 / 8 * 0.3));              // held 0.3 s: a poll sees it
    m.keys.held = false;
    m.run(Math.round(1.79e6 / 8 * 0.1));
  };
  nextGen(m); nextGen(m); nextGen(m);
  press(3);                                           // colour off: every live index white
  nextGen(m);
  for (let i = 1; i <= 10; i++) assert.deepEqual(regis.map[i], [100, 100, 100], `entry ${i} white`);
  press(3);                                           // and on again
  nextGen(m);
  assert.notDeepEqual(regis.map[9], [100, 100, 100], 'aqua back');
  const bg = regis.map[0].slice();
  press(2);                                           // background: blue to black
  nextGen(m);
  assert.notDeepEqual(regis.map[0], bg);
  assert.deepEqual(regis.map[0], [0, 0, 0]);
  press(0);                                           // counter off: blanked
  nextGen(m);
  assert.equal(String.fromCharCode(...Array.from({ length: 4 }, (_, x) => m.vdp.vram[x * 2])), '    ');
  press(0);                                           // and on
  nextGen(m);
  assert.match(String.fromCharCode(...Array.from({ length: 4 }, (_, x) => m.vdp.vram[x * 2])), /^\d{4}$/);
  // a new soup, asked for while the engine runs (RB and RC are its then):
  // counter 0000, picture right
  assert.ok(until(m, () => m.cpu.p === 3 && m.cpu.r[3] === S.ROWLP));
  press(1);
  run(m, 2);
  assert.equal(m.qterm.serial.errors, 0);
});
