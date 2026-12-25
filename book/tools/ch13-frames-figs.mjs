// The PNG figures of chapter 13, from the model: node book/tools/ch13-frames-figs.mjs
import { writeFileSync, mkdirSync } from 'node:fs';
import { join } from 'node:path';
import { elf, example, png, BOOK } from '../test/harness.mjs';

const S = 'ch13-frames', OUT = join(BOOK, 'out', 'img', S);
mkdirSync(OUT, { recursive: true });
const src = n => example(S, n);

// scroll.asm, 200 frames in
{
  const e = elf(src('scroll.asm'));
  e.run({ frames: 200 }); e.run({ ms: 2 });
  e.savePNG(join(OUT, 'scroll.png'));
}
// tear.asm: a whole 8 x 8 frame and a torn one (8 x 8 TYPE, the 8 x 16 font's PATTERN)
{
  const e = elf(src('tear.asm'));
  const st = () => `${e.active(0x40)},${e.active(0x45)}`;
  let saved = { whole: false, torn: false };
  e.vdp.onFrame = () => {
    const s = st();
    if (s === '2,232' && !saved.whole) { saved.whole = true; e.savePNG(join(OUT, 'glyphs8.png')); }
    if (s === '2,240' && !saved.torn) { saved.torn = true; e.savePNG(join(OUT, 'torn.png')); }
  };
  e.run({ s: 10 });
  if (!saved.torn || !saved.whole) throw new Error('no torn frame');
}
// clock.asm after 83 seconds and a key
{
  const e = elf(src('clock.asm'));
  e.run({ frames: 60 * 83 }); e.key(0xB); e.run({ frames: 3 });
  e.savePNG(join(OUT, 'clock.png'));
}
// irqclock.asm at the end
{
  const e = elf(src('irqclock.asm'));
  e.until(x => x.peek('DONE') === 1, { frames: 60 * 40 });
  e.run({ frames: 3 });
  e.savePNG(join(OUT, 'irqclock.png'));
}
// ex8-raster.asm, drawn line by line as the card draws it
{
  const e = elf(src('ex8-raster.asm'));
  delete e.vdp.renderLine;
  e.run({ frames: 5 });
  writeFileSync(join(OUT, 'raster.png'), png(e.vdp.frame, 640, 480));
}
console.log('figures in', OUT);
