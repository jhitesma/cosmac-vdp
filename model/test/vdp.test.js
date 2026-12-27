// SPEC.md v0.3 rules, checked on the card model directly through its two ports.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { VDP, R, L, LINE_DOTS, FRAME_DOTS, ST_VBLANK, ST_IRQ, ST_LINE, ST_COMMIT,
         IRQ_VBLANK, IRQ_LINE, IRQ_BLIT, defaultPalette } from '../vdp.js';
import { FONT16 } from '../fonts.js';

// Write bytes from register `a` on (one select, then auto-advance).
const put = (v, a, ...bytes) => { v.writeControl(a); for (const b of bytes) v.writeData(b); };
const get = (v, a, n = 1) => { v.writeControl(a); return Array.from({ length: n }, () => v.readData()); };
const rgb = (v, x, y) => { const o = (y * 640 + x) * 4; return [v.frame[o], v.frame[o + 1], v.frame[o + 2]]; };
const palRgb = i => { const p = defaultPalette(); return [p[i * 3], p[i * 3 + 1], p[i * 3 + 2]]; };
const le16 = n => [n & 255, n >> 8];
// The first lit pixel [column, row] of an 8 x 16 glyph.
const lit = code => { for (let r = 0; r < 16; r++) for (let c = 0; c < 8; c++)
  if ((FONT16[code * 16 + r] >> (7 - c)) & 1) return [c, r]; };

test('read-only identity registers (§4.2)', () => {
  const v = new VDP({ port: 5, vramSize: 512 * 1024 });
  assert.deepEqual(get(v, 0, 8), [0x43, 0x56, 0x44, 0x50, 0x03, 8, 0x13, 5]);
  put(v, 0x04, 0x99);
  assert.deepEqual(get(v, 0x04), [0x03], 'writes to read-only registers are ignored');
});

test('selection advances after each access, wraps FF -> 00; streams stay (§4)', () => {
  const v = new VDP();
  put(v, 0x0B, 0x34, 0x01);                       // IRQ_LINE = 0x134
  assert.deepEqual(get(v, 0x0B, 2), [0x34, 0x01]);
  v.writeControl(0xFF); v.readData();
  assert.equal(v.sel, 0x00);
  assert.equal(v.readData(), 0x43, 'reads continue at 00 after FF');
  put(v, R.PAL_INDEX, 0); v.writeControl(R.PAL_DATA); v.writeData(1); v.writeData(2);
  assert.equal(v.sel, R.PAL_DATA);
});

test('reserved registers read 0 and ignore writes (§4.2)', () => {
  const v = new VDP();
  for (const a of [0x16, 0x22, 0x50, 0x72, 0x80, 0xFF]) {
    put(v, a, 0x5A);
    assert.deepEqual(get(v, a), [0], `register ${a.toString(16)}`);
  }
});

test('CLKOUT: 18 from power-on, writes of 0 ignored, kept through CTRL.RESET (§4.7)', () => {
  const v = new VDP();
  const seen = [];
  v.onClkout = u => seen.push(u);
  assert.deepEqual(get(v, R.CLKOUT), [18]);
  put(v, R.CLKOUT, 32);
  assert.deepEqual(get(v, R.CLKOUT), [32]);
  put(v, R.CLKOUT, 0);
  assert.deepEqual(get(v, R.CLKOUT), [32], 'a program cannot stop its own clock');
  put(v, R.CTRL, 0x80);
  assert.deepEqual(get(v, R.CLKOUT), [32], 'CTRL.RESET leaves it alone');
  assert.deepEqual(seen, [32]);
  const none = new VDP({ caps: 0x03 });
  put(none, R.CLKOUT, 32);
  assert.deepEqual(get(none, R.CLKOUT), [0], 'no CLKOUT (CAPS bit 4 clear): reads 0, writes ignored');
});

test('HOSTCLK: the host clock in 10 kHz units, taken at vertical blank; 0x70 latches 0x71 (§4.7)', () => {
  const v = new VDP();
  assert.deepEqual(get(v, R.HOSTCLK, 2), [0, 0], 'no host clock yet');
  v.hostHz = 1_789_773;
  assert.deepEqual(get(v, R.HOSTCLK, 2), [0, 0], 'not before the next vertical blank');
  v.runFrame();
  assert.deepEqual(get(v, R.HOSTCLK, 2), [179, 0]);
  v.hostHz = 6_400_000;
  v.runFrame();
  v.writeControl(R.HOSTCLK); const lo = v.readData();
  v.hostHz = 2_000_000; v.runFrame();
  assert.deepEqual([lo, v.readData()], [640 & 255, 640 >> 8], 'the high byte is the one latched with the low');
  assert.deepEqual(get(v, R.HOSTCLK, 2), [200, 0]);
});

test('writable registers read back the pending value (§4)', () => {
  const v = new VDP();
  put(v, R.L0, 0x05, 0x11, 1, 2, 3);
  assert.deepEqual(get(v, R.L0, 5), [0x05, 0x11, 1, 2, 3]);
  assert.equal(v.active[R.L0], 0, 'not on screen until vertical blank');
});

test('VDATA streams through VRAM with prefetch and signed step (§4.3)', () => {
  const v = new VDP();
  put(v, R.ADDR0, 0x00, 0x10, 0x00);
  v.writeControl(R.VDATA0); for (const b of [1, 2, 3]) v.writeData(b);
  assert.deepEqual([...v.vram.subarray(0x1000, 0x1003)], [1, 2, 3]);
  assert.deepEqual(get(v, R.ADDR0, 3), [0x03, 0x10, 0x00], 'ADDR0 reads the advanced pointer');
  put(v, R.STEP0, 0xFF, 0xFF);                    // -1
  put(v, R.ADDR0, 0x02, 0x10, 0x00);
  v.writeControl(R.VDATA0);
  assert.deepEqual([v.readData(), v.readData(), v.readData()], [3, 2, 1]);
});

test('VRAM addresses wrap at VRAM_SIZE (§4.3)', () => {
  const v = new VDP();
  put(v, R.ADDR1, 0xFF, 0xFF, 0x03);              // 0x03FFFF, the last byte of 256 KiB
  v.writeControl(R.VDATA1); v.writeData(0xAA); v.writeData(0xBB);
  assert.equal(v.vram[0x3FFFF], 0xAA);
  assert.equal(v.vram[0], 0xBB, 'pointer 0x040000 wraps to 0');
  put(v, R.ADDR1, 0x00, 0x00, 0xFC);              // 0xFC0000 & mask = 0
  v.writeControl(R.VDATA1);
  assert.equal(v.readData(), 0xBB);
});

test('palette streams R, G, B and restarts on PAL_INDEX (§4.2, A6)', () => {
  const v = new VDP();
  put(v, R.PAL_INDEX, 255);
  v.writeControl(R.PAL_DATA); for (const b of [1, 2, 3, 4]) v.writeData(b);
  assert.deepEqual([...v.pal.subarray(765, 768)], [1, 2, 3]);
  assert.equal(v.pal[0], 4, 'index wrapped 255 -> 0');
  assert.deepEqual(get(v, R.PAL_INDEX), [0]);
  put(v, R.PAL_INDEX, 255);
  v.writeControl(R.PAL_DATA);
  assert.deepEqual([v.readData(), v.readData(), v.readData()], [1, 2, 3]);
});

test('default palette: xterm values (§5)', () => {
  assert.deepEqual(palRgb(4), [0, 0, 0xee]);
  assert.deepEqual(palRgb(12), [0x5c, 0x5c, 0xff]);
  assert.deepEqual(palRgb(16 + 36 * 5 + 6 * 1 + 0), [0xff, 0x5f, 0]);
  assert.deepEqual(palRgb(255), [0xee, 0xee, 0xee]);
});

test('power-on screen: banner, then spaces in 0x47; fonts at the top of VRAM (§5)', () => {
  const v = new VDP();
  const text = String.fromCharCode(...Array.from({ length: 21 }, (_, i) => v.vram[i * 2]));
  assert.equal(text, 'COSMAC VDP v0.3  256K');
  assert.deepEqual([v.vram[42], v.vram[43], v.vram[4798], v.vram[4799]], [0x20, 0x47, 0x20, 0x47]);
  assert.deepEqual([...v.vram.subarray(0x3F000, 0x40000)], [...FONT16]);
  v.runFrame();
  assert.deepEqual(rgb(v, 639, 479), palRgb(4), 'background blue');
  const [c, r] = lit(0x43);                       // 'C' at cell 0, in colour 7
  assert.deepEqual(rgb(v, c, r), palRgb(7));
});

test('CTRL.RESET restores registers but keeps VRAM; selection back to 0 (§5)', () => {
  const v = new VDP();
  v.vram[0] = 0x41;
  put(v, R.BACKDROP, 9);
  put(v, R.PAL_INDEX, 0); v.writeControl(R.PAL_DATA); v.writeData(0x12);
  put(v, R.CTRL, 0x80);
  assert.equal(v.sel, 0);
  assert.deepEqual(get(v, R.BACKDROP), [4]);
  assert.equal(v.pal[0], 0);
  assert.equal(v.vram[0], 0x41);
});

test('shadow registers apply at vertical blank; AUTO off waits for COMMIT (§4.4)', () => {
  const v = new VDP();
  put(v, R.CTRL, 0x04);                           // AUTO off, DISPLAY on
  put(v, R.BACKDROP, 9);
  v.runFrame();
  assert.equal(v.active[R.BACKDROP], 4, 'no commit: unchanged');
  put(v, R.CTRL, 0x05);                           // COMMIT
  assert.equal(v.readStatus() & ST_COMMIT, ST_COMMIT);
  assert.deepEqual(get(v, R.CTRL), [0x05]);
  v.runFrame();
  assert.equal(v.active[R.BACKDROP], 9);
  assert.equal(v.readStatus() & ST_COMMIT, 0);
});

test('VBLANK is lines 480-524 (§2.3)', () => {
  const v = new VDP();
  v.advance(480 * LINE_DOTS - 1);
  assert.equal(v.readStatus() & ST_VBLANK, 0);
  v.advance(1);
  assert.equal(v.readStatus() & ST_VBLANK, ST_VBLANK);
  v.advance(45 * LINE_DOTS - 1);
  assert.equal(v.readStatus() & ST_VBLANK, ST_VBLANK);
  v.advance(1);
  assert.equal(v.readStatus() & ST_VBLANK, 0, 'line 0 again');
});

test('the vertical-blank event is the start of line 480: IRQ latch and shadow apply (§2.3, §4.4)', () => {
  const v = new VDP();
  put(v, R.IRQ_STATUS, 7);
  put(v, R.BACKDROP, 9);
  v.advance(480 * LINE_DOTS - 1);
  assert.equal(get(v, R.IRQ_STATUS)[0] & IRQ_VBLANK, 0);
  assert.equal(v.active[R.BACKDROP], 4);
  v.advance(1);
  assert.equal(get(v, R.IRQ_STATUS)[0] & IRQ_VBLANK, IRQ_VBLANK);
  assert.equal(v.active[R.BACKDROP], 9);
});

test('interrupts latch whether enabled or not; /INT needs the enable (§4.5)', () => {
  const v = new VDP();
  v.runFrame();
  // IRQ_LINE defaults to 0, so the line match latches at every line 0 as well.
  assert.deepEqual(get(v, R.IRQ_STATUS), [IRQ_VBLANK | IRQ_LINE]);
  assert.equal(v.irq(), false);
  put(v, R.IRQ_ENABLE, IRQ_VBLANK);
  assert.equal(v.irq(), true);
  assert.equal(v.readStatus() & ST_IRQ, ST_IRQ);
  put(v, R.IRQ_STATUS, IRQ_VBLANK);
  assert.equal(v.irq(), false);
});

test('line match sets IRQ bit 1 and STATUS.LINE until line 0 (§4.1, §4.5)', () => {
  const v = new VDP();
  assert.equal(v.readStatus() & ST_LINE, ST_LINE, 'IRQ_LINE 0 matched at power-on');
  put(v, R.IRQ_LINE, ...le16(100));
  v.advance(FRAME_DOTS);                           // through line 0: cleared, 0 != 100
  assert.equal(v.readStatus() & ST_LINE, 0);
  v.advance(100 * LINE_DOTS - 1);
  assert.equal(v.readStatus() & ST_LINE, 0);
  v.advance(1);
  assert.equal(v.readStatus() & ST_LINE, ST_LINE);
  assert.equal(get(v, R.IRQ_STATUS)[0] & IRQ_LINE, IRQ_LINE);
  v.advance(FRAME_DOTS - 100 * LINE_DOTS);         // to line 0
  assert.equal(v.readStatus() & ST_LINE, 0);
});

test('FLAG_SRC picks the STATUS bit that pulls /FLAG low (§4.5)', () => {
  const v = new VDP();
  assert.equal(v.flag(), false);
  v.advance(480 * LINE_DOTS);
  assert.equal(v.flag(), true, 'vertical blank by default');
  put(v, R.FLAG_SRC, 4);
  assert.equal(v.flag(), false, 'reserved source: released');
});

// A frame with L1 off and L0 set up by `regs` (layer register bytes from TYPE on).
function frameWith(setup) {
  const v = new VDP();
  put(v, R.L1, 0);
  setup(v);
  v.runFrame(); v.runFrame();                      // second frame shows the new registers
  return v;
}

test('bitmap: 1 bpp, MSB first, PAL_OFFSET, scale and window (§2)', () => {
  const v = frameWith(v => {
    v.vram[0x1000] = 0b10000000;
    put(v, R.WINDOW, ...le16(64), ...le16(112), ...le16(512), ...le16(256));   // CHIP-8 style
    put(v, R.L0, 0x01, 0x33, 0x00, 0x10, 0x00, 0, 0, 0, 0, 0, 0, 0, 0, 200);  // 1 bpp, x8 x8, BASE 0x1000
  });
  assert.deepEqual(rgb(v, 64, 112), palRgb(201), 'pixel (0,0) is value 1 + PAL_OFFSET 200');
  assert.deepEqual(rgb(v, 71, 119), palRgb(201), 'covers 8 x 8 output pixels');
  assert.deepEqual(rgb(v, 72, 112), palRgb(200), 'pixel (1,0) is value 0 + 200');
  assert.deepEqual(rgb(v, 63, 112), palRgb(4), 'left of the window: backdrop');
});

test('natural stride and wrap-around scrolling (§2.2)', () => {
  const v = frameWith(v => {
    // 8 bpp at x16: window 640 x 480 -> 40 x 30, natural stride 40, rows 30.
    for (let y = 0; y < 30; y++) for (let x = 0; x < 40; x++) v.vram[0x2000 + y * 40 + x] = (x + y * 3) & 255;
    put(v, R.L0, 0x0D, 0x44, 0x00, 0x20, 0x00, 0, 0, 0, 0, ...le16(39), ...le16(29));
  });
  // Scrolled by (39, 29): window pixel (0,0) shows layer (39, 29); (1,1) wraps to (0, 0).
  assert.deepEqual(rgb(v, 0, 0), palRgb((39 + 29 * 3) & 255));
  assert.deepEqual(rgb(v, 16, 16), palRgb(0));
});

test('text console scrolls by SCROLL_Y with natural ROWS wrap (§2.2)', () => {
  const v = new VDP();
  v.vram[0] = 0x41;                                // 'A' over the 'C' at row 0, column 0
  put(v, R.L1 + L.SCROLL_Y, ...le16(16));          // one 8 x 16 row
  v.runFrame(); v.runFrame();
  // Row 0 of the map is now the bottom screen row (row 29: y 464-479).
  const [c, r] = lit(0x41);
  assert.deepEqual(rgb(v, c, 464 + r), palRgb(7));
  assert.deepEqual(rgb(v, 0, 0), palRgb(4), 'top row is map row 1: blank');
});

test('transparency on both layers tests the raw value (§2.2)', () => {
  const v = frameWith(v => {
    put(v, R.BACKDROP, 9);
    // L0: 8 bpp bitmap at x16, all 0 but transparent -> backdrop shows.
    put(v, R.L0, 0x2D, 0x44, 0x00, 0x40, 0x00);
    // L1: 1 bpp bitmap with PAL_OFFSET 50; raw 0 transparent even though index would be 50.
    v.vram[0x5000] = 0x80;
    put(v, R.L1, 0x21, 0x44, 0x00, 0x50, 0x00, 0, 0, 0, 0, 0, 0, 0, 0, 50);
  });
  assert.deepEqual(rgb(v, 0, 0), palRgb(51), 'L1 value 1');
  assert.deepEqual(rgb(v, 16, 0), palRgb(9), 'L1 and L0 transparent: backdrop');
});

test('tiles: number, flips, palette bank at 2 bpp (§2.2)', () => {
  const v = frameWith(v => {
    const pat = 0x8000;                              // PATTERN = 0x0080 -> 0x8000
    v.vram[pat + 5 * 16] = 0b01000000;               // tile 5, 2 bpp, row 0: pixel 0 = 1
    v.vram[0x6000] = 5; v.vram[0x6001] = 0x30;       // tile 5, bank 3, no flip
    v.vram[0x6002] = 5; v.vram[0x6003] = 0x0C;       // tile 5, both flips, bank 0
    put(v, R.L0, 0x07, 0x00, 0x00, 0x60, 0x00, 0x80, 0x00);
  });
  assert.deepEqual(rgb(v, 0, 0), palRgb(3 * 4 + 1), 'bank 3 x 4 + value 1');
  assert.deepEqual(rgb(v, 8 + 7, 7), palRgb(1), 'flipped: pixel (0,0) lands at (7,7)');
  assert.deepEqual(rgb(v, 8, 0), palRgb(0));
});

test('a layer that works out to zero width shows nothing (§2.2)', () => {
  const v = frameWith(v => put(v, R.L0, 0x02, 0x00, 0, 0, 0, 0xF0, 0x03, 1, 0));   // text, STRIDE 1
  assert.deepEqual(rgb(v, 0, 0), palRgb(4));
});

test('blitter: fill, overlapping copy, copy skipping a value, done IRQ (§4.6)', () => {
  const v = new VDP();
  const blt = (src, dst, w, h, ss, ds, value, op) =>
    put(v, R.BLT_SRC, ...[src, dst].flatMap(a => [a & 255, (a >> 8) & 255, a >> 16]),
        ...le16(w), ...le16(h), ...le16(ss), ...le16(ds), value, op);
  blt(0, 0x10000, 4, 2, 0, 16, 7, 0);               // clear of the power-on text map
  assert.deepEqual([...v.vram.subarray(0x10000, 0x10005)], [7, 7, 7, 7, 0]);
  assert.deepEqual([...v.vram.subarray(0x10010, 0x10014)], [7, 7, 7, 7]);
  assert.equal(get(v, R.IRQ_STATUS)[0] & IRQ_BLIT, IRQ_BLIT);
  v.vram.set([1, 2, 3, 4, 5], 0x12000);
  blt(0x12000, 0x12001, 5, 1, 0, 0, 0, 1);
  assert.deepEqual([...v.vram.subarray(0x12000, 0x12006)], [1, 1, 2, 3, 4, 5], 'overlap-safe');
  v.vram.set([9, 0, 9], 0x13000); v.vram.set([5, 5, 5], 0x13100);
  blt(0x13000, 0x13100, 3, 1, 0, 0, 0, 2);
  assert.deepEqual([...v.vram.subarray(0x13100, 0x13103)], [9, 5, 9]);
});
