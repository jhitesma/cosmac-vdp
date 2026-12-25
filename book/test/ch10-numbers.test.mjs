// Chapter 10, Printing numbers: every program, and every number the page
// quotes, on the model.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { existsSync } from 'node:fs';
import { join } from 'node:path';
import { elf, example, examples, lib, build, checkListings, assertLib, BOOK, MC_PER_S } from './harness.mjs';

const SLUG = 'ch10-numbers';
const ex = name => example(SLUG, name);
const IT_PER_S = MC_PER_S / 2;
const pop = x => { let c = 0; for (; x; x >>= 1) c += x & 1; return c; };

// Run a program to its IDL; it must finish, stay in 32K and leave R2 balanced
function finish(name, frames = 5000) {
  const e = elf(ex(name));
  assert.ok(e.untilIdle({ frames }), `${name} did not reach IDL`);
  e.run({ ms: 2 });
  assert.equal(e.outside, 0);
  assert.equal(e.r(2), 0x7FFF);
  return e;
}

// The whole cost of an SCRT call of `name`, in instruction times: from the
// SEP R4 that calls it to the caller's next instruction
function callCost(e, name) {
  const target = e.sym(name);
  assert.ok(e.until(x => x.cpu.p === 3 && x.peek(x.pc) === 0xD4 &&
    (x.peek(x.pc + 1) << 8 | x.peek(x.pc + 2)) === target, { frames: 2000 }), `no call of ${name}`);
  const at = e.pc, t0 = e.mc;
  e.step();
  assert.ok(e.until(x => x.cpu.p === 3 && x.pc === at + 3, { frames: 2000 }));
  return (e.mc - t0) / 2;
}

// The text between the first line of `from` and the line `to` of a file
function block(src, from, to) {
  const a = src.indexOf(from), b = src.indexOf(to, a);
  assert.ok(a >= 0 && b > a, `no block ${from}`);
  return src.slice(a, b + to.length);
}
const DIVBLOCK = src => block(src, '; PUTDEC:', 'DV3:    DEC RE\n        GLO RE\n        BNZ DV1\n        GLO RF\n        SEP R5\n');
const prog = (main, ...parts) => lib('scrt') + '\nMAIN:\n' + main + '\n' + parts.join('\n');

// The cost models the page explains, in instruction times, calls included
const putdecCost = v => {
  let c = 38, q = v;
  do { q = Math.floor(q / 10); c += 1245 + 3 * pop(q) + (q < 256 ? 2 : 0); } while (q);
  return c;
};
const puttenCost = v => {
  let c = 39, sent = false;
  for (const p of [10000, 1000, 100, 10, 1]) {
    const d = Math.floor(v / p) % 10;
    c += 6 + 15 * d + 10 + 3;
    if (d) { c += 3 + 960; sent = true; }
    else if (sent) c += 5 + 960;
    else { c += 8; if (p === 1) c += 960; }
  }
  return c;
};

test('every program builds in 32K and copies the shared routines exactly', () => {
  const files = examples(SLUG);
  assert.deepEqual(files, ['decimal.asm', 'ex5-multab.asm', 'ex6-signed.asm', 'ex7-fact32.asm', 'fib.asm',
    'hexdump.asm', 'odometer.asm', 'primes.asm', 'tens.asm']);
  for (const f of files) {
    const src = ex(f);
    build(src);
    assert.ok(src.startsWith(`; ${f} (chapter 10`), `${f}: header`);
    assertLib(src, 'scrt');
    assertLib(src, 'putc');
    assertLib(src, 'print');
    assert.ok(!src.includes('\t'));
  }
  assertLib(ex('hexdump.asm'), 'puthex');
  assertLib(ex('odometer.asm'), 'incd');
  // PUTDEC and DIV16 are the same in every program that uses them
  const want = DIVBLOCK(ex('decimal.asm'));
  for (const f of ['fib.asm', 'primes.asm', 'ex5-multab.asm', 'ex6-signed.asm', 'ex7-fact32.asm'])
    assert.equal(DIVBLOCK(ex(f)), want, f);
  // the two routines are 59 bytes; PUTTEN is 59 more and its table 10
  const d = build(ex('decimal.asm')).syms, t = build(ex('tens.asm')).syms;
  assert.equal(d.PUTC - d.PUTDEC, 59);
  assert.equal(d.PUTC - d.DIV16, 32);
  assert.equal(t.PUTC - t.PUTTEN, 59);
});

test('primes.asm needs its .page: without it PUTC crosses a page', () => {
  const src = ex('primes.asm');
  const line = "        .page                   ; PUTC's short branches stay in one page\n";
  assert.ok(src.includes(line));
  assert.throws(() => build(src.replace(line, '')), /line 217: short branch BNZ PC1 from 00FF to 00EA crosses page/);
  const syms = build(src).syms;
  assert.equal(syms.PUTC, 0x0100);
  assert.equal(0x0100 - (syms.DV3 + 6), 32);       // the bytes .page skips
});

test('hexdump.asm: 8 lines of the first 128 bytes, in 5.13 s', () => {
  const e = elf(ex('hexdump.asm'));
  const t0 = e.mc;
  assert.ok(e.untilIdle({ frames: 1000 }));
  const it = (e.mc - t0) / 2;
  e.run({ ms: 2 });
  const h2 = n => n.toString(16).toUpperCase().padStart(2, '0');
  let want = '';
  const bytes = Array.from({ length: 128 }, (_, a) => e.out.get(a) ?? 0);
  for (let l = 0; l < 8; l++) {
    const row = bytes.slice(l * 16, l * 16 + 16);
    want += h2(0) + h2(l * 16) + ':' + row.map(b => ' ' + h2(b)).join('') + '  ' +
      row.map(b => (b >= 0x20 && b < 0x7F ? String.fromCharCode(b) : '.')).join('') + '\r\n';
  }
  assert.equal(e.term, want);
  assert.equal(e.termBytes.length, 584);
  assert.equal(73 * 8, 584);
  assert.equal(e.screenText(0, 0, 23), '0000: 71 00 F8 7F B2 F8');
  assert.equal(Math.max(...e.out.keys()) + 1, 245);
  assert.equal(e.r(2), 0x7FFF);
  // the time: 5.13 s, of which 584 characters at 957 make 5.00 s
  assert.equal((it / IT_PER_S).toFixed(2), '5.13');
  assert.equal((584 * 957 / IT_PER_S).toFixed(2), '5.00');
  assert.equal(it - 584 * 957, 14823);
  assert.equal(((it - 584 * 957) / it * 100).toFixed(1), '2.6');
});

test('hexdump.asm: the byte 0x1D at 0x000C would switch the terminal to Tektronix graphics', () => {
  const src = ex('hexdump.asm');
  const e0 = elf(src);
  assert.equal(e0.sym('CALL'), 0x1D);
  assert.equal(e0.out.get(0x000B), 0xF8);
  assert.equal(e0.out.get(0x000C), 0x1D);
  // without the filter every byte goes out as it is
  const raw = src.replace('        SMI 0x20\n        BNF HD4                 ; below \' \': a control code\n', '')
    .replace('        GLO R8\n        SMI 0x7F\n        BDF HD4                 ; DEL and the top half\n', '');
  assert.notEqual(raw, src);
  const e = elf(raw);
  assert.ok(e.untilIdle({ frames: 1000 }));
  e.run({ ms: 2 });
  assert.equal(e.m.qterm.tek.on, true);
  assert.equal(finish('hexdump.asm').m.qterm.tek.on, false);
});

test('PUTHEX: 1,996 instruction times, one less for each digit A-F', () => {
  const run = v => {
    const e = elf(prog(`        LDI ${v}\n        SEP R4\n        .db HIGH(PUTHEX), LOW(PUTHEX)\n        IDL\n`,
      lib('putc'), lib('puthex')));
    const c = callCost(e, 'PUTHEX');
    e.untilIdle(); e.run({ ms: 2 });
    return [c, e.term];
  };
  assert.deepEqual(run(0x00), [1996, '00']);
  assert.deepEqual(run(0x39), [1996, '39']);
  assert.deepEqual(run(0xA5), [1995, 'A5']);
  assert.deepEqual(run(0xAF), [1994, 'AF']);
  // a PUTC call, SEP R4 to the caller's next instruction
  const e = elf(ex('hexdump.asm'));
  assert.equal(callCost(e, 'PUTC'), 957);
});

test('decimal.asm and tens.asm print the six numbers', () => {
  const want = '0\r\n1\r\n10\r\n255\r\n1000\r\n65535\r\n';
  assert.equal(finish('decimal.asm').term, want);
  assert.equal(finish('tens.asm').term, want);
});

// DIV16 on a table of (dividend, divisor) pairs, results stored after them
function div16(pairs) {
  assert.ok(pairs.length < 256);
  const body = DIVBLOCK(ex('decimal.asm')).slice(DIVBLOCK(ex('decimal.asm')).indexOf('; DIV16:'));
  const main = `        LDI HIGH(TABLE)
        PHI R9
        LDI LOW(TABLE)
        PLO R9
        LDI ${pairs.length}
        PLO RB
LP:     LDA R9
        PHI R7
        LDA R9
        PLO R7
        LDA R9
        SEP R4
        .db HIGH(DIV16), LOW(DIV16)
        STR R9
        INC R9
        GHI R7
        STR R9
        INC R9
        GLO R7
        STR R9
        INC R9
        DEC RB
        GLO RB
        BNZ LP
        IDL
`;
  const e = elf(prog(main, body, 'TABLE   = 0x6000'));
  e.poke(0x6000, pairs.flatMap(([n, d]) => [n >> 8, n & 255, d, 0, 0, 0]));
  assert.ok(e.untilIdle({ frames: 2000 }));
  return pairs.map((_, i) => { const [r, qh, ql] = e.peek(0x6000 + i * 6 + 3, 3); return [qh << 8 | ql, r]; });
}

test('DIV16 divides 16 bits by 1-255; by 0 it gives 0xFFFF and the low byte', () => {
  let s = 12345;
  const rnd = () => (s = (s * 1103515245 + 12345) & 0x7FFFFFFF) >> 8;
  const pairs = [[65535, 10], [65535, 1], [65535, 255], [157, 10], [0, 7], [9, 10], [65535, 128], [0xFFFF, 0x81]];
  for (let i = 0; i < 200; i++) pairs.push([rnd() & 0xFFFF, (rnd() % 255) + 1]);
  const got = div16(pairs);
  pairs.forEach(([n, d], i) => assert.deepEqual(got[i], [Math.floor(n / d), n % d], `${n} / ${d}`));
  assert.deepEqual(div16([[0x1234, 0], [0xBEEF, 0]]), [[0xFFFF, 0x34], [0xFFFF, 0xEF]]);
});

test('DIV16: the ninth-bit path at DV2 runs for divisors of 129 and up, never up to 128', () => {
  const body = DIVBLOCK(ex('decimal.asm')).slice(DIVBLOCK(ex('decimal.asm')).indexOf('; DIV16:'));
  const visits = (n, d) => {
    const e = elf(prog(`        LDI ${n >> 8}\n        PHI R7\n        LDI ${n & 255}\n        PLO R7\n        LDI ${d}\n` +
      '        SEP R4\n        .db HIGH(DIV16), LOW(DIV16)\n        IDL\n', body));
    const dv2 = e.sym('DV2');
    let k = 0;
    assert.ok(e.until(x => { if (x.pc === dv2) k++; return x.idle; }));
    assert.equal(e.r(7), Math.floor(n / d));
    return k;
  };
  // the remainder before a step is below d, so 2r + 1 overflows a byte only if d > 128
  const ninth = (n, d) => { let r = 0, k = 0; for (let b = 15; b >= 0; b--) { r = 2 * r + (n >> b & 1); if (r > 255) k++; if (r >= d) r -= d; } return k; };
  for (const [n, d] of [[65535, 128], [51190, 128], [32767, 128], [65535, 10], [256, 129], [256, 255], [65535, 200], [65535, 129], [65535, 255]])
    assert.equal(visits(n, d), ninth(n, d), `${n} / ${d}`);
  for (let n = 0; n < 65536; n++) assert.equal(ninth(n, 128), 0);
  assert.ok(ninth(256, 255) > 0);
  assert.equal(ninth(65535, 200), 3);   // the page's figures
  assert.equal(ninth(256, 129), 1);
  assert.equal(2 * 127 + 1, 255);
});

test('DIV16 by 10: 279 + 3 per 1 bit of the quotient, the call included', () => {
  for (const v of [0, 9, 157, 1000, 65535, 51190, 12345]) {
    const e = elf(ex('decimal.asm'));
    e.untilPC('DC1');
    e.poke('VALUES', v >> 8, v & 255);
    assert.equal(callCost(e, 'DIV16'), 279 + 3 * pop(Math.floor(v / 10)), String(v));
  }
  assert.equal(279 + 3 * pop(6553), 300);
  // 157 / 10 in its last eight steps, as the page's table shows
  let rem = 0; const rows = [];
  for (let b = 7; b >= 0; b--) {
    rem = rem * 2 + ((157 >> b) & 1);
    const fits = rem >= 10; rows.push([rem, fits ? 1 : 0]); if (fits) rem -= 10;
  }
  assert.deepEqual(rows, [[1, 0], [2, 0], [4, 0], [9, 0], [19, 1], [19, 1], [18, 1], [17, 1]]);
  assert.equal(rem, 7);
});

test('PUTDEC and PUTTEN: the cost models match the model; worst cases', () => {
  const vals = [0, 1, 9, 10, 99, 100, 255, 256, 999, 1000, 9999, 10000, 39999, 51190, 59999, 65535, 12345];
  let s = 99;
  for (let i = 0; i < 25; i++) vals.push((s = (s * 75 + 74) % 65537) & 0xFFFF);
  for (const v of vals) {
    const e = elf(ex('decimal.asm')); e.untilPC('DC1'); e.poke('VALUES', v >> 8, v & 255);
    assert.equal(callCost(e, 'PUTDEC'), putdecCost(v), `PUTDEC ${v}`);
    const t = elf(ex('tens.asm')); t.untilPC('TN1'); t.poke('VALUES', v >> 8, v & 255);
    assert.equal(callCost(t, 'PUTTEN'), puttenCost(v), `PUTTEN ${v}`);
  }
  // the six values of the listing
  assert.deepEqual([0, 1, 10, 255, 1000, 65535].map(putdecCost), [1285, 1285, 2535, 3791, 5044, 6320]);
  assert.deepEqual([0, 1, 10, 255, 1000, 65535].map(puttenCost), [1134, 1144, 2101, 3219, 4015, 5309]);
  // over every 16-bit value; "conversion" is the cost less 957 a digit sent
  let wd = [0, 0], wt = [0, 0], cd = [0, 0], ct = [0, 0], sd = 0, st = 0, n = 0;
  for (let v = 0; v < 65536; v++) {
    const a = putdecCost(v), b = puttenCost(v), k = String(v).length * 957;
    if (a > wd[1]) wd = [v, a];
    if (b > wt[1]) wt = [v, b];
    if (a - k > cd[1]) cd = [v, a - k];
    if (b - k > ct[1]) ct = [v, b - k];
    if (v >= 10000) { sd += a - k; st += b - k; n++; }
  }
  assert.deepEqual(wd, [51190, 6347]);
  assert.deepEqual(cd, [51190, 1562]);
  assert.deepEqual(wt, [59999, 5564]);
  assert.deepEqual(ct, [59999, 779]);
  assert.equal(Math.round(sd / n), 1532);
  assert.equal(Math.round(st / n), 481);
  assert.equal(5 * 957, 4785);
  assert.equal(((1532 - 481) / (1532 + 4785)).toFixed(3), '0.166');   // about a sixth
  // exercise 1: 0xBEEF
  assert.equal(0xBEEF, 48879);
  assert.equal(putdecCost(48879), 6314);
  assert.equal(puttenCost(48879), 5489);
  assert.deepEqual([4887, 488, 48, 4, 0].map(pop), [7, 5, 2, 1, 0]);
  // 51190's quotients: 5119, 511, 51, 5, 0
  assert.deepEqual([5119, 511, 51, 5, 0].map(pop), [11, 9, 4, 2, 0]);
});

test('fib.asm: the 25 Fibonacci numbers below 65536, in 1.21 s', () => {
  const e = finish('fib.asm');
  const want = [0, 1];
  while (want.at(-1) + want.at(-2) < 65536) want.push(want.at(-1) + want.at(-2));
  assert.equal(want.length, 25);
  assert.equal(want.at(-1), 46368);
  assert.equal(want.at(-1) + want.at(-2), 75025);
  assert.equal(e.term, want.map(n => n + '\r\n').join(''));
  assert.equal((e.it / IT_PER_S).toFixed(2), '1.21');
});

test('primes.asm: the 172 primes below 1024; the sieve takes 24,017 instruction times', () => {
  const e = elf(ex('primes.asm'));
  e.untilPC('MAIN');
  const t0 = e.mc;
  assert.ok(e.untilPC('SIEVED'));
  const sieve = (e.mc - t0) / 2;
  assert.ok(e.untilIdle({ frames: 1000 }));
  e.run({ ms: 2 });
  assert.equal(sieve, 24017);
  assert.equal((sieve / IT_PER_S * 1000).toFixed(0), '215');
  assert.equal(1024 * 6, 6144);
  // a JS sieve, the same way: multiples of p from 2p, for p below 32
  const comp = new Uint8Array(1024);
  let marks = 0;
  for (let p = 2; p < 32; p++) if (!comp[p]) for (let m = 2 * p; m < 1024; m += p) { comp[m] = 1; marks++; }
  const primes = [];
  for (let n = 2; n < 1024; n++) if (!comp[n]) primes.push(n);
  assert.equal(primes.length, 172);
  assert.deepEqual(e.peek(0x7000, 1024).slice(2), Array.from(comp.slice(2)));
  // the sieve's time: 6 a byte to clear, 11 a mark, and the outer loop
  assert.equal(marks, 1587);
  let want = '';
  primes.forEach((p, i) => { want += p + ((i % 10 === 9) ? '\r\n' : '\t'); });
  want += '\r\n';                 // after the last TAB
  assert.equal(e.term, want);
  assert.equal(e.screenText(17, 0, 12), '1019    1021');
  assert.equal(e.screenLines().filter(Boolean).length, 18);
  assert.equal((e.it / IT_PER_S).toFixed(2), '7.48');
  assert.equal(e.termBytes.length, 682);
  assert.equal((682 * 957 / IT_PER_S).toFixed(2), '5.83');
  assert.equal(Math.max(...e.out.keys()), 0x0146);
  assert.equal(e.outside, 0);
});

test('primes.asm: the sieve\'s 24,017 instruction times, counted', () => {
  // clearing: 4 to start, 6 a byte; LDI 2 / PLO R9; 10 for each p from 2
  // to 31; for each of the 11 primes among them GLO / STR, 11 a mark
  // (1,587 marks) and 8 for the pass that runs past 1023
  assert.equal(4 + 6 * 1024 + 2 + 10 * 30 + 11 * (2 + 8) + 11 * 1587, 24017);
  assert.deepEqual([2, 3, 5, 7, 11, 13, 17, 19, 23, 29, 31].length, 11);
  assert.equal(Math.round(6148 / 24017 * 100), 26);
  assert.equal(Math.round(11 * 1587 / 24017 * 100), 73);
});

test('odometer.asm: IN counts; INCD costs 38, 14 more for each carry', () => {
  const e = elf(ex('odometer.asm'));
  e.run({ frames: 2 });
  const costs = [];
  const press = () => { e.holdIN(true); e.run({ frames: 3 }); e.holdIN(false); costs.push(callCost(e, 'INCD')); e.run({ frames: 20 }); };
  const set = s => e.poke('DIGITS', ...[...s].map(c => c.charCodeAt(0)));
  press(); press(); press();
  assert.equal(e.term, '00001\r\n00002\r\n00003\r\n');
  for (const s of ['00009', '00099', '00999', '09999', '99998', '99999']) { set(s); press(); }
  assert.equal(e.term.split('\r\n').slice(3, 9).join(' '), '00010 00100 01000 10000 99999 00000');
  assert.deepEqual(costs, [38, 38, 38, 52, 66, 80, 94, 38, 100]);
  // the average over a full turn of the odometer: trailing nines
  let sum = 0;
  for (let n = 0; n < 100000; n++) {
    let k = 0, m = n; while (m % 10 === 9 && k < 5) { k++; m = Math.floor(m / 10); }
    sum += k === 5 ? 100 : 38 + 14 * k;
  }
  assert.equal((sum / 100000).toFixed(2), '39.56');
  assert.equal(e.outside, 0);
  assert.equal(e.r(2), 0x7FFF);
});

test('exercise 5: the multiplication table', () => {
  const e = finish('ex5-multab.asm');
  let want = '';
  for (let i = 1; i <= 10; i++) want += Array.from({ length: 10 }, (_, j) => i * (j + 1)).join('\t') + '\r\n';
  assert.equal(e.term, want);
  assert.equal(e.screenText(9, 72, 3), '100');
});

test('exercise 6: signed bytes', () => {
  assert.equal(finish('ex6-signed.asm').term, '0\r\n1\r\n127\r\n-128\r\n-1\r\n-100\r\n');
});

test('exercise 7: factorials to 12!, and PUTD32 at 0xFFFFFFFF', () => {
  const e = finish('ex7-fact32.asm');
  let f = 1, want = '';
  for (let n = 1; f * n < 2 ** 32; n++) { f *= n; want += `${n}! = ${f}\r\n`; }
  assert.equal(e.term, want);
  assert.ok(want.endsWith('12! = 479001600\r\n'));
  assert.equal(479001600 * 13, 6227020800);
  assert.ok(6227020800 >= 2 ** 32);
  // the largest 32-bit value, put into R7:R8 as PUTD32 starts
  const m = elf(ex('ex7-fact32.asm'));
  assert.ok(m.untilPC('PUTD32'));
  m.cpu.r[7] = 0xFFFF; m.cpu.r[8] = 0xFFFF;
  assert.ok(m.untilIdle({ frames: 3000 }));
  m.run({ ms: 2 });
  assert.ok(m.term.startsWith('1! = 4294967295\r\n2! = 2\r\n'));
});

test('exercise 2: digits pushed bare would stop at a 0 digit', () => {
  const src = ex('decimal.asm');
  const bare = src.replace('        ADI 0x30                ; the remainder as an ASCII digit\n        STXD\n', '        STXD\n')
    .replace('        BZ PN3                  ; the marker: R2 is back where it was\n',
      '        BZ PN3                  ; the marker: R2 is back where it was\n        ADI 0x30\n');
  assert.notEqual(bare, src);
  const run = v => {
    const e = elf(bare);
    e.untilPC('DC1'); e.poke('VALUES', v >> 8, v & 255);
    callCost(e, 'PUTDEC');
    const r2 = e.r(2), r6 = e.r(6);     // right after the call: R2 0x7FFF if balanced
    e.flush();
    return [e.term, r2, r6];
  };
  const [t105, r2, r6] = run(105);
  assert.deepEqual([t105, r2, r6], ['1', 0x7FFD, 0x0005]);
  const [t0, r2z] = run(0);
  assert.deepEqual([t0, r2z], ['', 0x7FFE]);
});

test('exercise 7, modified: PUTD32 of 0xFFFFFFFF on every line', () => {
  const call = '        SEP R4\n        .db HIGH(PUTD32), LOW(PUTD32)\n';
  const src = ex('ex7-fact32.asm');
  assert.equal(src.split(call).length, 2);
  const e = elf(src.replace(call, '        LDI 0xFF\n        PHI R7\n        PLO R7\n        PHI R8\n        PLO R8\n' + call));
  assert.ok(e.untilIdle({ frames: 5000 }));
  e.run({ ms: 2 });
  const lines = e.term.split('\r\n').filter(Boolean);
  assert.equal(lines.length, 12);
  lines.forEach((l, i) => assert.equal(l, `${i + 1}! = 4294967295`));
});

test('the page: every listing is its example file', { skip: !existsSync(join(BOOK, 'out', SLUG + '.html')) }, () => {
  assert.ok(checkListings(SLUG) >= 8);
});
