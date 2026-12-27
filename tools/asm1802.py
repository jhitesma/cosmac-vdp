#!/usr/bin/env python3
"""Small two-pass CDP1802 assembler.
Syntax:  LABEL: MNEM operand ; comment
Directives: .org EXPR  .page  .db a,"text",...  NAME = EXPR
Expressions: Python syntax with symbols, HIGH(x), LOW(x).
Short branches are checked for same-page targets.
usage: asm1802.py SRC OUT.json (a 2 KiB ROM image) or SRC OUT.hex (Intel HEX, any size)"""
import sys, re, json

REG = {'IDL':None}
REGOPS = {'LDN':0x00,'INC':0x10,'DEC':0x20,'LDA':0x40,'STR':0x50,'GLO':0x80,'GHI':0x90,
          'PLO':0xA0,'PHI':0xB0,'SEP':0xD0,'SEX':0xE0}
IMPL = {'IDL':0x00,'IRX':0x60,'RET':0x70,'DIS':0x71,'LDXA':0x72,'STXD':0x73,'ADC':0x74,'SDB':0x75,
        'SHRC':0x76,'SMB':0x77,'SAV':0x78,'MARK':0x79,'REQ':0x7A,'SEQ':0x7B,'SHLC':0x7E,'NOP':0xC4,
        'LDX':0xF0,'OR':0xF1,'AND':0xF2,'XOR':0xF3,'ADD':0xF4,'SD':0xF5,'SHR':0xF6,'SM':0xF7,'SHL':0xFE,
        'SKP':0x38,'LSNQ':0xC5,'LSNZ':0xC6,'LSNF':0xC7,'LSKP':0xC8,'LSIE':0xCC,'LSQ':0xCD,'LSZ':0xCE,'LSDF':0xCF}
IMM = {'ADCI':0x7C,'SDBI':0x7D,'SMBI':0x7F,'LDI':0xF8,'ORI':0xF9,'ANI':0xFA,'XRI':0xFB,'ADI':0xFC,'SDI':0xFD,'SMI':0xFF}
SBR = {'BR':0x30,'BQ':0x31,'BZ':0x32,'BDF':0x33,'B1':0x34,'B2':0x35,'B3':0x36,'B4':0x37,'BNQ':0x39,
       'BNZ':0x3A,'BNF':0x3B,'BN1':0x3C,'BN2':0x3D,'BN3':0x3E,'BN4':0x3F}
LBR = {'LBR':0xC0,'LBQ':0xC1,'LBZ':0xC2,'LBDF':0xC3,'LBNQ':0xC9,'LBNZ':0xCA,'LBNF':0xCB}

def size(m):
    if m in REGOPS or m in IMPL: return 1
    if m in IMM or m in SBR: return 2
    if m in LBR: return 3
    if m in ('OUT','INP'): return 1
    raise ValueError('unknown mnemonic '+m)

def assemble(src):
    lines = src.split('\n')
    syms = {}
    env = {'HIGH':lambda x:(x>>8)&0xFF,'LOW':lambda x:x&0xFF}
    def ev(e):
        e = re.sub(r'\bR([0-9A-F])\b', lambda m:str(int(m.group(1),16)), e)
        e = re.sub(r'\$([0-9A-Fa-f]+)', lambda m:'0x'+m.group(1), e)
        return int(eval(e, {'__builtins__':{}}, {**env, **syms}))
    parsed = []
    for n, raw in enumerate(lines, 1):
        line = re.match(r'(?:"[^"]*"|[^;"])*', raw).group(0).rstrip()   # drop ; comment, not inside "..." 
        if not line.strip(): parsed.append((n, raw, None, None, None)); continue
        m = re.match(r'^\s*([A-Za-z_]\w*)\s*=\s*(.+)$', line)
        if m: parsed.append((n, raw, 'EQU', m.group(1), m.group(2))); continue
        label = None
        m = re.match(r'^\s*([A-Za-z_]\w*):\s*(.*)$', line)
        if m: label, line = m.group(1), m.group(2)
        parts = line.strip().split(None, 1)
        mn = parts[0].upper() if parts else None
        op = parts[1].strip() if len(parts) > 1 else ''
        parsed.append((n, raw, mn, label, op))
    seen = {}   # a name defined twice is an error: the later one would silently win (Q-10)
    for n, raw, mn, label, op in parsed:
        if label:
            if label in seen: raise ValueError(f'line {n}: {label} already defined on line {seen[label]}')
            seen[label] = n
    for pas in (1, 2):
        pc = 0; out = {}; listing = []
        for n, raw, mn, label, op in parsed:
            try:
                start = pc
                if mn == 'EQU':
                    try: syms[label] = ev(op)
                    except Exception:
                        if pas == 2: raise
                    listing.append((None, [], raw)); continue
                if label: syms[label] = pc
                if mn is None: listing.append((None if not label else pc, [], raw)); continue
                bytes_ = []
                if mn == '.ORG': pc = ev(op); listing.append((None, [], raw)); continue
                if mn == '.PAGE': pc = (pc + 255) & ~255; listing.append((None, [], raw)); continue
                if mn == '.DB':
                    for t in re.findall(r'\s*("[^"]*"|[^,]+)', op):
                        t = t.strip()
                        if t.startswith('"'):
                            bytes_ += [ord(c) & 0xFF for c in t[1:-1]]
                        else:
                            bytes_.append(ev(t) & 0xFF if pas == 2 else 0)
                else:
                    def val(e):
                        if pas == 1:
                            try: return ev(e)
                            except Exception: return 0
                        return ev(e)
                    if mn in REGOPS:
                        r = val(op)
                        if mn == 'LDN' and r == 0 and pas == 2: raise ValueError(f'line {n}: LDN R0 is IDL')
                        bytes_ = [REGOPS[mn] | (r & 15)]
                    elif mn in IMPL: bytes_ = [IMPL[mn]]
                    elif mn in IMM: bytes_ = [IMM[mn], val(op) & 0xFF]
                    elif mn in ('OUT', 'INP'):
                        port = val(op)
                        if pas == 2 and not 1 <= port <= 7:   # OUT 0 would be IRX (60), INP 0 the undefined 68
                            raise ValueError(f'line {n}: {mn} port {port} outside 1-7')
                        bytes_ = [(0x60 if mn == 'OUT' else 0x68) | (port & 7)]
                    elif mn in SBR:
                        t = val(op)
                        if pas == 2 and ((pc + 1) >> 8) != (t >> 8):
                            raise ValueError(f'line {n}: short branch {mn} {op} from {pc:04X} to {t:04X} crosses page')
                        bytes_ = [SBR[mn], t & 0xFF]
                    elif mn in LBR:
                        t = val(op); bytes_ = [LBR[mn], (t >> 8) & 0xFF, t & 0xFF]
                    else: raise ValueError(f'line {n}: unknown {mn}')
                for i, b in enumerate(bytes_):
                    if pas == 2:
                        if pc + i in out: raise ValueError(f'line {n}: overlap at {pc+i:04X}')
                        out[pc + i] = b
                listing.append((start, bytes_, raw))
                pc += len(bytes_)
            except Exception as e:
                if str(e).startswith('line '): raise
                raise ValueError(f'line {n}: {e}')
    return out, syms, listing

def intel_hex(out):
    """Intel HEX of the assembled bytes: 16-byte records over each run, then EOF."""
    lines, addrs = [], sorted(out)
    i = 0
    while i < len(addrs):
        start = addrs[i]; data = [out[start]]; i += 1
        while i < len(addrs) and addrs[i] == start + len(data) and len(data) < 16:
            data.append(out[addrs[i]]); i += 1
        rec = [len(data), start >> 8, start & 0xFF, 0] + data
        lines.append(':' + ''.join(f'{b:02X}' for b in rec) + f'{-sum(rec) & 0xFF:02X}')
    lines.append(':00000001FF')
    return '\n'.join(lines) + '\n'

if __name__ == '__main__':
    src = open(sys.argv[1]).read()
    out, syms, listing = assemble(src)
    top = max(out) + 1
    if sys.argv[2].endswith('.hex'):            # for loaders (cosmac-loader): any size, gaps skipped
        open(sys.argv[2], 'w').write(intel_hex(out))
        print('assembled', len(out), 'bytes; top', hex(top)); sys.exit(0)
    # gaps are 00, as a DMA load or cleared RAM leaves them: 00 is IDL, so a
    # program that falls into a gap stops here as it does on the Elf (with
    # FF, a harmless SMI, the model ran busworst clean while the Elf hung)
    rom = [out.get(i, 0x00) for i in range(2048)]
    if top > 2048: raise SystemExit('ROM overflow')
    lst = []
    for a, bs, raw in listing:
        hexs = ' '.join(f'{b:02X}' for b in bs)
        lst.append(f'{a:04X}  {hexs:<9} {raw}' if a is not None else f'{"":4}  {"":<9} {raw}')
    json.dump({'rom': rom, 'syms': syms, 'listing': '\n'.join(lst), 'used': len(out)}, open(sys.argv[2], 'w'))
    print('assembled', len(out), 'bytes; top', hex(top))
