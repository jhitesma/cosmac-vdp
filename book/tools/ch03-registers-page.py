#!/usr/bin/env python3
"""Build book/out/ch03-registers.html from ch03-registers.in.html, putting
each program from book/examples/ch03-registers/ into its listing, so the
page and the files cannot drift apart. Run: python3 book/tools/ch03-registers-page.py"""
import html, pathlib, re
BOOK = pathlib.Path(__file__).resolve().parent.parent
EX = BOOK / 'examples' / 'ch03-registers'
src = (BOOK / 'tools' / 'ch03-registers.in.html').read_text()
def put(m):
    return html.escape((EX / m.group(1)).read_text().rstrip('\n'), quote=False)
out = re.sub(r'@@([a-z0-9-]+\.asm)@@', put, src)
(BOOK / 'out' / 'ch03-registers.html').write_text(out)

# ---- figures (inline SVG) ----
M = 'font-family="JetBrains Mono, monospace"'
S = 'font-family="Literata, serif"'
G = '#3aa655'

def hero():
    regs = {0: 0x0013, 2: 0x7FFF, 3: 0x001F}
    o = ['<svg viewBox="0 0 640 360" role="img" style="color:#e8ecf4" aria-label="The 1802\'s registers as twopc.asm leaves them on its first SEP R3: sixteen 16-bit registers R0 to RF split into high and low bytes, P = 3 pointing at R3, X = 2 pointing at R2, and the small registers D = 01, DF = 0, Q = 0, IE = 1, T = 00.">',
         '<defs><marker id="h3a" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" markerHeight="7" orient="auto"><path d="M0 0L10 5L0 10z" fill="#3aa655"/></marker></defs>',
         f'<text x="98" y="14" {M} font-size="12" fill="currentColor" text-anchor="middle" opacity=".7">.1</text>',
         f'<text x="156" y="14" {M} font-size="12" fill="currentColor" text-anchor="middle" opacity=".7">.0</text>']
    for n in range(16):
        y = 20 + 20 * n
        v = regs.get(n, 0)
        hot = n in (2, 3)
        stroke = G if hot else 'currentColor'
        sw = '2' if hot else '1'
        op = '1' if hot else '.45'
        o.append(f'<text x="60" y="{y + 13}" {M} font-size="13" fill="currentColor" text-anchor="end">R{n:X}</text>')
        for i, (x, b) in enumerate(((70, v >> 8), (128, v & 255))):
            o.append(f'<rect x="{x}" y="{y}" width="56" height="17" rx="3" fill="none" stroke="{stroke}" stroke-width="{sw}" opacity="{op}"/>')
            o.append(f'<text x="{x + 28}" y="{y + 13}" {M} font-size="12.5" fill="currentColor" text-anchor="middle">{b:02X}</text>')
    o.append(f'<text x="196" y="33" {S} font-size="13" fill="currentColor" opacity=".8">R0 waits at 0013</text>')
    # X and P
    for (yb, name, val, ry, txt) in ((22, 'X', '2', 68.5, 'the data pointer'), (92, 'P', '3', 88.5, 'the program counter')):
        o.append(f'<rect x="330" y="{yb}" width="52" height="40" rx="5" fill="none" stroke="{G}" stroke-width="2"/>')
        o.append(f'<text x="342" y="{yb + 27}" {M} font-size="13" fill="currentColor" opacity=".7">{name}</text>')
        o.append(f'<text x="366" y="{yb + 28}" {M} font-size="20" font-weight="600" fill="currentColor">{val}</text>')
        o.append(f'<line x1="330" y1="{yb + 20}" x2="188" y2="{ry}" stroke="{G}" stroke-width="2" marker-end="url(#h3a)"/>')
        o.append(f'<text x="396" y="{yb + 18}" {S} font-size="14" fill="currentColor">{name} = {val}: R{val} is</text>')
        o.append(f'<text x="396" y="{yb + 36}" {S} font-size="14" fill="currentColor">{txt}</text>')
    # small registers
    for (x, w, name, val, bits) in ((330, 52, 'D', '01', '8'), (394, 40, 'DF', '0', '1'), (446, 40, 'Q', '0', '1'),
                                    (498, 40, 'IE', '1', '1'), (550, 52, 'T', '00', '8')):
        o.append(f'<text x="{x + w / 2}" y="196" {M} font-size="13" fill="currentColor" text-anchor="middle" opacity=".7">{name}</text>')
        o.append(f'<rect x="{x}" y="204" width="{w}" height="30" rx="4" fill="none" stroke="currentColor" opacity=".6"/>')
        o.append(f'<text x="{x + w / 2}" y="225" {M} font-size="16" fill="currentColor" text-anchor="middle">{val}</text>')
        o.append(f'<text x="{x + w / 2}" y="252" {S} font-size="12" fill="currentColor" text-anchor="middle" opacity=".7">{bits} bit{"s" if bits != "1" else ""}</text>')
    o.append(f'<text x="330" y="300" {S} font-size="14" fill="currentColor" opacity=".85">Sixteen registers of 16 bits; any of</text>')
    o.append(f'<text x="330" y="320" {S} font-size="14" fill="currentColor" opacity=".85">them can be the program counter,</text>')
    o.append(f'<text x="330" y="340" {S} font-size="14" fill="currentColor" opacity=".85">and any can be the data pointer.</text>')
    o.append('</svg>')
    return '\n'.join(o)

ROWS = [
    ('0', 'LDN', None), ('1', 'INC', None), ('2', 'DEC', None),
    ('3', 'short branch', 'BR BQ BZ BDF B1 B2 B3 B4 SKP BNQ BNZ BNF BN1 BN2 BN3 BN4'),
    ('4', 'LDA', None), ('5', 'STR', None),
    ('6', 'I/O', 'IRX OUT1 OUT2 OUT3 OUT4 OUT5 OUT6 OUT7 (68) INP1 INP2 INP3 INP4 INP5 INP6 INP7'),
    ('7', 'control', 'RET DIS LDXA STXD ADC SDB SHRC SMB SAV MARK REQ SEQ ADCI SDBI SHLC SMBI'),
    ('8', 'GLO', None), ('9', 'GHI', None), ('A', 'PLO', None), ('B', 'PHI', None),
    ('C', 'long branch', 'LBR LBQ LBZ LBDF NOP LSNQ LSNZ LSNF LSKP LBNQ LBNZ LBNF LSIE LSQ LSZ LSDF'),
    ('D', 'SEP', None), ('E', 'SEX', None),
    ('F', 'arithmetic', 'LDX OR AND XOR ADD SD SHR SM LDI ORI ANI XRI ADI SDI SHL SMI'),
]

def opmap():
    x0, y0, cw, rh = 150, 40, 32, 21
    o = ['<svg viewBox="0 0 680 400" role="img" aria-label="The 1802\'s 256 opcodes as a 16 by 16 grid, the high nibble I down the side and the low nibble N across the top. Eleven rows, LDN, INC, DEC, LDA, STR, GLO, GHI, PLO, PHI, SEP and SEX, are shaded: in them N is a register number. Opcode 00 is IDL. The other five rows, short branches, I/O, control, long branches and arithmetic, use N to choose the operation, the condition or the port.">',
         f'<text x="20" y="28" {M} font-size="12" fill="currentColor" opacity=".7">I</text>',
         f'<text x="{x0 - 8}" y="28" {M} font-size="12" fill="currentColor" opacity=".7" text-anchor="end">N</text>']
    for n in range(16):
        o.append(f'<text x="{x0 + n * cw + cw / 2}" y="28" {M} font-size="12" fill="currentColor" text-anchor="middle" opacity=".7">{n:X}</text>')
    for r, (i, name, cells) in enumerate(ROWS):
        y = y0 + r * rh
        o.append(f'<text x="20" y="{y + 15}" {M} font-size="12.5" fill="currentColor">{i}</text>')
        o.append(f'<text x="40" y="{y + 15}" {S if cells else M} font-size="12.5" fill="currentColor">{name if cells else name + " Rn"}</text>')
        for n in range(16):
            x = x0 + n * cw
            if cells:
                o.append(f'<rect x="{x + 1}" y="{y + 1}" width="{cw - 2}" height="{rh - 2}" rx="2" fill="currentColor" opacity=".07"/>')
                t = cells.split()[n]
                o.append(f'<text x="{x + cw / 2}" y="{y + 14}" {M} font-size="7.6" fill="currentColor" text-anchor="middle">{t}</text>')
            elif i == '0' and n == 0:
                o.append(f'<rect x="{x + 1}" y="{y + 1}" width="{cw - 2}" height="{rh - 2}" rx="2" fill="currentColor" opacity=".07"/>')
                o.append(f'<text x="{x + cw / 2}" y="{y + 14}" {M} font-size="8.5" fill="currentColor" text-anchor="middle">IDL</text>')
            else:
                o.append(f'<rect x="{x + 1}" y="{y + 1}" width="{cw - 2}" height="{rh - 2}" rx="2" fill="{G}" opacity=".38"/>')
    o.append(f'<text x="{x0}" y="{y0 + 16 * rh + 18}" {S} font-size="13" fill="currentColor" opacity=".8">Shaded: N names one of the sixteen registers (176 opcodes, IDL among them).</text>')
    o.append('</svg>')
    return '\n'.join(o)

def timeline():
    x0, u = 70, 550 / 29
    lanes = {'R0': 62, 'R3': 132}
    o = ['<svg viewBox="0 0 640 200" role="img" aria-label="Which register is the program counter as twopc.asm runs, after its prologue. R0 runs nine instructions and shows 01, R3 runs five and shows 31, R0 five and shows 02, R3 five and shows 32, R0 five and shows 03 and stops. While one runs the other holds the address it will resume at: R0 0013 and later 0019, R3 001F, then 0025, then 002B.">',
         '<defs><marker id="h3b" viewBox="0 0 10 10" refX="5" refY="5" markerWidth="6" markerHeight="6" orient="auto"><path d="M0 0L10 5L0 10z" fill="currentColor"/></marker></defs>']
    for k, y in lanes.items():
        o.append(f'<text x="20" y="{y + 20}" {M} font-size="15" font-weight="600" fill="currentColor">{k}</text>')
    runs = [('R0', 0, 9, '01'), ('R3', 9, 14, '31'), ('R0', 14, 19, '02'), ('R3', 19, 24, '32'), ('R0', 24, 29, '03')]
    waits = [('R3', 4, 9, '001F'), ('R0', 9, 14, '0013'), ('R3', 14, 19, '0025'), ('R0', 19, 24, '0019'), ('R3', 24, 29, '002B')]
    for k, a, b, v in runs:
        y = lanes[k]
        o.append(f'<rect x="{x0 + a * u:.1f}" y="{y}" width="{(b - a) * u:.1f}" height="30" rx="3" fill="{G}" opacity=".45"/>')
        o.append(f'<text x="{x0 + b * u - 6:.1f}" y="{y + 20}" {M} font-size="13" fill="currentColor" text-anchor="end">shows {v}</text>')
    for k, a, b, v in waits:
        y = lanes[k] + 15
        o.append(f'<line x1="{x0 + a * u + 3:.1f}" y1="{y}" x2="{x0 + b * u - 3:.1f}" y2="{y}" stroke="currentColor" stroke-dasharray="3 4" opacity=".6"/>')
        o.append(f'<text x="{x0 + (a + b) / 2 * u:.1f}" y="{y - 6}" {M} font-size="12" fill="currentColor" text-anchor="middle">{v}</text>')
    for t, lab in ((9, 'SEP R3'), (14, 'SEP R0'), (19, 'SEP R3'), (24, 'SEP R0')):
        x = x0 + t * u
        o.append(f'<line x1="{x:.1f}" y1="52" x2="{x:.1f}" y2="172" stroke="currentColor" opacity=".35"/>')
        o.append(f'<text x="{x:.1f}" y="188" {M} font-size="11.5" fill="currentColor" text-anchor="middle">{lab}</text>')
    o.append(f'<text x="{x0}" y="36" {S} font-size="13" fill="currentColor" opacity=".8">Solid: this register is the program counter. Dashed: it holds where it will go on.</text>')
    o.append('</svg>')
    return '\n'.join(o)

out = out.replace('@@svg:hero@@', hero()).replace('@@svg:opmap@@', opmap()).replace('@@svg:timeline@@', timeline())
(BOOK / 'out' / 'ch03-registers.html').write_text(out)
