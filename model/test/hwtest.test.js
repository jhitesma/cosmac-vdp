// The bench tests in bringup/hwtest/ on the model's Elf, loaded as a DMA
// load leaves RAM (gaps 00): each must run and count no errors on the
// reference card, so an error on the hardware is the card's, not the
// program's. busworst (SPEC §3.2 back-to-back, Q-28): rounds go up, every
// test's total stays 0.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { assemble } from '../asm1802.js';
import { Machine } from '../machine.js';

const root = join(dirname(fileURLToPath(import.meta.url)), '..', '..');

test('busworst runs rounds with no errors on the reference card', () => {
  const { out, syms: S } = assemble(readFileSync(join(root, 'bringup', 'hwtest', 'busworst.asm'), 'utf8'));
  const m = new Machine();
  m.vdp.renderLine = () => {};
  for (const [a, b] of out) m.mem[a] = b;       // the rest stays 00, as after a DMA load
  m.runFrames(60);
  const t = m.mem.slice(S.TOT, S.TOT + 12);
  const word = i => t[2 * i] << 8 | t[2 * i + 1];
  assert.ok(word(5) >= 4, `rounds: ${word(5)}`);
  for (let i = 0; i < 5; i++) assert.equal(word(i), 0, `T${i + 1} errors`);
});
