// The demos in web/examples: both assemblers agree on them (asm1802.py's Intel HEX,
// which is what goes to a real Elf through cosmac-loader), they fit their machines,
// out2.asm's generated tables are current, and they run on the reference model.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { readFileSync, readdirSync, mkdtempSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { assemble, evaluate } from '../asm1802.js';
import { Machine } from '../machine.js';

const root = join(dirname(fileURLToPath(import.meta.url)), '..', '..');
const examples = join(root, 'web', 'examples');
const work = mkdtempSync(join(tmpdir(), 'demos-'));
const load = f => assemble(readFileSync(join(examples, f), 'utf8'));

function hexBytes(path) {
  const m = new Map();
  for (const line of readFileSync(path, 'utf8').trim().split('\n')) {
    const b = Buffer.from(line.slice(1), 'hex');
    assert.equal(b.reduce((s, x) => s + x, 0) & 0xFF, 0, `checksum: ${line}`);
    if (b[3] === 0) for (let i = 0; i < b[0]; i++) m.set((b[1] << 8 | b[2]) + i, b[4 + i]);
  }
  return m;
}

for (const f of readdirSync(examples).filter(f => f.endsWith('.asm'))) {
  test(`asm1802.py's Intel HEX matches asm1802.js: ${f}`, () => {
    const hex = join(work, f + '.hex');
    execFileSync('python3', [join(root, 'tools', 'asm1802.py'), join(examples, f), hex], { stdio: 'pipe' });
    assert.deepEqual([...hexBytes(hex)].sort((a, b) => a[0] - b[0]), [...load(f).out].sort((a, b) => a[0] - b[0]));
  });
}

test('out2.asm tables are what tools/demotables.py writes', () => {
  execFileSync('python3', [join(root, 'tools', 'demotables.py'), '--check'], { stdio: 'pipe' });
});

for (const g of ['regisscene', 'tekscene']) {
  test(`${g}.asm script is what tools/${g}.py writes`, () => {
    execFileSync('python3', [join(root, 'tools', `${g}.py`), '--check'], { stdio: 'pipe' });
  });
}

test('life5.asm tables are what tools/life5.py writes', () => {
  execFileSync('python3', [join(root, 'tools', 'life5.py'), '--check'], { stdio: 'pipe' });
});

for (const g of ['snake', 'gems', 'lander', 'artillery', 'vaults', 'fractal']) {
  test(`${g}.asm graphics and tables are what tools/${g}.py writes`, () => {
    execFileSync('python3', [join(root, 'tools', `${g}.py`), '--check'], { stdio: 'pipe' });
  });
}

// "LDI LOW(X) + n" builds a pointer in X's page: wrong if X + n is on the next page
for (const f of readdirSync(examples).filter(f => f.endsWith('.asm'))) {
  test(`${f}: no LOW(X) + n past the end of X's page`, () => {
    const src = readFileSync(join(examples, f), 'utf8'), { syms } = load(f);
    for (const [line, x, n] of src.matchAll(/LOW\((\w+)\)\s*\+\s*(\d+)/g))
      if (x in syms) assert.ok((syms[x] & 0xFF) + +n < 256, `${line}: ${x} is ${syms[x].toString(16)}`);
  });
}

for (const f of ['out2-pe.asm', 'out2-pe-copper.asm']) {
  test(`${f} fits below cosmac-loader stage 2 on a 256-byte PE Elf (0000-008E)`, () => {
    assert.ok(Math.max(...load(f).out.keys()) <= 0x8E);
  });
}

test('out2.asm patches data through the right page', () => {
  // "LDI HIGH(X) ... LDI LOW(X+n)" builds a pointer to X+n with X's page: wrong if
  // X+n is on the next page (a template that crosses a page boundary).
  const src = readFileSync(join(examples, 'out2.asm'), 'utf8');
  const { syms } = load('out2.asm');
  const bad = [];
  for (const [, x, n] of src.matchAll(/LDI\s+HIGH\((\w+)\)[^\n]*\n(?:[^\n]*\n){0,4}?\s*LDI\s+LOW\(\1\s*\+\s*([^)]+)\)/g)) {
    const a = syms[x], b = evaluate(`${x}+${n}`, syms);
    if (a >> 8 !== b >> 8) bad.push(`${x}+${n}`);
  }
  assert.deepEqual(bad, []);
});

test('out2.asm stays below its buffers (7A00) on a 32K Elf II', () => {
  assert.ok(Math.max(...load('out2.asm').out.keys()) < 0x7A00);
});

function boot(f) {
  const m = new Machine({ host: { out() {}, inp: () => undefined, ef: () => false } });
  for (const [a, b] of load(f).out) m.mem[a] = b;
  return m;
}
function colours(m) {
  const s = new Set(); const f = m.vdp.frame;
  for (let i = 0; i < f.length; i += 4 * 97) s.add(f[i] << 16 | f[i + 1] << 8 | f[i + 2]);
  return s.size;
}

test('out2.asm boots, precalculates and reaches the Pixie screen', () => {
  const { syms } = load('out2.asm');
  const m = boot('out2.asm');
  m.runFrames(900);
  assert.ok(m.cpu.r[7] > syms.timeline + 6, 'the timeline has moved past its first event');
  assert.ok(colours(m) > 2);
});

test('out2-pe-copper.asm draws moving bars', () => {
  const m = boot('out2-pe-copper.asm');
  m.runFrames(60);
  const a = Buffer.from(m.vdp.frame);
  m.runFrames(10);
  assert.ok(colours(m) > 8);
  assert.notDeepEqual(Buffer.from(m.vdp.frame), a);
});

test('out2-pe.asm draws its texture and cycles it', () => {
  const m = boot('out2-pe.asm');
  m.runFrames(380);
  const a = Buffer.from(m.vdp.frame);
  m.runFrames(5);
  assert.ok(colours(m) > 8);
  assert.notDeepEqual(Buffer.from(m.vdp.frame), a);
});
