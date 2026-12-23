// Record every conformance program's port traffic on the reference model,
// with the time of each access, for vdp_test.c to replay into the C core.
// One file per program in OUT_DIR, one line per access:
//   DOTS o|i PORT VALUE     (DOTS: pixel clocks since power-on)
// and a last line "DOTS e" where the run ended (expected.json's frame).
// usage: node firmware/test/vdp_trace.mjs OUT_DIR
import { execFileSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { readFileSync, writeFileSync, readdirSync, mkdirSync } from 'node:fs';
import { join, dirname, basename } from 'node:path';
import { fileURLToPath } from 'node:url';
import { Machine } from '../../model/machine.js';

const root = join(dirname(fileURLToPath(import.meta.url)), '..', '..');
const conf = join(root, 'conformance');
const out = process.argv[2];
mkdirSync(out, { recursive: true });
const names = [];
// The conformance suite (frames as its header says, hashes in expected.json),
// then the demos for a while (hashes from the model, written as NAME.sha).
// life4: its soup (13 s at 1.79 MHz) and first generation, flip and page copy
// snake: the title, then (left alone) the demo game's first moves
// gems: the board falling in, then the demo's first moves
// lander: the ground made, then the autopilot's first seconds
// artillery: the world made, then the demo's first shot
// vaults: the title, then (left alone) the demo's first two rooms, slides and all
const DEMOS = { 'out2.asm': 700, 'out2-pe-copper.asm': 120, 'bounce.asm': 120, 'life4.asm': 2000,
                'snake.asm': 1100, 'gems.asm': 700, 'lander.asm': 600, 'artillery.asm': 500,
                'vaults.asm': 1300 };
const runs = readdirSync(conf).filter(f => f.endsWith('.asm')).sort().map(f => [conf, f, null]);
for (const [f, n] of Object.entries(DEMOS)) runs.push([join(root, 'web', 'examples'), f, n]);
for (const [dir, file, demoFrames] of runs) {
  const name = (demoFrames ? 'demo-' : '') + basename(file, '.asm');
  const src = readFileSync(join(dir, file), 'utf8');
  const frames = demoFrames || +(src.match(/^; frames: (\d+)/m) || [])[1];
  const hex = join(out, `${name}.hex`);
  execFileSync('python3', [join(root, 'tools', 'asm1802.py'), join(dir, file), hex]);
  const m = new Machine();
  for (const l of readFileSync(hex, 'utf8').split('\n')) {     // Intel HEX: any size
    if (!l.startsWith(':') || l.slice(7, 9) !== '00') continue;
    const len = parseInt(l.slice(1, 3), 16), at = parseInt(l.slice(3, 7), 16);
    for (let i = 0; i < len; i++) m.mem[at + i] = parseInt(l.slice(9 + 2 * i, 11 + 2 * i), 16);
  }
  let dots = 0;
  const advance = m.vdp.advance.bind(m.vdp);
  m.vdp.advance = d => { dots += d; advance(d); };
  const lines = [];
  m.io = (kind, n, v) => lines.push(`${dots} ${kind === 'out' ? 'o' : 'i'} ${n} ${v}`);
  m.runFrames(frames);
  lines.push(`${dots} e`);
  writeFileSync(join(out, `${name}.trace`), lines.join('\n') + '\n');
  if (demoFrames) writeFileSync(join(out, `${name}.sha`), createHash('sha256').update(m.vdp.frame).digest('hex') + '\n');
  names.push(name);
}
writeFileSync(join(out, 'list.txt'), names.join('\n') + '\n');
