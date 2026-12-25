// The pictures of chapter 15, from the model: node book/tools/ch15-tiles-figs.mjs
import { writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { elf, example, png, BOOK } from '../test/harness.mjs';

const S = 'ch15-tiles', OUT = join(BOOK, 'out', 'img', S);
const ready = name => { const e = elf(example(S, name)); e.run({ frames: 40 }); return e; };
// crops of the picture, each scaled by k, side by side with a gap
function crops(e, list, k, gap = 16) {
  const f = e.render(), w = list.reduce((a, c) => a + c[2] * k, 0) + gap * (list.length - 1);
  const h = Math.max(...list.map(c => c[3] * k));
  const out = new Uint8Array(w * h * 4);
  let ox = 0;
  for (const [x0, y0, cw, ch] of list) {
    for (let y = 0; y < ch * k; y++) for (let x = 0; x < cw * k; x++) {
      const s = ((y0 + Math.floor(y / k)) * 640 + x0 + Math.floor(x / k)) * 4, d = (y * w + ox + x) * 4;
      out.set(f.subarray(s, s + 4), d);
    }
    ox += cw * k + gap;
  }
  return png(out, w, h);
}

let e = ready('tiletext.asm');
e.savePNG(join(OUT, 'tiletext.png'));
e = ready('floor.asm');
e.savePNG(join(OUT, 'floor.png'));
writeFileSync(join(OUT, 'unit.png'), crops(e, [[0, 0, 64, 64]], 5));
e = ready('banks.asm');
e.keys('39');
e.savePNG(join(OUT, 'banks.png'));
e = ready('walker.asm');
const f1 = e.render().slice();
e.keys('4');
// right and left side by side: the same 32 x 32 around the figure, x6
{
  const k = 6, f2 = e.render(), w = 32 * k * 2 + 24, h = 32 * k, out = new Uint8Array(w * h * 4);
  for (const [f, x0, ox] of [[f1, 296, 0], [f2, 288, 32 * k + 24]])
    for (let y = 0; y < h; y++) for (let x = 0; x < 32 * k; x++) {
      const s = ((216 + Math.floor(y / k)) * 640 + x0 + Math.floor(x / k)) * 4, d = (y * w + ox + x) * 4;
      out.set(f.subarray(s, s + 4), d);
    }
  writeFileSync(join(OUT, 'walker.png'), png(out, w, h));
}
e = ready('ex6-font1.asm');
e.savePNG(join(OUT, 'font1.png'));
console.log('pictures in', OUT);
