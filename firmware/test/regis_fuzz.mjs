// Random ReGIS scripts (seeded) for make test: commands, options, coordinates,
// strings, macrographs and some junk, mixed. Both the model and regis.c draw
// them (regis_frames.mjs, regis_test.c) and the frames must be identical,
// which reaches corners the hand-written scripts don't.
// usage: node firmware/test/regis_fuzz.mjs OUT_DIR COUNT
import { writeFileSync, mkdirSync } from 'node:fs';
import { join } from 'node:path';

const [out, count] = [process.argv[2], +process.argv[3]];
mkdirSync(out, { recursive: true });
let seed = 1802;
const rnd = n => { seed ^= seed << 13; seed >>>= 0; seed ^= seed >>> 17; seed ^= seed << 5; seed >>>= 0; return seed % n; };
const pick = a => a[rnd(a.length)];
const num = () => (rnd(3) ? (rnd(2) ? '+' : '-') + rnd(120) : String(rnd(800))) + pick(['', '', '', '', '.5', 'E0']);
const xy = () => pick([`[${num()},${num()}]`, `[${num()}]`, `[,${num()}]`, '[]', `[${num()},${num()}]`]);
const spec = () => pick(['(R)', '(G)', '(B)', '(W)', '(D)', `(H${rnd(360)}L${rnd(101)}S${rnd(101)})`, '(AY)', `(AH${rnd(360)}L50S80)`]);
const write = () => pick(['V', 'R', 'E', 'C', `I${rnd(16)}`, `I${spec()}`, `P${rnd(10)}`, `P${rnd(2)}${rnd(2)}${rnd(2)}${rnd(2)}`,
  `P${rnd(10)}(M${1 + rnd(5)})`, `N${rnd(2)}`, `M${1 + rnd(30)}`, `F${rnd(16)}`]);
const pv = () => Array.from({ length: 1 + rnd(6) }, () => rnd(10)).join('');
function command() {
  const r = rnd(40);
  if (r >= 14 && r < 30) return pick([`V${xy()}${xy()}`, `C${xy()}`, `F(C[+${rnd(80)}])`, `P[${rnd(800)},${rnd(480)}]`]);
  if (r >= 30 && r < 38) return `W(I${rnd(16)}${rnd(3) ? '' : ',' + write()})`;
  if (r >= 38) return `S(${pick(['E', 'I' + rnd(16), 'M' + rnd(16) + spec()])})`;
  switch (r) {
    case 0: return `P${xy()}${rnd(2) ? xy() : ''}`;
    case 1: return `V${xy()}${xy()}${rnd(2) ? xy() : ''}`;
    case 2: return `W(${write()}${rnd(2) ? ',' + write() : ''})`;
    case 3: return `C${xy()}`;
    case 4: return `C(A${pick(['', '-'])}${rnd(400)}${rnd(2) ? 'C' : ''})${xy()}`;
    case 5: return `C(${pick(['B', 'S'])})${xy()}${xy()}${xy()}${rnd(2) ? xy() : ''}(E)`;
    case 6: return `F(${pick(['V', 'C'])}${xy()}${xy()}${xy()})`;
    case 7: return `T${pick(['', '(S' + rnd(18) + ')', '[' + num() + ',' + num() + ']', '(H' + rnd(5) + ')', '(B)', '(E)'])}'${pick(['A', 'Hi', 'ReGIS', "it''s", '1802\r\nok'])}'`;
    case 8: return `S(${pick(['I' + spec(), 'M' + rnd(16) + spec() + rnd(16) + spec(), 'A[0,0][' + (100 + rnd(900)) + ',' + (100 + rnd(600)) + ']', 'A[0,0][799,479]', 'A[799,479][0,0]'])})`;
    case 9: return `${pick(['P', 'V', 'C'])}${pv()}`;
    case 10: return `@:${pick(['A', 'B', 'z'])}${pick(['V[+30][,+30]', 'C[+10]', "T'm'", 'W(I3)P[+5]'])}@;`;
    case 11: return `@${pick(['A', 'b', 'Z', '.'])}`;
    case 12: return `${pick(['V', 'P'])}(${pick(['B', 'S', 'E', 'W(I2)'])})${xy()}${rnd(2) ? '(E)' : ''}`;
    default: return pick([';', ' ', ',', 'Q', '(', ')', ']', '[1', "'", 'L(A1)', 'R(P)', 'X9']);
  }
}
for (let k = 0; k < count; k++) {
  const parts = Array.from({ length: 20 + rnd(60) }, command);
  writeFileSync(join(out, `fuzz${String(k).padStart(3, '0')}.rgs`), '; fuzz\n' + parts.join('') + '\n');
}
