// The screenshots of chapter 16, from the model: node book/tools/ch16-blitter-figs.mjs
import { elf, example, BOOK } from '../test/harness.mjs';
import { join } from 'node:path';
const S = 'ch16-blitter', dir = join(BOOK, 'out', 'img', S);
const save = (e, png) => e.savePNG(join(dir, png));

// paint.asm: walk the cursor to (r, c) with 9 4 6 1 and 5, and paint
function paintAt(e, r, c) {
  const step = (k) => { e.keys(k, { gap: 2 }); };
  let last = '';
  const go = k => { step(last === k ? '5' : k); last = last === k ? '' : k; };
  while ((e.r(8) >> 8) < r) go('1');
  while ((e.r(8) >> 8) > r) go('9');
  while ((e.r(8) & 0xFF) < c) go('6');
  while ((e.r(8) & 0xFF) > c) go('4');
  e.pressIN(1, 1);
}
{
  const e = elf(example(S, 'paint.asm'));
  e.run({ frames: 30 });
  e.keys('D');
  const room = (r0, c0, r1, c1) => {
    for (let c = c0; c <= c1; c++) paintAt(e, r0, c);
    for (let r = r0 + 1; r <= r1; r++) paintAt(e, r, c1);
    for (let c = c1 - 1; c >= c0; c--) paintAt(e, r1, c);
    for (let r = r1 - 1; r > r0; r--) paintAt(e, r, c0);
  };
  room(4, 5, 11, 16); room(15, 22, 25, 34);
  e.keys('E');
  for (const [r, c] of [[7, 8], [7, 13], [9, 10], [18, 26], [21, 30], [20, 25]]) paintAt(e, r, c);
  e.keys('D'); paintAt(e, 11, 10); e.keys('C'); paintAt(e, 11, 11);   // doors
  paintAt(e, 15, 28);
  e.keys('6');
  e.run({ frames: 2 });
  save(e, 'hero.png');
}
{ const e = elf(example(S, 'firstblit.asm')); e.untilIdle(); save(e, 'firstblit.png'); }
{
  const e = elf(example(S, 'clearcost.asm'));
  e.untilPC('SCLEAR', { frames: 30 }); e.run({ it: 9000 });
  save(e, 'clearhalf.png');
}
{ const e = elf(example(S, 'cells.asm')); e.untilIdle({ frames: 60 }); e.run({ frames: 2 }); save(e, 'cells.png'); }
{
  const e = elf(example(S, 'iris.asm'));
  const w = () => e.active(0x2C) | e.active(0x2D) << 8;
  while (w() !== 290) e.run({ frames: 1 });
  save(e, 'iris.png');
  // the same window with layer 1's scroll left at 0, as SNAKE does it
  e.vdp.active[0x49] = e.vdp.active[0x4A] = e.vdp.active[0x4B] = e.vdp.active[0x4C] = 0;
  save(e, 'irisnoscroll.png');
}
{ const e = elf(example(S, 'stamp.asm')); e.run({ frames: 90 }); save(e, 'stamp.png'); }
{
  const e = elf(example(S, 'ex6-wipe.asm'));
  e.run({ frames: 20 }); e.holdIN(true); e.run({ frames: 2 }); e.holdIN(false); e.run({ frames: 14 });
  save(e, 'wipe.png');
}
