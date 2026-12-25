// Chapter 11, A monitor: keypad in, terminal out. Every program in
// book/examples/ch11-monitor/ against what the chapter says it does.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { existsSync } from 'node:fs';
import { join } from 'node:path';
import { elf, example, examples, lib, build, checkListings, assertLib, BOOK, MC_PER_S } from './harness.mjs';

const SLUG = 'ch11-monitor';
const src = n => example(SLUG, n);

// One entry per item of `s` (space-separated hex pairs; '-' is IN with no
// keys): wait until the program is polling for IN, then the keys, then IN.
function enter(e, s) {
  for (const b of s.split(' ').filter(Boolean)) {
    assert.ok(waiting(e), `not waiting for IN before ${b}`);
    if (b !== '-') e.keys(b);
    e.pressIN();
  }
}
// Until the program polls for IN: at GB2 in GETB, or GL1 in exercise 7's
// GETL (so with nothing more to print)
function waiting(e) {
  const at = ['GB2', 'GL1'].filter(n => n in e.syms).map(n => e.sym(n));
  return e.until(x => at.includes(x.pc), { frames: 2000 });
}
const settle = e => { assert.ok(waiting(e)); };

const USER = 'F8 99 52 64 22 D5';            // LDI 0x99 / STR R2 / OUT 4 / DEC R2 / SEP R5

test('every example assembles inside 32K and has no duplicate names', () => {
  const names = examples(SLUG);
  assert.deepEqual(names, ['calltab.asm', 'entry.asm', 'ex5-fill.asm', 'ex6-regs.asm',
    'ex7-long.asm', 'ex8-rom.asm', 'kmon.asm', 'loop1.asm']);
  for (const n of names) build(src(n));
});

test('the shared routines are copied exactly', () => {
  for (const n of ['entry.asm', 'loop1.asm', 'kmon.asm', 'ex5-fill.asm', 'ex6-regs.asm', 'ex7-long.asm', 'ex8-rom.asm'])
    for (const l of ['scrt', 'putc', 'print', 'puthex', 'keyed', 'delay']) assertLib(src(n), l);
  for (const l of ['scrt', 'putc', 'print']) assertLib(src('calltab.asm'), l);
});

test('GETB, GETX and CALLR7 are the same in every program that has them', () => {
  const grab = (s, name, end) => s.slice(s.indexOf('; ' + name + ':'), s.indexOf(end, s.indexOf(name + ':')));
  const k = src('kmon.asm');
  const getb = grab(k, 'GETB', '        SEP R5\n') , getx = grab(k, 'GETX', '        SEP R5\n'), cr = grab(k, 'CALLR7', '        SEP R5\n');
  for (const n of ['entry.asm', 'loop1.asm', 'ex5-fill.asm', 'ex6-regs.asm', 'ex7-long.asm', 'ex8-rom.asm']) assert.ok(src(n).includes(getb), n);
  for (const n of ['loop1.asm', 'ex5-fill.asm', 'ex6-regs.asm', 'ex7-long.asm', 'ex8-rom.asm']) assert.ok(src(n).includes(getx), n);
  for (const n of ['calltab.asm', 'ex5-fill.asm', 'ex6-regs.asm', 'ex7-long.asm']) assert.ok(src(n).includes(cr), n);
});

test('entry.asm: entries print, IN alone ends the line, a repeat of the last byte is invisible', () => {
  const e = elf(src('entry.asm'));
  enter(e, '12 34 -');
  e.run({ frames: 10 });
  assert.equal(e.term, '12 34 \r\n');
  assert.equal(e.hex, 0x34);                 // the display shows the keypad byte
  enter(e, '77 77');                         // 7 7 again leaves 0x77 as it was
  e.run({ frames: 10 });
  assert.equal(e.term, '12 34 \r\n77 \r\n');
  // a pair of keys that brings the byte back to what it was is still seen
  enter(e, '46 64 46');
  e.run({ frames: 10 });
  assert.equal(e.term, '12 34 \r\n77 \r\n46 64 46 ');
  // 4 6 after an entry of 46: through 64 and back to 46, seen as new
  enter(e, '46');
  e.run({ frames: 10 });
  assert.equal(e.term, '12 34 \r\n77 \r\n46 64 46 46 ');
  assert.equal(e.outside, 0);
});

test('GETB polls the keypad every 47 instruction times while it waits', () => {
  const e = elf(src('kmon.asm'));
  e.untilPC('GB1');
  assert.equal(e.cyclesBetween('GB1', 'GB1') / 2, 47);
  // all but the BN4 is the call to KEYED and the BZ after it
  assert.equal(e.cyclesBetween('GB1', 'GB2') / 2, 46);
  assert.equal(Math.round(47 * 2 * 1e6 / MC_PER_S), 420);
});

test('IN pressed while the monitor prints is lost; keys pressed then are not', () => {
  const e = elf(src('kmon.asm'));
  enter(e, 'DD');                             // a dump: about four seconds of printing
  e.run({ frames: 20 });
  e.keys('AD');                               // latched by the keypad
  e.pressIN();                                // nobody is looking at EF4
  settle(e);
  assert.ok(!e.term.includes('>AD'));
  e.pressIN();                                // now: the byte is still AD
  settle(e);
  assert.ok(e.term.endsWith('>AD '));
});

test('loop1.asm: DD dumps 0x0000-0x007F, anything else is ?', () => {
  const e = elf(src('loop1.asm'));
  enter(e, 'DD');
  settle(e);
  enter(e, '12');
  settle(e);
  const bytes = Array.from({ length: 128 }, (_, i) => e.out.get(i) ?? 0);
  const h = v => v.toString(16).toUpperCase().padStart(2, '0');
  let want = 'ONE COMMAND: DD\r\n>DD\r\n';
  for (let l = 0; l < 8; l++) want += h(0) + h(l * 16) + ':' + bytes.slice(l * 16, l * 16 + 16).map(b => ' ' + h(b)).join('') + '\r\n';
  want += '>12 ?\r\n>';
  assert.equal(e.term, want);
  // IN alone at the prompt reads the byte whole: 12 again
  enter(e, '-');
  settle(e);
  assert.ok(e.term.endsWith('>12 ?\r\n>12 ?\r\n>'));
});

test('calltab.asm: the table decides the order; CALLR7 costs 44 instruction times more than a direct call', () => {
  const e = elf(src('calltab.asm'));
  const call = e.sym('CT1') + 4;              // its SEP R4 to CALLR7
  const into = e.cyclesBetween(call, 'THREE') / 2;
  const sep5 = e.sym('THREE') + 10;           // THREE's SEP R5
  assert.equal(e.peek(sep5), 0xD5);
  const back = e.cyclesBetween(sep5, call + 3) / 2;
  assert.equal(into, 18 + 11 + 18);
  assert.equal(back, 15 + 15);
  assert.equal(into + back - 33, 44);
  e.untilIdle();
  e.run({ ms: 20 });
  assert.equal(e.term, 'THREE ONE TWO ONE \r\n');
  const cr = e.sym('CR1');
  assert.deepEqual(e.peek(cr + 1, 2), [e.sym('ONE') >> 8, e.sym('ONE') & 0xFF]);
  assert.equal(e.r(2), 0x7FFF);
});

// The session the chapter walks through
function session(name = 'kmon.asm') {
  const e = elf(src(name));
  enter(e, 'AD 70 00');
  enter(e, 'EE ' + USER + ' -');
  enter(e, 'DD');
  enter(e, 'CC');
  settle(e);
  return e;
}

test('kmon.asm: the session in the text', () => {
  const e = session();
  const z = ' 00'.repeat(16);
  const want = 'KMON, A KEYPAD MONITOR\r\n' +
    '>AD 7000\r\n' +
    '>EE\r\n7000: F8\r\n7001: 99\r\n7002: 52\r\n7003: 64\r\n7004: 22\r\n7005: D5\r\n7006: \r\n' +
    '>DD\r\n7000: F8 99 52 64 22 D5' + ' 00'.repeat(10) + '\r\n' +
    [1, 2, 3, 4, 5, 6, 7].map(l => `70${l}0:${z}\r\n`).join('') +
    '>CC\r\nOK\r\n>';
  assert.equal(e.term, want);
  assert.equal(e.hex, 0x99);                  // the user's program wrote the display
  assert.deepEqual(e.peek(0x7000, 6), [0xF8, 0x99, 0x52, 0x64, 0x22, 0xD5]);
  assert.deepEqual(e.peek('ADDR', 2), [0x70, 0x00]);   // EE left the address alone
  assert.equal(e.screenText(0, 0, 22), 'KMON, A KEYPAD MONITOR');
  assert.equal(e.outside, 0);
  // back at the prompt the stack is where it was before CC: the loop's
  // call to GETX and GETX's call to GETB, two links, and nothing else
  assert.equal(e.pc >= e.sym('GB1') && e.pc <= e.sym('GB4'), true);
  assert.equal(e.r(2), 0x7FFF - 4);
});

test('kmon.asm: the stack and R6 when the user code starts (the figure)', () => {
  const e = elf(src('kmon.asm'));
  enter(e, 'AD 70 00');
  enter(e, 'EE ' + USER + ' -');
  enter(e, 'CC');
  assert.ok(e.untilPC(0x7000));
  assert.equal(e.r(2), 0x7FF7);
  assert.equal(e.r(3), 0x7000);
  assert.equal(e.r(6), 0x0165);
  assert.equal(e.sym('CR1') + 3, 0x0165);
  // 7FF8 up: CMDCC's return, CR1+3, ML4's return, R6 as it was at startup
  assert.deepEqual(e.peek(0x7FF8, 6), [0x41, 0x01, 0x65, 0x01, 0x83, 0x00]);
  assert.equal(e.sym('ML4') + 7, 0x0083);
});

test('kmon.asm: layout, size, entry points the text quotes', () => {
  const e = elf(src('kmon.asm'));
  const r = build(src('kmon.asm'));
  const top = Math.max(...r.out.keys());
  assert.equal(top, 0x0231);
  assert.equal(r.out.size, 524);
  assert.equal(top + 1 - r.out.size, 38);     // the gap .page leaves before CMDEE
  assert.equal(e.sym('CMDEE'), 0x0100);
  assert.equal(e.sym('PRINT'), 0x01CD);
  assert.equal(e.sym('PUTHEX'), 0x01DF);
  assert.equal(e.sym('PUTC'), 0x0198);
  assert.equal(e.sym('ADDR'), 0x0230);
  // the line counts the text gives: 411 in all, 177 of them shared
  const s = src('kmon.asm');
  assert.equal(s.split('\n').length - 1, 411);
  const shared = ['scrt', 'putc', 'print', 'puthex', 'keyed', 'delay'].map(n => lib(n).replace(/\n$/, '').split('\n').length);
  assert.equal(shared.reduce((a, b) => a + b), 177);
  // PUTC and PRINT together, up to PUTS: the 62 bytes a borrowing program uses
  assert.equal(e.sym('PUTS') - e.sym('PUTC'), 62);
  assert.equal(e.sym('PRINT') - e.sym('PUTC'), 53);
});

test('kmon.asm: DD takes 3.94 s, 96 % of it in PUTC', () => {
  const e = elf(src('kmon.asm'));
  enter(e, 'AD 70 00');
  settle(e);
  e.keys('DD');
  e.holdIN(true); e.run({ frames: 3 }); e.holdIN(false);
  assert.ok(e.untilPC('CMDDD'));
  const n0 = e.termBytes.length;
  const it = e.cyclesBetween('CMDDD', 'ML1', { frames: 2000 }) / 2;
  assert.equal(it, 441109);
  assert.equal((it * 2 / MC_PER_S).toFixed(2), '3.94');
  const chars = e.termBytes.length - n0;
  assert.equal(chars, 2 + 8 * 55);
  assert.equal(chars * 958, 423436);
  assert.equal(Math.round(100 * 423436 / it), 96);
});

test('kmon.asm: IN alone at the prompt runs the command the keypad still shows', () => {
  const e = session();
  enter(e, '-');                              // the keypad byte is CC
  settle(e);
  assert.ok(e.term.endsWith('>CC\r\nOK\r\n>CC\r\nOK\r\n>'));
  enter(e, 'AD 70 00 -');                     // after AD 70 00 the byte is 00
  settle(e);
  assert.ok(e.term.endsWith('>AD 7000\r\n>00 ?\r\n>'));
});

test('kmon.asm: AD reads its bytes whole, so 7070 can be entered', () => {
  const e = elf(src('kmon.asm'));
  enter(e, 'AD 70 70');                       // the second 7 0 changes nothing
  settle(e);
  assert.deepEqual(e.peek('ADDR', 2), [0x70, 0x70]);
  assert.ok(e.term.endsWith('>AD 7070\r\n>'));
});

test('kmon.asm: EE cannot store a byte twice running; the second ends EE', () => {
  const e = elf(src('kmon.asm'));
  enter(e, 'AD 70 00 EE 77 77');
  settle(e);
  assert.ok(e.term.endsWith('7000: 77\r\n7001: \r\n>'));
  assert.deepEqual(e.peek(0x7000, 2), [0x77, 0x00]);
  // the way round it: store 77 00, then go back for the second byte
  enter(e, 'AD 70 01 EE 77 -');
  settle(e);
  assert.deepEqual(e.peek(0x7000, 2), [0x77, 0x77]);
});

test('kmon.asm: unknown commands print ?, CC on empty memory stops at IDL', () => {
  const e = elf(src('kmon.asm'));
  enter(e, '12');
  settle(e);
  assert.ok(e.term.endsWith('>12 ?\r\n>'));
  enter(e, 'AD 70 00 CC');
  assert.ok(e.untilIdle());
  assert.equal(e.pc, 0x7001);
  assert.ok(!e.term.includes('OK'));
});

test('kmon.asm: at start DD dumps the monitor itself', () => {
  const e = elf(src('kmon.asm'));
  enter(e, 'DD');
  settle(e);
  assert.ok(e.term.includes('>DD\r\n0000: 71 00 F8 7F B2 F8 FF A2'));
});

test('kmon.asm: user code borrows PRINT at 0x01CD', () => {
  const e = elf(src('kmon.asm'));
  enter(e, 'AD 70 00 EE D4 01 CD 48 49 0D 0A 00 D5 - CC');
  settle(e);
  assert.ok(e.term.endsWith('>CC\r\nHI\r\nOK\r\n>'));
});

test('kmon.asm: code that leaves R2 off by one loses the monitor at CALLR7\'s return', () => {
  for (const [prog, to] of [['F8 99 73 D5', 0x4199], ['F8 99 52 64 D5', 0x6501], ['60 D5', 0x6501]]) {
    const e = elf(src('kmon.asm'));
    enter(e, 'AD 70 00 EE ' + prog + ' - CC');
    // the user's own SEP R5 comes back to CALLR7 ...
    assert.ok(e.untilPC(e.sym('CR1') + 3));
    // ... whose SEP R5 goes where the misplaced bytes say
    assert.ok(e.until(x => x.cpu.p === 3 && x.pc === to, { frames: 5 }), prog);
    assert.ok(e.untilIdle());
    e.run({ frames: 30 });
    assert.ok(!e.term.includes('OK'), prog);
  }
});

test('exercise 1: AD 70 10, DD, IN alone, 1 and IN', () => {
  const e = elf(src('kmon.asm'));
  enter(e, 'AD 70 10 DD - 1');
  settle(e);
  const z = ' 00'.repeat(16);
  const dump = [1, 2, 3, 4, 5, 6, 7, 8].map(l => `70${l}0:${z}\r\n`).join('');
  assert.equal(e.term, 'KMON, A KEYPAD MONITOR\r\n>AD 7010\r\n>DD\r\n' + dump + '>DD\r\n' + dump + '>D1 ?\r\n>');
});

test('exercise 2: EE EE at 0x7000 by starting a byte early', () => {
  const e = elf(src('kmon.asm'));
  enter(e, 'AD 70 00 EE 12 EE -');
  enter(e, 'AD 6F FF EE 12 EE -');
  settle(e);
  assert.deepEqual(e.peek(0x6FFF, 3), [0x12, 0xEE, 0xEE]);
});

test('exercise 4: the spaces DD prints cost at least 1.10 s', () => {
  assert.equal(8 * 16, 128);
  assert.equal(128 * 958, 122624);
  assert.equal((122624 * 2 / MC_PER_S).toFixed(2), '1.10');
});

test('ex5-fill.asm: BF nn vv fills from the address', () => {
  const e = elf(src('ex5-fill.asm'));
  enter(e, 'AD 70 00 BF 10 55');
  settle(e);
  assert.ok(e.term.endsWith('>BF 10 55\r\n>'));
  assert.deepEqual(e.peek(0x7000, 17), [...Array(16).fill(0x55), 0]);
  enter(e, 'AD 71 00 BF 00 AA');               // 00 is 256
  settle(e);
  assert.deepEqual(e.peek(0x70FF, 258), [0, ...Array(256).fill(0xAA), 0]);
  // the old commands still work
  enter(e, 'AD 70 00 DD');
  settle(e);
  assert.ok(e.term.includes('7000: 55 55 55'));
});

test('ex5-fill.asm needs its second .page: without it a short branch crosses a page', () => {
  const s = src('ex5-fill.asm');
  const without = s.replace('        .page                   ; the branches below stay in their pages\n', '');
  assert.notEqual(without, s);
  assert.throws(() => build(without), /crosses page/);
});

test('ex6-regs.asm: FF prints what the called code left', () => {
  const e = elf(src('ex6-regs.asm'));
  // LDI 0x12 / PHI R8 / LDI 0x34 / PLO R8 / LDI 0x99 / SMI 0 / SEP R5
  enter(e, 'AD 70 00 EE F8 12 B8 F8 34 A8 F8 99 FF 00 D5 - CC FF');
  settle(e);
  const m = e.term.match(/>FF\r\nD=(..) DF=(.)\r\n(.*)\r\n>$/);
  assert.ok(m, e.term.slice(-120));
  assert.equal(m[1], '99');
  assert.equal(m[2], '1');
  assert.match(m[3], /^R7=7000 R8=1234 R9=[0-9A-F]{4} RA=7000 RB=[0-9A-F]{4} RC=0000 RD=0000 $/);
});

test('ex7-long.asm: a short IN stores the byte again, a long one ends EE', () => {
  const e = elf(src('ex7-long.asm'));
  enter(e, 'AD 70 00 EE 77 - 66');
  settle(e);
  e.holdIN(true); e.run({ frames: 40 }); e.holdIN(false);    // 0.67 s: an entry
  settle(e);
  e.holdIN(true); e.run({ frames: 70 }); e.holdIN(false);    // 1.17 s: the end
  settle(e);
  assert.deepEqual(e.peek(0x7000, 5), [0x77, 0x77, 0x66, 0x66, 0x00]);
  assert.ok(e.term.endsWith('7000: 77\r\n7001: 77\r\n7002: 66\r\n7003: 66\r\n7004: \r\n>'));
});

test('kmon.asm: the deepest the monitor\'s own stack goes is 13 bytes, in AD', () => {
  const e = elf(src('kmon.asm'));
  assert.ok(e.untilPC('MAIN'));
  let low = e.r(2);
  const step = () => { e.step(); if (e.pc < 0x7000 && e.r(2) < low) low = e.r(2); };
  const gb2 = e.sym('GB2');
  for (const b of ('AD 70 00 EE ' + USER + ' - DD CC 12').split(' ')) {
    while (e.pc !== gb2) step();
    if (b !== '-') e.keys(b);
    e.holdIN(true);
    for (let i = 0; i < 20000; i++) step();
    e.holdIN(false);
    for (let i = 0; i < 20000; i++) step();
  }
  while (e.pc !== gb2) step();
  e.flush();
  assert.ok(e.term.endsWith('>12 ?\r\n>'), JSON.stringify(e.term.slice(-200)));
  assert.equal(0x7FFF - low, 13);
});

test('ex8-rom.asm: the same session, and nothing written into the program but its two variables', () => {
  const k = session();
  const e = elf(src('ex8-rom.asm'));
  const before = e.peek(0, 0x0300);
  enter(e, 'AD 70 00');
  enter(e, 'EE ' + USER + ' -');
  enter(e, 'DD');
  enter(e, 'CC');
  settle(e);
  assert.equal(e.term, k.term);
  assert.equal(e.hex, 0x99);
  const after = e.peek(0, 0x0300);
  const changed = after.map((b, i) => (b !== before[i] ? i : -1)).filter(i => i >= 0);
  assert.deepEqual(changed, [e.sym('KEYB'), e.sym('ADDR')]);   // ADDR: 00 00 -> 70 00
  // kmon, by contrast, writes CR1's two bytes as well
  assert.deepEqual(k.peek(k.sym('CR1') + 1, 2), [0x70, 0x00]);
});

test('ex8-rom.asm: its CALLR7 costs the same as kmon\'s', () => {
  const t = name => {
    const e = elf(src(name));
    enter(e, 'AD 70 00 EE D5 -');
    settle(e);
    e.keys('CC');
    e.holdIN(true); e.run({ frames: 3 }); e.holdIN(false);
    assert.ok(e.untilPC('CMDCC'));
    const c = e.sym('CMDCC') + 13;           // its SEP R4 to CALLR7
    assert.equal(e.peek(c), 0xD4);
    return e.cyclesBetween(c, c + 3) / 2;
  };
  assert.equal(t('ex8-rom.asm'), t('kmon.asm'));
  assert.equal(t('kmon.asm'), 18 + 11 + 18 + 15 + 15);   // code that is only SEP R5
});

test('the page: every listing is its example file', { skip: !existsSync(join(BOOK, 'out', SLUG + '.html')) }, () => {
  assert.ok(checkListings(SLUG) >= 6);
});
