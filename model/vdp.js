// COSMAC VDP reference model: the card as SPEC.md v0.3 describes it.
// Section numbers (§) refer to SPEC.md. Where this file and the spec disagree,
// the spec is right and this file has a bug.
//
// The host side is four calls: writeData / readData (port P), writeControl /
// readStatus (port P + 1). Time moves with advance(dots), in pixel clocks of the
// 25.2 MHz video timing (§2.3); model/machine.js converts 1802 machine cycles.
// Outputs: `frame` (640 x 480 RGBA, finished at the start of each vertical blank),
// irq() and flag() (true while /INT or /FLAG is pulled low).

import { FONT8, FONT16 } from './fonts.js';

export const VERSION = 0x03;                   // §4.2: major x 16 + minor
export const W = 640, H = 480;
export const LINE_DOTS = 800, FRAME_LINES = 525, VBLANK_LINE = 480;   // §2.3
export const FRAME_DOTS = LINE_DOTS * FRAME_LINES;

// Register addresses (§4.2).
export const R = {
  ID: 0x00, VERSION: 0x04, VRAM_SIZE: 0x05, CAPS: 0x06, PORT: 0x07, CTRL: 0x08,
  IRQ_ENABLE: 0x09, IRQ_STATUS: 0x0A, IRQ_LINE: 0x0B, FLAG_SRC: 0x0D, BACKDROP: 0x0E,
  ADDR0: 0x10, STEP0: 0x13, VDATA0: 0x15, ADDR1: 0x18, STEP1: 0x1B, VDATA1: 0x1D,
  PAL_INDEX: 0x20, PAL_DATA: 0x21, WINDOW: 0x28, L0: 0x30, L1: 0x40,
  BLT_SRC: 0x60, BLT_DST: 0x63, BLT_W: 0x66, BLT_H: 0x68, BLT_SSTRIDE: 0x6A,
  BLT_DSTRIDE: 0x6C, BLT_VALUE: 0x6E, BLT_OP: 0x6F, CLKOUT: 0x0F, HOSTCLK: 0x70,
};
export const CAPS_CLKOUT = 0x10;               // §4.2, §4.7
// Offsets within a layer's 16 registers.
export const L = { TYPE: 0, SCALE: 1, BASE: 2, PATTERN: 5, STRIDE: 7, SCROLL_X: 9,
                   SCROLL_Y: 11, PAL_OFFSET: 13, ROWS: 14 };

export const CTRL_COMMIT = 0x01, CTRL_AUTO = 0x02, CTRL_DISPLAY = 0x04, CTRL_RESET = 0x80;
export const ST_VBLANK = 0x80, ST_BUSY = 0x40, ST_IRQ = 0x20, ST_LINE = 0x10, ST_COMMIT = 0x08;
export const IRQ_VBLANK = 1, IRQ_LINE = 2, IRQ_BLIT = 4;

// Writable registers; everything else is read-only or reserved (reads 0, writes ignored).
const WRITABLE = new Uint8Array(256);
for (const a of [0x08, 0x09, 0x0A, 0x0B, 0x0C, 0x0D, 0x0E, 0x20, 0x21]) WRITABLE[a] = 1;
for (let a = 0x10; a <= 0x15; a++) WRITABLE[a] = 1;
for (let a = 0x18; a <= 0x1D; a++) WRITABLE[a] = 1;
for (let a = 0x28; a <= 0x4F; a++) WRITABLE[a] = 1;
for (let a = 0x60; a <= 0x6F; a++) WRITABLE[a] = 1;
// Shadowed registers (§4.2 "S"): BACKDROP, WINDOW, L0, L1.
const SHADOWED = [0x0E, ...range(0x28, 0x4F)];
const STREAM = new Set([R.VDATA0, R.VDATA1, R.PAL_DATA]);

function range(a, b) { const r = []; for (let i = a; i <= b; i++) r.push(i); return r; }

// §5: xterm's 256-colour palette.
export function defaultPalette() {
  const p = new Uint8Array(768);
  const base16 = [0x000000, 0xcd0000, 0x00cd00, 0xcdcd00, 0x0000ee, 0xcd00cd, 0x00cdcd, 0xe5e5e5,
                  0x7f7f7f, 0xff0000, 0x00ff00, 0xffff00, 0x5c5cff, 0xff00ff, 0x00ffff, 0xffffff];
  const put = (i, rgb) => { p[i * 3] = rgb >> 16; p[i * 3 + 1] = (rgb >> 8) & 255; p[i * 3 + 2] = rgb & 255; };
  base16.forEach((c, i) => put(i, c));
  const lv = n => (n ? 55 + 40 * n : 0);
  for (let r = 0; r < 6; r++) for (let g = 0; g < 6; g++) for (let b = 0; b < 6; b++)
    put(16 + 36 * r + 6 * g + b, (lv(r) << 16) | (lv(g) << 8) | lv(b));
  for (let i = 0; i < 24; i++) { const v = 8 + 10 * i; put(232 + i, (v << 16) | (v << 8) | v); }
  return p;
}

export class VDP {
  constructor({ vramSize = 256 * 1024, port = 2, caps = 0x13 } = {}) {
    if (vramSize & (vramSize - 1) || vramSize < 256 * 1024) throw new Error('VRAM size: a power of two, at least 256 KiB');
    this.vramSize = vramSize; this.mask = vramSize - 1;
    this.port = port; this.caps = caps;
    this.vram = new Uint8Array(vramSize);
    this.regs = new Uint8Array(256);           // written values; shadowed ones pending
    this.active = new Uint8Array(256);         // shadowed registers as displayed
    this.pal = new Uint8Array(768);
    this.palNext = new Map();                  // index -> [r, g, b] at the next vertical blank
    this.frame = new Uint8ClampedArray(W * H * 4);
    this.onFrame = null;                       // called at the start of each vertical blank
    this.dot = 0;                              // position in the frame, 0 .. FRAME_DOTS - 1
    this.frames = 0;
    // §4.7: the host's clock, which whoever runs the model tells it (model/machine.js sets
    // hostHz; 0 = stopped), measured at each vertical blank; onClkout(units) is called when
    // CLKOUT changes, so a host clocked by the card can follow it
    this.hostHz = 0;
    this.hostclk = 0; this.hostHi = 0;
    this.onClkout = null;
    this.powerOn();
  }

  // ---- power-on and reset (§5) ----

  powerOn() {
    this.vram.fill(0);
    this.vram.set(FONT8, this.vramSize - 6 * 1024);
    this.vram.set(FONT16, this.vramSize - 4 * 1024);
    for (let i = 0; i < 80 * 30; i++) { this.vram[i * 2] = 0x20; this.vram[i * 2 + 1] = 0x47; }
    const banner = `COSMAC VDP v${VERSION >> 4}.${VERSION & 15}  ${this.vramSize >> 10}K`;
    for (let i = 0; i < banner.length; i++) this.vram[i * 2] = banner.charCodeAt(i);
    this.clkout = this.caps & CAPS_CLKOUT ? 18 : 0;   // §4.7: power-on only, not reset()
    this.dot = 0;
    this.reset();
    this.lineStart(0);                         // the raster starts at the top of line 0
  }

  // CTRL.RESET and /CLEAR: registers, palette and shadow state; VRAM untouched.
  reset() {
    this.resets = (this.resets | 0) + 1;      // the Q terminal watches this (§3.5)
    const g = this.regs;
    g.fill(0);
    g[R.CTRL] = CTRL_AUTO | CTRL_DISPLAY;
    g[R.BACKDROP] = 4;
    g[R.STEP0] = 1; g[R.STEP1] = 1;
    this.put16(R.WINDOW + 4, W); this.put16(R.WINDOW + 6, H);
    g[R.L1 + L.TYPE] = 0x12;
    this.put16(R.L1 + L.PATTERN, (this.vramSize - 4 * 1024) >> 8);
    this.active.set(g);
    this.pal.set(defaultPalette());
    this.palNext.clear();
    this.commit = false;
    this.lineSeen = false;
    this.sel = 0;
    this.palSub = 0;
    this.prefetch = [0, 0];
    this.fetch(0); this.fetch(1);
  }

  // ---- host side (§4) ----

  writeControl(v) { this.sel = v & 0xFF; }

  readStatus() {
    const line = Math.floor(this.dot / LINE_DOTS);
    return (line >= VBLANK_LINE ? ST_VBLANK : 0) | (this.irq() ? ST_IRQ : 0) |
           (this.lineSeen ? ST_LINE : 0) | (this.commit ? ST_COMMIT : 0);
  }

  writeData(v) {
    const a = this.sel;
    if (a === R.CTRL && (v & CTRL_RESET)) { this.reset(); return; }   // §5: selection back to 0x00
    this.writeReg(a, v & 0xFF);
    if (!STREAM.has(a)) this.sel = (a + 1) & 0xFF;
  }

  readData() {
    const a = this.sel;
    const v = this.readReg(a);
    if (!STREAM.has(a)) this.sel = (a + 1) & 0xFF;
    return v;
  }

  // The 1802's view: OUT/INP on ports P and P + 1. Returns undefined for other ports.
  out(n, v) {
    if (n === this.port) this.writeData(v);
    else if (n === this.port + 1) this.writeControl(v);
  }
  inp(n) {
    if (n === this.port) return this.readData();
    if (n === this.port + 1) return this.readStatus();
    return undefined;
  }

  irq() { return (this.regs[R.IRQ_STATUS] & this.regs[R.IRQ_ENABLE] & 7) !== 0; }   // §4.5

  flag() {                                                        // §4.5: FLAG_SRC picks a STATUS bit
    const st = this.readStatus();
    switch (this.regs[R.FLAG_SRC]) {
      case 0: return (st & ST_VBLANK) !== 0;
      case 1: return (st & ST_IRQ) !== 0;
      case 2: return (st & ST_BUSY) !== 0;
      case 3: return (st & ST_LINE) !== 0;
      default: return false;
    }
  }

  // The byte an INP P would return now, without the read's side effects: what a
  // card stages for its next INP (the firmware's vdp_peek_data). Used by the
  // timing model (cardtiming.js); the host never sees it.
  peekData() {
    const a = this.sel;
    switch (a) {
      case R.VDATA0: return this.prefetch[0];
      case R.VDATA1: return this.prefetch[1];
      case R.HOSTCLK: return this.hostclk & 0xFF;
      case R.PAL_DATA: return this.pal[this.regs[R.PAL_INDEX] * 3 + this.palSub];
    }
    return this.readReg(a);               // the others have no side effects
  }

  readReg(a) {
    const g = this.regs;
    if (a <= 3) return 'CVDP'.charCodeAt(a);
    switch (a) {
      case R.VERSION: return VERSION;
      case R.VRAM_SIZE: return (this.vramSize >> 16) & 0xFF;
      case R.CAPS: return this.caps;
      case R.PORT: return this.port;
      case R.CLKOUT: return this.clkout;
      case R.HOSTCLK: this.hostHi = this.hostclk >> 8; return this.hostclk & 0xFF;   // latches 0x71
      case R.HOSTCLK + 1: return this.hostHi;
      case R.CTRL: return (this.commit ? CTRL_COMMIT : 0) | (g[R.CTRL] & (CTRL_AUTO | CTRL_DISPLAY));
      case R.VDATA0: return this.streamRead(0);
      case R.VDATA1: return this.streamRead(1);
      case R.PAL_DATA: {
        const v = this.pal[g[R.PAL_INDEX] * 3 + this.palSub];
        this.palStep();
        return v;
      }
    }
    return WRITABLE[a] ? g[a] : 0;
  }

  writeReg(a, v) {
    const g = this.regs;
    if (a === R.CLKOUT) {                                         // §4.7
      if (v && this.caps & CAPS_CLKOUT && v !== this.clkout) { this.clkout = v; if (this.onClkout) this.onClkout(v); }
      return;
    }
    if (!WRITABLE[a]) return;
    if (a >= 0x60 && a <= 0x6F && this.busy) return;              // §4.6: ignored while busy
    switch (a) {
      case R.CTRL:
        if (v & CTRL_RESET) { this.reset(); return; }
        g[a] = v & (CTRL_AUTO | CTRL_DISPLAY);
        if (v & CTRL_COMMIT) this.commit = true;
        return;
      case R.IRQ_STATUS: g[a] &= ~v; return;                      // write 1 to clear
      case R.VDATA0: return this.streamWrite(0, v);
      case R.VDATA1: return this.streamWrite(1, v);
      case R.PAL_INDEX: g[a] = v; this.palSub = 0; return;
      case R.PAL_DATA: this.pal[g[R.PAL_INDEX] * 3 + this.palSub] = v; this.palStep(); return;
    }
    g[a] = v;
    if (a >= R.ADDR0 && a <= R.ADDR0 + 2) this.fetch(0);         // §4.3: restart and prefetch
    else if (a >= R.ADDR1 && a <= R.ADDR1 + 2) this.fetch(1);
    else if (a === R.BLT_OP) this.blit(v);
  }

  palStep() {
    if (++this.palSub === 3) { this.palSub = 0; this.regs[R.PAL_INDEX] = (this.regs[R.PAL_INDEX] + 1) & 0xFF; }
  }

  // ---- VRAM pointers (§4.3) ----

  ptrAddr(n) { return this.get24(n ? R.ADDR1 : R.ADDR0); }
  fetch(n) { this.prefetch[n] = this.vram[this.ptrAddr(n) & this.mask]; }
  ptrStep(n) {
    const step = this.get16(n ? R.STEP1 : R.STEP0);
    const signed = step & 0x8000 ? step - 0x10000 : step;
    this.put24(n ? R.ADDR1 : R.ADDR0, (this.ptrAddr(n) + signed) & 0xFFFFFF);
    this.fetch(n);
  }
  streamRead(n) { const v = this.prefetch[n]; this.ptrStep(n); return v; }
  streamWrite(n, v) { this.vram[this.ptrAddr(n) & this.mask] = v; this.ptrStep(n); }

  // ---- blitter (§4.6): finishes at once in the model ----

  get busy() { return false; }

  blit(op) {
    const g = this.get16.bind(this), m = this.mask, vr = this.vram;
    const src = this.get24(R.BLT_SRC), dst = this.get24(R.BLT_DST);
    const w = g(R.BLT_W), h = g(R.BLT_H), ss = g(R.BLT_SSTRIDE), ds = g(R.BLT_DSTRIDE);
    const value = this.regs[R.BLT_VALUE];
    if (op === 0) {
      for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) vr[(dst + y * ds + x) & m] = value;
    } else if (op === 1 || op === 2) {
      const buf = new Uint8Array(w * h);                          // read all, then write: overlap-safe
      for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) buf[y * w + x] = vr[(src + y * ss + x) & m];
      for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) {
        const b = buf[y * w + x];
        if (op === 1 || b !== value) vr[(dst + y * ds + x) & m] = b;
      }
    } else return;                                                // 3-255: nothing
    this.regs[R.IRQ_STATUS] |= IRQ_BLIT;
  }

  // ---- time (§2.3, §4.4, §4.5) ----

  advance(dots) {
    while (dots > 0) {
      const toLine = LINE_DOTS - (this.dot % LINE_DOTS);
      if (dots < toLine) { this.dot += dots; return; }
      dots -= toLine;
      this.dot = (this.dot + toLine) % FRAME_DOTS;
      this.lineStart(this.dot / LINE_DOTS);
    }
  }

  lineStart(line) {
    const g = this.regs;
    if (line === 0) this.lineSeen = false;
    if (line === this.get16(R.IRQ_LINE)) { this.lineSeen = true; g[R.IRQ_STATUS] |= IRQ_LINE; }
    if (line < VBLANK_LINE) this.renderLine(line);
    if (line === VBLANK_LINE) {
      g[R.IRQ_STATUS] |= IRQ_VBLANK;
      if ((g[R.CTRL] & CTRL_AUTO) || this.commit) {
        for (const a of SHADOWED) this.active[a] = g[a];
        this.commit = false;
      }
      this.latchPal();
      this.frames++;
      this.hostclk = Math.min(0xFFFF, Math.round(this.hostHz / 10000));   // §4.7
      if (this.onFrame) this.onFrame(this.frame);
    }
  }

  // Palette entries for the next vertical blank, all at once (the Q
  // terminal's ReGIS colour map, SPEC §3.5: colour cycling without tearing).
  setPalAtVblank(i, r, g, b) { this.palNext.set(i, [r, g, b]); }
  latchPal() {
    for (const [i, c] of this.palNext) this.pal.set(c, i * 3);
    this.palNext.clear();
  }

  // Run to the start of the next vertical blank, rendering a whole frame.
  runFrame() {
    const target = this.frames + 1;
    while (this.frames < target) this.advance(LINE_DOTS);
  }

  // ---- display (§2) ----

  layer(base) {
    const a = this.active, g16 = o => a[base + o] | (a[base + o + 1] << 8);
    const type = a[base + L.TYPE], kind = type & 3;
    if (kind === 0) return null;
    const ww = this.win.w, wh = this.win.h;
    const sc = a[base + L.SCALE];
    const sh = 1 << Math.min(sc & 7, 4), sv = 1 << Math.min((sc >> 4) & 7, 4);
    const bpp = 1 << ((type >> 2) & 3);
    const nw = Math.ceil(ww / sh), nh = Math.ceil(wh / sv);
    const cellH = kind === 2 ? ((type & 0x10) ? 16 : 8) : kind === 3 ? 8 : 1;
    let stride = g16(L.STRIDE), rows = g16(L.ROWS), widthPx;
    if (kind === 1) {
      if (!stride) stride = Math.ceil(nw * bpp / 8);
      widthPx = stride * 8 / bpp;
    } else {
      if (!stride) stride = 2 * Math.ceil(nw / 8);
      widthPx = Math.floor(stride / 2) * 8;
    }
    if (!rows) rows = Math.ceil(nh / cellH);
    const heightPx = rows * cellH;
    if (widthPx === 0 || heightPx === 0) return null;            // §2.2: shows nothing
    return {
      kind, bpp, cellH, sh, sv, stride, widthPx, heightPx,
      trans: (type & 0x20) !== 0,
      base: a[base + L.BASE] | (a[base + L.BASE + 1] << 8) | (a[base + L.BASE + 2] << 16),
      pattern: g16(L.PATTERN) << 8,
      sx: g16(L.SCROLL_X), sy: g16(L.SCROLL_Y), off: a[base + L.PAL_OFFSET],
    };
  }

  // Palette index of layer pixel at window position (wx, wy), or -1 if transparent.
  pixel(ly, wx, wy) {
    const vr = this.vram, m = this.mask;
    const x = (Math.floor(wx / ly.sh) + ly.sx) % ly.widthPx;
    const y = (Math.floor(wy / ly.sv) + ly.sy) % ly.heightPx;
    if (ly.kind === 1) {                                          // bitmap
      const bits = x * ly.bpp;
      const byte = vr[(ly.base + y * ly.stride + (bits >> 3)) & m];
      const v = (byte >> (8 - ly.bpp - (bits & 7))) & ((1 << ly.bpp) - 1);
      if (ly.trans && v === 0) return -1;
      return ly.bpp < 8 ? (v + ly.off) & 0xFF : v;
    }
    const e = ly.base + Math.floor(y / ly.cellH) * ly.stride + (x >> 3) * 2;
    if (ly.kind === 2) {                                          // text
      const code = vr[e & m], attr = vr[(e + 1) & m];
      const glyph = vr[(ly.pattern + code * ly.cellH + (y % ly.cellH)) & m];
      const nib = (glyph >> (7 - (x & 7))) & 1 ? attr & 15 : attr >> 4;
      if (ly.trans && nib === 0) return -1;
      return (ly.off + nib) & 0xFF;
    }
    const w = vr[e & m] | (vr[(e + 1) & m] << 8);                  // tile
    let tx = x & 7, ty = y & 7;
    if (w & 0x400) tx = 7 - tx;
    if (w & 0x800) ty = 7 - ty;
    const bits = tx * ly.bpp;
    const byte = vr[(ly.pattern + (w & 0x3FF) * 8 * ly.bpp + ty * ly.bpp + (bits >> 3)) & m];
    const v = (byte >> (8 - ly.bpp - (bits & 7))) & ((1 << ly.bpp) - 1);
    if (ly.trans && v === 0) return -1;
    if (ly.bpp === 8) return v;
    const mult = ly.bpp === 4 ? 16 : ly.bpp === 2 ? 4 : 2;
    return (ly.off + (w >> 12) * mult + v) & 0xFF;
  }

  renderLine(sy) {
    const a = this.active, f = this.frame, p = this.pal;
    const a16 = o => a[o] | (a[o + 1] << 8);
    this.win = { x: a16(R.WINDOW), y: a16(R.WINDOW + 2), w: a16(R.WINDOW + 4), h: a16(R.WINDOW + 6) };
    const back = a[R.BACKDROP];
    const show = (this.regs[R.CTRL] & CTRL_DISPLAY) !== 0;
    const wy = sy - this.win.y;
    const inRows = show && wy >= 0 && wy < this.win.h;
    const l0 = inRows ? this.layer(R.L0) : null, l1 = inRows ? this.layer(R.L1) : null;
    for (let sx = 0; sx < W; sx++) {
      let c = back;
      const wx = sx - this.win.x;
      if (inRows && wx >= 0 && wx < this.win.w) {
        let v = l1 ? this.pixel(l1, wx, wy) : -1;
        if (v < 0 && l0) v = this.pixel(l0, wx, wy);
        if (v >= 0) c = v;
      }
      const o = (sy * W + sx) * 4;
      f[o] = p[c * 3]; f[o + 1] = p[c * 3 + 1]; f[o + 2] = p[c * 3 + 2]; f[o + 3] = 255;
    }
  }

  // ---- little-endian register fields ----

  get16(a) { return this.regs[a] | (this.regs[a + 1] << 8); }
  get24(a) { return this.regs[a] | (this.regs[a + 1] << 8) | (this.regs[a + 2] << 16); }
  put16(a, v) { this.regs[a] = v & 0xFF; this.regs[a + 1] = (v >> 8) & 0xFF; }
  put24(a, v) { this.put16(a, v); this.regs[a + 2] = (v >> 16) & 0xFF; }
}
