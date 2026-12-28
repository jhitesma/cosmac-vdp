// A timing model of the v1 card's bus service (Q-28): when core 0 applies each I/O
// cycle and stages the answer for the next INP, so the model can answer an INP the way
// the card does, from whatever was staged when the INP was driven.
//
// Rebuilt 2026-12-27 after the first model (effective costs + a jitter, fitted to one
// night's totals) predicted 0 % for a build that measured 2 %. This one simulates what
// core 0 actually does, as the firmware source has it (firmware/src/bus.c at fbdd85c,
// fe8eb5b and 5bd8714):
//   - a CPU with a thread level and interrupt levels: an interrupt is taken only when
//     nothing of its priority or above runs and interrupts are on; a handler that ends
//     with another pending is tail-chained;
//   - PIO1's bus_mon raises the bus interrupt and lands a ring word ~150 ns after each
//     TPB of ours; the handler clears the flag on entry, so a word its own polling
//     catches leaves the flag set and a second, empty service follows (as on the card);
//   - core 1's doorbell every line (31.75 us);
//   - each build's handlers as sequences of steps (costs in clk_sys cycles), with the
//     ring looked at exactly where the code looks at it;
//   - the blitter: BUSY staged as BLT_OP is applied, steps with interrupts off from the
//     thread, data-port cycles held behind it, service() with interrupts off at its end;
//   - the card's own meters (`s`), taken where the firmware takes them, so a run can be
//     compared with the bench bin for bin, not only by its error rate.
//
// Every number below is marked: [M] measured (which run), [C] computed from the code or
// the PIO program, [F] fitted to the bench (so: not independent evidence), [G] a guess
// that the fits are not sensitive to. BENCH (the end of the file) has the runs.
//
// Times are in ns; costs in clk_sys cycles (252 MHz).

export const SYS_HZ = 252_000_000;
export const LINE_NS = 800 * 1e9 / 25_200_000;   // 31,746 ns (SPEC §2.3)

// The host and the hardware: the same for every build.
const COMMON = {
  monLagNs: 150,     // [C] TPB to bus_mon's `irq set 0` and the word in the FIFO: wait [31] (32
                     //     cycles), jmp, mov, out, out, jmp, in, irq at 252 MHz, + the synchroniser
  pinNs: 40,         // [C] N to bus_inp's read of the staged answer (DRIVE_NS)
  // When an INP's N appears, from the start of its execute cycle: readClk host clocks +
  // readNs. TPB is taken at 6.5 clocks into a cycle (machine.js), so the budget from a
  // cycle's TPB to the next cycle's read is (1.5 + 8 + readClk) clocks + readNs + pinNs.
  // [M] The scope (plans/bench-runs/scope-2026-12-28), at two clocks: TPB rises 1588 ns into
  // a cycle of 2000 at 4.0 MHz and 1252 into one of 1588 at 5.04, and N0 rises at the
  // cycle's start: TPB -> N is 2412 and 1924 ns, i.e. 9.38 clocks + 63 ns (TPB and N each
  // have a fixed delay from the clock). With pinNs the budget is 2448 and 1964 ns, and
  // 1666 ns at 6 MHz by the same line. pinNs itself is the firmware's figure, not seen.
  readClk: -0.12,
  readNs: 63,
  entry: 38,         // [M] interrupt raised to the handler's first lines, core 0 in the thread: the
  entryJit: 2,       //     scope has GPIO 45 up 300 ns after TPB (296-304 for 90 % of cycles)
  chain: 16,         // [F] the same when tail-chained from a handler that just ended, and
  exit: 10,          //     a handler's last lines: with the lean handler's measured 737 cycles they
                     //     put a second cycle's entry at 0.5-0.75 us at 6 MHz (`s`: 29 %; model 29 %)
  jit: 8,            // [M] each cycle's applying varies by 0 .. 2 jit cycles, uniform. The profile's
                     //     longest segments are close to their means (66 / 77, 82 / 97): there is NO
                     //     long random tail inside a handler. The spread `s` shows in entry ->
                     //     staged is the kind of cycle (byKind), not noise
  // [M] applying a cycle, by what it is, over a select: the scope's entry -> staged (GPIO 45's
  // width in the scope build) is 1144 ns for a select (1104-1176), and for the data port in
  // groups at ~1.28 us (52 %: register reads and writes), ~1.47 us (38 %: taken to be VDATA
  // reads: the pointer's step and the prefetch) and ~1.6 us (5 %, not identified, not modelled).
  // Which group is which kind is inferred from their shares, not seen (N1 was not probed).
  byKind: { select: 0, inpStatus: 0, outData: 35, blit: 35, inpData: 35, inpStream: 85 },
  pendEntry: 25,     // [M] an interrupt that waited for a lock to end: entered ~0.1 us after it
  blitStep: 360,     // [M] a blit step, cycles: 155 ms / 108,756 steps (lean 4 MHz), 2398 ms /
                     //     1,672,380 (lean 6 MHz), 668 ms / 465,120 (fbdd85c 4 MHz): 1.43 us
  blitOver: 90,      // [G] blit_step()'s own meters around it, interrupts still off
  blitGap: 24,       // [G] interrupts on between two steps (bus_blit_task's loop)
  blitBytes: 192,    // [C] BLIT_STEP 24 x VDP_BLIT_FAST 8 (`s`: "192 bytes"); 32 KB = 171 steps [M]
  seed: 1,
};

// fbdd85c, the diagnostic build: both interrupts at the top priority enter service(),
// which drains, does the raster and the slow side, then polls the ring `tries` times.
// It was never profiled itself: its costs are fe8eb5b's profile (6 MHz: 81 / 56 / 37 /
// 96 / 124 / 184) less the profile's own cost, set against fbdd85c's own `s` bins.
export const FW_DIAG = {
  ...COMMON,
  name: 'fbdd85c (diagnostic)',
  kind: 'service',
  bellPrio: 0,
  toWord: 70,        // [M-] entry to the first word (profile build 81, with one prof())
  ringAt: 22,        // [G] of which: to drain()'s read of the ring's write pointer
  // [F] The INP checker runs BEFORE staging in this build, for a data-port INP only
  // (vdp_peek_data, the compare, the counters). fe8eb5b's profile has it at 37 cycles on
  // average over all first cycles (most are OUTs, which only test the condition) and 221
  // at the longest, so a data INP pays roughly 60-130. Fitted to T4 at 4 and 5.04 MHz:
  // it puts a VDATA read's answer ~1.9 us after its TPB (4 MHz allows 2.45, 5.04 MHz 1.96).
  inpCheck: 70,
  apply: 172,        // [F] word read to the PIO write for a select (+ byKind + jitter): with `stamp`
                     //     it puts lat_note's stamp where `s` has it (entry -> staged: 86 % in 1-1.5
                     //     us, the VDATA reads in 1.5-2)
  stamp: 72,         // [G] the PIO write to lat_note's stamp (the rest of stage(), stamp_of()).
                     //     Trades against `apply`: only their sum is measured
  meters: 110,       // [M-] the rest of lat_note and the word's loop (profile build: 184 in all)
  middle: 115,       // [F] raster check, debounce x2, host power: between the drains
  line: 110,         // [G] a line's advance
  drainCall: 100,    // [F] a trailing drain() that finds the ring empty, with the FIFO + ring
                     //     check after it (a word that came meanwhile is drained at once: the
                     //     model's first version charged a whole poll before looking, and so put
                     //     T4's reads 0.4 us later than the card does)
  emptyTry: 40,      // [C-] busy_wait_at_least_cycles(16) and the loop
  tries: 4,          // [C] with middle: a service polls until ~4.2 us after its cycle's TPB, so at
                     //     4 MHz the next cycle (4.0 us on) is caught by a poll: `s` "by later
                     //     drain" 36 %, model 38 % (38 / 41 at 5.04, 41 / 41 at 6)
  end: 80,           // [F] the rescue check, stage(bus_stage()), /INT and /FLAG, service_max:
                     //     not polling here; longer and T4 fails more at 4 MHz than it did
  profOver: 0,
};

// fe8eb5b: fbdd85c + the DWT profile of a service's first cycle, always on.
export const FW_PROFILE = {
  ...FW_DIAG,
  name: 'fe8eb5b (diagnostic + profile)',
  // [M] 6 MHz: to the word 81, then 56 + 37 + 96 + 124 = 313 to stage()'s end, i.e. ~263 to
  // the PIO write (stage() goes on ~50 cycles after it [G]), meters 184
  toWord: 81,
  applyFirst: 250,   // [F] to 31.6 %: a select is then staged ~1.65 us after TPB against 1.67 allowed.
                     //     The profile's own figures put it at 226-245; a knife edge either way
  metersFirst: 160,
};

// 3266929 + 5bd8714, the lean build: on_pio (top priority) only drains, applies and
// stages, then polls while a word is coming; the checker and meters run after each
// answer is staged; on_bell (priority 0x40) drains, runs the raster and restages with
// interrupts OFF, then the slow side with them on. The profile is always on.
export const FW_LEAN = {
  ...COMMON,
  name: '5bd8714 (lean, profile on)',
  kind: 'lean',
  bellPrio: 1,
  // [M] the profile, 4 MHz (6 MHz): 66 (66) / 66 (66) / 141 (136) / 82 (81) / 214 (213),
  // the PIO handler in all 737 (782, with 8 % second words)
  toWord: 66,
  ringAt: 22,        // [G]
  word: 66,
  apply: 133,        // [M] a select: with toWord, word and write, 288 cycles to staged (the scope)
  write: 15,         // [C-] stage(): the compare and the two PIO writes
  stageRest: 67,     // [M] 82 - write: staged, hist (PWM and TIMER reads)
  stamp: 60,         // [G] to lat_note's stamp (of checker + meters' 214)
  meters: 154,       // [M] 214 - stamp
  poll: 50,          // [G] to on_pio's word_coming() after a drain   } [M] together 168:
  tail: 118,         // [G] pins(), the profile's total                } 737 - 569
  profOver: 12,      // [G] one prof() (4 of them in a timed word): a word not timed is cheaper
  drainCall: 30,     // [G]
  // on_bell: [M] the scope has GPIO 45 high for 1.60 us (1.56-1.62) across svc_begin ..
  // svc_end in the doorbell's service: toWord + bellRaster + line + bellEnd = 402 cycles,
  // inside the lock (the fit had said 1.74 us for the lock). The split between the three
  // is a guess; only their sum is measured.
  bellRaster: 142,
  line: 110,
  bellEnd: 84,
  slow: 150,         // [G] slow_side(), interrupts on
  svcOther: 380,     // [G] service() at a blit's end, without its words
};

// ---- candidates: PREDICTIONS, not fits (costs estimated, nothing measured) ----

// The lean build with the doorbell's lock cut to its drain and restage; the raster
// after interrupts come back on (it must then tolerate a bus cycle applied before it).
export const FW_LEAN_BELL = { ...FW_LEAN, name: 'lean + short doorbell lock (predicted)', bellSplit: true };
// The lean build without its always-on profile and with the checker and meters compiled out.
export const FW_LEAN_BARE = {
  ...FW_LEAN,
  name: 'lean, no profile, no checker / meters (predicted)',
  toWord: 54, word: 54, apply: 119, stageRest: 20, stamp: 8, meters: 30, tail: 80, profOver: 0,
};
// ... both
export const FW_LEAN_BARE_BELL = { ...FW_LEAN_BARE, name: 'lean bare + short doorbell lock (predicted)', bellSplit: true };
// ... and Q-28's fix 4: after a VDATA read the PIO answers the next byte from the spare
// FJOIN_RX_GET registers, staged ahead by the CPU (`aheadCost` more cycles a read, after
// its own answer), if the CPU had applied everything before that read by then.
export const FW_LEAN_BARE_BELL_AHEAD = {
  ...FW_LEAN_BARE_BELL, name: 'lean bare + short lock + VDATA staged ahead (predicted)', ahead: true, aheadCost: 60,
};

// |x| helpers ---------------------------------------------------------------------

const LAT_BOUNDS = [500, 1000, 1400, 2000, 5000, 10000];
const SPLIT_BOUNDS = [300, 500, 750, 1000, 1500, 2000];
const bin = (x, b) => { let i = 0; while (i < 6 && x > b[i]) i++; return i; };
const PATHS = ['pio', 'bell', 'trail', 'other'];

export class CardTiming {
  constructor(p = FW_LEAN) {
    this.p = { ...p };
    this.cyc = 1e9 / SYS_HZ;
    this.now = 0;
    this.evq = [];               // cycles of ours whose TPB has passed, not yet landed
    this.ring = [];              // landed, not yet applied
    this.staged = [];            // { t, v, busy }: answers staged, in time order
    this.stack = [];             // running contexts, the thread's at the bottom
    this.pendPio = false;
    this.pendBell = false;
    this.pioAt = this.bellAt = 0;
    this.nextLine = LINE_NS * (1 + (this.p.phase || 0));   // phase: where the lines fall against the host's cycles
    this.lineTarget = 0;
    this.lineSeen = 0;
    this.busy = false;           // a blit is running
    this.blitLeft = 0;
    this.heldFlag = false;
    this.lastExit = -1;
    this.aheadFor = null;        // fix 4: the answer after the next VDATA read is in the spare registers
    this.svcT = 0;
    this.path = 3;
    this.rng = this.p.seed >>> 0 || 1;
    // the card's meters, as `s` prints them
    this.m = {
      ours: 0, lat: new Array(7).fill(0), path: [0, 0, 0, 0], pathLat: PATHS.map(() => new Array(7).fill(0)),
      wait: new Array(7).fill(0), work: new Array(7).fill(0), mid: 0, services: 0, empty: 0, blits: 0,
    };
    this.lat = [];               // TPB -> the PIO write of each cycle (not what `s` shows: the truth)
  }

  u() {
    let x = this.rng;
    x ^= x << 13; x >>>= 0; x ^= x >>> 17; x ^= x << 5; x >>>= 0;
    this.rng = x;
    return (x + 1) / 4294967297;
  }
  jitter() { return 2 * this.p.jit * this.u(); }

  // ---- the host's side ----

  // A cycle of ours at TPB time a (ns), after which the card would answer v. kind:
  // 'inpData', 'inpStatus', 'select', 'outData', or 'blit' (an OUT that starts a blit of
  // `bytes` bytes).
  arrive(a, v, kind = 'other', bytes = 0) {
    this.evq.push({ a, t: a + this.p.monLagNs, v, kind, bytes });
  }

  at(r) {
    this.run(r + this.p.pinNs);
    const s = this.staged;
    for (let i = s.length - 1; i >= 0; i--) if (s[i].t <= r + this.p.pinNs) return s[i];
    return undefined;
  }
  // The data byte bus_inp drives for an INP whose N appears at r: the last staged by then.
  answer(r) { return this.at(r)?.v; }
  // STATUS.BUSY as staged at r.
  busyAt(r) { return !!this.at(r)?.busy; }

  stage(v, busy) {
    this.staged.push({ t: this.now, v, busy });
    if (this.staged.length > 64) this.staged.splice(0, 32);
  }

  // ---- the CPU ----

  // Run core 0 up to time `until` (every cycle whose TPB is before then is known).
  run(until) {
    const p = this.p;
    for (;;) {
      const te = Math.min(this.evq.length ? this.evq[0].t : Infinity, this.nextLine);
      let top = this.stack[this.stack.length - 1];
      if (!top || !top.masked) {
        const cur = top ? top.prio : 99;
        if (this.pendPio && cur > 0) { this.take('pio', 0); continue; }
        if (this.pendBell && cur > p.bellPrio) { this.take('bell', p.bellPrio); continue; }
      }
      if (!top) {
        if (this.busy) { this.stack.push({ prio: 99, gen: this.blitTask(), rem: null, masked: false, fn: null }); continue; }
        const t = Math.min(te, until);
        if (t > this.now) this.now = t;
        if (te <= until) { this.deliver(); continue; }
        return;
      }
      if (top.rem === null) {
        const s = top.gen.next();
        if (s.done) {
          this.stack.pop();
          if (top.prio < 99) this.lastExit = this.now;
          continue;
        }
        top.rem = s.value[0] * this.cyc;
        top.fn = s.value[1] || null;
        top.masked = !!s.value[2];
        continue;                               // (interrupts may have just come back on)
      }
      const end = this.now + top.rem;
      const lim = Math.min(te, until);
      if (end <= lim) {
        this.now = end;
        top.rem = null;
        if (top.fn) top.fn();
        continue;
      }
      if (lim > this.now) { top.rem -= lim - this.now; this.now = lim; }
      if (te <= until) { this.deliver(); continue; }
      return;
    }
  }

  // The next event: a cycle lands (bus_mon's interrupt), or core 1 rings for a line.
  deliver() {
    if (this.evq.length && this.evq[0].t <= this.nextLine) {
      const w = this.evq.shift();
      // staged ahead (fix 4): the PIO switches to the next byte at this read's TPB
      if (this.p.ahead && w.kind === 'inpStream' && !this.ring.length && this.aheadFor === 'ready' && !this.busy) {
        this.stage(w.v, false);
        this.lat.push(w.t - w.a);
        w.ahead = true;
      }
      this.aheadFor = null;
      this.ring.push(w);
      if (!this.pendPio) this.pioAt = this.now;
      this.pendPio = true;
    } else {
      this.lineTarget++;
      if (!this.pendBell) this.bellAt = this.now;
      this.pendBell = true;
      this.nextLine += LINE_NS;
    }
  }

  take(kind, prio) {
    const p = this.p;
    const chained = this.lastExit === this.now;
    const waited = kind === 'pio' ? this.pioAt < this.now : this.bellAt < this.now;
    const e = chained ? p.chain : waited ? p.pendEntry : p.entry + this.u() * p.entryJit;
    if (kind === 'pio') this.pendPio = false;       // pio_interrupt_clear: the handler's first line
    else this.pendBell = false;
    const gen = p.kind === 'lean' ? (kind === 'pio' ? this.leanPio(e) : this.leanBell(e)) : this.service(e, kind);
    this.stack.push({ prio, gen, rem: null, masked: false, fn: null });
  }

  landed() { return this.ring.length; }

  // lat_note(): the meters of one cycle of ours, where the firmware takes them
  note(w) {
    const m = this.m, t = this.now - w.a;
    const b = this.heldFlag ? 6 : bin(t, LAT_BOUNDS);
    m.ours++;
    m.lat[b]++;
    m.path[this.path]++;
    m.pathLat[this.path][b]++;
    if (!this.heldFlag) {
      if (this.svcT < w.t) m.mid++;
      else {
        m.wait[bin(this.svcT - w.a, SPLIT_BOUNDS)]++;
        m.work[bin(this.now - this.svcT, SPLIT_BOUNDS)]++;
      }
    }
    this.heldFlag = false;
  }

  // drain(): the n words that were in the ring when it was called, in order; returns true if one has
  // to wait behind the blit. `first`: the service's first drain (its first word is the
  // one the profile times).
  *drain(first, masked, n) {
    const p = this.p;
    let timed = first;
    const off = () => (timed ? 0 : p.profOver);
    while (n-- > 0) {
      const w = this.ring[0];
      // bus_event_now(): while a blit runs, a data-port cycle waits (but a write to the
      // blitter's registers, ignored, does not: the model's host never makes one)
      if (this.busy && (w.kind === 'inpData' || w.kind === 'inpStream' || w.kind === 'outData' || w.kind === 'blit')) return true;
      this.ring.shift();
      const starts = w.kind === 'blit';
      if (p.kind === 'lean') {
        yield [p.word - off(), starts ? () => this.stage(this.last(), true) : null, masked];
        yield [p.apply - off() + (p.byKind[w.kind] || 0) + this.jitter(), null, masked];
        yield [p.write, () => { this.stage(w.v, this.busy || starts); if (!w.ahead) this.lat.push(this.now - w.a); }, masked];
        if (p.ahead) yield [p.aheadCost, () => { if (!this.ring.length) this.aheadFor = 'ready'; }, masked];
        yield [p.stageRest - off(), null, masked];
        yield [p.stamp, () => this.note(w), masked];
        yield [p.meters - off(), null, masked];
      } else {
        const a = timed && p.applyFirst ? p.applyFirst : p.apply;
        const chk = w.kind === 'inpData' || w.kind === 'inpStream' ? p.inpCheck : 0;   // the checker, before staging here
        yield [a + chk + (p.byKind[w.kind] || 0) + this.jitter(), () => { this.stage(w.v, this.busy || starts); this.lat.push(this.now - w.a); }, masked];
        yield [p.stamp, () => this.note(w), masked];
        yield [timed && p.metersFirst ? p.metersFirst : p.meters, null, masked];
      }
      timed = false;
      if (starts) {                                   // its first step, in the service
        this.busy = true;
        this.m.blits++;
        this.blitLeft = Math.max(0, Math.ceil(w.bytes / p.blitBytes) - 1);
        yield [p.blitStep + p.blitOver, null, masked];
      }
    }
    return false;
  }

  last() { return this.staged.length ? this.staged[this.staged.length - 1].v : undefined; }

  begin(path) {
    this.svcT = this.now;
    this.path = path;
    this.m.services++;
  }

  raster() {
    if (this.lineSeen === this.lineTarget) return 0;
    this.lineSeen = this.lineTarget;
    return this.p.line;
  }

  // fbdd85c's service(): either interrupt (kind), or a blit's end (masked, from the thread)
  *service(e, kind, masked = false) {
    const p = this.p;
    if (e) yield [e, null, masked];
    this.begin(kind === 'pio' ? 0 : kind === 'bell' ? 1 : 3);
    yield [p.ringAt, null, masked];
    const n0 = this.m.ours, n = this.landed();
    yield [n ? p.toWord - p.ringAt : 10, null, masked];        // (an empty drain returns at once)
    let held = yield* this.drain(true, masked, n);
    yield [p.middle + this.raster(), null, masked];
    this.path = 2;
    for (let tries = 0; tries < p.tries && !held;) {
      const had = this.landed();                 // drain() reads the ring's pointer first
      yield [p.drainCall, null, masked];
      held = yield* this.drain(false, masked, had);
      // the FIFO and the ring looked at again: a word that came meanwhile is drained at once
      if (!held && !had && !this.landed()) { yield [p.emptyTry, null, masked]; tries++; }
    }
    if (held) this.heldFlag = true;
    yield [p.end, () => { if (!this.busy) this.stage(this.last(), false); }, masked];
    if (this.m.ours === n0) this.m.empty++;
    this.path = 3;
    if (e) yield [p.exit, null, masked];
  }

  // 5bd8714's on_pio
  *leanPio(e) {
    const p = this.p;
    yield [e];
    this.begin(0);
    yield [p.ringAt];
    const n0 = this.m.ours, n = this.landed();
    yield [p.toWord - p.ringAt];
    let held = yield* this.drain(true, false, n);
    this.path = 2;
    for (;;) {
      yield [p.poll];
      const had = this.landed();
      if (held || !had) break;
      yield [p.drainCall];
      held = yield* this.drain(false, false, had);
    }
    if (held) this.heldFlag = true;
    if (this.m.ours === n0) this.m.empty++;
    yield [p.tail];
    this.path = 3;
    yield [p.exit];
  }

  // 5bd8714's on_bell: interrupts off for the drain, the raster and the restage
  *leanBell(e) {
    const p = this.p;
    yield [e];
    yield [8, null, true];
    this.begin(1);
    yield [p.ringAt, null, true];
    const n = this.landed();
    yield [p.toWord - p.ringAt, null, true];
    const held = yield* this.drain(true, true, n);
    if (p.bellSplit) {
      yield [p.bellEnd, () => { if (!this.busy) this.stage(this.last(), false); }, true];
      yield [p.bellRaster + this.raster(), null, false];
    } else {
      yield [p.bellRaster + this.raster(), null, true];
      yield [p.bellEnd, () => { if (!this.busy) this.stage(this.last(), false); }, true];
    }
    if (held) this.heldFlag = true;
    this.path = 3;
    yield [p.slow];
    yield [p.exit];
  }

  // bus_blit_task (the thread): steps with interrupts off, then service() the same way
  *blitTask() {
    const p = this.p;
    while (this.blitLeft > 0) {
      yield [p.blitStep + p.blitOver, null, true];
      this.blitLeft--;
      if (this.blitLeft > 0) yield [p.blitGap, null, false];
    }
    this.busy = false;
    if (p.kind === 'lean') {
      this.begin(3);
      yield [p.ringAt, null, true];
      let held = yield* this.drain(true, true, this.landed());
      yield [p.svcOther + this.raster(), null, true];
      this.path = 2;
      while (!held && this.landed()) held = yield* this.drain(false, true, this.landed());
      yield [p.bellEnd, () => { if (!this.busy) this.stage(this.last(), false); }, true];
      this.path = 3;
    } else {
      yield* this.service(0, 'other', true);
    }
    yield [p.blitGap, null, false];
  }
}

// ---- the bench (plans/outstanding-questions.md Q-28; raw `s` outputs in
// build/bench-runs/ and the session log of 2026-12-27) -------------------------------
// busworst on the Elf on the card's clock. wrong / inps: the card's INP checker (data
// port). tests: errors on the screen per round, T1 T2 T3 T4 T5 (T1, T2: of 512 pairs;
// T4: of 16 last INPs; null where the screen was not noted). wait: TPB -> service entry
// bins (0.3 / 0.5 / 0.75 / 1 / 1.5 / 2 us / longer) of first cycles. later, mid: share of
// cycles applied by a later drain, and that landed while a service ran.
export const BENCH = [
  { fw: 'FW_DIAG', mhz: 1.8, wrong: 0, inps: 1, pct: 0, note: '2.76M cycles, 0 wrong (Q-28 notes)' },
  { fw: 'FW_DIAG', mhz: 4, wrong: 541, inps: 587374, pct: 0.092, later: 35.8, mid: 37.0,
    wait: [10876, 831211, 64801, 31153, 34213, 16630, 8160], note: '2026-12-27 06:36' },
  { fw: 'FW_DIAG', mhz: 4, wrong: 922, inps: 1045273, pct: 0.088, later: 35.8, mid: 36.9,
    tests: [0, 0, 0, 14 / 680, 0], wait: [18385, 1474951, 119629, 54811, 61843, 30182, 14714],
    note: '2026-12-27 17:30, 680 rounds, errors only in T4' },
  { fw: 'FW_DIAG', mhz: 5.04, wrong: 92036, inps: 1188450, pct: 7.74, later: 38.1, mid: 38.4,
    tests: [158 / 773, 183 / 773, 0, 7506 / 773, 2 / 773], wait: [8235, 1667417, 106329, 52726, 127444, 57880, 22757],
    note: '2026-12-28, 773 rounds: the first prediction test (the model had said 3.3 %, T4 1.2 a round)' },
  { fw: 'FW_DIAG', mhz: 6, wrong: 362514, inps: 2180678, pct: 16.62, later: 41.2, mid: 41.6,
    wait: [19964, 2865410, 218534, 127081, 202656, 101050, 116292], note: '2026-12-27 06:35' },
  { fw: 'FW_PROFILE', mhz: 6, wrong: 227797, inps: 721309, pct: 31.58, later: 41.1, mid: 41.7,
    wait: [9950, 929984, 81768, 40567, 88648, 92841, 56425], note: '2026-12-27 06:37' },
  { fw: 'FW_LEAN', mhz: 4, wrong: 4949, inps: 244472, pct: 2.02, later: 0.9, mid: 1.2,
    tests: [2023 / 536, 939 / 536, 0, 548 / 536, 16 / 536],
    wait: [1428, 548831, 31119, 8816, 34903, 9832, 2644], note: '2026-12-27 17:18; screen at 536 rounds' },
  { fw: 'FW_LEAN', mhz: 4, wrong: 69702, inps: 3627765, pct: 1.92, later: 0.9, mid: 1.2,
    tests: [3.78, 1.66, 0, 0.99, 0.036], wait: [21816, 8101245, 497879, 125073, 491941, 168967, 38728],
    note: '2026-12-28, the scope build (lean + GPIO 45 down at the first stage()), 3936 rounds' },
  { fw: 'FW_LEAN', mhz: 5.04, wrong: 566344, inps: 5174416, pct: 10.95, later: 4.7, mid: 7.7,
    tests: [15.9, 0.75, 0, 5.05, 0], wait: [63859, 10250783, 1013362, 782404, 461640, 158623, 78154],
    note: '2026-12-28, the scope build, 3643 rounds. A line is 160 host clocks here: T1 / T2 are locked to the raster, all or nothing by starting phase' },
  { fw: 'FW_LEAN', mhz: 6, wrong: 616289, inps: 3756528, pct: 16.41, later: 7.8, mid: 8.1,
    tests: [null, null, 1 / 2445, 16, 248 / 2445],
    wait: [30728, 5849702, 2750080, 217379, 289165, 184198, 81026],
    note: '2026-12-27 17:27, 2445 rounds; T1 (13978) and T2 (58270) are 16-bit and may have wrapped' },
];
