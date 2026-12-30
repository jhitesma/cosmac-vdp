// FRACTAL (web/examples/fractal.asm) on the model's AVI ELF II at 1.79 MHz,
// against a reference with the same fixed-point arithmetic (fractalref.js):
// every block of the first view's passes, a zoom in and out through the
// keypad, the Julia set of a marked point and the default one, the
// Sierpinski gasket pixel for pixel against the chaos game with the
// program's random numbers, and the commands: the clock, the iterations,
// how far the passes go (and carrying on from a finished picture), the
// colour cycle, the help, IN pressed for less than a point takes.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { elfGame } from './elfgame.js';
import { view, mandel, julia, M24 } from './fractalref.js';

const MINUTES = 60 * 60;          // frames

function fractal() {
  const g = elfGame('fractal.asm'), S = g.syms, m = g.m;
  g.v24 = k => m.mem[S.VARS + S[k]] << 16 | m.mem[S.VARS + S[k] + 1] << 8 | m.mem[S.VARS + S[k] + 2];
  g.pix = (x, y) => m.vdp.vram[y * 320 + x];
  g.row = r => String.fromCharCode(...Array.from({ length: 80 }, (_, i) => m.vdp.vram[0x30000 + r * 160 + i * 2] || 32));
  // IN, and on until the program has acted on it and is back in a loop
  const loops = ['COL', 'IDLE', 'SL0', 'ROW'].map(l => S[l]);
  const at = ls => () => m.cpu.p === 3 && ls.includes(m.cpu.r[3]);
  g.press = () => {
    g.io.held = true;
    assert.ok(g.until(at([S.ACTION]), 10 * MINUTES), 'IN acted on');
    g.frames(2); g.io.held = false;
    g.frames(6);                                          // let go a moment, as a hand does
    assert.ok(g.until(at(loops), 10 * MINUTES), 'back in a loop');
  };
  // two keys then IN, as on the keypad: the byte INP 4 reads holds both
  g.keys = (a, b) => { g.key(a); g.frames(3); g.key(b); g.frames(3); g.press(); };
  // the pass of step s finished: the program at NEXTP or DONE with it
  g.through = (s, frames = 30 * MINUTES) =>
    assert.ok(g.until(() => m.cpu.p === 3 && (m.cpu.r[3] === S.NEXTP || m.cpu.r[3] === S.DONE) &&
      g.v('V_STEP') === s, frames), `pass ${s}`);
  assert.ok(g.until(() => g.v('V_STEP') === 16, MINUTES), 'drawing');
  return g;
}

// every pixel against the block of the last pass finished (step s)
function checkBlocks(g, s, colourAt, label) {
  let bad = 0, first = '';
  for (let y = 0; y < 240; y++) for (let x = 0; x < 320; x++) {
    const bx = x - x % s, by = y - y % s, want = colourAt(bx, by), got = g.pix(x, y);
    if (want !== got && !bad++) first = `(${x}, ${y}) block (${bx}, ${by}): ${got}, the reference ${want}`;
  }
  assert.equal(bad, 0, `${label}: ${bad} pixels wrong, the first ${first}`);
}

const memo = f => { const c = new Map(); return (x, y) => { const k = y * 512 + x; if (!c.has(k)) c.set(k, f(x, y)); return c.get(k); }; };
const FIRST = view(0xF40000, 0, 0x2CCD);

test('the Mandelbrot set: the first view pass by pass to 4 x 4, every block', () => {
  const g = fractal(), at = memo((x, y) => mandel(FIRST, x, y, 64));
  for (const s of [16, 8, 4]) { g.through(s); checkBlocks(g, s, at, `pass ${s}`); }
  assert.match(g.row(28), /^MANDELBROT  zoom  0  4x4 row 236/);
  assert.match(g.row(28), /1\.79 MHz +64 iter\. +to 1x1 +cycling/);
});

test('a cell zoomed in on with two keys and IN, then out again', () => {
  const g = fractal();
  g.through(16);
  g.keys(0xB, 3);                                       // column B, row 3
  assert.equal(g.v('V_ZOOM'), 1);
  const z = view(FIRST.xs[20 * 11 + 10], FIRST.ys[16 * 3 + 8], 0x2CCD >> 2);
  assert.equal(g.v24('V_X0'), z.xs[0]);
  assert.equal(g.v24('V_Y0'), z.ys[0]);
  g.through(8);
  const at = memo((x, y) => mandel(z, x, y, 64));
  checkBlocks(g, 8, at, 'zoomed, pass 8');
  g.keys(3, 0xF);                                       // zoom out
  assert.equal(g.v('V_ZOOM'), 0);
  const o = view(z.xs[160], z.ys[120], 0x2CCD >> 2 << 2);
  assert.equal(g.v24('V_X0'), o.xs[0]);
  g.through(16);
  checkBlocks(g, 16, memo((x, y) => mandel(o, x, y, 64)), 'zoomed out, pass 16');
  g.keys(3, 0xF);                                       // no further out than the first
  assert.equal(g.v('V_ZOOM'), 0);
});

test('a Julia set: 1 F, then a cell; or 1 F twice, the classic c', () => {
  let g = fractal(), m = g.m;
  g.through(16);
  g.key(5); g.frames(3); g.key(7);                     // the keys alone show the grid, name the cell
  assert.ok(g.until(() => g.v('V_KEYB') === 0x57 && m.cpu.p === 3 && m.cpu.r[3] === g.syms.COL, 10 * MINUTES));
  assert.match(g.row(29), /^keys 5 7  IN: zoom in on that cell/);
  assert.match(g.row(0), /^  0    1    2/);
  g.keys(1, 0xF);                                       // a Julia set: a cell next
  assert.equal(g.v('V_JPICK'), 1);
  assert.equal(g.v('V_TYPE'), 0);
  g.key(5); g.frames(3); g.key(7);
  assert.ok(g.until(() => g.v('V_KEYB') === 0x57 && m.cpu.p === 3 && m.cpu.r[3] === g.syms.COL, 10 * MINUTES));
  assert.match(g.row(29), /^keys 5 7  IN: the Julia set there/);
  g.press();
  assert.equal(g.v('V_TYPE'), 1);
  assert.equal(g.v('V_JPICK'), 0);
  const jx = FIRST.xs[110], jy = FIRST.ys[120];
  assert.equal(g.v24('V_JX'), jx);
  assert.equal(g.v24('V_JY'), jy);
  const J = view(0, 0, 0x2CCD);
  g.through(8);
  checkBlocks(g, 8, memo((x, y) => julia(J, x, y, jx, jy, 64)), 'Julia, pass 8');
  assert.match(g.row(28), /^JULIA SET/);
  g = fractal();
  g.keys(1, 0xF);
  assert.match(g.row(29), /IN: Julia, c = -0\.8\+0\.156i/);
  g.press();                                            // 1 F again: c = -0.8 + 0.156i
  assert.equal(g.v24('V_JX'), 0xF33333);
  assert.equal(g.v24('V_JY'), 0x027EFA);
  g.through(16);
  checkBlocks(g, 16, memo((x, y) => julia(J, x, y, 0xF33333, 0x027EFA, 64)), 'the classic Julia set');
});

// the chaos game as the program plays it: its xorshift16, corner, halving, plot
function chaos(points) {
  let rng = 0x5A3C, v = 0, vp = 0;
  const C = [[0x280000, 0x010000], [0x010000, 0x3B0000], [0x4F0000, 0x3B0000]];
  let [wx, wy] = C[0];
  const pic = new Uint8Array(320 * 240);
  const rand = () => {
    rng ^= (rng << 7) & 0xFFFF; rng ^= rng >> 9; rng ^= (rng << 8) & 0xFFFF;
    return rng & 0xFF;
  };
  for (let n = 1; n <= points; n++) {
    let r;
    do r = rand() & 3; while (r === 3);
    vp = v; v = r;
    wx = (wx + C[v][0]) >> 1; wy = (wy + C[v][1]) >> 1;
    if (n < 16) continue;
    const px = wx >> 14, py = wy >> 14;
    if (px < 320 && py < 240) pic[py * 320 + px] = 1 + 7 * (3 * vp + v);
  }
  return pic;
}

test('the Sierpinski gasket: every pixel as the chaos game with the same random numbers', () => {
  const g = fractal(), m = g.m;
  g.keys(2, 0xF);
  assert.equal(g.v('V_TYPE'), 2);
  assert.ok(g.until(() => g.v('V_PTS') >= 12 && m.cpu.p === 3 && m.cpu.r[3] === g.syms.SL4, 10 * MINUTES));
  const pts = g.m.mem[g.syms.VARS + g.syms.V_PTS] << 8 | g.m.mem[g.syms.VARS + g.syms.V_PTS + 1];
  const want = chaos(pts);
  let bad = 0;
  for (let i = 0; i < 320 * 240; i++) if (g.m.vdp.vram[i] !== want[i]) bad++;
  assert.equal(bad, 0, `${bad} pixels unlike the chaos game's after ${pts} points`);
  assert.match(g.row(28), /^SIERPINSKI  zoom  0  points +\d+ +\d:\d\d  1\.79 MHz/);
  g.keys(8, 3);                                         // zoom in: column 8, row 3
  assert.equal(g.v('V_SK'), 1);
  const cx = (170 << 14), cy = (56 << 14);
  assert.equal(g.v24('V_SX0'), (cx - (160 << 12)) & M24);
  assert.equal(g.v24('V_SY0'), (cy - (120 << 12)) & M24);
});

test('the commands: the clock, iterations, the last pass, carrying on, the colours, help', () => {
  const g = fractal(), m = g.m;
  assert.equal(m.vdp.clkout, 18);
  g.keys(8, 0xF); assert.equal(m.vdp.clkout, 25);
  g.press(); assert.equal(m.vdp.clkout, 32);      // IN again repeats
  g.keys(9, 0xF); assert.equal(m.vdp.clkout, 25);
  for (let i = 0; i < 3; i++) g.press();
  assert.equal(m.vdp.clkout, 18);                       // the slowest is the floor
  g.keys(0xA, 0xF); assert.equal(g.v('V_MAXIT'), 128);
  g.press(); assert.equal(g.v('V_MAXIT'), 250);
  g.press(); assert.equal(g.v('V_MAXIT'), 32);
  g.keys(7, 0xF);                                       // to 4 x 4 blocks only
  assert.equal(g.v('V_RES'), 4);
  assert.ok(g.until(() => g.v('V_DONE') === 1 && m.cpu.p === 3 && m.cpu.r[3] === g.syms.IDLE, 30 * MINUTES));
  assert.equal(g.v('V_STEP'), 4);
  const at = memo((x, y) => mandel(FIRST, x, y, 32));
  checkBlocks(g, 4, at, 'done at 4 x 4');
  assert.match(g.row(28), /zoom  0  done/);
  // the colours cycle: entries 1-64 are the cycle from the phase on
  const S = g.syms, cyc = i => Array.from(m.mem.slice(S.CYC_FIRE + i * 3, S.CYC_FIRE + i * 3 + 3));
  g.frames(10);
  const ph = g.v('V_PH');
  assert.ok(ph > 0);
  for (let i = 0; i < 64; i++) assert.deepEqual(Array.from(m.vdp.pal.slice((1 + i) * 3, (2 + i) * 3)), cyc(ph + i), `entry ${1 + i}`);
  g.keys(0xB, 0xF); g.frames(5);                         // cycling off: it stays
  const p0 = Array.from(m.vdp.pal.slice(3, 6)); g.frames(20);
  assert.deepEqual(Array.from(m.vdp.pal.slice(3, 6)), p0);
  g.keys(5, 0xF);                                       // every pixel: carries on, the 4 x 4 blocks kept
  assert.equal(g.v('V_DONE'), 0);
  assert.equal(g.v('V_STEP'), 2);
  g.through(2);
  checkBlocks(g, 2, at, 'carried on to 2 x 2');
  g.keys(0xF, 0xF);                                     // help
  assert.match(g.row(3), /FRACTAL: two keys, then IN/);
  g.key(1); g.frames(30);                               // a key takes it away
  assert.doesNotMatch(g.row(3), /FRACTAL/);
});

test('IN pressed briefly while a point takes much longer still acts', () => {
  const g = fractal();
  g.keys(0xA, 0xF); g.press();                          // 250 iterations: the points inside are slow
  g.through(16);
  g.key(6); g.frames(3); g.key(5); g.frames(3);       // column 6, row 5
  assert.ok(g.until(() => g.v('V_N') > 20, 10 * MINUTES));   // a slow point under way
  g.pressIN(4);                                         // ~70 ms: a point takes ~1.8 s
  assert.ok(g.until(() => g.v('V_ZOOM') === 1, 2 * MINUTES), 'zoomed in');
  g.through(16);
  g.key(3); g.frames(3); g.key(0xF); g.frames(3);
  assert.ok(g.until(() => g.v('V_N') > 20, 10 * MINUTES));
  g.pressIN(4);                                         // ~70 ms: a point takes ~1.8 s
  assert.ok(g.until(() => g.v('V_ZOOM') === 0, 2 * MINUTES), 'zoomed out');
});
