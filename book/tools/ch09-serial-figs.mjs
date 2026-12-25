// Figures for chapter 9: the top left of the card's screen after ascii.asm
// and wrongbaud.asm, from the model. Run: node book/tools/ch09-serial-figs.mjs
import { join } from 'node:path';
import { mkdirSync, writeFileSync } from 'node:fs';
import { elf, example, png, BOOK } from '../test/harness.mjs';

const OUT = join(BOOK, 'out', 'img', 'ch09-serial');
mkdirSync(OUT, { recursive: true });
for (const [file, name, w, h] of [['ascii.asm', 'ascii.png', 240, 120], ['wrongbaud.asm', 'wrongbaud.png', 240, 40]]) {
  const e = elf(example('ch09-serial', file));
  e.untilIdle({ frames: 2000 });
  e.run({ ms: 20 });
  const f = e.render(), crop = new Uint8Array(w * h * 4);
  for (let y = 0; y < h; y++) crop.set(f.subarray(y * 640 * 4, y * 640 * 4 + w * 4), y * w * 4);
  writeFileSync(join(OUT, name), png(crop, w, h));
  console.log(join(OUT, name));
}
