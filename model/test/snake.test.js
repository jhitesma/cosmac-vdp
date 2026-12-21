// SNAKE (web/examples/snake.asm) on the model's AVI ELF II at 1.79 MHz: the
// title page, a game steered with the keypad the ELF II way (a change of the
// byte INP 4 reads is a key), pause, eating and growing, the score and the hex
// display, death and the high score, the computer's demo through the levels,
// and after every move the card's tile map against the game's grid, piece by
// piece (tail, body, corners, head). No frame of play may run past the next
// vertical blank.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { elfGame, lateFrames } from './elfgame.js';

const GRID = 0x7000, L1MAP = 0x04000;
const DR = [-1, 0, 1, 0], DC = [0, 1, 0, -1];
const KEY = [9, 6, 1, 4];                       // up right down left on the keypad's cross
const CORNERS = [[0, 1], [1, 2], [2, 3], [3, 0]];   // edges joined (top right bottom left)

function game() {
  const g = elfGame('snake.asm');
  const S = g.syms;
  g.cell = (r, c) => g.m.mem[GRID + r * 64 + c];
  g.ptr = name => (g.v(name + 'H') << 8) | g.v(name + 'L');
  g.rc = p => [(p - GRID) >> 6, (p - GRID) & 63];
  g.head = () => g.rc(g.ptr('V_HEAD'));
  g.atPlay = () => g.m.cpu.p === 3 && g.m.cpu.r[3] === S.PLAY;
  g.status = () => g.text(L1MAP, 0, 0, 80);
  // the map words of metacell (group, type), from the program's table
  g.meta = (grp, t) => [0, 1, 2, 3].map(i => {
    const a = S.METAD + (grp * 32 + t) * 8 + i * 2;
    return g.out.get(a) | g.out.get(a + 1) << 8;
  });
  g.mapAt = (r, c) => [0, 2, 160, 162].map(o => {
    const a = L1MAP + r * 320 + c * 4 + o;
    return g.m.vdp.vram[a] | g.m.vdp.vram[a + 1] << 8;
  });
  // the next move done, at the top of the play loop
  g.move = () => {
    const h = g.ptr('V_HEAD');
    assert.ok(g.until(() => g.ptr('V_HEAD') !== h || g.v('V_PAUSE')), 'the snake moves');
    assert.ok(g.until(() => g.atPlay() || g.m.cpu.r[3] === S.DEATH || g.m.cpu.r[3] === S.NEXTLV), 'back to play');
  };
  return g;
}

// What every cell of the field should show, from the grid: [group, type],
// or a list of the two a head may show (shut, or open for an apple put down
// in front of it since it moved)
function expected(g) {
  const S = g.syms, want = new Map();
  for (let r = 1; r < 30; r++) for (let c = 0; c < 40; c++) {
    const v = g.cell(r, c);
    if (v & 0x80) continue;
    want.set(`${r},${c}`, v === 0 ? [4, 0] : v === 0x40 ? [4, S.G_WALL] : v === 0x20 ? [4, S.G_APPLE]
      : v === 0x21 ? [4, S.G_GOLD] : null);
  }
  // the snake, tail to head
  let p = g.ptr('V_TAIL'), prev = null, n = 0;
  const headP = g.ptr('V_HEAD');
  for (;;) {
    const [r, c] = g.rc(p), v = g.m.mem[p], d = v & 3, grp = (v >> 2) & 3;
    assert.ok(v & 0x80, `snake cell (${r},${c}) holds ${v.toString(16)}`);
    let t;
    if (p === headP) {
      const [ar, ac] = [r + DR[d], c + DC[d]], food = (g.cell(ar, ac) & 0xE0) === 0x20;
      want.set(`${r},${c}`, food ? [[grp, S.T_HEAD + d], [grp, S.T_OPEN + d]] : [grp, S.T_HEAD + d]);
      break;
    }
    if (prev === null) t = S.T_TAIL + d;
    else if (prev === d) t = d % 2 ? S.T_BODYH : S.T_BODYV;
    else {
      const e = [(prev + 2) % 4, d].sort().join();
      t = S.T_CORNER + CORNERS.findIndex(k => [...k].sort().join() === e);
    }
    want.set(`${r},${c}`, [grp, t]);
    prev = d; p += DR[d] * 64 + DC[d]; n++;
    assert.ok(n < 1200, 'the snake ends at its head');
  }
  return { want, length: n + 1 };
}

function sameMap(g, label) {
  const { want, length } = expected(g);
  for (const [k, w] of want) {
    const [r, c] = k.split(',').map(Number), got = g.mapAt(r, c);
    const opts = Array.isArray(w[0]) ? w : [w];
    assert.ok(w !== null, `${label}: cell (${r},${c}) holds ${g.cell(r, c).toString(16)}`);
    assert.ok(opts.some(([grp, t]) => g.meta(grp, t).every((x, i) => x === got[i])),
      `${label}: cell (${r},${c}) shows ${got.map(x => x.toString(16))}, wanted group/type ${JSON.stringify(opts)}`);
  }
  return length;
}

// the key for one step toward (r, c), not back on itself, onto a free cell
function steer(g, [r, c]) {
  const [hr, hc] = g.head(), d = g.v('V_DIR');
  const want = [];
  if (r < hr) want.push(0); if (r > hr) want.push(2);
  if (c > hc) want.push(1); if (c < hc) want.push(3);
  want.push(d, (d + 1) % 4, (d + 3) % 4);
  for (const k of want) {
    if (k === (d + 2) % 4) continue;
    const v = g.cell(hr + DR[k], hc + DC[k]);
    if (v === 0 || (v & 0xE0) === 0x20) return k;
  }
  return d;
}

function toPlay(g) {
  g.frames(60);
  g.pressIN();
  assert.ok(g.until(() => g.atPlay(), 400), 'IN: a game starts');
}

test('SNAKE: the title page (logo, texts, the drifting floor)', () => {
  const g = game(), S = g.syms;
  g.frames(260);
  assert.equal(g.v('V_LOGO'), S.NLOGO, 'the logo is drawn, a ball at a time');
  for (let i = 0; i < S.NLOGO; i++) {
    const a = S.LOGOTAB + 3 * i, [r, c, bank] = [0, 1, 2].map(k => g.out.get(a + k));
    assert.deepEqual(g.mapAt(r, c), g.meta(bank, S.T_BALL), `logo ball ${i} at (${r},${c})`);
  }
  assert.equal(g.text(L1MAP, 26, 32, 16), 'HIGH SCORE 00000');
  assert.equal(g.text(L1MAP, 44, 32, 16), 'PRESS IN TO PLAY');
  assert.equal(g.text(L1MAP, 36, 26, 28), '4 LEFT    5 PAUSE    6 RIGHT');
  const sx = g.m.vdp.active[0x39];
  g.frames(1);
  assert.notEqual(g.m.vdp.active[0x39], sx, 'layer 0 scrolls');
  assert.deepEqual([g.m.vdp.active[0x30], g.m.vdp.active[0x40]], [0x0B, 0x2B], 'two 4 bpp tile layers, layer 1 transparent');
  assert.equal(g.io.qEdges, 0, 'Q never moved');
});

test('SNAKE: a game steered with the keypad: turns, the queue, pause, eating, death', () => {
  const g = game(), S = g.syms;
  toPlay(g);
  assert.deepEqual(g.head(), [27, 5], 'the snake starts at (27, 5)');
  assert.equal(sameMap(g, 'start'), 3, 'three long');
  assert.ok(g.status().includes('SCORE 00000') && g.status().includes('LENGTH 003'), g.status());
  g.move();
  assert.deepEqual(g.head(), [27, 6], 'going right');
  g.key(9); g.move();
  assert.deepEqual(g.head(), [26, 6], '9: up');
  sameMap(g, 'a corner');
  g.key(1); g.move();
  assert.deepEqual(g.head(), [25, 6], '1 while going up: not back on itself');
  g.key(9); g.move();
  assert.deepEqual(g.head(), [24, 6], '9 again (the byte still changes: 19 -> 99): up');
  g.key(6); g.frames(2); g.key(1);              // two turns inside one move: both kept
  g.move(); assert.deepEqual(g.head(), [24, 7], 'queued: right');
  g.move(); assert.deepEqual(g.head(), [25, 7], 'queued: then down');
  sameMap(g, 'after the queue');
  g.key(5);
  assert.ok(g.until(() => g.status().includes('PAUSED'), 30), 'key 5: PAUSED in the status bar');
  const h = g.head();
  g.frames(60);
  assert.deepEqual(g.head(), h, 'paused: still');
  g.key(4);                                      // a turn while paused is not kept
  g.frames(2);
  g.key(5);
  assert.ok(g.until(() => !g.status().includes('PAUSED'), 30), 'key 5 again: on');
  g.move();
  assert.equal(g.v('V_DIR'), 2, 'still going down');

  // to the apple
  const apple = () => { for (let r = 2; r < 29; r++) for (let c = 1; c < 39; c++) if (g.cell(r, c) === 0x20) return [r, c]; };
  const a = apple();
  assert.ok(a, 'an apple is out');
  for (let i = 0; i < 200 && g.cell(...a) === 0x20; i++) {
    const k = steer(g, a);
    if (k !== g.v('V_DIR')) g.key(KEY[k]);
    g.move();
    sameMap(g, `toward the apple, move ${i}`);
  }
  assert.notEqual(g.cell(...a), 0x20, 'eaten');
  assert.ok(g.until(() => g.status().includes('SCORE 00010'), 10), `score 10: ${g.status()}`);
  assert.equal(g.io.hex, 0x01, 'hex display: hundreds and tens of the score');
  for (let i = 0; i < 3; i++) {
    const k = steer(g, [14, 20]);
    if (k !== g.v('V_DIR')) g.key(KEY[k]);
    g.move();
  }
  assert.equal(sameMap(g, 'grown'), 6, 'three segments longer');
  assert.ok(g.until(() => g.status().includes('LENGTH 006'), 10), g.status());
  let apples = 0;
  for (let r = 1; r < 30; r++) for (let c = 0; c < 40; c++) if (g.cell(r, c) === 0x20) apples++;
  assert.equal(apples, 1, 'a new apple');

  // into the top wall
  const dir = g.v('V_DIR');
  if (dir !== 0) g.key(dir === 2 ? 6 : 9);
  if (dir === 2) { g.move(); g.key(9); }
  assert.ok(g.until(() => g.m.cpu.r[3] === S.DEATH, 2000), 'into the wall: dead');
  const [hr, hc] = g.head(), d = g.v('V_DIR'), grp = (g.cell(hr, hc) >> 2) & 3;
  assert.equal(hr + DR[d], 1, 'stopped at the top wall');
  assert.deepEqual(g.mapAt(hr, hc), g.meta(grp, S.T_DEAD + d), 'eyes crossed');
  g.frames(70);
  assert.equal(g.text(L1MAP, 28, 30, 20), '     GAME  OVER     ');
  assert.ok(g.status().includes('HISCORE 00010'), `a new high score: ${g.status()}`);
  const pal = g.m.vdp.pal;
  assert.deepEqual(Array.from(pal.slice(16 * 3 + 6, 16 * 3 + 9)), [0x40, 0x10, 0x10], 'the snake is dark red');
  g.frames(40);
  g.pressIN();
  assert.ok(g.until(() => g.v('V_TITLE') === 1, 100), 'IN: the title page');
  g.frames(200);
  assert.equal(g.text(L1MAP, 26, 32, 16), 'HIGH SCORE 00010');
  assert.equal(g.io.qEdges, 0, 'Q never moved');
});

test('SNAKE: the demo plays through the levels, the map right after every move', () => {
  const g = game(), S = g.syms;
  assert.ok(g.until(() => g.v('V_DEMO') === 1 && g.atPlay(), 1200), 'left alone, the demo starts');
  assert.ok(g.status().includes('DEMO'), g.status());
  let moves = 0, gold = false, levels = new Set();
  while (g.v('V_LEVEL') < 2 && moves < 3000) {
    g.move();
    if (!g.atPlay()) {
      if (g.m.cpu.r[3] === S.DEATH) break;
      assert.ok(g.until(() => g.atPlay(), 600), 'the next level');
      levels.add(g.v('V_LEVEL'));
    }
    sameMap(g, `demo move ${moves}`);
    for (let r = 2; r < 29 && !gold; r++) for (let c = 1; c < 39; c++) if (g.cell(r, c) === 0x21) gold = true;
    moves++;
  }
  assert.ok(g.v('V_LEVEL') >= 2, `the demo reaches level 3 (${moves} moves, level ${g.v('V_LEVEL') + 1})`);
  assert.ok(gold, 'a golden apple came');
  let walls = 0;
  for (let r = 2; r < 29; r++) for (let c = 1; c < 39; c++) if (g.cell(r, c) === 0x40) walls++;
  assert.ok(walls > 30, `level 3 has walls inside (${walls})`);
  g.key(3);
  assert.ok(g.until(() => g.v('V_TITLE') === 1, 100), 'a key: back to the title');
  assert.equal(g.io.qEdges, 0, 'Q never moved');
});

test('SNAKE: no frame of play runs late (1.79 MHz), the demo included', () => {
  const g = game(), S = g.syms;
  assert.ok(g.until(() => g.v('V_DEMO') === 1 && g.atPlay(), 1200));
  const { late, counted } = lateFrames(g, 3000, 'WAITVB', S.PLAY, S.MOVE);
  assert.ok(counted > 2000, `frames of play watched: ${counted}`);
  assert.equal(late, 0, `${late} of ${counted} frames ran past vertical blank`);
});
