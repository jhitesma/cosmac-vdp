// ARTILLERY (web/examples/artillery.asm) on the model's AVI ELF II at 1.79 MHz,
// against a reference written here: every shot's launch (speeds from cosines
// and sines computed here), every frame of its flight (gravity, the wind, what
// it hits), every crater (the ground's new heights, the sky copied back into
// the world, bare earth on top), the damage and the falls, the keys (A / B
// and digits, the angle at most 90, IN fires), the two modes, the rounds and
// the tally, and no frame late in flight.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { elfGame, lateFrames } from './elfgame.js';

const HT = 0x7000;
const COS = Array.from({ length: 91 }, (_, a) => Math.min(255, Math.round(256 * Math.cos(a * Math.PI / 180))));
const SIN = Array.from({ length: 91 }, (_, a) => Math.min(255, Math.round(256 * Math.sin(a * Math.PI / 180))));
const CR = Array.from({ length: 25 }, (_, k) => Math.round(Math.sqrt(144 - (k - 12) ** 2)));
const s24 = v => (v << 8) >> 8, s16 = v => (v << 16) >> 16;

function game() {
  const g = elfGame('artillery.asm'), S = g.syms, m = g.m;
  const A = k => S.VARS + S[k];
  g.at = l => m.cpu.p === 3 && m.cpu.r[3] === S[l];
  g.ht = () => Array.from(m.mem.slice(HT, HT + 320));
  g.tanks = () => [0, 1].map(k => ({ x: m.mem[A('V_TX0H') + 3 * k] << 8 | m.mem[A('V_TX0L') + 3 * k], y: m.mem[A('V_TY0') + 3 * k] }));
  g.shell = () => ({
    x: s24(m.mem[A('V_SX2')] << 16 | m.mem[A('V_SX1')] << 8 | m.mem[A('V_SX0')]),
    y: s24(m.mem[A('V_SY2')] << 16 | m.mem[A('V_SY1')] << 8 | m.mem[A('V_SY0')]),
    vx: s16(m.mem[A('V_SVXH')] << 8 | m.mem[A('V_SVXL')]), vy: s16(m.mem[A('V_SVYH')] << 8 | m.mem[A('V_SVYL')]),
    steps: g.v('V_STEPS'), hit: g.v('V_HIT') });
  g.text = (row, col, n) => String.fromCharCode(...Array.from({ length: n }, (_, i) => m.vdp.vram[0x39000 + row * 160 + (col + i) * 2]));
  g.stats = { steps: 0, launches: 0, craters: 0, damages: 0, settles: 0, hits: 0 };
  let pre = null, launch = null, carve = null, dmg = null, set = null;
  const afterStep = S.FY2 + 3;
  g.run = (frames, stop = () => false) => {
    const end = m.vdp.frames + frames;
    while (m.vdp.frames < end) {
      if (m.cpu.p === 3) {
        const pc = m.cpu.r[3];
        if (pc === S.LAUNCH) {
          const t = g.v('V_TURN');
          launch = { t, ang: m.mem[A('V_ANG0') + 2 * t], pow: m.mem[A('V_POW0') + 2 * t], tank: g.tanks()[t] };
        } else if (pc === S.FY1 && launch) {
          const { t, ang, pow, tank } = launch, sp = 10 * pow, sh = g.shell();
          const vx = (sp * COS[ang]) >> 8, vy = (sp * SIN[ang]) >> 8;
          assert.deepEqual([sh.x, sh.y, sh.vx, sh.vy], [(tank.x + 8) * 256 + 0x80, (tank.y - 1) * 256 + 0x80, t ? -vx : vx, -vy],
            `launch: angle ${ang}, power ${pow}`);
          launch = null; g.stats.launches++;
        } else if (pc === S.STEP) pre = { ...g.shell(), wind: s16(g.v('V_WIND') << 8) >> 8, ht: null };
        else if (pc === afterStep && pre) {
          assert.deepEqual(g.shell(), flight(pre, g), `flight, step ${pre.steps + 1}`); pre = null; g.stats.steps++;
          if (g.v('V_HIT') >= 3) g.stats.hits++;
        }
        else if (pc === S.CARVE) carve = { ht: g.ht(), x: m.cpu.r[8], y: g.v('V_T2'), world: m.vdp.vram.slice(0x13000, 0x13000 + 76800) };
        else if (pc === S.DAMAGE && carve) { craterCheck(g, carve); carve = null; g.stats.craters++;
          dmg = { hp: [g.v('V_HP0'), g.v('V_HP1')], tanks: g.tanks(), x: m.cpu.r[8], y: g.v('V_T2'), hit: g.v('V_HIT') }; }
        else if (pc === S.SETTLE && dmg) { assert.deepEqual([g.v('V_HP0'), g.v('V_HP1')], damage(dmg), 'damage'); dmg = null; g.stats.damages++;
          set = { hp: [g.v('V_HP0'), g.v('V_HP1')], tanks: g.tanks(), ht: g.ht() }; }
        else if (pc === S.REDRAW && set) { const want = settle(set);
          assert.deepEqual([g.tanks().map(t => t.y), [g.v('V_HP0'), g.v('V_HP1')]], want, 'the tanks settle'); set = null; g.stats.settles++; }
      }
      m.step();
      if (stop()) return true;
    }
    return false;
  };
  return g;
}

function flight(s, g) {
  let { x, y, vx, vy, steps, wind } = s;
  vy = s16(vy + 11); steps = (steps + 1) & 0xFF;
  if (steps & 1) vx = s16(vx + wind);
  x = s24(x + vx); y = s24(y + vy);
  const px = x >> 8, py = y >> 8;
  let hit = 0;
  const tanks = g.tanks(), ht = g.ht();
  if (px < 0 || px >= 320) hit = 2;
  else if (py < 0) hit = steps === 250 ? 2 : 0;
  else if (py >= 240) hit = 1;
  else {
    const k = tanks.findIndex(t => px - t.x >= 0 && px - t.x < 16 && py - t.y >= 0 && py - t.y < 10);
    hit = k >= 0 ? 3 + k : py >= ht[px] ? 1 : 0;
  }
  return { x, y, vx, vy, steps, hit };
}

function craterCheck(g, { ht, x, y, world }) {
  const want = ht.slice();
  for (let k = 0; k < 25; k++) {
    const c = x - 12 + k;
    if (c < 0 || c >= 320) continue;
    const d = CR[k], bottom = Math.min(y + d, 239), top = Math.max(y - d, 0), h = ht[c], start = Math.max(h, top);
    if (bottom < start) continue;
    want[c] = Math.min(h + bottom - start + 1, 238);
  }
  assert.deepEqual(g.ht(), want, `the crater at ${x}, ${y}: the ground's heights`);
  const v = g.m.vdp.vram;
  for (let c = 0; c < 320; c++) if (want[c] !== ht[c]) {
    for (let r = ht[c]; r < want[c]; r++)
      assert.equal(v[0x13000 + r * 320 + c], v[0x26000 + r * 320 + c], `the sky back at ${c}, ${r}`);
    assert.equal(v[0x13000 + want[c] * 320 + c], 44, `bare earth at ${c}`);
  } else for (let r = 0; r < 240; r++) assert.equal(v[0x13000 + r * 320 + c], world[r * 320 + c], `column ${c} untouched`);
}

function damage({ hp, tanks, x, y, hit }) {
  return hp.map((h, k) => {
    const dx = Math.abs(x - (tanks[k].x + 8)), dy = Math.abs(y - (tanks[k].y + 5));
    if (dx > 255 || dx + dy > 255 || dx + dy >= 30) return h;
    const d = 2 * (30 - dx - dy) + (hit === 3 + k ? 30 : 0);
    return Math.max(0, h - d);
  });
}

function settle({ hp, tanks, ht }) {
  const ys = [], hps = hp.slice();
  tanks.forEach((t, k) => {
    const g = Math.min(...ht.slice(t.x + 2, t.x + 14)), ny = g - 10;
    if (ny > t.y) { ys.push(ny); hps[k] = Math.max(0, hps[k] - ((ny - t.y) >> 1)); } else ys.push(t.y);
  });
  return [ys, hps];
}

test('ARTILLERY: the demo, checked shot by shot: launches, flights, craters, damage, falls, rounds', () => {
  const g = game(), S = g.syms;
  g.run(16000, () => g.v('V_WINS0') + g.v('V_WINS1') >= 2 && g.at('TURN'));
  assert.ok(g.v('V_WINS0') + g.v('V_WINS1') >= 2, `two rounds played (${g.v('V_WINS0')} - ${g.v('V_WINS1')})`);
  const st = g.stats;
  assert.ok(st.launches >= 6 && st.steps > 400 && st.craters >= 4 && st.damages >= 4, JSON.stringify(st));
  assert.ok(st.hits > 0, 'a tank hit square');
  assert.equal(g.text(1, 37, 8), `${String(g.v('V_WINS0')).padStart(2, '0')} -- ${String(g.v('V_WINS1')).padStart(2, '0')}`);
  assert.equal(g.io.qEdges, 0, 'Q never moved');
});

test('ARTILLERY: the ground and the world: heights, the tanks on flats, sky, grass, earth', () => {
  const g = game(), S = g.syms, m = g.m;
  assert.ok(g.run(3000, () => g.at('TURN')));
  const ht = g.ht(), v = m.vdp.vram;
  assert.ok(ht.every(h => h >= 130 && h <= 212), 'heights 130-212');
  for (const t of g.tanks()) {
    assert.ok(ht.slice(t.x - 4, t.x + 20).every(h => h === ht[t.x + 8]), `flat under the tank at ${t.x}`);
    assert.equal(t.y, ht[t.x + 8] - 10, 'the tank sits on it');
  }
  for (let x = 0; x < 320; x += 7) {
    assert.equal(v[0x13000 + ht[x] * 320 + x], 33, `grass at ${x}`);
    assert.ok([37, 38].includes(v[0x13000 + 239 * 320 + x]), `earth at ${x}`);
    const sky = v[0x26000 + 5 * 320 + x];
    assert.equal(sky, 1, `the sky's top band at ${x}`);
    assert.equal(v[0x13000 + (ht[x] - 1) * 320 + x], v[0x26000 + (ht[x] - 1) * 320 + x], `the world's sky at ${x}`);
  }
  assert.equal(g.text(8, 33, 17), 'A R T I L L E R Y', 'the title in the demo');
});

test('ARTILLERY: a person against the computer: A, B, digits, the angle at most 90, IN fires', () => {
  const g = game(), S = g.syms;
  assert.ok(g.run(3000, () => g.at('WT1')));
  g.io.held = true; g.run(3); g.io.held = false;
  assert.ok(g.run(3000, () => g.at('TU1') && g.v('V_MODE') === 1), 'IN: against the computer, my turn');
  assert.equal(g.text(8, 33, 17), '                 '.replace(/ /g, '\0'), 'no title');
  for (const k of [10, 4, 5, 11, 6, 0]) { g.key(k); g.run(6); }
  assert.deepEqual([g.v('V_ANG0'), g.v('V_POW0'), g.v('V_FIELD')], [45, 60, 1], 'A 4 5 B 6 0');
  assert.equal(g.text(3, 1, 18), 'ANGLE 45  POWER 60');
  g.key(10); g.run(6); g.key(9); g.run(6); g.key(9); g.run(6);
  assert.equal(g.v('V_ANG0'), 90, 'A 9 9: 90 at most');
  g.key(10); g.run(6); g.key(3); g.run(6); g.key(0); g.run(6);
  assert.equal(g.v('V_ANG0'), 30);
  g.io.held = true; g.run(3); g.io.held = false;
  assert.ok(g.run(3000, () => g.v('V_TURN') === 1), 'fired: the computer\'s turn');
  assert.ok(g.run(3000, () => g.at('TU1') && g.v('V_TURN') === 0), 'and mine again');
  assert.ok(g.stats.launches >= 2);
});

test('ARTILLERY: two people: 2 on the title, both sides typed', () => {
  const g = game(), S = g.syms;
  assert.ok(g.run(3000, () => g.at('WT1')));
  g.key(2);
  assert.ok(g.run(3000, () => g.at('TU1') && g.v('V_MODE') === 2), '2: two players');
  g.io.held = true; g.run(3); g.io.held = false;
  assert.ok(g.run(3000, () => g.at('TU1') && g.v('V_TURN') === 1), 'the right side types too');
  for (const k of [11, 7, 5]) { g.key(k); g.run(6); }
  assert.equal(g.v('V_POW1'), 75);
  assert.equal(g.text(3, 61, 18).slice(10), 'POWER 75');
});

test('ARTILLERY: no frame late in flight (1.79 MHz)', () => {
  const g = game(), S = g.syms;
  const r = lateFrames(g, 6000, 'WAITVB', S.FY1, S.FY2 + 1, true);
  assert.ok(r.counted > 300, `flight frames: ${r.counted}`);
  assert.equal(r.late, 0, `${r.late} of ${r.counted} late`);
});
