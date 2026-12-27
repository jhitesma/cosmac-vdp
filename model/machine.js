// An 1802 host with the COSMAC VDP on its I/O ports: the reference model's test bench.
//
// 64 KiB of RAM, the CPU from cpu1802.js and the card from vdp.js. The card's /FLAG
// goes to one EF input and /INT (optionally) to the 1802's INTERRUPT, as a host
// adapter would wire them (SPEC.md §3.3). Time: each machine cycle is 8 clocks of
// the host's crystal, converted exactly (integer arithmetic) to the card's 25.2 MHz
// pixel clocks, so video timing and CPU timing never drift apart.

import { CPU1802 } from './cpu1802.js';
import { VDP } from './vdp.js';
import { QTerminal } from './qterm.js';

export const DOT_HZ = 25_200_000;     // the v1 card's pixel clock (SPEC §2.3)

export class Machine {
  // host: optional other devices, { out(n, v), inp(n) -> byte or undefined, ef(n) -> bool },
  // for ports the card does not use and EF lines other than flagEF (an Elf's switches,
  // hex display and IN button, say).
  // qterm: also decode the host's Q as the card's Q terminal (SPEC §3.5:
  // serial text and Tektronix 4014 graphics); off for the conformance suite.
  // cardClock: the 1802 runs from the card's CLKOUT (SPEC §4.7), at the speed CLKOUT asks
  // for (1.8 MHz from power-on), and clockHz follows it.
  // timing: a CardTiming (cardtiming.js): INPs on port P are answered as the card's bus
  // service would have staged them by then, not at once (Q-28); inpWrong counts those
  // that differ from the reference answer.
  constructor({ clockHz = 1_789_773, flagEF = 2, intWired = true, vdp = {}, host = null, qterm = false,
                cardClock = false, timing = null } = {}) {
    this.timing = timing;
    this.inpWrong = 0;
    this.inpCard = 0;
    this.host = host;
    this.clockHz = clockHz;
    this.flagEF = flagEF;
    this.intWired = intWired;
    this.mem = new Uint8Array(65536);
    this.vdp = new VDP(vdp);
    if (cardClock) {
      this.clockHz = this.vdp.clkout * 100_000;
      this.vdp.onClkout = u => this.setClock(u * 100_000);
    }
    this.vdp.hostHz = this.clockHz;
    this.acc = 0;                               // dot remainder, in units of 1 / clockHz
    this.io = null;                             // optional (kind, n, value) hook for traces
    this.qterm = qterm ? new QTerminal(this.vdp) : null;
    this.lastQ = 0;
    const vdpRef = this.vdp, mem = this.mem;
    this.cpu = new CPU1802({
      read: a => mem[a],
      write: (a, v) => { mem[a] = v; },
      out: (n, v) => {
        // (for the timing model: an OUT that starts a blit, and its size, SPEC §4.6)
        const blit = this.timing && n === vdpRef.port && vdpRef.sel === 0x6F && v <= 2
          ? (vdpRef.regs[0x66] | vdpRef.regs[0x67] << 8) * (vdpRef.regs[0x68] | vdpRef.regs[0x69] << 8) : 0;
        vdpRef.out(n, v);
        if (this.timing && (n === vdpRef.port || n === vdpRef.port + 1))
          this.timing.arrive(this.nsAt(this.cpu.cycles + 1 + 6.5 / 8), vdpRef.peekData(),
                             blit ? 'blit' : n === vdpRef.port ? 'outData' : 'select', blit);
        if (this.host?.out) this.host.out(n, v);
        if (this.io) this.io('out', n, v);
      },
      inp: n => {
        if (this.timing && (n === vdpRef.port || n === vdpRef.port + 1)) return this.timedInp(n);
        let v = vdpRef.inp(n);
        if (v === undefined && this.host?.inp) v = this.host.inp(n);
        const b = v === undefined ? 0xFF : v;   // nothing else on the bus: it floats high here
        if (this.io) this.io('inp', n, b);
        return b;
      },
      ef: n => (n === this.flagEF ? vdpRef.flag() : !!this.host?.ef?.(n)),
    });
  }

  load(bytes, at = 0) { this.mem.set(bytes, at); }

  // ns since power-on at a machine cycle count (fractions for clocks within the cycle)
  nsAt(c) { return (this.usBase || 0) * 1000 + (c - (this.cycBase || 0)) * 8e9 / this.clockHz; }

  // An INP to the card with the timing model: N appears readClk clocks + readNs into the
  // execute cycle (cardtiming.js); the card answers with what it had staged by then. The read's side effects
  // happen as the card applies it (here at once: the model's state runs ahead, and the
  // staged answers carry the time each was staged).
  timedInp(n) {
    const v = this.vdp, t = this.timing;
    const stream = n === v.port && (v.sel === 0x15 || v.sel === 0x1D);    // VDATA0 / VDATA1: the pointer steps
    const live = v.inp(n);
    let b = live;
    const r = this.nsAt(this.cpu.cycles + 1 + t.p.readClk / 8) + (t.p.readNs || 0);
    if (n === v.port) {
      this.inpCard++;
      const s = t.answer(r);
      if (s !== undefined) b = s;
      if (b !== live) this.inpWrong++;
    } else if (t.busyAt?.(r)) {
      b |= 0x40;                                // STATUS.BUSY: the model's own blits take no time
    }
    t.arrive(this.nsAt(this.cpu.cycles + 1 + 6.5 / 8), v.peekData(),
             stream ? 'inpStream' : n === v.port ? 'inpData' : 'inpStatus');
    if (this.io) this.io('inp', n, b);
    return b;
  }

  // A new host clock from here on (the card's CLKOUT, SPEC §4.7). Time already run keeps
  // its old rate: us() counts it from a base.
  setClock(hz) {
    this.usBase = this.us();
    this.cycBase = this.cpu.cycles;
    this.acc = 0;
    this.clockHz = hz;
    this.vdp.hostHz = hz;
  }

  // One CPU step, then the card catches up by the same time.
  step() {
    this.cpu.int = this.intWired && this.vdp.irq();
    const c = this.cpu.step();
    this.acc += c * 8 * DOT_HZ;
    const dots = Math.floor(this.acc / this.clockHz);
    this.acc -= dots * this.clockHz;
    this.vdp.advance(dots);
    if (this.qterm && this.cpu.q !== this.lastQ) {
      this.lastQ = this.cpu.q;
      this.qterm.edge(this.lastQ ? 1 : 0, this.us());
    }
    return c;
  }

  // Microseconds since power-on, from the CPU's machine cycles.
  us() { return (this.usBase || 0) + Math.floor((this.cpu.cycles - (this.cycBase || 0)) * 8 * 1e6 / this.clockHz); }

  run(cycles) {
    let n = 0;
    while (n < cycles) n += this.step();
    if (this.qterm) this.qterm.poll(this.us());
  }

  // Run until `count` more frames have finished (each at the start of vertical blank).
  runFrames(count = 1) {
    const target = this.vdp.frames + count;
    while (this.vdp.frames < target) this.step();
  }
}
