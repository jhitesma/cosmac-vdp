// The pictures of chapter 10: the card's screen after hexdump.asm and
// after primes.asm, from the model. Run: node book/tools/ch10-numbers-figs.mjs
import { join } from 'node:path';
import { elf, example, BOOK } from '../test/harness.mjs';

const dir = join(BOOK, 'out', 'img', 'ch10-numbers');
for (const name of ['hexdump', 'primes']) {
  const e = elf(example('ch10-numbers', name + '.asm'));
  if (!e.untilIdle({ frames: 5000 })) throw new Error(name + ' did not finish');
  e.run({ frames: 2 });
  e.savePNG(join(dir, name + '.png'));
  console.log(name + '.png');
}
