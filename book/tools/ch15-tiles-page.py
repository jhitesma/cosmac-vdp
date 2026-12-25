#!/usr/bin/env python3
"""Build book/out/ch15-tiles.html from ch15-tiles.in.html: each program
from book/examples/ch15-tiles/ goes into its listing (@@name.asm@@ for a
whole file, @@from:name.asm:first|last@@ for the lines from the one
containing `first` to the one containing `last`), tiles.py from
ch15-tiles-tiles.py (@@tiles.py@@), and the inline SVG figures
(@@svg:name@@), so the page and the files cannot drift apart.
Run: python3 book/tools/ch15-tiles-page.py"""
import html, pathlib, re
BOOK = pathlib.Path(__file__).resolve().parent.parent
EX = BOOK / 'examples' / 'ch15-tiles'
src = (BOOK / 'tools' / 'ch15-tiles.in.html').read_text()
esc = lambda t: html.escape(t, quote=False)
M = 'font-family="JetBrains Mono, monospace"'
S = 'font-family="Literata, serif"'
G = '#3aa655'


def floor_bytes():
    """FLOORT and FLOORM as bytes, read from floor.asm's .db lines."""
    lines = (EX / 'floor.asm').read_text().split('\n')
    def grab(label, n):
        out, on = [], False
        for l in lines:
            if l.startswith(label + ':'):
                on = True
            if on:
                code = l.split(';')[0]
                if '.db' in code:
                    out += [int(x, 0) for x in code.split('.db')[1].split(',')]
                if len(out) >= n:
                    return out[:n]
    return grab('FLOORT', 160), grab('FLOORM', 128)


def tile_svg():
    """Tile 1 of the floor: 8 x 8 pixels, the hex digit of each, and the
    four bytes of each row."""
    t, _ = floor_bytes()
    tile = t[32:64]
    o = ['<svg viewBox="0 0 640 300" role="img" aria-label="Tile 1 of the floor, a stone\'s corner, as 8 by 8 pixels drawn in their grey levels with the hex digit of each pixel inside it. Beside each row are its four bytes: 00 00 00 00, then 0A AA AA AA, 0A 66 66 66, 0A 65 55 55, and 0A 65 44 44 four times. Each hex digit of a byte is one pixel.">']
    x0, y0, c = 40, 16, 33
    for r in range(8):
        for col in range(8):
            b = tile[r * 4 + col // 2]
            v = (b >> 4) if col % 2 == 0 else (b & 15)
            g = 8 + 10 * v
            o.append(f'<rect x="{x0 + col * c}" y="{y0 + r * c}" width="{c}" height="{c}" fill="rgb({g},{g},{g})" stroke="#888" stroke-width=".5"/>')
            o.append(f'<text x="{x0 + col * c + c / 2}" y="{y0 + r * c + 22}" {M} font-size="14" fill="#fff" text-anchor="middle">{v:X}</text>')
        bs = ' '.join(f'{tile[r * 4 + k]:02X}' for k in range(4))
        o.append(f'<text x="330" y="{y0 + r * c + 22}" {M} font-size="16" fill="currentColor">{bs}</text>')
    o.append(f'<path d="M{x0} {y0 + 8 * c + 14} h{2 * c}" stroke="{G}" stroke-width="2"/>')
    o.append(f'<text x="{x0}" y="{y0 + 8 * c + 32}" {S} font-size="13" fill="currentColor">one byte: two pixels</text>')
    o.append(f'<text x="470" y="{y0 + 22}" {S} font-size="13" fill="currentColor" opacity=".8">row 0, mortar</text>')
    o.append(f'<text x="470" y="{y0 + 4 * c + 22}" {S} font-size="13" fill="currentColor" opacity=".8">4 bytes a row,</text>')
    o.append(f'<text x="470" y="{y0 + 5 * c + 22}" {S} font-size="13" fill="currentColor" opacity=".8">32 a tile</text>')
    o.append('</svg>')
    return '\n'.join(o)


def entry_svg():
    """The 16 bits of a map entry, with 0x1405 as the example."""
    w = 0x1405
    o = ['<svg viewBox="0 0 640 210" role="img" aria-label="A map entry is 16 bits: bits 15 to 12 the palette bank, bit 11 vertical flip, bit 10 horizontal flip, bits 9 to 0 the tile number. The example 0x1405 is bank 1, horizontal flip, tile 5; in VRAM its low byte 05 comes first, then 14.">']
    x0, c = 24, 37
    groups = [(15, 12, 'bank'), (11, 11, 'V'), (10, 10, 'H'), (9, 0, 'tile')]
    for hi, lo, name in groups:
        xa = x0 + (15 - hi) * c
        xb = x0 + (16 - lo) * c
        o.append(f'<path d="M{xa + 2} 30 H{xb - 2}" stroke="{G}" stroke-width="3"/>')
        o.append(f'<text x="{(xa + xb) / 2}" y="22" {S} font-size="15" fill="currentColor" text-anchor="middle">{name}</text>')
    for i in range(16):
        bit = 15 - i
        x = x0 + i * c
        v = (w >> bit) & 1
        o.append(f'<rect x="{x}" y="40" width="{c}" height="40" fill="none" stroke="currentColor" stroke-width="1"/>')
        o.append(f'<text x="{x + c / 2}" y="67" {M} font-size="17" fill="currentColor" text-anchor="middle">{v}</text>')
        o.append(f'<text x="{x + c / 2}" y="98" {M} font-size="11" fill="currentColor" text-anchor="middle" opacity=".65">{bit}</text>')
    o.append(f'<path d="M{x0 + 8 * c} 36 V112" stroke="currentColor" stroke-dasharray="4 4" opacity=".6"/>')
    o.append(f'<text x="{x0 + 4 * c}" y="132" {M} font-size="15" fill="currentColor" text-anchor="middle">high byte 0x14</text>')
    o.append(f'<text x="{x0 + 12 * c}" y="132" {M} font-size="15" fill="currentColor" text-anchor="middle">low byte 0x05</text>')
    o.append(f'<text x="{x0 + 8 * c}" y="170" {S} font-size="15" fill="currentColor" text-anchor="middle">0x1405: tile 5, flipped left for right, in bank 1.</text>')
    o.append(f'<text x="{x0 + 8 * c}" y="194" {S} font-size="15" fill="currentColor" text-anchor="middle">In VRAM the low byte comes first: <tspan {M}>05 14</tspan>.</text>')
    o.append('</svg>')
    return '\n'.join(o)


def map_table():
    """The floor's 8 x 8 map as a table of tile numbers and flips."""
    _, m = floor_bytes()
    flip = {0: '', 4: 'H', 8: 'V', 12: 'HV'}
    rows = []
    for r in range(8):
        cells = []
        for c in range(8):
            lo, hi = m[(r * 8 + c) * 2], m[(r * 8 + c) * 2 + 1]
            cells.append(f'<td>{lo}{flip[hi]}</td>')
        rows.append(f'   <tr><th>{r}</th>' + ''.join(cells) + '</tr>')
    head = '   <tr><th></th>' + ''.join(f'<th>{c}</th>' for c in range(8)) + '</tr>'
    return '<div class="scroll"><table class="map">\n  <thead>\n' + head + '\n  </thead>\n  <tbody>\n' + '\n'.join(rows) + '\n  </tbody>\n </table></div>'


def from_file(name, first, last):
    lines = (EX / name).read_text().rstrip('\n').split('\n')
    a = next(i for i, l in enumerate(lines) if first in l)
    b = next(i for i in range(a, len(lines)) if last in lines[i])
    return '\n'.join(lines[a:b + 1])


SVG = {'tile': tile_svg, 'entry': entry_svg, 'map': map_table}


def put(m):
    k = m.group(1)
    if k.startswith('svg:'):
        return SVG[k[4:]]()
    if k.startswith('from:'):
        name, rest = k[5:].split(':', 1)
        first, last = rest.split('|')
        return esc(from_file(name, first, last))
    if k == 'tiles.py':
        return esc((BOOK / 'tools' / 'ch15-tiles-tiles.py').read_text().rstrip('\n'))
    return esc((EX / k).read_text().rstrip('\n'))


out = re.sub(r'@@([^@]+)@@', put, src)
(BOOK / 'out' / 'ch15-tiles.html').write_text(out)
