#!/usr/bin/env python3
"""Cycle-level check (Q-28; run after make fw:
  python3 firmware/test/piosim.py build/fw/bus.pio.h [1.79,3.2,6.4], ~1.5 min)
of PIO0's bus_fetch + bus_inp (firmware/src/bus.pio)
against an 1802 bus waveform. Reads the assembled words from bus.pio.h,
applies bus.c's patches (table for P, delays from clk_sys) and runs both
state machines at clk_sys, one step per PIO cycle, inputs through the
2-flop synchroniser. Checks every INP to the card is driven within 200 ns
of N (the last N line valid) with the right byte at TPB, and that D0-D7
are never driven in any other cycle (beyond N clearing + a margin)."""
import random, re, sys

HDR = sys.argv[1] if len(sys.argv) > 1 else 'build/fw/bus.pio.h'
src = open(HDR).read()

def prog(name):
    body = src[src.index(f'{name}_program_instructions[] = {{'):]
    body = body[:body.index('};')]
    words = [int(w, 16) for w in re.findall(r'0x([0-9a-f]{4}),', body)]
    offs = {m[0]: int(m[1]) for m in re.findall(rf'#define {name}_offset_(\w+) (\d+)u', src)}
    wt = int(re.search(rf'#define {name}_wrap_target (\d+)', src)[1])
    wr = int(re.search(rf'#define {name}_wrap (\d+)', src)[1])
    return words, offs, wt, wr

CLK = 252e6
NS = 1e9 / CLK

def build(P):
    fw, fo, fwt, fwr = prog('bus_fetch')
    iw, io, iwt, iwr = prog('bus_inp')
    mem = [0] * 32
    mem[:len(fw)] = fw
    off = len(fw)
    # relocate bus_inp's jmps
    for i, w in enumerate(iw):
        if (w >> 13) == 0:
            w = (w & ~0x1F) | ((w & 0x1F) + off)
        mem[off + i] = w
    def delay(at, ns):
        c = min(31, int(CLK * ns / 1e9))
        mem[at] = (mem[at] & ~(0x1F << 8)) | c << 8
    delay(fo['sample_delay'], 100)
    delay(off + io['drive_delay'], 40)
    delay(off + io['done'], 31 / NS * NS * 0 + 123.0)   # HOLD release
    tbl = [fo['top']] * 8
    tbl[P] = tbl[P + 1] = fo['check']
    for n in range(8):
        mem[n] = (0 << 13) | tbl[n]                      # jmp always
    return mem, (fwt, fwr), (off + iwt, off + iwr), off + io['top'], fo['top']

class SM:
    def __init__(s, mem, wrap, pc, in_base, in_count, jmp_pin, out_base, set_base):
        s.mem, s.wt, s.wr = mem, wrap[0], wrap[1]
        s.pc, s.x, s.y, s.osr, s.osr_cnt = pc, 0, 0, 0, 32
        s.in_base, s.in_count, s.jmp_pin = in_base, in_count, jmp_pin
        s.out_base, s.set_base = out_base, set_base
        s.delay = 0
        s.rx = [0, 0, 0, 0]
    def pins(s, g):                       # g: dict gpio -> level (synchronised)
        v = 0
        for i in range(32):
            gp = 16 + ((s.in_base - 16 + i) % 32)
            if g.get(gp, 0): v |= 1 << i
        if s.in_count < 32: v &= (1 << s.in_count) - 1
        return v
    def step(s, g, irq, outp):
        if s.delay:
            s.delay -= 1; return
        w = s.mem[s.pc]
        op, dl, a = w >> 13, (w >> 8) & 0x1F, w & 0xFF
        nxt = s.wt if s.pc == s.wr else s.pc + 1
        stall = False
        if op == 0:                                     # jmp
            cond, addr = (a >> 5) & 7, a & 0x1F
            take = {0: True, 1: s.x == 0, 3: s.y == 0, 4: s.y != 0, 5: s.x != s.y,
                    6: bool(g.get(s.jmp_pin, 0))}.get(cond)
            if cond == 4:
                take = s.y != 0; s.y = (s.y - 1) & 0xFFFFFFFF
            if take is None: raise ValueError(f'jmp cond {cond}')
            if take: nxt = addr
        elif op == 1:                                   # wait
            pol, src_, idx = (a >> 7) & 1, (a >> 5) & 3, a & 0x1F
            if src_ == 1:
                lvl = (s.pins(g) >> idx) & 1 if s.in_count == 32 or idx < s.in_count else 0
                stall = lvl != pol
            elif src_ == 2:
                if pol:
                    stall = not irq[idx & 7]
                    if not stall: irq[idx & 7] = False
                else:
                    stall = irq[idx & 7]
            else: raise ValueError('wait src')
        elif op == 3:                                   # out
            dst, cnt = (a >> 5) & 7, (a & 0x1F) or 32
            v = s.osr & ((1 << cnt) - 1) if cnt < 32 else s.osr
            s.osr = (s.osr >> cnt) if cnt < 32 else 0
            if dst == 0: outp['dout'] = v & 0xFF
            elif dst == 2: s.y = v
            elif dst == 3: pass
            elif dst == 5: nxt = v
            else: raise ValueError(f'out dst {dst}')
        elif op == 4 and (w & 0x10) and (w & 0x80):    # mov osr, rxfifo[]
            idx = (w & 3) if (w & 8) else (s.y & 3)
            s.osr = s.rx[idx]
        elif op == 5:                                   # mov
            dst, mop, srcm = (a >> 5) & 7, (a >> 3) & 3, a & 7
            if True:
                sv = {0: lambda: s.pins(g), 1: lambda: s.x, 2: lambda: s.y, 3: lambda: 0,
                      7: lambda: s.osr}[srcm]()
                if mop == 1: sv = ~sv & 0xFFFFFFFF
                if dst == 0: outp['dout'] = sv & 0xFF
                elif dst == 1: s.x = sv
                elif dst == 2: s.y = sv
                elif dst == 7: s.osr = sv
                else: raise ValueError(f'mov dst {dst}')
        elif op == 6:                                   # irq
            if (a >> 5) & 3 == 0: irq[a & 7] = True
            else: raise ValueError('irq mode')
        elif op == 7:                                   # set
            dst, v = (a >> 5) & 7, a & 0x1F
            if dst == 0: outp['doe'] = v & 1
            elif dst == 1: s.x = v
            elif dst == 2: s.y = v
            else: raise ValueError('set dst')
        else: raise ValueError(f'op {op}')
        if stall: return
        s.pc = nxt
        s.delay = dl

def waveform(f_host, P, rng, n_instr=150):
    """List of (start_ns, end_ns, kind, n, byte_at_tpb, expect) machine cycles,
    and functions giving each signal at time t."""
    T = 1e9 / f_host
    cycles = []
    t = 2000.0
    data = {P: 0xA5, P + 1: 0x3C}
    def add(kind, n=0, byte=None):
        nonlocal t
        cycles.append(dict(t0=t, kind=kind, n=n, byte=byte if byte is not None else rng.randrange(256)))
        t += 8 * T
    for _ in range(n_instr):
        r = rng.random()
        if r < 0.25:
            pn = rng.choice([P, P + 1]); add('fetch', byte=0x68 | pn); add('inp_us', n=pn)
        elif r < 0.35:
            pn = rng.choice([P, P + 1]); add('fetch', byte=0x60 | pn); add('out', n=pn, byte=rng.choice([0x6A, 0x6B, 0x68 | P, rng.randrange(256)]))
        elif r < 0.45:
            po = 7 if P < 5 else 1
            add('fetch', byte=0x68 | po); add('inp_other', n=po, byte=rng.choice([0x6A, 0x6B, 0x68 | P, 0x68 | (P + 1)]))
        elif r < 0.5:
            po = 7 if P < 5 else 1
            add('fetch', byte=0x60 | po); add('out', n=po, byte=0x68 | P)
        elif r < 0.55:                                  # 1804-6 RLXA 68 6N: fetch, fetch, executes with N = 0
            add('fetch', byte=0x68); add('fetch', byte=0x68 | P)
            for _ in range(3): add('mem', byte=rng.randrange(256))
        elif r < 0.62:
            add('dma', byte=rng.choice([0x68 | P, 0x68 | (P + 1), rng.randrange(256)]))
        elif r < 0.7:                                   # a long branch: three cycles
            add('fetch', byte=0xC0); add('mem', byte=0x6A); add('mem', byte=0x6B)
        else:
            add('fetch', byte=rng.choice([0x30, 0xF8, 0x4A, 0x5A])); add('mem', byte=rng.choice([0x6A, 0x6B, rng.randrange(256)]))
    return cycles, T, data

def run(f_host, P, seed, nskew):
    rng = random.Random(seed)
    cycles, T, data = waveform(f_host, P, rng)
    mem, fwrap, iwrap, ipc, fpc = build(P)
    fetch = SM(mem, fwrap, fpc, 20, 32, 41, 31, 43); fetch.x = 13
    inp = SM(mem, iwrap, ipc, 28, 3, 41, 31, 43)
    inp.rx[P & 3] = data[P]; inp.rx[(P + 1) & 3] = data[P + 1]
    irq = [False] * 8
    outp = {'dout': 0, 'doe': 0}
    D_TPB = 60.0                                        # TPB edges after the clock
    D_N = 150.0                                         # N valid after 0.0
    ACC = 2 * T                                         # memory data valid this long into a read
    skew = [rng.uniform(0, nskew) for _ in range(3)]
    end = cycles[-1]['t0'] + 8 * T
    for _ in range(4): cycles.append(dict(t0=end, kind='mem', n=0, byte=0)); end += 8 * T
    errs = []
    sync = [dict(), dict()]
    doe_on_at = None
    starts = [c['t0'] for c in cycles]
    import bisect
    def cyc_at(t):
        i = bisect.bisect_right(starts, t) - 1
        return cycles[i] if i >= 0 else None, i
    drives = []                                         # (on_t, off_t, value_at_tpb)
    t = 0.0
    tpb_val = {}
    while t < end:
        c, i = cyc_at(t)
        g = {}
        if c:
            ph = t - c['t0']
            g[41] = int(6.5 * T + D_TPB <= ph < 7.5 * T + D_TPB)
            # N: this cycle's N from 0.0 + D_N; the previous cycle's until 0.0 + D_N
            prev = cycles[i - 1] if i > 0 else None
            for b in range(3):
                cur = (c['n'] >> b) & 1 if ph >= D_N + skew[b] else ((prev['n'] >> b) & 1 if prev else 0)
                g[28 + b] = cur
            # D: card drive wins (DOE), else the cycle's byte once valid, else previous
            if outp['doe']:
                d = outp['dout']
            elif c['kind'] in ('inp_other',):
                d = c['byte'] if ph >= D_N + 30 else rng.randrange(256)
            elif c['kind'] == 'inp_us':
                d = 0xFF                                # nobody drives: pull-ups
            else:
                d = c['byte'] if ph >= ACC else rng.randrange(256)
            for b in range(8): g[20 + b] = (d >> b) & 1
        # synchroniser: 2 PIO cycles
        sync.append(g); gs = sync.pop(0)
        for sm in (fetch, inp):
            sm.step(gs, irq, outp)
        # record
        if outp['doe'] and doe_on_at is None:
            doe_on_at = t
        if not outp['doe'] and doe_on_at is not None:
            drives.append((doe_on_at, t, tpb_val.get(doe_on_at)))
            doe_on_at = None
        if c and outp['doe'] and abs((t - c['t0']) - (7.0 * T + D_TPB)) < NS / 2 + 0.01:
            tpb_val[doe_on_at] = (i, outp['dout'])
        t += NS
    # check
    used = set()
    for (on, off, tv) in drives:
        c, i = cyc_at(on)
        if c['kind'] != 'inp_us':
            # a drive that started in the tail of our INP (N still set) belongs to it
            ctx = ' '.join(f'{x["kind"]}:{x["n"]}:{x["byte"]:02X}' for x in cycles[max(0, i - 3):i + 1])
            errs.append(f'drove in a {c["kind"]} cycle at {on - c["t0"]:.0f} ns into it, {off - on:.0f} ns [{ctx}]')
            continue
        nvalid = c['t0'] + D_N + max(skew)
        lat = on - nvalid + 15                          # + U5 / U4 enable (~15 ns)
        if lat > 200: errs.append(f'INP {c["n"]}: driven {lat:.0f} ns after N')
        if tv is None or tv[0] != i:
            errs.append(f'INP {c["n"]}: not driven at TPB')
        elif tv[1] != data[c['n']]:
            errs.append(f'INP {c["n"]}: {tv[1]:02X} at TPB, want {data[c["n"]]:02X}')
        nclear = c['t0'] + 8 * T + D_N
        if off > nclear + 200: errs.append(f'INP {c["n"]}: held {off - nclear:.0f} ns after N cleared')
        used.add(i)
        c['lat'] = lat
    for i, c in enumerate(cycles):
        if c['kind'] == 'inp_us' and i not in used:
            errs.append(f'INP {c["n"]} at cycle {i} not answered')
    lats = [c['lat'] for c in cycles if 'lat' in c]
    n_inp = sum(c['kind'] == 'inp_us' for c in cycles)
    return errs, n_inp, (min(lats), max(lats)) if lats else (0, 0)

if __name__ == '__main__':
    bad = 0
    for f in [float(x) * 1e6 for x in (sys.argv[2].split(',') if len(sys.argv) > 2 else ['1.79', '3.2', '6.4'])]:
        for P in (1, 2, 3, 6):
            for seed in range(2):
                for nskew in (0, 40):
                    errs, n, (lo, hi) = run(f, P, seed * 7 + P, nskew)
                    tag = f'{f/1e6:.2f} MHz P={P} seed {seed} skew {nskew:2d}'
                    if errs:
                        bad += 1
                        print(f'FAIL {tag}: {len(errs)} errors, first: {errs[:3]}')
                    elif seed == 0:
                        print(f'ok   {tag}: {n} INPs, driven {lo:.0f}-{hi:.0f} ns after N')
    print('ALL PASS' if not bad else f'{bad} runs failed')
