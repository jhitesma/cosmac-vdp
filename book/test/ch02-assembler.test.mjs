// Chapter 2, What an assembler does: every program and every claim of the page.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, existsSync } from 'node:fs';
import { join } from 'node:path';
import { elf, example, examples, build, checkListings, BOOK, MC_PER_S, MC_US } from './harness.mjs';
import { assemble, listingText } from '../../model/asm1802.js';

const SLUG = 'ch02-assembler';
const PAGE = join(BOOK, 'out', SLUG + '.html');
const src = name => example(SLUG, name);
const bytes = s => [...build(s).out.entries()].sort((a, b) => a[0] - b[0]);
const hexs = arr => arr.map(b => b.toString(16).toUpperCase().padStart(2, '0')).join(' ');
const err = s => { try { build(s); } catch (e) { return e.message; } return null; };
// Instructions run until the CPU idles or `max` have run; each step is one instruction here
const stepN = (e, n) => { for (let i = 0; i < n; i++) e.step(); };

// The page's data-kind="other" listings, by their data-name
const unesc = t => t.replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&amp;/g, '&');
function others() {
  const html = readFileSync(PAGE, 'utf8'), out = {};
  for (const m of html.matchAll(/<div class="listing"([^>]*)>\s*<pre>([\s\S]*?)<\/pre>/g)) {
    if (!/data-kind="other"/.test(m[1])) continue;
    const name = (m[1].match(/data-name="([^"]*)"/) || [])[1] ?? 'listing';
    out[name] = unesc(m[2]);
  }
  return out;
}
const hasPage = existsSync(PAGE);

test('every example builds inside 32K and runs without touching 0x8000 and up', () => {
  const files = examples(SLUG);
  assert.equal(files.length, 8);
  for (const f of files) {
    const e = elf(src(f));
    e.run({ ms: 20 });
    assert.equal(e.outside, 0, f);
    assert.equal(e.term, '', f);
  }
});

test('the listings on the page are the example files', { skip: !hasPage }, () => {
  assert.ok(checkListings(SLUG) >= 10);
});

test('opcode format: 176 register opcodes, 223 one-byte, 25 two-byte, 7 three-byte', () => {
  const regRows = [0x0, 0x1, 0x2, 0x4, 0x5, 0x8, 0x9, 0xA, 0xB, 0xD, 0xE];
  assert.equal(regRows.length * 16, 176);
  const MN = { LDN: 0x00, INC: 0x10, DEC: 0x20, LDA: 0x40, STR: 0x50, GLO: 0x80, GHI: 0x90, PLO: 0xA0, PHI: 0xB0, SEP: 0xD0, SEX: 0xE0 };
  for (const [m, base] of Object.entries(MN)) for (let n = 0; n < 16; n++) {
    if (m === 'LDN' && n === 0) continue;
    const s = `        ${m} R${n.toString(16).toUpperCase()}\n`;
    assert.deepEqual(bytes(s), [[0, base | n]], s);
  }
  // sizes by opcode, from the assembler: 255 defined (0x68 undefined)
  const two = [...Array(16).keys()].filter(n => n !== 8).map(n => 0x30 | n)
    .concat([0x7C, 0x7D, 0x7F, 0xF8, 0xF9, 0xFA, 0xFB, 0xFC, 0xFD, 0xFF]);
  const three = [0xC0, 0xC1, 0xC2, 0xC3, 0xC9, 0xCA, 0xCB];
  assert.equal(two.length, 25);
  assert.equal(three.length, 7);
  assert.equal(255 - two.length - three.length, 223);
  const names2 = ['BR', 'BQ', 'BZ', 'BDF', 'B1', 'B2', 'B3', 'B4', 'BNQ', 'BNZ', 'BNF', 'BN1', 'BN2', 'BN3', 'BN4',
    'ADCI', 'SDBI', 'SMBI', 'LDI', 'ORI', 'ANI', 'XRI', 'ADI', 'SDI', 'SMI'];
  const got2 = names2.map(m => { const b = bytes(`        ${m} 0\n`); assert.equal(b.length, 2, m); return b[0][1]; });
  assert.deepEqual(got2.sort((a, b) => a - b), two.sort((a, b) => a - b));
  const got3 = ['LBR', 'LBQ', 'LBZ', 'LBDF', 'LBNQ', 'LBNZ', 'LBNF'].map(m => { const b = bytes(`        ${m} 0\n`); assert.equal(b.length, 3); return b[0][1]; });
  assert.deepEqual(got3.sort((a, b) => a - b), three);
  // OUT 1-7 are 61-67, INP 1-7 69-6F; 60 is IRX
  for (let p = 1; p <= 7; p++) {
    assert.deepEqual(bytes(`        OUT ${p}\n`), [[0, 0x60 | p]]);
    assert.deepEqual(bytes(`        INP ${p}\n`), [[0, 0x68 | p]]);
  }
  assert.deepEqual(bytes('        IRX\n'), [[0, 0x60]]);
  assert.deepEqual(bytes('        SEQ\n        REQ\n'), [[0, 0x7B], [1, 0x7A]]);
  assert.equal(err('        LDN R0\n'), 'line 1: LDN R0 is IDL');
});

test('handasm.asm and handdb.asm: the same 15 bytes; 2A on the display, Q on', () => {
  const a = bytes(src('handasm.asm')), b = bytes(src('handdb.asm'));
  assert.deepEqual(a, b);
  assert.equal(a.length, 15);
  assert.equal(hexs(a.map(x => x[1])), 'F8 7F B2 F8 FF A2 E2 F8 2A 52 64 22 7B 30 0D');
  for (const f of ['handasm.asm', 'handdb.asm']) {
    const e = elf(src(f));
    e.run({ ms: 5 });
    assert.equal(e.hex, 0x2A);
    assert.equal(e.q, 1);
    assert.equal(e.r(2), 0x7FFF);
    assert.equal(e.r(0), 0x000D);
    assert.equal(e.peek(0x7FFF), 0x2A);
  }
  // R2 is 0x8000 just after the OUT, 0x7FFF after the DEC
  const e = elf(src('handasm.asm'));
  assert.ok(e.untilPC(0x000B));
  assert.equal(e.r(2), 0x8000);
  e.step();
  assert.equal(e.r(2), 0x7FFF);
  // the hand-assembly table: addresses of each line
  const { listing } = build(src('handasm.asm'));
  const addrs = listing.filter(l => l[1].length).map(l => l[0]);
  assert.deepEqual(addrs, [0, 2, 3, 5, 6, 7, 9, 0xA, 0xB, 0xC, 0xD]);
});

test('two passes: SQUARES is a forward reference; .org cannot use one', () => {
  const { syms, out } = build(src('table.asm'));
  assert.equal(syms.SHOW, 0x0007);
  assert.equal(syms.SQUARES, 0x0019);
  assert.deepEqual([out.get(7), out.get(8)], [0xF8, 0x00]);
  assert.deepEqual([out.get(0xA), out.get(0xB)], [0xF8, 0x19]);
  assert.deepEqual([out.get(0x17), out.get(0x18)], [0x30, 0x07]);
  assert.equal(out.size, 33);
  assert.equal(Math.max(...out.keys()), 0x0020);
  // .org with a name defined further down
  assert.equal(err('        .org X\n        NOP\nX = 5\n'), "line 1: name 'X' is not defined");
  assert.equal(err('X = 5\n        .org X\n        NOP\n'), null);
  // a constant may use a later label (resolved in pass 2)
  assert.equal(build('        LDI N\nL:      IDL\nN = L + 1\n').out.get(1), 3);
});

test('expressions are evaluated by the assembler, with Python precedence', () => {
  const one = s => bytes(`        LDI ${s}\n`)[1][1];
  assert.equal(one('1 + 2 << 4'), 0x30);
  assert.equal(one('HIGH(0x7FFF)'), 0x7F);
  assert.equal(one('LOW(0x7FFF)'), 0xFF);
  assert.equal(one('0x5A ^ 0xFF'), 0xA5);
  assert.equal(one('0b00011001'), 25);
  assert.equal(one('0x19'), 25);
  assert.equal(one('300'), 0x2C);
  assert.equal(one('0x1234'), 0x34);
  assert.equal(one('-1'), 0xFF);
  assert.equal(one('HIGH(0x1234 + 0x10)'), 0x12);
  assert.equal(one('LOW(0x1234 + 0x10)'), 0x44);
  assert.equal(one('HIGH(0x12F8 + 0x10)'), 0x13);
  assert.equal(hexs(bytes('        LDI 0x5A ^ 0xFF\n').map(x => x[1])), 'F8 A5');
  assert.equal(hexs(bytes('        LDI 0x1234\n').map(x => x[1])), 'F8 34');
  assert.deepEqual(bytes('        .db 256\n'), [[0, 0]]);
  assert.equal(hexs(bytes('        .db "HI", 0\n').map(x => x[1])), '48 49 00');
  assert.equal(hexs(bytes('        .db "A;B"\n').map(x => x[1])), '41 3B 42');
  // HIGH(X + 8) differs from HIGH(X) + 8
  const s = build(src('table.asm'));
  assert.notEqual((s.syms.SQUARES + 8) >> 8, (s.syms.SQUARES >> 8) + 8);
  // mnemonics in any case; register names in capitals only
  assert.deepEqual(bytes('        plo R2\n'), [[0, 0xA2]]);
  assert.equal(err('        PLO r2\n'), "line 1: name 'r2' is not defined");
  // an operand on an instruction that takes none is ignored
  assert.deepEqual(bytes('        SEQ 5\n'), [[0, 0x7B]]);
  // the header lines are what the emulator's About tab shows: lines starting with ;
  assert.ok(src('table.asm').split('\n').filter(l => l.startsWith(';')).length >= 2);
});

test('table.asm: Step shows the eight squares, R7 from 0019 to 0021; 15 instruction times a loop', () => {
  const e = elf(src('table.asm'));
  stepN(e, 10);                        // prologue and pointer: the first ten instructions
  assert.equal(e.r(7), 0x0019);
  assert.equal(e.hexLog.length, 0);
  const seen = [];
  for (let i = 0; i < 8; i++) { e.step(); seen.push(e.hex); }
  assert.equal(hexs(seen), '00 01 04 09 10 19 24 31');
  assert.equal(e.r(7), 0x0021);
  assert.equal(e.pc, 0x0016);
  // one pass of the loop, SHOW to SHOW: 15 instructions, 15 instruction times
  stepN(e, 2);
  assert.equal(e.pc, e.sym('SHOW'));
  const t0 = e.it;
  stepN(e, 15);
  assert.equal(e.pc, e.sym('SHOW'));
  assert.equal(e.it - t0, 15);
  assert.equal(Math.floor(MC_PER_S / 2 / 15), 7457);
  // measured: OUTs over one second of running
  const e2 = elf(src('table.asm'));
  e2.run({ s: 1 });
  assert.ok(Math.abs(e2.hexLog.length / 8 - 7457) <= 1, String(e2.hexLog.length / 8));
});

test('the listing of table.asm on the page is the assembler\'s', { skip: !hasPage }, () => {
  const page = others().listing;
  const full = listingText(assemble(src('table.asm')).listing).split('\n').map(l => l.replace(/\s+$/, '')).join('\n');
  assert.ok(page.startsWith('                STACK   = 0x7FFF'));
  assert.ok(full.includes(page), 'the page listing is not a run of the assembler listing');
  assert.ok(page.includes('0019            SQUARES:'));
});

test('poke.asm: 7F FF A5 by STR/OUT/DEC, IDL after 18 instructions (161 us)', () => {
  const e = elf(src('poke.asm'));
  assert.ok(e.untilIdle());
  assert.deepEqual(e.hexLog.map(h => h.v), [0x7F, 0xFF, 0xA5]);
  assert.equal(e.hex, 0xA5);
  assert.equal(e.it, 18);
  assert.equal(Math.round(e.us), 161);
  assert.equal(e.r(2), 0x7FFF);
  assert.equal(e.peek(0x7FFF), 0xA5);
  assert.equal(e.outside, 0);
  assert.equal(build(src('poke.asm')).out.size, 23);
  // IDL changed to BR 0x07: the three values over and over, R2 0x8000 only after each OUT
  const loop = src('poke.asm').replace(/        IDL$/m, '        BR 0x07');
  assert.notEqual(loop, src('poke.asm'));
  const l = elf(loop);
  const r2 = [];
  for (let i = 0; i < 17 * 3 + 5; i++) { l.step(); r2.push([l.cpu.r[0], l.r(2)]); }
  assert.deepEqual(l.hexLog.map(h => h.v).slice(0, 9), [0x7F, 0xFF, 0xA5, 0x7F, 0xFF, 0xA5, 0x7F, 0xFF, 0xA5]);
  for (const [pc, r] of r2.slice(5)) {
    const afterOut = [0x0B, 0x10, 0x15].includes(pc);
    assert.equal(r, afterOut ? 0x8000 : 0x7FFF, pc.toString(16));
  }
  // the prologue: 7 bytes, 5 instructions
  const pro = bytes(src('poke.asm')).slice(0, 7).map(x => x[1]);
  assert.equal(hexs(pro), 'F8 7F B2 F8 FF A2 E2');
});

test('pages: a short branch stays in the page of its address byte', () => {
  // the page figure: BR at 0x00FF with address byte 0x40 at 0x0100 goes to 0x0140
  const e = elf('        .org 0\n        BR 0xFF\n');
  e.poke(0xFF, 0x30, 0x40);
  e.step(); e.step();
  assert.equal(e.pc, 0x0140);
  // without the check, 30 FB at 0x0100 would go to 0x01FB
  const f = elf('        .org 0\n        BR 0xFF\n');
  f.poke(0xFF, 0x22, 0x30, 0xFB);  // DEC R2 at 00FF, then BR at 0100
  f.step(); f.step(); f.step();
  assert.equal(f.pc, 0x01FB);
  // a BR at 0x00FE (address byte at 0x00FF) can reach page 0
  assert.equal(err('        .org 0xFE\n        BR 0x10\n'), null);
  assert.match(err('        .org 0xFF\n        BR 0x10\n'), /crosses page/);
  // .page rounds up to the next page, and leaves a page start alone
  assert.equal(build('        NOP\n        .page\nA:      NOP\n        .page\nB:      NOP\n').syms.A, 0x100);
  assert.equal(build('        NOP\n        .page\nA:      NOP\n        .page\nB:      NOP\n').syms.B, 0x200);
  assert.equal(build('        .page\nA:      NOP\n').syms.A, 0);
  // 32 KB is 128 pages; long branches are 3 bytes and 1.5 instruction times
  assert.equal(0x8000 / 256, 128);
  const l = elf('        .org 0\nL:      LBR L\n');
  l.step();
  assert.equal(l.it, 1.5);
});

test('cross.asm on the page: crosses page at line 18, as quoted', { skip: !hasPage }, () => {
  const o = others();
  assert.equal(err(o.cross), o.crossmsg);
  assert.equal(o.crossmsg, 'line 18: short branch BR LOOP from 0100 to 00FB crosses page');
});

test('the errors section: three messages, one at a time, then 42 on the display', { skip: !hasPage }, () => {
  const o = others();
  let s = o.broken;
  assert.equal(err(s), o.msg1);
  assert.equal(o.msg1, 'line 15: unknown LOOP');
  s = s.replace('LOOP    BR LOOP', 'LOOP:   BR LOOP');
  assert.equal(err(s), o.msg2);
  assert.equal(o.msg2, "line 9: name 'r2' is not defined");
  s = s.replace('plo r2', 'plo R2');
  assert.equal(err(s), o.msg3);
  assert.equal(o.msg3, 'line 13: OUT port 0 outside 1-7');
  s = s.replace('OUT 0', 'OUT 4');
  const e = elf(s);
  e.run({ ms: 5 });
  assert.equal(e.hex, 0x42);
  assert.equal(err('        PHI R10\n'), "line 1: name 'R10' is not defined");
  assert.equal(err('        OUT 8\n'), 'line 1: OUT port 8 outside 1-7');
});

test('a name defined twice: the harness refuses; the assembler picks by position', () => {
  const s = '        BR L\nL:      BR L\n        BR L\nL:      BR L\n        BR L\n';
  assert.match(err(s), /^line 4: L is already defined on line 2$/);
  const out = assemble(s).out;             // what the emulator does
  assert.deepEqual([out.get(1), out.get(3), out.get(5), out.get(7), out.get(9)], [6, 2, 2, 6, 6]);
});

test('exercise 2.1: the bytes of ex1-pair.asm; 19 then 02, Q on', { skip: !hasPage }, () => {
  const b = bytes(src('ex1-pair.asm'));
  const want = others().ex1ans.split('\n').map(l => l.slice(0, 36).trim()).map(l => {
    const [a, ...bs] = l.split(/\s+/); return [parseInt(a, 16), bs.map(x => parseInt(x, 16))];
  });
  const flat = [];
  for (const [a, bs] of want) bs.forEach((x, i) => flat.push([a + i, x]));
  assert.deepEqual(b, flat);
  assert.equal(build(src('ex1-pair.asm')).syms.PAIR, 0x0014);
  const e = elf(src('ex1-pair.asm'));
  e.run({ ms: 5 });
  assert.deepEqual(e.hexLog.map(h => h.v), [0x19, 0x02]);
  assert.equal(e.q, 1);
});

test('exercise 2.2: three messages in order, then 3C', { skip: !hasPage }, () => {
  const o = others();
  const msgs = o.ex2ans.split('\n');
  let s = o.ex2;
  assert.equal(err(s), msgs[0]);
  s = s.replace('DATA    .db', 'DATA:   .db');
  assert.equal(err(s), msgs[1]);
  s = s.replaceAll('R10', 'RA');
  assert.equal(err(s), msgs[2]);
  s = s.replace('LDN R0', 'IDL');
  const e = elf(s);
  assert.ok(e.untilIdle());
  assert.equal(e.hex, 0x3C);
  assert.deepEqual(msgs, ['line 19: unknown DATA', "line 12: name 'R10' is not defined", 'line 18: LDN R0 is IDL']);
});

test('exercise 2.4: five bytes from 0x0100 count down; code ends at 0x0015', () => {
  const { out, syms } = build(src('ex4-five.asm'));
  assert.equal(syms.TABLE, 0x0100);
  assert.equal(Math.max(...[...out.keys()].filter(a => a < 0x100)), 0x0015);
  assert.deepEqual([out.get(0x0A), out.get(0x0B)], [0xF8, 0x00]);
  const e = elf(src('ex4-five.asm'));
  e.run({ ms: 5 });
  assert.deepEqual(e.hexLog.slice(0, 10).map(h => h.v), [5, 4, 3, 2, 1, 5, 4, 3, 2, 1]);
  assert.equal(e.outside, 0);
});

test('exercise 2.5: table.asm pointed at 0x0000 shows its own first eight bytes', () => {
  const s = src('table.asm').replace('LDI HIGH(SQUARES)', 'LDI HIGH(0)').replace('LDI LOW(SQUARES)', 'LDI LOW(0)');
  const e = elf(s);
  e.run({ ms: 1 });
  assert.equal(hexs(e.hexLog.slice(0, 8).map(h => h.v)), 'F8 7F B2 F8 FF A2 E2 F8');
});

test('exercise 2.6: poke.asm without DEC R2 writes 0x8000 and 0x8001', () => {
  const s = src('poke.asm').replace(/^        DEC R2\n/gm, '');
  assert.equal(/^\s+DEC R2/m.test(s), false);
  const e = elf(s);
  assert.ok(e.untilIdle());
  assert.equal(e.hex, 0xA5);
  assert.equal(e.r(2), 0x8002);
  assert.equal(e.peek(0x8000), 0xFF);
  assert.equal(e.peek(0x8001), 0xA5);
  assert.ok(e.outside > 0);
});

test('exercise 2.7: both fixes assemble and show 77; 0x00FA would still cross', { skip: !hasPage }, () => {
  for (const f of ['ex7-fix1.asm', 'ex7-fix2.asm']) {
    const e = elf(src(f));
    e.run({ ms: 5 });
    assert.equal(e.hex, 0x77, f);
    assert.ok(e.hexLog.length > 10);
    assert.equal(e.outside, 0);
  }
  const o = others();
  assert.equal(err(o.cross.replace('.org 0x00FB', '.org 0x00F9')), null);
  assert.match(err(o.cross.replace('.org 0x00FB', '.org 0x00FA')), /BR LOOP from 00FF to 00FA crosses page/);
  const a = build(src('ex7-fix1.asm'));
  assert.equal(a.syms.LOOP, 0x00F9);
  assert.deepEqual([a.out.get(0xFE), a.out.get(0xFF)], [0x30, 0xF9]);
  const b = build(src('ex7-fix2.asm'));
  assert.equal(b.syms.START, 0x00F9);
  assert.equal(b.syms.LOOP, 0x0100);
  assert.deepEqual([b.out.get(0x105), b.out.get(0x106)], [0x30, 0x00]);
  assert.equal(b.out.get(0xFF), 0xE2);
});
