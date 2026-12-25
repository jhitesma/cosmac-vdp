// The pictures of chapter 17 (book/out/img/ch17-budget/), from the model:
//   node book/tools/ch17-budget-figs.mjs
import { join } from 'node:path';
import { elf, example, BOOK } from '../test/harness.mjs';

const OUT = join(BOOK, 'out', 'img', 'ch17-budget');
const S = 'ch17-budget';
const VARS = 0x7800, GRID = 0x7000, STEP = [-64, 1, 64, -1], KEY_OF = [9, 6, 1, 4];

// the field as field.asm leaves it
{
  const e = elf(example(S, 'field.asm'));
  e.untilIdle({ frames: 100 }); e.run({ frames: 2 });
  e.savePNG(join(OUT, 'field.png'));
}

// a player that takes the way with the most floor it can reach
function steer(e) {
  const v = o => e.mem[VARS + o], head = (v(8) << 8) | v(9);
  const qn = v(3), d = qn ? v(3 + qn) : v(7);
  const free = a => e.mem[a] === 0;
  const area = a => {
    const seen = new Set([a]), todo = [a];
    while (todo.length && seen.size < 400) {
      const x = todo.pop();
      for (const s of STEP) { const y = x + s; if (!seen.has(y) && free(y)) { seen.add(y); todo.push(y); } }
    }
    return seen.size;
  };
  let best = d, bn = -1;
  for (const c of [d, (d + 3) & 3, (d + 1) & 3]) {
    const n = free(head + STEP[c]) ? area(head + STEP[c]) : -1;
    if (n > bn) { bn = n; best = c; }
  }
  if (best !== d) e.key(KEY_OF[best]);
}
function afterMove(e) {
  const L = e.listing;
  for (let i = 1; i < L.length; i++) if (L[i][2].includes('.db HIGH(MOVE), LOW(MOVE)')) return L[i][0] + 2;
}

// TRAIL in the middle of round 1, and at its end
{
  const e = elf(example(S, 'trail.asm'));
  e.run({ frames: 60 });
  e.savePNG(join(OUT, 'title.png'));
  e.holdIN(true); e.untilPC('WT2'); e.holdIN(false);
  const after = afterMove(e);
  for (let n = 1; ; n++) {
    e.untilPC(after, { frames: 400 });
    const d = e.d; e.step();
    if (n === 150) { e.run({ frames: 1 }); e.savePNG(join(OUT, 'play.png')); }
    if (d) { console.log('round over after', n, 'moves, crash', d); break; }
    steer(e);
  }
  e.run({ frames: 10 });
  e.savePNG(join(OUT, 'over.png'));
}
console.log('written to', OUT);
