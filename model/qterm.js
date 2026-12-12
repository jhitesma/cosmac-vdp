// The Q terminal (SPEC §3.5, experimental): serial text and Tektronix 4014
// graphics that the host sends on its Q output, drawn by the card into its
// own layers. A line-for-line port of the firmware's C (firmware/src/
// qterm.c, term.c, tek.c and the routing in qterm_rp.c); make test checks
// that both draw the same frame from web/examples/tekdemo.asm.
//
// Use: new QTerminal(vdp); then edge(level, us) on every change of Q
// (level 1 = Q on) with the time in microseconds, and poll(us) now and then.

import { FONT16 } from './fonts.js';
import { Regis } from './regis.js';

export const BAUD = 1200;
export const TEK_BASE = 0x10000;

// ---- the serial decoder (qterm.c): 8N1, LSB first, Q on = start and 0 bits;
// 1200, 2400, 4800 or 9600 baud, found by itself ----
const RATES = [1200, 2400, 4800, 9600];
const bitUs16 = baud => Math.floor((16_000_000 + Math.floor(baud / 2)) / baud);
const u32 = v => v >>> 0;
const s32 = v => v | 0;

export class SerialDecoder {
  constructor(baud = BAUD) {
    this.level = 0; this.state = 0; this.tStart = 0; this.k = 0; this.byte = 0; this.errors = 0;
    this.tEdge = 0; this.badRun = 0; this.edges = [];
    this.setRate(Math.max(0, RATES.indexOf(baud)));
  }
  setRate(r) { this.rate = r; this.bitUs16 = bitUs16(RATES[r]); }
  get baud() { return RATES[this.rate]; }
  sampleAt(k) { return u32(this.tStart + Math.trunc((2 * k + 3) * this.bitUs16 / 32)); }
  framingError() {
    this.errors++;
    if (++this.badRun >= 2 && this.rate > 0) { this.setRate(0); this.badRun = 0; }
  }
  advance(t, out) {
    while (this.state === 1 && s32(t - this.sampleAt(this.k)) > 0) {
      const bit = this.level ? 0 : 1;           // Q off = 1
      if (this.k < 0) {
        if (bit) { this.errors++; this.state = 0; }     // a glitch, not a start bit
      } else if (this.k < 8) {
        this.byte |= bit << this.k;
      } else if (bit) {
        out.push(this.byte); this.badRun = 0; this.state = 0;
      } else {
        this.framingError(); this.state = 2;    // framing error: wait for Q off
      }
      this.k++;
    }
  }
  edgeCore(level, t, out) {
    this.advance(t, out);
    this.level = level;
    if (this.state === 2 && !level) this.state = 0;
    else if (this.state === 0 && level) { this.state = 1; this.tStart = t; this.k = -1; this.byte = 0; this.edges = []; }
    if (this.state === 1 && this.edges.length < 12) this.edges.push([level, t]);
  }
  edge(level, t, out) {
    t = u32(t);
    const w = u32(t - this.tEdge);
    this.tEdge = t;
    if (this.state === 0 && level && w > 1_000_000) this.setRate(0);   // idle: start from 1200 again
    if (this.state === 1 && w * 16 * 4 < this.bitUs16 * 3) {
      for (let r = RATES.length - 1; r > this.rate; r--) {
        const b = bitUs16(RATES[r]);
        if (w * 16 * 10 > b * 7 && w * 16 * 10 < b * 13) {
          const edges = this.edges;
          this.setRate(r); this.state = 0; this.level = 0;
          for (const [l, et] of edges) this.edgeCore(l, et, out);
          this.edgeCore(level, t, out);
          return;
        }
      }
    }
    this.edgeCore(level, t, out);
  }
  poll(t, out) { this.advance(u32(t), out); }
}

// ---- text into the power-on text map (term.c): 80 x 30 at 0, attribute 0x47 ----
const COLS = 80, ROWS = 30;
export class TextTerminal {
  constructor(vdp) { this.v = vdp; this.cx = 0; this.cy = 0; this.attr = 0x47; }
  cell(x, y) { return (y * COLS + x) * 2; }
  clearRow(y) { const r = this.v.vram; for (let x = 0; x < COLS; x++) { r[this.cell(x, y)] = 0x20; r[this.cell(x, y) + 1] = this.attr; } }
  // Over a picture: backgrounds transparent (attribute 0x07), the map's too.
  overPicture() {
    this.attr = 0x07;
    for (let i = 0; i < COLS * ROWS; i++) this.v.vram[i * 2 + 1] &= 0x0F;
  }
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
        this.v.vram[this.cell(this.cx, this.cy) + 1] = this.attr;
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

// ---- the routing (screen.c): ReGIS (ESC P p ... ESC \), then Tek, then text ----
export class QTerminal {
  constructor(vdp, { baud = BAUD, onText = null } = {}) {
    this.v = vdp;
    this.serial = new SerialDecoder(baud);
    this.text = new TextTerminal(vdp);
    this.tek = new Tek(vdp);
    this.regis = new Regis(vdp);
    this.regis.onShow = () => this.text.overPicture();
    this.active = false;
    this.onText = onText;               // optional: each text byte (a console, say)
    this.bytes = 0;
    this.esc = false;                   // an ESC waiting for the next byte
    this.dcs = 0;                       // 1 collecting a DCS's parameters, 2 skipping a DCS that isn't ReGIS
    this.dcsParam = 0;
    this.inRegis = false;
    this.seen = vdp.resets;             // the card's reset count when last looked at
  }
  reset() {                             // ESC c (RIS): the card's power-on registers, all modes off
    this.v.reset();
    this.forget();
  }
  forget() {                            // the terminal's state after a reset (§3.5)
    this.regis.reset(); this.regis.shown = false;
    this.tek.on = false;
    this.text.attr = 0x47;
    this.active = false; this.inRegis = false; this.dcs = 0; this.esc = false;
  }
  route(b) {                            // a reset from outside (CTRL.RESET, /CLEAR) since the last byte: forget
    if (this.v.resets !== this.seen) this.forget();
    this.routeByte(b);
    this.seen = this.v.resets;          // the terminal's own resets (ESC c, ESC ETX) don't count
  }
  routeByte(b) {
    if (this.dcs === 1) {               // ESC P params ... final
      if (b >= 48 && b <= 57) { this.dcsParam = this.dcsParam * 10 + b - 48; return; }
      if (b === 59) return;
      if (b >= 0x40 && b <= 0x7E) {
        this.dcs = 0;
        if (b === 0x70) { this.inRegis = true; this.regis.enter(this.dcsParam); }
        else this.dcs = 2;
      }
      return;
    }
    if (this.esc) {
      this.esc = false;
      if (b === 0x50) { this.dcs = 1; this.dcsParam = 0; return; }
      if (b === 0x5C) { if (this.inRegis) { this.regis.leave(); this.inRegis = false; } this.dcs = 0; return; }
      if (b === 0x63) { this.reset(); return; }
      if (this.dcs === 2 || this.inRegis) return;
      this.tek.byte(0x1B);              // Tek's own escapes (ESC FF, ESC ETX, CSI)
      this.other(b);
      return;
    }
    if (b === 0x1B) { this.esc = true; return; }
    if (this.dcs === 2) return;         // inside another DCS: until ST
    if (this.inRegis) { this.regis.byte(b); return; }
    this.other(b);
  }
  other(b) {
    const wasTek = this.tek.on;
    const graphics = this.tek.byte(b);
    if (wasTek && !this.tek.on) this.active = false;
    if (graphics) return;
    if (!this.active) { this.active = true; this.text.init(); }
    this.text.putc(b);
    if (this.onText) this.onText(b);
  }
  emit(out) { for (const b of out) { this.bytes++; this.route(b); } }
  edge(level, us) { const out = []; this.serial.edge(level, us, out); this.emit(out); }
  poll(us) { const out = []; this.serial.poll(us, out); this.emit(out); }
}
