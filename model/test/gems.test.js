// GEMS (web/examples/gems.asm) on the model's AVI ELF II at 1.79 MHz, against
// a match-three reference written here: every line the game marks, every point
// it scores (gems x cascade x level x 10), the board after each fall (survivors
// down, the new gems in the order queued), the card's tile map against the board,
// the moves it counts and the one it hints, a swap that makes no line going
// back, picking with the keypad the ELF II way, the levels, game over and the
// best score, and no frame late while gems fall or swap.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { elfGame, lateFrames } from './elfgame.js';

const BOARD = 0x7000, MARKS = 0x7040, INQ = 0x7100, NIN = 0x70D0;
const L1MAP = 0x04000, L0MAP = 0x08000, T0 = 10, C0 = 28;

// ---- the reference
function lines(b) {
  const m = new Array(64).fill(0);
  for (let r = 0; r < 8; r++) for (let c = 0; c < 8; c++) {
    const g = b[r * 8 + c];
    if (g & 0x80) continue;
    if (c < 6 && b[r * 8 + c + 1] === g && b[r * 8 + c + 2] === g) m[r * 8 + c] = m[r * 8 + c + 1] = m[r * 8 + c + 2] = 1;
    if (r < 6 && b[(r + 1) * 8 + c] === g && b[(r + 2) * 8 + c] === g) m[r * 8 + c] = m[(r + 1) * 8 + c] = m[(r + 2) * 8 + c] = 1;
  }
  return m;
}
function moves(b) {
  const out = [];
  for (let i = 0; i < 64; i++) for (const d of [1, 8]) {
    if ((d === 1 && i % 8 === 7) || (d === 8 && i >= 56) || b[i] === b[i + d]) continue;
    const t = b.slice(); [t[i], t[i + d]] = [t[i + d], t[i]];
    const m = lines(t);
    if (m[i] || m[i + d]) out.push([i, d]);
  }
  return out;
}
// the board after the marked gems go and the rest fall, new gems queued per column
function fallen(b, marks, queues) {
  const o = b.slice();
  for (let c = 0; c < 8; c++) {
    const keep = [];
    for (let r = 0; r < 8; r++) if (!marks[r * 8 + c]) keep.push(b[r * 8 + c]);
    const q = queues[c], col = [...q.slice().reverse(), ...keep];
    assert.equal(col.length, 8, `column ${c}: ${q.length} new for ${8 - keep.length} gone`);
    for (let r = 0; r < 8; r++) o[r * 8 + c] = col[r];
  }
  return o;
}

function game() {
  const g = elfGame('gems.asm'), S = g.syms, m = g.m;
  g.board = () => Array.from(m.mem.slice(BOARD, BOARD + 64));
  g.at = label => m.cpu.p === 3 && m.cpu.r[3] === S[label];
  g.score = () => +g.ltext(7, 4, 6);
  g.ltext = (row, col, n) => String.fromCharCode(...Array.from({ length: n }, (_, i) => m.vdp.vram[L0MAP + row * 160 + (col + i) * 2]));
  g.lattr = (row, col) => m.vdp.vram[L0MAP + row * 160 + col * 2 + 1];
  g.meta = i => Array.from({ length: 36 }, (_, k) => g.out.get(S.METAD + 72 * i + 2 * k) | g.out.get(S.METAD + 72 * i + 2 * k + 1) << 8);
  g.cellMap = i => {
    const r = i >> 3, c = i & 7, w = [];
    for (let y = 0; y < 6; y++) for (let x = 0; x < 6; x++) {
      const a = L1MAP + (T0 + 6 * r + y) * 160 + (C0 + 6 * c + x) * 2;
      w.push(m.vdp.vram[a] | m.vdp.vram[a + 1] << 8);
    }
    return w;
  };
  g.sameMap = (label, picked = -1) => {
    const b = g.board();
    for (let i = 0; i < 64; i++) {
      const want = b[i] & 0x80 ? g.meta(S.M_CLEAR) : g.meta(i === picked ? S.M_GLOW + b[i] : b[i]);
      assert.deepEqual(g.cellMap(i), want, `${label}: cell ${i} (gem ${b[i]}) on the map`);
    }
  };
  // run, checking every step of every resolve against the reference
  g.stats = { resolves: 0, cascades: 0, maxCasc: 0 };
  let pre = null, expect = null, score0 = null;
  g.run = (frames, stop = () => false) => {
    const end = m.vdp.frames + frames;
    while (m.vdp.frames < end) {
      if (m.cpu.p === 3) {
        const pc = m.cpu.r[3];
        if (pc === S.FINDM) {
          if (expect) { assert.deepEqual(g.board(), expect, 'the board after the fall'); g.sameMap('after the fall'); expect = null; }
          score0 = g.score();
        } else if (pc === S.REMOVE) {
          const b = g.board(), want = lines(b), got = Array.from(m.mem.slice(MARKS, MARKS + 64));
          assert.deepEqual(got, want, 'the marks are the lines');
          const n = want.reduce((a, x) => a + x, 0), casc = g.v('V_CASC'), lv = g.v('V_LEVEL') + 1;
          assert.equal(g.score() - score0, n * casc * lv * 10, `score: ${n} gems, cascade ${casc}, level ${lv}`);
          pre = { b, marks: want };
          g.stats.cascades++; g.stats.maxCasc = Math.max(g.stats.maxCasc, casc);
          if (casc === 1) g.stats.resolves++;
        } else if (pc === S.FALL && pre) {
          const queues = Array.from({ length: 8 }, (_, c) =>
            Array.from(m.mem.slice(INQ + 16 * c, INQ + 16 * c + m.mem[NIN + c])));
          expect = fallen(pre.b, pre.marks, queues); pre = null;
        }
      }
      m.step();
      if (stop()) return true;
    }
    return false;
  };
  g.toPlay = () => assert.ok(g.run(3000, () => g.at('PLAY')), 'reaches play');
  return g;
}

// pick (r, c) as a player would: with a gem picked, a neighbour's key swaps,
// so first keys at least two away from the pick and from the target
function pick(g, r, c) {
  const far = (...xs) => [0, 1, 2, 3, 4, 5, 6, 7].find(k => xs.every(x => x === 0xFF || Math.abs(k - x) >= 2));
  const y = far(g.v('V_SELC'), c), x = far(g.v('V_SELR'), r);
  for (const k of [8 + y, x, r, 8 + c]) { g.key(k); g.run(4); }
  assert.deepEqual([g.v('V_SELR'), g.v('V_SELC')], [r, c], `picked (${r}, ${c})`);
}

function settled(g, label) {
  const b = g.board();
  assert.ok(lines(b).every(x => !x), `${label}: no lines left`);
  const mv = moves(b);
  assert.equal(g.v('V_NMOVE'), Math.min(mv.length, 32), `${label}: moves counted`);
  assert.deepEqual([g.m.mem[0x7080], g.m.mem[0x7081]], mv[0], `${label}: the first move found`);
  const n = Math.min(mv.length, 32);
  assert.equal(g.io.hex, (Math.floor(n / 10) << 4) | n % 10, `${label}: the hex display shows the moves`);
  return mv;
}

test('GEMS: the deal (no lines, a move at least, falling in), the panel', () => {
  const g = game();
  g.toPlay();
  settled(g, 'dealt');
  g.sameMap('dealt');
  assert.equal(g.ltext(6, 2, 5), 'SCORE');
  assert.equal(g.ltext(18, 2, 20), '  PRESS IN TO PLAY  ');
  assert.equal(g.ltext(3, 30, 1) + g.ltext(3, 36, 1) + g.ltext(3, 72, 1), '89F', 'column labels 8-F');
  assert.equal(g.ltext(6, 26, 1) + g.ltext(27, 26, 1), '07', 'row labels 0-7');
  assert.equal(g.lattr(5, 28) & 0xF0, 0x10, 'the squares: two colours');
  assert.equal(g.lattr(5, 34) & 0xF0, 0x20);
  assert.equal(g.io.qEdges, 0, 'Q never moved');
});

test('GEMS: a game: picking with the keypad, a swap, the lines, a hint, a swap that goes back', () => {
  const g = game(), S = g.syms;
  g.toPlay();
  g.io.held = true; g.run(5); g.io.held = false;
  assert.ok(g.run(3000, () => g.at('PLAY') && g.v('V_DEMO') === 0), 'IN: a game of my own');
  let mv = settled(g, 'new game');
  assert.equal(g.score(), 0);
  // pick: column, then row (the byte changes each time)
  const [i, d] = mv[0], r = i >> 3, c = i & 7;
  g.key(8 + c); g.run(4);
  assert.equal(g.v('V_SELC'), c);
  assert.equal(g.lattr(3, 30 + 6 * c) & 15, 5, 'the column label lights');
  pick(g, r, c);
  assert.equal(g.lattr(6 + 3 * r, 26) & 15, 5, 'the row label lights');
  assert.equal(g.lattr(6 + 3 * ((r + 4) % 8), 26) & 15, 4, 'the others do not');
  g.sameMap('picked', i);
  // the swap
  g.key(d === 1 ? 8 + c + 1 : r + 1);
  assert.ok(g.run(3000, () => g.at('PLAY')), 'the move plays out');
  assert.ok(g.stats.resolves === 1 && g.score() > 0, `scored ${g.score()}`);
  assert.deepEqual([g.v('V_SELR'), g.v('V_SELC')], [0xFF, 0xFF], 'nothing picked after a swap');
  mv = settled(g, 'after the move');
  g.sameMap('after the move');
  // a hint: IN picks the first move's gem
  g.io.held = true; g.run(4); g.io.held = false; g.run(4);
  assert.deepEqual([g.v('V_SELR'), g.v('V_SELC')], [mv[0][0] >> 3, mv[0][0] & 7], 'IN: the hint picks a move');
  g.sameMap('the hint', mv[0][0]);
  // a swap that makes no line goes back
  const b = g.board(), ok = new Set(mv.map(([a, dd]) => `${a},${dd}`));
  let bad = null;
  for (let a = 0; a < 63 && !bad; a++) if (a % 8 < 7 && b[a] !== b[a + 1] && !ok.has(`${a},1`)) bad = a;
  const s0 = g.score();
  pick(g, bad >> 3, bad & 7);
  g.key(8 + (bad & 7) + 1);
  assert.ok(g.run(600, () => g.at('PLAY')));
  assert.deepEqual(g.board(), b, 'no line: swapped back');
  assert.equal(g.score(), s0, 'no points');
  g.sameMap('swapped back');
  assert.equal(g.io.qEdges, 0, 'Q never moved');
});

test('GEMS: the demo plays: cascades, a level, every resolve against the reference', () => {
  const g = game(), S = g.syms;
  g.toPlay();
  const tint0 = Array.from(g.m.vdp.pal.slice(225 * 3, 227 * 3));
  assert.ok(g.run(9000, () => g.v('V_LEVEL') >= 1 && g.at('PLAY')), `a level is cleared (${g.stats.resolves} moves)`);
  assert.ok(g.stats.resolves >= 8, `moves played: ${g.stats.resolves}`);
  assert.ok(g.stats.maxCasc >= 2, `a cascade came (deepest ${g.stats.maxCasc})`);
  assert.equal(g.ltext(10, 10, 2), '02', 'level 02');
  assert.notDeepEqual(Array.from(g.m.vdp.pal.slice(225 * 3, 227 * 3)), tint0, 'the board changes colour');
  assert.equal(g.ltext(18, 2, 11), '  LEVEL UP!');
  assert.ok(g.run(200, () => g.ltext(18, 2, 18) === '  PRESS IN TO PLAY'), 'then the usual line again');
  settled(g, 'level 2');
  g.sameMap('level 2');
  assert.equal(g.io.qEdges, 0, 'Q never moved');
});

test('GEMS: no moves left: game over, the best score, IN plays again', () => {
  const g = game(), S = g.syms;
  g.toPlay();
  g.io.held = true; g.run(5); g.io.held = false;
  assert.ok(g.run(3000, () => g.at('PLAY') && g.v('V_DEMO') === 0));
  const [i, d] = settled(g, 'start')[0], r = i >> 3, c = i & 7;
  pick(g, r, c);
  g.key(d === 1 ? 8 + c + 1 : r + 1);
  // once the move has played, a board with no moves (checked here first)
  const dead = Array.from({ length: 64 }, (_, k) => [0, 1, 2, 3][((k >> 3) * 2 + (k & 7)) % 4]);
  assert.equal(moves(dead).length, 0); assert.ok(lines(dead).every(x => !x));
  assert.ok(g.run(3000, () => g.at('SCAN') && g.m.cpu.r[6] > S.PL8 - 4 && g.m.cpu.r[6] < S.PL8 + 8), 'the scan after the move');
  const score = g.score();
  assert.ok(score > 0);
  g.m.mem.set(dead, BOARD);
  assert.ok(g.run(60, () => g.v('V_OVER') === 1), 'game over');
  g.run(10);
  assert.equal(g.ltext(18, 2, 17), '  NO MORE MOVES: ');
  assert.equal(+g.ltext(14, 4, 6), score, 'the best score');
  g.run(40);
  g.io.held = true; g.run(5); g.io.held = false;
  assert.ok(g.run(3000, () => g.at('PLAY') && g.v('V_OVER') === 0), 'IN: a new game');
  assert.equal(g.score(), 0);
  assert.equal(+g.ltext(14, 4, 6), score, 'the best score stays');
});

test('GEMS: no frame late while gems fall or swap (1.79 MHz)', () => {
  const g = game(), S = g.syms;
  const fall = lateFrames(g, 2500, 'WAITVB', S.FALL, S.FALL + 8, true);
  assert.ok(fall.counted > 300, `falling frames watched: ${fall.counted}`);
  assert.equal(fall.late, 0, `${fall.late} of ${fall.counted} falling frames late`);
  const swap = lateFrames(g, 2500, 'WAITVB', S.SW1, S.SW1 + 8, true);
  assert.ok(swap.counted > 30, `swap frames watched: ${swap.counted}`);
  assert.equal(swap.late, 0, `${swap.late} of ${swap.counted} swap frames late`);
});
