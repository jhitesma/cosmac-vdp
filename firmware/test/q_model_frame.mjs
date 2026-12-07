// The reference model's Q terminal (model/qterm.js: text, Tek 4014, ReGIS)
// on an 1802 program from web/examples: run it on the model's Elf for the
// time given, then write the card's frame as a PPM, for make test to compare
// byte for byte with the firmware's (tek_test.c, regis_test.c). Given the
// program's Q edges (qterm_edges.mjs), also a frame in each pause of 300 ms
// or more, as OUT-1.ppm, OUT-2.ppm ..., as regis_test.c writes them.
// usage: node firmware/test/q_model_frame.mjs PROGRAM.asm SECONDS OUT.ppm [EDGES.txt]
import { readFileSync, writeFileSync } from 'node:fs';
import { assemble } from '../../model/asm1802.js';
import { Machine } from '../../model/machine.js';

const [file, seconds, out, edges] = process.argv.slice(2);
const r = assemble(readFileSync(file, 'utf8'));
const m = new Machine({ clockHz: 3_579_545 / 2, qterm: true });
for (const [a, b] of r.out) m.mem[a] = b;
const render = m.vdp.renderLine;
const skip = () => {};

function write(path) {
  const f = m.vdp.frame, rgb = Buffer.alloc(640 * 480 * 3);
  for (let i = 0; i < 640 * 480; i++) { rgb[i * 3] = f[i * 4]; rgb[i * 3 + 1] = f[i * 4 + 1]; rgb[i * 3 + 2] = f[i * 4 + 2]; }
  writeFileSync(path, Buffer.concat([Buffer.from('P6 640 480 255\n'), rgb]));
}
// only the frames looked at are drawn (time)
function runTo(us) { m.vdp.renderLine = skip; while (m.us() < us) m.run(10000); m.vdp.renderLine = render; }

const holds = [];
if (edges) {
  const t = readFileSync(edges, 'utf8').trim().split('\n').map(l => +l.split(' ')[0]);
  for (let i = 1; i < t.length; i++) if (t[i] - t[i - 1] >= 300000) holds.push((t[i] + t[i - 1]) / 2);
}
holds.forEach((us, k) => {
  runTo(us);
  m.runFrames(2);
  write(out.replace(/\.ppm$/, `-${k + 1}.ppm`));
});
runTo(+seconds * 1e6);
m.runFrames(2);                     // a whole frame drawn after the last byte
write(out);
const q = m.qterm;
console.log(`${file} on the model: ${q.bytes} bytes at ${q.serial.baud} baud, ${q.serial.errors} framing errors, ${q.tek.vectors} Tek vectors, ${holds.length} pauses`);
