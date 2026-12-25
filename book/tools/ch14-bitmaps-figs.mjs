// The PNGs of chapter 14 (book/out/img/ch14-bitmaps/), from the model:
//   node book/tools/ch14-bitmaps-figs.mjs
import { join } from 'node:path';
import { elf, example, BOOK } from '../test/harness.mjs';

const S = 'ch14-bitmaps', OUT = join(BOOK, 'out', 'img', S);
const run = name => { const e = elf(example(S, name)); e.untilIdle({ frames: 5000 }); e.run({ frames: 2 }); return e; };

for (const n of ['bars', 'lines', 'mono']) run(n + '.asm').savePNG(join(OUT, n + '.png'));

{ const e = elf(example(S, 'cycle.asm')); e.untilPC('CY3'); e.run({ frames: 5 }); e.run({ it: 400 }); e.savePNG(join(OUT, 'cycle.png')); }

{ // a pen drawing in four colors, stopped
  const e = elf(example(S, 'sketch.asm'));
  e.run({ frames: 5 });
  for (const [k, f] of [['6', 40], ['5', 0], ['1', 30], ['5', 0], ['4', 70], ['5', 0], ['9', 50], ['5', 0], ['6', 20], ['0', 5]]) {
    e.keys(k); e.run({ frames: f });
  }
  e.savePNG(join(OUT, 'sketch.png'));
}
