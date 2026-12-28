// CDP1802 CPU, instruction by instruction, counted in machine cycles (8 clocks each).
//
// Sources: RCA CDP1802/CDP1802C data sheet, File No. 1023 (Table I and its notes,
// pp. 10-13; signal descriptions, pp. 14-15), and Intersil CDP1802A, File Number 1305.2.
// Derived from the cycle-counted cores in jhitesma/cosmac-color-life, and checked
// instruction by instruction against Emma 02's CPU (model/emma/, `make emma`).
//
// The host supplies a bus:
//   read(addr) -> byte          memory read
//   write(addr, byte)           memory write
//   out(n, byte)                OUT n (n = 1-7): the byte from M(R(X)), N lines = n
//   inp(n) -> byte              INP n (n = 1-7), and 68 (n = 0, see below): the byte on the bus
//   ef(n) -> bool               EF1-EF4 flag, true when the flag is 1 (pin low, "EFn = VSS")
// and drives `cpu.int` (true while /INTERRUPT is low). Q is `cpu.q`.
//
// Not modelled: DMA (the VDP card uses none), the load mode, and clocks within a cycle.
//
// Opcode 68 is undefined in both data sheets (RCA p. 9 names "input instructions 69
// through 6F"). The 1802 takes the direction of an I/O transfer from bit N3 (RCA p. 14),
// and Emma 02 runs 68 as INP 0: an input cycle with N = 000, the undriven bus to M(R(X))
// and D. This model does the same (decided 2026-12-03, plans/outstanding-questions.md Q-10).

export class CPU1802 {
  constructor(bus) {
    this.bus = bus;
    this.r = new Uint16Array(16);
    this.d = 0; this.df = 0; this.t = 0;
    this.x = 0; this.p = 0; this.q = 0; this.ie = 1;
    this.idle = false;
    this.int = false;           // /INTERRUPT asserted (level, held by the host)
    this.cycles = 0;            // machine cycles since construction
    this.reset();
  }

  // RCA p. 15: reset clears I, N and Q and sets IE; the initialisation cycle that
  // follows clears X, P and R(0). D, DF, T and R(1)-R(F) keep whatever they held.
  reset() {
    this.x = 0; this.p = 0; this.r[0] = 0;
    this.q = 0; this.ie = 1; this.idle = false;
  }

  // Run one step and return its machine cycles: an interrupt response (1), one idle
  // cycle (1), or one instruction (2; 3 for long branches, long skips and NOP, the
  // only three-cycle instructions per Table I note 1).
  step() {
    if (this.int && this.ie) {          // S3: X,P -> T; 2 -> X; 1 -> P; 0 -> IE (RCA p. 14)
      this.t = (this.x << 4) | this.p;
      this.x = 2; this.p = 1; this.ie = 0;
      this.idle = false;
      this.cycles += 1;
      return 1;
    }
    if (this.idle) { this.cycles += 1; return 1; }   // IDL repeats S1 until an interrupt

    const bus = this.bus, r = this.r, P = this.p;
    const op = bus.read(r[P]);
    r[P] = (r[P] + 1) & 0xFFFF;
    const i = op >> 4, n = op & 15;
    let c = 2;

    switch (i) {
      case 0x0:                                       // IDL (00); LDN (01-0F)
        if (n === 0) this.idle = true;
        else this.d = bus.read(r[n]);
        break;
      case 0x1: r[n] = (r[n] + 1) & 0xFFFF; break;    // INC
      case 0x2: r[n] = (r[n] - 1) & 0xFFFF; break;    // DEC
      case 0x3: {                                     // short branches; 38 is SKP (NBR)
        // Note 2: the address byte replaces the low byte of the program counter, a branch
        // "within ... the page which holds the branching address".
        // The address byte is read whether or not the branch is taken (SKP too):
        // SingleStepTests/cdp1802, verified on a CDP1802ACE (model/sst/).
        const at = r[P], b = bus.read(at);
        if (n !== 8 && this.cond(n)) r[P] = (at & 0xFF00) | b;
        else r[P] = (at + 1) & 0xFFFF;
        break;
      }
      case 0x4: this.d = bus.read(r[n]); r[n] = (r[n] + 1) & 0xFFFF; break;   // LDA
      case 0x5: bus.write(r[n], this.d); break;                               // STR
      case 0x6: {
        const X = this.x;
        if (n === 0) { bus.read(r[X]); r[X] = (r[X] + 1) & 0xFFFF; }          // IRX (reads M(R(X)), model/sst/)
        else if (n < 8) { bus.out(n, bus.read(r[X])); r[X] = (r[X] + 1) & 0xFFFF; }   // OUT n
        else { const v = bus.inp(n - 8) & 0xFF; bus.write(r[X], v); this.d = v; }     // INP n; 68 as INP 0
        break;
      }
      case 0x7: this.op7(n); break;
      case 0x8: this.d = r[n] & 0xFF; break;          // GLO
      case 0x9: this.d = r[n] >> 8; break;            // GHI
      case 0xA: r[n] = (r[n] & 0xFF00) | this.d; break;          // PLO
      case 0xB: r[n] = (r[n] & 0x00FF) | (this.d << 8); break;   // PHI
      case 0xC: c = 3; this.opC(n); break;            // long branch, long skip, NOP
      case 0xD: this.p = n; break;                    // SEP
      case 0xE: this.x = n; break;                    // SEX
      case 0xF: this.opF(n); break;
    }
    this.cycles += c;
    return c;
  }

  // Short-branch condition for 3N, N != 8: 0-7 test, 9-F test the inverse.
  cond(n) {
    let t;
    switch (n & 7) {
      case 0: t = true; break;                        // BR (30); 38 handled as SKP
      case 1: t = this.q === 1; break;                // BQ / BNQ
      case 2: t = this.d === 0; break;                // BZ / BNZ
      case 3: t = this.df === 1; break;               // BDF / BNF
      default: t = !!this.bus.ef((n & 7) - 3);        // B1-B4 / BN1-BN4
    }
    return n < 8 ? t : !t;
  }

  op7(n) {
    const bus = this.bus, r = this.r, X = this.x, P = this.p;
    switch (n) {
      case 0x0: case 0x1: {                           // RET (70), DIS (71)
        const v = bus.read(r[X]); r[X] = (r[X] + 1) & 0xFFFF;
        this.x = v >> 4; this.p = v & 15; this.ie = n === 0 ? 1 : 0;
        break;
      }
      case 0x2: this.d = bus.read(r[X]); r[X] = (r[X] + 1) & 0xFFFF; break;   // LDXA
      case 0x3: bus.write(r[X], this.d); r[X] = (r[X] - 1) & 0xFFFF; break;   // STXD
      case 0x4: this.add(bus.read(r[X]), this.df); break;                     // ADC
      case 0x5: this.sub(bus.read(r[X]), this.d, this.df); break;             // SDB: M - D - !DF
      case 0x6: { const c = this.d & 1; this.d = (this.d >> 1) | (this.df << 7); this.df = c; break; }  // SHRC
      case 0x7: this.sub(this.d, bus.read(r[X]), this.df); break;             // SMB: D - M - !DF
      case 0x8: bus.write(r[X], this.t); break;                               // SAV
      case 0x9:                                                               // MARK
        this.t = (X << 4) | P; bus.write(r[2], this.t);
        this.x = P; r[2] = (r[2] - 1) & 0xFFFF;
        break;
      case 0xA: this.q = 0; break;                                            // REQ
      case 0xB: this.q = 1; break;                                            // SEQ
      case 0xC: this.add(this.imm(), this.df); break;                         // ADCI
      case 0xD: { const m = this.imm(); this.sub(m, this.d, this.df); break; }   // SDBI
      case 0xE: { const c = this.d >> 7; this.d = ((this.d << 1) | this.df) & 0xFF; this.df = c; break; }  // SHLC
      case 0xF: { const m = this.imm(); this.sub(this.d, m, this.df); break; }   // SMBI
    }
  }

  // Cx: C0-C3 and C9-CB long branch, C8 LSKP/NLBR, C4 NOP, the rest long skips.
  opC(n) {
    const bus = this.bus, r = this.r, P = this.p;
    let t = false;                                             // NOP (C4): never skips
    switch (n) {
      case 0x0: t = true; break;                               // LBR
      case 0x1: t = this.q === 1; break;                       // LBQ
      case 0x2: t = this.d === 0; break;                       // LBZ
      case 0x3: t = this.df === 1; break;                      // LBDF
      case 0x5: t = this.q === 0; break;                       // LSNQ
      case 0x6: t = this.d !== 0; break;                       // LSNZ
      case 0x7: t = this.df === 0; break;                      // LSNF
      case 0x8: t = true; break;                               // LSKP (NLBR)
      case 0x9: t = this.q === 0; break;                       // LBNQ
      case 0xA: t = this.d !== 0; break;                       // LBNZ
      case 0xB: t = this.df === 0; break;                      // LBNF
      case 0xC: t = this.ie === 1; break;                      // LSIE
      case 0xD: t = this.q === 1; break;                       // LSQ
      case 0xE: t = this.d === 0; break;                       // LSZ
      case 0xF: t = this.df === 1; break;                      // LSDF
    }
    // The bus as the real CPU drives it (SingleStepTests/cdp1802, verified on a
    // CDP1802ACE, model/sst/): a long branch reads both address bytes, taken or
    // not; a skip that skips reads the two bytes it skips; NOP and a skip that
    // doesn't skip read the byte after the opcode twice.
    const isBranch = n <= 3 || (n >= 9 && n <= 11);
    const at = r[P], next = (at + 1) & 0xFFFF;
    if (isBranch || t) {
      const hi = bus.read(at), lo = bus.read(next);
      r[P] = isBranch && t ? (hi << 8) | lo : (at + 2) & 0xFFFF;   // taken; or not taken, or skipped
    } else {
      bus.read(at); bus.read(at);
    }
  }

  opF(n) {
    const bus = this.bus, r = this.r;
    // F0-F7 take M(R(X)); F8-FF (except FE) take the immediate byte M(R(P)). F6/FE shift D.
    let m = 0;
    if (n === 6 || n === 14) { /* SHR, SHL: no memory operand */ }
    else if (n >= 8) m = this.imm();
    else m = bus.read(r[this.x]);
    switch (n & 7) {
      case 0: this.d = m; break;                               // LDX / LDI
      case 1: this.d |= m; break;                              // OR / ORI
      case 2: this.d &= m; break;                              // AND / ANI
      case 3: this.d ^= m; break;                              // XOR / XRI
      case 4: this.add(m, 0); break;                           // ADD / ADI
      case 5: this.sub(m, this.d, 1); break;                   // SD / SDI: M - D
      case 6:
        if (n === 6) { this.df = this.d & 1; this.d >>= 1; }              // SHR
        else { this.df = this.d >> 7; this.d = (this.d << 1) & 0xFF; }    // SHL
        break;
      case 7: this.sub(this.d, m, 1); break;                   // SM / SMI: D - M
    }
  }

  imm() { const r = this.r, v = this.bus.read(r[this.p]); r[this.p] = (r[this.p] + 1) & 0xFFFF; return v; }
  add(m, carry) { const s = m + this.d + carry; this.d = s & 0xFF; this.df = s >> 8; }
  // a - b - (not DF): DF = 1 means no borrow (Table I note).
  sub(a, b, df) { const s = a - b - (1 - df); this.d = s & 0xFF; this.df = s >= 0 ? 1 : 0; }

  state() {
    return { d: this.d, df: this.df, x: this.x, p: this.p, t: this.t, q: this.q, ie: this.ie,
             idle: this.idle ? 1 : 0, r: Array.from(this.r) };
  }
}
