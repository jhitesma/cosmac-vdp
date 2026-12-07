// The reference model's Q terminal (model/qterm.js: text, Tek 4014, ReGIS)
// on an 1802 program from web/examples: run it on the model's Elf for the
// time given, then write the card's frame as a PPM, for make test to compare
// byte for byte with the firmware's (tek_test.c, regis_test.c).
// usage: node firmware/test/q_model_frame.mjs PROGRAM.asm SECONDS OUT.ppm
import { readFileSync, writeFileSync } from 'node:fs';
import { assemble } from '../../model/asm1802.js';
import { Machine } from '../../model/machine.js';

const [file, seconds, out] = process.argv.slice(2);
const r = assemble(readFileSync(file, 'utf8'));
const m = new Machine({ clockHz: 3_579_545 / 2, qterm: true });
for (const [a, b] of r.out) m.mem[a] = b;
while (m.us() < +seconds * 1e6) m.run(10000);
m.runFrames(2);                     // a whole frame drawn after the last byte
const f = m.vdp.frame, rgb = Buffer.alloc(640 * 480 * 3);
for (let i = 0; i < 640 * 480; i++) { rgb[i * 3] = f[i * 4]; rgb[i * 3 + 1] = f[i * 4 + 1]; rgb[i * 3 + 2] = f[i * 4 + 2]; }
writeFileSync(out, Buffer.concat([Buffer.from('P6 640 480 255\n'), rgb]));
const q = m.qterm;
console.log(`${file} on the model: ${q.bytes} bytes at ${q.serial.baud} baud, ${q.serial.errors} framing errors, ${q.tek.vectors} Tek vectors`);
