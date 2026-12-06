#!/usr/bin/env python3
"""Stage 2 build guide, split over two boards: the stage 1 perfboard keeps the
module, and the bus card's chips go on a stripboard, joined by loose jumper
wires (Dupont) between two sets of single-row headers. Generated from
buscard.py; the stripboard's track cuts and links are worked out here from
the parts' places, and every net is checked.

Perfboard: the stage 1 build fixes the frame (module top-left pad is hole
(0, 0); HDMI on the left, USB-C above). Below the module go header P (three
rows of 12) and the port switch SW3. Each module pad stage 2 uses is wired
to its P pin; wires may cross pins (leave slack), inner ring first.

Stripboard: 41 strips running top to bottom, 34 holes each, the corner
2 x 2 holes missing (the mounting pads). Strip x, hole y from the top-left
as seen from the component side. Each chip lies across the strips, so every
pin has a strip of its own; its module-side pins run straight down (or up)
their strips to a single-row header S or T, so most module signals need no
wire on the stripboard at all. Where two nets share a strip a cut goes
between them (at a free hole, or with a knife between two holes); the
pieces of a net left apart are joined by links, shortest first.

Run: python3 bringup/busguide.py [out.html]   (default bringup/bus.html)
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
CHIP = {'U2': '74LVC245A', 'U3': '74LVC245A', 'U4': '74AHCT245', 'U5': '74LVC06A', 'U6': '74HC27',
        'SW3': 'DIP switch'}

# ---------------------------------------------------------------- footprints
def dip(n, x, y, orient):
    """Pin -> hole. 'up': notch left, pin 1 bottom-left (pins 1..n/2 along the
    lower row, the rest back along the upper row). 'right': notch right,
    pin 1 top-right. Rows 3 holes apart."""
    h, p = n // 2, {}
    for i in range(1, n + 1):
        if orient == 'up':
            p[str(i)] = (x + i - 1, y + 3) if i <= h else (x + n - i, y)
        else:
            p[str(i)] = (x + h - i, y) if i <= h else (x + i - h - 1, y + 3)
    return p


def two(a, b):
    return {'1': a, '2': b}


# ================================================================ perfboard
CORE = G.CORE
PAD = {}
for r, row in enumerate(CORE):
    for c, v in enumerate(row):
        if v:
            PAD.setdefault(v, []).append((c, r))
INNER = {(c, r) for c in range(1, 9) for r in range(1, 9) if c in (1, 8) or r in (1, 8)}
SILK = {'+3V3': '3V', '+5V_MOD': 'VB'}
P_COLS, P_ROWS, P_X, P_Y = 12, 3, -1, 12          # header P: 3 rows of 12 below the module
PERF_SW3 = dip(6, 7, 16, 'right')

# ================================================================ stripboard
SB_W, SB_H = 41, 34
MISSING = {(x, y) for x in (0, 1, SB_W - 2, SB_W - 1) for y in (0, 1, SB_H - 2, SB_H - 1)}

SB = {   # ref -> pin -> hole
    'U4': dip(20, 0, 5, 'up'), 'U2': dip(20, 10, 5, 'up'), 'U3': dip(20, 20, 5, 'up'),
    'U5': dip(14, 31, 5, 'up'), 'U6': dip(14, 14, 22, 'up'),
    'J1': {**{str(n): (9 + n, 1) for n in range(1, 11)}, **{str(n): (11 + n, 1) for n in range(11, 20)}},
    'J7': {'1': (37, 0), '2': (36, 0), '3': (35, 0), '4': (34, 0), '5': (33, 0)},
    'J5': {'1': (24, 28)},
    'R19': two((0, 3), (1, 3)),                     # +5 V (strip 0, U4's VCC) to OE5_N (strip 1)
    'R22': two((20, 4), (27, 4)),
    'JP5': two((27, 2), (27, 3)), 'JP7': two((37, 4), (37, 3)), 'JP8': two((35, 4), (35, 3)),
    'JP9': two((33, 4), (33, 3)),
    'JP1': two((34, 13), (35, 13)), 'JP2': two((36, 13), (37, 13)),
    'JP3': two((35, 16), (35, 15)), 'JP4': two((37, 16), (37, 15)),
    'R20': two((38, 18), (35, 18)), 'R21': two((38, 20), (37, 20)),
    'JP6': two((23, 31), (24, 31)),
    'C1': two((10, 3), (11, 3)), 'C2': two((20, 2), (21, 2)), 'C3': two((31, 2), (32, 2)),
    'C4': two((0, 12), (1, 12)), 'C5': two((14, 20), (13, 20)), 'C6': two((0, 14), (1, 14)),
    'C7': two((38, 24), (40, 24)),
    'D2': {'K': (39, 12), 'A': (39, 16)}, 'D3': {'A': (19, 29), 'K': (23, 29)},
}
for k in range(8):                                 # across a cut on U4's B strips: DB below, D above
    SB['R%d' % (11 + k)] = two((2 + k, 4), (2 + k, 1))
KIND = {'U': 'dip', 'J': 'hdr', 'R': 'res', 'C': 'cap', 'D': 'dio'}

# module-side headers: S (in line with the chips' module pins), T (above U5)
S_ROW, T_ROW = 10, 3
S_PINS = [(1 + k, 'DOUT%d' % k) for k in range(8)] + [(9, 'GND')] + \
         [(11 + k, 'DIN%d' % k) for k in range(8)] + [(19, 'GND')] + \
         [(21 + i, n) for i, n in enumerate(['N0_3V', 'N1_3V', 'N2_3V', 'MRD_3V', 'TPB_3V', 'CLEAR_3V', 'Q_3V'])] + \
         [(29, 'GND'), (31, 'DOE'), (33, 'INT_3V'), (35, 'FLAG_3V'), (37, 'GND'), (39, '+5V_MOD')]
T_PINS = [(31, '+3V3'), (32, 'DMA_3V'), (34, 'LDR_DAT_3V'), (36, 'LDR_CLK_3V')]
HEAD = [('S%d' % (i + 1), (x, S_ROW), n) for i, (x, n) in enumerate(S_PINS)] + \
       [('T%d' % (i + 1), (x, T_ROW), n) for i, (x, n) in enumerate(T_PINS)]

GROUP_OF = {}
for g, ns in [('Data bus', ['D%d' % i for i in range(8)] + ['DB%d' % i for i in range(8)]),
              ('Control', ['N0', 'N1', 'N2', 'MRD', 'TPB', 'CLEAR_IN', '/CLEAR', 'Q', 'OE5_N']),
              ('Interrupt, flag', ['INT_OD', 'FLAG_OD', 'PU_INT', 'PU_FLAG', '/INT', '/FLAG']),
              ('Loader', ['LDR_CLK_OD', 'LDR_DAT_OD', '/EF3', '/EF1', 'DMA_OD', '/DMA_IN']),
              ('X23', ['N2_N', 'X23_DRV', 'X23_D', 'X23']),
              ('Ground', ['GND']), ('+3.3 V', ['+3V3']), ('+5 V', ['+5V_BUS', '+5V_MOD'])]:
    for n in ns:
        GROUP_OF[n] = g
LANE = {'Inner ring': 'in', 'Outer ring': 'out', 'Module power': 'v5', 'Port switch': 'x',
        'Data bus': 'd', 'Control': 'c', 'Interrupt, flag': 'o', 'Loader': 'l', 'X23': 'x',
        'Ground': 'g', '+3.3 V': 'v3', '+5 V': 'v5', 'Cuts': 'cut', 'Jumpers': 'j', 'Parts': 'part'}
for _g in list(LANE):
    if _g in ('Data bus', 'Control', 'Interrupt, flag', 'Loader', 'X23', 'Ground', '+3.3 V', '+5 V'):
        LANE['Links: ' + _g] = LANE[_g]


def nets_of(ref):
    return {pin: net for pin, _, net in B.PARTS[ref][1]}


def labels_of(ref):
    return {pin: label for pin, label, _ in B.PARTS[ref][1]}


def stripboard():
    errors = []
    pins = {}                                     # hole -> (ref, pin, net)
    for ref, p in SB.items():
        nets = nets_of(ref)
        for pin, xy in p.items():
            if xy in pins:
                errors.append('%s.%s and %s.%s share hole %s' % (ref, pin, pins[xy][0], pins[xy][1], xy))
            if xy in MISSING or not (0 <= xy[0] < SB_W and 0 <= xy[1] < SB_H):
                errors.append('%s.%s at %s is off the board' % (ref, pin, xy))
            pins[xy] = (ref, pin, nets.get(pin, 'nc:%s.%s' % (ref, pin)))
    for name, xy, net in HEAD:
        if xy in pins:
            errors.append('header %s and %s.%s share hole %s' % (name, pins[xy][0], pins[xy][1], xy))
        pins[xy] = (name, '', net)
    # cuts: between neighbouring pins of different nets on a strip
    cuts, cut_holes = [], set()
    segs = []                                     # [x, y0, y1]
    for x in range(SB_W):
        col = sorted((y, pins[(x, y)][2]) for y in range(SB_H) if (x, y) in pins)
        bounds = []
        for (ya, na), (yb, nb) in zip(col, col[1:]):
            if na == nb:
                continue
            free = [y for y in range(ya + 1, yb) if (x, y) not in MISSING]
            if free:
                y = free[len(free) // 2]
                cuts.append({'x': x, 'y': y, 'gap': False, 'between': [ya, yb]})
                cut_holes.add((x, y))
                bounds.append((y - 1, y + 1))
            else:
                cuts.append({'x': x, 'y': ya + 0.5, 'gap': True, 'between': [ya, yb]})
                bounds.append((ya, yb))
        lo = 0
        for a, b in bounds:
            segs.append([x, lo, a])
            lo = b
        segs.append([x, lo, SB_H - 1])
    seg_net, seg_free = [], []
    for s in segs:
        x, y0, y1 = s
        ns = {pins[(x, y)][2] for y in range(y0, y1 + 1) if (x, y) in pins}
        seg_net.append(ns.pop() if len(ns) == 1 else None)
        seg_free.append([(x, y) for y in range(y0, y1 + 1)
                         if (x, y) not in pins and (x, y) not in MISSING and (x, y) not in cut_holes])
    # links: per net, join its segments shortest first
    by_net = collections.defaultdict(list)
    for i, n in enumerate(seg_net):
        if n and not n.startswith('nc:'):
            by_net[n].append(i)
    links, used = [], set()

    def overlap(ha, hb):
        # links lying along the same row over each other's holes are hard to fit
        if ha[1] != hb[1]:
            return 0
        lo, hi = sorted((ha[0], hb[0]))
        return sum(1 for l in links if l['a'][1] == l['b'][1] == ha[1]
                   and min(l['a'][0], l['b'][0]) < hi and max(l['a'][0], l['b'][0]) > lo)

    for net, ss in sorted(by_net.items()):
        done, todo = [ss[0]], ss[1:]
        while todo:
            best = None
            for a in done:
                for b in todo:
                    for ha in seg_free[a]:
                        if ha in used:
                            continue
                        for hb in seg_free[b]:
                            if hb in used:
                                continue
                            d = math.dist(ha, hb) + 0.3 * (ha[1] != hb[1]) + 3 * overlap(ha, hb)
                            if best is None or d < best[0]:
                                best = (d, ha, hb, b)
            if best is None:
                errors.append('net %s: no free hole to link a piece of strip' % net)
                break
            _, ha, hb, b = best
            used |= {ha, hb}
            links.append({'net': net, 'a': list(ha), 'b': list(hb), 'mm': round(math.dist(ha, hb) * PITCH)})
            done.append(b)
            todo.remove(b)
    # every stripboard pin with a net shares it with something
    count = collections.Counter(v[2] for v in pins.values())
    for xy, (ref, pin, net) in pins.items():
        if not net.startswith('nc:') and count[net] < 2:
            errors.append('%s%s on net %s is connected to nothing' % (ref, '.' + pin if pin else '', net))
    return pins, cuts, segs, seg_net, links, errors


def perfboard():
    """Header P pins in the order of S then T, three to a column, and the
    module wires to them."""
    order = [(n, name) for name, _, n in HEAD]
    P = []
    for i, (net, sname) in enumerate(order):
        col, row = divmod(i, P_ROWS)
        P.append({'name': 'P%d' % (i + 1), 'at': [P_X + col, P_Y + row], 'net': net, 'to': sname})
    wires, errors = [], []
    u1 = {}
    for _, label, net in B.PARTS['U1'][1]:
        u1[net] = SILK.get(net, {'GND': 'G'}.get(net, label.replace('GPIO', '')))
    gnd_pads = PAD['G']
    prev = None
    for p in P:
        net = p['net']
        if net == 'GND':                           # chain the ground pins, first one to a module G pad
            if prev is None:
                pad = min(gnd_pads, key=lambda q: math.dist(q, p['at']))
                wires.append(('Module power', 'G', pad, p))
            else:
                wires.append(('Module power', prev['name'], prev['at'], p))
            prev = p
            continue
        if net not in u1:
            errors.append('P pin net %s is not a module pad' % net)
            continue
        pad = PAD[u1[net]][0]
        grp = 'Module power' if net in ('+3V3', '+5V_MOD') else 'Inner ring' if pad in INNER else 'Outer ring'
        wires.append((grp, u1[net], pad, p))
    out = []
    for grp, a, at, p in wires:
        out.append({'board': 'perf', 'group': grp, 'net': p['net'], 'a': a, 'ah': list(at), 'b': p['name'],
                    'bh': p['at'], 'mm': round(math.dist(at, p['at']) * PITCH)})
    # SW3: the port switch, on the perfboard beside the module
    sw = nets_of('SW3')
    for pin, xy in PERF_SW3.items():
        net = sw[pin]
        if net == 'GND':
            continue
        pad = PAD[u1[net]][0]
        out.append({'board': 'perf', 'group': 'Port switch', 'net': net, 'a': u1[net], 'ah': list(pad),
                    'b': 'SW3.' + pin, 'bh': list(xy), 'mm': round(math.dist(pad, xy) * PITCH)})
    gp = [PERF_SW3[k] for k in ('4', '5', '6')]
    for a, b in zip(gp, gp[1:]):
        out.append({'board': 'perf', 'group': 'Port switch', 'net': 'GND', 'a': 'SW3', 'ah': list(a), 'b': 'SW3',
                    'bh': list(b), 'mm': round(math.dist(a, b) * PITCH)})
    g = min((q for q in P if q['net'] == 'GND'), key=lambda q: math.dist(q['at'], gp[0]))
    out.append({'board': 'perf', 'group': 'Port switch', 'net': 'GND', 'a': 'SW3', 'ah': list(gp[0]),
                'b': g['name'], 'bh': g['at'], 'mm': round(math.dist(gp[0], g['at']) * PITCH)})
    # module signals all covered?
    want = {net for _, label, net in B.PARTS['U1'][1] if label.startswith('GPIO')} - set(sw.values())
    have = {p['net'] for p in P}
    for n in sorted(want - have):
        errors.append('module net %s has no P pin' % n)
    return P, out, errors


def build():
    pins, cuts, segs, seg_net, links, errors = stripboard()
    P, pwires, e2 = perfboard()
    errors += e2
    # the netlist must be fully covered: every bus card part placed somewhere
    for ref in B.PARTS:
        if ref not in SB and ref not in ('U1', 'SW3', 'J6', 'J2', 'D1', 'DM', 'ELF'):
            errors.append('%s is not placed' % ref)
    for ref, p in SB.items():
        for pin, _, net in B.PARTS[ref][1]:
            if pin not in p:
                errors.append('%s pin %s (%s) has no hole' % (ref, pin, net))
    items = []
    order = {'Inner ring': 0, 'Outer ring': 1, 'Module power': 2, 'Port switch': 3}
    pwires.sort(key=lambda w: (order[w['group']], w['ah'][1] if w['group'] != 'Module power' else 0, w['ah'][0]))
    for w in pwires:
        w['id'] = 'p|%s|%s' % (w['a'], w['b']) if w['a'] != 'SW3' else 'p|%s|%s' % (w['ah'], w['bh'])
        items.append(w)
    for i, c in enumerate(sorted(cuts, key=lambda c: (c['y'], c['x']))):
        items.append({'board': 'strip', 'group': 'Cuts', 'id': 'c|%s|%s' % (c['x'], c['y']), 'cut': c})
    gorder = ['Data bus', 'Control', 'Interrupt, flag', 'Loader', 'X23', 'Ground', '+3.3 V', '+5 V']
    for l in sorted(links, key=lambda l: (gorder.index(GROUP_OF.get(l['net'], 'Ground')), l['net'], l['a'])):
        l.update({'board': 'strip', 'group': 'Links: ' + GROUP_OF.get(l['net'], 'Ground'),
                  'id': 'l|%s|%s|%s' % (l['net'], l['a'], l['b'])})
        items.append(l)
    # parts, low ones first
    rank = {'R': 0, 'D': 1, 'C': 2, 'J': 4, 'U': 5}
    for ref in sorted(SB, key=lambda r: (rank[r[0]] + (2 if r.startswith('JP') else 0), r)):
        items.append({'board': 'strip', 'group': 'Parts', 'id': 'f|' + ref, 'ref': ref})
    for hname, rows in (('S', [h for h in HEAD if h[0][0] == 'S']), ('T', [h for h in HEAD if h[0][0] == 'T'])):
        items.append({'board': 'strip', 'group': 'Parts', 'id': 'f|' + hname, 'ref': hname,
                      'pins': [[h[0], list(h[1]), h[2]] for h in rows]})
    for p in P:
        s = next(h for h in HEAD if h[0] == p['to'])
        items.append({'board': 'both', 'group': 'Jumpers', 'id': 'j|%s|%s' % (p['name'], s[0]), 'net': p['net'],
                      'a': p['name'], 'b': s[0], 'ah': p['at'], 'bh': list(s[1])})
    parts = []
    for ref, p in SB.items():
        lab, nets = labels_of(ref), nets_of(ref)
        part = {'ref': ref, 'kind': KIND[ref[0]], 'title': B.PARTS[ref][0], 'chip': CHIP.get(ref, ''),
                'pins': [{'n': n, 'at': list(xy), 'net': nets.get(n, ''), 'l': lab.get(n, n)} for n, xy in p.items()]}
        if ref.startswith('JP'):
            part['kind'] = 'jp'
        parts.append(part)
    stats = {'perf': len(pwires), 'inner': sum(1 for w in pwires if w['group'] == 'Inner ring'),
             'cuts': len(cuts), 'knife': sum(1 for c in cuts if c['gap']), 'links': len(links),
             'jumpers': len(P), 'linkmm': sum(l['mm'] for l in links)}
    core = [{'l': v, 'at': [c, r], 'inner': (c, r) in INNER} for r, row in enumerate(CORE)
            for c, v in enumerate(row) if v]
    sw3 = {'ref': 'SW3', 'kind': 'dip', 'chip': 'DIP switch', 'title': B.PARTS['SW3'][0],
           'pins': [{'n': n, 'at': list(xy), 'net': nets_of('SW3')[n], 'l': n} for n, xy in PERF_SW3.items()]}
    return {'items': items, 'parts': parts, 'segs': [s + [n] for s, n in zip(segs, seg_net)],
            'head': [{'name': n, 'at': list(xy), 'net': net} for n, xy, net in HEAD], 'P': P,
            'core': core, 'sw3': sw3, 'size': [SB_W, SB_H], 'missing': sorted(MISSING), 'stats': stats,
            'lanes': LANE, 'coreNames': G.CORE_NAMES}, errors


def main():
    data, errors = build()
    for e in errors:
        print('FAIL', e)
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, 'bus.html')
    blob = json.dumps(data, separators=(',', ':'), ensure_ascii=False).replace('<', '\\u003c')
    tpl = open(os.path.join(HERE, 'busguide.in.html'), encoding='utf-8').read()
    with open(out, 'w', encoding='utf-8', newline='\n') as f:
        f.write(tpl.replace('__DATA__', blob))
    st = data['stats']
    if not errors:
        print('ok   stage 2 build guide: perfboard %d wires (%d inner ring), %d jumpers, stripboard %d cuts '
              '(%d with a knife), %d links (%.1f m)' % (st['perf'], st['inner'], st['jumpers'], st['cuts'],
                                                         st['knife'], st['links'], st['linkmm'] / 1000))
    sys.exit(1 if errors else 0)


if __name__ == '__main__':
    main()
