// LIFE-4, the AVI ELF II build (web/examples/life4.asm): LIFE-4's ROM from
// jhitesma/cosmac-color-life moved into a 32K ELF II's RAM, at 1.79 MHz, with
// the card on ports 2/3. Its own tests (variants/cosmac-vdp/test/test.js
// there), on the model's ELF: generations against a reference Life, every
// cell's age as the card shows it (birth slots in VRAM, aged through the
// palette), whole pictures pixel by pixel after keys 2, 3 and 4, every birth
// slot reused, the keypad the ELF II way (a digit on INP 4, then IN on EF4),
// the counter on the hex display, and Q never moved (it would reach the
// card's Q terminal, which prints into VRAM 0: page A).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { assemble } from '../asm1802.js';
import { Machine } from '../machine.js';
import { VDP } from '../vdp.js';

const root = join(dirname(fileURLToPath(import.meta.url)), '..', '..');
const { out, syms: S } = assemble(readFileSync(join(root, 'web', 'examples', 'life4.asm'), 'utf8'));
const CLOCK = 3_579_545 / 2;

function elf(opts = {}) {
  const keys = { key: 0, held: false, hex: -1, qEdges: 0 };
  const host = {
    inp: n => (n === 4 ? keys.key : undefined),
    ef: n => n === 4 && keys.held,
    out: (n, v) => { if (n === 4) keys.hex = v; },
  };
  const m = new Machine({ clockHz: CLOCK, qterm: true, host, ...opts });
  m.vdp.renderLine = () => {};                  // drawn only for the pictures checked
  for (const [a, b] of out) m.mem[a] = b;       // the rest of RAM 00, as a DMA load leaves it
  const edge = m.qterm.edge.bind(m.qterm);
  m.qterm.edge = (l, t) => { keys.qEdges++; edge(l, t); };
  m.keys = keys;
  return m;
}

const v = (m, k) => m.mem[S.VARS + S[k]];
const gen = m => +String.fromCharCode(...m.mem.slice(S.VARS + S.V_GEN, S.VARS + S.V_GEN + 4));
const mode = m => ({ W: v(m, 'V_WB') * 8, H: v(m, 'V_H'), RS: v(m, 'V_RS'), BAR: v(m, 'V_BARR'),
                     VS: v(m, 'V_VSL') + 256 * v(m, 'V_VSH'), S: v(m, 'V_SCALE') & 7 });
const atLoop = m => m.cpu.p === 3 && m.cpu.r[3] === S.LOOP;
function until(m, f, maxS = 120) {
  const end = m.cpu.cycles + maxS * CLOCK / 8;
  while (m.cpu.cycles < end) { m.step(); if (f()) return true; }
  return false;
}
// to the next LOOP (the flip just done), stepping off this one first
function nextLoop(m) {
  until(m, () => !atLoop(m), 1);
  return until(m, () => atLoop(m));
}
// a key the ELF II way: the digit on INP 4, IN held long enough for a poll
function press(m, k) {
  m.keys.key = k; m.keys.held = true;
  m.run(Math.round(CLOCK / 8 * 0.3));
  m.keys.held = false;
  m.run(Math.round(CLOCK / 8 * 0.1));
}

// Palette tables as LIFE-4's README rules give them (ages 1..16), RGB.
const COL = [[0, 0xD8, 0x30], [0xF0, 0xE8, 0], [0xF0, 0x10, 0x10], [0xF0, 0x10, 0x10],
             [0xB0, 0x40, 0xFF], [0xB0, 0x40, 0xFF], [0xB0, 0x40, 0xFF], [0xB0, 0x40, 0xFF],
             ...Array(7).fill([0, 0xE0, 0xE0]), [255, 255, 255]];
const BG = [[0, 0, 0x70], [0, 0, 0], [0, 0x3C, 0], [0x50, 0, 0]];
const WHITE = [255, 255, 255];
const FINE = Array.from({ length: 16 }, (_, i) => [0, 1, 2].map(c => out.get(S.FINTAB + 3 * i + c)));

// the live cells of the current bitmap (RAM), 0/1 per cell
function cells(m) {
  const { W, H, RS } = mode(m), base = v(m, 'V_CUR') << 8, a = new Uint8Array(W * H);
  for (let y = 0; y < H; y++) for (let x = 0; x < W; x++)
    a[y * W + x] = (m.mem[base + (y + 1) * RS + 1 + (x >> 3)] >> (7 - (x & 7))) & 1;
  return a;
}
function lifeStep(a, W, H) {
  const o = new Uint8Array(W * H);
  for (let y = 0; y < H; y++) for (let x = 0; x < W; x++) {
    let n = 0;
    for (let dy = -1; dy <= 1; dy++) for (let dx = -1; dx <= 1; dx++) if (dx || dy)
      n += a[((y + dy + H) % H) * W + (x + dx + W) % W];
    o[y * W + x] = n === 3 || (n === 2 && a[y * W + x]) ? 1 : 0;
  }
  return o;
}
const nextAges = (ages, live) => ages.map((g, i) => (live[i] ? Math.min(g + 1, 16) : 0));

// each cell's age as the card shows it: the shown page (layer 0 BASE), its
// birth slot, against this generation's slot
const shownPage = m => m.vdp.active[0x34] << 16 | m.vdp.active[0x33] << 8 | m.vdp.active[0x32];
function screenAges(m) {
  const { W, H, BAR, VS } = mode(m), pg = shownPage(m), s = v(m, 'V_STAMP'), o = new Uint8Array(W * H);
  for (let y = 0; y < H; y++) for (let x = 0; x < W; x++) {
    const p = m.vdp.vram[pg + (y + BAR) * VS + x];
    o[y * W + x] = p === 0 ? 0 : p === 1 ? 16 : p < 240 ? Math.min(((s - p + 238) % 238) + 1, 16) : 99;
  }
  return o;
}
function sameAges(m, want, label) {
  const got = screenAges(m), i = want.findIndex((a, k) => a !== got[k]), { W } = mode(m);
  assert.ok(i < 0, `${label}: cell (${i % W},${(i / W) | 0}) age ${got[i]} on screen, ${want[i]} wanted`);
}

// generations against reference Life, ages through the palette
function gens(m, st, n, label) {
  const { W, H } = mode(m);
  for (let g = 0; g < n; g++) {
    const want = lifeStep(st.live, W, H), g0 = gen(m);
    assert.ok(nextLoop(m), `${label}: reaches LOOP`);
    const got = cells(m), bad = want.findIndex((c, i) => c !== got[i]);
    assert.ok(bad < 0, `${label}: generation ${gen(m)} differs from Life at cell ${bad}`);
    assert.equal(gen(m), (g0 + 1) % 10000);
    st.live = got; st.ages = nextAges(st.ages, got);
  }
  sameAges(m, st.ages, `${label}: ages on screen`);
}

// the whole frame below the 16-pixel status bar, against the ages and a table
function picture(m, st, table, label) {
  assert.ok(nextLoop(m));                       // just flipped: the next flip is a generation away
  st.live = cells(m); st.ages = screenAges(m);
  const draw = VDP.prototype.renderLine.bind(m.vdp);
  for (let y = 0; y < 480; y++) draw(y);
  const { W, S: sh } = mode(m), sc = 1 << sh, bg = BG[v(m, 'V_BG')], f = m.vdp.frame;
  let bad = 0, first = '';
  for (let y = 16; y < 480; y++) for (let x = 0; x < 640; x++) {
    const a = st.ages[((y - 16) / sc | 0) * W + (x / sc | 0)];
    const want = a ? table[a - 1] : bg, o = (y * 640 + x) * 4;
    if (f[o] !== want[0] || f[o + 1] !== want[1] || f[o + 2] !== want[2])
      if (!bad++) first = ` first at ${x},${y}: ${f[o]},${f[o + 1]},${f[o + 2]} want ${want}`;
  }
  assert.equal(bad, 0, `${label}: ${bad} pixels wrong${first}`);
}
const statusRow = m => String.fromCharCode(...Array.from({ length: 80 }, (_, i) => m.vdp.vram[0x38000 + 2 * i]));

test('LIFE-4 (ELF II): soup, generations, ages and pictures at 320 x 232', () => {
  const m = elf();
  assert.ok(nextLoop(m), 'start-up reaches LOOP');
  assert.equal(gen(m), 0);
  assert.deepEqual([mode(m).W, mode(m).H], [320, 232]);
  const st = { live: cells(m) };
  st.ages = st.live.slice();
  const pop = st.live.reduce((s, c) => s + c, 0);
  assert.ok(pop > 0.2 * 74240 && pop < 0.3 * 74240, `soup: ${pop} live cells (about 1 in 4)`);
  sameAges(m, st.ages, 'soup on screen');
  const a = m.vdp.active;
  assert.deepEqual([a[0x30], a[0x31], a[0x40]], [0x0D, 0x11, 0x32], 'L0 bitmap 8 bpp x2, L1 transparent text');
  const row = statusRow(m);
  for (const s of ['LIFE-4', ' GEN 0000 ', '320x232', 'CLOCK 1.79 MHz', 'AVI ELF II + COSMAC VDP'])
    assert.ok(row.includes(s), `status row has "${s}": "${row.trim()}"`);
  gens(m, st, 3, '320 x 232');
  picture(m, st, COL, 'six age bands on blue');
  assert.equal(m.keys.hex, gen(m) % 10 + (Math.floor(gen(m) / 10) % 10) * 16, 'hex display: the counter');
  assert.equal(m.keys.qEdges, 0, 'Q never moved');
});

test('LIFE-4 (ELF II): keys 0, 2, 3, 4 (IN with a digit)', () => {
  const m = elf();
  const st = {};
  assert.ok(nextLoop(m));
  press(m, 2); assert.equal(v(m, 'V_BG'), 1, 'key 2 took');
  picture(m, st, COL, 'key 2: background black');
  assert.deepEqual(Array.from(m.vdp.pal.slice(0, 3)), BG[1], 'entry 0 black');
  press(m, 3); assert.equal(v(m, 'V_MONO'), 1, 'key 3 took');
  picture(m, st, Array(16).fill(WHITE), 'key 3: colour off, live cells white');
  press(m, 3); press(m, 4); assert.deepEqual([v(m, 'V_MONO'), v(m, 'V_FINE')], [0, 1], 'keys 3, 4 took');
  picture(m, st, FINE, 'key 4: fine ramp');
  press(m, 4);
  press(m, 0); assert.equal(m.vdp.active[0x40], 0, 'key 0 hides the status text');
  press(m, 0);
  assert.ok(until(m, () => m.vdp.active[0x40] === 0x32, 2), 'key 0 shows it again');
  press(m, 6); press(m, 9);                     // 6 (the ROM's clock) and up: ignored
  assert.ok(nextLoop(m));
  assert.equal(m.keys.qEdges, 0, 'Q never moved');
});

test('LIFE-4 (ELF II): 160 x 116, every birth slot reused; counter wrap; new soup', () => {
  const m = elf();
  assert.ok(nextLoop(m));
  press(m, 5);
  assert.ok(nextLoop(m) && gen(m) === 0, 'key 5: new soup, counter 0000');
  assert.deepEqual([mode(m).W, mode(m).H], [160, 116]);
  assert.equal(m.vdp.active[0x31], 0x22, 'layer 0 at x4');
  const st = { live: cells(m) };
  st.ages = st.live.slice();
  gens(m, st, 5, '160 x 116');
  picture(m, st, COL, 'picture at x4');
  gens(m, st, 255, '160 x 116, 260 generations');
  picture(m, st, COL, 'after 260 generations: no slot aliasing');
  assert.ok(screenAges(m).some(a => a === 16), 'cells aged 16+ re-stamped white');
  m.mem.set([0x39, 0x39, 0x39, 0x39], S.VARS + S.V_GEN);
  assert.ok(nextLoop(m)); assert.equal(gen(m), 0, 'counter 9999 -> 0000');
  press(m, 1);
  assert.ok(nextLoop(m)); assert.equal(gen(m), 0, 'key 1: new soup');
  assert.equal(m.keys.qEdges, 0, 'Q never moved');
});

test('LIFE-4 (ELF II): 80 x 58 (key 5 twice), every birth slot reused; key 5 wraps to 320 x 232', () => {
  const m = elf();
  assert.ok(nextLoop(m));
  press(m, 5);
  assert.ok(nextLoop(m));
  press(m, 5);
  assert.ok(nextLoop(m) && gen(m) === 0, 'key 5 again: new soup, counter 0000');
  assert.deepEqual([mode(m).W, mode(m).H], [80, 58]);
  assert.equal(m.vdp.active[0x31], 0x33, 'layer 0 at x8');
  assert.ok(statusRow(m).includes('GRID 80x58 '), `status row: "${statusRow(m).trim()}"`);
  const st = { live: cells(m) };
  st.ages = st.live.slice();
  const t0 = m.us();
  gens(m, st, 5, '80 x 58');
  const sPerGen = (m.us() - t0) / 5e6;
  assert.ok(sPerGen < 1.5, `about a second a generation at 1.79 MHz (${sPerGen.toFixed(2)} s)`);
  picture(m, st, COL, 'picture at x8');
  gens(m, st, 255, '80 x 58, 260 generations');
  picture(m, st, COL, 'after 260 generations: no slot aliasing');
  press(m, 5);
  assert.ok(nextLoop(m));
  assert.deepEqual([mode(m).W, mode(m).H], [320, 232], 'key 5 a third time: back to 320 x 232');
  assert.ok(statusRow(m).includes('GRID 320x232'));
  assert.equal(m.keys.qEdges, 0, 'Q never moved');
});

test('LIFE-4 (ELF II): key 6 steps CLKOUT; the status bar shows the clock the card measures (SPEC 4.7)', () => {
  // an ELF II clocked by the card (A16 pulled, Q-13): the 1802 runs at CLKOUT's speed
  const m = elf({ cardClock: true });
  assert.ok(nextLoop(m));
  press(m, 5); assert.ok(nextLoop(m));
  press(m, 5); assert.ok(nextLoop(m));          // 80 x 58: a generation in about a second
  assert.ok(nextLoop(m));
  assert.ok(statusRow(m).includes('CLOCK 1.80 MHz'), `status row: "${statusRow(m).trim()}"`);
  for (const [want, text] of [[25, '2.50'], [32, '3.20'], [40, '4.00'], [18, '1.80']]) {
    press(m, 6);
    assert.equal(m.vdp.clkout, want, 'key 6: CLKOUT');
    assert.equal(m.clockHz, want * 100_000, 'the 1802 at the new speed');
    assert.ok(nextLoop(m) && nextLoop(m));
    assert.ok(statusRow(m).includes(`CLOCK ${text} MHz`), `status row at ${text}: "${statusRow(m).trim()}"`);
  }
  // an ELF II with its own crystal: key 6 sets the register, the 1802 and the bar stay at 1.79
  const e = elf();
  assert.ok(nextLoop(e));
  press(e, 6);
  assert.equal(e.vdp.clkout, 25);
  assert.equal(e.clockHz, CLOCK);
  assert.ok(nextLoop(e));
  assert.ok(statusRow(e).includes('CLOCK 1.79 MHz'), `status row: "${statusRow(e).trim()}"`);
});
