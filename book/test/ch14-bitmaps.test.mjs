// Chapter 14, Bitmaps and the palette: every program on the model, and
// every number the page quotes.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { existsSync } from 'node:fs';
import { join } from 'node:path';
import { elf, example, examples, build, checkListings, assertLib, BOOK } from './harness.mjs';

const S = 'ch14-bitmaps';
const src = name => example(S, name);
const BM = 0x10000;
const IT_PER_S = 1_789_773 / 16;

// Instruction times from reaching one label to reaching the other
const between = (name, a, b, frames = 5000) => elf(src(name)).cyclesBetween(a, b, { frames }) / 2;

// The bitmap as the program left it
const bitmap = (e, base = BM, n = 19200) => Array.from(e.vram.subarray(base, base + n));

// The palette entry i as [R, G, B]
const entry = (e, i) => [e.pal[i * 3], e.pal[i * 3 + 1], e.pal[i * 3 + 2]];

// A bitmap program run to its IDL
function done(name, frames = 5000) {
  const e = elf(src(name));
  assert.ok(e.untilIdle({ frames }), `${name} never reached IDL`);
  e.run({ frames: 2 });                       // the layer registers are on screen
  assert.equal(e.outside, 0);
  return e;
}

// ---- JS references ----

// LINE's algorithm: Bresenham with the error kept in an unsigned byte
function jsLine(set, x0, y0, x1, y1, c) {
  const dx = Math.abs(x1 - x0), dy = Math.abs(y1 - y0);
  const sx = x1 >= x0 ? 1 : -1, sy = y1 >= y0 ? 1 : -1;
  let x = x0, y = y0;
  if (dx >= dy) {
    let err = dx >> 1;
    for (let n = dx; ; n--) {
      set(x, y, c); if (n === 0) break;
      x += sx; err -= dy;
      if (err < 0) { err += dx; y += sy; }
    }
  } else {
    let err = dy >> 1;
    for (let n = dy; ; n--) {
      set(x, y, c); if (n === 0) break;
      y += sy; err -= dx;
      if (err < 0) { err += dy; x += sx; }
    }
  }
}

// RAND: xorshift16 from AC E1, the low byte of the new state
function jsRand() {
  let x = 0xACE1;
  return () => {
    x ^= (x << 7) & 0xFFFF; x ^= x >> 9; x ^= (x << 8) & 0xFFFF;
    return x & 0xFF;
  };
}

// mono.asm's chaos game; step0 = 1 is exercise 4's mistake
function jsChaos(points, step0 = 0) {
  const v = new Uint8Array(9600), rand = jsRand();
  const cx = [160, 16, 303], cy = [8, 231, 231];
  let x = 160, y = 8;
  for (let i = 0; i < points; i++) {
    const a = 40 * y + (x >> 3), m = 0x80 >> (x & 7);
    v[a + step0] = v[a] | m;
    let r; do r = rand() & 3; while (r === 3);
    x = (x + cx[r]) >> 1; y = (y + cy[r]) >> 1;
  }
  return Array.from(v);
}

// ---- every program ----

test('every program builds inside 32K and copies the shared routines exactly', () => {
  const uses = {
    'bars.asm': ['card', 'scrt', 'wregs', 'vram'],
    'plot.asm': ['card', 'scrt', 'wregs'],
    'lines.asm': ['card', 'scrt', 'wregs'],
    'mono.asm': ['card', 'scrt', 'rand', 'wregs'],
    'cycle.asm': ['card', 'scrt', 'wregs', 'vram', 'waitvb'],
    'sketch.asm': ['card', 'scrt', 'keyed', 'wregs', 'vram', 'waitvb'],
    'ex6-circle.asm': ['card', 'scrt', 'wregs'],
    'ex7-plott.asm': ['card', 'scrt', 'wregs'],
    'ex8-flip.asm': ['card', 'scrt', 'wregs', 'vram'],
  };
  assert.deepEqual(examples(S), Object.keys(uses).sort());
  for (const [name, libs] of Object.entries(uses)) {
    build(src(name));
    for (const l of libs) assertLib(src(name), l);
  }
  // PLOT is the same routine in every program that has it
  const plot = t => t.slice(t.indexOf('; PLOT: pixel'), t.indexOf('SEP R5', t.indexOf('PLOT:  STXD')) + 6);
  for (const n of ['lines.asm', 'sketch.asm', 'ex6-circle.asm']) assert.equal(plot(src(n)), plot(src('plot.asm')));
  // and LINE is only in lines.asm
  assert.ok(src('lines.asm').includes('LINE:   PLO R9'));
});

// ---- bars.asm ----

test('bars.asm: six bands of 36 bars, index 16 + 36 r + bar, 72,107 instruction times', () => {
  const e = done('bars.asm');
  const want = [];
  for (let y = 0; y < 120; y++) for (let x = 0; x < 160; x++)
    want.push(x < 8 || x >= 152 ? 0 : 16 + 36 * Math.floor(y / 20) + ((x - 8) >> 2));
  assert.deepEqual(bitmap(e), want);
  // on screen: each layer pixel is 4 x 4 output pixels, in the cube's colors
  const lev = n => (n ? 55 + 40 * n : 0);
  for (const [x, y] of [[8, 0], [151, 0], [60, 45], [100, 119], [3, 70]]) {
    const i = want[y * 160 + x], c = i - 16;
    const rgb = i === 0 ? [0, 0, 0] : [lev(Math.floor(c / 36)), lev(Math.floor(c / 6) % 6), lev(c % 6)];
    assert.deepEqual(e.pixel(4 * x + 3, 4 * y + 3), rgb);
    assert.deepEqual(entry(e, i), rgb);
  }
  assert.equal(e.active(0x30), 0x0D);
  assert.equal(e.active(0x31), 0x22);
  assert.equal(e.active(0x40), 0);
  assert.equal(between('bars.asm', 'MAIN', 'DONE'), 72107);
  assert.equal((72107 / IT_PER_S).toFixed(2), '0.64');
  assert.equal((72107 / 19200).toFixed(2), '3.76');
  assert.equal((72107 / 1866.2).toFixed(1), '38.6');   // nearly 39 frames
  assert.equal(160 * 20, 3200);
  // with ROWS = 20 the first band repeats down the screen
  e.m.vdp.active[0x3E] = 20;
  assert.deepEqual(e.pixel(4 * 60, 4 * 110), e.pixel(4 * 60, 4 * 10));
  assert.deepEqual(e.pixel(4 * 60, 4 * 10), entry(e, 16 + 13));
});

// ---- plot.asm ----

test('plot.asm: a white border and a yellow diagonal; PLOT costs 82 a pixel', () => {
  const e = done('plot.asm');
  const want = new Array(19200).fill(0);
  for (let x = 0; x < 160; x++) { want[x] = 15; want[119 * 160 + x] = 15; }
  for (let y = 0; y < 120; y++) { want[y * 160] = 15; want[y * 160 + 159] = 15; }
  for (let i = 0; i < 120; i++) want[i * 160 + i] = 11;
  assert.deepEqual(bitmap(e), want);
  assert.deepEqual(e.pixel(4 * 50, 4 * 50), [255, 255, 0]);
  // PL3: LDI YELLOW, then the call; PL4 is just after it
  assert.equal(between('plot.asm', 'PL3', 'PL4') - 1, 82);
  assert.equal(between('plot.asm', 'MAIN', 'DONE'), 59651);
  { // 680 calls of PLOT: 2 x 160 + 2 x 120 + 120
    const f = elf(src('plot.asm')); let n = 0;
    const v = f.m.vdp, wr = v.writeReg.bind(v);
    v.writeReg = (a, x) => { if (a === 0x15) n++; wr(a, x); };
    f.untilIdle();
    assert.equal(n, 680);
  }
  // R2 back at the top of the stack
  assert.equal(e.r(2), 0x7FFF);
  // the whole screen by PLOT: 19,200 x 82 instruction times
  assert.equal(19200 * 82, 1574400);
  assert.equal((1574400 / IT_PER_S).toFixed(1), '14.1');
  assert.equal(Math.floor(1866 / 82), 22);
});

// ---- lines.asm ----

test('lines.asm: the star matches a JS Bresenham pixel for pixel', () => {
  const e = done('lines.asm');
  const want = new Array(19200).fill(0);
  const star = e.peek('STAR', 49);
  for (let i = 0; star[i] !== 0xFF; i += 3)
    jsLine((x, y, c) => { want[y * 160 + x] = c; }, 80, 60, star[i], star[i + 1], star[i + 2]);
  assert.deepEqual(bitmap(e), want);
  assert.equal(between('lines.asm', 'MAIN', 'DONE'), 121250);
  assert.equal((121250 / IT_PER_S).toFixed(2), '1.08');
});

test('lines.asm: a pixel of LINE costs 98 instruction times, 109 when the short way steps too', () => {
  const e = elf(src('lines.asm'));
  // the first line, (80, 60) to (0, 0): dx 80, dy 60, x the long way
  e.untilPC('LN5');
  const t = [], ys = [];
  let last = e.mc;
  for (let i = 0; i < 80; i++) {
    e.step(); e.untilPC('LN5');
    t.push((e.mc - last) / 2); ys.push(e.r(7) >> 8); last = e.mc;
  }
  const steps = ys.map((y, i) => (i ? ys[i - 1] - y : 60 - y));
  t.forEach((v, i) => assert.equal(v, steps[i] ? 109 : 98));
  assert.equal(steps.filter(s => s).length, 60);    // 80 steps of x, 60 of them with y
});

// ---- mono.asm ----

test('mono.asm: the chaos game, 12,000 points, matches a JS model; PLOT1 costs 109', () => {
  const e = done('mono.asm', 3000);
  assert.deepEqual(bitmap(e, BM, 9600), jsChaos(12000));
  let lit = 0;
  for (const b of bitmap(e, BM, 9600)) for (let k = 0; k < 8; k++) lit += (b >> k) & 1;
  assert.equal(lit, 6667);
  assert.equal(e.active(0x30), 0x01);
  assert.equal(e.active(0x31), 0x11);
  assert.deepEqual(entry(e, 1), [0x40, 0xFF, 0x60]);
  assert.equal(e.reg(0x13) | (e.reg(0x14) << 8), 0);
  assert.equal(between('mono.asm', 'MO1', 'MO2'), 109);
  // where PLOT1's extra 27 go: the address 45 instructions against
  // PLOT's 31, the mask lookup 8 (all one instruction time each)
  const ins = (t, from, to) => {
    const i = t.indexOf(from), j = t.indexOf(to, i + 1);
    assert.ok(i >= 0 && j > i, from);
    return t.slice(i, j).split('\n').filter(l => /^(?:[A-Z_0-9]+:)?\s+[A-Z]/.test(l) && !/^\s*;/.test(l) && !/\.db/.test(l)).length;
  };
  const m = src('mono.asm'), p = src('plot.asm');
  assert.equal(ins(m, 'PLOT1:  GLO R8', '        GLO R7                  ; RE.0 = the bit'), 45);
  assert.equal(ins(m, '        GLO R7                  ; RE.0 = the bit', '        LDI VDATA0              ; packet'), 8);
  assert.equal(ins(p, '        GLO R7                  ; RE = 128 y + x', '        STXD                    ; bits 8-15'), 31);
  assert.equal(ins(m, 'PLOT1:  GLO R8', '        SEP R5'), 76);       // 76 + 33 = 109
  assert.equal(ins(p, 'PLOT:   STXD', '        SEP R5'), 49);       // 49 + 33 = 82
  const t = between('mono.asm', 'MAIN', 'DONE', 3000);
  assert.equal(t, 2905264);
  assert.equal((t / IT_PER_S).toFixed(0), '26');
  // a lit pixel and a dark one on screen, each 2 x 2
  const v = bitmap(e, BM, 9600);
  const on = (x, y) => (v[40 * y + (x >> 3)] >> (7 - (x & 7))) & 1;
  assert.equal(on(160, 8), 1);
  assert.deepEqual(e.pixel(321, 17), [0x40, 0xFF, 0x60]);
  assert.equal(on(160, 160), 0);                     // the hole in the middle
  assert.deepEqual(e.pixel(320, 320), [0, 0, 0]);
  // the tables PLOT1 and the main loop index stay inside their pages
  for (const [l, n] of [['MASKS', 8], ['CORNERS', 9]]) assert.equal(e.sym(l) >> 8, (e.sym(l) + n - 1) >> 8);
  // memory: 9,600 bytes for 76,800 pixels, against 19,200 for 160 x 120 x 8
  assert.equal(320 * 240 / 8, 9600);
});

test('exercise 4: mono.asm with STEP0 left at 1 puts each point in the byte to its right', () => {
  const t = src('mono.asm').replace('        .db STEP0, 2, 0, 0\n', '        .db STEP0, 2, 1, 0\n');
  assert.notEqual(t, src('mono.asm'));
  const e = elf(t);
  e.untilIdle({ frames: 3000 });
  assert.deepEqual(bitmap(e, BM, 9600), jsChaos(12000, 1));
  assert.notDeepEqual(bitmap(e, BM, 9600), jsChaos(12000));
  // every write replaces a byte, so fewer pixels stay lit: 4,768 of 6,667
  let lit = 0;
  for (const v of bitmap(e, BM, 9600)) for (let k = 0; k < 8; k++) lit += (v >> k) & 1;
  assert.equal(lit, 4768);
});

test('exercise 1: bytes for each bitmap, and what fits below the fonts', () => {
  const bytes = (w, h, bpp) => w * h * bpp / 8;
  assert.equal(bytes(320, 240, 4), 38400);
  assert.equal(bytes(640, 480, 2), 76800);
  assert.equal(bytes(80, 60, 8), 4800);
  assert.equal(bytes(160, 120, 8), 19200);
  assert.equal(bytes(640, 480, 4), 153600);
  assert.equal(0x10000 + 153600 - 1, 0x357FF);
  assert.equal(256 * 1024 - 6 * 1024, 0x3E800);       // the 8 x 8 font
  assert.equal(bytes(640, 480, 8), 307200);
  assert.ok(307200 > 256 * 1024);
});

test('exercise 3: the byte and bit of pixel (200, 37)', () => {
  // 1 bpp, 40 bytes a row: byte 0x105E1, bit 7
  assert.equal(BM + 40 * 37 + (200 >> 3), 0x105E1);
  assert.equal(0x80 >> (200 & 7), 0x80);
  const e = done('mono.asm', 3000);
  e.vram[0x105E1] |= 0x80;
  assert.deepEqual(e.pixel(400, 74), [0x40, 0xFF, 0x60]);
  // 4 bpp, 320 wide, 160 bytes a row: byte 0x11784, the high nibble
  assert.equal(BM + 160 * 37 + (200 >> 1), 0x11784);
  // 2 bpp, 320 wide, 80 bytes a row: byte 0x10BC2, bits 7-6
  assert.equal(BM + 80 * 37 + (200 >> 2), 0x10BC2);
});

// ---- cycle.asm ----

test('cycle.asm: stripes ((x + y) >> 2) & 15 at 4 bpp, then only the palette changes', () => {
  const e = elf(src('cycle.asm'));
  assert.equal(between('cycle.asm', 'MAIN', 'CY3'), 173947);
  assert.equal((173947 / IT_PER_S).toFixed(2), '1.56');
  // while the bitmap fills, entries 240-255 are the power-on greys
  e.run({ frames: 40 });
  assert.equal(e.active(0x3D), 240);
  const grey = e.pixel(4 * 9, 4 * 3);                 // value ((9 + 3) >> 2) & 15 = 3
  assert.deepEqual(grey, entry(e, 243));
  assert.deepEqual(grey, [8 + 10 * 11, 8 + 10 * 11, 8 + 10 * 11]);
  e.untilPC('CY3');
  const v0 = bitmap(e, BM, 9600);
  for (let y = 0; y < 120; y++) for (let b = 0; b < 80; b++) {
    const p = x => ((x + y) >> 2) & 15;
    assert.equal(v0[y * 80 + b], (p(2 * b) << 4) | p(2 * b + 1));
  }
  const hues = e.peek('HUES', 96);
  let phase = -1, seen = 0;
  e.run({ frames: 1 }); e.run({ it: 400 });          // sample 400 into each frame
  for (let f = 0; f < 64; f++) {
    e.run({ frames: 1 }); e.run({ it: 400 });
    // entry 240 + i holds hue (i + phase) mod 16 for some phase that
    // moves on by one a frame
    const p = [...Array(16).keys()].find(k => entry(e, 240).every((c, j) => c === hues[3 * k + j]));
    for (let i = 0; i < 16; i++) assert.deepEqual(entry(e, 240 + i), hues.slice(3 * ((i + p) % 16), 3 * ((i + p) % 16) + 3));
    if (phase >= 0) assert.equal(p, (phase + 1) % 16);
    phase = p; seen++;
  }
  assert.equal(seen, 64);
  assert.deepEqual(bitmap(e, BM, 9600), v0);          // no pixel rewritten
  // the stripes on screen move: a pixel shows the hue of the next stripe
  const a = e.pixel(4 * 20, 4 * 20);
  e.run({ frames: 1 }); e.run({ it: 400 });
  const b = e.pixel(4 * 20, 4 * 20);
  assert.notDeepEqual(a, b);
});

test('cycle.asm: the last palette byte is written 117-119 instruction times into the 160 of the blank', () => {
  const e = elf(src('cycle.asm'));
  e.untilPC('CY3'); e.run({ frames: 2 });
  const v = e.m.vdp, wr = v.writeReg.bind(v);
  let last = 0;
  v.writeReg = (a, x) => { if (a === 0x21) last = e.mc; wr(a, x); };
  const lag = [];
  for (let k = 0; k < 30; k++) {
    const f = e.frames;
    e.until(x => x.frames > f);
    const t = e.mc;
    e.untilPC('CY5');
    lag.push((last - t) / 2);
  }
  assert.equal(Math.min(...lag), 117);
  assert.equal(Math.max(...lag), 119);
  // the blank: 45 lines of 800 dots at 25.175 MHz
  assert.equal(Math.round(45 * 800 / 25.175e6 * IT_PER_S), 160);
  const w = e.work({ waitFrom: 'WAITVB', waitTo: 'BWAIT', frames: 10 });
  assert.ok(w.slice(1).every(x => x === 172), w.join());
});

// ---- sketch.asm ----

test('sketch.asm: the pen moves a pixel a frame, stops on 0 and at the edges', () => {
  const e = elf(src('sketch.asm'));
  e.run({ frames: 5 });
  assert.equal(e.screenText(0, 1, 17, { base: 0x8000 }), 'WHITE   X 50 Y 3C');
  assert.equal(e.vram[BM + 60 * 160 + 80], 15);
  e.keys('6');
  const xs = [];
  for (let f = 0; f < 10; f++) { e.run({ frames: 1 }); xs.push(e.r(7) & 0xFF); }
  xs.forEach((x, i) => i && assert.equal(x, xs[i - 1] + 1));
  e.keys('0');
  const x0 = e.r(7) & 0xFF;
  e.run({ frames: 20 });
  assert.equal(e.r(7) & 0xFF, x0);
  for (let x = 80; x <= x0; x++) assert.equal(e.vram[BM + 60 * 160 + x], 15);
  assert.equal(e.screenText(0, 1, 17, { base: 0x8000 }), `WHITE   X ${x0.toString(16).toUpperCase()} Y 3C`);
  // 9: up to the top edge, under the text, and stop there
  e.keys('9');
  e.run({ frames: 80 });
  assert.equal(e.r(7), x0);                          // y = 0, x unchanged
  assert.equal(e.r(8), 0);
  // the bitmap shows through the text layer away from the letters
  assert.deepEqual(e.pixel(4 * x0 + 1, 1), [255, 255, 255]);
  // and the letters are in their colors: grey for the X
  const xcell = [...Array(16).keys()].flatMap(r => [...Array(8).keys()].map(c => e.pixel(9 * 8 + c, r)));
  assert.ok(xcell.some(p => p.join() === '229,229,229'));
});

test('sketch.asm: the bitmap shows through the gaps of a letter', () => {
  const e = elf(src('sketch.asm'));
  e.run({ frames: 5 });
  // cell 1 holds the W of WHITE; bitmap pixels (2, 0) to (3, 3) lie under it
  for (let y = 0; y < 4; y++) for (let x = 2; x < 4; x++) e.vram[BM + y * 160 + x] = 9;
  const cell = [];
  for (let r = 0; r < 16; r++) for (let c = 0; c < 8; c++) cell.push(e.pixel(8 + c, r).join());
  assert.ok(cell.includes('255,0,0'));               // red between the strokes
  assert.ok(cell.includes('255,255,255'));           // the W in white
});

test('exercise 5: with RA and RB computed after WAITVB, the last palette byte goes at 131-133', () => {
  const s = src('cycle.asm');
  const a = s.indexOf('CY3:    GLO R8'), b = s.indexOf('        SEP R4                  ; everything ready'), c = s.indexOf('CY4:');
  const t = s.slice(0, a) + s.slice(b, c).replace('        SEP R4                  ; everything ready: wait for the blank', 'CY3:    SEP R4')
    + s.slice(a, b).replace('CY3:    ', '        ') + s.slice(c);
  const e = elf(t);
  e.untilPC('CY3'); e.run({ frames: 2 });
  const v = e.m.vdp, wr = v.writeReg.bind(v);
  let last = 0;
  v.writeReg = (q, x) => { if (q === 0x21) last = e.mc; wr(q, x); };
  const lag = [];
  for (let k = 0; k < 30; k++) { const f = e.frames; e.until(x => x.frames > f); const t0 = e.mc; e.untilPC('CY5'); lag.push((last - t0) / 2); }
  assert.deepEqual([Math.min(...lag), Math.max(...lag)], [131, 133]);
  assert.equal(160 - 119, 41); assert.equal(160 - 133, 27);
  assert.equal(133 + 28, 161);                       // 28 more and the last byte misses
  assert.equal(Math.round(45 * 3.55), 160);          // 45 lines of 3.55
});

test('sketch.asm: 5 picks the next color, but a third 5 in a row is not seen', () => {
  const e = elf(src('sketch.asm'));
  e.run({ frames: 5 });
  const name = () => e.screenText(0, 1, 7, { base: 0x8000 });
  e.keys('5'); assert.equal(name(), 'RED    ');
  e.keys('5'); assert.equal(name(), 'GREEN  ');
  e.keys('5'); assert.equal(name(), 'GREEN  ');      // 55 stays 55
  assert.equal(e.vram[0x8003], 10);                 // the name in green, on 0
  e.keys('1'); e.run({ frames: 10 });
  assert.equal(e.vram[BM + 65 * 160 + 80], 10);
  e.keys('5'); assert.equal(name(), 'YELLOW ');
  e.keys('0');
});

test('sketch.asm: IN clears the picture in 46,197 instruction times; frame costs 1,061 and 83', () => {
  const e = elf(src('sketch.asm'));
  e.run({ frames: 5 });
  e.keys('6'); e.run({ frames: 30 });
  const w = e.work({ waitFrom: 'WAITVB', waitTo: 'BWAIT', frames: 20 });
  assert.ok(w.every(x => x === 1060 || x === 1061), w.join());
  assert.ok(w.includes(1061));
  e.keys('0'); e.run({ frames: 2 });
  const w2 = e.work({ waitFrom: 'WAITVB', waitTo: 'BWAIT', frames: 20 });
  assert.ok(w2.every(x => x === 83), w2.join());
  assert.ok(bitmap(e).filter(b => b).length > 30);
  e.holdIN(true);
  const t = e.cyclesBetween('CLS', 'SK1') / 2;
  e.holdIN(false);
  assert.equal(t, 46197);
  assert.equal((t / IT_PER_S).toFixed(2), '0.41');
  assert.equal(Math.round(t / 1866.2), 25);
  e.run({ frames: 3 });
  const v = bitmap(e);
  assert.equal(v.filter(b => b).length, 1);          // only the pen
  assert.equal(v[60 * 160 + (e.r(7) & 0xFF)], 15);
  // SHOW alone
  assert.equal(between('sketch.asm', 'SHOW', 'SK1'), 846);
  // DIRS and COLORS are indexed inside one page
  for (const [l, n] of [['DIRS', 32], ['COLORS', 64]]) assert.equal(e.sym(l) >> 8, (e.sym(l) + n - 1) >> 8);
});

// ---- exercise solutions ----

test('exercise 6: the filled circle matches a JS midpoint fill', () => {
  const e = elf(src('ex6-circle.asm'));
  let plots = 0;
  const v = e.m.vdp, wr = v.writeReg.bind(v);
  v.writeReg = (a, x) => { if (a === 0x15) plots++; wr(a, x); };
  assert.ok(e.untilIdle({ frames: 2000 }));
  const want = new Array(19200).fill(0);
  const span = (a, b, y) => { for (let x = a; x <= b; x++) want[y * 160 + x] = 208; };
  let x = 50, y = 0, d = 1 - 50, lo = d, hi = d;
  while (y <= x) {
    span(80 - x, 80 + x, 60 + y); span(80 - x, 80 + x, 60 - y);
    span(80 - y, 80 + y, 60 + x); span(80 - y, 80 + y, 60 - x);
    y++;
    if (d < 0) d += 2 * y + 1; else { x--; d += 2 * (y - x) + 1; }
    lo = Math.min(lo, d); hi = Math.max(hi, d);
  }
  assert.deepEqual([lo, hi], [-67, 62]);            // a signed byte holds it
  assert.deepEqual(bitmap(e), want);
  assert.equal(plots, 9216);
  assert.equal(want.filter(b => b).length, 8005);
  const t = between('ex6-circle.asm', 'MAIN', 'DONE', 2000);
  assert.equal(t, 836292);
  assert.equal((t / IT_PER_S).toFixed(1), '7.5');
});

test('exercise 7: PLOTT draws what PLOT drew, for 65 instruction times a pixel', () => {
  const a = done('plot.asm'), b = done('ex7-plott.asm');
  assert.deepEqual(bitmap(b), bitmap(a));
  assert.equal(between('ex7-plott.asm', 'PL3', 'PL4') - 1, 65);
  assert.equal(between('ex7-plott.asm', 'MAIN', 'DONE'), 50497);
  assert.equal(between('ex7-plott.asm', 'TB1', 'PL1'), 2402);
  // the table: 160 y
  for (let y = 0; y < 120; y++) assert.equal(b.peek(0x7E00 + y) | (b.peek(0x7E80 + y) << 8), 160 * y);
});

test('exercise 8: only finished pictures show; a step costs 3,326 and flips every 2 frames', () => {
  const e = elf(src('ex8-flip.asm'));
  e.run({ frames: 3 });
  const flips = [];
  let base = e.active(0x34);
  for (let f = 0; f < 120; f++) {
    e.run({ frames: 1 });
    const b = e.active(0x34);
    assert.equal(e.active(0x32) | (e.active(0x33) << 8), 0);
    if (b !== base) { flips.push(e.frames); base = b; }
    // the page on screen holds one whole square, 16 x 16 in yellow
    const v = bitmap(e, b << 16);
    const lit = v.map((c, i) => (c ? i : -1)).filter(i => i >= 0);
    assert.equal(lit.length, 256);
    const x = lit[0] % 160, y = Math.floor(lit[0] / 160);
    for (let r = 0; r < 16; r++) for (let c = 0; c < 16; c++) assert.equal(v[(y + r) * 160 + x + c], 226);
  }
  flips.forEach((f, i) => i && assert.equal(f - flips[i - 1], 2));
  assert.equal(e.reg(0x08) & 2, 0);                  // AUTO off
  assert.equal(between('ex8-flip.asm', 'FL1', 'FL6'), 3326);
});

// ---- the page ----

test('every listing on the page is its example file', { skip: !existsSync(join(BOOK, 'out', S + '.html')) }, () => {
  assert.ok(checkListings(S) >= 9);
});
