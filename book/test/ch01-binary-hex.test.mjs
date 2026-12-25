// Chapter 1, Binary, hex and the byte: every program and every claim the
// page makes about it, on the model.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { elf, example, examples, build, checkListings, BOOK, MC_PER_S, MC_US, FRAME_IT } from './harness.mjs';
import { listingText } from '../../model/asm1802.js';

const SLUG = 'ch01-binary-hex';
const ex = name => example(SLUG, name);
const bytes = src => { const { out } = build(src); return [...out].sort((a, b) => a[0] - b[0]); };
const raw = (...b) => '        .org 0\n        .db ' + b.map(v => '0x' + v.toString(16)).join(', ') + '\n';
const page = join(BOOK, 'out', SLUG + '.html');

test('every example assembles, fits 32K and stays inside it', () => {
  const names = examples(SLUG);
  assert.deepEqual(names, ['ex5-date.asm', 'ex6-down.asm', 'ex7-page.asm', 'qon.asm', 'show42.asm',
    'walk.asm', 'walk2.asm', 'walkstep.asm']);
  for (const n of names) {
    const src = ex(n);
    assert.match(src, /^; \S+\.asm \(chapter 1/, `${n}: header`);
    assert.ok(!src.includes('\t'), `${n}: a tab`);
    for (const l of src.split('\n')) {
      const i = l.indexOf(';');
      if (i > 0) assert.equal(i, 32, `${n}: comment not in column 33: ${l}`);
    }
    const e = elf(src);
    e.run({ frames: 30 });
    assert.equal(e.outside, 0, `${n}: touched memory above 0x7FFF`);
    assert.equal(e.term, '', `${n}: the Q terminal printed something`);
  }
});

test('show42: the display shows 42, the 1802 stops at IDL with R0 = 0x0003', () => {
  const e = elf(ex('show42.asm'));
  assert.deepEqual(bytes(ex('show42.asm')), [[0, 0x64], [1, 0x42], [2, 0x00]]);
  e.run({ s: 2 });
  assert.equal(e.hex, 0x42);
  assert.equal(e.hexLog.length, 1);
  assert.ok(e.idle);
  assert.equal(e.r(0), 0x0003);
  assert.equal(e.cpu.p, 0); assert.equal(e.cpu.x, 0);
  // The listing the emulator's Listing tab shows (quoted on the page)
  assert.equal(listingText(e.listing).split('\n')[4], '0000  64 42 00          .db 0x64, 0x42, 0x00');
});

test('qon: Q lights after one instruction and stays lit; the terminal prints nothing', () => {
  const e = elf(ex('qon.asm'));
  e.run({ s: 3 });
  assert.equal(e.q, 1);
  assert.deepEqual(e.qLog, [{ q: 1, mc: 2 }]);
  assert.ok(e.idle);
  assert.equal(e.r(0), 0x0002);
  assert.equal(e.term, '');
});

test('walk: 01 02 04 ... 80 in eight instruction times (71.5 us), then BR holds at 0x0010', () => {
  const src = ex('walk.asm');
  const e = elf(src);
  e.run({ s: 1 });
  assert.deepEqual(e.hexLog.map(h => h.v), [1, 2, 4, 8, 0x10, 0x20, 0x40, 0x80]);
  // each OUT 4 is logged before its own two machine cycles are counted
  assert.deepEqual(e.hexLog.map(h => h.mc), [0, 2, 4, 6, 8, 10, 12, 14]);
  const it = (e.hexLog[7].mc + 2) / 2;
  assert.equal(it, 8);
  assert.equal(Math.round(it * 2 * MC_US), 72);          // "about 72 us"
  assert.equal((it * 2 * MC_US).toFixed(1), '71.5');
  assert.equal(e.hex, 0x80);
  assert.equal(e.pc, 0x0010);
  assert.equal(bytes(src).length, 18);
  // each value doubles the last one: a bit moving left
  for (let i = 1; i < 8; i++) assert.equal(e.hexLog[i].v, e.hexLog[i - 1].v * 2);
});

test('walk2 assembles to exactly the bytes of walk', () => {
  assert.deepEqual(bytes(ex('walk2.asm')), bytes(ex('walk.asm')));
});

test('walkstep: one Step per value, R0 up by two each time, BR back to 0x0000', () => {
  const src = ex('walkstep.asm');
  const e = elf(src);
  const shown = [], r0 = [];
  for (let i = 0; i < 18; i++) { e.step(); shown.push(e.hex); r0.push(e.r(0)); }
  assert.deepEqual(shown, [1, 2, 4, 8, 0x10, 0x20, 0x40, 0x80, 0x80, 1, 2, 4, 8, 0x10, 0x20, 0x40, 0x80, 0x80]);
  assert.deepEqual(r0.slice(0, 9), [2, 4, 6, 8, 10, 12, 14, 16, 0]);
  // differs from walk only in its last byte
  const a = bytes(src), b = bytes(ex('walk.asm'));
  assert.deepEqual(a.slice(0, 17), b.slice(0, 17));
  assert.deepEqual(a[17], [17, 0x00]);
  // at full speed: a pass is 9 instruction times, about 12,400 passes a second
  const f = elf(src);
  f.run({ s: 1 });
  const passes = f.hexLog.length / 8;
  assert.ok(Math.abs(passes - MC_PER_S / 18) < 2);
  assert.equal(Math.round(MC_PER_S / 2 / 9 / 100) * 100, 12_400);
});

test('instruction time figures quoted from section 2.4', () => {
  assert.equal((16 / (3_579_545 / 2) * 1e6).toFixed(2), '8.94');
  assert.equal(Math.round(MC_PER_S / 2), 111_861);
  assert.equal(Math.round(FRAME_IT), 1_866);
});

test('exercise 3: what three byte sequences do', () => {
  // (a) 64 64 64 00 00: shows 64, then 00, stops at 0x0004
  let e = elf(raw(0x64, 0x64, 0x64, 0x00, 0x00));
  e.run({ frames: 5 });
  assert.deepEqual(e.hexLog.map(h => h.v), [0x64, 0x00]);
  assert.ok(e.idle); assert.equal(e.r(0), 0x0005);
  // (b) 64 30 30 00: 30 for ever, a loop of two instructions
  e = elf(raw(0x64, 0x30, 0x30, 0x00));
  e.run({ frames: 5 });
  assert.ok(!e.idle);
  assert.ok(e.hexLog.length > 1000 && e.hexLog.every(h => h.v === 0x30));
  // (c) 7B 64 7A 30 00: Q on, display 7A, the 7A is never run as REQ
  e = elf(raw(0x7B, 0x64, 0x7A, 0x30, 0x00));
  e.run({ frames: 5 });
  assert.equal(e.q, 1);
  assert.equal(e.qLog.length, 1);
  assert.ok(e.hexLog.every(h => h.v === 0x7A));
});

test('exercise 4: decimal in the source shows as hex on the display', () => {
  let e = elf('        .org 0\n        .db 0x64, 10, 0x00\n'); e.run({ frames: 2 });
  assert.equal(e.hex, 0x0A);
  e = elf('        .org 0\n        .db 0x64, 0b00010000, 0x00\n'); e.run({ frames: 2 });
  assert.equal(e.hex, 0x10);
  e = elf('        .org 0\n        .db 0x64, 25, 0x00\n'); e.run({ frames: 2 });
  assert.equal(e.hex, 0x19);
});

test('exercise 5: the date shows 12, then 25, then the 1802 stops', () => {
  const e = elf(ex('ex5-date.asm'));
  e.run({ frames: 5 });
  assert.deepEqual(e.hexLog.map(h => h.v), [0x12, 0x25]);
  assert.ok(e.idle);
  assert.equal(bytes(ex('ex5-date.asm')).length, 5);
});

test('exercise 6: 80 down to 01 in exactly 16 bytes, then the 00 at 0x0010 stops it', () => {
  const src = ex('ex6-down.asm');
  assert.equal(bytes(src).length, 16);
  assert.equal(Math.max(...bytes(src).map(b => b[0])), 0x000F);
  const e = elf(src);
  e.run({ frames: 5 });
  assert.deepEqual(e.hexLog.map(h => h.v), [0x80, 0x40, 0x20, 0x10, 8, 4, 2, 1]);
  assert.ok(e.idle);
  assert.equal(e.r(0), 0x0011);
  // with something else at 0x0010 it would not stop there: a 64 there shows the next byte
  const f = elf(src); f.poke(0x10, 0x64, 0x99, 0x00);
  f.run({ frames: 5 });
  assert.deepEqual(f.hexLog.map(h => h.v).slice(8), [0x99]);
  // 0x100 does not fit a byte: the assembler keeps the low eight bits, 00
  assert.deepEqual(bytes('        .org 0\n        .db 0x64, 0x100\n'), [[0, 0x64], [1, 0x00]]);
  const g = elf('        .org 0\n        OUT 4\n        .db 0x100\n        .db 0x00\n');
  g.run({ frames: 2 });
  assert.equal(g.hex, 0x00);
});

test('exercise 7: across the page, BR "to 0x0000" goes to 0x0100', () => {
  const src = ex('ex7-page.asm');
  const e = elf(src);
  const shown = [], pcs = [];
  for (let i = 0; i < 12; i++) { e.step(); shown.push(e.hex); pcs.push(e.pc); }
  assert.deepEqual(shown, [0, 1, 2, 4, 8, 8, 8, 8, 8, 8, 8, 8]);
  assert.deepEqual(pcs.slice(0, 7), [0xFA, 0xFC, 0xFE, 0x100, 0x102, 0x100, 0x102]);
  e.run({ s: 1 });
  assert.ok(e.hexLog.slice(3).every(h => h.v === 8));
  assert.ok(e.pc >= 0x100 && e.pc < 0x104);
  // the mnemonic BR 0x00 there is refused, with this message
  const asMnemonic = src.replace('        .db 0x30, 0x00', '        BR 0x00');
  assert.throws(() => build(asMnemonic), { message: 'line 15: short branch BR 0x00 from 0102 to 0000 crosses page' });
  // 0x0102-0x0103 hold 30 00; between 0x0002 and 0x00F9 memory is 00
  assert.deepEqual(e.peek(0x102, 2), [0x30, 0x00]);
});

test('exercise 1 and 2: the conversions in the answers', () => {
  assert.equal(0b10110110, 0xB6); assert.equal(0xB6, 182);
  assert.equal((200).toString(2), '11001000'); assert.equal((200).toString(16), 'c8');
  assert.equal(0x3F, 63); assert.equal((0x3F).toString(2), '111111');
  assert.equal(0x7FFF, 32_767);
  assert.equal(0x2A, 42); assert.equal((0x2A).toString(2), '101010');
  assert.equal(0x42, 66); assert.equal((66).toString(2), '1000010');
  assert.equal(0xFFFF, 65_535); assert.equal(1 << 16, 65_536);
  assert.equal(0x8000, 32_768);
  // the worked examples in the prose
  assert.equal(0b1101, 13); assert.equal((1000).toString(16), '3e8'); assert.equal((1000).toString(2), '1111101000');
  assert.equal(0xC8, 200); assert.equal(0x1F4, 500);
});

test('the page: listings match the example files', { skip: !existsSync(page) }, () => {
  const n = checkListings(SLUG);
  assert.ok(n >= 8);
  const html = readFileSync(page, 'utf8');
  for (const f of examples(SLUG)) assert.ok(html.includes(`data-file="${f}"`), `${f} is not on the page`);
});

test('walkstep at full speed: 80 is latched two instruction times of every nine', () => {
  const e = elf(ex('walkstep.asm'));
  e.run({ ms: 10 });
  const log = e.hexLog.slice(16, 16 + 9 * 8 + 1), held = {};
  for (let i = 0; i + 1 < log.length; i++) held[log[i].v] = (held[log[i].v] ?? 0) + (log[i + 1].mc - log[i].mc) / 2;
  for (const v of [1, 2, 4, 8, 0x10, 0x20, 0x40]) assert.equal(held[v], 9);
  assert.equal(held[0x80], 18);
});

test('the Intel HEX records quoted on the page', () => {
  const hex = out => {
    const data = [...out].sort((a, b) => a[0] - b[0]).map(b => b[1]);
    const rec = [data.length, 0, 0, 0, ...data];
    const sum = (-rec.reduce((a, b) => a + b, 0)) & 0xFF;
    return ':' + [...rec, sum].map(b => b.toString(16).toUpperCase().padStart(2, '0')).join('');
  };
  assert.equal(hex(build(ex('show42.asm')).out), ':0300000064420057');
  assert.equal(hex(build(ex('qon.asm')).out), ':020000007B0083');
  assert.equal(0x03 + 0x64 + 0x42, 0xA9); assert.equal(0x100 - 0xA9, 0x57);
});

test('the page\'s other listings are what the tools print', { skip: !existsSync(page) }, async () => {
  const { listings } = await import('./harness.mjs');
  const { execFileSync } = await import('node:child_process');
  const others = listings(SLUG).filter(l => l.kind === 'other');
  assert.equal(others.length, 4);
  const show = listingText(build(ex('show42.asm')).listing);
  const trim = t => t.split('\n').map(l => l.trimEnd()).join('\n').trim();
  assert.equal(trim(others[0].text), trim(show));  // the page drops trailing spaces
  const w2 = listingText(build(ex('walk2.asm')).listing).split('\n');
  for (const l of others[1].text.split('\n')) if (l !== '...') assert.ok(w2.includes(l), `not in walk2's listing: ${l}`);
  const { tmpdir } = await import('node:os');
  const tmp = join(tmpdir(), `ch01-show42-${process.pid}.hex`);
  const said = execFileSync('python3', ['tools/asm1802.py', join('book', 'examples', SLUG, 'show42.asm'), tmp], { cwd: join(BOOK, '..') }).toString();
  const hexText = readFileSync(tmp, 'utf8').trim();
  assert.equal(others[2].text, `$ python3 tools/asm1802.py book/examples/${SLUG}/show42.asm show42.hex\n${said.trim()}\n$ cat show42.hex\n${hexText}`);
  assert.equal(others[3].text, 'line 15: short branch BR 0x00 from 0102 to 0000 crosses page');
});

test('the emulator tour: 0xA5 and a bare 42 in show42', () => {
  let e = elf(ex('show42.asm').replace('0x42, 0x00', '0xA5, 0x00')); e.run({ frames: 2 });
  assert.equal(e.hex, 0xA5);
  e = elf(ex('show42.asm').replace('0x42, 0x00', '42, 0x00')); e.run({ frames: 2 });
  assert.equal(e.hex, 0x2A);
  assert.equal(build(ex('show42.asm')).out.size, 3);           // "Assembled 3 bytes."
  // exercise 5's note: with 30 00 in place of the IDL it loops and Step shows the month
  e = elf(ex('ex5-date.asm').replace('        .db 0x00', '        .db 0x30, 0x00'));
  const shown = []; for (let i = 0; i < 6; i++) { e.step(); shown.push(e.hex); }
  assert.deepEqual(shown, [0x12, 0x25, 0x25, 0x12, 0x25, 0x25]);
});
