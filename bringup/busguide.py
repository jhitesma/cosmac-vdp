#!/usr/bin/env python3
"""Stage 2 wiring guide: the bus card's parts placed hole for hole on the
perfboard next to the stage 1 build, every wire drawn on the path it can
really take, one tick-off item per wire. Generated from buscard.py.

The stage 1 build fixes the frame: the module's top-left pad is hole (0, 0),
the HDMI breakout and the video resistors fill the left side (connector
over the left edge), the USB-C breakout sits above (connector over the top
edge). So stage 2 goes to the right of the module and below it.

Wires leave the module the way they can on the wiring side: an outer-ring
pad straight out, an inner-ring pad between two outer-ring pads. The ten bus
outputs on the left (GPIO 2-11) can't go left, through the video wiring, so
they go over the top, between the module and the USB breakout. A wire that
would cross a chip goes round its end. Inner-ring wires come first, while
the outer pads are still free to work between.

Run: python3 bringup/busguide.py [out.html]  (default bringup/bus.html)
     python3 bringup/busguide.py --svg out.svg   (a static preview)
Exit status 1 if the layout and the netlist disagree."""
import collections, importlib.util, json, math, os, sys

HERE = os.path.dirname(os.path.abspath(__file__))


def load(name):
    spec = importlib.util.spec_from_file_location(name, os.path.join(HERE, name + '.py'))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


B, G = load('buscard'), load('hdmiguide')
PITCH = 2.54

# ---------------------------------------------------------------- the module
CORE = G.CORE
PAD = {}                                  # label -> [(x, y)]
for r, row in enumerate(CORE):
    for c, v in enumerate(row):
        if v:
            PAD.setdefault(v, []).append((c, r))
INNER = {(c, r) for c in range(1, 9) for r in range(1, 9) if c in (1, 8) or r in (1, 8)}


def side(c, r):
    """Which way a pad's wire leaves the module."""
    if c <= 1 and 1 <= r <= 7:
        return 'L'
    if c >= 8 and 1 <= r <= 7:
        return 'R'
    if r >= 8:
        return 'R' if c >= 8 and r == 8 else 'B'
    return 'T'


def exits(c, r, toward):
    """Points from the pad to just outside the module. An inner-ring pad goes
    between the two outer pads nearest `toward` (y for L/R, x for T/B)."""
    s, inner = side(c, r), (c, r) in INNER
    if s == 'L':
        y = r if not inner else (r + 0.5 if toward > r else r - 0.5)
        return [(c, r), (-0.6, y)] if inner else [(c, r), (-0.6, r)]
    if s == 'R':
        y = r if not inner else (r + 0.5 if toward > r else r - 0.5)
        return [(c, r), (9.6, y)] if inner else [(c, r), (9.6, r)]
    if s == 'B':
        x = c if not inner else (c + 0.5 if toward > c else c - 0.5)
        return [(c, r), (x, 9.6)] if inner else [(c, r), (c, 9.6)]
    x = c if not inner else (c + 0.5 if toward > c else c - 0.5)
    return [(c, r), (x, -0.6)] if inner else [(c, r), (c, -0.6)]


# ---------------------------------------------------------------- footprints
def dip(n, x, y, orient):
    """Pin -> hole. 'down': notch up, pin 1 top-left, rows 3 holes apart.
    'right': notch right, pin 1 top-right (A side of a '245 on top)."""
    h, p = n // 2, {}
    for i in range(1, n + 1):
        if orient == 'down':
            p[str(i)] = (x, y + i - 1) if i <= h else (x + 3, y + n - i)
        else:
            p[str(i)] = (x + h - i, y) if i <= h else (x + i - h - 1, y + 3)
    return p


def two(x, y, dx=3, dy=0):
    return {'1': (x, y), '2': (x + dx, y + dy)}


# where everything goes, in holes from the module's top-left pad
FOOT = {
    'U5': ('dip', dip(14, 12, 0, 'down')),
    'SW3': ('dip', dip(6, 12, 8, 'down')),
    'U4': ('dip', dip(20, 22, 0, 'down')),
    'U2': ('dip', dip(20, 0, 13, 'right')),
    'U3': ('dip', dip(20, 13, 14, 'right')),
    'U6': ('dip', dip(14, 26, 14, 'right')),
    # J1 lies along the bottom, pin 1 left: odd pins on the upper row
    'J1': ('hdr', {str(2 * k + 1 + j): (6 + k, 20 + j) for k in range(10) for j in (0, 1)}),
    'J7': ('hdr', {str(k + 1): (33, 2 + k) for k in range(4)}),
    'J5': ('hdr', {'1': (35, 23)}),
}
for i in range(8):                              # 220 Ω: U4 B side to the bus
    FOOT['R%d' % (11 + i)] = ('res', two(27, 2 + i))
for ref, at in {'R19': (26, -1), 'C3': (16, 0), 'C4': (24, -2),
                'C1': (-2, 16), 'C2': (11, 18), 'C5': (27, 12), 'C6': (2, 23), 'C7': (2, 25),
                'R20': (20, 24), 'R21': (20, 26), 'R22': (12, 23), 'R23': (36, 2), 'R24': (36, 3),
                'D2': (14, -3), 'D3': (30, 21)}.items():
    span = {'C': (1, 0), 'D': (4, 0)}.get(ref[0], (3, 0))
    p = two(at[0], at[1], *span)
    if ref == 'D2':                             # band (cathode) left, towards the module's VB
        p = {'K': p['1'], 'A': p['2']}
    elif ref[0] == 'D':                         # anode left, band (cathode) right
        p = {'A': p['1'], 'K': p['2']}
    FOOT[ref] = ('res' if ref[0] == 'R' else 'cap' if ref[0] == 'C' else 'dio', p)
for ref, at in {'JP1': (17, 2), 'JP2': (17, 4), 'JP3': (17, 24), 'JP4': (17, 26), 'JP5': (17, 22),
                'JP6': (35, 21), 'JP7': (17, 6), 'JP8': (17, 8)}.items():
    FOOT[ref] = ('jp', two(at[0], at[1], 1))
CHIP = {'U2': '74LVC245A', 'U3': '74LVC245A', 'U4': '74AHCT245', 'U5': '74LVC06A', 'U6': '74HC27',
        'SW3': 'DIP switch'}
STAGE1 = ('U1', 'J6', 'J2', 'D1')               # already on the board

# the long way round, for the left-side pads: over the top, under the USB breakout
TOP = -1.6
RIGHT = 10.6


def boxes(skip):
    out = []
    for ref, (kind, pins) in FOOT.items():
        if ref in skip or kind != 'dip':
            continue
        xs = [p[0] for p in pins.values()]
        ys = [p[1] for p in pins.values()]
        out.append((ref, min(xs) - .45, min(ys) - .7, max(xs) + .45, max(ys) + .7))
    return out


def hits(a, b, box):
    """Does segment a-b pass through the box (Liang-Barsky)?"""
    x0, y0, x1, y1 = box
    t0, t1, dx, dy = 0.0, 1.0, b[0] - a[0], b[1] - a[1]
    for p, q in ((-dx, a[0] - x0), (dx, x1 - a[0]), (-dy, a[1] - y0), (dy, y1 - a[1])):
        if p == 0:
            if q < 0:
                return False
            continue
        t = q / p
        if p < 0:
            t0 = max(t0, t)
        else:
            t1 = min(t1, t)
        if t0 > t1:
            return False
    return t1 - t0 > 1e-6


def detour(path, skip):
    """Bend a path round any chip its last leg crosses (one corner, the
    shorter way)."""
    for _ in range(3):
        a, b = path[-2], path[-1]
        for ref, *box in boxes(skip):
            if hits(a, b, box):
                corners = [(box[0], box[1]), (box[2], box[1]), (box[0], box[3]), (box[2], box[3])]
                best = min((c for c in corners if not hits(a, c, box) and not hits(c, b, box)),
                           key=lambda c: math.dist(a, c) + math.dist(c, b), default=None)
                if best:
                    path = path[:-1] + [best, b]
                    break
        else:
            break
    return path


def route(a, b, skip):
    """Path from pin a to pin b; a module pad is always a."""
    if a[2] is None:
        return detour([a[:2], b[:2]], skip)
    c, r = a[:2]
    s = side(c, r)
    path = exits(c, r, b[1] if s in 'LR' else b[0])
    e = path[-1]
    if s in 'LT':                                # over the top, then down a lane
        lane = b[0] - 1 if b[0] > RIGHT else RIGHT
        if s == 'L':
            path += [(e[0], TOP - .2 * (b[1] % 5))]
        else:
            path += [(e[0], TOP - .2 * (b[1] % 5))]
        path += [(lane, path[-1][1]), (lane, b[1])]
    elif s == 'B' and b[1] < 10:
        path += [(e[0], 10.6), (RIGHT, 10.6)]
    elif s == 'R' and b[0] < RIGHT:
        path += [(RIGHT, e[1])]
    path.append(b[:2])
    return detour(path, skip)


def length(path):
    return sum(math.dist(p, q) for p, q in zip(path, path[1:])) * PITCH


# ---------------------------------------------------------------- nets
def pins():
    """net -> [(ref, pin, (x, y), module-pad or None)]"""
    nets = collections.defaultdict(list)
    for ref, (title, plist) in B.PARTS.items():
        if ref in ('DM', 'ELF', 'J6', 'J2', 'D1'):
            continue
        for pin, label, net in plist:
            if ref == 'U1':
                silk = {'VBUS': 'VB', '3V3': '3V', 'GND': 'G'}.get(label, label.replace('GPIO', ''))
                for xy in PAD[silk]:
                    nets[net].append((ref, silk, xy, (xy[0], xy[1])))
            else:
                nets[net].append((ref, pin, FOOT[ref][1][pin], None))
    return nets


GROUPS = [   # (group, nets), in build order after the module wires
    ('Data bus', ['D%d' % i for i in range(8)] + ['DB%d' % i for i in range(8)]),
    ('Control in', ['N0', 'N1', 'N2', 'MRD', 'TPB', 'CLEAR_IN', '/CLEAR', 'Q']),
    ('Bus outputs', ['OE5_N', 'INT_OD', 'FLAG_OD', 'PU_INT', 'PU_FLAG', '/INT', '/FLAG']),
    ('Loader', ['LDR_CLK_OD', 'LDR_DAT_OD', '/EF3', '/EF1']),
    ('X23 decode', ['N2_N', 'X23_DRV', 'X23_D', 'X23']),
    ('Ground', ['GND']),
    ('+3.3 V', ['+3V3']),
    ('+5 V', ['+5V_BUS', '+5V_MOD']),
]
LANE = {'Inner ring': 'in', 'Outer ring': 'out', 'Data bus': 'd', 'Control in': 'c', 'Bus outputs': 'o',
        'Loader': 'l', 'X23 decode': 'x', 'Ground': 'g', '+3.3 V': 'v3', '+5 V': 'v5'}


def wires():
    nets, out, errors = pins(), [], []
    group_of = {n: g for g, ns in GROUPS for n in ns}
    for net, members in sorted(nets.items()):
        mod = [m for m in members if m[0] == 'U1']
        rest = [m for m in members if m[0] != 'U1']
        if net == '+5V_MOD':                     # stage 1 already joins D1, VB and HDMI 18
            mod = [m for m in mod]
        # Prim's tree: the module's pads count as one node (joined inside it),
        # and on a module net the wire leaves from the pad nearest the rest.
        nodes = [('M', mod)] if mod else []
        nodes += [('P', [m]) for m in rest]
        if len(nodes) < 2:
            errors.append('net %s: nothing to wire' % net)
            continue
        done, todo, edges = [nodes[0]], nodes[1:], []
        while todo:
            best = None
            for d in done:
                for t in todo:
                    for a in d[1]:
                        for b in t[1]:
                            dd = math.dist(a[2], b[2]) + (6 if a[3] or b[3] else 0)
                            if best is None or dd < best[0]:
                                best = (dd, a, b, t)
            _, a, b, t = best
            edges.append((a, b) if a[3] or not b[3] else (b, a))
            done.append(t)
            todo.remove(t)
        for a, b in edges:
            skip = {a[0], b[0]}
            path = route((a[2][0], a[2][1], a[3]), (b[2][0], b[2][1], b[3]), skip)
            if a[3]:
                grp = 'Inner ring' if a[3] in INNER else 'Outer ring'
            else:
                grp = group_of.get(net)
                if grp is None:
                    errors.append('net %s is in no group' % net)
                    grp = 'Other'
            out.append({'net': net, 'group': grp, 'a': [a[0], a[1]], 'b': [b[0], b[1]],
                        'path': [[round(x, 2), round(y, 2)] for x, y in path],
                        'ah': list(a[2]), 'bh': list(b[2]),
                        'mm': round(length(path))})
    order = ['Inner ring', 'Outer ring'] + [g for g, _ in GROUPS]
    side_rank = {'T': 0, 'L': 1, 'R': 2, 'B': 3}
    def key(w):
        g = order.index(w['group'])
        if w['a'][0] == 'U1':
            c, r = PAD[w['a'][1]][0] if len(PAD[w['a'][1]]) == 1 else w['path'][0]
            return (g, side_rank[side(int(c), int(r))], r, c)
        return (g, w['net'], w['a'])
    out.sort(key=key)
    for i, w in enumerate(out):
        w['id'] = '%s|%s.%s|%s.%s' % (w['net'], w['a'][0], w['a'][1], w['b'][0], w['b'][1])
    return out, errors


def parts():
    out = []
    for ref, (kind, p) in FOOT.items():
        title = B.PARTS[ref][0]
        nets = {pin: net for pin, _, net in B.PARTS[ref][1]}
        labels = {pin: label for pin, label, _ in B.PARTS[ref][1]}
        part = {'ref': ref, 'kind': kind, 'title': title,
                'pins': [{'n': n, 'at': list(xy), 'net': nets.get(n, ''), 'l': labels.get(n, n)}
                         for n, xy in p.items()]}
        if kind == 'dip':
            part['orient'] = 'down' if p['1'][0] == p['2'][0] else 'right'
            part['chip'] = CHIP.get(ref, '')
        out.append(part)
    return out


def build():
    ws, errors = wires()
    # every placed pin on a net has a wire; no two parts share a hole
    holes = {}
    for ref, (kind, p) in FOOT.items():
        for n, xy in p.items():
            if xy in holes:
                errors.append('%s.%s and %s share hole %s' % (ref, n, holes[xy], xy))
            holes[xy] = '%s.%s' % (ref, n)
            if not (xy[0] >= 11 or xy[1] >= 11):
                errors.append('%s.%s at %s is on the stage 1 build' % (ref, n, xy))
    for ref in B.PARTS:
        if ref not in FOOT and ref not in STAGE1 and ref not in ('DM', 'ELF'):
            errors.append('%s is not placed' % ref)
    core = [{'l': v, 'at': [c, r], 'inner': (c, r) in INNER} for r, row in enumerate(CORE)
            for c, v in enumerate(row) if v]
    tot = sum(w['mm'] for w in ws)
    stats = {'wires': len(ws), 'mm': tot, 'module': sum(1 for w in ws if w['a'][0] == 'U1'),
             'inner': sum(1 for w in ws if w['group'] == 'Inner ring'),
             'top': sum(1 for w in ws if w['a'][0] == 'U1' and side(*PAD[w['a'][1]][0]) == 'L'),
             'longest': max(w['mm'] for w in ws)}
    return {'core': core, 'parts': parts(), 'wires': ws, 'stats': stats, 'lanes': LANE,
            'coreNames': G.CORE_NAMES}, errors


def svg(data):
    U = 18
    xs = [p[0] for w in data['wires'] for p in w['path']] + [-7, 46]
    ys = [p[1] for w in data['wires'] for p in w['path']] + [-4, 37]
    x0, y0 = min(xs) - 1, min(ys) - 1
    W, H = (max(xs) - x0 + 1) * U, (max(ys) - y0 + 1) * U
    X, Y = lambda x: (x - x0) * U, lambda y: (y - y0) * U
    s = ['<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d"><rect width="100%%" height="100%%" fill="#f4ead8"/>' % (W, H)]
    s.append('<rect x="%g" y="%g" width="%g" height="%g" fill="#1c3f8f" opacity=".25"/>' % (X(-.6), Y(-.6), 10.2 * U, 10.2 * U))
    s.append('<rect x="%g" y="%g" width="%g" height="%g" fill="#1d7a3a" opacity=".25"/>' % (X(-6.5), Y(-1.5), 3.3 * U, 12 * U))
    s.append('<rect x="%g" y="%g" width="%g" height="%g" fill="#c22a2a" opacity=".25"/>' % (X(.5), Y(-4.5), 7 * U, 2 * U))
    col = {'in': '#d0302f', 'out': '#2263d6', 'd': '#178a48', 'c': '#7d45d0', 'o': '#c8740c', 'l': '#0f8a8a',
           'x': '#a0287a', 'g': '#333', 'v3': '#e0a000', 'v5': '#e05000'}
    for w in data['wires']:
        pts = ' '.join('%g,%g' % (X(x), Y(y)) for x, y in w['path'])
        s.append('<polyline points="%s" fill="none" stroke="%s" stroke-width="1.6" opacity=".8"/>' % (pts, col[data['lanes'][w['group']]]))
    for p in data['core']:
        s.append('<circle cx="%g" cy="%g" r="5" fill="%s"/>' % (X(p['at'][0]), Y(p['at'][1]), '#b8860b' if p['inner'] else '#806020'))
    for p in data['parts']:
        for q in p['pins']:
            s.append('<circle cx="%g" cy="%g" r="4" fill="#555"/>' % (X(q['at'][0]), Y(q['at'][1])))
        q = p['pins'][0]['at']
        s.append('<text x="%g" y="%g" font-size="10" font-family="sans-serif">%s</text>' % (X(q[0]) + 4, Y(q[1]) - 5, p['ref']))
    s.append('</svg>')
    return '\n'.join(s)


def main():
    data, errors = build()
    for e in errors:
        print('FAIL', e)
    a = sys.argv[1:]
    if a and a[0] == '--svg':
        open(a[1], 'w').write(svg(data))
    else:
        out = a[0] if a else os.path.join(HERE, 'bus.html')
        blob = json.dumps(data, separators=(',', ':'), ensure_ascii=False).replace('<', '\\u003c')
        tpl = open(os.path.join(HERE, 'busguide.in.html'), encoding='utf-8').read()
        with open(out, 'w', encoding='utf-8', newline='\n') as f:
            f.write(tpl.replace('__DATA__', blob))
    st = data['stats']
    if not errors:
        print('ok   stage 2 wiring guide: %d wires (%d at the module, %d inner ring, %d over the top), '
              '%.1f m in all, longest %d mm' % (st['wires'], st['module'], st['inner'], st['top'],
                                                st['mm'] / 1000, st['longest']))
    sys.exit(1 if errors else 0)


if __name__ == '__main__':
    main()
