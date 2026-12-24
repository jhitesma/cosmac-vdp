// VAULTS (web/examples/vaults.asm) on the model's AVI ELF II at 1.79 MHz,
// against a reference of its rules written here from the rule list in the
// program's header (as tools/vaults.py's solver is): every room played to the
// stairs with the solver's solution through the keypad, the game's grid in RAM
// (the explorer, blocks, holes, doors) and the card's map and sprite after every
// move, the moves against the par, undo and the room again restoring exactly
// what was, random keys move by move against the reference, choosing a room on
// the title, and the demo through every room with no frame of it late.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { elfGame, lateFrames, root } from './elfgame.js';

const W = 16, H = 14, DIRS = [-16, -1, 1, 16], KEYS = [9, 4, 6, 1];
const FLOOR = 0, WALL = 1, HOLE = 2, ROUGH = 3, PLATE = 4, DOOR = 5, STAIRS = 6;
const GRID = 0x7000, L0MAP = 0x00000, L1BMP = 0x20000, SPRV = 0x34000, UNDO_DEPTH = 64;

// ---- the rooms, from the rows the generator writes into the program's comments
function rooms() {
  const src = readFileSync(join(root, 'web', 'examples', 'vaults.asm'), 'utf8').split('\n');
  const out = [];
  for (let i = 0; i < src.length; i++) {
    const m = src[i].match(/^; room (\d+): (.*), par (\d+)$/);
    if (!m) continue;
    const rows = [];
    for (let j = i + 1; src[j].startsWith(';   '); j++) rows.push(src[j].slice(4));
    out.push({ n: +m[1], name: m[2], par: +m[3], rows });
  }
  return out;
}
const ROOMS = rooms();

// ---- the reference: the rules as the header of vaults.asm gives them
class Ref {
  constructor(rows) {
    const h = rows.length, w = Math.max(...rows.map(r => r.length));
    const r0 = 1 + ((H - 2 - h) >> 1), c0 = (W - w) >> 1;
    this.T = new Array(W * H).fill(WALL);
    this.pair = new Map();
    const B = new Set(), Hs = new Set();
    rows.forEach((line, r) => [...line.padEnd(w)].forEach((ch, c) => {
      const p = (r0 + r) * W + c0 + c;
      const t = { '#': WALL, ' ': WALL, '.': FLOOR, '@': FLOOR, '*': FLOOR, O: HOLE, ',': ROUGH, '>': STAIRS }[ch];
      if ('123'.includes(ch)) { this.T[p] = PLATE; this.pair.set(p, +ch - 1); }
      else if ('abc'.includes(ch)) { this.T[p] = DOOR; this.pair.set(p, ch.charCodeAt(0) - 97); }
      else { assert.ok(t !== undefined, ch); this.T[p] = t; }
      if (ch === '@') this.E0 = p;
      if (ch === '*') B.add(p);
      if (ch === 'O') Hs.add(p);
    }));
    this.B0 = B; this.H0 = Hs;
    this.plates = [...this.pair.keys()].filter(p => this.T[p] === PLATE);
    this.doors = [...this.pair.keys()].filter(p => this.T[p] === DOOR);
    this.reset();
  }
  reset() { this.E = this.E0; this.B = new Set(this.B0); this.H = new Set(this.H0); this.hist = []; this.moves = 0; this.face = 3; }
  state() { return { E: this.E, B: [...this.B].sort((a, b) => a - b), H: [...this.H].sort((a, b) => a - b) }; }
  doorOpen(d, occ) {
    if (occ.has(d)) return true;
    return this.plates.some(p => this.pair.get(p) === this.pair.get(d) && occ.has(p));
  }
  // the move key k makes (applied), or null when nothing can move
  move(k) {
    const d = DIRS[k], n = this.E + d;
    let mv;
    if (this.B.has(n)) {                       // a shove: the block lifted, the explorer stays
      const occ = new Set([...this.B].filter(b => b !== n)); occ.add(this.E);
      let pos = n, filled = false;
      for (;;) {
        const nx = pos + d, t = this.T[nx];
        if (t === WALL || occ.has(nx) || (t === DOOR && !this.doorOpen(nx, occ))) break;
        pos = nx;
        if (this.H.has(pos)) { filled = true; break; }
        if (t === ROUGH) break;
      }
      if (pos === n) return null;
      this.B.delete(n);
      if (filled) this.H.delete(pos); else this.B.add(pos);
      mv = { kind: 'B', from: n, to: pos, filled };
    } else {                                   // a slide: the explorer lifted
      const occ = this.B;
      let pos = this.E;
      for (;;) {
        const nx = pos + d, t = this.T[nx];
        if (t === WALL || this.B.has(nx) || this.H.has(nx) || (t === DOOR && !this.doorOpen(nx, occ))) break;
        pos = nx;
        if (t === ROUGH) break;
      }
      if (pos === this.E) return null;
      mv = { kind: 'E', from: this.E, to: pos };
      this.E = pos;
    }
    this.hist.push({ ...mv, face: this.face });
    if (this.hist.length > UNDO_DEPTH) this.hist.shift();
    this.face = k;
    this.moves++;
    return mv;
  }
  undo() {
    const mv = this.hist.pop();
    if (!mv) return false;
    if (mv.kind === 'E') this.E = mv.from;
    else {
      if (mv.filled) this.H.add(mv.to); else this.B.delete(mv.to);
      this.B.add(mv.from);
    }
    this.face = mv.face;
    this.moves--;
    return true;
  }
  won() { return this.T[this.E] === STAIRS; }
  // the grid byte the game should hold for cell p
  cell(p) {
    let t = this.T[p];
    if (t === HOLE && !this.H.has(p)) t = FLOOR;
    let v = t;
    if (this.B.has(p)) v |= 0x40;
    if (t === DOOR) { const occ = new Set(this.B); occ.add(this.E); if (this.doorOpen(p, occ)) v |= 0x80; }
    return v;
  }
}

// a way to the stairs longer than par (a depth-first search of the reference)
function longer(rows, par) {
  const go = (keys, depth) => {
    const r = new Ref(rows);
    for (const k of keys) if (!r.move(k)) return null;
    if (r.won()) return keys.length > par ? keys : null;
    if (depth === 0) return null;
    for (let k = 0; k < 4; k++) { const p = go([...keys, k], depth - 1); if (p) return p; }
    return null;
  };
  return go([], par + 3);
}

// ---- the game
function game() {
  const g = elfGame('vaults.asm'), S = g.syms, m = g.m;
  // every frame of play watched as lateFrames does: from leaving the wait for
  // vertical blank to entering it again, when both waits are called from play
  const inPlay = link => link >= S.PLAY && link < S.PLAYEND;
  let inW = false, f0 = null, prevIn = false;
  g.late = 0; g.watched = 0; g.worst = 0;
  const step = m.step.bind(m);
  m.step = () => {
    if (m.cpu.p === 3 && m.cpu.r[3] === S.WAITVB && !inW) {
      inW = true;
      const isIn = inPlay(m.cpu.r[6]);
      if (f0 !== null && isIn && prevIn) { g.watched++; if (m.vdp.frames > f0) g.late++; }
      prevIn = isIn;
    }
    step();
    if (inW && m.cpu.p === 5) { inW = false; f0 = m.vdp.frames; }
  };
  const byte = a => g.out.get(a) ?? 0;
  g.at = label => m.cpu.p === 3 && m.cpu.r[3] === S[label];
  // a key on the keypad as the Elf II wires it (keytest on the user's Elf,
  // 2026-12-24: 9 6 6 read 69 96 66): the new key on D0-D3, the one before
  // on D4-D7. A key pressed a third time running changes nothing, so the
  // tests never press one the Elf would not show.
  g.key = k => { g.io.byte = ((g.io.byte << 4) | k) & 0xFF; };
  g.press = k => {
    assert.notEqual(((g.io.byte << 4) | k) & 0xFF, g.io.byte, `key ${k} a third time running: the Elf would not see it`);
    g.key(k);
  };
  // a direction as a player gives it: its key, or 5 (the last way again)
  // when that key was the last one pressed
  g.go = (d, label) => g.play((g.io.byte & 15) === KEYS[d] ? 5 : KEYS[d], label);
  // a key or IN at the top of the play loop, then until it is back there
  g.play = (k, label = 'a key') => {
    assert.ok(g.until(() => g.at('PLAY'), 300), `${label}: at play`);
    if (k === 'IN') { g.io.held = true; m.step(); }
    else g.press(k);
    m.step();
    assert.ok(g.until(() => g.at('PLAY'), 600), `${label}: back at play`);
    if (k === 'IN') { g.io.held = false; g.frames(1); assert.ok(g.until(() => g.at('PLAY'), 300)); }
  };
  g.leave = () => {
    assert.ok(g.until(() => g.at('PLAY'), 300));
    g.press(15);
    assert.ok(g.until(() => g.at('TLOOP'), 600), 'F: the title');
  };
  g.toRoom = i => {
    assert.ok(g.until(() => g.at('TLOOP'), 1200), 'the title');
    m.mem[S.VARS + S.V_MAXR] = ROOMS.length - 1;
    m.mem[S.VARS + S.V_ROOM] = i;
    g.pressIN();
    assert.ok(g.until(() => g.at('PLAY'), 600), `room ${i + 1}`);
  };
  // a text row of the map: tile t is character t + 31
  g.row = (r, c = 0, n = 40) => {
    let s = '';
    for (let i = 0; i < n; i++) {
      const a = L0MAP + r * 80 + (c + i) * 2, t = (m.vdp.vram[a] | m.vdp.vram[a + 1] << 8) & 1023;
      s += t >= 1 && t <= 64 ? String.fromCharCode(t + 31) : t === 0 ? ' ' : '#';
    }
    return s;
  };
  g.moves = () => g.v('V_MOVH') << 8 | g.v('V_MOVL');
  // the room's metacells in the program
  g.base = (i, ref) => {
    const a = byte(S.ROOMTAB + 2 * i) << 8 | byte(S.ROOMTAB + 2 * i + 1);
    const off = 17 + 3 + ref.B0.size + 1 + 2 * ref.plates.length + 1 + 2 * ref.doors.length;
    const ns = byte(a + off);
    return { a, sol: Array.from({ length: ns }, (_, k) => byte(a + off + 1 + k)), base: a + off + 1 + ns };
  };
  // the grid, the map and the explorer's sprite against the reference
  g.check = (i, ref, label) => {
    for (let p = 0; p < W * H; p++)
      assert.equal(m.mem[GRID + p], ref.cell(p), `${label}: grid cell ${p} (${p >> 4}, ${p & 15})`);
    assert.equal(g.v('V_E'), ref.E, `${label}: the explorer`);
    assert.equal(g.moves(), ref.moves, `${label}: moves`);
    const { base } = g.base(i, ref);
    for (let p = W; p < W * (H - 1); p++) {    // (rows 0 and 13 hold the text lines)
      let mc = byte(base + p);
      if (ref.T[p] === HOLE && !ref.H.has(p)) mc = byte(S.FILLT + mc);
      const v = ref.cell(p);
      if (v & 0x80) mc = byte(S.OPENT + mc);
      if (v & 0x40) mc = byte(S.BLOCKT + mc);
      const r = p >> 4, c = p & 15, at = L0MAP + (2 + 2 * r) * 80 + (4 + 2 * c) * 2;
      for (let k = 0; k < 4; k++) {
        const a = at + (k >> 1) * 80 + (k & 1) * 2, got = m.vdp.vram[a] | m.vdp.vram[a + 1] << 8;
        const want = byte(S.METAD + 8 * mc + 2 * k) | byte(S.METAD + 8 * mc + 2 * k + 1) << 8;
        assert.equal(got, want, `${label}: map at cell (${r}, ${c}) word ${k}`);
      }
    }
    if (!g.v('V_CLEAR')) {
      const r = ref.E >> 4, c = ref.E & 15, face = g.v('V_FACE');
      assert.equal(face, ref.face, `${label}: facing`);
      for (let y = 0; y < 16; y++) for (let x = 0; x < 16; x++) {
        const a = L1BMP + (16 + 16 * r + y) * 320 + 32 + 16 * c + x;
        assert.equal(m.vdp.vram[a], m.vdp.vram[SPRV + 256 * face + 16 * y + x], `${label}: the explorer's sprite`);
      }
    }
    const s = String(Math.min(ref.moves, 999)).padStart(3, '0');
    assert.equal(g.row(1, 27, 3), s, `${label}: moves on the status line`);
    assert.equal(g.io.hex, (+s[1] << 4) | +s[2], `${label}: the hex display`);
  };
  return g;
}

test('VAULTS: the rooms parse, and the program holds their solutions', () => {
  const g = game();
  assert.equal(ROOMS.length, g.syms.NROOMS);
  assert.ok(ROOMS.length >= 6);
  ROOMS.forEach((room, i) => {
    const ref = new Ref(room.rows), { sol } = g.base(i, ref);
    assert.equal(sol.length, room.par, `${room.name}: the solution is par long`);
    for (const [j, k] of sol.entries()) assert.ok(ref.move(k), `${room.name}: solution move ${j} moves`);
    assert.ok(ref.won(), `${room.name}: the solution reaches the stairs`);
  });
});

test('VAULTS: the title page', () => {
  const g = game();
  assert.ok(g.until(() => g.at('TLOOP'), 1200));
  g.frames(2);
  assert.equal(g.row(12).trim(), 'DOWN THROUGH THE VAULTS, ROOM BY ROOM');
  assert.equal(g.row(28).trim(), 'PRESS IN');
  assert.equal(g.row(23, 4, 19), `01 ${ROOMS[0].name.padEnd(16)}`);
  assert.equal(g.row(23, 29, 3), String(ROOMS[0].par).padStart(3, '0'));
  assert.equal(g.row(25, 4, 10), '          ', 'one room reached: nothing to choose');
  assert.equal(g.io.hex, 0x01, 'the hex display: the room');
  assert.deepEqual([g.m.vdp.active[0x30], g.m.vdp.active[0x40]], [0x0B, 0x2D], 'a 4 bpp tile map under an 8 bpp bitmap');
  assert.equal(g.io.qEdges, 0, 'Q never moved');
});

test('VAULTS: every room solved in par through the keypad, the game against the rules after every move', () => {
  const g = game(), S = g.syms;
  assert.ok(g.until(() => g.at('TLOOP'), 1200));
  g.pressIN();
  ROOMS.forEach((room, i) => {
    const ref = new Ref(room.rows), { sol } = g.base(i, ref);
    assert.ok(g.until(() => g.at('PLAY'), 600));
    assert.equal(g.v('V_ROOM'), i);
    assert.equal(g.row(1, 1, 19), `${String(i + 1).padStart(2, '0')} ${room.name.padEnd(16)}`);
    assert.equal(g.row(1, 36, 3), String(room.par).padStart(3, '0'));
    g.check(i, ref, `${room.name}: the start`);
    sol.forEach((k, j) => {
      ref.move(k);
      g.go(k, `${room.name} move ${j + 1}`);
      g.check(i, ref, `${room.name} move ${j + 1}`);
      assert.equal(g.v('V_CLEAR'), +ref.won(), `${room.name} move ${j + 1}: cleared?`);
    });
    assert.equal(g.moves(), room.par);
    assert.match(g.row(28), new RegExp(`CLEARED IN ${String(room.par).padStart(3, '0')} +MOVES +PERFECT!`));
    assert.ok(g.row(28).includes(i === ROOMS.length - 1 ? 'IN: END' : 'IN: ON'));
    if (i < ROOMS.length - 1) assert.equal(g.v('V_MAXR'), i + 1, 'the next room is reached');
    g.play((g.io.byte & 15) === 6 ? 4 : 6, 'a direction once cleared');
    assert.equal(g.v('V_E'), ref.E, 'does nothing');
    if (i < ROOMS.length - 1) g.play('IN', 'IN: on');
    else g.pressIN();
  });
  assert.ok(g.until(() => g.at('TLOOP'), 600), 'after the last room: the title');
  g.frames(2);
  assert.equal(g.row(1).trim(), 'EVERY VAULT IS OPEN. WELL DONE!');
  assert.equal(g.v('V_ALL'), 1);
  for (let i = 0; i < ROOMS.length; i++) assert.equal(g.m.mem[0x7330 + i], ROOMS[i].par, `room ${i + 1}: best = par`);
  assert.ok(g.watched > 1000, `frames of play watched: ${g.watched}`);
  assert.equal(g.late, 0, `${g.late} of ${g.watched} frames of play ran past vertical blank`);
  assert.equal(g.io.qEdges, 0, 'Q never moved');
});

test('VAULTS: undo (5 and IN) and the room again restore exactly what was', () => {
  const g = game(), S = g.syms;
  ROOMS.forEach((room, i) => {
    const ref = new Ref(room.rows), { sol } = g.base(i, ref);
    g.toRoom(i);
    const half = Math.max(2, sol.length >> 1), seen = [];
    for (let j = 0; j < half; j++) {
      ref.move(sol[j]);
      g.go(sol[j], `${room.name} move ${j + 1}`);
      seen.push(JSON.stringify(ref.state()));
    }
    for (let j = half - 1; j >= 1; j--) {
      ref.undo();
      g.play('IN', `${room.name}: undo to move ${j}`);
      g.check(i, ref, `${room.name}: undone to move ${j}`);
      assert.equal(JSON.stringify(ref.state()), seen[j - 1]);
    }
    for (let j = 1; j < sol.length; j++) { ref.move(sol[j]); g.go(sol[j], `${room.name}: again ${j + 1}`); }
    assert.equal(g.v('V_CLEAR'), 1, `${room.name}: cleared after the undo`);
    if (i === 0) {                             // over par: the par said
      g.play(0, 'the room again'); ref.reset();
      const path = longer(room.rows, room.par);
      assert.ok(path, 'a longer way to the stairs');
      for (const k of path) { ref.move(k); g.go(k, 'the longer way'); }
      assert.equal(g.v('V_CLEAR'), 1);
      g.check(i, ref, 'cleared over par');
      assert.match(g.row(28), new RegExp(`CLEARED IN ${String(path.length).padStart(3, '0')} +MOVES +PAR ${String(room.par).padStart(3, '0')}`));
    }
    if ((g.io.byte & 15) === 5) g.play(2, 'a spare key');
    g.play(5, 'undo the last move of a cleared room');
    ref.undo();
    assert.equal(g.v('V_CLEAR'), 0);
    g.check(i, ref, `${room.name}: the winning move undone`);
    assert.ok(g.row(28).includes('RESET'), 'the keys line again');
    g.play(0, 'the room again');
    ref.reset();
    g.check(i, ref, `${room.name}: started again`);
    g.play('IN', 'undo with nothing to undo');
    g.check(i, ref, `${room.name}: nothing undone`);
    g.play(5, 'again, with no way yet');
    g.check(i, ref, `${room.name}: nothing done`);
    g.leave();
  });
  assert.equal(g.late, 0, `${g.late} of ${g.watched} frames of play ran past vertical blank`);
});

test('VAULTS: random keys in every room, move by move against the reference', () => {
  const g = game();
  let seed = 12345;
  const rnd = n => { seed = (seed * 1103515245 + 12345) >>> 0; return (seed >>> 16) % n; };
  ROOMS.forEach((room, i) => {
    const ref = new Ref(room.rows);
    g.toRoom(i);
    let last = null;                           // the last way keyed: 5 does it again
    for (let j = 0; j < 70; j++) {
      const r = rnd(20), label = `${room.name}: random key ${j}`;
      if (r < 2) { ref.undo(); g.play('IN', label); }
      else if (r === 2 && (g.io.byte & 15) !== 5) { if (last !== null) ref.move(last); g.play(5, label); }
      else if (r === 3 && j > 40 && (g.io.byte & 15) !== 0) { ref.reset(); last = null; g.play(0, label); }
      else if (r === 4) {                      // keys that do nothing
        const spare = [2, 3, 7, 8, 10, 11, 14].filter(k => k !== (g.io.byte & 15));
        g.play(spare[rnd(spare.length)], label);
      } else {
        const k = rnd(4);
        ref.move(k);
        last = k;
        g.go(k, label);
      }
      g.check(i, ref, label);
      assert.equal(g.v('V_CLEAR'), +ref.won(), label);
      if (ref.won()) break;                    // (IN would go on to the next room)
    }
    g.leave();
  });
  assert.equal(g.late, 0, `${g.late} of ${g.watched} frames of play ran past vertical blank`);
});

test('VAULTS: C and D choose among the rooms reached', () => {
  const g = game();
  assert.ok(g.until(() => g.at('TLOOP'), 1200));
  g.m.mem[g.syms.VARS + g.syms.V_MAXR] = 2;
  const press = k => { g.key(k); g.frames(3); };
  press(13);
  assert.equal(g.v('V_ROOM'), 1, 'D: room 2');
  assert.equal(g.row(23, 4, 19), `02 ${ROOMS[1].name.padEnd(16)}`);
  assert.equal(g.row(25, 4, 10), 'C D CHOOSE');
  assert.equal(g.io.hex, 0x02);
  press(13);
  press(2);
  press(13);
  assert.equal(g.v('V_ROOM'), 2, 'D again: room 3');
  press(12);
  press(13);
  assert.equal(g.v('V_ROOM'), 2, 'not past the last reached');
  press(12);
  press(2);
  press(12);
  assert.equal(g.v('V_ROOM'), 0, 'C: back to room 1');
  press(12);
  assert.equal(g.v('V_ROOM'), 0, 'not before the first');
  g.pressIN();
  assert.ok(g.until(() => g.at('PLAY'), 600));
  assert.equal(g.row(1, 1, 2), '01');
});

test('VAULTS: left alone, the demo clears every room in par, no frame late (1.79 MHz)', () => {
  const g = game(), S = g.syms;
  assert.ok(g.until(() => g.v('V_DEMO') === 1 && g.at('PLAY'), 1500), 'the demo starts');
  assert.ok(g.row(28).includes('DEMO'));
  const cleared = [];
  let late = 0, counted = 0;
  while (cleared.length < ROOMS.length) {
    const room = g.v('V_ROOM');
    const r = lateFrames(g, 60, 'WAITVB', S.PLAY, S.PLAYEND, true);
    late += r.late; counted += r.counted;
    if (g.v('V_CLEAR') && !cleared.includes(room)) {
      assert.equal(g.moves(), ROOMS[room].par, `demo, room ${room + 1}: in par`);
      cleared.push(room);
    }
    assert.ok(g.v('V_DEMO') === 1 || cleared.length === ROOMS.length, 'still the demo');
    assert.ok(g.m.vdp.frames < 60 * 60 * 10, 'the demo takes under ten minutes');
  }
  assert.deepEqual(cleared, ROOMS.map((_, i) => i));
  assert.ok(counted > 500, `frames of play watched: ${counted}`);
  assert.equal(late, 0, `${late} of ${counted} frames ran past vertical blank`);
  assert.ok(g.until(() => g.at('TLOOP'), 600), 'then the title');
  g.key(3);
  assert.equal(g.io.qEdges, 0, 'Q never moved');
});
