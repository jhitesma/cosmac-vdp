// The AVI ELF II as the games in web/examples see it, for their tests: 32K of
// RAM loaded the way a DMA load leaves it, the 1802 at 1.79 MHz, the card on
// ports 2/3, and the keypad as the main board wires it (AVIELF2v1-Sch, 2023-10-23):
// the MM74C922 puts the last key on D0-D3 of INP 4, the 74C173 the key before
// on D4-D7, and nothing tells a program that a key is down; IN is EF4. The hex
// display (OUT 4) is kept, Q edges are counted (Q reaches the card's Q terminal).
// Not a test file itself: no tests here.
import { readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { assemble } from '../asm1802.js';
import { Machine } from '../machine.js';
import { VDP } from '../vdp.js';

export const root = join(dirname(fileURLToPath(import.meta.url)), '..', '..');
export const CLOCK = 3_579_545 / 2;
export const FRAME_CYCLES = CLOCK / 8 / (25_175_000 / (800 * 525));   // machine cycles a frame

export function elfGame(file) {
  const { out, syms } = assemble(readFileSync(join(root, 'web', 'examples', file), 'utf8'));
  const io = { byte: 0, held: false, hex: 0, qEdges: 0 };
  const host = {
    inp: n => (n === 4 ? io.byte : undefined),
    ef: n => n === 4 && io.held,
    out: (n, v) => { if (n === 4) io.hex = v; },
  };
  const m = new Machine({ clockHz: CLOCK, qterm: true, host });
  m.vdp.renderLine = () => {};
  for (const [a, b] of out) m.mem[a] = b;
  const edge = m.qterm.edge.bind(m.qterm);
  m.qterm.edge = (l, t) => { io.qEdges++; edge(l, t); };
  const g = {
    m, io, syms, out,
    // a key on the keypad: the byte INP 4 reads moves the last key up a nibble
    key(k) { io.byte = ((io.byte << 4) | k) & 0xFF; },
    // IN, held for a few frames
    pressIN(frames = 3) { io.held = true; m.runFrames(frames); io.held = false; },
    frames(n) { m.runFrames(n); },
    // step until f() (checked after each instruction), at most maxFrames
    until(f, maxFrames = 600) {
      const end = m.vdp.frames + maxFrames;
      while (m.vdp.frames < end) { m.step(); if (f()) return true; }
      return false;
    },
    // the picture, drawn for once
    render() {
      const draw = VDP.prototype.renderLine.bind(m.vdp);
      for (let y = 0; y < 480; y++) draw(y);
      return m.vdp.frame;
    },
    v(name) { return m.mem[syms.VARS + syms[name]]; },
    // the text in a 4 bpp tile map whose characters are tiles 2c - 63 (top) and 2c - 62
    text(base, trow, tcol, len, stride = 160) {
      let s = '';
      for (let i = 0; i < len; i++) {
        const a = base + trow * stride + (tcol + i) * 2, w = m.vdp.vram[a] | m.vdp.vram[a + 1] << 8;
        const t = w & 1023;
        s += t && t % 2 === 1 && t < 128 ? String.fromCharCode((t + 63) / 2) : '?';
      }
      return s;
    },
  };
  return g;
}

// Run `frames` frames, watching each wait for vertical blank: a frame whose work
// (from leaving the wait to entering it again) ran past the next vertical blank
// is late. Returns the count of late frames whose next wait was called from
// between linkFrom and linkTo (by the return link in R6); with steady, only
// frames whose previous wait was called from there too (an animation's frames,
// not its first, which follows whatever work came before it).
export function lateFrames(g, frames, waitLabel, linkFrom, linkTo, steady = false) {
  const { m, syms } = g, W = syms[waitLabel];
  let f0 = null, inW = false, late = 0, counted = 0, prevIn = false;
  const end = m.vdp.frames + frames;
  while (m.vdp.frames < end) {
    if (m.cpu.p === 3 && m.cpu.r[3] === W && !inW) {
      inW = true;
      const link = m.cpu.r[6], isIn = link >= linkFrom && link < linkTo;
      if (f0 !== null && isIn && (!steady || prevIn)) { counted++; if (m.vdp.frames > f0) late++; }
      prevIn = isIn;
    }
    m.step();
    if (inW && m.cpu.p === 5) { inW = false; f0 = m.vdp.frames; }
  }
  return { late, counted };
}
