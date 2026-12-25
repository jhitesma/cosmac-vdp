// Chapter 15, Tiles, maps and layers: every program, and every claim and
// number the page makes about them.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { existsSync, readFileSync, writeFileSync, mkdtempSync } from 'node:fs';
import { join } from 'node:path';
import { tmpdir } from 'node:os';
import { execFileSync } from 'node:child_process';
import { elf, example, examples, lib, build, checkListings, listings, assertLib, BOOK, FRAME_IT } from './harness.mjs';
import { FONT16 } from '../../model/fonts.js';

const S = 'ch15-tiles';
const src = n => example(S, n);
const page = join(BOOK, 'out', S + '.html');
const LIBS = {
  'floor.asm': ['card', 'scrt', 'wregs', 'vram'],
  'drift.asm': ['card', 'scrt', 'wregs', 'waitvb', 'vram'],
  'banks.asm': ['card', 'scrt', 'keyed', 'wregs', 'vram'],
  'walker.asm': ['card', 'scrt', 'keyed', 'wregs', 'vram'],
  'tiletext.asm': ['card', 'scrt', 'wregs', 'vram'],
  'ex5-glint.asm': ['card', 'scrt', 'wregs', 'waitvb', 'vram'],
  'ex6-font1.asm': ['card', 'scrt', 'wregs', 'vram'],
  'ex7-parallax.asm': ['card', 'scrt', 'wregs', 'waitvb', 'vram'],
};
const TILES = 0x10000, L0MAP = 0x08000, L1MAP = 0x04000;
const it = (e, a, b, o) => e.cyclesBetween(a, b, o) / 2;
const block = (s, from, to) => { const a = s.indexOf(from); assert.ok(a >= 0, from); return s.slice(a, s.indexOf(to, a) + to.length); };
// the address just past a `SEP R4 / .db HIGH(name), LOW(name)` found after label `from`
const after = (e, name, from) => {
  const v = e.sym(name);
  for (let a = e.sym(from); a < 0x2000; a++)
    if (e.mem[a] === 0xD4 && e.mem[a + 1] === v >> 8 && e.mem[a + 2] === (v & 255)) return a + 3;
  throw new Error(`no call of ${name} after ${from}`);
};
const pal = (e, i) => Array.from(e.pal.subarray(i * 3, i * 3 + 3));
const vr = (e, a, n) => Array.from(e.vram.subarray(a, a + n));

// One pixel of a tile layer from VRAM, as SPEC 2.2 defines it (for 4 bpp)
function tilePixel(vram, { base, pattern, stride, rows, bpp = 4, off = 0 }, x, y) {
  const cols = stride / 2;
  const e = base + ((y >> 3) % rows) * stride + ((x >> 3) % cols) * 2;
  const w = vram[e] | (vram[e + 1] << 8);
  let tx = x & 7, ty = y & 7;
  if (w & 0x400) tx = 7 - tx;
  if (w & 0x800) ty = 7 - ty;
  const bits = tx * bpp, byte = vram[pattern + (w & 0x3FF) * 8 * bpp + ty * bpp + (bits >> 3)];
  const v = (byte >> (8 - bpp - (bits & 7))) & ((1 << bpp) - 1);
  return { v, index: (off + (w >> 12) * (bpp === 4 ? 16 : bpp === 2 ? 4 : 2) + v) & 255 };
}
const FLOOR = { base: L0MAP, pattern: TILES, stride: 16, rows: 8, off: 232 };

test('every example assembles, fits in 32K, copies the shared routines exactly, leaves Q off', () => {
  assert.deepEqual(examples(S), Object.keys(LIBS).sort());
  for (const [n, libs] of Object.entries(LIBS)) {
    const s = src(n);
    build(s);
    for (const l of libs) assertLib(s, l);
    const e = elf(s);
    e.run({ frames: 60 });
    assert.equal(e.outside, 0, n);
    assert.equal(e.term, '', n);
    assert.equal(e.q, 0, n);
  }
});

test('the floor, CLEARL1 and setup blocks are the same in every program that has them', () => {
  const floort = block(src('floor.asm'), '; Tile patterns, 4 bpp', '0x44, 0x44, 0x44, 0x43');
  const floorm = block(src('floor.asm'), '; The map, 8 x 8 entries', '0x01, 0x0C, 0x01, 0x08, 0x02, 0x08');
  const setup = block(src('floor.asm'), 'SETUP:', '.db 0xFF');
  const load = block(src('floor.asm'), '        LDI HIGH(TILES)         ; the tiles into VRAM', '        .db HIGH(STREAM), LOW(STREAM)\n        LDI HIGH(L0MAP)');
  for (const n of ['drift.asm', 'walker.asm', 'tiletext.asm', 'ex5-glint.asm', 'ex7-parallax.asm']) {
    for (const b of [floort, floorm, setup, load]) assert.ok(src(n).includes(b), n);
  }
  const clear = block(src('walker.asm'), '; CLEARL1:', 'BNZ CL1\n        SEP R5');
  for (const n of ['tiletext.asm', 'ex6-font1.asm']) assert.ok(src(n).includes(clear), n);
  const l1on = block(src('walker.asm'), 'L1ON:', '.db 0xFF');
  assert.ok(src('tiletext.asm').includes(l1on));
});

test('drift.asm is floor.asm with its IDL replaced by the scroll loop, and WAITVB added', () => {
  const d = src('drift.asm'), f = src('floor.asm');
  const loop = block(d, '        LDI 0                   ; R7.0 counts frames', '        BR DR1\n');
  const back = d.replace(loop, 'DONE:   IDL\n').replace(lib('waitvb').replace(/\n$/, '') + '\n\n', '');
  assert.equal(back.split('\n').slice(3).join('\n'), f.split('\n').slice(3).join('\n'));
});

test('floor.asm: 160 bytes of tiles and 128 of map draw every pixel; the picture repeats every 64 pixels', () => {
  const e = elf(src('floor.asm'));
  assert.equal(e.out.size, 496);
  assert.equal(160 + 128, 288); assert.equal(640 * 480, 307_200);
  assert.equal(640 / 32, 20); assert.equal(480 / 32, 15); assert.equal(640 / 64, 10); assert.equal(480 / 64, 7.5);
  assert.equal(it(e, 'MAIN', 'DONE'), 807);
  assert.ok(807 < FRAME_IT / 2);
  e.run({ frames: 2 });
  assert.equal(e.sym('NTILES') * 32, 160);
  assert.deepEqual(vr(e, TILES, 160), e.peek('FLOORT', 160));
  assert.deepEqual(vr(e, L0MAP, 128), e.peek('FLOORM', 128));
  assert.deepEqual(vr(e, TILES, 32), new Array(32).fill(0));          // tile 0 blank
  for (let v = 0; v < 16; v++) assert.deepEqual(pal(e, 232 + v), [8 + 10 * v, 8 + 10 * v, 8 + 10 * v]);
  assert.equal(e.active(0x30), 0x0B);
  assert.equal(e.active(0x40), 0x00);
  const f = e.render();
  for (let y = 0; y < 480; y++) for (let x = 0; x < 640; x++) {
    const i = (y * 640 + x) * 4, c = tilePixel(e.vram, FLOOR, x, y).index;
    assert.deepEqual([f[i], f[i + 1], f[i + 2]], pal(e, c), `${x},${y}`);
    if (x >= 64) assert.equal(f[i], f[i - 64 * 4]);
    if (y >= 64) assert.equal(f[i], f[i - 64 * 640 * 4]);
  }
  // a stone: 32 x 32 pixels; mortar 0 at its edge, highlight A inside it
  assert.equal(tilePixel(e.vram, FLOOR, 0, 0).v, 0);
  assert.equal(tilePixel(e.vram, FLOOR, 1, 1).v, 10);
  assert.equal(tilePixel(e.vram, FLOOR, 31, 31).v, 0);
  assert.equal(tilePixel(e.vram, FLOOR, 30, 30).v, 10);
  assert.equal(tilePixel(e.vram, FLOOR, 17, 33).v, 10);     // map rows 4-7: the stones move by 16 pixels
  assert.equal(tilePixel(e.vram, FLOOR, 16, 33).v, 0);
  assert.equal(tilePixel(e.vram, FLOOR, 15, 33).v, 0);
  // every map row repeats after 4 entries, so a 4 x 8 map (64 bytes) would draw the same floor
  const m = e.peek('FLOORM', 128);
  for (let r = 0; r < 8; r++) for (let k = 0; k < 8; k++) assert.equal(m[r * 16 + k], m[r * 16 + 8 + k]);
  assert.equal(4 * 8 * 2, 64);
  // 640 x 480 at 4 bpp as a bitmap would be 153,600 bytes
  assert.equal(640 * 480 / 2, 153_600);
});

test('drift.asm: SCROLL_X = the count, SCROLL_Y = half; 55 instruction times a frame; no jump at the wrap', () => {
  const e = elf(src('drift.asm'));
  e.run({ frames: 3 });
  const w = e.work({ waitFrom: 'WAITVB', waitTo: 'BWAIT', frames: 300 });
  assert.ok(w.every(x => x === 55), String([...new Set(w)]));
  assert.ok((55 / FRAME_IT * 100).toFixed(1) === '2.9');
  const l = elf(src('drift.asm')); l.run({ frames: 3 });
  assert.equal(it(l, l.sym('DR1') + 3, 'DR1'), 23);          // INC R7 to BR DR1; the other 32 are the call
  let px = e.active(0x39), py = e.active(0x3B);
  for (let f = 0; f < 600; f++) {
    e.run({ frames: 1 });
    const sx = e.active(0x39) | (e.active(0x3A) << 8), sy = e.active(0x3B) | (e.active(0x3C) << 8);
    assert.equal(sx, e.reg(0x39));               // at the blank: the bytes written after the last one
    assert.equal(sy, sx >> 1);
    assert.equal(((sx - px) % 64 + 64) % 64, 1);
    assert.ok([0, 1].includes(((sy - py) % 64 + 64) % 64));
    px = sx; py = sy;
    if (f === 300) {                             // and once WAITVB returns, the next count is written
      e.untilPC('DR1');
      assert.equal(e.reg(0x39), sx + 1 & 255);
      assert.equal(e.active(0x39), sx);
    }
  }
  // the picture is the floor moved by the scroll
  const f = e.render(), sx = e.active(0x39), sy = e.active(0x3B);
  for (const [x, y] of [[0, 0], [100, 37], [639, 479], [321, 250]]) {
    const i = (y * 640 + x) * 4;
    assert.deepEqual([f[i], f[i + 1], f[i + 2]], pal(e, tilePixel(e.vram, FLOOR, x + sx, y + sy).index));
  }
  assert.deepEqual(vr(e, L0MAP, 128), e.peek('FLOORM', 128));
  assert.deepEqual(vr(e, TILES, 160), e.peek('FLOORT', 160));
});

test('banks.asm: 300 balls in 16 banks; a key recolors its bank by 9 palette bytes, nothing else', () => {
  const e = elf(src('banks.asm'));
  assert.equal(it(e, 'MAIN', 'BK4'), 7235);
  e.run({ frames: 3 });
  const H = e.sym('HUES');
  const hue = h => e.peek(H + 9 * h, 9);
  const bankColors = k => [...pal(e, 16 * k + 1), ...pal(e, 16 * k + 2), ...pal(e, 16 * k + 3)];
  for (let k = 0; k < 16; k++) assert.deepEqual(bankColors(k), hue(k));
  for (let r = 0; r < 15; r++) for (let c = 0; c < 20; c++)
    assert.deepEqual(vr(e, L0MAP + 40 * r + 2 * c, 2), [1, ((r + c) & 15) << 4]);
  assert.equal(20 * 15, 300);
  assert.equal(e.sym('HUES') & 0xFF, 0);
  // the middle of the ball at row r, column c: tile pixel (4, 4), value 2, at x4
  const mid = (f, r, c) => { const i = ((r * 32 + 18) * 640 + c * 32 + 18) * 4; return [f[i], f[i + 1], f[i + 2]]; };
  const map0 = vr(e, L0MAP, 600), tiles0 = vr(e, TILES, 64);
  let f0 = e.render();
  assert.deepEqual(mid(f0, 0, 3), hue(3).slice(3, 6));
  assert.deepEqual(mid(f0, 2, 1), hue(3).slice(3, 6));
  e.key(3);
  const t = it(e, e.sym('BK5') + 2, 'BK4');
  assert.equal(t, 96);
  e.run({ frames: 2 });
  assert.deepEqual(bankColors(3), hue(10));
  for (let k = 0; k < 16; k++) if (k !== 3) assert.deepEqual(bankColors(k), hue(k));
  const f1 = e.render();
  for (let r = 0; r < 15; r++) for (let c = 0; c < 20; c++) {
    const b = (r + c) & 15;
    assert.deepEqual(mid(f1, r, c), b === 3 ? hue(10).slice(3, 6) : mid(f0, r, c), `${r},${c}`);
  }
  assert.deepEqual(vr(e, L0MAP, 600), map0);
  assert.deepEqual(vr(e, TILES, 64), tiles0);
  e.keys('3');                                    // 0x03 -> 0x33: seen, hue 10 + 7 = 17 = hue 1
  assert.deepEqual(bankColors(3), hue(1));
  e.keys('3');                                    // 0x33 again: invisible
  assert.deepEqual(bankColors(3), hue(1));
  // a key 0 first of all is invisible too: the byte stays 0x00
  const z = elf(src('banks.asm')); z.run({ frames: 3 }); z.keys('0');
  assert.deepEqual([...pal(z, 1), ...pal(z, 2), ...pal(z, 3)], z.peek(z.sym('HUES'), 9));
  // seven hues on, 16 presses visit every hue and come back
  const g = elf(src('banks.asm')); g.run({ frames: 3 });
  const seen = new Set();
  for (let i = 0; i < 32; i++) { g.keys(i % 2 ? '7' : '5'); if (i % 2 === 0) seen.add(g.peek(g.sym('HUEOF') + 5)); }
  assert.equal(seen.size, 16);
  assert.equal(g.peek(g.sym('HUEOF') + 5), 45);
  // the ball's colors: 0 transparent (the black backdrop), 1-3 from the bank
  assert.deepEqual(mid(f0, 0, 0), hue(0).slice(3, 6));
  const i = (0 * 640 + 0) * 4;
  assert.deepEqual([f0[i], f0[i + 1], f0[i + 2]], [0, 0, 0]);
  assert.equal(e.active(0x0E), 0);
});

test('walker.asm: the figure moves a tile a step, turns by flips, and leaves the floor showing', () => {
  const e = elf(src('walker.asm'));
  const tc = it(e, 'CLEARL1', after(e, 'CLEARL1', 'INIT'), { frames: 100 });
  assert.equal(tc, 26_500);
  assert.equal((26_500 / 111_861).toFixed(2), '0.24');
  e.untilPC('WK2', { frames: 100 });
  e.run({ frames: 2 });
  const at = (r, c) => L1MAP + 160 * r + 2 * c;
  const fig = (r, c) => [...vr(e, at(r, c), 4), ...vr(e, at(r + 1, c), 4)];
  const R = [5, 0x10, 6, 0x10, 7, 0x10, 8, 0x10], L = [6, 0x14, 5, 0x14, 8, 0x14, 7, 0x14];
  const onlyFigure = () => { let n = 0; for (let a = L1MAP; a < L1MAP + 9600; a++) if (e.vram[a]) n++; return n; };
  assert.deepEqual(fig(28, 38), R);
  assert.equal(onlyFigure(), 8);
  assert.equal(at(28, 38), 0x51CC);
  // the figure's pixels: 16 x 16 at (304, 224); where its tiles are 0 the floor shows
  const block16 = (f, x0, y0) => { const o = []; for (let y = 0; y < 16; y++) for (let x = 0; x < 16; x++) { const i = ((y0 + y) * 640 + x0 + x) * 4; o.push(f[i] << 16 | f[i + 1] << 8 | f[i + 2]); } return o; };
  const fr = e.render();
  const right = block16(fr, 304, 224);
  const floorAt = (x, y) => { const p = pal(e, tilePixel(e.vram, FLOOR, x, y).index); return p[0] << 16 | p[1] << 8 | p[2]; };
  assert.equal(right[0], floorAt(304, 224));              // the top left pixel is transparent
  e.key(6);
  assert.ok(e.untilPC('WK3'));
  { // a step: 360 instruction times, 36 OUTs to the card (20 of them selects and addresses)
    const t0 = e.mc; let outs = 0, addr = 0;
    e.step();
    while (e.pc !== e.sym('WK2')) {
      const op = e.mem[e.pc];
      if (op === 0x62 || op === 0x63) { outs++; if (e.pc >= e.sym('SETADDR') && e.pc < e.sym('STREAM')) addr++; }
      e.step();
    }
    assert.equal((e.mc - t0) / 2, 360);
    assert.equal(outs, 36);
    assert.equal(addr, 20);
  }
  e.run({ frames: 2 });
  assert.deepEqual(fig(28, 39), R);
  assert.equal(onlyFigure(), 8);
  e.key(4);                                               // 0x64: turn left, a column left
  e.run({ frames: 2 });
  assert.deepEqual(fig(28, 38), L);
  assert.equal(onlyFigure(), 8);
  const left = block16(e.render(), 304, 224);
  // facing left is facing right mirrored, pixel for pixel (the floor aside)
  const opaque = new Set(); for (let i = 0; i < 256; i++) if (right[i] !== floorAt(304 + (i & 15), 224 + (i >> 4))) opaque.add(i);
  for (const i of opaque) { const x = i & 15, y = i >> 4; assert.equal(left[y * 16 + 15 - x], right[i]); }
  assert.ok(opaque.size > 100);
  // 9 up, then 5 again and again: the third press of 9 alone would not show
  e.keys('9');
  assert.deepEqual(fig(27, 38), L);
  e.keys('9');            // 0x99: up again
  assert.deepEqual(fig(26, 38), L);
  e.keys('9');            // 0x99 still: nothing
  assert.deepEqual(fig(26, 38), L);
  for (let i = 0; i < 40; i++) e.keys(i % 2 ? '9' : '5');   // 5 9 5 9 ...: every press a step up
  assert.deepEqual(fig(0, 38), L);                     // and it stops at row 0
  assert.equal(onlyFigure(), 8);
  e.keys('1'); assert.deepEqual(fig(1, 38), L);
  for (let i = 0; i < 80; i++) e.keys(i % 2 ? '5' : '6');   // right to the edge, facing right
  assert.deepEqual(fig(1, 78), R);
  for (let i = 0; i < 70; i++) e.keys(i % 2 ? '5' : '1');
  assert.deepEqual(fig(58, 78), R);
  assert.equal(onlyFigure(), 8);
  assert.deepEqual(pal(e, 19), [0xF0, 0xC0, 0x90]);       // bank 1, value 3: skin
  e.untilPC('WK2');
  assert.equal(e.r(2), 0x7FFF);
});

test('ex. 4: flipping the tiles without swapping the columns splits the figure', () => {
  const s = src('walker.asm').replace('FACEL:  .db 0x06, 0x14, 0x05, 0x14, 0x08, 0x14, 0x07, 0x14', 'FACEL:  .db 0x05, 0x14, 0x06, 0x14, 0x07, 0x14, 0x08, 0x14');
  const good = elf(src('walker.asm')), bad = elf(s);
  for (const e of [good, bad]) { e.untilPC('WK2', { frames: 100 }); e.run({ frames: 2 }); e.keys('4'); }
  const L1 = { base: L1MAP, pattern: TILES, stride: 160, rows: 60 };
  const v = (e, x, y) => tilePixel(e.vram, L1, x, y).v;
  // the bad one's left 8 columns are the good one's right 8, and the other way round
  let differ = 0;
  for (let y = 224; y < 240; y++) for (let x = 0; x < 8; x++) {
    assert.equal(v(bad, 296 + x, y), v(good, 304 + x, y)); assert.equal(v(bad, 304 + x, y), v(good, 296 + x, y));
    if (v(bad, 296 + x, y) !== v(good, 296 + x, y)) differ++;
  }
  assert.ok(differ > 30);
});

test('tiletext.asm: glyphs 32-95 read from VRAM, widened to 4 bpp; four lines in four banks', () => {
  const e = elf(src('tiletext.asm'));
  assert.equal(it(e, 'GLYPHS', 'WIDEN', { frames: 100 }), 5197);
  const w = it(e, 'WIDEN', after(e, 'CLEARL1', 'WIDEN') - 3, { frames: 100 });
  assert.equal(w, 20_498);
  assert.equal((w / 1024).toFixed(1), '20.0');
  assert.equal((5197 / 1024).toFixed(1), '5.1');
  const e2 = elf(src('tiletext.asm'));
  const t = it(e2, 'MAIN', 'DONE', { frames: 100 });
  assert.equal(t, 56_225);
  assert.equal((t / 111_861).toFixed(1), '0.5');
  assert.equal(Math.round(t / FRAME_IT), 30);
  const e3 = elf(src('tiletext.asm'));
  assert.equal(it(e3, 'TEXTS', after(e3, 'TEXTS', 'WIDEN'), { frames: 100 }), 3011);
  e2.run({ frames: 2 });
  // the tiles: a set bit of the font is a pixel of value 15
  for (let c = 32; c < 96; c++) for (let half = 0; half < 2; half++) for (let row = 0; row < 8; row++) {
    const g = FONT16[16 * c + 8 * half + row], a = TILES + 32 * (2 * c + half) + 4 * row;
    const want = [0, 1, 2, 3].map(k => ((g >> (7 - 2 * k)) & 1 ? 0xF0 : 0) | ((g >> (6 - 2 * k)) & 1 ? 0x0F : 0));
    assert.deepEqual(vr(e2, a, 4), want, `glyph ${c}`);
  }
  assert.equal(64 * 32, 2048); assert.equal(128 * 32, 4096);
  // the map: line 1 at row 8, column 29, tiles 2c over 2c + 1, bank 0
  const msg = 'TILES, MAPS AND LAYERS';
  for (let i = 0; i < msg.length; i++) {
    const c = msg.charCodeAt(i);
    assert.deepEqual(vr(e2, L1MAP + 160 * 8 + 2 * (29 + i), 2), [2 * c, 0x00]);
    assert.deepEqual(vr(e2, L1MAP + 160 * 9 + 2 * (29 + i), 2), [2 * c + 1, 0x00]);
  }
  assert.equal(e2.screenText(24, 24, 31, { base: L1MAP }).length, 31);
  const banks = [[0, [0xFF, 0xFF, 0xFF]], [13, [0xFF, 0xD7, 0xAF]], [11, [0xD7, 0xFF, 0x5F]], [15, [0xEE, 0xEE, 0xEE]]];
  for (const [b, rgb] of banks) assert.deepEqual(pal(e2, 16 * b + 15), rgb);
  // the screen: every pixel of the first line is the glyph's ink or the floor
  const f = e2.render();
  for (let i = 0; i < msg.length; i++) for (let y = 0; y < 16; y++) for (let x = 0; x < 8; x++) {
    const sx = 8 * (29 + i) + x, sy = 64 + y, p = (sy * 640 + sx) * 4;
    const ink = (FONT16[16 * msg.charCodeAt(i) + y] >> (7 - x)) & 1;
    const want = ink ? [255, 255, 255] : pal(e2, tilePixel(e2.vram, FLOOR, sx, sy).index);
    assert.deepEqual([f[p], f[p + 1], f[p + 2]], want);
  }
  assert.equal(e2.peek('EXPAND', 32).length, 32);
  assert.equal(e2.sym('EXPAND') & 0xFF, 0);
  assert.deepEqual(e2.peek(e2.sym('EXPAND') + 2 * 0b1010, 2), [0xF0, 0xF0]);
  assert.equal(e2.r(2), 0x7FFF);
  // the whole font at 4 bpp would be 256 x 64 bytes; the other 192 glyphs three times the widening
  assert.equal(256 * 64, 16_384); assert.equal(192 / 64, 3);
  assert.equal((3 * 20_498 / 111_861).toFixed(2), '0.55');
  assert.equal(TILES + 64 * 32, 0x10800); assert.equal(TILES + 64 * 32 + 4096 - 1, 0x117FF);
  assert.equal(e2.peek('EXPAND', 32).length, 32);
});

test('tiles.py on the page prints the figure tiles in walker.asm', { skip: !existsSync(page) }, () => {
  const py = listings(S).find(l => l.kind === 'other' && l.text.startsWith('# tiles.py'));
  assert.ok(py, 'tiles.py is on the page');
  const d = mkdtempSync(join(tmpdir(), 'ch15-'));
  writeFileSync(join(d, 'tiles.py'), py.text + '\n');
  const out = execFileSync('python3', ['-I', join(d, 'tiles.py')], { encoding: 'utf8' }).replace(/\n$/, '');
  assert.equal(out.split('\n').length, 32);
  assert.ok(src('walker.asm').includes('; tiles 5-8: the figure facing right, as tiles.py prints them\n' + out + '\n'));
});

test('ex5-glint.asm: tile 4 changes every 16 frames, everywhere at once; the map never', () => {
  const e = elf(src('ex5-glint.asm'));
  e.run({ frames: 3 });
  const A = e.peek(e.sym('FLOORT') + 128, 32), B = e.peek('GLINT', 32);
  const seen = [];
  for (let f = 0; f < 64; f++) { e.run({ frames: 1 }); seen.push(vr(e, TILES + 128, 32).join() === A.join() ? 'A' : vr(e, TILES + 128, 32).join() === B.join() ? 'B' : '?'); }
  assert.ok(!seen.includes('?'));
  const runs = seen.join('').match(/A+|B+/g);
  assert.ok(runs.slice(1, -1).every(r => r.length === 16), seen.join(''));
  assert.deepEqual(vr(e, L0MAP, 128), e.peek('FLOORM', 128));
  const e2 = elf(src('ex5-glint.asm')); e2.run({ frames: 3 });
  const w = e2.work({ waitFrom: 'WAITVB', waitTo: 'BWAIT', frames: 64 });
  assert.deepEqual([...new Set(w)].sort((a, b) => a - b), [36, 194, 198]);
  assert.equal(w.filter(x => x > 36).length, 4);
  // every stone's inside changes at once: two stones far apart, the same tile pixel
  const lit = (e, x, y) => tilePixel(e.vram, FLOOR, x, y).v;
  const g = elf(src('ex5-glint.asm')); g.run({ frames: 3 });
  g.until(x => vr(x, TILES + 128, 32).join() === B.join(), { frames: 40 });
  // tile 4 is at map (1, 1); its pixel (5, 1) is the lit speck 0xC
  assert.equal(lit(g, 8 + 5, 8 + 1), 12);
  assert.equal(lit(g, 64 * 7 + 8 + 5, 64 * 5 + 8 + 1), 12);
});

test('ex6-font1.asm: a 1 bpp tile layer over the font shows any code, lower case and CP437 too', () => {
  const e = elf(src('ex6-font1.asm'));
  assert.ok(e.untilIdle({ frames: 100 }));
  e.run({ frames: 2 });
  assert.deepEqual(Array.from(FONT16.subarray(0, 8)), new Array(8).fill(0));   // tile 0 is blank
  assert.equal(e.active(0x45) | e.active(0x46) << 8, 0x03F0);
  const f = e.render();
  const check = (codes, row, col, rgb) => codes.forEach((c, i) => {
    for (let y = 0; y < 16; y++) for (let x = 0; x < 8; x++) {
      const sx = 8 * (col + i) + x, sy = 8 * row + y, p = (sy * 640 + sx) * 4;
      const ink = (FONT16[16 * c + y] >> (7 - x)) & 1;
      assert.deepEqual([f[p], f[p + 1], f[p + 2]], ink ? rgb : [0, 0, 0xEE], `code ${c}`);
    }
  });
  check([...'Lower case too: tile 2c is the top of glyph c.'].map(c => c.charCodeAt(0)), 20, 18, [255, 255, 255]);
  check([0xB0, 0xB1, 0xB2, 0xDB, 0x20, 1, 2, 3, 4, 5, 6, 0x20, 0xC9, 0xCD, 0xCB, 0xCD, 0xBB], 24, 18, [255, 255, 0]);
  assert.deepEqual(vr(e, L1MAP + 160 * 24 + 2 * 18, 2), [0x60, 0x51]);   // 0xB0: tile 0x160, bank 5
  assert.deepEqual(pal(e, 15), [255, 255, 255]); assert.deepEqual(pal(e, 11), [255, 255, 0]);
});

test('ex7-parallax.asm: the posts move two pixels a frame, the floor one; 59 instruction times a frame', () => {
  const e = elf(src('ex7-parallax.asm'));
  e.run({ frames: 3 });
  const w = e.work({ waitFrom: 'WAITVB', waitTo: 'BWAIT', frames: 300 });
  assert.ok(w.every(x => x === 59), String([...new Set(w)]));
  for (let f = 0; f < 300; f++) {
    e.run({ frames: 1 });
    const a = e.active(0x39), b = e.active(0x49);
    assert.equal(b, (2 * a) & 255);
    assert.equal(e.active(0x3A), 0); assert.equal(e.active(0x4A), 0);
  }
  // the post: one map row, repeated down the screen; at x = 64 k - SCROLL_X (mod 64)
  const fr = e.render(), s1 = e.active(0x49);
  const post = x => { const p = ((200 * 640) + x) * 4; return fr[p] === 0xFF && fr[p + 1] === 0x87; };
  const xs = []; for (let x = 0; x < 640; x++) if (post(x)) xs.push(x);
  assert.equal(xs.length, 10 * 6);                         // 6 pixels of 8 have color
  assert.equal((xs[0] + s1) % 64, 1);
  for (let y = 0; y < 480; y += 37) { const p = (y * 640 + xs[0]) * 4; assert.equal(fr[p], 0xFF); }
  assert.deepEqual([pal(e, 13 * 16 + 1), pal(e, 13 * 16 + 2), pal(e, 13 * 16 + 3)], [[0xFF, 0x87, 0x5F], [0xFF, 0x87, 0x87], [0xFF, 0x87, 0xAF]]);
});

test('the exercises\' arithmetic', () => {
  // 1: tile 0x12D, both flips, bank 6
  const w = 0x12D | 0x400 | 0x800 | 6 << 12;
  assert.equal(w, 0x6D2D);
  assert.equal(0x12D * 32, 0x25A0);
  // 2: an 80 x 60 map, and how long CLEARL1's 9,600 bytes take
  assert.equal(80 * 60 * 2, 9600);
  assert.equal((26_500 / FRAME_IT).toFixed(1), '14.2');
  assert.equal(9600 * 2, 19_200);
  // 3: a map 80 pixels wide with an 8-bit count: 255 mod 80 = 15, then 0
  assert.equal(255 % 80, 15); assert.equal(256 % 80, 16);
  assert.equal(256 % 64, 0);
  const fps = 25_175_000 / (800 * 525);
  assert.equal((256 / fps).toFixed(1), '4.3');
  assert.equal(65536 % 80, 16); assert.equal(Math.round(65536 / fps / 60), 18);
  // 1: the pattern of 0x12D and its last byte
  assert.equal(0x10000 + 0x12D * 32, 0x125A0); assert.equal(0x125A0 + 31, 0x125BF);
  assert.equal(153_600 / 9600, 16);
  // the opening: the screen at 4 bpp by STREAM, 13 instruction times per 8 bytes
  assert.equal(153_600 / 8 * 13, 249_600); assert.equal((249_600 / 111_861).toFixed(2), '2.23');
  assert.equal(160 * 120, 19_200);
  assert.equal(1024 * 32, 32 * 1024);
});

test('the page: listings match the example files', { skip: !existsSync(page) }, () => {
  const n = checkListings(S);
  assert.ok(n >= 10);
  const html = readFileSync(page, 'utf8');
  for (const f of examples(S)) assert.ok(html.includes(`data-file="${f}"`), `${f} is not on the page`);
});
