// The Q terminal (SPEC §3.5, experimental): serial text and Tektronix 4014
// graphics that the host sends on its Q output, drawn by the card into its
// own layers. A line-for-line port of the firmware's C (firmware/src/
// qterm.c, term.c, tek.c and the routing in qterm_rp.c); make test checks
// that both draw the same frame from web/examples/tekdemo.asm.
//
// Use: new QTerminal(vdp); then edge(level, us) on every change of Q
// (level 1 = Q on) with the time in microseconds, and poll(us) now and then.

import { FONT16 } from './fonts.js';

export const BAUD = 1200;
export const TEK_BASE = 0x10000;

// ---- the serial decoder (qterm.c): 8N1, LSB first, Q on = start and 0 bits ----
export class SerialDecoder {
  constructor(baud = BAUD) {
    this.bitUs16 = Math.floor((16_000_000 + Math.floor(baud / 2)) / baud);
    this.level = 0; this.state = 0; this.tStart = 0; this.k = 0; this.byte = 0; this.errors = 0;
  }
  sampleAt(k) { return this.tStart + Math.floor((2 * k + 3) * this.bitUs16 / 32); }
  advance(t, out) {
    while (this.state === 1 && t - this.sampleAt(this.k) > 0) {
      const bit = this.level ? 0 : 1;           // Q off = 1
      if (this.k < 0) {
        if (bit) { this.errors++; this.state = 0; }     // a glitch, not a start bit
      } else if (this.k < 8) {
        this.byte |= bit << this.k;
      } else if (bit) {
        out.push(this.byte); this.state = 0;
      } else {
        this.errors++; this.state = 2;          // framing error: wait for Q off
      }
      this.k++;
    }
  }
  edge(level, t, out) {
    this.advance(t, out);
    this.level = level;
    if (this.state === 2 && !level) this.state = 0;
    else if (this.state === 0 && level) { this.state = 1; this.tStart = t; this.k = -1; this.byte = 0; }
  }
  poll(t, out) { this.advance(t, out); }
}

// ---- text into the power-on text map (term.c): 80 x 30 at 0, attribute 0x47 ----
const COLS = 80, ROWS = 30, ATTR = 0x47;
export class TextTerminal {
  constructor(vdp) { this.v = vdp; this.cx = 0; this.cy = 0; }
  cell(x, y) { return (y * COLS + x) * 2; }
  clearRow(y) { const r = this.v.vram; for (let x = 0; x < COLS; x++) { r[this.cell(x, y)] = 0x20; r[this.cell(x, y) + 1] = ATTR; } }
  init() { this.cx = 0; this.cy = 0; for (let y = 0; y < ROWS; y++) this.clearRow(y); }
  newline() {
    this.cx = 0;
    if (++this.cy < ROWS) return;
    this.cy = ROWS - 1;
    this.v.vram.copyWithin(0, this.cell(0, 1), this.cell(0, ROWS));
    this.clearRow(ROWS - 1);
  }
  putc(c) {
    switch (c) {
      case 13: this.cx = 0; return;
      case 10: this.newline(); return;
      case 8: if (this.cx) this.cx--; return;
      case 9: do this.putc(0x20); while (this.cx % 8); return;
      default:
        if (this.cx >= COLS) this.newline();
        this.v.vram[this.cell(this.cx, this.cy)] = c;
        this.v.vram[this.cell(this.cx, this.cy) + 1] = ATTR;
        this.cx++;
    }
  }
}

// ---- Tektronix 4014 (tek.c) ----
const W = 640, H = 480, STRIDE = W / 8, GREEN = 46;
const px = x => Math.trunc(x * 5 / 8);
const py = y => { const p = H - 1 - Math.trunc(y * 8 / 13); return p < 0 ? 0 : p; };

export class Tek {
  constructor(vdp) {
    this.v = vdp; this.on = false; this.mode = 0; this.dark = false; this.esc = 0; this.csi = '';
    this.lastTag = 0; this.hiy = 0; this.loy = 0; this.hix = 0;
    this.x = 0; this.y = 0; this.ax = 0; this.ay = 0; this.vectors = 0;
  }
  layers() {
    const g = this.v.regs, put16 = (a, v) => { g[a] = v & 0xFF; g[a + 1] = (v >> 8) & 0xFF; };
    g[0x0E] = 0;
    put16(0x28, 0); put16(0x2A, 0); put16(0x2C, W); put16(0x2E, H);
    g.fill(0, 0x30, 0x50);
    g[0x30] = 0x21;
    g[0x32] = TEK_BASE & 0xFF; g[0x33] = (TEK_BASE >> 8) & 0xFF; g[0x34] = (TEK_BASE >> 16) & 0xFF;
    g[0x3D] = GREEN - 1;
    g[0x40] = 0;
    g[0x08] |= 0x04;
    this.v.active[0x0E] = g[0x0E];
    this.v.active.set(g.subarray(0x28, 0x50), 0x28);
  }
  clear() {
    this.v.vram.fill(0, TEK_BASE, TEK_BASE + STRIDE * H);
    this.ax = 0; this.ay = 0; this.x = 0; this.y = 767;
  }
  enter() { if (this.on) return; this.on = true; this.mode = 0; this.clear(); this.layers(); }
  leave() { this.on = false; this.v.reset(); }
  plot(x, y) {
    if (x < 0 || x >= W || y < 0 || y >= H) return;
    this.v.vram[TEK_BASE + y * STRIDE + (x >> 3)] |= 0x80 >> (x & 7);
  }
  line(x0, y0, x1, y1) {
    const dx = Math.abs(x1 - x0), sx = x0 < x1 ? 1 : -1, dy = -Math.abs(y1 - y0), sy = y0 < y1 ? 1 : -1;
    let err = dx + dy;
    for (;;) {
      this.plot(x0, y0);
      if (x0 === x1 && y0 === y1) break;
      const e2 = 2 * err;
      if (e2 >= dy) { err += dy; x0 += sx; }
      if (e2 <= dx) { err += dx; y0 += sy; }
    }
  }
  glyph(c) {
    if (this.ax + 8 > W) { this.ax = 0; this.ay += 16; }
    if (this.ay + 16 > H) this.ay = 0;
    const r = this.v.vram;
    for (let row = 0; row < 16; row++) {
      const bits = FONT16[c * 16 + row], p = TEK_BASE + (this.ay + row) * STRIDE, x = this.ax;
      r[p + (x >> 3)] |= bits >> (x & 7);
      if (x & 7) r[p + (x >> 3) + 1] |= (bits << (8 - (x & 7))) & 0xFF;
    }
    this.ax += 8;
  }
  alphaAtBeam() { this.ax = px(this.x); this.ay = Math.max(0, py(this.y) - 15); }
  address(b) {
    const tag = b >> 5, v = b & 31;
    if (tag === 1) { if (this.lastTag === 3) this.hix = v; else this.hiy = v; }
    else if (tag === 3) this.loy = v;
    else {
      const x = this.hix << 5 | v, y = Math.min(this.hiy << 5 | this.loy, 779);
      if (this.mode === 1 && !this.dark) { this.line(px(this.x), py(this.y), px(x), py(y)); this.vectors++; }
      else if (this.mode === 2) this.plot(px(x), py(y));
      this.x = x; this.y = y; this.dark = false;
    }
    this.lastTag = tag;
  }
  // One byte; true if Tek took it, false if it is text for the terminal.
  byte(b) {
    if (this.esc === 2) {
      if (b >= 0x40 && b <= 0x7E) { this.esc = 0; if (b === 0x68 && this.csi === '?38') this.enter(); }
      else if (this.csi.length < 8) this.csi += String.fromCharCode(b);
      return true;
    }
    if (this.esc === 1) {
      this.esc = 0;
      if (b === 0x0C) { this.enter(); this.clear(); this.mode = 0; }
      else if (b === 0x03) { if (this.on) this.leave(); }
      else if (b === 0x5B) { this.esc = 2; this.csi = ''; }
      return true;
    }
    if (b === 0x1B) { this.esc = 1; return true; }
    if (!this.on) { if (b !== 0x1D) return false; this.enter(); }
    if (b >= 0x20 && this.mode !== 0) { this.address(b); return true; }
    switch (b) {
      case 0x1D: this.mode = 1; this.dark = true; this.lastTag = 0; break;
      case 0x1C: this.mode = 2; this.lastTag = 0; break;
      case 0x1F: if (this.mode !== 0) this.alphaAtBeam(); this.mode = 0; break;
      case 0x0D: if (this.mode !== 0) this.alphaAtBeam(); this.mode = 0; this.ax = 0; break;
      case 0x0A: if (this.mode === 0) { this.ay += 16; if (this.ay + 16 > H) this.ay = 0; } break;
      case 0x08: if (this.mode === 0 && this.ax >= 8) this.ax -= 8; break;
      default: if (b >= 0x20 && this.mode === 0) this.glyph(b);
    }
    return true;
  }
}

// ---- the routing (qterm_rp.c): Tek first, the rest to the text map ----
export class QTerminal {
  constructor(vdp, { baud = BAUD, onText = null } = {}) {
    this.serial = new SerialDecoder(baud);
    this.text = new TextTerminal(vdp);
    this.tek = new Tek(vdp);
    this.active = false;
    this.onText = onText;               // optional: each text byte (a console, say)
    this.bytes = 0;
  }
  emit(out) {
    for (const b of out) {
      this.bytes++;
      const wasTek = this.tek.on;
      const graphics = this.tek.byte(b);
      if (wasTek && !this.tek.on) this.active = false;
      if (graphics) continue;
      if (!this.active) { this.active = true; this.text.init(); }
      this.text.putc(b);
      if (this.onText) this.onText(b);
    }
  }
  edge(level, us) { const out = []; this.serial.edge(level, us, out); this.emit(out); }
  poll(us) { const out = []; this.serial.poll(us, out); this.emit(out); }
}
