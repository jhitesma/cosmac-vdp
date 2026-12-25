// Scene snapshots for the card's scene bench (Q-27, Q-28): run a program on
// the reference model's Elf and save the card's state (registers, palette,
// VRAM) at chosen frames as text the card's console loads (key U), with a
// PNG of the model's picture beside each to compare with the screen.
// tools/scene-bench.ps1 sends them to the card and records what each line
// costs there: the renderer measured on the card itself, on exactly the
// picture the model draws, without the Elf or waiting for the scene.
//
// usage: node tools/scene-snap.mjs PROGRAM.asm|.hex NAME [--frames N]
//          [--settle F] [--at F1,F2,...] [--out DIR]
//   Runs N frames (default 3600) from a DMA load (gaps 00). Without --at,
//   takes a snapshot each time the layer setup (TYPE and SCALE of L0 and
//   L1, the window, display on) has stayed the same for F frames (default
//   60) since it changed; with --at, at those frames. Writes
//   DIR/NAME-fFRAME.scn and .png (DIR: build/scenes).
//
// The .scn format (lines): "# comment", "G hex" the 256 written registers,
// "A hex" the 256 active ones, "P hex" the 768 palette bytes, "V addr hex"
// 128 bytes of VRAM at addr (hex; chunks all zero left out: the card zeroes
// VRAM first), "E" the end.
import { readFileSync, writeFileSync, mkdirSync } from 'node:fs';
import { join, dirname, basename } from 'node:path';
import { fileURLToPath } from 'node:url';
import { deflateSync } from 'node:zlib';
import { assemble } from '../model/asm1802.js';
import { Machine } from '../model/machine.js';
import { W, H } from '../model/vdp.js';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const args = process.argv.slice(2);
const opt = (k, d) => { const i = args.indexOf(k); if (i < 0) return d; const v = args[i + 1]; args.splice(i, 2); return v; };
const frames = +opt('--frames', 3600), settle = +opt('--settle', 60);
const atArg = opt('--at', ''), at = atArg ? atArg.split(',').map(Number) : null;
const outDir = opt('--out', join(root, 'build', 'scenes'));
const [prog, name = basename(prog || '').replace(/\.\w+$/, '')] = args;
if (!prog) { console.error('usage: node tools/scene-snap.mjs PROGRAM.asm|.hex NAME [--frames N] [--settle F] [--at F,...]'); process.exit(2); }

const m = new Machine();
if (prog.endsWith('.hex')) {
  for (const line of readFileSync(prog, 'utf8').split(/\r?\n/)) {
    if (!line.startsWith(':')) continue;
    const b = Buffer.from(line.slice(1), 'hex');
    if (b[3] !== 0) continue;
    const a = b[1] << 8 | b[2];
    for (let i = 0; i < b[0]; i++) m.mem[a + i] = b[4 + i];
  }
} else {
  for (const [a, b] of assemble(readFileSync(prog, 'utf8')).out) m.mem[a] = b;   // the rest stays 00
}
const v = m.vdp, draw = v.renderLine.bind(v);
v.renderLine = () => {};                       // drawn only for the snapshots' PNGs

const hex = a => Buffer.from(a).toString('hex').toUpperCase();
const key = () => {
  const g = v.active;
  return [g[0x30], g[0x31], g[0x40], g[0x41], ...g.slice(0x28, 0x30), v.regs[0x08] & 4].join(',');
};
mkdirSync(outDir, { recursive: true });
let taken = 0;
function snap(f) {
  const lines = [`# ${name} frame ${f}: L0 type ${hex([v.active[0x30]])} scale ${hex([v.active[0x31]])}, ` +
                 `L1 type ${hex([v.active[0x40]])} scale ${hex([v.active[0x41]])}`,
                 `G ${hex(v.regs)}`, `A ${hex(v.active)}`, `P ${hex(v.pal)}`];
  for (let a = 0; a < v.vramSize; a += 128) {
    const c = v.vram.subarray(a, a + 128);
    if (c.some(x => x)) lines.push(`V ${a.toString(16).toUpperCase()} ${hex(c)}`);
  }
  lines.push('E', '');
  const base = join(outDir, `${name}-f${String(f).padStart(5, '0')}`);
  writeFileSync(base + '.scn', lines.join('\n'));
  for (let y = 0; y < H; y++) draw(y);
  writeFileSync(base + '.png', png(v.frame, W, H));
  console.log(`${base}.scn  ${lines[0].slice(2)}  (${lines.length - 5} VRAM chunks)`);
  taken++;
}

let last = key(), since = 0, done = false;
for (let f = 1; f <= frames; f++) {
  m.runFrames(1);
  if (at) { if (at.includes(f)) snap(f); continue; }
  const k = key();
  if (k !== last) { last = k; since = 0; done = false; continue; }
  if (!done && ++since >= settle) { snap(f); done = true; }
}
console.log(`${taken} snapshots in ${outDir}`);

// Minimal PNG writer: 8-bit RGBA, one IDAT (as conformance/run.mjs).
function png(rgba, w, h) {
  const raw = Buffer.alloc((w * 4 + 1) * h);
  for (let y = 0; y < h; y++) Buffer.from(rgba.buffer, y * w * 4, w * 4).copy(raw, y * (w * 4 + 1) + 1);
  const chunk = (type, data) => {
    const b = Buffer.alloc(12 + data.length);
    b.writeUInt32BE(data.length, 0); b.write(type, 4, 'ascii'); data.copy(b, 8);
    b.writeUInt32BE(crc32(b.subarray(4, 8 + data.length)), 8 + data.length);
    return b;
  };
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(w, 0); ihdr.writeUInt32BE(h, 4); ihdr[8] = 8; ihdr[9] = 6;
  return Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), chunk('IHDR', ihdr),
    chunk('IDAT', deflateSync(raw)), chunk('IEND', Buffer.alloc(0))]);
}
function crc32(buf) {
  let c = ~0;
  for (const b of buf) { c ^= b; for (let k = 0; k < 8; k++) c = (c >>> 1) ^ (0xEDB88320 & -(c & 1)); }
  return ~c >>> 0;
}
