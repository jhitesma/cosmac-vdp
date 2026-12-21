// The spec feasibility sweep (Q-27, Q-28): synthetic worst-case scenes for
// every layer type, bit depth and scale SPEC §2.2 allows, as .scn files for
// the card's scene bench (tools/scene-snap.mjs has the format; the bench
// agent or scene-bench.ps1 sends them). In each, L0 is the configuration
// opaque and L1 the same transparent, over a full-screen window:
//   - every pixel random (L0), so no fast path for empty data applies;
//   - L1's pixels 0 about a third of the time, so most bytes are partly
//     transparent (the slow case of a transparent layer);
//   - both scrolled by an odd amount, so stretches start mid-byte.
// The card reports L0 alone, L1 alone and both: the cost of the worst
// picture of that kind against 2 x 31.7 us a line.
//
// usage: node tools/scene-sweep.mjs [--out DIR]   (DIR: build/scenes/sweep)
import { writeFileSync, mkdirSync, rmSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { VDP, L, W, H } from '../model/vdp.js';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const args = process.argv.slice(2);
const oi = args.indexOf('--out');
const outDir = oi >= 0 ? args[oi + 1] : join(root, 'build', 'scenes', 'sweep');
rmSync(outDir, { recursive: true, force: true });
mkdirSync(outDir, { recursive: true });

let seed = 12345;
const rnd = () => { seed = (seed * 1103515245 + 12345) >>> 0; return seed >>> 8 & 0xFFFF; };
const hex = a => Buffer.from(a).toString('hex').toUpperCase();
const SCALES = [1, 2, 4, 8, 16];
const VRAM = 256 * 1024;

// a random byte of n-bit pixels; with gaps, each pixel 0 a third of the time
function pixels(bpp, gaps) {
  let b = 0;
  for (let k = 0; k < 8 / bpp; k++) {
    let v = rnd() & ((1 << bpp) - 1);
    if (gaps && rnd() % 3 === 0) v = 0; else if (gaps && !v) v = 1;
    b = b << bpp | v;
  }
  return b & 0xFF;
}

function scene(kind, bpp, big, sc) {
  const v = new VDP();
  const g = v.regs;
  const lg = Math.log2(sc);
  const nw = Math.ceil(W / sc), nh = Math.ceil(H / sc);
  const layer = (r, trans, base) => {
    for (let i = 0; i < 16; i++) g[r + i] = 0;
    const type = (kind === 'bm' ? 1 : kind === 'tile' ? 3 : 2) | (kind === 'text' ? (big ? 0x10 : 0) : Math.log2(bpp) << 2) |
                 (trans ? 0x20 : 0);
    g[r + L.TYPE] = type;
    g[r + L.SCALE] = lg << 4 | lg;
    g[r + L.BASE] = base & 255; g[r + L.BASE + 1] = base >> 8 & 255; g[r + L.BASE + 2] = base >> 16;
    g[r + L.SCROLL_X] = 3; g[r + L.SCROLL_Y] = 5;
    if (kind === 'bm') {
      const stride = Math.ceil(nw * bpp / 8);
      const rows = Math.min(nh, Math.floor(0x19000 / stride));   // at most 100 KiB a layer: it wraps
      g[r + L.ROWS] = rows & 255; g[r + L.ROWS + 1] = rows >> 8;
      for (let i = 0; i < stride * rows; i++) v.vram[(base + i) % VRAM] = pixels(bpp, trans);
    } else if (kind === 'tile') {
      const pat = 0x10000;                                         // shared by both layers
      g[r + L.PATTERN] = pat >> 8 & 255; g[r + L.PATTERN + 1] = pat >> 16;
      const cells = Math.ceil(nw / 8) * Math.ceil(nh / 8);
      for (let i = 0; i < cells; i++) {
        const t = rnd() & 0xFFFF;                                  // index, flips, bank: all random
        v.vram[base + 2 * i] = t & 255; v.vram[base + 2 * i + 1] = t >> 8;
      }
      if (!trans) for (let i = 0; i < 1024 * 8 * bpp; i++) v.vram[pat + i] = pixels(bpp, false);
    } else {
      const font = (VRAM - (big ? 4 : 6) * 1024) >> 8;             // the power-on fonts
      g[r + L.PATTERN] = font & 255; g[r + L.PATTERN + 1] = font >> 8;
      const cells = Math.ceil(nw / 8) * Math.ceil(nh / (big ? 16 : 8));
      for (let i = 0; i < cells; i++) {
        v.vram[base + 2 * i] = rnd() & 255;
        let a = rnd() & 255;
        if (trans && rnd() % 3 === 0) a &= rnd() % 2 ? 0x0F : 0xF0;   // a transparent half now and then
        v.vram[base + 2 * i + 1] = a;
      }
    }
  };
  layer(0x30, false, 0x00000);
  layer(0x40, true, kind === 'bm' ? 0x19000 : 0x04000);
  if (kind === 'tile') {                                           // patterns with gaps for L1's look
    // (one pattern table for both: random pixels, about a third of them 0)
    for (let i = 0; i < 1024 * 8 * bpp; i++) v.vram[0x10000 + i] = pixels(bpp, true);
  }
  g[0x28] = 0; g[0x29] = 0; g[0x2A] = 0; g[0x2B] = 0;               // window: the whole screen
  g[0x2C] = W & 255; g[0x2D] = W >> 8; g[0x2E] = H & 255; g[0x2F] = H >> 8;
  g[0x0E] = 4;
  v.active.set(g);
  const name = `${kind}${kind === 'text' ? (big ? '16' : '8') : bpp}-x${String(sc).padStart(2, '0')}`;
  const lines = [`# sweep ${name}: L0 opaque, L1 transparent, random`, `G ${hex(v.regs)}`, `A ${hex(v.active)}`,
                 `P ${hex(v.pal)}`];
  for (let a = 0; a < VRAM; a += 128) {
    const c = v.vram.subarray(a, a + 128);
    if (c.some(x => x)) lines.push(`V ${a.toString(16).toUpperCase()} ${hex(c)}`);
  }
  lines.push('E', '');
  writeFileSync(join(outDir, `${name}.scn`), lines.join('\n'));
  return name;
}

const names = [];
for (const sc of SCALES) {
  for (const bpp of [1, 2, 4, 8]) names.push(scene('bm', bpp, false, sc));
  for (const bpp of [1, 2, 4, 8]) names.push(scene('tile', bpp, false, sc));
  names.push(scene('text', 1, false, sc), scene('text', 1, true, sc));
}
console.log(`${names.length} scenes in ${outDir}`);
