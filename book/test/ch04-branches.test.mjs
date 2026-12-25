// Chapter 4, Branches, loops and time: every program on the page, and every
// number the prose quotes, checked on the model.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { elf, example, examples, build, checkListings, listings, BOOK, CLOCK } from './harness.mjs';

const S = 'ch04-branches';
const IT_PER_S = CLOCK / 16;                  // 111,860.78 instruction times a second
const ms = it => it * 16 / CLOCK * 1e3;
// intervals, in instruction times, between successive entries of a log
const gaps = log => log.slice(1).map((x, i) => (x.mc - log[i].mc) / 2);
const page = join(BOOK, 'out', S + '.html');

test('every example assembles inside 32K and starts with the chapter 2-7 prologue', () => {
  const files = examples(S);
  assert.ok(files.length >= 8);
  for (const f of files) {
    const src = example(S, f);
    build(src);
    assert.match(src, new RegExp(`^; ${f.replace('.', '\\.')} \\(chapter 4`), f);
    assert.ok(src.includes('        .org 0\n        LDI HIGH(STACK)\n        PHI R2\n        LDI LOW(STACK)\n        PLO R2\n        SEX R2\n'), f);
    assert.ok(!src.includes('\t'), f);
  }
});

test('the units of section 2.4', () => {
  assert.equal(Math.round(IT_PER_S * 10) / 10, 111860.8);
  assert.equal(ms(1).toFixed(5), '0.00894');               // 8.94 us
  assert.equal(ms(1.5).toFixed(4), '0.0134');              // 13.4 us
});

test('blink.asm: each half is 56,006 instruction times, 500.68 ms; 0.14 % slow; nothing printed', () => {
  const e = elf(example(S, 'blink.asm'));
  e.run({ s: 6 });
  const g = gaps(e.qLog);
  assert.ok(g.length >= 10);
  for (const x of g) assert.equal(x, 56006);
  // the path cost: BQ + SEQ/REQ + BR either way, then LDI/PLO, 50 units, BR
  assert.equal(3 + 2 + 50 * 1120 + 1, 56006);
});

test('blink.asm numbers quoted in the text', () => {
  assert.equal(ms(56006).toFixed(2), '500.68');
  assert.equal((2 * 56006 / IT_PER_S).toFixed(4), '1.0014');
  assert.equal(((56006 / (IT_PER_S / 2) - 1) * 100).toFixed(2), '0.14');
  // one 10 ms unit of the delay
  assert.equal(2 + 256 * 3 + 2 + 115 * 3 + 3, 1120);
  assert.equal(ms(1120).toFixed(2), '10.01');
  const e = elf(example(S, 'blink.asm'));
  e.run({ s: 3 });
  assert.equal(e.term, '');
  assert.equal(e.outside, 0);
});

test('the unit loop: DEC, GLO, BNZ is 3 instruction times a turn; LDI 0 gives 256 turns', () => {
  const e = elf(example(S, 'blink.asm'));
  assert.equal(e.cyclesBetween('DL2', 'DL3') / 2, 256 * 3 + 2);   // 256 turns, then LDI/PLO
});

test('seconds.asm: one pass is 111,861 instruction times; display counts; Q is bit 0', () => {
  const e = elf(example(S, 'seconds.asm'));
  e.run({ s: 6.5 });
  const g = gaps(e.hexLog);
  assert.ok(g.length >= 6);
  for (const x of g) assert.equal(x, 111861);
  assert.deepEqual(e.hexLog.map(h => h.v).slice(0, 7), [0, 1, 2, 3, 4, 5, 6]);
  assert.equal(e.hex, 6);
  assert.equal(e.q, 0);
  e.run({ s: 1 });
  assert.equal(e.hex, 7);
  assert.equal(e.q, 1);
  // Q follows bit 0 of the display, done 5 instruction times from the start of the OUT
  for (const ql of e.qLog) assert.ok(e.hexLog.some(h => (ql.mc - h.mc) / 2 === 5 && (h.v & 1) === ql.q));
  assert.equal(e.term, '');
  // the arithmetic of the text
  assert.equal(4 + 4 + 1 + 2 + 100 * 1117 + 2 + 49 * 3 + 1, 111861);
  assert.equal(2 + 256 * 3 + 2 + 114 * 3 + 3, 1117);
  const err = (111861 - IT_PER_S) / IT_PER_S;
  assert.equal((err * 1e6).toFixed(1), '2.0');
  assert.equal((err * 86400).toFixed(2), '0.17');
  // the first attempt, 100 units of 1,120 and the 12 of the loop: 112,012
  assert.equal(12 + 100 * 1120, 112012);
  const err0 = (112012 - IT_PER_S) / IT_PER_S;
  assert.equal((err0 * 100).toFixed(2), '0.14');
  assert.equal(Math.round(err0 * 86400), 117);
});

test('presses.asm: counts presses, on the release; settle loops 770 instruction times', () => {
  const e = elf(example(S, 'presses.asm'));
  e.run({ frames: 5 });
  assert.equal(e.hex, 0);
  e.holdIN(true); e.run({ frames: 20 });
  assert.equal(e.hex, 0);                       // still held: not counted yet
  e.holdIN(false); e.run({ frames: 3 });
  assert.equal(e.hex, 1);
  for (let i = 0; i < 17; i++) e.pressIN();
  assert.equal(e.hex, 0x12);
  assert.equal(2 + 256 * 3, 770);
  assert.equal(ms(770).toFixed(1), '6.9');
  const f = elf(example(S, 'presses.asm'));
  f.untilPC('PR1');
  f.holdIN(true);
  assert.equal(f.cyclesBetween('PR1', 'PR3') / 2, 1 + 770);
  assert.equal(f.term, '');
});

test('reaction.asm: 2 s to Q, 1118.5 instruction times a hundredth, read rounded up', () => {
  const e = elf(example(S, 'reaction.asm'));
  e.run({ frames: 2 });
  assert.equal(e.hex, 0);
  assert.ok(e.until(x => x.q === 1, { frames: 200 }));
  // from leaving RT1 (reached at 9, left at 10) to the end of SEQ
  assert.equal(e.qLog[0].mc / 2, 10 + 223702 + 1);
  assert.equal(2 + 200 * 1118.5, 223702);
  assert.equal((223702 / IT_PER_S).toFixed(4), '1.9998');
  assert.equal(1 + 2 + 768 + 2 + 342 + 2 + 1.5, 1118.5);
  assert.equal(ms(1118.5).toFixed(4), '9.9990');
  assert.equal(((1118.5 / (IT_PER_S / 100) - 1) * 100).toFixed(3), '-0.010');
  // a press 253 ms after Q lit reads 26 hundredths: 0x1A
  e.run({ ms: 253 }); e.holdIN(true); e.run({ frames: 3 });
  assert.equal(e.q, 0);
  assert.equal(e.hex, 0x1A);
  e.holdIN(false); e.run({ frames: 10 });
  assert.equal(e.hex, 0x1A);                     // stays until the next press
  // the count is the number of hundredths begun: a press at t reads
  // ceil((t - 2 instruction times) / 1118.5)
  for (const t of [150, 199.9, 200.1, 312, 1000]) {
    const r = elf(example(S, 'reaction.asm'));
    r.until(x => x.q === 1, { frames: 200 });
    const t0 = r.it;
    r.run({ ms: t }); r.holdIN(true);
    const tp = r.it - t0;
    r.run({ frames: 3 });
    assert.equal(r.hex, Math.ceil((tp - 2) / 1118.5), `press at ${t} ms`);
  }
  // another round: press and let go, Q again 2 s later
  e.pressIN();
  assert.equal(e.hex, 0);
  assert.ok(e.until(x => x.q === 1, { frames: 200 }));
  // too slow: FF, and Q goes off on its own after 256 hundredths
  e.run({ s: 2.6 });
  assert.equal(e.hex, 0xFF);
  assert.equal(e.q, 0);
  assert.equal((256 * 1118.5 / IT_PER_S).toFixed(2), '2.56');
  // too soon: EE
  e.pressIN();
  e.run({ s: 1 }); e.holdIN(true); e.run({ frames: 3 }); e.holdIN(false); e.run({ frames: 3 });
  assert.equal(e.hex, 0xEE);
  assert.equal(e.q, 0);
  assert.equal(e.term, '');
  assert.equal(e.outside, 0);
});

test('skips.asm: IN turns Q over; the skips cost 2.5 / 3.5 instruction times', () => {
  const e = elf(example(S, 'skips.asm'));
  e.run({ frames: 5 });
  assert.equal(e.hex, 0x00); assert.equal(e.q, 0);
  for (let i = 1; i <= 6; i++) {
    e.pressIN(3, 30);
    assert.equal(e.q, i & 1);
    assert.equal(e.hex, i & 1);
  }
  assert.equal(e.term, '');
  // the display choice: from SKIPS to STR R2 (5 bytes on)
  const at = e.sym('SKIPS'), str = at + 5;
  const cost = q => {
    const f = elf(example(S, 'skips.asm'));
    f.untilPC('SKIPS');
    f.cpu.q = q;
    return f.cyclesBetween(at, str) / 2;
  };
  assert.equal(cost(0), 2.5);
  assert.equal(cost(1), 3.5);
  // the toggle: from LSQ to the settle loop's LDI (4 bytes on)
  const lsq = e.sym('SK1') + 2, after = lsq + 4;
  assert.deepEqual(e.peek(lsq, 4), [0xCD, 0x7B, 0x38, 0x7A]);
  const tog = q => {
    const f = elf(example(S, 'skips.asm'));
    f.holdIN(true);
    f.untilPC(lsq);
    f.cpu.q = q;
    const c = f.cyclesBetween(lsq, after) / 2;
    return [c, f.q];
  };
  assert.deepEqual(tog(0), [3.5, 1]);
  assert.deepEqual(tog(1), [2.5, 0]);
  // the short-branch versions the text compares, and their sizes
  const br = build(`
        .org 0
        BQ SH1
        LDI 0x00
        BR SH2
SH1:    LDI 0x01
SH2:    IDL
`);
  assert.equal(br.syms.SH2, 8);
  for (const [q, want, d] of [[0, 3, 0], [1, 2, 1]]) {
    const f = elf(`
        .org 0
        BQ SH1
        LDI 0x00
        BR SH2
SH1:    LDI 0x01
SH2:    IDL
`);
    f.cpu.q = q;
    assert.equal(f.cyclesBetween(0, 'SH2') / 2, want);
    f.step();
    assert.equal(f.d, d);
  }
  const tg = `
        .org 0
TG0:    BQ TG1
        SEQ
        BR TG2
TG1:    REQ
TG2:    IDL
`;
  assert.equal(build(tg).syms.TG2, 6);
  for (const [q, want] of [[0, 3], [1, 2]]) {
    const f = elf(tg);
    f.cpu.q = q;
    assert.equal(f.cyclesBetween(0, 'TG2') / 2, want);
    assert.equal(f.q, 1 - q);
  }
});

test('the 1802: branch and skip timings and the page of a short branch', () => {
  // every short branch and SKP is 2 machine cycles; every 0xC_ opcode 3
  for (let op = 0x30; op <= 0x3F; op++) {
    const f = elf('        .org 0\n        .db ' + op + ', 0x10\n');
    assert.equal(f.step(), 2);
  }
  for (let op = 0xC0; op <= 0xCF; op++) {
    const f = elf('        .org 0\n        .db ' + op + ', 0x00, 0x10\n');
    assert.equal(f.step(), 3);
  }
  // SKP goes past one byte; LSKP past two; NOP past none
  const at = op => { const f = elf('        .org 0\n        .db ' + op + ', 0x00, 0x10\n'); f.step(); return f.pc; };
  assert.equal(at(0x38), 2);
  assert.equal(at(0xC8), 3);
  assert.equal(at(0xC4), 1);
  assert.equal(at(0xC0), 0x0010);                // LBR to 0x0010
  // long skips test Q, D, DF and IE; their sense is the opposite of the
  // long branch four opcodes before them
  const sk = (op, set) => { const f = elf('        .org 0\n        .db ' + op + ', 0x00, 0x10\n'); set(f.cpu); f.step(); return f.pc === 3; };
  assert.equal(sk(0xC5, c => { c.q = 0; }), true);   // LSNQ
  assert.equal(sk(0xCD, c => { c.q = 1; }), true);   // LSQ
  assert.equal(sk(0xC6, c => { c.d = 1; }), true);   // LSNZ
  assert.equal(sk(0xCE, c => { c.d = 0; }), true);   // LSZ
  assert.equal(sk(0xC7, c => { c.df = 0; }), true);  // LSNF
  assert.equal(sk(0xCF, c => { c.df = 1; }), true);  // LSDF
  assert.equal(sk(0xCC, c => { c.ie = 1; }), true);  // LSIE
  assert.equal(sk(0xCC, c => { c.ie = 0; }), false);
  // a short branch with its opcode at 0x01FF takes its page from the
  // address byte at 0x0200: 30 10 there goes to 0x0210 (exercise 4)
  const f = elf('        .org 0\n        LBR 0x01FF\n');
  f.poke(0x01FF, 0x30); f.poke(0x0200, 0x10); f.poke(0x0210, 0x7B, 0x00);
  f.step(); assert.equal(f.pc, 0x01FF);
  f.step(); assert.equal(f.pc, 0x0210);
  f.untilIdle({ frames: 1 });
  assert.equal(f.q, 1);
  // SHR puts bit 0 in DF; SHL bit 7
  const s = elf('        .org 0\n        LDI 0x81\n        SHR\n        IDL\n');
  s.untilIdle(); assert.equal(s.df, 1); assert.equal(s.d, 0x40);
  const l = elf('        .org 0\n        LDI 0x41\n        SHL\n        IDL\n');
  l.untilIdle(); assert.equal(l.df, 0); assert.equal(l.d, 0x82);
});

test('the page rule: the loop at 0x00FD is refused, at 0x00FC it is not; .page and LBNZ fix it', () => {
  const bad = '        .org 0xFD\nLOOP:   DEC R7\n        GLO R7\n        BNZ LOOP\n';
  assert.throws(() => build(bad), /line 4: short branch BNZ LOOP from 00FF to 00FD crosses page/);
  build(bad.replace('0xFD', '0xFC'));
  const pg = build(bad.replace('LOOP:', '        .page\nLOOP:'));
  assert.equal(pg.syms.LOOP, 0x0100);
  build(bad.replace('BNZ', 'LBNZ'));
  // the long form costs 3.5 a turn instead of 3: one sixth more
  const f = elf('        .org 0\n        LDI 0\n        PLO R7\nLOOP:   DEC R7\n        GLO R7\n        LBNZ LOOP\nEND:    IDL\n');
  assert.equal(f.cyclesBetween('LOOP', 'END') / 2, 256 * 3.5);
  if (existsSync(page)) {
    // the page section quotes the cost: 3.5 a turn against 3
    assert.ok(readFileSync(page, 'utf8').includes('3.5 instruction times a turn against 3, a sixth slower'));
  }
});

test('exercise 1: Q lights 6,063 instruction times after reset', () => {
  const e = elf(example(S, 'ex1-loop.asm'));
  e.untilIdle({ frames: 10 });
  assert.equal(e.qLog[0].mc / 2, 6063);
  assert.equal(5 + 2 + 10 * (2 + 200 * 3 + 2 + 1.5) + 1, 6063);
  assert.equal(ms(6063).toFixed(1), '54.2');
});

test('exercise 5: faster blink while IN is held', () => {
  const e = elf(example(S, 'ex5-fastblink.asm'));
  e.run({ s: 3 });
  for (const x of gaps(e.qLog)) assert.equal(x, 56007);
  e.holdIN(true);
  e.run({ s: 0.6 });                     // the half under way finishes
  const n = e.qLog.length;
  e.run({ s: 2 });
  const g = gaps(e.qLog.slice(n - 1));
  assert.ok(g.length >= 15);
  for (const x of g) assert.equal(x, 11208);
  assert.equal(ms(11208).toFixed(1), '100.2');
  e.holdIN(false);
  e.run({ s: 2 });
  assert.equal(gaps(e.qLog).at(-1), 56007);
  assert.equal(e.term, '');
});

test('exercise 7: sixtieths of 1,864, 1,864, 1,865; 7 parts in a million', () => {
  const e = elf(example(S, 'ex7-sixtieth.asm'));
  e.run({ s: 2 });
  const g = gaps(e.hexLog);
  assert.ok(g.length > 100);
  g.forEach((x, i) => assert.equal(x, i % 3 === 2 ? 1865 : 1864));
  assert.equal(e.hexLog[60].v, 60);
  const per = IT_PER_S / 60;
  assert.equal(per.toFixed(2), '1864.35');
  assert.equal(((per - 1864) / per * 1e6).toFixed(0), '186');
  assert.equal(((3 * per - 5593) / (3 * per) * 1e6).toFixed(1), '7.0');
  assert.equal(((3 * per - 5593) / (3 * per) * 86400).toFixed(1), '0.6');
  assert.equal(5 + 3 + 1 + 770 + 770 + 2 + 104 * 3 + 1, 1864);
  // 21 long sixtieths in 60 would give 111,861 a second
  assert.equal(60 * 1864 + 21, 111861);
});

test('the listings on the page are the example files', { skip: !existsSync(page) }, () => {
  assert.ok(checkListings(S) >= 8);
});

test('other numbers the prose quotes', () => {
  assert.equal(Math.round(IT_PER_S / 2), 55930);                       // half a second
  assert.equal((IT_PER_S / 100).toFixed(1), '1118.6');                 // a hundredth
  // 1,120 is the nearest unit of the 775 + 3k shape to a hundredth
  const best = [...Array(257).keys()].map(k => 775 + 3 * k).sort((a, b) => Math.abs(a - IT_PER_S / 100) - Math.abs(b - IT_PER_S / 100))[0];
  assert.equal(best, 1120);
  // two levels: at most 256 units of 2 + 768 + 2 + 768 + 3; a third level x 256
  const two = 2 + 256 * (2 + 768 + 2 + 768 + 3);
  assert.equal((two / IT_PER_S).toFixed(1), '3.5');
  assert.equal(Math.round(256 * two / IT_PER_S / 60), 15);
  // reaction's unit with a short BNZ would be 1,118: 0.05 % short
  assert.equal(((1 - 1118 / (IT_PER_S / 100)) * 100).toFixed(2), '0.05');
  // a fixed sixtieth of 1,864: 186 ppm fast, 16 s a day
  assert.equal(Math.round((IT_PER_S / 60 - 1864) / (IT_PER_S / 60) * 86400), 16);
  // exercise 6: thousandths
  assert.equal((IT_PER_S / 1000).toFixed(1), '111.9');
  assert.equal(1 + 2 + 3 * 34 + 2 + 1.5 + 3, 111.5);
  // a reading of 14 (20 hundredths) is a press in (19, 20] units of 1,118.5
  assert.equal((19 * 1118.5 / IT_PER_S).toFixed(2), '0.19');
  assert.equal((20 * 1118.5 / IT_PER_S).toFixed(2), '0.20');
});

test('exercise 2 (d): LDI 0x11, LSNF, LDI 0x22 is 5 bytes and picks by DF', () => {
  const src = '        .org 0\n        LDI 0x11\n        LSNF\n        LDI 0x22\nEND:    IDL\n';
  assert.equal(build(src).syms.END, 5);
  for (const [df, want] of [[0, 0x11], [1, 0x22]]) {
    const e = elf(src);
    e.cpu.df = df;
    e.untilIdle({ frames: 1 });
    assert.equal(e.d, want);
  }
});
