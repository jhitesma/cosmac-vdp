// A timing model of the v1 card's bus service (Q-28): when core 0 applies each I/O
// cycle and stages the answer for the next INP, so the model can answer an INP the way
// the card does, from whatever was staged when the INP was driven.
//
// The card (firmware/src/bus.c): PIO1 reports every I/O cycle at its TPB into a ring
// and raises an interrupt; core 0's service() drains the ring, applying each cycle and
// staging its answer (bus_inp drives whatever is staged as N appears). A service also
// runs for every line (core 1's doorbell, every 31.75 us), and does the raster and the
// slow work between its first drain and a trailing loop that drains again until the
// ring has stayed empty a few times. Both interrupts have the same priority, so a
// cycle that lands while a service runs waits for that service's next drain.
//
// Times are in ns; costs in clk_sys cycles (252 MHz) unless named ...Ns. The figures
// are fitted to the bench (plans/outstanding-questions.md Q-28, 2026-12-27): `s`'s
// meters and the profile of a service's first cycle.

export const SYS_HZ = 252_000_000;
export const LINE_NS = 800 * 1e9 / 25_200_000;   // 31,746 ns (SPEC §2.3)

// The firmware as built tonight: fbdd85c's meters (and fe8eb5b's profile, `profile`).
export const FW_2026_12_27 = {
  irqNs: 400,        // TPB to service() entry, the core idle (bus_mon's qualification, the
                     // DMA, the interrupt's entry; `s`: 0.3-0.5 us for most cycles)
  chain: 10,         // entry when another interrupt is pending as a service ends (tail-chained)
  toWord: 75,        // entry to the first ring word read (profile: 81 with its own cost)
  pre: 150,          // a word read to its answer staged (fitted; the profile measured ~258 of its
                     // own cycles after its overhead, 56 + 37 + 96 + 124: scale changes by 0.58)
  post: 165,         // the meters after it (profile: 184)
  middle: 120,       // the raster check, debounce, host power, /CLEAR: between the drains
  line: 120,         // a line's advance when the doorbell's line has moved
  drainCall: 50,     // one trailing drain() call that finds the ring empty
  emptyTry: 30,      // the check of the PIO's FIFO and the 16-cycle wait after one
  tries: 4,          // empty drains before the service gives up
  end: 120,          // the last stage(bus_stage()), /INT and /FLAG
  pinNs: 40,         // N to bus_inp's read of the staged answer (DRIVE_NS)
  readClk: 0.5,      // host clocks into an INP's execute cycle when N appears
  jitterNs: 100,      // spread of a service's start and of each staging (SRAM contention with
                     // core 1's rendering and the DMAs): half normal, this sigma, seeded
  seed: 1,
  // Per service: { pio: {...}, bell: {...} } override the costs above for the PIO
  // interrupt's service or the line doorbell's.
  pio: null,
  bell: null,
  // The line doorbell's service runs below the PIO interrupt: only its first drain and
  // the raster (toWord, the drain, line) hold the bus service off (Q-28 fix 1).
  bellPreempt: false,
  // Answers that need no CPU (Q-28 fixes 4 and 5): after an INP P, the next data byte
  // (inpData), or after a select (select), is on the bus this long after TPB, if the
  // CPU had applied everything before it by then.
  fast: null,        // { inpData: true, select: true, ns: 30 }
};

// Fitted to the bench, 2026-12-27 (Q-28): busworst's wrong INPs at 1.79 / 4.0 / 6.0 MHz
// were 0 / 0.09 / 16.6 %, and 31.6 % at 6.0 with the profile's ~55 more cycles before
// staging; this gives 0 / 0.36 / 15.7 / 35.5.

// Q-28 fixes 1 + 3 (a candidate): the PIO interrupt only drains, applies, stages (the
// checker, the meters and the slow work after staging or in the doorbell's service,
// below it); its costs as estimated from the profile, scaled by 0.58 as the fit's are.
export const FW_LEAN = {
  ...FW_2026_12_27,
  pio: { toWord: 25, pre: 76, post: 90, middle: 0, line: 0, drainCall: 25, emptyTry: 10, tries: 1, end: 30 },
  bellPreempt: true,
};
// ... plus fix 4: after a data-port INP the PIO answers the next byte the CPU had staged
// ahead (the spare FJOIN_RX_GET registers)
export const FW_LEAN_AHEAD = { ...FW_LEAN, fast: { inpData: true, select: false, ns: 30 } };
// ... plus fix 5: a select answered by a DMA lookup in a register table
export const FW_LEAN_AHEAD_DMA = { ...FW_LEAN, fast: { inpData: true, select: true, ns: 250 } };

export class CardTiming {
  constructor(p = FW_2026_12_27) {
    this.p = { ...FW_2026_12_27, ...p };
    this.cyc = 1e9 / SYS_HZ;
    this.arr = [];               // cycles of ours not yet applied: { a: TPB ns, v: answer after it }
    this.staged = [];            // { t, v }: answers staged, in time order (recent ones kept)
    this.now = 0;                // core 0 is free from here
    this.lastClear = -1;         // the PIO interrupt was last cleared here
    this.nextLine = LINE_NS;     // the next line's doorbell
    this.lineSeen = 0;           // the line the raster is at (as a doorbell count)
    this.lineTarget = 0;
    this.bell = false;           // a doorbell is pending
    this.lat = [];               // TPB -> staged of each cycle, for statistics
    this.inService = 0;          // cycles that landed while a service ran
    this.rng = this.p.seed >>> 0 || 1;
  }

  // |N(0, jitterNs)|, from a seeded xorshift (the same run gives the same answers)
  jitter() {
    if (!this.p.jitterNs) return 0;
    const u = () => {
      let x = this.rng;
      x ^= x << 13; x >>>= 0; x ^= x >>> 17; x ^= x << 5; x >>>= 0;
      this.rng = x;
      return (x + 1) / 4294967297;
    };
    return Math.abs(Math.sqrt(-2 * Math.log(u())) * Math.cos(2 * Math.PI * u())) * this.p.jitterNs;
  }

  ns(c) { return c * this.cyc; }

  // A cycle of ours at TPB time a (ns), after which the card would answer v.
  // kind: 'inpData', 'inpStatus', 'select' or 'outData'.
  arrive(a, v, kind = 'other') {
    const c = { a, v, kind, fast: false };
    const f = this.p.fast;
    if (f && f[kind]) {
      this.run(a);
      const last = this.staged.length ? this.staged[this.staged.length - 1].t : 0;
      if (!this.arr.length && last <= a + f.ns) {
        this.stage(a + f.ns, v, a);              // the table / the alternate answer was current
        c.fast = true;
      }
    }
    this.arr.push(c);
  }

  // The answer bus_inp drives for an INP whose N appears at time r: the last one staged by then.
  answer(r) {
    this.run(r + this.p.pinNs);
    const s = this.staged;
    for (let i = s.length - 1; i >= 0; i--) if (s[i].t <= r + this.p.pinNs) return s[i].v;
    return undefined;
  }

  stage(t, v, a) {
    const s = this.staged;
    let i = s.length;
    while (i > 0 && s[i - 1].t > t) i--;
    s.splice(i, 0, { t, v });
    if (this.staged.length > 64) this.staged.splice(0, 32);
    this.lat.push(t - a);
  }

  // Apply the cycles waiting at time t (ring words that have landed: TPB + the PIO's
  // ~160 ns), in order, from time t; returns the time after and how many.
  drain(t) {
    const snap = t;
    let n = 0;
    while (this.arr.length && this.arr[0].a + 160 <= snap) {
      const c = this.arr.shift();
      if (c.a + 160 > this.serviceStart) this.inService++;
      t += this.ns(this.q.pre) + this.jitter();
      if (!c.fast) this.stage(t, c.v, c.a);
      // the next INP P landed before this was staged: the PIO switched to the
      // alternate answer, which is right once this one's is staged
      const nx = this.arr[0];
      if (this.p.fast?.inpData && nx && nx.kind === 'inpData' && !nx.fast && nx.a <= t) {
        this.stage(t, nx.v, nx.a);
        nx.fast = true;
      }
      t += this.ns(this.q.post);
      n++;
    }
    return { t, n };
  }

  // Run core 0 up to time r (every cycle that lands by then is known).
  run(r) {
    for (;;) {
      const pio = this.nextPio();
      const bellAt = this.bell ? this.now : Math.max(this.nextLine, this.now);
      const kind = pio <= bellAt ? 'pio' : 'bell';
      const start = Math.min(pio, bellAt);
      if (start > r) return;
      this.ticks(start);
      this.service(start, kind);
    }
  }

  // Core 1 rings for every line it starts; the service reads the line it rang for.
  ticks(t) {
    while (this.nextLine <= t) {
      this.lineTarget++;
      this.bell = true;
      this.nextLine += LINE_NS;
    }
  }

  // When the PIO interrupt is next taken: a cycle landed after its last clear.
  nextPio() {
    for (const c of this.arr) {
      if (c.a + 160 > this.lastClear) {
        const raised = c.a + this.p.irqNs;              // the core idle
        return Math.max(raised, this.now + this.ns(this.p.chain));
      }
    }
    return Infinity;
  }

  service(start, kind) {
    const p = this.q = { ...this.p, ...(this.p[kind] || {}) };
    let t = start + this.jitter();
    this.serviceStart = start;
    if (kind === 'pio') this.lastClear = start;
    else this.bell = false;
    t += this.ns(p.toWord);
    t = this.drain(t).t;
    t += this.ns(p.middle);
    this.ticks(t);
    if (this.lineSeen !== this.lineTarget) {
      t += this.ns(p.line);
      this.lineSeen = this.lineTarget;
    }
    if (kind === 'bell' && p.bellPreempt) {       // the rest runs below the PIO interrupt
      this.now = t;
      this.serviceStart = Infinity;
      return;
    }
    for (let tries = 0; tries < p.tries;) {
      t += this.ns(p.drainCall);
      const d = this.drain(t);
      t = d.t;
      if (!d.n) { t += this.ns(p.emptyTry); tries++; }
    }
    t += this.ns(p.end);
    this.now = t;
    this.serviceStart = Infinity;
  }
}
