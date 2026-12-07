// ReGIS graphics on the card (SPEC §3.5, experimental; plans/regis.md): the
// VT340's graphics language, from the host's Q terminal, drawn into L0 as a
// 640 x 480 4 bpp bitmap with the text layer printing over it. Written in a
// C-like style for a line-for-line port (firmware/src/regis.c); make test
// keeps both drawing the same frames. Integer arithmetic only.
//
// The reference: DEC, VT330/VT340 Programmer Reference Manual vol. 2,
// chapters 1-11 (vt100.net/docs/vt3xx-gp); implementation notes and the
// subset in plans/regis-reference.md. Coordinates are ReGIS's (default
// 0-799 x 0-479, y down) and map to the screen as x * 640/800, y * 1;
// curves are drawn in screen space, so a circle stays round.

import { FONT16 } from './fonts.js';

export const REGIS_BASE = 0x10000;
export const REGIS_PAL = 0xF0;              // the 16-entry colour map: palette 0xF0-0xFF
const W = 640, H = 480, STRIDE = 320;
const FILL_MAX = 1024, CURVE_MAX = 64, MACRO_BYTES = 10000, ITEMS_MAX = 48;   // limits, the same in regis.c
const wrap16 = v => (((v + 32768) % 65536) + 65536) % 65536 - 32768;

// sin(d) x 16384 for d = 0-90 degrees (rounded), shared with regis.c
const SIN = [0, 286, 572, 857, 1143, 1428, 1713, 1997, 2280, 2563, 2845, 3126, 3406, 3686, 3964, 4240,
  4516, 4790, 5063, 5334, 5604, 5872, 6138, 6402, 6664, 6924, 7182, 7438, 7692, 7943, 8192, 8438, 8682, 8923,
  9162, 9397, 9630, 9860, 10087, 10311, 10531, 10749, 10963, 11174, 11381, 11585, 11786, 11982, 12176, 12365,
  12551, 12733, 12911, 13085, 13255, 13421, 13583, 13741, 13894, 14044, 14189, 14330, 14466, 14598, 14726,
  14849, 14968, 15082, 15191, 15296, 15396, 15491, 15582, 15668, 15749, 15826, 15897, 15964, 16026, 16083,
  16135, 16182, 16225, 16262, 16294, 16322, 16344, 16362, 16374, 16382, 16384];
function isin(d) {
  d = ((d % 360) + 360) % 360;
  if (d <= 90) return SIN[d];
  if (d <= 180) return SIN[180 - d];
  if (d <= 270) return -SIN[d - 180];
  return -SIN[360 - d];
}
const icos = d => isin(d + 90);
const tdiv = (a, b) => Math.trunc(a / b);
function isqrt(n) { let r = Math.floor(Math.sqrt(n)); while (r * r > n) r--; while ((r + 1) * (r + 1) <= n) r++; return r; }

// VT340 default colour map, percent RGB (manual table 2-3)
const DEFAULT_MAP = [[0, 0, 0], [20, 20, 80], [80, 13, 13], [20, 80, 20], [80, 20, 80], [20, 80, 80], [80, 80, 20],
  [53, 53, 53], [26, 26, 26], [33, 33, 60], [60, 26, 26], [33, 60, 33], [60, 33, 60], [33, 60, 60], [60, 60, 33],
  [80, 80, 80]];
const LETTER = { D: [0, 0, 0], R: [100, 0, 0], G: [0, 100, 0], B: [0, 0, 100], C: [0, 100, 100],
  Y: [100, 100, 0], M: [100, 0, 100], W: [100, 100, 100] };
const PATTERN = [0x00, 0xFF, 0xF0, 0xE4, 0xAA, 0xEA, 0x88, 0x84, 0xC8, 0x86];
const PV = [[1, 0], [1, -1], [0, -1], [-1, -1], [-1, 0], [-1, 1], [0, 1], [1, 1]];

// DEC HLS (hue: blue 0, red 120, green 240) to percent RGB.
export function hlsToRgb(hd, l, s) {
  if (s === 0) return [l, l, l];
  const h = (hd + 240) % 360;                       // standard hue: red 0
  const q = l < 50 ? l * (100 + s) : (l + s) * 100 - l * s;   // 1/100 percent
  const p = 2 * l * 100 - q;
  const f = t => {
    t = ((t % 360) + 360) % 360;
    if (t < 60) return p + tdiv((q - p) * t, 60);
    if (t < 180) return q;
    if (t < 240) return p + tdiv((q - p) * (240 - t), 60);
    return p;
  };
  return [tdiv(f(h + 120), 100), tdiv(f(h), 100), tdiv(f(h - 120), 100)];
}

// ---- small parsers over a captured option group or coordinate ----
const isDigit = c => c >= 48 && c <= 57;
const isLetter = c => (c >= 65 && c <= 90) || (c >= 97 && c <= 122);
const upper = c => (c >= 97 && c <= 122 ? c - 32 : c);

// A number at s[i]: optional sign, digits, fraction, exponent; truncated to
// an integer. Returns [value, next index, had digits, had sign].
function number(s, i) {
  let sign = 1, signed = false;
  if (s[i] === 43 || s[i] === 45) { signed = true; if (s[i] === 45) sign = -1; i++; }
  let mant = 0, frac = 0, any = false;
  while (i < s.length && isDigit(s[i])) { if (mant < 1e9) mant = mant * 10 + s[i] - 48; i++; any = true; }
  if (s[i] === 46) {
    i++;
    while (i < s.length && isDigit(s[i])) { if (frac < 6) { mant = mant * 10 + s[i] - 48; frac++; } i++; any = true; }
  }
  if (any && (s[i] === 69 || s[i] === 101) && (isDigit(s[i + 1]) || ((s[i + 1] === 43 || s[i + 1] === 45) && isDigit(s[i + 2])))) {
    let es = 1; i++;
    if (s[i] === 43 || s[i] === 45) { if (s[i] === 45) es = -1; i++; }
    let e = 0;
    while (i < s.length && isDigit(s[i])) { if (e < 99) e = e * 10 + s[i] - 48; i++; }
    frac -= es * e;
  }
  let v = mant;
  while (frac > 0) { v = tdiv(v, 10); frac--; }
  while (frac < 0 && v < 1e9) { v *= 10; frac++; }
  return [sign * v, i, any, signed];
}

// Parse "[x,y]" contents (without brackets) against a reference point.
function coord(s, rx, ry) {
  let x = rx, y = ry, i = 0, part = 0;
  while (i <= s.length && part < 2) {
    while (i < s.length && s[i] === 32) i++;
    if (i >= s.length || s[i] === 44) { part++; i++; continue; }
    const [v, j, any, signed] = number(s, i);
    if (!any) { i = j + 1; continue; }
    if (part === 0) x = signed ? rx + v : v; else y = signed ? ry + v : v;
    i = j;
    while (i < s.length && s[i] !== 44) i++;
    part++; i++;
  }
  return [wrap16(x), wrap16(y)];
}

// The text in an option group as items: a letter, then a number and/or a
// nested group and/or brackets, as the manual's options are written.
function items(s) {
  const out = [];
  let i = 0;
  while (i < s.length && out.length < ITEMS_MAX) {
    const c = s[i];
    if (isLetter(c)) {
      const it = { k: upper(c), num: null, sub: null, br: [], digits: null };
      i++;
      while (i < s.length && s[i] === 32) i++;
      if (i < s.length && (isDigit(s[i]) || s[i] === 43 || s[i] === 45 || s[i] === 46)) {
        let d = i;
        while (d < s.length && isDigit(s[d])) d++;
        it.digits = s.subarray(i, d);           // as written (W(P) bit patterns keep their zeros)
        const [v, j, any] = number(s, i);
        if (any) it.num = v;
        i = j;
      }
      for (;;) {
        if (s[i] === 40) {                      // ( ... )
          let d = 1, j = i + 1, q = 0;
          while (j < s.length && d) {
            if (q) { if (s[j] === q) q = 0; } else if (s[j] === 39 || s[j] === 34) q = s[j];
            else if (s[j] === 40) d++; else if (s[j] === 41) d--;
            j++;
          }
          it.sub = s.subarray(i + 1, d ? j : j - 1);
          i = j;
        } else if (s[i] === 91) {               // [ ... ]
          let j = i + 1;
          while (j < s.length && s[j] !== 93) j++;
          it.br.push(s.subarray(i + 1, j));
          i = j + 1;
        } else break;
      }
      out.push(it);
    } else if (isDigit(c)) {                    // a bare number (S(M ... 3(AR)) continues M)
      const [v, j] = number(s, i);
      const it = { k: 0, num: v, sub: null, br: [], digits: null };
      i = j;
      if (s[i] === 40) {
        let d = 1, k = i + 1;
        while (k < s.length && d) { if (s[k] === 40) d++; else if (s[k] === 41) d--; k++; }
        it.sub = s.subarray(i + 1, d ? k : k - 1);
        i = k;
      }
      out.push(it);
    } else if (c === 39 || c === 34) {          // a quoted string: skip
      let j = i + 1;
      while (j < s.length && s[j] !== c) j++;
      i = j + 1;
    } else i++;
  }
  return out;
}

const enc = str => Uint8Array.from(str, ch => ch.charCodeAt(0));

export class Regis {
  constructor(vdp) {
    this.v = vdp;
    this.shown = false;                         // the layers are set (drawing has happened)
    this.onShow = null;                         // called once they are (the text terminal turns transparent)
    this.macros = new Map();                    // letter -> Uint8Array
    this.macroBytes = 0;
    this.reset();
  }

  // Everything back to the power-on state (RIS), but the layers.
  reset() {
    this.map = DEFAULT_MAP.map(c => c.slice());
    this.ax0 = 0; this.ay0 = 0; this.ax1 = 799; this.ay1 = 479;
    this.x = 0; this.y = 0;
    this.bg = 0;
    this.wr = this.defaultWrite();
    this.saved = null;                          // write settings before a temporary W
    this.text = this.defaultText();
    this.textSaved = null;
    this.stack = [];                            // position stack: [x, y, bounded]
    this.cmd = 0;
    this.st = 0;                                // parser state (see byte())
    this.buf = [];
    this.depth = 0; this.q = 0;
    this.arc = null; this.centre = false;       // C options
    this.curve = null;                          // C(B)/(S) points: { closed, pts }
    this.fill = null;                           // F: vertices being collected
    this.patIdx = 0;
    this.nest = 0;
    this.macroName = 0;
    this.macros.clear(); this.macroBytes = 0;
    this.textX = 0;
  }
  defaultWrite() { return { mode: 0x56, fg: 7, pat: 0xFF, plen: 8, pmul: 2, neg: 0, pvm: 1, planes: 15 }; }
  defaultText() { return { uw: 8, uh: 20, dw: 9, dh: 20, sx: 9, sy: 0 }; }

  // ---- the card ----
  setColour(i, rgb) {
    this.map[i] = rgb;
    const c = rgb.map(v => tdiv(Math.max(0, Math.min(100, v)) * 255, 100));
    this.v.setPalAtVblank(REGIS_PAL + i, c[0], c[1], c[2]);   // at the next frame: cycling doesn't tear
  }
  // Point the card's layers at the picture, text over it (both register copies).
  layers() {
    const g = this.v.regs;
    g[0x0E] = REGIS_PAL;                        // backdrop: map entry 0
    g[0x28] = 0; g[0x29] = 0; g[0x2A] = 0; g[0x2B] = 0; g[0x2C] = W & 0xFF; g[0x2D] = W >> 8; g[0x2E] = H & 0xFF; g[0x2F] = H >> 8;
    g.fill(0, 0x30, 0x40);
    g[0x30] = 0x09;                             // L0: bitmap, 4 bpp, opaque
    g[0x32] = REGIS_BASE & 0xFF; g[0x33] = (REGIS_BASE >> 8) & 0xFF; g[0x34] = (REGIS_BASE >> 16) & 0xFF;
    g[0x3D] = REGIS_PAL;
    g[0x40] = 0x32;                             // L1: text, 8 x 16, 0 transparent
    g[0x08] |= 0x04;
    this.v.active[0x0E] = g[0x0E];
    this.v.active.set(g.subarray(0x28, 0x50), 0x28);
    for (let i = 0; i < 16; i++) this.setColour(i, this.map[i]);
  }
  show() {
    if (this.shown) return;
    this.shown = true;
    this.layers();
    this.erase();
    if (this.onShow) this.onShow();
  }
  erase() { this.v.vram.fill(this.bg * 0x11, REGIS_BASE, REGIS_BASE + STRIDE * H); }

  // ---- coordinates ----
  sx(x) { const d = this.ax1 - this.ax0 + (this.ax1 >= this.ax0 ? 1 : -1); return tdiv((x - this.ax0) * W, d); }
  sy(y) { const d = this.ay1 - this.ay0 + (this.ay1 >= this.ay0 ? 1 : -1); return tdiv((y - this.ay0) * H, d); }
  rx(px) { const d = this.ax1 - this.ax0 + (this.ax1 >= this.ax0 ? 1 : -1); return this.ax0 + tdiv(px * d, W); }
  ry(py) { const d = this.ay1 - this.ay0 + (this.ay1 >= this.ay0 ? 1 : -1); return this.ay0 + tdiv(py * d, H); }

  // ---- pixels ----
  patBit() {
    const w = this.wr;
    const n = tdiv(this.patIdx++, w.pmul) % w.plen;
    const on = (w.pat >> (w.plen - 1 - n)) & 1;
    return w.neg ? on ^ 1 : on;
  }
  put(x, y, on) {
    if (x < 0 || x >= W || y < 0 || y >= H) return;
    const w = this.wr, a = REGIS_BASE + y * STRIDE + (x >> 1), sh = x & 1 ? 0 : 4;
    const r = this.v.vram, old = (r[a] >> sh) & 15;
    let nv;
    switch (w.mode) {
      case 0x45: nv = w.neg ? w.fg : this.bg; break;          // E: erase
      case 0x43: if (!on) return; nv = old ^ 15; break;       // C: complement
      case 0x52: nv = on ? w.fg : this.bg; break;             // R: replace
      default: if (!on) return; nv = w.fg;                    // V: overlay
    }
    nv = (old & ~w.planes) | (nv & w.planes);
    r[a] = (r[a] & ~(15 << sh)) | (nv << sh);
  }
  line(x0, y0, x1, y1, first) {
    const dx = Math.abs(x1 - x0), sx = x0 < x1 ? 1 : -1, dy = -Math.abs(y1 - y0), sy = y0 < y1 ? 1 : -1;
    let err = dx + dy;
    if (!first) {                               // the start pixel belongs to the previous segment
      if (x0 === x1 && y0 === y1) return;
      const e2 = 2 * err;
      if (e2 >= dy) { err += dy; x0 += sx; }
      if (e2 <= dx) { err += dx; y0 += sy; }
    }
    for (;;) {
      this.put(x0, y0, this.patBit());
      if (x0 === x1 && y0 === y1) break;
      const e2 = 2 * err;
      if (e2 >= dy) { err += dy; x0 += sx; }
      if (e2 <= dx) { err += dx; y0 += sy; }
    }
  }
  // A path of screen points: drawn, or collected for a fill.
  path(pts, closed) {
    if (this.fill) { for (const p of pts) if (this.fill.length < FILL_MAX) this.fill.push(p); return; }
    for (let i = 1; i < pts.length; i++) this.line(pts[i - 1][0], pts[i - 1][1], pts[i][0], pts[i][1], i === 1);
    if (closed && pts.length > 2) this.line(pts[pts.length - 1][0], pts[pts.length - 1][1], pts[0][0], pts[0][1], false);
  }
  arcPoints(cx, cy, r, a0, sweep) {             // screen; degrees counterclockwise, y down
    const pts = [], n = Math.min(Math.abs(sweep), 1080), s = sweep < 0 ? -1 : 1;
    for (let k = 0; k <= n; k++) {
      const d = a0 + s * k;
      pts.push([cx + tdiv(r * icos(d) + (icos(d) >= 0 ? 8192 : -8192), 16384),
                cy - tdiv(r * isin(d) + (isin(d) >= 0 ? 8192 : -8192), 16384)]);
    }
    return pts;
  }
  angleOf(dx, dy) {                             // screen offset to the nearest whole degree
    let best = 0, bd = Infinity;
    const r = isqrt(dx * dx + dy * dy) || 1;
    for (let d = 0; d < 360; d++) {
      const ex = tdiv(r * icos(d), 16384) - dx, ey = -tdiv(r * isin(d), 16384) - dy;
      const e = ex * ex + ey * ey;
      if (e < bd) { bd = e; best = d; }
    }
    return best;
  }
  polyFill(pts) {
    const n = pts.length;
    if (n < 3) return;
    let y0 = H, y1 = -1;
    for (const p of pts) { if (p[1] < y0) y0 = p[1]; if (p[1] > y1) y1 = p[1]; }
    if (y0 < 0) y0 = 0;
    if (y1 >= H) y1 = H - 1;
    const xs = [];
    for (let y = y0; y <= y1; y++) {
      xs.length = 0;
      const yc = 2 * y + 1;                     // the pixel row's centre, doubled
      for (let i = 0; i < n; i++) {
        const [ax, ay] = pts[i], [bx, by] = pts[(i + 1) % n];
        const ya = 2 * ay, yb = 2 * by;
        if ((ya <= yc && yb > yc) || (yb <= yc && ya > yc)) xs.push(ax + tdiv((yc - ya) * (bx - ax), yb - ya));
      }
      xs.sort((a, b) => a - b);
      for (let i = 0; i + 1 < xs.length; i += 2)
        for (let x = xs[i]; x < xs[i + 1]; x++) this.put(x, y, 1);   // pixel centres inside: fills tile
    }
  }
  spline(pts, closed) {                         // Catmull-Rom through screen points
    const out = [], n = pts.length;
    const P = i => (closed ? pts[((i % n) + n) % n] : pts[Math.max(0, Math.min(n - 1, i))]);
    const first = closed ? 0 : 1, last = closed ? n : n - 2;
    for (let i = first; i < last; i++) {
      const p0 = P(i - 1), p1 = P(i), p2 = P(i + 1), p3 = P(i + 2);
      for (let k = i === first ? 0 : 1; k <= 16; k++) {
        const c = j => tdiv(2 * p1[j] * 4096 + (-p0[j] + p2[j]) * k * 256 + (2 * p0[j] - 5 * p1[j] + 4 * p2[j] - p3[j]) * k * k * 16
          + (-p0[j] + 3 * p1[j] - 3 * p2[j] + p3[j]) * k * k * k, 8192);
        out.push([c(0), c(1)]);
      }
    }
    return out;
  }

  // ---- text ----
  glyph(ch) {
    const t = this.text, x0 = this.sx(this.x), y0 = this.sy(this.y);
    const w = Math.max(1, tdiv(t.uw * W, Math.abs(this.ax1 - this.ax0) + 1));
    const h = Math.max(1, tdiv(t.uh * H, Math.abs(this.ay1 - this.ay0) + 1));
    for (let ty = 0; ty < h; ty++) {
      const bits = FONT16[ch * 16 + tdiv(ty * 16, h)];
      for (let tx = 0; tx < w; tx++) {
        let on = (bits >> (7 - tdiv(tx * 8, w))) & 1;
        if (this.wr.neg) on ^= 1;
        if (on || this.wr.mode === 0x52) this.put(x0 + tx, y0 + ty, on);
      }
    }
  }
  string(s) {
    const t = this.text;
    for (const c of s) {
      if (c === 13) this.x = this.textX;
      else if (c === 10) this.y += t.dh;
      else if (c === 8) { this.x -= t.sx; this.y -= t.sy; }
      else if (c === 9) { this.x += t.sx; this.y += t.sy; }
      else if (c >= 32) { this.glyph(c); this.x += t.sx; this.y += t.sy; }
    }
  }
  textSize(n) {
    const t = this.text;
    if (n < 0 || n > 16) return;
    if (n === 0) Object.assign(t, { uw: 8, uh: 10, dw: 9, dh: 10, sx: 9, sy: 0 });
    else if (n === 1) Object.assign(t, { uw: 8, uh: 20, dw: 9, dh: 20, sx: 9, sy: 0 });
    else Object.assign(t, { uw: 8 * n, uh: 15 * n, dw: 9 * n, dh: 15 * n, sx: 9 * n, sy: 0 });
  }

  // ---- colours ----
  colourSpec(sub) {                             // "(R)" letters, H..L..S.., or A forms: percent RGB or null
    let rgb = null, h = 0, l = 0, s = 0, hls = false;
    for (const it of items(sub)) {
      if (it.k === 0x41 && it.sub) return this.colourSpec(it.sub);
      if (it.k === 0x48) { h = it.num ?? 0; hls = true; }
      else if (it.k === 0x4C) { l = it.num ?? 0; hls = true; }
      else if (it.k === 0x53) { s = it.num ?? 0; hls = true; }
      else if (it.k && it.num === null && LETTER[String.fromCharCode(it.k)]) rgb = LETTER[String.fromCharCode(it.k)].slice();
      else if (it.k === 0x41 && it.num === null) { /* A alone: the letter follows as another item */ }
    }
    return hls ? hlsToRgb(h, l, s) : rgb;
  }
  nearest(rgb) {
    let best = 0, bd = Infinity;
    for (let i = 0; i < 16; i++) {
      const m = this.map[i], d = (m[0] - rgb[0]) ** 2 + (m[1] - rgb[1]) ** 2 + (m[2] - rgb[2]) ** 2;
      if (d < bd) { bd = d; best = i; }
    }
    return best;
  }
  intensity(it) {                               // I n or I(spec): a map index
    if (it.num !== null) return Math.max(0, Math.min(15, it.num));
    if (it.sub) { const c = this.colourSpec(it.sub); if (c) return this.nearest(c); }
    return null;
  }

  // ---- W options (also inside other commands' W(...)) ----
  write(sub) {
    const w = this.wr;
    for (const it of items(sub)) {
      switch (it.k) {
        case 0x56: case 0x52: case 0x45: case 0x43: w.mode = it.k; break;
        case 0x49: { const i = this.intensity(it); if (i !== null) w.fg = i; break; }
        case 0x4E: w.neg = it.num ? 1 : 0; break;
        case 0x46: if (it.num !== null) w.planes = it.num & 15; break;
        case 0x4D: if (it.num !== null && it.num > 0) w.pvm = Math.min(it.num, 32767); break;
        case 0x50: {
          const dg = it.digits;
          if (dg && dg.length === 1) { w.pat = PATTERN[dg[0] - 48]; w.plen = 8; }   // a standard pattern
          else if (dg && dg.length > 1) {        // bits as written, the last 8
            const bits = dg.subarray(Math.max(0, dg.length - 8));
            let p = 0;
            for (const ch of bits) p = p << 1 | (ch === 49 ? 1 : 0);
            let full = p, len = bits.length;     // fewer than 8 repeat as far as they fit
            while (len + bits.length <= 8) { full = full << bits.length | p; len += bits.length; }
            w.pat = full; w.plen = len;
          }
          if (it.sub) for (const s2 of items(it.sub)) if (s2.k === 0x4D && s2.num) w.pmul = Math.max(1, Math.min(16, s2.num));
          break;
        }
        default: break;                         // S shading and the rest: not in this subset
      }
    }
  }
  tempWrite(sub) {
    if (!this.saved) this.saved = { ...this.wr };
    this.write(sub);
  }
  endTemp() { if (this.saved) { this.wr = this.saved; this.saved = null; } }

  // ---- commands ----
  begin(c) {
    this.end();
    this.cmd = c;
    this.patIdx = 0;
    if (c === 0x54) this.textX = this.x;
  }
  end() {
    if (this.cmd === 0x43 && this.curve) this.finishCurve();
    this.endTemp();
    this.cmd = 0;
    this.arc = null; this.centre = false;
  }
  option(sub) {                                 // a ( ... ) group after the current command
    const c = this.cmd;
    if (c === 0x46) { if (!this.fill) this.fillGroup(sub); return; }   // (no F inside F)
    let inMap = false;
    for (const it of items(sub)) {
      if (it.k === 0x57 && it.sub) { this.tempWrite(it.sub); continue; }
      if (c === 0x53 && (it.k === 0x4D || (it.k === 0 && inMap))) {   // S(M n(spec) n(spec) ...)
        inMap = true;
        if (it.num !== null && it.num >= 0 && it.num < 16 && it.sub) {
          const rgb = this.colourSpec(it.sub);
          if (rgb) this.setColour(it.num, rgb);
        }
        continue;
      }
      inMap = false;
      switch (c) {
        case 0x57: this.write(sub); return;
        case 0x53: this.screen(it); break;
        case 0x50: case 0x56: this.stackOp(it); break;
        case 0x43:
          if (it.k === 0x41) this.arc = it.num === null ? 360 : it.num;
          else if (it.k === 0x43) this.centre = true;
          else if (it.k === 0x42 || it.k === 0x53) { this.finishCurve(); this.curve = { closed: it.k === 0x42, pts: [[this.x, this.y]], x0: this.x, y0: this.y }; }
          else if (it.k === 0x45) this.finishCurve();
          break;
        case 0x54: this.textOption(it); break;
        default: break;
      }
    }
  }
  screen(it) {
    switch (it.k) {
      case 0x45: this.show(); this.erase(); break;
      case 0x49: { const i = this.intensity(it); if (i !== null) this.bg = i; break; }
      case 0x41:
        if (it.br.length >= 2) {
          const [x1, y1] = coord(it.br[0], 0, 0), [x2, y2] = coord(it.br[1], 0, 0);
          if (x1 !== x2 && y1 !== y2) { this.ax0 = x1; this.ay0 = y1; this.ax1 = x2; this.ay1 = y2; }
        }
        break;
      default: break;                           // C cursor, H hardcopy, P page, T delay: nothing here
    }
  }
  stackOp(it) {
    if (it.k === 0x42 || it.k === 0x53) { if (this.stack.length < 16) this.stack.push([this.x, this.y, it.k === 0x42]); }
    else if (it.k === 0x45 && this.stack.length) {
      const [x, y, bounded] = this.stack.pop();
      if (bounded) {
        if (this.cmd === 0x56) this.vector(x, y);
        this.x = x; this.y = y;
      }
    }
  }
  textOption(it) {
    const t = this.text;
    switch (it.k) {
      case 0x53:
        if (it.num !== null) this.textSize(it.num);
        else if (it.br.length) { const [w, h] = coord(it.br[0], t.dw, t.dh); t.dw = w; t.dh = h; t.uw = w; t.uh = h; t.sx = w; t.sy = 0; }
        break;
      case 0x55: if (it.br.length) { const [w, h] = coord(it.br[0], t.uw, t.uh); t.uw = w; t.uh = h; } break;
      case 0x4D: if (it.br.length) { const [w, h] = coord(it.br[0], 1, 2); t.uw = 8 * Math.max(1, Math.min(16, w)); t.uh = 10 * Math.max(1, h); } break;
      case 0x48: if (it.num !== null) t.uh = 10 * Math.max(1, Math.min(256, it.num)); break;
      case 0x42: this.textSaved = { ...t }; break;
      case 0x45: if (this.textSaved) { this.text = this.textSaved; this.textSaved = null; } break;
      default: break;                           // A alphabets, D direction, I italics: not in this subset
    }
  }
  // A [ ... ] after the current command.
  coordinate(s) {
    const c = this.cmd;
    if (c === 0x54) { const [dx, dy] = coord(s, 0, 0); this.text.sx = dx; this.text.sy = dy; return; }
    if (c === 0x53) return;                     // S[x,y] scrolling: not in this subset
    if (c === 0x43 && this.curve) {
      const last = this.curve.pts[this.curve.pts.length - 1];
      if (this.curve.pts.length < CURVE_MAX) this.curve.pts.push(coord(s, last[0], last[1]));
      return;
    }
    const [x, y] = coord(s, this.x, this.y);
    this.to(x, y);
  }
  pv(d) {
    const m = this.cmd === 0x53 ? 1 : this.wr.pvm, [dx, dy] = PV[d];
    if (this.cmd === 0x43 && this.curve) {
      const last = this.curve.pts[this.curve.pts.length - 1];
      if (this.curve.pts.length < CURVE_MAX) this.curve.pts.push([wrap16(last[0] + dx * m), wrap16(last[1] + dy * m)]);
      return;
    }
    if (this.cmd === 0x50 || this.cmd === 0x56 || this.cmd === 0x43) this.to(wrap16(this.x + dx * m), wrap16(this.y + dy * m));
  }
  to(x, y) {
    switch (this.cmd) {
      case 0x50: this.x = x; this.y = y; break;
      case 0x56: this.vector(x, y); this.x = x; this.y = y; break;
      case 0x43: this.circle(x, y); break;
      default: break;
    }
  }
  vector(x, y) {
    this.show();
    const a = [this.sx(this.x), this.sy(this.y)], b = [this.sx(x), this.sy(y)];
    if (this.fill) {
      if (!this.fill.length) this.fill.push(a);
      if (this.fill.length < FILL_MAX) this.fill.push(b);
      return;
    }
    this.line(a[0], a[1], b[0], b[1], true);
  }
  circle(x, y) {
    this.show();
    let cx, cy, px, py;
    if (this.centre) { cx = this.sx(x); cy = this.sy(y); px = this.sx(this.x); py = this.sy(this.y); }
    else { cx = this.sx(this.x); cy = this.sy(this.y); px = this.sx(x); py = this.sy(y); }
    const dx = px - cx, dy = py - cy, r = isqrt(dx * dx + dy * dy);
    if (this.arc === null) { this.path(this.arcPoints(cx, cy, r, 0, 360), false); return; }
    const a0 = this.angleOf(dx, dy), pts = this.arcPoints(cx, cy, r, a0, this.arc);
    pts[0] = [px, py];
    this.path(pts, false);
    if (this.centre) {                          // the cursor moves to the arc's end
      const e = pts[pts.length - 1];
      this.x = this.rx(e[0]); this.y = this.ry(e[1]);
    }
  }
  finishCurve() {
    const cv = this.curve;
    this.curve = null;
    if (!cv) return;
    this.show();
    const pts = cv.pts.map(p => [this.sx(p[0]), this.sy(p[1])]);
    if (cv.closed) {
      if (pts.length >= 2) this.path(this.spline(pts.slice(0, pts.length), true), false);
      this.x = cv.x0; this.y = cv.y0;
    } else {
      if (pts.length >= 3) this.path(this.spline(pts, false), false);
      const last = cv.pts[cv.pts.length - 1];
      this.x = last[0]; this.y = last[1];
    }
  }
  // F( ... ): run the contents as commands, collecting the outline, then fill.
  fillGroup(sub) {
    this.show();
    const sx = this.x, sy = this.y, outer = this.cmd, st = this.st;
    this.fill = [];
    this.cmd = 0; this.st = 0;
    for (const b of sub) this.byte(b);
    if (this.st === 4) this.byte(32);           // (a string left at the end)
    if (this.curve) this.finishCurve();
    const pts = this.fill;
    this.fill = null;
    this.polyFill(pts);                         // with any temporary W(...) still in effect
    this.end();
    this.x = sx; this.y = sy;
    this.cmd = outer; this.st = st;
  }

  // ---- macrographs: 26, 10,000 bytes in all ----
  define(name, body) {
    const old = this.macros.get(name);
    if (old) this.macroBytes -= old.length;
    this.macros.delete(name);
    if (body.length && this.macroBytes + body.length <= MACRO_BYTES) { this.macros.set(name, body); this.macroBytes += body.length; }
  }
  invoke(name) {
    const m = this.macros.get(name);
    if (!m || this.nest >= 16) return;
    this.nest++;
    const st = this.st, cmd = this.cmd;
    this.st = 0;
    for (const b of m) this.byte(b);
    if (this.st === 4) this.byte(32);           // a string at its end
    this.st = 0;                                // a macro that left a group open: dropped
    void st; void cmd;
    this.nest--;
  }

  // ---- the byte stream ----
  // States: 0 commands, 1 ( group, 2 [ coordinate, 3 'string', 4 after a
  // string's closing quote, 5 after @, 6 after @:, 7 a macrograph body.
  byte(b) {
    switch (this.st) {
      case 1: {
        if (this.q) { if (b === this.q) this.q = 0; }
        else if (b === 39 || b === 34) this.q = b;
        else if (b === 40) this.depth++;
        else if (b === 41 && --this.depth === 0) {
          this.st = 0;
          const sub = Uint8Array.from(this.buf);
          this.buf = [];
          this.option(sub);
          return;
        }
        if (this.buf.length < 4096) this.buf.push(b);
        return;
      }
      case 2:
        if (b === 93) { this.st = 0; const s = Uint8Array.from(this.buf); this.buf = []; this.coordinate(s); }
        else if (this.buf.length < 64) this.buf.push(b);
        return;
      case 3:
        if (b === this.q) { this.st = 4; return; }
        if (this.buf.length < 256) this.buf.push(b);
        return;
      case 4:
        if (b === this.q) { this.st = 3; this.buf.push(b); return; }   // a doubled quote
        this.st = 0;
        if (this.cmd === 0x54) { this.show(); this.string(this.buf); }
        this.buf = [];
        break;                                  // and this byte, as a command byte
      case 5:
        this.st = 0;
        if (b === 58) { this.st = 6; return; }
        if (b === 46) { if (!this.nest) { this.macros.clear(); this.macroBytes = 0; } return; }
        if (isLetter(b)) { this.invoke(upper(b)); return; }
        break;
      case 6:
        if (isLetter(b)) { this.macroName = upper(b); this.buf = []; this.q = 0; this.st = 7; }
        else this.st = 0;
        return;
      case 7: {
        if (this.q) { if (b === this.q) this.q = 0; }
        else if (b === 39 || b === 34) this.q = b;
        else if (b === 59 && this.buf[this.buf.length - 1] === 64) {
          this.buf.pop();
          if (!this.nest) this.define(this.macroName, Uint8Array.from(this.buf));   // not while one runs
          this.buf = []; this.st = 0;
          return;
        }
        if (this.buf.length < MACRO_BYTES) this.buf.push(b);
        return;
      }
      default: break;
    }
    // state 0: commands
    if (b < 32 || b === 32 || b === 44) return;
    if (isLetter(b)) { this.begin(upper(b)); return; }
    if (b === 40) { this.st = 1; this.depth = 1; this.q = 0; this.buf = []; return; }
    if (b === 91) { this.st = 2; this.buf = []; return; }
    if (b === 39 || b === 34) { this.st = 3; this.q = b; this.buf = []; return; }
    if (b === 59) { this.end(); return; }
    if (b === 64) { this.st = 5; return; }
    if (b >= 48 && b <= 55 && this.cmd) { this.show(); this.pv(b - 48); return; }
  }
  // ESC P ... p: a new session (1 and 3: at command level).
  enter(param) { if (param === 1 || param === 3) { this.end(); this.st = 0; this.buf = []; } }
  leave() { if (this.st === 4) this.byte(32); this.end(); this.st = 0; this.buf = []; }
  feed(str) { for (const b of (typeof str === 'string' ? enc(str) : str)) this.byte(b); }
}
