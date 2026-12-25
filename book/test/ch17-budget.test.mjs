// Chapter 17, A game on a budget: field.asm, ride.asm, TRAIL and the
// exercise solutions on the model, against what the page says of them.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { elf, example, examples, build, checkListings, assertLib, BOOK, ROOT, FRAME_IT } from './harness.mjs';

const S = 'ch17-budget';
const src = n => example(S, n);
const SNAKE = readFileSync(join(ROOT, 'web/examples/snake.asm'), 'utf8');
const GRID = 0x7000, VARS = 0x7800, L0MAP = 0x04000, METAV = 0x09000;
const LIBS = {
  'field.asm': ['card', 'scrt', 'waitvb'],
  'ride.asm': ['card', 'scrt'],
  'trail.asm': ['card', 'scrt', 'vram', 'rand', 'incd'],
  'ex4-speed.asm': ['card', 'scrt', 'vram', 'rand', 'incd'],
  'ex7-smart.asm': ['card', 'scrt', 'vram', 'incd'],
};
const GAMES = ['trail.asm', 'ex4-speed.asm', 'ex7-smart.asm'].filter(n => existsSync(join(BOOK, 'examples', S, n)));

// A block of source: from the line starting `from` to the next blank line
const block = (s, from, to = '\n\n') => { const a = s.indexOf(from); assert.ok(a >= 0, from); return s.slice(a, s.indexOf(to, a)); };

// ---- measuring ----

// Call sites of an SCRT subroutine: [address of the SEP R4, address after the call]
function sites(e, name) {
  const L = e.listing, out = [];
  for (let i = 1; i < L.length; i++) if (L[i][2].includes(`.db HIGH(${name}), LOW(${name})`)) out.push([L[i - 1][0], L[i][0] + 2]);
  assert.ok(out.length, `no call of ${name}`);
  return out;
}
// Fast calls SEP Rn: [address, address + 1]
const fastSites = (e, reg) => e.listing.filter(l => new RegExp(`^\\S*\\s+SEP ${reg}\\b`).test(l[2])).map(l => [l[0], l[0] + 1]);
// The instruction times of the next call made at one of `ss`, the call included
function cost(e, ss, frames = 3000) {
  const set = new Map(ss.map(s => [s[0], s[1]]));
  const at = x => set.has(x.pc) && x.cpu.p === 3;
  assert.ok(at(e) || e.until(at, { frames }), 'the call never came');
  const after = set.get(e.pc), t0 = e.mc;
  e.step();
  assert.ok(e.until(x => x.pc === after && x.cpu.p === 3, { frames }));
  return (e.mc - t0) / 2;
}
// WAITVB's two loops, which the frame's work leaves out
const waitRange = e => [e.sym('WAITVB'), e.sym('WV2') + 4];

// ---- the grid and the picture ----

const cell = (e, r, c) => e.mem[GRID + 64 * r + c];
// Every cell's four map entries are the library's entries of the type the grid holds
function mapMatchesGrid(e, what) {
  const v = e.vram;
  for (let r = 0; r < 30; r++) for (let c = 0; c < 40; c++) {
    const t = cell(e, r, c), lib = METAV + t * 8, m = L0MAP + r * 320 + c * 4;
    for (let k = 0; k < 4; k++) {
      if (v[m + k] !== v[lib + k] || v[m + 160 + k] !== v[lib + 4 + k])
        assert.fail(`${what}: cell ${r},${c} (type ${t}) is not drawn as the grid says`);
    }
  }
}
// The field FIELD makes, with `extra` = { [row * 64 + col]: type }
function expectedGrid(extra = {}) {
  const g = new Uint8Array(30 * 64);
  for (let r = 0; r < 30; r++) for (let c = 0; c < 64; c++) {
    let t = 0;
    if (c < 40) t = r === 0 ? 7 : (r === 1 || r === 29 || c === 0 || c === 39) ? 1 : 0;
    g[r * 64 + c] = t;
  }
  for (const [k, t] of Object.entries(extra)) g[k] = t;
  return g;
}
const gridNow = e => e.mem.slice(GRID, GRID + 30 * 64);

// ---- TRAIL's rules, in JS ----

const STEP = [-64, 1, 64, -1];
function rand16(seed) {            // RAND: the new state, and D = its low byte
  let x = seed;
  x ^= (x << 7) & 0xFFFF; x ^= x >> 9; x ^= (x << 8) & 0xFFFF;
  return x;
}
// The state MOVE starts from, read from memory
function stateOf(e) {
  const v = o => e.mem[VARS + o], p = o => (v(o) << 8) | v(o + 1);
  return {
    qn: v(3), q0: v(4), q1: v(5), dir: v(7), head: p(8), cdir: v(13), chead: p(14),
    seed: 'SEED' in e.syms ? (e.mem[e.sym('SEED')] << 8) | e.mem[e.sym('SEED') + 1] : 0, grid: e.mem.slice(GRID, GRID + 0x800),
  };
}
const g = (s, a) => s.grid[a - GRID];
// The simple 1802: straight on while the cell ahead is floor, else left
// or right, to the one that is floor; a coin from RAND if both are
function thinkSimple(s) {
  let d = s.cdir, seed = s.seed;
  if (g(s, s.chead + STEP[d]) !== 0) {
    const L = (d + 3) & 3, R = (d + 1) & 3;
    if (g(s, s.chead + STEP[L]) !== 0) d = R;
    else if (g(s, s.chead + STEP[R]) !== 0) d = L;
    else { seed = rand16(seed); d = (seed & 1) ? R : L; }
  }
  return { cdir: d, seed };
}
// The smarter 1802 (exercise 7): of ahead, left and right, the one with
// the longest run of floor in a straight line (ties: ahead, then left)
function run(s, from, d) { let n = 0, a = from + STEP[d]; while (g(s, a) === 0) { n++; a += STEP[d]; } return n; }
function thinkSmart(s) {
  const d = s.cdir, cand = [d, (d + 3) & 3, (d + 1) & 3];
  let best = cand[0], bn = run(s, s.chead, best);
  for (const c of cand.slice(1)) { const n = run(s, s.chead, c); if (n > bn) { bn = n; best = c; } }
  return { cdir: best, seed: s.seed };
}
// One move, as MOVE should make it: the new grid, directions, heads and who crashed
function refMove(s, think) {
  let { qn, q0, q1, dir } = s;
  if (qn) { dir = q0; q0 = q1; qn--; }
  const pn = s.head + STEP[dir];
  const { cdir, seed } = think(s);
  const cn = s.chead + STEP[cdir];
  let crash = 0;
  if (g(s, pn)) crash |= 1;
  if (g(s, cn)) crash |= 2;
  assert.notEqual(pn, cn, 'both cycles into one cell');
  const grid = s.grid.slice();
  const put = (a, t) => { grid[a - GRID] = t; };
  let head = s.head, chead = s.chead;
  if (crash & 1) put(head, 6); else { put(head, 2); put(pn, 4); head = pn; }
  if (crash & 2) put(chead, 6); else { put(chead, 3); put(cn, 5); chead = cn; }
  return { qn, dir, cdir, seed, head, chead, crash, grid };
}

// A player for the tests: never reverses, and of the ways open takes the
// one with the most floor reachable (flood fill), straight on if tied
function botDir(e) {
  const s = stateOf(e), d = s.qn ? [s.q0, s.q1][s.qn - 1] : s.dir;
  const area = a => {
    const seen = new Set([a]), todo = [a];
    while (todo.length && seen.size < 400) {
      const x = todo.pop();
      for (const st of STEP) { const y = x + st; if (!seen.has(y) && g(s, y) === 0) { seen.add(y); todo.push(y); } }
    }
    return seen.size;
  };
  let best = d, bn = -1;
  for (const c of [d, (d + 3) & 3, (d + 1) & 3]) {
    const a = s.head + STEP[c];
    const n = g(s, a) === 0 ? area(a) : -1;
    if (n > bn) { bn = n; best = c; }
  }
  return best;
}
const KEY_OF = [9, 6, 1, 4];        // direction -> key

// Drive a game program instruction by instruction: at every MOVE check
// the result against refMove and the map against the grid, let `steer`
// press keys after each move, and record every frame's work (WAITVB's
// loops left out). Stops when OVER is reached, or with `finish` when
// the frame that reached OVER has done its work (the next WAITVB), that
// frame's work then the last in `works`; returns what happened.
function playRound(e, { think = thinkSimple, steer = null, frames = 3000, labels = [], finish = false } = {}) {
  const watch = new Map(labels.map(n => [e.sym(n), n]));
  const hits = [];
  let hit = new Set();
  const MOVE = e.sym('MOVE'), OVER = e.sym('OVER');
  const after = sites(e, 'MOVE')[0][1];
  const [wa, wb] = waitRange(e);
  const works = [];
  let f = e.frames, t0 = e.mc, waiting = 0, before = null, moves = 0, crash = null;
  const end = e.frames + frames;
  while (e.frames < end) {
    const pc = e.pc;
    if (pc === OVER && e.cpu.p === 3) { crash = e.d; break; }
    if (pc === MOVE && e.cpu.p === 3) before = stateOf(e);
    if (pc === after && e.cpu.p === 3 && before) {
      const want = refMove(before, think), now = stateOf(e);
      assert.equal(e.d, want.crash, `move ${moves + 1}: who crashed`);
      assert.equal(now.dir, want.dir, `move ${moves + 1}: your direction`);
      assert.equal(now.cdir, want.cdir, `move ${moves + 1}: the 1802's direction`);
      assert.equal(now.seed, want.seed, `move ${moves + 1}: RAND`);
      assert.equal(now.qn, want.qn);
      assert.deepEqual(now.grid, want.grid, `move ${moves + 1}: the grid`);
      if (!(want.crash & 1)) assert.equal(now.head, want.head);
      if (!(want.crash & 2)) assert.equal(now.chead, want.chead);
      mapMatchesGrid(e, `move ${moves + 1}`);
      moves++; before = null;
      if (steer && !want.crash) steer(e, moves);
    }
    if (watch.has(pc)) hit.add(watch.get(pc));
    if (pc === MOVE && e.cpu.p === 3 && e.mem[VARS + 3]) hit.add('turn');
    const c = e.step();
    if (pc >= wa && pc < wb) waiting += c;
    if (e.frames !== f) { works.push((e.mc - t0 - waiting) / 2); hits.push(hit); hit = new Set(); f = e.frames; t0 = e.mc; waiting = 0; }
  }
  assert.notEqual(crash, null, 'the round never ended');
  if (finish) {
    hit.add('OVER');
    for (;;) {
      const pc = e.pc;
      if (pc === wa && e.cpu.p === 3) break;
      const c = e.step();
      if (pc >= wa && pc < wb) waiting += c;
      assert.equal(e.frames, f, 'OVER ran into the next frame');
    }
    works.push((e.mc - t0 - waiting) / 2); hits.push(hit); hit = new Set();
  }
  return { crash, moves, works, hits, last: hit };
}
// The bot as a steer function: press the key of the way it wants, if new
function botSteer(e) {
  const s = stateOf(e), want = botDir(e), cur = s.qn ? [s.q0, s.q1][s.qn - 1] : s.dir;
  if (want !== cur) {
    const k = KEY_OF[want], b = e.io.byte;
    assert.ok(!((b & 15) === k && (b >> 4) === k), 'the bot would press a key the keypad cannot show');
    e.key(k);
  }
}
const text = (e, r, c, n) => e.screenText(r, c, n).replace(/\0/g, ' ');
const scores = e => [text(e, 0, 6, 2), text(e, 0, 75, 2)];
const message = e => text(e, 14, 28, 24);
// Start a round from the WAIT loop: IN held until the program takes it
// (WT2, after any new field), then let go
function startRound(e) {
  e.holdIN(true);
  assert.ok(e.untilPC('WT2', { frames: 120 }));
  e.holdIN(false);
}

// =====================================================================

test('every example assembles, fits in 32K, copies its shared routines exactly, leaves Q off', () => {
  assert.deepEqual(examples(S), Object.keys(LIBS).sort());
  for (const [n, libs] of Object.entries(LIBS)) {
    const s = src(n);
    build(s);
    for (const l of libs) assertLib(s, l);
    const e = elf(s);
    e.run({ frames: 120 });
    assert.equal(e.outside, 0, n);
    assert.equal(e.term, '', n);
    assert.equal(e.q, 0, n);
  }
});

test('the routines taken from snake.asm are copied from it unchanged', () => {
  for (const n of ['ride.asm', ...GAMES]) {
    for (const start of ['; Wait for the start of the next vertical blank; count frames',
      '; Wait while the blitter runs', '; Did the keypad byte change?', '; Was IN pressed since last time?'])
      assert.ok(src(n).includes(block(SNAKE, start)), `${n}: ${start}`);
    assert.ok(src(n).includes(block(SNAKE, 'DTAB:', 'KEYTAB:')), n);
  }
  for (const n of GAMES) assert.ok(src(n).includes(block(SNAKE, '; R9 = the cell next to R9 in direction D.')), n);
  // DRAWC and its BLK from chapter 16's cells.asm
  const cells = example('ch16-blitter', 'cells.asm');
  const drawc = cells.slice(cells.indexOf('; DRAWC:'), cells.indexOf('        SEP R5\n', cells.indexOf('; DRAWC:')) + 14);
  for (const n of ['field.asm', 'ride.asm']) assert.ok(src(n).includes(drawc), n);
  const blk = cells.split('\n').find(l => l.startsWith('BLK:'));
  for (const n of ['field.asm', 'ride.asm', ...GAMES]) assert.ok(src(n).split('\n').includes(blk), n);
  // the WREGS that lib/wregs.asm says is SNAKE's
  assert.ok(SNAKE.includes(block(src('field.asm'), 'WREGS:  SEX RA', '\n; WAITVB')));
});

test('the field\'s routines and tables are the same in every program that has them', () => {
  const f = src('field.asm');
  const shared = ['; CLEAR:', '; FIELD:', '; DRAWC:', 'BLK:', 'INITREGS:'];
  for (const n of ['ride.asm', ...GAMES]) {
    for (const b of ['; FIELD:', 'BLK:', 'INITREGS:']) assert.ok(src(n).includes(block(f, b)), `${n}: ${b}`);
    assert.ok(src(n).includes(block(f, '; WREGS:', '\n; WAITVB')), `${n}: WREGS`);
    assert.ok(src(n).includes(f.slice(f.indexOf('BLK:'))), `${n}: the data`);
  }
  for (const b of shared) assert.ok(src('ride.asm').includes(block(f, b)), b);
  assert.ok(src('ride.asm').includes(block(f, '; DRAWALL:')));
  for (const n of GAMES) assert.ok(src(n).includes(block(f, '; CLEAR:')), n);
  // TURN in ride and the games is SNAKE's without the pause
  const turn = block(src('ride.asm'), '; TURN:');
  for (const n of GAMES) assert.ok(src(n).includes(turn), n);
  const snakeTurn = block(SNAKE, '; A key typed in play');
  const i = snakeTurn.indexOf('        BZ TU9\n') + 15, j = snakeTurn.indexOf('        LDI V_QN                ; the last direction');
  const withoutPause = snakeTurn.slice(snakeTurn.indexOf('TURN:'), i) + snakeTurn.slice(j);
  assert.equal(turn.slice(turn.indexOf('\nTURN:') + 1), withoutPause);
  // DRAWP is DRAWG's front and DRAWC's body
  const p = block(src('trail.asm'), '; DRAWP:');
  const front = block(src('ride.asm'), '; DRAWG:').split('\n').slice(2, 18).join('\n');
  assert.ok(p.includes(front));
  const body = block(f, '; DRAWC:').split('\n').slice(4, -1).join('\n').replace(/DC1/g, 'DP1');
  assert.ok(p.includes(body));
  for (const n of GAMES.slice(1)) assert.ok(src(n).includes(p), n);
});

test('the tables sit where the code that reads them assumes', () => {
  for (const n of ['ride.asm', ...GAMES]) {
    const e = elf(src(n));
    assert.equal(e.sym('DTAB') >> 8, (e.sym('DTAB') + 7) >> 8, `${n}: DTAB in one page (NEXTP adds without a carry)`);
  }
  for (const n of GAMES) {
    const e = elf(src(n));
    for (const m of ['M_START', 'M_YOU', 'M_CPU', 'M_DRAW']) assert.equal(e.sym(m) >> 8, e.sym('M_NONE') >> 8, `${n}: ${m}`);
  }
});

// ---- field.asm ----

test('field.asm: the grid, the picture drawn from it, the layers and the palette', () => {
  const e = elf(src('field.asm'));
  assert.ok(e.untilIdle({ frames: 100 }));
  e.run({ frames: 2 });
  assert.deepEqual(gridNow(e), expectedGrid());
  mapMatchesGrid(e, 'field.asm');
  // the library: 8 types of 4 map entries; type 0 all zero
  assert.deepEqual(Array.from(e.vram.subarray(METAV, METAV + 8)), [0, 0, 0, 0, 0, 0, 0, 0]);
  assert.deepEqual(Array.from(e.vram.subarray(METAV + 8, METAV + 16)), [1, 0x10, 1, 0x14, 1, 0x18, 1, 0x1C]);
  // the text map is all 0: nothing of layer 1 shows
  assert.ok(e.vram.subarray(0, 4800).every(b => b === 0));
  assert.equal(e.active(0x30), 0x07);                // tiles, 2 bpp
  assert.equal(e.active(0x40), 0x32);                // text, transparent
  assert.equal(e.active(0x3D), 0x40);
  // a wall pixel's color comes from bank 1 at 0x44-0x47; the floor's dot from 0x41
  const px = e.pixel(16 * 5 + 1, 16 + 1), want = [0xA8, 0xB0, 0xC4];
  assert.deepEqual(px, want);
  assert.deepEqual(e.pixel(16 * 5, 16 * 5), [0x26, 0x3A, 0x60]);
  assert.deepEqual(e.pixel(16 * 5 + 3, 16 * 5 + 3), [0x06, 0x0A, 0x16]);
  assert.deepEqual(e.pixel(100, 5), [0, 0, 0]);    // the bar
});

test('field.asm: the costs the page quotes', () => {
  let e = elf(src('field.asm'));
  assert.ok(e.untilIdle({ frames: 100 }));
  assert.equal(e.it, 59296);
  assert.equal(Math.round(e.it / FRAME_IT * 10) / 10, 31.8);
  e = elf(src('field.asm'));
  assert.equal(cost(e, sites(e, 'WREGS')), 992);
  assert.equal(cost(e, sites(e, 'CLEAR')), 384);
  assert.equal(cost(e, sites(e, 'FIELD')), 33581);
  assert.equal(cost(e, sites(e, 'DRAWALL')), 24315);
  // DRAWC with its call, every time; 174 cells are not floor
  e = elf(src('field.asm'));
  for (let i = 0; i < 10; i++) assert.equal(cost(e, sites(e, 'DRAWC')), 89);
  assert.equal(expectedGrid().filter(t => t).length, 174);
  // DRAWALL = 1,200 cells looked at + 174 DRAWCs
  assert.equal(24315 - 174 * 89, 8829);
});

// ---- ride.asm ----

test('ride.asm: left alone it rides 33 cells and crashes into the right wall; IN rides again', () => {
  const e = elf(src('ride.asm'));
  const MOVE = e.sym('MOVE'), after = sites(e, 'MOVE')[0][1];
  let n = 0;
  for (;;) {
    assert.ok(e.untilPC(after, { frames: 200 }));
    n++;
    if (e.d) break;
    assert.equal(cell(e, 15, 5 + n), 4);
    assert.equal(cell(e, 15, 5 + n - 1), 2);
    assert.equal(e.hex, n);
    mapMatchesGrid(e, `ride move ${n}`);
    e.step();
  }
  assert.equal(n, 34);
  assert.equal(e.hex, 0x21);
  assert.equal(cell(e, 15, 38), 6);                  // the crash, next to the wall
  mapMatchesGrid(e, 'the crash');
  e.run({ frames: 30 });
  assert.equal(e.hex, 0x21);                         // stopped
  e.pressIN();
  assert.ok(e.untilPC('PLAY', { frames: 60 }));
  assert.equal(e.hex, 0);
  assert.deepEqual(gridNow(e), expectedGrid({ [15 * 64 + 5]: 4 }));
  mapMatchesGrid(e, 'a new ride');
});

test('ride.asm: 9 and 4 pressed within one move both happen, in order (the turn queue)', () => {
  const e = elf(src('ride.asm'));
  const after = sites(e, 'MOVE')[0][1];
  assert.ok(e.untilPC(after, { frames: 200 })); e.step();   // move 1: (15, 6)
  e.key(9); e.run({ frames: 2 }); e.key(4); e.run({ frames: 1 });   // both before move 2
  assert.equal(e.mem[VARS + 3], 2);                          // two turns wait
  assert.ok(e.untilPC(after)); e.step();
  assert.equal(cell(e, 14, 6), 4);                           // up
  assert.ok(e.untilPC(after)); e.step();
  assert.equal(cell(e, 14, 5), 4);                           // then left
  // a turn back on itself is dropped: heading left, 6 (right) does nothing
  e.key(6);
  assert.ok(e.untilPC(after)); e.step();
  assert.equal(cell(e, 14, 4), 4);
  // without the queue (one turn waiting at most) the 4 is lost
  const one = elf(src('ride.asm').replace('        XRI 2\n        BZ TU9                  ; queue full', '        XRI 1\n        BZ TU9                  ; queue full'));
  assert.ok(one.untilPC(after, { frames: 200 })); one.step();
  one.key(9); one.run({ frames: 2 }); one.key(4);
  assert.ok(one.untilPC(after)); one.step();
  assert.ok(one.untilPC(after)); one.step();
  assert.equal(cell(one, 13, 6), 4);                         // up, and up again
});

test('ride.asm: frame costs, and DRAWG and STEP with their calls', () => {
  const e = elf(src('ride.asm'));
  e.run({ frames: 60 });
  const [a, b] = waitRange(e);
  const w = e.work({ waitFrom: a, waitTo: b, frames: 60 });
  assert.deepEqual([...new Set(w)].sort((x, y) => x - y), [88, 499.5]);
  assert.equal(w.filter(x => x === 499.5).length, 10);
  const f = elf(src('ride.asm'));
  assert.equal(cost(f, sites(f, 'MOVE')), 408.5);
  assert.equal(cost(f, sites(f, 'DRAWG')), 140);
  assert.equal(cost(f, sites(f, 'STEP')), 50);
  assert.equal(499.5 - 88, 411.5);
});

// ---- trail.asm ----

test('trail.asm: the title, then left alone you ride into the right wall and the 1802 wins', () => {
  const e = elf(src('trail.asm'));
  e.run({ frames: 60 });
  assert.equal(text(e, 0, 0, 80).trimEnd(), '  YOU 00                             TRAIL                            1802 00');
  assert.equal(message(e), '    PRESS IN TO RIDE    ');
  assert.equal(e.hex, 0x00);
  assert.deepEqual(gridNow(e), expectedGrid({ [10 * 64 + 5]: 4, [20 * 64 + 34]: 5 }));
  mapMatchesGrid(e, 'the first field');
  startRound(e);
  const r = playRound(e, { labels: ['RAND'], finish: true });
  assert.equal(r.crash, 1);
  assert.equal(r.moves, 34);
  // the frame that ends it: the 34th move (a coin for the 1802) and OVER
  assert.equal(r.works.at(-1), 1185.5);
  assert.ok(r.hits.at(-1).has('RAND'));
  e.run({ frames: 10 });
  assert.deepEqual(scores(e), ['00', '01']);
  assert.equal(message(e), 'THE 1802 WINS - PRESS IN');
  assert.equal(e.hex, 0x01);
  assert.equal(cell(e, 10, 38), 6);
});

test('trail.asm: both crash on one move: a draw, and nobody scores', () => {
  // the bot plays round 1; the 1802 crashes on move 264, and you then
  // turn up (9) into your own trail at the same move
  const e = elf(src('trail.asm'));
  e.run({ frames: 60 });
  startRound(e);
  const r = playRound(e, { steer: (x, n) => { if (n < 263) botSteer(x); else if (n === 263) x.key(9); } });
  assert.equal(r.crash, 3);
  assert.equal(r.moves, 264);
  e.run({ frames: 10 });
  assert.deepEqual(scores(e), ['00', '00']);
  assert.equal(message(e), '   A DRAW - PRESS IN    ');
  assert.equal(e.hex, 0x00);
  // with no turn at the end, the same round is yours
  const f = elf(src('trail.asm'));
  f.run({ frames: 60 });
  startRound(f);
  const r2 = playRound(f, { steer: botSteer });
  assert.equal(r2.crash, 2);
  assert.equal(r2.moves, 264);
});

// Rounds against the bot: the rules every move, the scores, the field
// renewed, and the frame budget
function botMatch(name, rounds, think, labels = []) {
  const e = elf(src(name));
  e.run({ frames: 60 });
  const res = [], works = [], hits = [];
  let you = 0, cpu = 0;
  for (let i = 0; i < rounds; i++) {
    startRound(e);
    if (i > 0) { assert.deepEqual(gridNow(e), expectedGrid({ [10 * 64 + 5]: 4, [20 * 64 + 34]: 5 })); mapMatchesGrid(e, 'a new field'); }
    const r = playRound(e, { think, steer: botSteer, labels, finish: true });
    if (r.crash === 2) you++; else if (r.crash === 1) cpu++;
    res.push(r); works.push(...r.works); hits.push(...r.hits);   // the last: the frame that ends the round
    e.run({ frames: 10 });
    const d2 = n => String(n % 100).padStart(2, '0');
    assert.deepEqual(scores(e), [d2(you), d2(cpu)]);
    assert.equal(e.hex, ((you % 10) << 4) | (cpu % 10));
    assert.equal(message(e), r.crash === 3 ? '   A DRAW - PRESS IN    ' : r.crash === 2 ? '   YOU WIN - PRESS IN   ' : 'THE 1802 WINS - PRESS IN');
  }
  return { e, res, works, hits, you, cpu };
}

test('trail.asm: ten rounds against the test\'s player; every move by the rules, every frame in budget', () => {
  const { res, works, hits, you, cpu } = botMatch('trail.asm', 10, thinkSimple, ['MOVE', 'RAND']);
  assert.deepEqual([you, cpu], [9, 1]);
  assert.equal(res.reduce((a, r) => a + r.moves, 0), 2347);
  assert.ok(Math.max(...works) < FRAME_IT);
  assert.equal(Math.max(...works), 1109.5);
  assert.ok(FRAME_IT - Math.max(...works) > 750);
  // the worst frames end a round (the move and OVER); then come moves in
  // which the 1802 tosses a coin; a turn of yours costs 13 more than a
  // move straight on
  const kinds = new Set(works.map((w, i) => w + ' ' + [...hits[i]].sort().join('+')));
  assert.equal(Math.max(...works.filter((w, i) => hits[i].has('OVER'))), 1109.5);
  assert.equal(Math.max(...works.filter((w, i) => !hits[i].has('OVER'))), 1018);
  assert.ok(kinds.has('1018 MOVE+RAND'));
  assert.ok(kinds.has('745 MOVE') && kinds.has('758 MOVE+turn'));
  assert.deepEqual([...kinds].filter(k => k.endsWith(' MOVE+turn')), ['758 MOVE+turn']);
  assert.deepEqual([...kinds].filter(k => k.includes('RAND')).sort(), ['1017 MOVE+RAND', '1018 MOVE+RAND']);
  for (const k of kinds) if (!k.includes('RAND') && !k.includes('OVER')) assert.ok(+k.split(' ')[0] < 1000, k);
});

test('trail.asm: the costs the page quotes', () => {
  // quiet frames and move frames, both cycles going straight
  let e = elf(src('trail.asm'));
  e.run({ frames: 60 });
  startRound(e);
  e.run({ frames: 1 });
  const [a, b] = waitRange(e);
  const w = e.work({ waitFrom: a, waitTo: b, frames: 30 });
  assert.equal(w[0], 630);                                   // the message taken away
  assert.deepEqual([...new Set(w.slice(1))].sort((x, y) => x - y), [92, 745]);
  // the parts
  e = elf(src('trail.asm'));
  assert.equal(cost(e, sites(e, 'NEWRND')), 56248);
  assert.equal(Math.round(56248 / FRAME_IT * 10) / 10, 30.1);
  e = elf(src('trail.asm'));
  e.run({ frames: 60 });
  startRound(e);
  assert.equal(cost(e, sites(e, 'STATUS1')), 538);          // the message, 24 characters
  for (let i = 0; i < 4; i++) assert.equal(cost(e, fastSites(e, 'R1')), 77);
  assert.equal(cost(e, fastSites(e, 'R0')), 20);
  assert.equal(cost(e, sites(e, 'MOVE')), 650);
  assert.equal(cost(e, sites(e, 'THINK')), 106);
  assert.equal(cost(e, sites(e, 'ADV')), 220);
  // a score field: 2 characters on row 0
  e = elf(src('trail.asm'));
  e.run({ frames: 60 });
  startRound(e);
  playRound(e);
  assert.equal(cost(e, sites(e, 'STATUS1')), 177);
  // savings of the fast calls
  assert.equal(140 - 77, 63);
  assert.equal(50 - 20, 30);
});

test('trail.asm: a turn the 1802 makes costs RAND and three looks', () => {
  // the first round left alone: the 1802 turns at column 1 on its 34th move
  const e = elf(src('trail.asm'));
  e.run({ frames: 60 });
  startRound(e);
  const think = sites(e, 'THINK');
  const costs = [];
  for (let i = 0; i < 34; i++) costs.push(cost(e, think));
  assert.deepEqual([...new Set(costs)], [106, 379]);
  assert.equal(costs.indexOf(379), 33);
});


test('the numbers the page derives from the measurements', () => {
  const pct = v => Math.round(v / FRAME_IT * 1000) / 10;
  assert.deepEqual([92, 630, 745, 1018].map(pct), [4.9, 33.8, 39.9, 54.5]);
  assert.equal(Math.round(56248 / FRAME_IT * 100), 3014);
  assert.deepEqual([1018, 1109.5].map(pct), [54.5, 59.5]);
  assert.equal(1866 - 1109.5, 756.5);
  assert.equal(1185.5 + 715, 1900.5);
  assert.ok(1185.5 + 715 > FRAME_IT);
  assert.equal(4 * 63 + 2 * 30, 312);
  assert.equal(Math.round(FRAME_IT / 312), 6);                  // a sixth of a frame
  assert.equal(Math.round(33581 / 56248 * 5), 3);               // three fifths
  assert.equal(Math.round(499.5 / FRAME_IT * 100), 27);         // a little over a quarter
  assert.equal(Math.round(59.94 / 6), 10);                      // ten cells a second
  assert.equal(2 * 33, 66);
  assert.equal(177 + 538, 715);
  // TRAIL ends below 0x0AB1; 22 variables; V_DIRTY at 0x7813
  const t = build(src('trail.asm'));
  assert.equal(Math.max(...t.out.keys()) + 1, 0x0AB1);
  const e = elf(src('trail.asm'));
  assert.equal(e.sym('V_USED') + 1, 22);
  assert.equal(VARS + e.sym('V_DIRTY'), 0x7813);
  assert.equal(e.sym('V_FRAME'), 0);
  // SNAKE's WAITVB is lib's with five instructions more; its BWAIT is lib's with 0x40
  const lw = example('ch17-budget', 'field.asm');
  const libWait = block(lw, '; WAITVB:').split('\n').filter(l => /^(?!;)\S*\s+[A-Z]/.test(l)).length;
  const snWait = block(SNAKE, '; Wait for the start of the next vertical blank').split('\n').filter(l => /^(?!;)\S*\s+[A-Z]/.test(l)).length;
  assert.equal(snWait - libWait, 5);
  assert.equal(block(SNAKE, '; Wait while the blitter runs').split('\n').slice(1).join('\n'),
    block(lw, '; BWAIT:').split('\n').slice(1).join('\n').replace('ANI BUSY', 'ANI 0x40'));
  // SNAKE's five dirty fields
  assert.ok(SNAKE.includes('(V_DIRTY: 1 score, 2 length,\n; 4 level, 8 high score, 16 the message)'));
});

test('trail.asm: after a crash the score and the message are drawn on the next two frames, one each', () => {
  const e = elf(src('trail.asm'));
  e.run({ frames: 60 });
  startRound(e);
  e.run({ frames: 2 });
  // the message has gone: its row shows the field through transparent spaces
  assert.deepEqual(e.pixel(28 * 8 + 3, 14 * 16 + 3), [0x06, 0x0A, 0x16]);
  playRound(e);
  assert.ok(e.untilPC('WAIT'));
  assert.equal(e.mem[VARS + 19], 2 | 4);
  e.run({ frames: 1 }); assert.ok(e.untilPC('WT1'));
  assert.equal(e.mem[VARS + 19], 4);
  assert.equal(text(e, 0, 75, 2), '01');
  assert.equal(message(e), '                        ');
  e.run({ frames: 1 }); assert.ok(e.untilPC('WT1'));
  assert.equal(e.mem[VARS + 19], 0);
  assert.equal(message(e), 'THE 1802 WINS - PRESS IN');
  // the box is opaque blue (palette entry 4) behind the letters
  assert.deepEqual(e.pixel(28 * 8, 14 * 16), [0, 0, 0xEE]);
});

test('exercise 5: from row 20, column 33 both cycles can enter one cell, and TRAIL draws one where there are two', () => {
  const s = src('trail.asm').replace('CSTART  = GRID + 20 * 64 + 34', 'CSTART  = GRID + 20 * 64 + 33');
  const e = elf(s);
  e.run({ frames: 60 });
  startRound(e);
  const after = sites(e, 'MOVE')[0][1];
  for (let n = 1; n <= 19; n++) {
    assert.ok(e.untilPC(after, { frames: 200 }));
    assert.equal(e.d, 0, `move ${n}`);
    e.step();
    if (n === 9) e.key(1);
  }
  const v = o => e.mem[VARS + o];
  assert.equal((v(8) << 8) | v(9), GRID + 20 * 64 + 14);        // your head
  assert.equal((v(14) << 8) | v(15), GRID + 20 * 64 + 14);      // and the 1802's
  assert.equal(cell(e, 20, 14), 5);                              // one cycle shown
});

// ---- exercises ----

test('exercise 1: the arithmetic of a move frame', () => {
  assert.equal(745 - 92, 653);
  assert.equal(650 - 106 - 2 * 220, 104);
  assert.equal(2 * 2 * 77, 308);
});

test('ex4-speed.asm: 8 frames a move in round 1, one fewer each round, never under 3', () => {
  const e = elf(src('ex4-speed.asm'));
  e.run({ frames: 60 });
  const gaps = [];
  for (let i = 0; i < 7; i++) {
    startRound(e);
    const MOVE = e.sym('MOVE');
    assert.ok(e.untilPC(MOVE)); e.step();
    const f0 = e.frames;
    assert.ok(e.untilPC(MOVE)); e.step();
    gaps.push(e.frames - f0);
    playRound(e, { steer: botSteer });
    e.run({ frames: 10 });
  }
  assert.deepEqual(gaps, [8, 7, 6, 5, 4, 3, 3]);
});

test('ex7-smart.asm: the 1802 takes the longest run of floor; it thinks between moves, and every frame fits', () => {
  const { e, works, hits, you, cpu } = botMatch('ex7-smart.asm', 10, thinkSmart, ['MOVE', 'LOOK']);
  // a LOOK never shares a frame with a move, and each move has its three
  assert.ok(!hits.some(h => h.has('MOVE') && h.has('LOOK')));
  let looks = 0;
  for (const h of hits) { if (h.has('LOOK')) looks++; if (h.has('MOVE')) { assert.equal(looks, 3); looks = 0; } }
  assert.ok(Math.max(...works) < FRAME_IT);
  assert.equal(Math.max(...works), 1164);
  assert.deepEqual([you, cpu], [0, 10]);
  // LOOK costs 149 + 27 n for a run of n cells: the three of round 1's
  // first move (33 ahead, 8 to the left, 18 to the right)
  const f = elf(src('ex7-smart.asm'));
  f.run({ frames: 60 });
  startRound(f);
  const look = sites(f, 'LOOK');
  for (const n of [33, 8, 18]) assert.equal(cost(f, look), 149 + 27 * n);
  assert.deepEqual(f.peek(VARS + 22, 3), [33, 8, 18]);
  assert.equal(cost(f, sites(f, 'THINK')), 168);
  // the longest run there can be is 37 cells; three runs at most 63
  assert.equal(149 + 27 * 37, 1148);
  assert.equal(3 * 149 + 27 * 63, 2148);
});

test('the page\'s listings are the example files', { skip: !existsSync(join(BOOK, 'out', S + '.html')) }, () => {
  assert.ok(checkListings(S) >= 8);
});
