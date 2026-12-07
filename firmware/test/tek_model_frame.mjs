// The reference model's Q terminal (model/qterm.js) on web/examples/tekdemo.asm:
// run it on the model's Elf for 8 s, then write the card's frame as a PPM for
// make test to compare byte for byte with the firmware's (tek_test.c).
// usage: node firmware/test/tek_model_frame.mjs OUT.ppm
import { readFileSync, writeFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { assemble } from '../../model/asm1802.js';
import { Machine } from '../../model/machine.js';

const root = join(dirname(fileURLToPath(import.meta.url)), '..', '..');
const r = assemble(readFileSync(join(root, 'web', 'examples', 'tekdemo.asm'), 'utf8'));
const m = new Machine({ clockHz: 3_579_545 / 2, qterm: true });
for (const [a, b] of r.out) m.mem[a] = b;
while (m.us() < 8e6) m.run(10000);
m.runFrames(2);                     // a whole frame drawn after the last byte
const f = m.vdp.frame, rgb = Buffer.alloc(640 * 480 * 3);
for (let i = 0; i < 640 * 480; i++) { rgb[i * 3] = f[i * 4]; rgb[i * 3 + 1] = f[i * 4 + 1]; rgb[i * 3 + 2] = f[i * 4 + 2]; }
writeFileSync(process.argv[2], Buffer.concat([Buffer.from('P6 640 480 255\n'), rgb]));
console.log(`tekdemo on the model: ${m.qterm.bytes} bytes, ${m.qterm.tek.vectors} vectors, ${m.qterm.serial.errors} framing errors`);
