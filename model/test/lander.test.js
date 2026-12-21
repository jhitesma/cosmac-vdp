// LANDER (web/examples/lander.asm) on the model's AVI ELF II at 1.79 MHz,
// against a reference written here: every frame's flight (turning, gravity,
// thrust from sines computed here, fuel, the edges) to the bit, every touchdown's
// verdict (upright, slow, both feet on one pad), the score and fuel for a
// landing and for a crash, the ground as drawn against its heights, the zoom,
// the keys (4 / 6 turn until 5, or until upright), game over, and no frame late.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { elfGame, lateFrames } from './elfgame.js';

const HT = 0x7000, PADS = 0x7100;
const THR = Array.from({ length: 16 }, (_, a) =>
  [Math.round(20 * Math.sin(a * Math.PI / 8)), Math.round(-20 * Math.cos(a * Math.PI / 8))]);

function game() {
  const g = elfGame('lander.asm'), S = g.syms, m = g.m;
  const V = k => S.VARS + S[k];
  g.at = l => m.cpu.p === 3 && m.cpu.r[3] === S[l];
  g.u24 = k => m.mem[V(k)] << 16 | m.mem[V(k) + 1] << 8 | m.mem[V(k) + 2];
  g.s16 = k => ((m.mem[V(k)] << 8 | m.mem[V(k) + 1]) << 16) >> 16;
  g.fuel = () => +String.fromCharCode(...m.mem.slice(S.S_FUEL + 1, S.S_FUEL + 5));
  g.score = () => +String.fromCharCode(...m.mem.slice(S.S_SCORE + 1, S.S_SCORE + 6));
  g.state = () => ({ x: g.u24('V_X2'), y: g.u24('V_Y2'), vx: g.s16('V_VXH'), vy: g.s16('V_VYH'),
    ang: g.v('V_ANG'), turn: g.v('V_TURN'), tclk: g.v('V_TCLK'), tang: g.v('V_TANG'), thr: g.v('V_THR'), fuel: g.fuel() });
  g.pads = () => { const p = []; for (let a = PADS; m.mem[a] !== 0xFF; a += 3) p.push(Array.from(m.mem.slice(a, a + 3))); return p; };
  g.onpad = c => (g.pads().find(([f, l]) => c >= f && c <= l) || [0, 0, 0])[2];
  g.text = (row, col, n) => String.fromCharCode(...Array.from({ length: n }, (_, i) => m.vdp.vram[0x30000 + row * 160 + (col + i) * 2]));
  // run, checking every frame's flight and every touchdown
  g.stats = { frames: 0, landed: 0, crashed: 0, zoomed: 0 };
  let pre = null, verdict = null;
  g.run = (frames, stop = () => false) => {
    const end = m.vdp.frames + frames;
    while (m.vdp.frames < end) {
      if (m.cpu.p === 3) {
        const pc = m.cpu.r[3];
        if (pc === S.PHYSICS) pre = g.state();
        else if (pc === S.GROUNDQ && pre) { assert.deepEqual(g.state(), flight(pre), `flight, frame ${m.vdp.frames}`); pre = null; g.stats.frames++; }
        else if (pc === S.TOUCH) verdict = touchdown(g);
        else if (pc === S.LANDED) { assert.equal(verdict, 'landed', 'a landing as the rules say'); g.stats.landed++; verdict = null; }
        else if (pc === S.CRASHED) { assert.equal(verdict, 'crashed', 'a crash as the rules say'); g.stats.crashed++; verdict = null; }
      }
      m.step();
      if (stop()) return true;
    }
    return false;
  };
  return g;
}

// one frame of flight, as the reference has it
function flight(s) {
  s = { ...s };
  if (s.tclk) s.tclk--;
  else {
    let d = 0;
    if (s.tang !== 0xFF) { if (s.tang !== s.ang) d = ((s.tang - s.ang) & 15) < 8 ? 1 : -1; }
    else d = s.turn === 0xFF ? -1 : s.turn;
    if (d) { s.ang = (s.ang + d) & 15; if (s.ang === 0) s.turn = 0; s.tclk = 4; }
  }
  s.vy = ((s.vy + 8) << 16) >> 16;
  if (s.thr && s.fuel > 0) {
    s.vx = ((s.vx + THR[s.ang][0]) << 16) >> 16;
    s.vy = ((s.vy + THR[s.ang][1]) << 16) >> 16;
    s.fuel--;
  }
  s.x = (s.x + s.vx) & 0xFFFFFF;
  s.y = (s.y + s.vy) & 0xFFFFFF;
  const px = s.x >> 12;
  if (s.x & 0x800000 || px < 8) { s.x = 0x008000; s.vx = 0; }
  else if (px >= 312) { s.x = 0x137000; s.vx = 0; }
  if (s.y & 0x800000 || ((s.y >> 12) & 0xFF) < 8) { s.y = 0x008000; s.vy = 0; }
  return s;
}

function touchdown(g) {
  const s = g.state(), px = s.x >> 12, c = (px - 6) >> 1;
  const slow = (s.vy & 0xFFFF) < 600 && Math.abs(s.vx) < 300;
  const pad = g.onpad(c), pad2 = g.onpad(c + 6);
  return s.ang === 0 && slow && pad && pad === pad2 ? 'landed' : 'crashed';
}

function groundDrawn(g, label) {
  const { m } = g, ht = Array.from(m.mem.slice(HT, HT + 160)), pads = g.pads();
  assert.equal(pads.length, 3, `${label}: three pads`);
  for (const [f, l, sc] of pads) {
    assert.ok([2, 3, 5].includes(sc));
    assert.ok(ht.slice(f, l + 1).every(h => h === ht[f]), `${label}: pad ${f}-${l} flat`);
  }
  for (let c = 0; c < 160; c++) {
    const h = ht[c], on = g.onpad(c);
    assert.ok(h >= 110 && h <= 224, `${label}: height ${h} at ${c}`);
    for (const x of [2 * c, 2 * c + 1]) {
      assert.equal(m.vdp.vram[h * 320 + x], on ? 50 : 48, `${label}: the edge at ${x}, ${h}`);
      assert.ok([34, 35].includes(m.vdp.vram[(h + 5) * 320 + x]), `${label}: rock at ${x}`);
      assert.ok([21, 22].includes(m.vdp.vram[239 * 320 + x]), `${label}: deep rock at ${x}`);
      assert.ok(m.vdp.vram[(h - 3) * 320 + x] < 16, `${label}: sky over ${x}`);
    }
  }
}

test('LANDER: the ground (heights, flat pads, drawn as they say), the clean copy, the title', () => {
  const g = game(), S = g.syms, m = g.m;
  assert.ok(g.run(400, () => g.at('PADTEXT')), 'the ground is made');
  groundDrawn(g, 'drawn');
  for (let i = 0; i < 76800; i++) if (m.vdp.vram[i] !== m.vdp.vram[0x13000 + i]) assert.fail(`the clean copy differs at ${i}`);
  assert.ok(g.run(200, () => g.at('FLY')));
  g.run(4);
  assert.equal(g.text(4, 34, 11), 'L A N D E R');
  assert.equal(g.text(11, 32, 16), 'PRESS IN TO PLAY');
  for (const [f, l, sc] of g.pads())
    assert.equal(g.text((g.m.mem[HT + f] >> 3) + 1, (f + l) >> 2, 2), `x${sc}`, `the pad at ${f}: its score under it`);
  const a = m.vdp.active;
  assert.deepEqual([a[0x30], a[0x31], a[0x40]], [0x0D, 0x11, 0x32], 'an 8 bpp bitmap at x2, text over it with 0 clear');
  assert.equal(g.io.qEdges, 0, 'Q never moved');
});

test('LANDER: the autopilot flies the demo: every frame by the reference, landings, a crash, the zoom', () => {
  const g = game(), S = g.syms, m = g.m;
  let zoomOk = 0;
  g.run(15000, () => {
    if (g.v('V_ZOOM') === 1 && g.at('FLY') && m.vdp.active[0x31] === 0x22) zoomOk++;
    return g.stats.landed >= 3 && g.stats.crashed >= 1;
  });
  assert.ok(g.stats.frames > 3000, `frames flown: ${g.stats.frames}`);
  assert.ok(g.stats.landed >= 3, `landed ${g.stats.landed} times`);
  assert.ok(g.stats.crashed >= 1, `crashed ${g.stats.crashed} times`);
  assert.ok(zoomOk > 100, `zoomed near the ground (${zoomOk} frames)`);
  assert.equal(g.io.qEdges, 0, 'Q never moved');
});

test('LANDER: a game: IN, the keys, the engine, a landing scored, a crash, out of fuel', () => {
  const g = game(), S = g.syms, m = g.m;
  assert.ok(g.run(800, () => g.at('FLY')));
  g.run(10); g.io.held = true; g.run(3); g.io.held = false;
  assert.ok(g.run(600, () => g.at('FLY') && g.v('V_DEMO') === 0), 'IN: my game');
  assert.equal(g.fuel(), 1500);
  assert.equal(g.score(), 0);
  assert.notEqual(g.text(4, 34, 11), 'L A N D E R', 'no title');
  // 6 turns right, a step each 5 frames, until 5
  g.key(6); g.run(12); g.key(5); const a1 = g.v('V_ANG'); g.run(20);
  assert.ok(a1 >= 2 && a1 <= 3 && g.v('V_ANG') === a1, `6 then 5: turned to ${a1} and stopped`);
  // 4 turns left, and stops by itself upright
  g.key(4); g.run(40);
  assert.deepEqual([g.v('V_ANG'), g.v('V_TURN')], [0, 0], '4: back to upright, and stops there');
  // the engine: IN held
  const f0 = g.fuel(); g.io.held = true; g.run(30); g.io.held = false; g.run(2);
  assert.ok(f0 - g.fuel() >= 28 && f0 - g.fuel() <= 31, `IN held 30 frames: ${f0 - g.fuel()} fuel`);
  // fly it down onto a pad with a little autopilot of the test's own
  const [f, l, sc] = g.pads()[0], target = f + l + 1;
  let landed = false;
  const fuel0 = g.fuel() + 0;
  g.run(6000, () => {
    if (!g.at('FL2')) return g.at('LANDED') && (landed = true);
    const s = g.state(), px = s.x >> 12, alt = g.v('V_ALT'), dx = target - px;
    const wantVx = Math.max(-600, Math.min(600, dx * 24)), ex = wantVx - s.vx;
    const want = Math.abs(dx) > 4 ? Math.max(100, (alt - 40) * 8) : Math.min(alt * 10 + 250, 2000);
    const angle = Math.abs(ex) > 60 ? (ex > 0 ? 1 : 15) : 0;
    const k = angle === s.ang ? 5 : angle === 1 || (angle === 0 && s.ang === 15) ? 6 : 4;
    if ((g.io.byte & 15) !== k) g.key(k);
    g.io.held = s.vy > want;
    return false;
  });
  g.io.held = false;
  assert.ok(landed, 'landed it');
  const fuel1 = g.fuel(), score1 = g.score();
  g.run(10);
  assert.equal(g.score(), 50 * g.v('V_MULT'), `scored 50 x ${g.v('V_MULT')}`);
  assert.ok(g.text(12, 24, 20) === 'THE EAGLE HAS LANDED', g.text(12, 24, 26));
  assert.ok(g.run(400, () => g.at('ROUND')));
  assert.equal(g.fuel(), fuel1 + 50 * g.v('V_MULT'), 'fuel: + 50 x the pad');
  // a crash: no engine, the fuel low
  m.mem.set([0x30, 0x31, 0x35, 0x30], S.S_FUEL + 1);
  assert.ok(g.run(4000, () => g.at('CRASHED')), 'falls: crashes');
  g.run(30);
  assert.ok([32, 33, 34].includes(g.v('V_SPRI')), 'the explosion');
  assert.ok(g.run(200, () => g.text(14, 30, 22) === 'OUT OF FUEL: GAME OVER'), 'fuel 150 - 200: over');
  assert.equal(g.fuel(), 0);
  assert.ok(g.run(800, () => g.v('V_DEMO') === 1 && g.at('FLY')), 'then the demo');
});

test('LANDER: no frame late in flight (1.79 MHz), the autopilot and the zoom included', () => {
  const g = game(), S = g.syms;
  const r = lateFrames(g, 5000, 'WAITVB', S.FLY, S.FLY + 8, true);
  assert.ok(r.counted > 3000, `frames watched: ${r.counted}`);
  assert.equal(r.late, 0, `${r.late} of ${r.counted} late`);
});

test('LANDER: the landing limits: down at 550 lands, at 650 crashes; tilted crashes; off the pad crashes', () => {
  for (const [vy, ang, off, want] of [[550, 0, 0, 'LANDED'], [650, 0, 0, 'CRASHED'], [300, 1, 0, 'CRASHED'], [300, 0, 40, 'CRASHED']]) {
    const g = game(), S = g.syms, m = g.m;
    assert.ok(g.run(800, () => g.at('FLY')));
    m.mem[S.VARS + S.V_DEMO] = 0;
    m.mem[S.VARS + S.V_TANG] = 0xFF;
    // placed to touch on the next frame at exactly vy: there gravity makes vy - 8 into vy,
    // and y + vy is the first row under the lowest point
    const [f, l] = g.pads()[0], px = f + l + 1 + off, ground = Math.min(...Array.from({ length: 8 }, (_, i) => m.mem[HT + ((px - 7) >> 1) + i]));
    const put = (k, v, n) => { for (let i = n - 1; i >= 0; i--, v >>= 8) m.mem[S.VARS + S[k] + i] = v & 0xFF; };
    put('V_X2', px << 12, 3); put('V_Y2', ((ground - 5) << 12) - vy, 3); put('V_VXH', 0, 2); put('V_VYH', vy - 8, 2);
    m.mem[S.VARS + S.V_ANG] = ang; m.mem[S.VARS + S.V_TURN] = 0; m.mem[S.VARS + S.V_TCLK] = 99;
    assert.ok(g.run(3, () => g.at('LANDED') || g.at('CRASHED')), 'touches down at once');
    assert.ok(g.at(want), `down ${vy}, angle ${ang}, ${off} pixels off the pad: ${want}`);
  }
});
