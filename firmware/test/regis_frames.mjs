// Draw each ReGIS test script (firmware/test/regis/*.rgs) with the reference
// model's ReGIS (model/regis.js, through model/qterm.js's routing, as bytes
// from Q) and write the frame as OUT/NAME.ppm, for make test to compare with
// the firmware's (regis_test.c) and for a look. Lines starting with ';'
// are comments; the rest is sent as is between ESC P 1 p and ESC \.
// usage: node firmware/test/regis_frames.mjs OUT_DIR [SCRIPT_DIR]
import { readFileSync, writeFileSync, readdirSync, mkdirSync } from 'node:fs';
import { join, dirname, basename } from 'node:path';
import { fileURLToPath } from 'node:url';
import { VDP } from '../../model/vdp.js';
import { QTerminal } from '../../model/qterm.js';

const here = dirname(fileURLToPath(import.meta.url));
const out = process.argv[2];
mkdirSync(out, { recursive: true });
const dir = process.argv[3] || join(here, 'regis');
for (const f of readdirSync(dir).filter(f => f.endsWith('.rgs')).sort()) {
  const v = new VDP(), t = new QTerminal(v);
  const body = readFileSync(join(dir, f), 'latin1').split('\n').filter(l => !l.startsWith(';')).join('\n');
  const bytes = Buffer.from('\x1bP1p' + body + '\x1b\\', 'latin1');
  t.emit(bytes);
  v.advance(800 * 525 * 2);
  const rgb = Buffer.alloc(640 * 480 * 3);
  for (let i = 0; i < 640 * 480; i++) for (let c = 0; c < 3; c++) rgb[i * 3 + c] = v.frame[i * 4 + c];
  writeFileSync(join(out, basename(f, '.rgs') + '.ppm'), Buffer.concat([Buffer.from('P6 640 480 255\n'), rgb]));
}
