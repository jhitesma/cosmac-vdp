// model/asm1802.js must match tools/asm1802.py exactly: same ROM, symbols, listing and
// errors, for every .asm file in the repository and for the error cases below.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { readFileSync, readdirSync, writeFileSync, mkdtempSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { assemble, toRomJson, evaluate } from '../asm1802.js';

const root = join(dirname(fileURLToPath(import.meta.url)), '..', '..');
const work = mkdtempSync(join(tmpdir(), 'asm1802-'));

function python(src) {
  const inPath = join(work, 'in.asm'), outPath = join(work, 'out.json');
  writeFileSync(inPath, src);
  try {
    execFileSync('python3', [join(root, 'tools', 'asm1802.py'), inPath, outPath], { stdio: 'pipe' });
    return { json: JSON.parse(readFileSync(outPath, 'utf8')) };
  } catch (e) {
    const lines = e.stderr.toString().trim().split('\n');
    return { error: lines[lines.length - 1].replace(/^\w+Error: /, '') };
  }
}
function js(src) {
  try { return { json: toRomJson(assemble(src)) }; } catch (e) { return { error: e.message }; }
}

const sources = [
  ...readdirSync(join(root, 'conformance')).filter(f => f.endsWith('.asm')).map(f => join('conformance', f)),
  ...readdirSync(join(root, 'model', 'emma', 'progs')).filter(f => f.endsWith('.asm')).map(f => join('model', 'emma', 'progs', f)),
];

for (const file of sources) {
  test(`same output as asm1802.py: ${file}`, () => {
    const src = readFileSync(join(root, file), 'utf8');
    assert.deepEqual(js(src), python(src));
  });
}

const cases = {
  'expressions': 'X = 3\n        .db (7*40+4) & 255, HIGH(1000), LOW(-1), X << 2, 7 // 2, 7 / 2, -7 // 2, -7 % 3, ~0 & 255, $1F | 0x20, 2 ** 3, R7 + RA\n',
  'forward reference': '        LBR  far\n        .org $300\nfar:    BR   far\n',
  'strings with ; and ,': '        .db "a;b, c", 1 ; comment "x"\n',
  'short branch across a page': '        .org $FE\n        BR   $0105\n',
  'port 0': '        OUT  0\n',
  'port 8': '        INP  8\n',
  'LDN R0': '        LDN  R0\n',
  'unknown mnemonic': '        FOO  1\n',
  'undefined symbol': '        LDI  nothere\n',
  'overlap': '        .db 1\n        .org 0\n        .db 2\n',
  'label defined twice': 'a:      NOP\n        BR   a\na:      NOP\n',
  'label and = with one name': 'a = 5\na:      NOP\n',
  'name set twice by =': 'a = 5\na = 6\n',
};
for (const name of ['label defined twice', 'label and = with one name', 'name set twice by =']) {
  test(`${name} is an error`, () => assert.match(js(cases[name]).error, /already defined on line/));
}
for (const [name, src] of Object.entries(cases)) {
  test(`same result as asm1802.py: ${name}`, () => assert.deepEqual(js(src), python(src)));
}

test('expression evaluator follows Python precedence', () => {
  assert.equal(evaluate('1 + 2 * 3 << 1 & 0xFF | 1', {}), ((1 + 2 * 3) << 1 & 0xFF) | 1);
  assert.equal(evaluate('-(3) // 2', {}), -2);
});
