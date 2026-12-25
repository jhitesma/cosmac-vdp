// Chapter 13, "Frames, the vertical blank and interrupts": every program
// on the page, and every number the prose quotes.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { existsSync } from 'node:fs';
import { join } from 'node:path';
import { elf, example, examples, lib, build, checkListings, assertLib,
         BOOK, FRAME_IT, FRAME_MC, MC_PER_S } from './harness.mjs';

const S = 'ch13-frames';
const src = name => example(S, name);
const PAGE = join(BOOK, 'out', S + '.html');

// The start of each vertical blank, in machine cycles: e.vb() after a run
function watchBlanks(e) {
  e.blanks = [];
  e.vdp.onFrame = () => e.blanks.push(e.mc);
  e.sinceBlank = () => (e.mc - e.blanks[e.blanks.length - 1]) / 2;
  return e;
}
// Address of the first byte `b` in the assembled program from `from` on
function addrOf(e, b, from = 0) {
  const a = [...e.out.keys()].sort((x, y) => x - y).find(k => k >= from && e.out.get(k) === b);
  assert.ok(a !== undefined, `no byte ${b.toString(16)}`);
  return a;
}
const rgb = (f, x, y) => { const i = (y * 640 + x) * 4; return (f[i] << 16) | (f[i + 1] << 8) | f[i + 2]; };

test('every example assembles inside 32K and copies the shared routines exactly', () => {
  const names = examples(S);
  assert.deepEqual(names, ['budget.asm', 'clock.asm', 'ex4-blink.asm', 'ex6-keeptime.asm',
    'ex8-raster.asm', 'frames.asm', 'irqclock.asm', 'scroll.asm', 'tear.asm']);
  const uses = {
    'budget.asm': ['card', 'scrt'],
    'clock.asm': ['card', 'scrt', 'waitvb', 'keyed', 'incd', 'vram'],
    'ex4-blink.asm': ['card', 'scrt', 'waitvb'],
    'ex6-keeptime.asm': ['card', 'scrt', 'waitvb', 'keyed', 'incd', 'vram'],
    'ex8-raster.asm': ['card', 'scrt'],
    'frames.asm': ['card', 'scrt', 'waitvb'],
    'irqclock.asm': ['card', 'scrt', 'vram'],
    'scroll.asm': ['card', 'scrt', 'waitvb', 'vram'],
    'tear.asm': ['card', 'scrt', 'delay', 'vram'],
  };
  for (const n of names) {
    const s = src(n);
    build(s);
    for (const l of uses[n]) assertLib(s, l);
    assert.ok(s.startsWith(`; ${n} (chapter 13`), n + ' header');
    assert.ok(!/\t/.test(s), n + ' has a tab');
  }
});

test('the units of the chapter: frame, line, visible part, blank', () => {
  const line = FRAME_IT / 525;
  assert.equal(Math.round(FRAME_IT), 1866);
  assert.equal(line.toFixed(2), '3.55');
  assert.equal(Math.round(480 * line), 1706);
  assert.equal(Math.round(45 * line), 160);
  assert.equal((line * 640 / 800).toFixed(2), '2.84');
  // a frame of 16.68 ms, 59.94 Hz; and the clock's drift if 60 frames are a second
  const hz = 25_175_000 / (800 * 525);
  assert.equal(hz.toFixed(2), '59.94');
  assert.equal((1000 / hz).toFixed(2), '16.68');
  assert.equal((800 / 25.175).toFixed(2), '31.78');               // a line, in us
  assert.equal((3600 * (1 - hz / 60)).toFixed(1), '3.6');      // seconds lost an hour
  assert.equal((86400 * (1 - hz / 60)).toFixed(0), '86');      // and a day
  assert.equal(hz * 84, 5035);                                  // 5,035 frames in 84 s exactly
  assert.equal(25_175_000 / 420_000, 5035 / 84);
});

test('frames.asm: one count a frame, stops at 600 showing 58, ten seconds in', () => {
  const e = watchBlanks(elf(src('frames.asm')));
  const after = e.sym('FR1') + 3;                 // INC R7, the first instruction after the call
  const lat = [];
  while (!e.idle && e.frames < 700) { e.step(); if (e.pc === after) lat.push(e.sinceBlank()); }
  assert.ok(e.idle);
  assert.equal(e.hex, 0x58);
  assert.equal(600 % 256, 0x58);
  assert.equal(e.hexLog.length, 600);
  assert.equal(e.frames, 600);
  // each OUT 4 is one frame after the one before
  for (let i = 1; i < e.hexLog.length; i++) assert.ok(Math.abs(e.hexLog[i].mc - e.hexLog[i - 1].mc - FRAME_MC) < 5);
  assert.equal((e.us / 1e6).toFixed(2), '10.01');
  // WAITVB comes back 18 to 20 instruction times after the blank starts
  assert.equal(Math.min(...lat), 18);
  assert.equal(Math.max(...lat), 20);
  assert.equal(e.outside, 0);
});

test('WAITVB called during the blank waits for the next one: two calls are a frame apart', () => {
  const e = watchBlanks(elf(lib('card') + '\n' + lib('scrt') + `
MAIN:   SEP R4
        .db HIGH(WAITVB), LOW(WAITVB)
ONE:    SEP R4
        .db HIGH(WAITVB), LOW(WAITVB)
TWO:    IDL
` + lib('waitvb')));
  assert.ok(e.untilPC('ONE'));
  const t1 = e.mc, n1 = e.frames;
  assert.ok(e.untilPC('TWO'));
  assert.equal(e.frames, n1 + 1);
  assert.ok(Math.abs(e.mc - t1 - FRAME_MC) < 2);
});

test('WAITVB without its first loop counts each blank four times: frames.asm stops after 150 frames', () => {
  const v = src('frames.asm').replace('WAITVB: INP 3\n        SHL\n        BDF WAITVB\nWV2:    INP 3', 'WAITVB:\nWV2:    INP 3');
  assert.notEqual(v, src('frames.asm'));
  const e = elf(v);
  assert.ok(e.untilIdle({ frames: 700 }));
  assert.equal(e.frames, 150);
  assert.equal(e.hex, 0x58);
});

test('budget.asm: 18 units of 100 fit; the check comes 1,815 after the blank; a 19th overruns', () => {
  const e = watchBlanks(elf(src('budget.asm')));
  const bu3 = e.sym('BU3'), inp2 = addrOf(e, 0x6A, bu3);
  // a unit is exactly 100 instruction times
  assert.ok(e.until(x => x.r(8) === 3, { frames: 5 }));
  assert.equal(e.cyclesBetween('BU3', 'BU3') / 2, 100);
  const e2 = watchBlanks(elf(src('budget.asm')));
  const checks = [], starts = [];
  let last = -1;
  while (!e2.idle && e2.frames < 40) {
    if (e2.pc === inp2) checks.push({ n: e2.r(8) & 0xFF, t: e2.sinceBlank(), f: e2.frames });
    if (e2.pc === bu3 && e2.frames !== last && e2.blanks.length) { last = e2.frames; starts.push(e2.sinceBlank()); }
    e2.step();
  }
  assert.ok(e2.idle);
  assert.equal(e2.hex, 0x12);
  assert.deepEqual([...new Set(starts)], [11]);               // work starts 11 after the blank
  const c18 = checks.find(c => c.n === 18), c19 = checks.find(c => c.n === 19);
  assert.equal(c18.t, 1815);
  assert.equal(Math.round(FRAME_IT - c18.t), 51);
  assert.equal(c19.f, c18.f + 2);                             // the 19th ran into the next frame
  assert.equal(c19.t, 49);
});

test('budget.asm with WAITVB instead of the B2 wait: still 18, 33 to spare', () => {
  const v = src('budget.asm').replace(
    'BU1:    B2 BU1                  ; wait out a blank we are in\nBU2:    BN2 BU2                 ; then wait for the next to start\n',
    'BU1:    SEP R4\n        .db HIGH(WAITVB), LOW(WAITVB)\n').replace('BU9:    IDL', 'BU9:    IDL\n\n' + lib('waitvb'));
  const e = watchBlanks(elf(v));
  const inp2 = addrOf(e, 0x6A, e.sym('BU3'));
  const checks = [];
  while (!e.idle && e.frames < 40) { if (e.pc === inp2) checks.push({ n: e.r(8) & 0xFF, t: e.sinceBlank() }); e.step(); }
  assert.equal(e.hex, 0x12);
  const c18 = checks.find(c => c.n === 18);
  assert.equal(c18.t, 1833);
  assert.equal(Math.round(FRAME_IT - c18.t), 33);
});

test('scroll.asm: the message on row 14, SCROLL_X one more each frame, wrapping at 640', () => {
  const e = elf(src('scroll.asm'));
  e.run({ frames: 2 });
  assert.equal(e.screenText(14), '     THE 1802 SENDS THREE BYTES A FRAME, AND THE CARD MOVES THE WHOLE LAYER     ');
  assert.equal(e.vram[14 * 160 + 1], 0x47);                    // attributes untouched
  const sx = () => e.active(0x49) | (e.active(0x4A) << 8);
  let prev = sx();
  for (let i = 0; i < 700; i++) {
    e.run({ frames: 1 });
    const now = sx();
    assert.equal(now, (prev + 1) % 640);
    prev = now;
  }
  // the work in a frame, WAITVB's waiting left out
  const w = e.work({ waitFrom: 'WAITVB', waitTo: 'BWAIT', frames: 700 });
  assert.deepEqual([...new Set(w)].sort((a, b) => a - b), [49, 52, 54]);
  assert.equal(w.filter(x => x === 49).length, 571);
  // 17 of the 49 are the program's own: from after the call back to SC1
  assert.ok(e.until(x => x.r(7) === 5, { frames: 700 }));
  assert.equal(e.cyclesBetween(e.sym('SC1') + 3, 'SC1') / 2, 17);
  // three OUTs reach the card each frame: the select and two data bytes
  let outs = 0, f0 = e.frames;
  e.m.io = (k, n) => { if (k === 'out' && (n === 2 || n === 3)) outs++; };
  e.run({ frames: 10 }); e.run({ ms: 2 });
  assert.equal(outs, 3 * (e.frames - f0));
  e.m.io = null;
  // the three bytes go out 24 to 34 instruction times after the blank starts
  watchBlanks(e);
  e.run({ frames: 1 });
  const at = [];
  e.m.io = (k, n) => { if (k === 'out' && (n === 2 || n === 3)) at.push(e.sinceBlank()); };
  e.run({ frames: 50 });
  e.m.io = null;
  assert.equal(Math.min(...at), 24);
  assert.equal(Math.max(...at), 34);
  // a crossing takes 640 frames, 10.7 s
  assert.equal((640 * FRAME_MC / MC_PER_S).toFixed(1), '10.7');
  // the 640 x 480 picture moved: a pixel of row 14 shows 8 pixels on, 8 frames later
  const e2 = elf(src('scroll.asm'));
  e2.run({ frames: 20 });
  const a = [], b = [];
  for (let x = 0; x < 640; x++) a.push(e2.pixel(x, 14 * 16 + 8).join());
  e2.run({ frames: 8 });
  for (let x = 0; x < 640; x++) b.push(e2.pixel(x, 14 * 16 + 8).join());
  for (let x = 0; x < 632; x++) assert.equal(b[x], a[x + 8]);
});

test('tear.asm: with AUTO some frames are torn; with COMMIT none are', () => {
  const e = elf(src('tear.asm'));
  const state = () => `${e.active(0x40)},${e.active(0x45)},${e.active(0x46)}`;
  const GOOD = new Set(['18,240,3', '2,232,3']);
  let torn = 0, frames = 0, changes = 0, last = state();
  e.vdp.onFrame = () => {
    const s = state();
    frames++;
    if (!GOOD.has(s)) torn++;
    if (s !== last && GOOD.has(s)) changes++;
    if (GOOD.has(s)) last = s;
  };
  e.run({ frames: 3 });
  assert.equal(e.screenText(4), '  TWO REGISTERS, TYPE AND PATTERN, DECIDE THE GLYPHS: THEY MUST CHANGE TOGETHER ');
  assert.equal(e.screenText(28).trim(), e.screenText(4).trim());
  assert.equal(e.hex, 0x0A);
  torn = 0; frames = 0; changes = 0;
  e.run({ s: 10 });
  assert.equal(changes, 18);
  assert.equal(torn, 10);
  // the flips are 10 ms half-done: a torn frame shows the new TYPE with the old PATTERN
  e.holdIN(true); e.run({ ms: 700 }); e.holdIN(false); e.run({ ms: 700 });
  assert.equal(e.hex, 0x0C);
  assert.equal(e.reg(8) & 0x02, 0);                           // AUTO off
  torn = 0; frames = 0; changes = 0;
  e.run({ s: 10 });
  assert.equal(torn, 0);
  assert.equal(changes, 18);
  // and back
  e.holdIN(true); e.run({ ms: 700 }); e.holdIN(false); e.run({ ms: 700 });
  assert.equal(e.hex, 0x0A);
  assert.equal(e.reg(8) & 0x02, 0x02);
});

test('tear.asm: the switches are 529 ms apart', () => {
  const e = elf(src('tear.asm'));
  const t = [], fl = e.sym('FLIP');
  while (t.length < 4) { e.step(); if (e.pc === fl) t.push(e.mc); }
  for (let i = 1; i < 4; i++) assert.equal(Math.round((t[i] - t[i - 1]) / MC_PER_S * 1000), 529);
});

test('exercise 2: 1,900 instruction times of work and WAITVB: the loop runs every second frame', () => {
  const e = elf(lib('card') + '\n' + lib('scrt') + `
MAIN:   SEP R4
        .db HIGH(WAITVB), LOW(WAITVB)
        STR R2
        OUT 4
        DEC R2
        LDI 19
        PLO R9
WK1:    LDI 31
        PLO RA
WK2:    DEC RA
        GLO RA
        BNZ WK2
        SEX R2
        SEX R2
        DEC R9
        GLO R9
        BNZ WK1
        BR MAIN
` + lib('waitvb'));
  e.run({ frames: 40 });
  const d = e.hexLog.slice(2).map((h, i) => Math.round((h.mc - e.hexLog[i + 1].mc) / FRAME_MC));
  assert.ok(d.length > 15 && d.every(x => x === 2), String(d));
});

test('clock.asm: 00:00, a key shows, a minute after 3,600 frames; the costs of a frame', () => {
  const e = elf(src('clock.asm'));
  e.run({ frames: 3 });
  assert.equal(e.screenText(2, 4, 11), 'TIME  00:00');
  assert.equal(e.screenText(4, 4, 7), 'KEY   -');
  e.run({ frames: 5 });
  assert.deepEqual(e.work({ waitFrom: 'WAITVB', waitTo: 'BWAIT', frames: 1 }), [96]);
  e.key(7);
  assert.deepEqual(e.work({ waitFrom: 'WAITVB', waitTo: 'BWAIT', frames: 2 }), [224, 96]);
  assert.equal(e.screenText(4, 10, 1), '7');
  e.key(0xA); e.run({ frames: 2 });
  assert.equal(e.screenText(4, 10, 1), 'A');
  // run to just before frame 3,600; the costs around the minute
  e.run({ frames: 3600 - 5 - e.frames });
  assert.equal(e.screenText(2, 10, 5), '00:59');
  const w = e.work({ waitFrom: 'WAITVB', waitTo: 'BWAIT', frames: 10 });
  assert.equal(e.screenText(2, 10, 5), '01:00');
  assert.deepEqual([...new Set(w)].sort((a, b) => a - b), [96, 339]);
  // a plain second
  e.run({ frames: 50 });
  assert.deepEqual([...new Set(e.work({ waitFrom: 'WAITVB', waitTo: 'BWAIT', frames: 60 }))].sort((a, b) => a - b), [96, 283]);
  // a key and a second in the same frame: the time is drawn first, the key the next frame
  const t = elf(src('clock.asm'));
  t.run({ frames: 59 }); t.run({ ms: 5 });
  t.key(5);
  t.run({ frames: 1 }); t.run({ ms: 5 });
  assert.equal(t.screenText(2, 10, 5), '00:01');
  assert.equal(t.screenText(4, 10, 1), '-');
  t.run({ frames: 1 }); t.run({ ms: 5 });
  assert.equal(t.screenText(4, 10, 1), '5');
  assert.equal(t.outside, 0);
});

test('irqclock.asm: 1,899 primes, the clock stops at 34 seconds; what the interrupts cost', () => {
  const e = elf(src('irqclock.asm'));
  let inRoutine = 0, responses = 0, entries = 0, perEntry = [], cur = 0;
  const intAt = e.sym('INT');
  let done = null;
  while (e.frames < 60 * 40) {
    const p = e.cpu.p, ie = e.cpu.ie;
    const c = e.step();
    if (p !== 1 && e.cpu.p === 1) { responses += c; entries++; cur = 0; }   // the response cycle
    else if (p === 1) { inRoutine += c; cur += c; if (e.cpu.p !== 1) perEntry.push(cur); }
    if (e.peek('DONE') === 1) { done = e.mc; break; }
  }
  assert.ok(done !== null);
  assert.equal(e.r(8), 0x076B);
  assert.equal(e.r(8), 1899);
  assert.equal(e.hex, 10);
  // the same count as the sieve in JS
  const flags = new Array(8191).fill(true); let count = 0;
  for (let i = 0; i < 8191; i++) if (flags[i]) { const p = i + i + 3; for (let k = i + p; k < 8191; k += p) flags[k] = false; count++; }
  assert.equal(count, 1899);
  // the response is one machine cycle; X = 2 and P = 1 inside
  assert.equal(responses, entries);
  e.run({ frames: 5 });
  assert.equal(e.screenText(2, 4, 34), 'SIEVE: TEN PASSES OVER 8,191 FLAGS');
  assert.equal(e.screenText(4, 4, 11), 'SECONDS 034');
  const total = done / MC_PER_S, irq = (inRoutine + responses) / done;
  assert.equal(total.toFixed(1), '34.7');
  assert.equal((irq * 100).toFixed(1), '1.7');
  assert.equal(((done - inRoutine - responses) / MC_PER_S).toFixed(1), '34.1');
  // a routine's run in instruction times: a plain frame, and one that changes the seconds
  const kinds = [...new Set(perEntry.map(c => c / 2))].sort((a, b) => a - b);
  assert.deepEqual(kinds, [30, 70, 79]);
  assert.equal(e.r(2), 0x7FFF);
  assert.equal(e.outside, 0);
});

test('the interrupt routine leaves the main program exactly as it found it', () => {
  // a main program that checks every register it uses, D and DF, after every instruction pair
  const s = src('irqclock.asm');
  const e = elf(s);
  const keep = [];
  let ok = true, n = 0;
  while (e.frames < 300) {
    const before = e.cpu.p === 3 ? { d: e.d, df: e.df, x: e.cpu.x, r: Array.from(e.cpu.r) } : null;
    e.step();
    if (before && e.cpu.p === 1) {             // an interrupt was taken here
      while (e.cpu.p === 1) e.step();
      n++;
      const r = Array.from(e.cpu.r);
      for (const i of [2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 14, 15]) if (r[i] !== before.r[i]) ok = false;
      if (e.d !== before.d || e.df !== before.df || e.cpu.x !== before.x) ok = false;
    }
  }
  assert.ok(n > 250);
  assert.ok(ok);
});

test('exercise 3: a routine that writes M(R2) first loses the byte and walks R2 up', () => {
  // the main program sends 55 to the display over and over; the routine saves T at M(R2)
  const bad = lib('card') + '\n' + lib('scrt') + `
MAIN:   LDI HIGH(INT)
        PHI R1
        LDI LOW(INT)
        PLO R1
        LDI IRQ_ENABLE
        STR R2
        OUT 3
        DEC R2
        LDI 0x01
        STR R2
        OUT 2
        DEC R2
        SEX R3
        RET
        .db 0x23
MA1:    LDI 0x55
        STR R2
        GLO R7
        GLO R7
        GLO R7
        OUT 4
        DEC R2
        BR MA1
IR9:    IRX
        LDXA
        RET
INT:    SAV
        DEC R2
        STXD
        LDI IRQ_STATUS
        STR R2
        OUT 3
        DEC R2
        LDI 0x01
        STR R2
        OUT 2
        DEC R2
        BR IR9
`;
  const e = elf(bad);
  let ints = 0;
  while (e.frames < 30) { const p = e.cpu.p; e.step(); if (p !== 1 && e.cpu.p === 1) ints++; }
  // the byte sent is lost (the display shows 00, from above the stack) and R2
  // climbs by one at every interrupt: RET's R(X) + 1 lands past where it began
  assert.deepEqual([...new Set(e.hexLog.map(h => h.v))].sort((a, b) => a - b), [0x00, 0x55]);
  assert.equal(e.r(2), 0x7FFF + ints);
  assert.ok(ints >= 29);
  assert.ok(e.outside > 0);
  const good = elf(bad.replace('INT:    SAV\n', 'INT:    DEC R2\n        SAV\n'));
  good.run({ frames: 60 });
  assert.ok(good.hexLog.length > 1000 && good.hexLog.every(h => h.v === 0x55));
  assert.ok(good.untilPC('MA1'));
  assert.equal(good.r(2), 0x7FFF);
});

test('exercise 5: a main program that writes the screen beside irqclock\'s routine loses characters', () => {
  const s = src('irqclock.asm');
  const a = s.indexOf('        LDI 0                   ; RB counts the passes');
  const b = s.indexOf('SV9:    IDL');
  const main = `HZ1:    LDI HIGH(10 * 160)
        PHI RC
        LDI LOW(10 * 160)
        PLO RC
        LDI 0
        SEP R4
        .db HIGH(SETADDR), LOW(SETADDR)
        LDI 0x41
        STR R2
        OUT 2
        DEC R2
        BR HZ1
`;
  const e = elf(s.slice(0, a) + main + s.slice(b));
  e.run({ s: 20 });
  assert.equal(e.screenText(10, 0, 1), 'A');
  // stray bytes land after the seconds' digits (row 4 from column 15) and elsewhere
  const after = e.screenText(4, 15, 20);
  assert.ok(after.includes('A'), JSON.stringify(after));
  assert.ok(after.includes('\x06'), JSON.stringify(after));          // SETADDR's HIGH(10 x 160)
});

test('exercise 4: the backdrop blinks, 30 frames each color, L1 off', () => {
  const e = elf(src('ex4-blink.asm'));
  const seen = [];
  e.vdp.onFrame = () => seen.push(e.active(0x0E));
  e.run({ frames: 200 });
  assert.equal(e.active(0x40), 0);
  // runs of 30 frames
  const runs = [];
  let v = seen[0], n = 0;
  for (const x of seen) { if (x === v) n++; else { runs.push([v, n]); v = x; n = 1; } }
  assert.deepEqual(runs.slice(1, 5), [[9, 30], [4, 30], [9, 30], [4, 30]]);
  const col = e.pixel(320, 240).join();
  assert.ok(col === '255,0,0' || col === '0,0,238');
});

test('exercise 6: the corrected clock reads 01:24 after exactly 5,035 frames', () => {
  const e = elf(src('ex6-keeptime.asm'));
  e.run({ frames: 5034 }); e.run({ ms: 5 });
  assert.equal(e.screenText(2, 10, 5), '01:23');
  e.run({ frames: 1 }); e.run({ ms: 5 });
  assert.equal(e.screenText(2, 10, 5), '01:24');
  assert.equal(e.frames, 5035);
  // which seconds were short: 17, 34, 51, 68 and 84
  const p = elf(src('ex6-keeptime.asm'));
  const short = [];
  let last = '00:00', start = 0;
  while (p.frames < 5040) {
    p.run({ frames: 1 }); p.run({ ms: 5 });
    const t = p.screenText(2, 10, 5);
    if (t !== last) { const len = p.frames - start; const sec = +t.slice(0, 2) * 60 + +t.slice(3); if (len === 59) short.push(sec); start = p.frames; last = t; }
  }
  assert.deepEqual(short, [17, 34, 51, 68, 84]);
  // the plain clock is a second and a bit behind by then
  const c = elf(src('clock.asm'));
  c.run({ frames: 5035 }); c.run({ ms: 5 });
  assert.equal(c.screenText(2, 10, 5), '01:23');
});

test('exercise 8: the raster bar covers lines 200-279 exactly, every frame', () => {
  const e = elf(src('ex8-raster.asm'));
  delete e.vdp.renderLine;                       // draw each line at its start, as the card does
  let frames = 0;
  e.vdp.onFrame = f => {
    if (frames++ < 1) return;
    for (let y = 0; y < 480; y++) {
      const want = y >= 200 && y < 280 ? 0xCD0000 : 0x0000EE;
      for (const x of [8, 600]) assert.equal(rgb(f, x, y), want, `frame ${frames}, line ${y}`);
    }
  };
  e.run({ frames: 300 });
  assert.equal(frames, 300);
  // from the start of the matching line to the last palette write
  const t = watchBlanks(elf(src('ex8-raster.asm')));
  let lineStart = null;
  const vdp = t.vdp, orig = vdp.lineStart.bind(vdp);
  vdp.lineStart = line => { if (line === 191) lineStart = t.mc; orig(line); };
  const outs = [];
  t.m.io = (k, n, v) => { if (k === 'out' && n === 2 && lineStart !== null) outs.push((t.mc - lineStart) / 2); };
  t.run({ frames: 3 });
  // OUT 2 number 0 is the palette index, then R, G and B: 28.5, 29.5 and 30.5
  // instruction times after the match at line 191, all inside line 199
  assert.deepEqual(outs.slice(1, 4), [28.5, 29.5, 30.5]);
  const line = FRAME_IT / 525;
  assert.ok(outs[1] > 8 * line && outs[3] < 9 * line);
  // without the pad, the writes straddle the start of line 199
  const np = elf(src('ex8-raster.asm').replace('        SEX R2                  ; a pad: it puts all three writes\n', ''));
  delete np.vdp.renderLine;
  let seen = 0;
  np.vdp.onFrame = f => {
    if (seen++ < 2) return;
    assert.equal(rgb(f, 600, 199), 0xCD00EE);
    assert.equal(rgb(f, 600, 200), 0xCD0000);
    assert.equal(rgb(f, 600, 278), 0xCD0000);
    assert.equal(rgb(f, 600, 279), 0x000000);
    assert.equal(rgb(f, 600, 280), 0x0000EE);
  };
  np.run({ frames: 30 });
});

test('the page: every listing is its example file', { skip: !existsSync(PAGE) }, () => {
  assert.ok(checkListings(S) >= 9);
});
