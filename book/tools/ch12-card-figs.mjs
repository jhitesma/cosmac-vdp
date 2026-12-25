// The screenshots of chapter 12, from the model: node book/tools/ch12-card-figs.mjs
import { elf, example, BOOK } from '../test/harness.mjs';
import { join } from 'node:path';
const S = 'ch12-card', dir = join(BOOK, 'out', 'img', S);
const shot = (name, png, go) => { const e = elf(example(S, name)); go(e); e.savePNG(join(dir, png)); };
shot('hello.asm', 'hello.png', e => e.untilIdle());
shot('colors.asm', 'colors.png', e => e.untilIdle({ frames: 200 }));
shot('step.asm', 'step.png', e => e.untilIdle());
shot('regs.asm', 'regs.png', e => e.run({ frames: 3 }));
shot('typer.asm', 'typer.png', e => { e.run({ frames: 3 }); e.keys('1802'); e.pressIN(); e.keys('C0FFEE'); e.pressIN(); e.keys('DEADBEEF'); });
// regs.asm with the STRIDE group taken out: the map read 140 bytes a row
{
  const e = elf(example(S, 'regs.asm').replace(/^        \.db L1 \+ STRIDE, 2\n        \.db 160, 0.*\n/m, ''));
  e.run({ frames: 3 });
  e.savePNG(join(dir, 'nostride.png'));
}
