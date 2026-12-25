// Chapter 16, The blitter and the window: every program on the model,
// and every claim and number the page makes about them.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { existsSync } from 'node:fs';
import { join } from 'node:path';
import { elf, example, examples, build, checkListings, listings, assertLib, BOOK, FRAME_IT } from './harness.mjs';

const S = 'ch16-blitter';
const src = n => example(S, n);
const LIBS = {
  'firstblit.asm': ['card', 'scrt', 'wregs', 'waitvb'],
  'clearcost.asm': ['card', 'scrt', 'wregs', 'vram', 'waitvb'],
  'cells.asm': ['card', 'scrt', 'wregs', 'vram', 'waitvb'],
  'paint.asm': ['card', 'scrt', 'wregs', 'vram', 'waitvb', 'keyed'],
  'iris.asm': ['card', 'scrt', 'wregs', 'vram', 'waitvb'],
  'stamp.asm': ['card', 'scrt', 'wregs', 'vram', 'waitvb'],
  'ex5-shift.asm': ['card', 'scrt', 'wregs', 'vram', 'waitvb'],
  'ex6-wipe.asm': ['card', 'scrt', 'wregs', 'vram', 'waitvb'],
};
const MAP = 0x04000, GRID = 0x7000;
// The metacell library as cells.asm has it: floor, wall, gem, cursor
const META = [[0, 0, 0, 0, 0, 0, 0, 0], [1, 0, 1, 0, 1, 0, 1, 0],
  [2, 0, 2, 4, 2, 8, 2, 12], [3, 0, 3, 4, 3, 8, 3, 12]];
const GEMS = [[5, 8], [5, 31], [12, 19], [20, 6], [22, 30], [24, 15]];
const mapBytes = e => Array.from(e.vram.subarray(MAP, MAP + 9600));
// The eight map bytes of cell (r, c): two rows of four, 160 apart
const cellAt = (e, r, c) => {
  const a = MAP + 320 * r + 4 * c;
  return [...e.vram.subarray(a, a + 4), ...e.vram.subarray(a + 160, a + 164)];
};
// The map cells.asm should leave: types by cell
function fieldTypes() {
  const t = Array.from({ length: 30 }, (_, r) => Array.from({ length: 40 }, (_, c) =>
    (r === 0 || r === 29 || c === 0 || c === 39) ? 1 : 0));
  for (const [r, c] of GEMS) t[r][c] = 2;
  return t;
}
const mapOf = types => {
  const m = new Array(9600).fill(0);
  types.forEach((row, r) => row.forEach((t, c) => META[t].forEach((b, i) =>
    { m[320 * r + 160 * (i >> 2) + 4 * c + (i & 3)] = b; })));
  return m;
};
const win = e => [0, 1, 2, 3].map(i => e.active(0x28 + 2 * i) | e.active(0x29 + 2 * i) << 8);
const scroll = e => [e.active(0x49) | e.active(0x4A) << 8, e.active(0x4B) | e.active(0x4C) << 8];
const it = (name, a, b, frames = 600) => elf(src(name)).cyclesBetween(a, b, { frames }) / 2;
// Text between two lines of a file (for "copied unchanged" checks)
const block = (s, from, to) => { const a = s.indexOf(from); assert.ok(a >= 0, from); return s.slice(a, s.indexOf(to, a) + to.length); };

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

test('DRAWC, INIT, BORDER and the cell data are the same in every program that has them', () => {
  const c = src('cells.asm');
  const parts = [block(c, '; DRAWC:', 'SEX R2\n        SEP R5\n'), block(c, '; INIT:', 'SEP R5\n'),
    block(c, '; BORDER:', 'SEP R5\n'), block(c, '; The four tiles', 'METAREGS:\n        .db BLT_W, 4, 4, 0, 2, 0                ; a metacell: 4 bytes, 2 rows\n        .db 0xFF')];
  const gems = block(c, '        LDI HIGH(GEMS)', '        BR CE1\n');
  for (const n of ['clearcost.asm', 'paint.asm', 'iris.asm', 'ex5-shift.asm', 'ex6-wipe.asm']) {
    const s = src(n);
    const has = n === 'clearcost.asm' ? [1, 3] : n === 'paint.asm' ? [0, 1, 3] : [0, 1, 2, 3];
    for (const i of has) assert.ok(s.includes(parts[i]), `${n}: part ${i}`);
    if (!/clearcost|paint/.test(n)) assert.ok(s.includes(gems), n);
    assert.ok(s.includes(c.split('\n').filter(l => /^(MAP|LIBRARY|TILES|FLOOR|WALL|GEM|CURSOR) /.test(l)).join('\n')), n);
  }
  // WAITIN is the same in the programs that have it
  const wi = block(src('clearcost.asm'), '; WAITIN:', 'SEP R5\n');
  assert.ok(src('iris.asm').includes(wi));
});

test('firstblit.asm: a green block of 0x20s, and row 0 recolored through every other byte', () => {
  const e = elf(src('firstblit.asm'));
  assert.ok(e.untilIdle());
  const v = e.vram;
  for (let r = 0; r < 30; r++) for (let b = 0; b < 160; b++) {
    const a = r * 160 + b;
    let want;
    if (r >= 8 && r < 18 && b >= 40 && b < 80) want = 0x20;
    else if (r === 0 && (b & 1)) want = 0x1B;
    else if (b & 1) want = 0x47;
    else want = r === 0 && b < 42 ? 'COSMAC VDP v0.2  256K'.padEnd(21).charCodeAt(b >> 1) : 0x20;
    assert.equal(v[a], want, `row ${r} byte ${b}`);
  }
  assert.equal(e.screenText(0, 0, 21), 'COSMAC VDP v0.2  256K');
  assert.equal(8 * 160 + 2 * 20, 1320);
  e.run({ frames: 1 });
  assert.deepEqual(e.pixel(20 * 8 + 3, 8 * 16 + 5), [0, 0xCD, 0]);        // green 2, inside the block
  assert.deepEqual(e.pixel(39 * 8 + 7, 17 * 16 + 15), [0, 0xCD, 0]);
  assert.deepEqual(e.pixel(40 * 8, 8 * 16), [0, 0, 0xEE]);               // blue 4, outside it
  assert.deepEqual(e.pixel(79 * 8 + 3, 5), [0xCD, 0, 0]);                // row 0's background: red 1
});

test('clearcost.asm: STREAM takes 18,301 instruction times, 9.8 frames; the fill 92', () => {
  const e = elf(src('clearcost.asm'));
  const stream = e.cyclesBetween('SCLEAR', 'SDONE', { frames: 100 }) / 2;
  assert.equal(stream, 18_301);
  assert.equal((stream / FRAME_IT).toFixed(1), '9.8');
  for (let r = 0; r < 60; r++) for (let c = 0; c < 80; c++) {
    assert.equal(e.vram[MAP + r * 160 + c * 2], 1);
    assert.equal(e.vram[MAP + r * 160 + c * 2 + 1], 0);
  }
  // 13 instruction times per 8 bytes inside STREAM: 1,200 groups of 8;
  // each row 44 more (2,640 in all), and 61 before the first row
  assert.equal(9600 / 8 * 13, 15_600);
  const r = elf(src('clearcost.asm'));
  assert.equal(r.cyclesBetween('SCLEAR', 'CC3', { frames: 30 }) / 2, 61);
  assert.equal(r.cyclesBetween('CC3', 'CC3', { frames: 2 }) / 2, 20 * 13 + 44);
  assert.equal(15_600 + 60 * 44 + 61, stream);
  e.holdIN(true); e.run({ frames: 3 }); e.holdIN(false);
  const fill = e.cyclesBetween('FCLEAR', 'FDONE', { frames: 10 }) / 2;
  assert.equal(fill, 92);
  assert.ok(mapBytes(e).every(b => b === 0));
  assert.equal(Math.round(stream / fill), 199);
  // and the bricks come back on the next IN
  e.holdIN(true); e.run({ frames: 3 }); e.holdIN(false);
  e.untilPC('SDONE', { frames: 30 });
  assert.ok(mapBytes(e).every((b, i) => b === (i & 1 ? 0 : 1)));
  // halfway through, the top of the map is bricks and the bottom still floor
  const h = elf(src('clearcost.asm'));
  h.untilPC('SCLEAR', { frames: 30 });
  h.run({ it: 9000 });
  assert.equal(h.vram[MAP + 2], 1);
  assert.equal(h.vram[MAP + 9598], 0);
});

test('cells.asm: the field, every byte of the map; DRAWC costs 89 with its call, the field 14,309', () => {
  const e = elf(src('cells.asm'));
  assert.ok(e.untilIdle({ frames: 60 }));
  const t = fieldTypes(); t[15][20] = 3;
  assert.deepEqual(mapBytes(e), mapOf(t));
  // cells: 136 of wall, 6 gems, the cursor
  assert.equal(2 * 40 + 2 * 28, 136);
  assert.equal(it('cells.asm', 'CE2', 'DONE'), 89 + 5);       // five LDI/PHI/PLO before the call
  assert.equal(it('cells.asm', 'MAIN', 'DONE'), 14_309);
  assert.equal((14_309 / FRAME_IT).toFixed(1), '7.7');
  // the library, the tiles, the layer
  assert.deepEqual(Array.from(e.vram.subarray(0x09000, 0x09020)), META.flat());
  e.run({ frames: 2 });
  assert.equal(e.active(0x40), 0x0B);
  assert.equal(e.active(0x45) | e.active(0x46) << 8, 0x0100);
  assert.equal(e.reg(0x66), 4); assert.equal(e.reg(0x68), 2);
  assert.equal(e.reg(0x6A), 4); assert.equal(e.reg(0x6C), 160);
  // a wall cell is red brick, a floor cell black with a grey dot at (3, 3) of each tile
  assert.deepEqual(e.pixel(1, 1), [0xCD, 0, 0]);
  assert.deepEqual(e.pixel(0, 0), [0x7F, 0x7F, 0x7F]);
  assert.deepEqual(e.pixel(16 * 3 + 3, 16 * 3 + 3), [0x7F, 0x7F, 0x7F]);
  assert.deepEqual(e.pixel(16 * 3 + 4, 16 * 3 + 3), [0, 0, 0]);
  // the gem at (12, 19): white ring, symmetric under the flips
  const g = (x, y) => e.pixel(19 * 16 + x, 12 * 16 + y);
  for (let y = 0; y < 16; y++) for (let x = 0; x < 16; x++) {
    assert.deepEqual(g(x, y), g(15 - x, y));
    assert.deepEqual(g(x, y), g(x, 15 - y));
  }
  assert.deepEqual(g(7, 7), [0, 0xFF, 0xFF]);
  assert.deepEqual(g(0, 0), [0, 0, 0]);
  // the low byte of 64 (row mod 4) + 4 column can carry: row 3, column 39
  assert.ok(64 * 3 + 4 * 39 > 255);
});

test('DRAWC: every row and column lands at MAP + 320 row + 4 column', () => {
  const e = elf(src('cells.asm'));
  assert.ok(e.untilIdle({ frames: 60 }));
  for (let r = 0; r < 30; r++) for (let c = 0; c < 40; c++) {
    e.vram.fill(0, MAP, MAP + 9600);
    e.cpu.r[7] = r << 8 | c;
    e.cpu.d = 2;
    e.cpu.r[5] = e.sym('DONE');             // its SEP R5 lands on the IDL
    e.cpu.r[3] = e.sym('DRAWC'); e.cpu.p = 3; e.cpu.idle = false;
    assert.ok(e.untilIdle({ frames: 2 }));
    const nz = mapBytes(e).filter(b => b);
    assert.deepEqual(cellAt(e, r, c), META[2], `${r}, ${c}`);
    assert.equal(nz.length, 7);
  }
});

test('paint.asm: keys, IN and the grid; the map always agrees with the grid', () => {
  const e = elf(src('paint.asm'));
  e.run({ frames: 30 });
  assert.equal(e.hex, 0x10);                      // wall chosen, floor under the cursor
  const agree = () => {
    let bad = 0;
    const cur = [e.r(8) >> 8, e.r(8) & 0xFF];
    for (let r = 0; r < 30; r++) for (let c = 0; c < 40; c++) {
      const t = e.peek(GRID + 64 * r + c);
      const m = cellAt(e, r, c).join();
      if (r === cur[0] && c === cur[1]) { if (m !== META[t].join() && m !== META[3].join()) bad++; }
      else if (m !== META[t].join()) bad++;
    }
    return bad;
  };
  assert.equal(agree(), 0);
  e.keys('E');                                    // gem
  assert.equal(e.hex, 0x20);
  e.pressIN();
  assert.equal(e.hex, 0x22);
  assert.equal(e.peek(GRID + 64 * 15 + 20), 2);
  e.keys('6565');                                 // four moves right: 6 5 6 5
  assert.equal(e.r(8), 15 << 8 | 24);
  e.keys('666');                                  // the third 6 is the same byte, 0x66
  assert.equal(e.r(8), 15 << 8 | 26);
  e.pressIN();
  e.keys('9'); e.pressIN();
  e.keys('D4'); e.pressIN();
  assert.equal(e.hex, 0x11);
  assert.equal(e.r(8), 14 << 8 | 25);
  assert.deepEqual(e.peek(GRID + 64 * 15 + 20, 7), [2, 0, 0, 0, 0, 0, 2]);
  assert.deepEqual(e.peek(GRID + 64 * 14 + 25, 2), [1, 2]);
  for (let f = 0; f < 40; f++) { e.run({ frames: 1 }); assert.equal(agree(), 0); }
  // the blink: 16 frames the cell, then the cursor
  e.keys('4');                                    // a move draws the cursor at once
  assert.deepEqual(cellAt(e, 14, 24), META[3]);
  e.run({ frames: 14 });
  assert.deepEqual(cellAt(e, 14, 24), META[0]);
  // walls stop nothing; the edge of the field does
  e.keys('F1'); e.pressIN();
  for (let i = 0; i < 20; i++) e.keys('15');      // down as far as it goes
  assert.equal(e.r(8) >> 8, 29);
  // a long session at random: the grid and the map never disagree
  let x = 7;
  for (let i = 0; i < 300; i++) {
    x = (x * 1103515245 + 12345) & 0x7FFFFFFF;
    const k = '946156CDEF'[x % 10];
    e.keys(k, { gap: 3 });
    if (x & 0x100) e.pressIN(1, 2);
    assert.equal(agree(), 0, `after ${i}`);
    const r = e.r(8) >> 8, c = e.r(8) & 0xFF;
    assert.ok(r < 30 && c < 40);
    assert.equal(e.hex & 15, e.peek(GRID + 64 * r + c));
  }
  assert.equal(e.outside, 0);
});

test('paint.asm: what a frame costs (quiet 154, a blink 283 or 291, a move 470, a paint 338)', () => {
  const e = elf(src('paint.asm'));
  e.run({ frames: 30 });
  const W = n => e.work({ waitFrom: 'WAITVB', waitTo: 'BWAIT', frames: n });
  const quiet = W(40);
  assert.ok(quiet.every(w => [154, 283, 291].includes(w)), quiet.join());
  assert.equal(quiet.filter(w => w > 200).length, 3);          // a blink redraw now and then
  e.key(6);
  const move = W(3);
  assert.equal(move[0], 470);
  e.holdIN(true);
  const paint = W(2);
  e.holdIN(false);
  assert.equal(paint[0], 338);
  assert.ok(Math.max(...quiet, ...move, ...paint) < FRAME_IT / 3);
  // the display's GCELL call: 50 with the call
  const t = elf(src('paint.asm'));
  t.run({ frames: 30 });
  assert.equal(t.cyclesBetween('PA9', t.sym('PA9') + 3) / 2, 50);
  // 16 frames of cursor, 16 of cell
  assert.equal((16 / 59.94).toFixed(2), '0.27');
});

test('iris.asm: 24 windows a frame apart, centered, the picture held still by the scroll', () => {
  const e = elf(src('iris.asm'));
  const sizes = [];
  for (let k = 0; k < 24; k++) {
    const s = 1 - (1 - k / 23) ** 2;
    sizes.push([2 * Math.round(320 * s), 2 * Math.round(240 * s)]);
  }
  // the table is the Python lines' output
  const t = e.peek('IRISTAB', 96);
  for (let k = 0; k < 24; k++) assert.deepEqual([t[4 * k] | t[4 * k + 1] << 8, t[4 * k + 2] | t[4 * k + 3] << 8], sizes[k]);
  assert.deepEqual(sizes[1], [54, 40]);
  assert.deepEqual(sizes[6], [290, 218]);         // the figure's entry 6
  assert.deepEqual(sizes[23], [640, 480]);
  // shut first, then each frame the next size
  let seen = [];
  for (let f = 0; f < 60; f++) {
    e.run({ frames: 1 });
    seen.push(win(e).join(','));
    const [x, y, w] = win(e);
    if (w) assert.deepEqual(scroll(e), [x, y]);
  }
  const opening = sizes.map(([w, h]) => [320 - w / 2, 240 - h / 2, w, h].join(','));
  const at = seen.indexOf(opening[1]);
  assert.ok(at > 0);
  assert.deepEqual(seen.slice(at - 1, at + 23), opening);
  assert.equal(seen[at + 23], opening[23]);
  // inside the window the picture is where it is with the window open
  const full = elf(src('cells.asm'));
  full.untilIdle({ frames: 60 }); full.run({ frames: 2 });
  const e2 = elf(src('iris.asm'));
  for (let f = 0; f < 60 && win(e2)[2] !== 204; f++) e2.run({ frames: 1 });
  assert.deepEqual(win(e2), [218, 164, 204, 152]);
  const pic = e2.render(), ref = full.render();
  const px = (f, x, y) => Array.from(f.subarray((y * 640 + x) * 4, (y * 640 + x) * 4 + 3));
  for (let y = 0; y < 480; y += 3) for (let x = 0; x < 640; x += 3) {
    const inside = x >= 218 && x < 422 && y >= 164 && y < 316;
    if (inside && !(Math.floor(y / 16) === 15 && Math.floor(x / 16) === 20)) assert.deepEqual(px(pic, x, y), px(ref, x, y), `${x}, ${y}`);
    if (!inside) assert.deepEqual(px(pic, x, y), [0, 0, 0x5F]);       // navy 17
  }
  // IN closes it: the same sizes backwards, ending shut
  e2.run({ frames: 30 });
  e2.pressIN(2, 0);
  seen = [];
  for (let f = 0; f < 40; f++) { e2.run({ frames: 1 }); seen.push(win(e2).join(',')); }
  const back = [...opening].reverse();
  const at2 = seen.indexOf(back[1]);
  assert.deepEqual(seen.slice(at2, at2 + 23), back.slice(1));
  assert.equal(seen[seen.length - 1], '320,240,0,0');
});

test('iris.asm with the scroll sent to reserved register 0x80: the picture rides on the corner', () => {
  const s = src('iris.asm').replace('        .db L1 + SCROLL_X, 4, 0, 0, 0, 0', '        .db 0x80, 4, 0, 0, 0, 0');
  assert.notEqual(s, src('iris.asm'));
  const e = elf(s);
  for (let f = 0; f < 60 && win(e)[2] !== 290; f++) e.run({ frames: 1 });
  assert.deepEqual(win(e), [175, 131, 290, 218]);
  assert.deepEqual(scroll(e), [0, 0]);
  assert.deepEqual(e.pixel(175 + 1, 131 + 1), [0xCD, 0, 0]);      // the wall's corner at the window's
  assert.deepEqual(e.pixel(175 + 20, 131 + 20), [0, 0, 0]);       // floor inside it
});

test('iris.asm: 240 instruction times a frame while it moves', () => {
  const e = elf(src('iris.asm'));
  const w = e.work({ waitFrom: 'WAITVB', waitTo: 'BWAIT', frames: 40 });
  const moving = w.filter(x => x < 1000 && x > 100);
  assert.equal(moving.length, 23);
  assert.ok(moving.every(x => x === 240), moving.join());
});

test('stamp.asm: the screen is the clean picture with the ball where the bounce puts it', () => {
  const e = elf(src('stamp.asm'));
  const ball = e.peek('BALL', 256);
  assert.ok(e.untilPC('SM3', { frames: 30 }));
  const clean = Array.from(e.vram.subarray(0x18000, 0x18000 + 19200));
  // the picture by its fills
  const want = new Array(19200).fill(0);
  const fill = (x, y, w, h, c) => { for (let j = 0; j < h; j++) for (let i = 0; i < w; i++) want[(y + j) * 160 + x + i] = c; };
  [17, 18, 19, 20, 21, 27, 33, 39].forEach((c, i) => fill(0, 12 * i, 160, 12, c));
  fill(0, 96, 160, 24, 28); fill(30, 50, 12, 46, 244); fill(100, 30, 12, 66, 244); fill(60, 80, 20, 16, 226);
  assert.deepEqual(clean, want);
  let x = 10, y = 20, dx = 1, dy = 1;
  for (let f = 0; f < 400; f++) {
    const scr = Array.from(e.vram.subarray(0x10000, 0x10000 + 19200));
    const exp = clean.slice();
    for (let j = 0; j < 16; j++) for (let i = 0; i < 16; i++) if (ball[16 * j + i]) exp[(y + j) * 160 + x + i] = ball[16 * j + i];
    assert.deepEqual([e.r(8) & 0xFF, e.r(8) >> 8], [x, y]);
    assert.ok(scr.every((b, k) => b === exp[k]), `frame ${f}`);
    e.run({ frames: 1 }); e.untilPC('SM3', { frames: 2 });
    x += dx; if (x === 0 || x === 144) dx = -dx;
    y += dy; if (y === 0 || y === 104) dy = -dy;
  }
  assert.deepEqual(Array.from(e.vram.subarray(0x18000, 0x18000 + 19200)), clean);
  // a frame costs 543 instruction times, up to 6 more when the ball turns
  // (3 more at x = 144 or y = 104, 1 more at 0)
  const w = e.work({ waitFrom: 'WAITVB', waitTo: 'BWAIT', frames: 300 }).slice(1);
  assert.ok(w.every(v => v >= 543 && v <= 549), w.join());
  assert.ok(w.filter(v => v === 543).length > 290);
  assert.equal(160 * 104 + 144, 16_784);
  // the stamp's BLT_OP write comes after the 160 instruction times of the blank
  const t = elf(src('stamp.asm'));
  t.untilPC('SM3', { frames: 30 });
  const log = [];
  const wr = t.vdp.writeReg.bind(t.vdp);
  t.vdp.writeReg = (a, v) => { if (a === 0x6F) log.push({ v, mc: t.mc }); wr(a, v); };
  const f0 = t.frames;
  t.until(e => e.frames > f0, { frames: 2 });
  const blank = t.mc;
  t.untilPC('SM3', { frames: 2 });
  assert.equal(log.length, 2);
  const at = log.map(l => (l.mc - blank) / 2);
  assert.deepEqual(at, [231, 490]);
  assert.deepEqual(log.map(l => l.v), [1, 2]);
  // lines of 3.55 instruction times after the blank's 160
  const line = 800 / 25.175e6 / (16 / 1_789_773);
  assert.equal(line.toFixed(2), '3.55');
  assert.equal(Math.round((231 - 160) / line), 20);
  assert.equal(Math.round((490 - 160) / line), 93);
});

test('exercise 7: DRAWC for 64 types fills in the source middle byte from DF', () => {
  const s = src('cells.asm').replace(`        STR RF
        INC RF
        INC RF
        INC RF                  ; RF at the destination's low byte`, `        STR RF
        INC RF
        LDI HIGH(LIBRARY)
        ADCI 0
        STR RF
        INC RF
        INC RF                  ; RF at the destination's low byte`);
  assert.notEqual(s, src('cells.asm'));
  const e = elf(s);
  assert.ok(e.untilIdle({ frames: 60 }));
  for (const type of [0, 3, 31, 32, 40, 63]) {
    e.cpu.r[7] = 5 << 8 | 7; e.cpu.d = type;
    e.cpu.r[5] = e.sym('DONE');
    e.cpu.r[3] = e.sym('DRAWC'); e.cpu.p = 3; e.cpu.idle = false;
    assert.ok(e.untilIdle({ frames: 2 }));
    const src24 = e.reg(0x60) | e.reg(0x61) << 8 | e.reg(0x62) << 16;
    assert.equal(src24, 0x09000 + 8 * type, `type ${type}`);
    assert.equal(e.reg(0x63) | e.reg(0x64) << 8, 0x4000 + 320 * 5 + 4 * 7);
  }
});

test('ex5-shift.asm: each IN moves the inside of the field one cell right', () => {
  const e = elf(src('ex5-shift.asm'));
  e.run({ frames: 20 });
  let m = mapBytes(e);
  assert.deepEqual(m, mapOf(fieldTypes()));
  for (let k = 0; k < 40; k++) {
    e.pressIN();
    const n = m.slice();
    for (let r = 2; r < 58; r++) for (let b = 4; b < 156; b++) n[r * 160 + b] = b < 8 ? 0 : m[r * 160 + b - 4];
    m = n;
    assert.deepEqual(mapBytes(e), m, `press ${k}`);
  }
  // after 38 presses nothing but floor is left inside the wall
  const t = fieldTypes().map((row, r) => row.map((v, c) => (r === 0 || r === 29 || c === 0 || c === 39) ? 1 : 0));
  assert.deepEqual(mapBytes(e), mapOf(t));
  assert.equal(e.reg(0x6A), 4);                   // ready for DRAWC again
  assert.equal(e.reg(0x66), 4);
  assert.equal(e.reg(0x68), 2);
});

test('ex6-wipe.asm: the curtain down a cell row a frame, then up, and the field as it was', () => {
  const e = elf(src('ex6-wipe.asm'));
  e.run({ frames: 20 });
  const field = mapBytes(e);
  assert.deepEqual(field, mapOf(fieldTypes()));
  assert.equal(0x10000 + 32 * 0x101, 0x12020);
  // tile 257 is the curtain's
  assert.deepEqual(Array.from(e.vram.subarray(0x12020, 0x12024)), [0x11, 0x99, 0x99, 0x11]);
  e.holdIN(true); e.run({ frames: 2 }); e.holdIN(false);
  const covered = [];
  for (let f = 0; f < 40; f++) {
    e.run({ frames: 1 });
    const m = mapBytes(e);
    let rows = 0;
    while (rows < 60 && m.slice(rows * 160, rows * 160 + 160).every(b => b === 1)) rows++;
    for (let i = rows * 160; i < 9600; i++) assert.equal(m[i], field[i]);
    covered.push(rows);
  }
  const steps = covered.filter((v, i) => i && v !== covered[i - 1]);
  assert.deepEqual([...new Set(covered)].filter(v => v), Array.from({ length: 30 }, (_, i) => 2 * i + 2));
  assert.equal(steps.length, 30);
  e.holdIN(true); e.run({ frames: 2 }); e.holdIN(false);
  e.run({ frames: 40 });
  assert.deepEqual(mapBytes(e), field);
  // the entry: tile bits 0-9 from 0x0101 is 257, no flips, bank 0
  assert.equal(0x0101 & 0x3FF, 257);
  assert.equal(0x0101 & 0x0C00, 0);
  assert.equal(0x0101 >> 12, 0);
});

test('numbers the text quotes', () => {
  // the vertical blank: 45 lines of 800 dots at 25.175 MHz, in instruction times
  const blankIt = 45 * 800 / 25.175e6 / (16 / 1_789_773);
  assert.equal(Math.round(blankIt), 160);
  // a full map clear by OUT alone, one OUT per byte
  assert.equal(80 * 60 * 2, 9600);
  // ex. 1: the first attribute of the block at text row 3, column 10
  assert.equal(3 * 160 + 2 * 10 + 1, 501);
  assert.equal(501, 0x01F5);
  // ex. 3: DRAWC's arithmetic before its wait
  assert.equal(it('cells.asm', 'DRAWC', 'DC1', 60), 38);
  // a whole screen of cells by DRAWC
  assert.equal(1200 * 89, 106_800);
  assert.equal((106_800 / FRAME_IT).toFixed(1), '57.2');
  // DRAWC inside: 89 less the call's 33
  assert.equal(89 - 33, 56);
  // the floor cells inside the wall that the fill saves drawing
  assert.equal(38 * 28, 1_064);
  // stamp.asm's VRAM, and the 1802 moving a square itself
  assert.equal(2 * 19_200 + 256, 38_656);
  assert.equal(256 + 16 * 54, 1_120);
  // the iris: 24 frames
  assert.equal((24 / 59.94).toFixed(2), '0.40');
  // SETADDR with its call: 21 instructions and 33 of SCRT. INIT's first
  // call comes after five instructions in 8 bytes; the call is 3 more.
  const t = elf(src('cells.asm'));
  assert.equal(t.cyclesBetween('INIT', t.sym('INIT') + 11, { frames: 5 }) / 2 - 5, 54);
});

test('the page: every listing is its example file', { skip: !existsSync(join(BOOK, 'out', S + '.html')) }, () => {
  const n = checkListings(S);
  assert.ok(n >= 12, `${n}`);
  const files = new Set(listings(S).filter(l => l.file).map(l => l.file));
  for (const f of examples(S)) assert.ok(files.has(f), `${f} is not on the page`);
});
