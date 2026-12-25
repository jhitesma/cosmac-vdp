// The book's test bench: an AVI ELF II on the reference model, as the
// emulator page and the book's readers see it.
//
//   CDP1802 at 1.79 MHz (3.579545 MHz / 2), 32K of RAM (the program at
//   0000, everything else 00 as a DMA load leaves it), the COSMAC VDP on
//   ports 2 (data) and 3 (control) with /FLAG on EF2 and /INT on INTERRUPT,
//   the keypad on INP 4 (MM74C922 last key in D0-D3, 74C173 the key before
//   in D4-D7, no key-down signal), IN on EF4, the two-digit hex display on
//   OUT 4, and Q decoded by the card's Q terminal (SPEC.md 3.5).
//
// Use from a chapter's test (node:test, run with `node --test book/test/`):
//
//   import { elf, example, lib, checkListings } from './harness.mjs';
//   const e = elf(example('ch04-branches', 'blink.asm'));
//   e.run({ s: 2 });
//   assert.equal(e.hex, 0x02);
//
// Time is counted in machine cycles (8 clocks, 4.47 us); the book's prose
// unit, the instruction time, is two of them (e.it).
import { readFileSync, writeFileSync, mkdirSync, existsSync, readdirSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { deflateSync } from 'node:zlib';
import assert from 'node:assert/strict';
import { assemble } from '../../model/asm1802.js';
import { Machine } from '../../model/machine.js';
import { VDP, W, H } from '../../model/vdp.js';

export const BOOK = join(dirname(fileURLToPath(import.meta.url)), '..');
export const ROOT = join(BOOK, '..');
export const CLOCK = 3_579_545 / 2;                           // Hz
export const MC_PER_S = CLOCK / 8;                            // machine cycles a second
export const MC_US = 1e6 / MC_PER_S;                          // 4.4698 us
export const FRAME_MC = MC_PER_S / (25_175_000 / (800 * 525));   // 3,732.4 machine cycles
export const FRAME_IT = FRAME_MC / 2;                         // 1,866.2 instruction times
export const RAM = 0x8000;                                    // a 32K ELF II

// ---- sources ----

// The text of book/examples/<slug>/<name>
export function example(slug, name) {
  return readFileSync(join(BOOK, 'examples', slug, name), 'utf8');
}
// The text of a shared routine, book/lib/<name>.asm
export function lib(name) {
  return readFileSync(join(BOOK, 'lib', name.endsWith('.asm') ? name : name + '.asm'), 'utf8');
}
// Every example file of a chapter
export function examples(slug) {
  const d = join(BOOK, 'examples', slug);
  return existsSync(d) ? readdirSync(d).filter(f => f.endsWith('.asm')).sort() : [];
}

// Assemble as the emulator does, and refuse what would mislead a reader:
// a label or constant defined twice (the assembler takes the last one
// silently) and bytes at or above 0x8000 (outside a 32K ELF II).
export function build(src, { ram = RAM } = {}) {
  const seen = new Map();
  src.split('\n').forEach((raw, i) => {
    const line = raw.match(/^(?:"[^"]*"|[^;"])*/)[0];
    const m = line.match(/^\s*([A-Za-z_]\w*)\s*(?::|=)/);
    if (!m) return;
    if (seen.has(m[1])) throw new Error(`line ${i + 1}: ${m[1]} is already defined on line ${seen.get(m[1])}`);
    seen.set(m[1], i + 1);
  });
  const r = assemble(src);
  for (const a of r.out.keys()) if (a >= ram) throw new Error(`byte at ${hex4(a)}: outside ${ram >> 10}K of RAM`);
  return r;
}

const hex4 = n => '0x' + n.toString(16).toUpperCase().padStart(4, '0');

// ---- the machine ----

export function elf(src, opts = {}) { return new Elf(src, opts); }

export class Elf {
  // src: assembly text. opts.ram: RAM size (default 32K); opts.switches:
  // the starting INP 4 byte; opts.qterm: decode Q (default true).
  constructor(src, { ram = RAM, switches = 0, qterm = true } = {}) {
    const { out, syms, listing } = build(src, { ram });
    this.out = out; this.syms = syms; this.listing = listing; this.ram = ram;
    this.io = { byte: switches & 0xFF, held: false, hex: 0 };
    this.hexLog = [];                   // every OUT 4: { v, mc }
    this.qLog = [];                     // every change of Q: { q, mc }
    this.termBytes = [];                // every byte the Q terminal decoded
    this.outside = 0;                   // memory accesses at or above `ram`
    const host = {
      inp: n => (n === 4 ? this.io.byte : undefined),
      ef: n => n === 4 && this.io.held,
      out: (n, v) => { if (n === 4) { this.io.hex = v; this.hexLog.push({ v, mc: this.m.cpu.cycles }); } },
    };
    const m = this.m = new Machine({ clockHz: CLOCK, qterm, host });
    m.vdp.renderLine = () => {};        // drawn on demand by render()
    for (const [a, b] of out) m.mem[a] = b;
    const bus = m.cpu.bus, rd = bus.read, wr = bus.write;
    bus.read = a => { if (a >= ram) this.outside++; return rd(a); };
    bus.write = (a, v) => { if (a >= ram) this.outside++; wr(a, v); };
    if (m.qterm) {
      const emit = m.qterm.emit.bind(m.qterm);
      m.qterm.emit = bytes => { this.termBytes.push(...bytes); emit(bytes); };
    }
    this.lastQ = 0;
  }

  get cpu() { return this.m.cpu; }
  get vdp() { return this.m.vdp; }
  get mem() { return this.m.mem; }
  get mc() { return this.m.cpu.cycles; }        // machine cycles since power-on
  get it() { return this.m.cpu.cycles / 2; }    // instruction times
  get us() { return this.m.cpu.cycles * MC_US; }
  get frames() { return this.m.vdp.frames; }
  get hex() { return this.io.hex; }             // what the hex display shows
  get q() { return this.m.cpu.q; }
  get idle() { return this.m.cpu.idle; }        // stopped at IDL
  get pc() { return this.m.cpu.r[this.m.cpu.p]; }
  // The text the Q terminal has received, as a string (CR LF kept)
  get term() { return String.fromCharCode(...this.termBytes); }

  // A symbol's value (a label or constant), or throw
  sym(name) {
    if (!(name in this.syms)) throw new Error(`no symbol ${name}`);
    return this.syms[name];
  }
  r(n) { return this.m.cpu.r[n]; }
  get d() { return this.m.cpu.d; }
  get df() { return this.m.cpu.df; }
  peek(addr, len = 1) {
    const a = typeof addr === 'string' ? this.sym(addr) : addr;
    return len === 1 ? this.m.mem[a] : Array.from(this.m.mem.subarray(a, a + len));
  }
  poke(addr, ...bytes) {
    const a = typeof addr === 'string' ? this.sym(addr) : addr;
    bytes.flat().forEach((b, i) => { this.m.mem[a + i] = b; });
  }

  // ---- the front panel ----
  // A key on the keypad: the byte INP 4 reads moves the last key up a nibble
  key(k) { this.io.byte = ((this.io.byte << 4) | (k & 15)) & 0xFF; }
  // Keys from a string of hex digits ('946'), each followed by `gap` frames
  keys(str, { gap = 6 } = {}) {
    for (const c of str.replace(/\s/g, '')) { this.key(parseInt(c, 16)); this.run({ frames: gap }); }
  }
  // The emulator's toggle switches: the same INP 4 byte, set outright
  switches(byte) { this.io.byte = byte & 0xFF; }
  holdIN(down = true) { this.io.held = down; }
  // IN pressed for `frames` frames, then released and `after` frames run
  pressIN(frames = 3, after = 3) {
    this.io.held = true; this.run({ frames });
    this.io.held = false; this.run({ frames: after });
  }

  // ---- running ----
  step() {
    const c = this.m.step();
    if (this.m.cpu.q !== this.lastQ) { this.lastQ = this.m.cpu.q; this.qLog.push({ q: this.lastQ, mc: this.m.cpu.cycles }); }
    return c;
  }
  // Run for a time: { mc } machine cycles, { it } instruction times, { us },
  // { ms }, { s } seconds or { frames } (whole frames, to each vertical blank)
  run(t) {
    if (t.frames !== undefined) {
      const end = this.m.vdp.frames + t.frames;
      while (this.m.vdp.frames < end) this.step();
    } else {
      const mc = t.mc ?? (t.it !== undefined ? t.it * 2 :
        (t.us ?? (t.ms !== undefined ? t.ms * 1e3 : t.s * 1e6)) / MC_US);
      const end = this.m.cpu.cycles + mc;
      while (this.m.cpu.cycles < end) this.step();
    }
    this.flush();
    return this;
  }
  // Step until f(this) is true (checked after every instruction), for at
  // most `frames` frames. Returns whether it came true.
  until(f, { frames = 600 } = {}) {
    const end = this.m.vdp.frames + frames;
    let ok = false;
    while (this.m.vdp.frames < end) { this.step(); if (f(this)) { ok = true; break; } }
    this.flush();
    return ok;
  }
  // Until the program counter reaches a label or address (before that
  // instruction runs)
  untilPC(at, opts) {
    const a = typeof at === 'string' ? this.sym(at) : at;
    if (this.pc === a) return true;
    return this.until(e => e.pc === a, opts);
  }
  // Until the CPU stops at an IDL
  untilIdle(opts) { return this.until(e => e.idle, opts); }
  // Machine cycles from reaching `from` to reaching `to` (labels or addresses)
  cyclesBetween(from, to, opts) {
    assert.ok(this.untilPC(from, opts), `never reached ${from}`);
    const t0 = this.mc;
    this.step();
    assert.ok(this.untilPC(to, opts), `never reached ${to}`);
    return this.mc - t0;
  }
  // The work in each of the next `frames` frames, in instruction times:
  // the frame's time less the time the program counter spent in
  // [waitFrom, waitTo) (labels or addresses: the wait routine, e.g. from
  // 'WAITVB' up to the label after it). Each frame runs from one vertical
  // blank to the next.
  work({ waitFrom, waitTo, frames = 60 }) {
    const a = typeof waitFrom === 'string' ? this.sym(waitFrom) : waitFrom;
    const b = typeof waitTo === 'string' ? this.sym(waitTo) : waitTo;
    const out = [];
    for (let f = 0; f < frames; f++) {
      const end = this.m.vdp.frames + 1, t0 = this.mc;
      let waiting = 0;
      while (this.m.vdp.frames < end) {
        const pc = this.pc, c = this.step();
        if (pc >= a && pc < b) waiting += c;
      }
      out.push((this.mc - t0 - waiting) / 2);
    }
    this.flush();
    return out;
  }
  // Let the Q terminal finish a character in progress
  flush() { if (this.m.qterm) this.m.qterm.poll(this.m.us()); }

  // ---- the card ----
  reg(n) { return this.m.vdp.regs[n]; }          // as written (shadowed: pending)
  active(n) { return this.m.vdp.active[n]; }     // as on screen
  get vram() { return this.m.vdp.vram; }
  get pal() { return this.m.vdp.pal; }           // 768 bytes, R G B per entry
  // Characters from a text map (default: the power-on one at 0x00000, 160
  // bytes a row, as the Q terminal writes it)
  screenText(row, col = 0, len = 80, { base = 0, stride = 160 } = {}) {
    let s = '';
    for (let i = 0; i < len; i++) s += String.fromCharCode(this.m.vdp.vram[base + row * stride + (col + i) * 2]);
    return s;
  }
  // The whole text screen as lines, trailing spaces removed
  screenLines({ rows = 30, cols = 80, base = 0, stride = 160 } = {}) {
    const out = [];
    for (let y = 0; y < rows; y++) out.push(this.screenText(y, 0, cols, { base, stride }).replace(/[\s\0]+$/, ''));
    return out;
  }
  // The picture with the registers as they are now: RGBA, 640 x 480
  render() {
    const v = this.m.vdp, draw = VDP.prototype.renderLine.bind(v);
    for (let y = 0; y < H; y++) draw(y);
    return v.frame;
  }
  pixel(x, y) {
    const f = this.render(), i = (y * W + x) * 4;
    return [f[i], f[i + 1], f[i + 2]];
  }
  savePNG(path) {
    mkdirSync(dirname(path), { recursive: true });
    writeFileSync(path, png(this.render(), W, H));
  }
}

// ---- the pages ----

const unescape = t => t.replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"')
  .replace(/&#39;/g, "'").replace(/&amp;/g, '&');

// The listings of book/out/<slug>.html: [{ file, from, kind, text }]
export function listings(slug) {
  const html = readFileSync(join(BOOK, 'out', slug + '.html'), 'utf8');
  const out = [];
  for (const m of html.matchAll(/<div class="listing"([^>]*)>\s*<pre>([\s\S]*?)<\/pre>/g)) {
    const attr = k => (m[1].match(new RegExp(`data-${k}="([^"]*)"`)) || [])[1];
    out.push({ file: attr('file'), from: attr('from'), kind: attr('kind'), text: unescape(m[2]) });
  }
  return out;
}

// Check every listing of a chapter against book/examples/<slug>/:
// data-file="x.asm" must be the whole file (its final newline aside),
// data-from="x.asm" a run of whole lines of it; data-kind="other" (not a
// program: a hex dump, terminal output) is not checked. Returns the count.
export function checkListings(slug) {
  const ls = listings(slug);
  for (const l of ls) {
    if (l.kind === 'other') continue;
    const name = l.file ?? l.from;
    assert.ok(name, `${slug}: a listing with neither data-file nor data-from:\n${l.text.slice(0, 200)}`);
    const file = example(slug, name);
    if (l.file) assert.equal(l.text, file.replace(/\n$/, ''), `${slug}: the listing of ${name} differs from the file`);
    else assert.ok(('\n' + file).includes('\n' + l.text.replace(/\n$/, '') + '\n'), `${slug}: an excerpt is not in ${name}:\n${l.text.slice(0, 200)}`);
  }
  return ls.length;
}

// Check that a program contains a shared routine exactly as book/lib has it
export function assertLib(src, name) {
  const want = lib(name).replace(/\n$/, '');
  assert.ok(src.includes(want), `the copy of lib/${name}.asm differs from the book's`);
}

// ---- pictures ----

// PNG of RGBA pixels (8-bit, one IDAT), as tools/scene-snap.mjs writes them
export function png(rgba, w, h) {
  const raw = Buffer.alloc((w * 4 + 1) * h);
  for (let y = 0; y < h; y++) Buffer.from(rgba.buffer, rgba.byteOffset + y * w * 4, w * 4).copy(raw, y * (w * 4 + 1) + 1);
  const chunk = (type, data) => {
    const b = Buffer.alloc(12 + data.length);
    b.writeUInt32BE(data.length, 0); b.write(type, 4, 'ascii'); data.copy(b, 8);
    b.writeUInt32BE(crc32(b.subarray(4, 8 + data.length)), 8 + data.length);
    return b;
  };
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(w, 0); ihdr.writeUInt32BE(h, 4); ihdr[8] = 8; ihdr[9] = 6;
  return Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), chunk('IHDR', ihdr),
    chunk('IDAT', deflateSync(raw)), chunk('IEND', Buffer.alloc(0))]);
}
function crc32(buf) {
  let c = ~0;
  for (const b of buf) { c ^= b; for (let k = 0; k < 8; k++) c = (c >>> 1) ^ (0xEDB88320 & -(c & 1)); }
  return ~c >>> 0;
}
