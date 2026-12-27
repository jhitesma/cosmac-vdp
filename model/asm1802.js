// Two-pass CDP1802 assembler: a JavaScript port of tools/asm1802.py, so the browser
// page can assemble. `make test` checks that both give identical output for every
// .asm file in the repository; change them together.
//
// Syntax:  LABEL: MNEM operand ; comment
// Directives: .org EXPR  .page  .db a,"text",...  NAME = EXPR
// Expressions: integers (decimal, 0x.., $..), symbols, R0-RF, HIGH(x), LOW(x),
// ( ) and Python's operators and precedence: unary - + ~; * / // %; + -; << >>; &; ^; |.
// Short branches must stay in their 256-byte page.

const REGOPS = { LDN: 0x00, INC: 0x10, DEC: 0x20, LDA: 0x40, STR: 0x50, GLO: 0x80, GHI: 0x90,
  PLO: 0xA0, PHI: 0xB0, SEP: 0xD0, SEX: 0xE0 };
const IMPL = { IDL: 0x00, IRX: 0x60, RET: 0x70, DIS: 0x71, LDXA: 0x72, STXD: 0x73, ADC: 0x74, SDB: 0x75,
  SHRC: 0x76, SMB: 0x77, SAV: 0x78, MARK: 0x79, REQ: 0x7A, SEQ: 0x7B, SHLC: 0x7E, NOP: 0xC4,
  LDX: 0xF0, OR: 0xF1, AND: 0xF2, XOR: 0xF3, ADD: 0xF4, SD: 0xF5, SHR: 0xF6, SM: 0xF7, SHL: 0xFE,
  SKP: 0x38, LSNQ: 0xC5, LSNZ: 0xC6, LSNF: 0xC7, LSKP: 0xC8, LSIE: 0xCC, LSQ: 0xCD, LSZ: 0xCE, LSDF: 0xCF };
const IMM = { ADCI: 0x7C, SDBI: 0x7D, SMBI: 0x7F, LDI: 0xF8, ORI: 0xF9, ANI: 0xFA, XRI: 0xFB, ADI: 0xFC,
  SDI: 0xFD, SMI: 0xFF };
const SBR = { BR: 0x30, BQ: 0x31, BZ: 0x32, BDF: 0x33, B1: 0x34, B2: 0x35, B3: 0x36, B4: 0x37, BNQ: 0x39,
  BNZ: 0x3A, BNF: 0x3B, BN1: 0x3C, BN2: 0x3D, BN3: 0x3E, BN4: 0x3F };
const LBR = { LBR: 0xC0, LBQ: 0xC1, LBZ: 0xC2, LBDF: 0xC3, LBNQ: 0xC9, LBNZ: 0xCA, LBNF: 0xCB };

const hex4 = n => n.toString(16).toUpperCase().padStart(4, '0');

// Evaluate an expression as tools/asm1802.py's eval() would, for the subset it is used with.
export function evaluate(text, syms) {
  const toks = [];
  const re = /\s*(?:(0[xX][0-9A-Fa-f]+|0[bB][01]+|0[oO][0-7]+|\d+)|\$([0-9A-Fa-f]+)|([A-Za-z_]\w*)|(\/\/|<<|>>|\*\*|[-+*\/%&|^~()]))/y;
  let pos = 0;
  while (pos < text.length) {
    if (/^\s*$/.test(text.slice(pos))) break;
    re.lastIndex = pos;
    const m = re.exec(text);
    if (!m) throw new Error(`bad expression: ${text}`);
    pos = re.lastIndex;
    if (m[1] !== undefined) toks.push({ num: m[1].length > 1 && /^0[xbo]/i.test(m[1]) ? Number(m[1].toLowerCase()) : parseInt(m[1], 10) });
    else if (m[2] !== undefined) toks.push({ num: parseInt(m[2], 16) });
    else if (m[3] !== undefined) toks.push({ id: m[3] });
    else toks.push({ op: m[4] });
  }
  let i = 0;
  const peek = () => toks[i], take = () => toks[i++];
  const isOp = (t, ...ops) => t && t.op !== undefined && ops.includes(t.op);
  const floorDiv = (a, b) => { if (b === 0) throw new Error('division by zero'); return Math.floor(a / b); };
  const mod = (a, b) => { if (b === 0) throw new Error('division by zero'); return a - b * Math.floor(a / b); };
  const atom = () => {
    const t = take();
    if (!t) throw new Error(`bad expression: ${text}`);
    if (t.num !== undefined) return t.num;
    if (isOp(t, '(')) { const v = or(); if (!isOp(take(), ')')) throw new Error(`missing ) in ${text}`); return v; }
    if (t.id !== undefined) {
      if (/^R[0-9A-F]$/.test(t.id)) return parseInt(t.id[1], 16);
      if ((t.id === 'HIGH' || t.id === 'LOW') && isOp(peek(), '(')) {
        take(); const v = or();
        if (!isOp(take(), ')')) throw new Error(`missing ) in ${text}`);
        return t.id === 'HIGH' ? (v >> 8) & 0xFF : v & 0xFF;
      }
      if (Object.prototype.hasOwnProperty.call(syms, t.id)) return syms[t.id];
      throw new Error(`name '${t.id}' is not defined`);
    }
    throw new Error(`bad expression: ${text}`);
  };
  const unary = () => {
    if (isOp(peek(), '-')) { take(); return -unary(); }
    if (isOp(peek(), '+')) { take(); return unary(); }
    if (isOp(peek(), '~')) { take(); return ~unary(); }
    return power();
  };
  const power = () => { const a = atom(); if (isOp(peek(), '**')) { take(); return a ** unary(); } return a; };
  const term = () => {
    let v = unary();
    while (isOp(peek(), '*', '/', '//', '%')) {
      const op = take().op, b = unary();
      v = op === '*' ? v * b : op === '%' ? mod(v, b) : op === '//' ? floorDiv(v, b) : Math.trunc(v / b);
    }
    return v;
  };
  const sum = () => { let v = term(); while (isOp(peek(), '+', '-')) { const op = take().op, b = term(); v = op === '+' ? v + b : v - b; } return v; };
  const shift = () => { let v = sum(); while (isOp(peek(), '<<', '>>')) { const op = take().op, b = sum(); v = op === '<<' ? v * 2 ** b : Math.floor(v / 2 ** b); } return v; };
  const and = () => { let v = shift(); while (isOp(peek(), '&')) { take(); v &= shift(); } return v; };
  const xor = () => { let v = and(); while (isOp(peek(), '^')) { take(); v ^= and(); } return v; };
  const or = () => { let v = xor(); while (isOp(peek(), '|')) { take(); v |= xor(); } return v; };
  const v = or();
  if (i !== toks.length) throw new Error(`bad expression: ${text}`);
  return v;
}

// Assemble source text. Returns { out: Map(address -> byte), syms, listing }; throws
// Error('line N: ...') on the first error, as the Python version raises ValueError.
export function assemble(src) {
  const lines = src.split('\n');
  const syms = {};
  const parsed = [];
  lines.forEach((raw, idx) => {
    const n = idx + 1;
    const line = raw.match(/^(?:"[^"]*"|[^;"])*/)[0].replace(/\s+$/, '');   // drop ; comment, not inside "..."
    if (!line.trim()) { parsed.push([n, raw, null, null, null]); return; }
    let m = line.match(/^\s*([A-Za-z_]\w*)\s*=\s*(.+)$/);
    if (m) { parsed.push([n, raw, 'EQU', m[1], m[2]]); return; }
    let label = null, rest = line;
    m = line.match(/^\s*([A-Za-z_]\w*):\s*(.*)$/);
    if (m) { label = m[1]; rest = m[2]; }
    const t = rest.trim(), sp = t.search(/\s/);
    const mn = t ? (sp < 0 ? t : t.slice(0, sp)).toUpperCase() : null;
    const op = t && sp >= 0 ? t.slice(sp).trim() : '';
    parsed.push([n, raw, mn, label, op]);
  });

  const seen = new Map();   // a name defined twice is an error: the later one would silently win (Q-10)
  for (const [n, , , label] of parsed) {
    if (label === null) continue;
    if (seen.has(label)) throw new Error(`line ${n}: ${label} already defined on line ${seen.get(label)}`);
    seen.set(label, n);
  }
  let out, listing;
  for (const pas of [1, 2]) {
    let pc = 0; out = new Map(); listing = [];
    const ev = e => evaluate(e, syms);
    for (const [n, raw, mn, label, op] of parsed) {
      try {
        const start = pc;
        if (mn === 'EQU') {
          try { syms[label] = ev(op); } catch (err) { if (pas === 2) throw err; }
          listing.push([null, [], raw]); continue;
        }
        if (label) syms[label] = pc;
        if (mn === null) { listing.push([label ? pc : null, [], raw]); continue; }
        let bytes = [];
        if (mn === '.ORG') { pc = ev(op); listing.push([null, [], raw]); continue; }
        if (mn === '.PAGE') { pc = (pc + 255) & ~255; listing.push([null, [], raw]); continue; }
        if (mn === '.DB') {
          for (const m of op.matchAll(/\s*("[^"]*"|[^,]+)/g)) {
            const t = m[1].trim();
            if (t.startsWith('"')) for (const c of t.slice(1, -1)) bytes.push(c.charCodeAt(0) & 0xFF);
            else bytes.push(pas === 2 ? ev(t) & 0xFF : 0);
          }
        } else {
          const val = e => { if (pas === 1) { try { return ev(e); } catch { return 0; } } return ev(e); };
          if (mn in REGOPS) {
            const r = val(op);
            if (mn === 'LDN' && r === 0 && pas === 2) throw new Error(`line ${n}: LDN R0 is IDL`);
            bytes = [REGOPS[mn] | (r & 15)];
          } else if (mn in IMPL) bytes = [IMPL[mn]];
          else if (mn in IMM) bytes = [IMM[mn], val(op) & 0xFF];
          else if (mn === 'OUT' || mn === 'INP') {
            const port = val(op);
            if (pas === 2 && !(port >= 1 && port <= 7)) throw new Error(`line ${n}: ${mn} port ${port} outside 1-7`);
            bytes = [(mn === 'OUT' ? 0x60 : 0x68) | (port & 7)];
          } else if (mn in SBR) {
            const t = val(op);
            if (pas === 2 && ((pc + 1) >> 8) !== (t >> 8))
              throw new Error(`line ${n}: short branch ${mn} ${op} from ${hex4(pc)} to ${hex4(t)} crosses page`);
            bytes = [SBR[mn], t & 0xFF];
          } else if (mn in LBR) { const t = val(op); bytes = [LBR[mn], (t >> 8) & 0xFF, t & 0xFF]; }
          else throw new Error(`line ${n}: unknown ${mn}`);
        }
        if (pas === 2) bytes.forEach((b, k) => {
          if (out.has(pc + k)) throw new Error(`line ${n}: overlap at ${hex4(pc + k)}`);
          out.set(pc + k, b);
        });
        listing.push([start, bytes, raw]);
        pc += bytes.length;
      } catch (err) {
        if (/^line /.test(err.message)) throw err;
        throw new Error(`line ${n}: ${err.message}`);
      }
    }
  }
  return { out, syms, listing };
}

// The listing text, as tools/asm1802.py writes it.
export function listingText(listing) {
  return listing.map(([a, bs, raw]) => {
    const h = bs.map(b => b.toString(16).toUpperCase().padStart(2, '0')).join(' ');
    return a !== null ? `${hex4(a)}  ${h.padEnd(9)} ${raw}` : `${''.padEnd(4)}  ${''.padEnd(9)} ${raw}`;
  }).join('\n');
}

// The JSON tools/asm1802.py writes: a 2 KiB ROM image, symbols, listing, bytes used.
export function toRomJson({ out, syms, listing }) {
  const top = Math.max(...out.keys()) + 1;
  if (top > 2048) throw new Error('ROM overflow');
  // gaps are 00, as a DMA load or cleared RAM leaves them (asm1802.py)
  const rom = Array.from({ length: 2048 }, (_, i) => (out.has(i) ? out.get(i) : 0x00));
  return { rom, syms, listing: listingText(listing), used: out.size };
}
