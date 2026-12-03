// Conformance suite runner (Q-06): 1802 programs that drive the card through its
// two ports, run on the reference model (model/machine.js).
//
// usage: node conformance/run.mjs [--update] [out_dir]
//
// Each conformance/*.asm declares in its header:
//   ; frames: N                 run N frames from power-on, then check
//   ; expect ADDR: hh hh ...    RAM bytes the program must have stored (hand-written,
//                               from SPEC.md; checked exactly)
// The final frame's SHA-256 (640 x 480 RGBA) must match conformance/expected.json,
// which `--update` rewrites from the model. Frame images are written to out_dir as
// PNG for checking by eye. Hardware implementations must reproduce both.

import { execFileSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { readFileSync, writeFileSync, readdirSync, mkdirSync } from 'node:fs';
import { deflateSync } from 'node:zlib';
import { join, dirname, basename } from 'node:path';
import { fileURLToPath } from 'node:url';
import { Machine } from '../model/machine.js';

const here = dirname(fileURLToPath(import.meta.url));
const root = join(here, '..');
const args = process.argv.slice(2);
const update = args.includes('--update');
const outDir = args.find(a => !a.startsWith('--')) || join(root, 'build', 'conformance');
mkdirSync(outDir, { recursive: true });
const expectedPath = join(here, 'expected.json');
const expected = update ? {} : JSON.parse(readFileSync(expectedPath, 'utf8'));

let failed = 0;
for (const file of readdirSync(here).filter(f => f.endsWith('.asm')).sort()) {
  const name = basename(file, '.asm');
  const src = readFileSync(join(here, file), 'utf8');
  const frames = +(src.match(/^; frames: (\d+)/m) || [])[1];
  if (!frames) { console.log(`FAIL ${name}: no "; frames: N" line`); failed++; continue; }

  const json = join(outDir, `${name}.json`);
  execFileSync('python3', [join(root, 'tools', 'asm1802.py'), join(here, file), json]);
  const m = new Machine();
  m.load(JSON.parse(readFileSync(json, 'utf8')).rom);
  m.runFrames(frames);

  const problems = [];
  for (const [, addr, bytes] of src.matchAll(/^; expect ([0-9A-Fa-f]{4}): ((?:[0-9A-Fa-f]{2} ?)+)/gm)) {
    const want = bytes.trim().split(/\s+/).map(h => parseInt(h, 16));
    const a = parseInt(addr, 16);
    const got = [...m.mem.subarray(a, a + want.length)];
    if (got.join() !== want.join()) problems.push(`RAM ${addr}: got ${hex(got)}, want ${hex(want)}`);
  }
  const sha = createHash('sha256').update(m.vdp.frame).digest('hex');
  writeFileSync(join(outDir, `${name}.png`), png(m.vdp.frame, 640, 480));
  if (update) expected[name] = { frames, sha256: sha };
  else if (!expected[name]) problems.push('not in expected.json (run with --update)');
  else if (expected[name].sha256 !== sha || expected[name].frames !== frames)
    problems.push(`frame ${sha.slice(0, 12)}, want ${expected[name].sha256.slice(0, 12)}`);

  if (problems.length) { failed++; console.log(`FAIL conformance ${name}: ${problems.join('; ')}`); }
  else console.log(`ok   conformance ${name} (${frames} frames)`);
}
if (update) writeFileSync(expectedPath, JSON.stringify(expected, null, 2) + '\n');
console.log(failed ? `${failed} FAILED (frames in ${outDir})` : `ALL PASS (frames in ${outDir})`);
process.exit(failed ? 1 : 0);

function hex(a) { return a.map(b => b.toString(16).padStart(2, '0').toUpperCase()).join(' '); }

// Minimal PNG writer: 8-bit RGBA, one IDAT.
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
