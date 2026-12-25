// The figures of chapter 11: the card's screen after the session the
// chapter walks through. Run: node book/tools/ch11-monitor-figs.mjs
import { join } from 'node:path';
import { elf, example, BOOK } from '../test/harness.mjs';

const e = elf(example('ch11-monitor', 'kmon.asm'));
const waiting = () => e.untilPC('GB2', { frames: 2000 });
for (const b of 'AD 70 00 EE F8 99 52 64 22 D5 - DD CC'.split(' ')) {
  waiting();
  if (b !== '-') e.keys(b);
  e.pressIN();
}
waiting();
e.savePNG(join(BOOK, 'out', 'img', 'ch11-monitor', 'session.png'));
console.log(e.screenLines().filter(Boolean).join('\n'));
