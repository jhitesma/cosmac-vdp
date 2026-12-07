// Run web/examples/qterm.asm on the reference CPU and write its Q edges,
// one "microseconds level" pair per line, for qterm_test.c: the real 1802
// program's timing, end to end into the C decoder.
// usage: node firmware/test/qterm_edges.mjs OUT.txt
import { execFileSync } from 'node:child_process';
import { readFileSync, writeFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { CPU1802 } from '../../model/cpu1802.js';

const root = join(dirname(fileURLToPath(import.meta.url)), '..', '..');
const out = process.argv[2];
const json = out + '.json';
execFileSync('python3', [join(root, 'tools', 'asm1802.py'), join(root, 'web', 'examples', 'qterm.asm'), json]);
const mem = new Uint8Array(65536);
mem.set(JSON.parse(readFileSync(json, 'utf8')).rom);
const cpu = new CPU1802({ read: a => mem[a], write: (a, v) => { mem[a] = v; }, out: () => {}, inp: () => 0xFF, ef: () => false });
const HZ = 3_579_545 / 2;          // the AVI Elf II: 3.58 MHz crystal / 2
const lines = [];
let q = cpu.q, last = 0;
const us = () => Math.round(cpu.cycles * 8 * 1e6 / HZ);
// about 1.2 s, then on to the end of a character (Q off for 3 ms)
while (us() < 1.2e6 || q || us() - last < 3000) {
  cpu.step();
  if (cpu.q !== q) {
    q = cpu.q;
    last = us();
    lines.push(`${last} ${q}`);
  }
}
writeFileSync(out, lines.join('\n') + '\n');
