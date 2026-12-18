#!/usr/bin/env python3
"""Stage 2 build guide, split over two boards: the stage 1 perfboard keeps the
module, and the bus card's chips go on a stripboard, joined by loose jumper
wires (Dupont) between two sets of single-row headers. Generated from
buscard.py; the stripboard's track cuts and links are worked out here from
the parts' places, and every net is checked.

Perfboard: the stage 1 build fixes the frame (module top-left pad is hole
(0, 0); HDMI on the left, USB-C above). Below the module go header P (three
rows of 12) and the port switch SW3. Each module pad stage 2 uses is wired
to its P pin; wires may cross pins (leave slack). They go on from the
module's bottom row up, filling P from its row nearest the module outward,
so each wire lies over the ones before it and no pad is buried; SW3 last.

Stripboard: 41 strips running top to bottom, 34 holes each, the corner
2 x 2 holes missing (the mounting pads). It is also the slot card: the
strips' bottom ends are its edge fingers in an Elf II slot (see FINGERS). Strip x, hole y from the top-left
as seen from the component side. Each chip lies across the strips, so every
pin has a strip of its own; its module-side pins run straight down (or up)
their strips to a single-row header S or T, so most module signals need no
wire on the stripboard at all. Where two nets share a strip a cut goes
between them (at a free hole, or with a knife between two holes); the
pieces of a net left apart are joined by links, shortest first.

Run: python3 bringup/busguide.py [out.html]   (default bringup/bus.html)
Exit status 1 if the layout and the netlist disagree."""
import collections, heapq, importlib.util, json, math, os, sys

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
def dip(n, x, y, orient, gap=3):
    """Pin -> hole. 'up': notch left, pin 1 bottom-left (pins 1..n/2 along the
    lower row, the rest back along the upper row). 'right': notch right,
    pin 1 top-right. Rows `gap` holes apart: 3 for a DIP (0.3 in), 6 for a
    0.6 in wide adapter."""
    h, p = n // 2, {}
    for i in range(1, n + 1):
        if orient == 'up':
            p[str(i)] = (x + i - 1, y + gap) if i <= h else (x + n - i, y)
        else:
            p[str(i)] = (x + h - i, y) if i <= h else (x + i - h - 1, y + gap)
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
PERF_SW3 = dip(6, -1, 16, 'right')

# ================================================================ stripboard
SB_W, SB_H = 41, 34
MISSING = {(x, y) for x in (0, 1, SB_W - 2, SB_W - 1) for y in (0, 1, SB_H - 2, SB_H - 1)}

# The stripboard is a slot card: its strips end at the bottom edge (hole row
# 34) as fingers, copper side to the slot's even contacts (to the right, seen
# from the front of the Elf II). Strips 3-39 meet even pins 8-80; strips
# 1-2 and 40-41 are cut back at the corners and reach nothing, so +5 V
# (pins 2, 4) comes in on a jumper wire (PWR). Bus pins: AVIELF2v1-Sch.pdf.
EVEN = {2: '+5V', 4: '+5V', 6: 'CLOCK', 8: '/CLOCK', 10: '/LOAD', 12: '/DMA_IN', 14: 'RUN', 16: '/DMA_OUT',
        18: 'Q', 20: '/INT', 22: 'SC1', 24: '/MWR', 26: 'SC0', 28: 'TPA', 30: '/MRD', 32: 'TPB',
        34: 'D7', 36: 'A7', 38: 'D6', 40: 'A6', 42: 'D5', 44: 'A5', 46: 'D4', 48: 'A4', 50: 'D3',
        52: 'A3', 54: 'D2', 56: 'A2', 58: 'D1', 60: 'A1', 62: 'D0', 64: 'A0', 66: '/EF1', 68: 'N2',
        70: '/EF2', 72: 'N1', 74: '/EF3', 76: 'N0', 78: '/EF4', 80: 'GND', 82: 'GND', 84: 'X84', 86: 'BUS_CLK'}
FINGER_ROW, SLOT_ROWS = SB_H - 1, 3          # the bottom 3 hole rows go into the slot: nothing there
FINGERS = {x: 8 + 2 * (x - 2) for x in range(2, 39)}      # strip -> bus pin
ELF_NET = {p: n for p, (n, _) in B.ELF.items()}            # bus pin -> card net (buscard.ELF)

# U5 is a SOIC on an adapter. The user's adapters (2026-12-12) are 0.6 in wide:
# from one pin row to the other is 6 hole steps, so the adapter spans 7 holes
# with 5 between its rows (a DIP: 3 steps, 4 holes, 2 between). With a 0.3 in
# adapter set 3.
ADAPTER_GAP = 6
CHIPS = {'U4': (20, 2, 4, 'right', 3), 'U2': (20, 13, 4, 'right', 3), 'U3': (20, 24, 4, 'right', 3),
         'U5': (14, 34, 4, 'right', ADAPTER_GAP), 'U6': (14, 2, 16, 'up', 3)}
SB = {ref: dip(n, x, y, o, g) for ref, (n, x, y, o, g) in CHIPS.items()}
SB.update({   # ref -> pin -> hole
    'PWR': {'1': (0, 4), '2': (1, 4)},              # +5 V and GND in on jumper wires
    'J5': {'1': (10, 25)},
    'R19': two((11, 9), (10, 9)),
    'R22': two((33, 9), (26, 9)),
    'JP1': two((37, 3), (37, 2)), 'JP2': two((35, 3), (35, 2)),
    'JP5': two((26, 11), (26, 10)),
    'JP7': two((34, 12), (35, 12)), 'JP8': two((36, 14), (37, 14)), 'JP9': two((38, 10), (39, 10)),
    'JP3': two((9, 24), (8, 24)), 'R20': two((12, 26), (9, 26)),
    'JP4': two((33, 15), (33, 16)), 'R21': two((30, 13), (33, 13)),
    'JP6': two((11, 23), (10, 23)),
    'C1': two((22, 9), (21, 9)), 'C2': two((33, 11), (32, 11)), 'C3': two((40, 13), (38, 13)),
    'C4': two((0, 10), (1, 10)), 'C5': two((0, 17), (1, 17)), 'C6': two((0, 5), (1, 5)),
    'C7': two((0, 14), (1, 14)),
    'D2': {'K': (12, 5), 'A': (12, 9)}, 'D3': {'A': (7, 21), 'K': (11, 21)},
    # pull-downs (stripboard v2): 10 kΩ on U5's inputs, 100 kΩ on N0-N2 and TPB
    'R23': two((40, 3), (39, 3)), 'R24': two((38, 0), (34, 0)), 'R25': two((36, 3), (33, 3)),
    'R26': two((35, 10), (32, 10)), 'R27': two((37, 10), (38, 12)), 'R28': two((39, 14), (38, 14)),
    'R29': two((36, 25), (38, 25)), 'R30': two((5, 21), (8, 21)), 'R31': two((29, 13), (32, 13)),
    'R32': two((14, 28), (16, 28)),
})
for k in range(8):                     # 220 Ω across a cut on U4's DB strips: DB above, D below
    SB['R%d' % (11 + k)] = two((9 - k, 8), (9 - k, 12))      # flat over 4 holes
# below U5 everything moves down with its lower row (a 0.6 in adapter: 3 holes)
for _r in ('R22', 'JP5', 'JP7', 'JP8', 'JP9', 'JP4', 'C2', 'C3', 'R28'):
    SB[_r] = {k: (x, y + ADAPTER_GAP - 3) for k, (x, y) in SB[_r].items()}
# re-placed 2026-12-12 after two reviews and the user's check of the decoupling: bodies that
# overlapped, resistors too short to lie flat, a diode against the sockets, links over pins,
# decoupling capacitors far from their chips (placed by a search scored on the checks below)
SB.update({
    'D2': {'K': (12, 8), 'A': (12, 12)},
    'R25': {'1': (36, 1), '2': (34, 1)},
    'R26': {'1': (35, 13), '2': (31, 13)},
    'R27': {'1': (37, 14), '2': (38, 14)},
    'R21': {'1': (28, 17), '2': (33, 17)},
    'R31': {'1': (29, 16), '2': (24, 16)},
    'R30': {'1': (5, 21), '2': (1, 21)},
    'JP9': {'1': (31, 10), '2': (30, 10)},
    'R28': {'1': (39, 13), '2': (38, 13)},
    'R23': {'1': (40, 5), '2': (34, 5)},      # pull-downs flat under U5's adapter, by its pins
    'C4': {'1': (11, 1), '2': (10, 1)},
    'C1': {'1': (22, 8), '2': (21, 8)},
    'C2': {'1': (33, 9), '2': (32, 9)},
    'C3': {'1': (40, 13), '2': (40, 14)},
    'C5': {'1': (0, 16), '2': (1, 16)},
    'R24': {'1': (38, 7), '2': (34, 7)},
    'JP2': {'1': (35, 3), '2': (35, 2)},
    'JP1': {'1': (37, 3), '2': (37, 2)},
    'R20': {'1': (10, 27), '2': (9, 27)},
})
KIND = {'U': 'dip', 'J': 'hdr', 'R': 'res', 'C': 'cap', 'D': 'dio', 'P': 'hdr'}
NOT_ON_STRIP = ('U1', 'SW3', 'J6', 'J2', 'D1', 'DM', 'ELF', 'J1', 'J7')   # J1, J7: the fingers do it
EXTRA = {'PWR': ('Power in: +5 V and GND on jumper wires (slot pins 2/4 are out of reach)',
                 {'1': '+5V_BUS', '2': 'GND'})}

# module-side headers: S above the chips (in line with their module pins), T below U5
S_ROW, T_ROW = 2, 6 + ADAPTER_GAP      # T just below U5's lower row
S_PINS = [(2, 'GND')] + [(10 - k, 'DOUT%d' % k) for k in range(8)][::-1] + [(12, '+5V_MOD'), (13, 'GND')] + \
         [(21 - k, 'DIN%d' % k) for k in range(8)][::-1] + [(24, 'GND')] + \
         [(32 - i, n) for i, n in enumerate(['N0_3V', 'N1_3V', 'N2_3V', 'MRD_3V', 'TPB_3V', 'CLEAR_3V', 'Q_3V'])][::-1] + \
         [(25, 'HOSTPWR_3V'), (34, 'GND'), (36, 'FLAG_3V'), (38, 'INT_3V'), (40, 'DOE')]
T_PINS = [(35, 'LDR_CLK_3V'), (37, 'LDR_DAT_3V'), (39, 'DMA_3V'), (40, '+3V3')]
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


def row_group(pad):
    """The step group of a module wire: its pad's row, counted from the bottom."""
    n = len(CORE) - pad[1]
    return 'Module row %d%s' % (n, ' (bottom)' if n == 1 else ' (top)' if n == len(CORE) else '')


LANE = {'Port switch': 'x',
        'Data bus': 'd', 'Control': 'c', 'Interrupt, flag': 'o', 'Loader': 'l', 'X23': 'x',
        'Ground': 'g', '+3.3 V': 'v3', '+5 V': 'v5', 'Cuts': 'cut', 'Jumpers': 'j', 'Parts': 'part',
        'Slot edge': 'part', 'Power wires': 'v5'}
for _r in range(len(CORE)):
    LANE[row_group((0, _r))] = ('in', 'out')[_r % 2]
for _g in list(LANE):
    if _g in ('Data bus', 'Control', 'Interrupt, flag', 'Loader', 'X23', 'Ground', '+3.3 V', '+5 V'):
        LANE['Links: ' + _g] = LANE[_g]


def nets_of(ref):
    if ref in EXTRA:
        return dict(EXTRA[ref][1])
    return {pin: net for pin, _, net in B.PARTS[ref][1]}


def labels_of(ref):
    if ref in EXTRA:
        return {}
    return {pin: label for pin, label, _ in B.PARTS[ref][1]}


def title_of(ref):
    if ref == 'C6':      # buscard.py still says "at J1", the old DM header; on the stripboard it is at PWR
        return '100 nF at the power input (PWR)'
    return EXTRA[ref][0] if ref in EXTRA else B.PARTS[ref][0]


# Bodies. A part covers the holes between its leads (a chip or adapter the
# holes between its two rows). Nothing else may use those holes (a link may
# pass over a chip, insulated, but not end under it), and a resistor or diode either lies flat over at
# least FLAT_MIN holes (1/4 W resistor 6.3 mm, DO-41 5.2 mm, with room to
# bend the leads) or stands on end over 1. Lead spans are along a strip or a
# row, never diagonal.
FLAT_MIN = {'R': 4, 'D': 4}

# Decoupling: each 100 nF belongs to a chip. If a lead isn't on the same piece
# of strip as the chip's supply pin, a link of its own joins them, as short as
# the free holes allow; then the loop (cap, VCC pin, chip, GND pin, cap) is
# measured through copper and wire. A DIP's supply pins are at opposite
# corners, so the loop can't be much under twice the chip's diagonal: it may
# be at most that plus LOOP_SLACK.
DECOUPLE = {'C1': ('U2', '20', '10'), 'C2': ('U3', '20', '10'), 'C3': ('U5', '14', '7'),
            'C4': ('U4', '20', '10'), 'C5': ('U6', '14', '7')}
# Supply feeds: a chip pin whose piece of strip gets its own link to the power input,
# so the 5 V bus driver doesn't draw its current through a chain of links.
FEEDS = [('U4', '20', 'PWR', '1')]
LOOP_SLACK = 35        # mm, a rule of thumb: a link round a socket's end
LOOP_ADAPTER = 25      # more for U5: its GND pin is reachable only through the adapter's open side


def body(ref):
    """(holes under the body other than its own pins, fit) for a placed part;
    fit is 'socket', 'flat', 'standing' or '' (small parts), or an error."""
    p = SB.get(ref)
    if p is None or ref in EXTRA:
        return set(), ''
    if ref in CHIPS:
        xs, ys = [a for a, _ in p.values()], [b for _, b in p.values()]
        cells = {(x, y) for x in range(min(xs), max(xs) + 1) for y in range(min(ys) + 1, max(ys))}
        # U5's adapter stands on two single-row female headers: open between them,
        # and its board is 5 mm up, so links may run and end underneath (fit them first)
        return cells, 'adapter' if CHIPS[ref][4] > 3 else 'socket'
    if len(p) != 2:
        return set(), ''
    a, b = list(p.values())
    if a[0] != b[0] and a[1] != b[1]:
        return set(), 'diagonal'
    span = abs(a[0] - b[0]) + abs(a[1] - b[1])
    k = ref.rstrip('0123456789')
    between = {(x, y) for x in range(min(a[0], b[0]), max(a[0], b[0]) + 1)
               for y in range(min(a[1], b[1]), max(a[1], b[1]) + 1)} - {a, b}
    if k in FLAT_MIN:
        if k == 'R' and span <= 2:                # on end: the top lead bent down 2.5 or 5 mm away
            return set(), 'standing'
        if span < FLAT_MIN[k]:
            return between, 'too short to lie flat (%d holes): stand it on end over 1 or 2, or lie it over %d' % (span, FLAT_MIN[k])
        return between, 'flat'
    return between, ''


LOOPS = {}
TIPS = {   # fit notes from the reviews
    'R19': 'Lean its body away from D2 (next strip): their bodies touch at 2.54 mm centres.',
    'R23': 'Lies flat under U5\'s adapter, touching its upper female header: fit it before the headers, seated toward hole row 7.',
    'R24': 'Lies flat under U5\'s adapter: fit it before the adapter\'s two female headers.',
    'C4': 'One row from header S\'s Dupont housings: lean it toward the top edge.',
    'C7': 'Its 5 mm can sits over link ends: fit it after the links beneath it, standing a little proud.',
    'R25': 'Stands hard against header S\'s housing with link ends around it: fit it after those links, leaning toward the top edge.',
    'C1': 'Flush against U2\'s socket edge: lean it away from the socket.',
    'C5': 'Close to U6\'s socket end: lean it away.',
    'C6': 'Just below PWR and beside U4\'s socket end: lean it toward hole 7, away from PWR.',
    'PWR': 'End to end with U4\'s socket: fit it after the socket; if it won\'t seat beside a longer stamped socket, file the socket\'s end.',
}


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
    under, chip_cells = {}, set()                 # hole -> the part whose body covers it
    for ref in SB:
        cells, fit = body(ref)
        if fit not in ('socket', 'adapter', 'flat', 'standing', ''):
            errors.append('%s: %s' % (ref, fit))
        for xy in cells:
            # under U5's raised adapter (about 8 mm clear) a resistor may lie flat
            low = fit == 'adapter' and xy in pins and pins[xy][0][0] == 'R' and body(pins[xy][0])[1] == 'flat'
            if xy in pins and not low:
                errors.append('%s.%s at %s is under %s\'s body' % (pins[xy][0], pins[xy][1], xy, ref))
            if xy in under:
                errors.append('%s and %s overlap at %s' % (under[xy], ref, xy))
            if fit != 'adapter':
                under[xy] = ref
        if fit == 'socket':
            chip_cells |= cells | set(SB[ref].values())
    for ref in SB:                                # a flat body is about a hole wide: not beside a socket
        cells, fit = body(ref)
        if fit == 'flat':
            a, b = list(SB[ref].values())
            side = [(1, 0), (-1, 0)] if a[0] == b[0] else [(0, 1), (0, -1)]
            if any((x + dx, y + dy) in chip_cells for x, y in cells | {a, b} for dx, dy in side):
                errors.append('%s lies against a socket: no room for its body' % ref)
    for xy, v in pins.items():
        if v[0][0] == 'C' and xy[1] in (S_ROW, T_ROW):
            errors.append('%s.%s at %s is in a header row: no room beside the Dupont housings' % (v[0], v[1], xy))
        if xy[1] > FINGER_ROW - SLOT_ROWS:
            errors.append('%s.%s at %s is in the slot' % (v[0], v[1], xy))
    unused = set()
    for x, bp in FINGERS.items():
        net = ELF_NET.get(bp)
        if net is None:
            net = 'bus:' + EVEN[bp]
            unused.add(x)
        pins[(x, FINGER_ROW)] = ('finger', str(bp), net)
    slot = {(x, y) for x in range(SB_W) for y in range(FINGER_ROW - SLOT_ROWS + 1, SB_H)}
    edge = FINGER_ROW - SLOT_ROWS                 # unused fingers are cut here, at the slot's mouth
    # cuts: between neighbouring pins of different nets on a strip
    cuts, cut_holes = [], set()
    segs = []                                     # [x, y0, y1]
    for x in range(SB_W):
        col = sorted((y, pins[(x, y)][2]) for y in range(SB_H) if (x, y) in pins)
        bounds = []
        if x in unused and len(col) == 1:          # a bare strip on an unused bus line: cut it anyway
            cuts.append({'x': x, 'y': edge, 'gap': False, 'between': [edge - 1, FINGER_ROW]})
            cut_holes.add((x, edge))
            bounds.append((edge - 1, edge + 1))
        for (ya, na), (yb, nb) in zip(col, col[1:]):
            if na == nb:
                continue
            free = [y for y in range(ya + 1, yb) if (x, y) not in MISSING and (x, y) not in slot]
            if x in unused and yb == FINGER_ROW and edge in free:
                free = [edge]
            if free:
                y = free[len(free) // 2]
                cuts.append({'x': x, 'y': y, 'gap': False, 'between': [ya, yb]})
                cut_holes.add((x, y))
                bounds.append((y - 1, y + 1))
            else:
                cuts.append({'x': x, 'y': ya + 0.5, 'gap': True, 'between': [ya, yb]})
                bounds.append((ya, yb))
        if x not in FINGERS and col and col[-1][0] < edge and (x, edge) not in MISSING:
            # the outer strips have no finger, but their copper runs to the corner
            # pads beside the slot: cut them at the slot's mouth all the same
            cuts.append({'x': x, 'y': edge, 'gap': False, 'between': [col[-1][0], edge + 1]})
            cut_holes.add((x, edge))
            bounds.append((edge - 1, edge + 1))
        bounds.sort()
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
                         if (x, y) not in pins and (x, y) not in MISSING and (x, y) not in cut_holes
                         and (x, y) not in slot and (x, y) not in under and y not in (S_ROW, T_ROW)])
    # links: per net, join its segments shortest first
    by_net = collections.defaultdict(list)
    for i, n in enumerate(seg_net):
        if n and not n.startswith(('nc:', 'bus:')):
            by_net[n].append(i)
    links, used = [], set()
    # A link lies on the parts side: running straight over another part's pin
    # or along a header row it can't; over a socket it must go round an end.
    # Those cost extra, so the router avoids them where it can, and what is
    # left is named in the step (over).
    pin_holes = [xy for xy in pins if xy[1] <= FINGER_ROW]
    wall = {}             # holes a link can't run straight across: a socket, pin rows and all;
    for ref in CHIPS:     # U5's adapter: its two female headers (it is open between them)
        xs, ys = [q[0] for q in SB[ref].values()], [q[1] for q in SB[ref].values()]
        rows = range(min(ys), max(ys) + 1) if body(ref)[1] == 'socket' else (min(ys), max(ys))
        for x in range(min(xs), max(xs) + 1):
            for y in rows:
                wall[(x, y)] = ref

    def over(a, b):
        lo_x, hi_x, lo_y, hi_y = min(a[0], b[0]), max(a[0], b[0]), min(a[1], b[1]), max(a[1], b[1])
        dx, dy = b[0] - a[0], b[1] - a[1]
        n2 = dx * dx + dy * dy or 1
        hit = []
        for p in pin_holes:
            if p == a or p == b or not (lo_x - 1 <= p[0] <= hi_x + 1 and lo_y - 1 <= p[1] <= hi_y + 1):
                continue
            t = max(0, min(1, ((p[0] - a[0]) * dx + (p[1] - a[1]) * dy) / n2))
            if math.hypot(a[0] + t * dx - p[0], a[1] + t * dy - p[1]) < 0.35:
                hit.append(p)
        steps = 8 * max(abs(dx), abs(dy), 1)
        socks = sorted({wall[c] for c in ((round(a[0] + dx * i / steps), round(a[1] + dy * i / steps)) for i in range(steps + 1))
                        if c in wall and c not in (a, b)})
        return hit, socks

    # Links run on the parts side: a route over the hole grid (8 ways), never
    # over another part's pin or a header pin, never across a socket or U5's
    # headers, not diagonally between two blocked holes, not into the slot.
    blocked = set(pins) | set(wall) | MISSING
    top_row = FINGER_ROW - SLOT_ROWS
    routes = {}

    def route(a, b):
        """(holes of wire, path) for a link a-b round everything in the way, or (None, None)."""
        key = (a, b) if a <= b else (b, a)
        if key in routes:
            return routes[key]
        free = lambda c: (c == a or c == b or c not in blocked) and 0 <= c[0] < SB_W and 0 <= c[1] <= top_row
        dist, prev, q = {a: 0.0}, {}, [(math.dist(a, b), 0.0, a)]
        while q:
            _, g, u = heapq.heappop(q)
            if u == b:
                break
            if g > dist[u]:
                continue
            for dx in (-1, 0, 1):
                for dy in (-1, 0, 1):
                    v = (u[0] + dx, u[1] + dy)
                    if (dx or dy) and free(v) and not (dx and dy and not free((u[0] + dx, u[1])) and not free((u[0], u[1] + dy))):
                        ng = g + (1.4142 if dx and dy else 1.0)
                        if ng < dist.get(v, 1e9):
                            dist[v], prev[v] = ng, u
                            heapq.heappush(q, (ng + math.dist(v, b), ng, v))
        if b not in dist:
            routes[key] = (None, None, None)
            return routes[key]
        path, c = [b], b
        while c != a:
            c = prev[c]
            path.append(c)
        path.reverse()
        # keep only the corners
        pts = [path[0]]
        for k in range(1, len(path) - 1):
            d1 = (path[k][0] - path[k - 1][0], path[k][1] - path[k - 1][1])
            d2 = (path[k + 1][0] - path[k][0], path[k + 1][1] - path[k][1])
            if d1 != d2:
                pts.append(path[k])
        pts.append(path[-1])
        real = sum(math.dist(path[k], path[k + 1]) for k in range(len(path) - 1))
        routes[key] = (real, pts, path)
        return routes[key]

    def link(net, ha, hb, **extra):
        n, pts, path = route(ha, hb)
        straight = len(pts) == 2
        return dict(net=net, a=list(ha), b=list(hb), route=[list(p) for p in pts], bent=not straight,
                    mm=round(n * PITCH + 4), over=[], socks=[], **extra)

    seg_of = {}
    for i, (x, y0, y1) in enumerate(segs):
        for y in range(y0, y1 + 1):
            seg_of[(x, y)] = i
    partner = collections.defaultdict(set)        # pieces already joined by a decoupling link
    for cap, (chip, vp, gp) in sorted(DECOUPLE.items()):
        if cap not in SB:
            continue
        cn = nets_of(cap)
        for pin, at in SB[cap].items():
            want = SB[chip][vp] if cn[pin] != 'GND' else SB[chip][gp]
            a, b = seg_of.get(at), seg_of.get(want)
            if a is None or b is None or a == b or b in partner[a]:
                continue
            fa = [h for h in seg_free[a] if h not in used]
            fb = [h for h in seg_free[b] if h not in used]
            if not fa or not fb:
                errors.append('%s: no free hole for its own link to %s pin %s' % (cap, chip, vp if cn[pin] != 'GND' else gp))
                continue
            pairs = sorted(((p, q) for p in fa for q in fb),
                           key=lambda pq: math.dist(pq[0], pq[1]) + math.dist(pq[0], at) + math.dist(pq[1], want))[:200]
            scored = [(route(p, q)[0], p, q) for p, q in pairs]
            scored = [(n + math.dist(p, at) + math.dist(q, want), p, q) for n, p, q in scored if n is not None]
            if not scored:
                errors.append('%s: no route for its own link to %s' % (cap, chip))
                continue
            _, ha, hb = min(scored)
            used |= {ha, hb}
            links.append(link(cn[pin], ha, hb, decouple='%s to %s pin %s' % (cap, chip, vp if cn[pin] != 'GND' else gp)))
            partner[a].add(b); partner[b].add(a)

    for chip, cp, src, sp in FEEDS:
        a, b = seg_of.get(SB[chip][cp]), seg_of.get(SB[src][sp])
        if a is None or b is None or a == b or b in partner[a]:
            continue
        at, want = SB[chip][cp], SB[src][sp]
        fa = [h for h in seg_free[a] if h not in used]
        fb = [h for h in seg_free[b] if h not in used]
        pairs = sorted(((p, q) for p in fa for q in fb), key=lambda pq: math.dist(pq[0], pq[1]) + math.dist(pq[0], at) + math.dist(pq[1], want))[:200]
        scored = [(route(p, q)[0], p, q) for p, q in pairs]
        scored = [(n + math.dist(p, at) + math.dist(q, want), p, q) for n, p, q in scored if n is not None]
        if not scored:
            errors.append('%s pin %s: no route for its feed from %s' % (chip, cp, src))
            continue
        _, ha, hb = min(scored)
        used |= {ha, hb}
        links.append(link(nets_of(chip)[cp], ha, hb, decouple='%s pin %s fed from %s pin %s' % (chip, cp, src, sp)))
        partner[a].add(b); partner[b].add(a)

    def closure(i):
        out, stack = {i}, [i]
        while stack:
            for j in partner[stack.pop()]:
                if j not in out:
                    out.add(j); stack.append(j)
        return out

    def overlap(ha, hb):
        # links lying along the same row over each other's holes are hard to fit
        if ha[1] != hb[1]:
            return 0
        lo, hi = sorted((ha[0], hb[0]))
        return sum(1 for l in links if l['a'][1] == l['b'][1] == ha[1]
                   and min(l['a'][0], l['b'][0]) < hi and max(l['a'][0], l['b'][0]) > lo)

    for net, ss in sorted(by_net.items()):
        c0 = closure(ss[0])
        done, todo = [i for i in ss if i in c0], [i for i in ss if i not in c0]
        while todo:
            short = []
            for a in done:
                for b in todo:
                    for ha in seg_free[a]:
                        if ha in used:
                            continue
                        for hb in seg_free[b]:
                            if hb in used:
                                continue
                            short.append((math.dist(ha, hb) + 0.3 * (ha[1] != hb[1]) + 3 * overlap(ha, hb), ha, hb, b))
            short.sort()
            best = None
            for d, ha, hb, b in short:            # nearest first; a route is never shorter than straight
                if best is not None and d >= best[0]:
                    break
                n = route(ha, hb)[0]
                if n is None:
                    continue
                d += n - math.dist(ha, hb)
                if best is None or d < best[0]:
                    best = (d, ha, hb, b)
            if best is None:
                stuck = [segs[i] for i in todo + done if not [h for h in seg_free[i] if h not in used]]
                errors.append('net %s: no free hole to link a piece of strip, or no route (pieces with none: %s)'
                              % (net, ', '.join('strip %d holes %d-%d' % (s[0] + 1, s[1] + 1, s[2] + 1) for s in stuck)))
                break
            _, ha, hb, b = best
            used |= {ha, hb}
            links.append(link(net, ha, hb))
            for j in closure(b):
                if j in todo:
                    done.append(j)
                    todo.remove(j)
    # Fitting order: a link whose route passes over another link's end hole lies
    # on top of it, so it goes in after that one. Links sharing a run are drawn
    # side by side (bundle: how many earlier ones share it).
    def cells(l):
        out = set()
        p = l['route']
        for (x0, y0), (x1, y1) in zip(p, p[1:]):
            n = max(abs(x1 - x0), abs(y1 - y0), 1)
            out |= {(x0 + (x1 - x0) * i // n, y0 + (y1 - y0) * i // n) for i in range(n + 1)}
        return out
    cs = [cells(l) for l in links]
    for i, l in enumerate(links):
        mid = cs[i] - {tuple(l['a']), tuple(l['b'])}
        l['after'] = sorted({j for j, m in enumerate(links) if j != i and (tuple(m['a']) in mid or tuple(m['b']) in mid)})
        l['bundle'] = sum(1 for j in range(i) if len(cs[i] & cs[j]) >= 3)
    # the decoupling loops, through copper (2.54 mm a hole) and wire
    adj = collections.defaultdict(list)
    for x, y0, y1 in segs:
        for y in range(y0, y1):
            adj[(x, y)].append(((x, y + 1), PITCH)); adj[(x, y + 1)].append(((x, y), PITCH))
    for l in links:
        a, b = tuple(l['a']), tuple(l['b'])
        adj[a].append((b, l['mm'])); adj[b].append((a, l['mm']))

    def path(a, b):
        d, q = {a: 0}, [(0, a)]
        while q:
            c, u = heapq.heappop(q)
            if u == b:
                return c
            if c > d[u]:
                continue
            for v, w in adj[u]:
                if c + w < d.get(v, 1e9):
                    d[v] = c + w
                    heapq.heappush(q, (c + w, v))
        return None
    loops = {}
    for cap, (chip, vp, gp) in sorted(DECOUPLE.items()):
        if cap not in SB:
            continue
        cn = nets_of(cap)
        lv = next(at for pin, at in SB[cap].items() if cn[pin] != 'GND')
        lg = next(at for pin, at in SB[cap].items() if cn[pin] == 'GND')
        pv, pg = path(lv, SB[chip][vp]), path(lg, SB[chip][gp])
        chip_len = math.dist(SB[chip][vp], SB[chip][gp]) * PITCH
        if pv is None or pg is None:
            errors.append('%s: not connected to %s\'s supply pins' % (cap, chip))
            continue
        loops[cap] = round(pv + pg + chip_len)
        limit = 2 * chip_len + LOOP_SLACK + (LOOP_ADAPTER if body(chip)[1] == 'adapter' else 0)
        if loops[cap] > limit:
            errors.append('%s: decoupling loop for %s is %d mm (at most %d)' % (cap, chip, loops[cap], limit))
    LOOPS.clear(); LOOPS.update(loops)
    # every stripboard pin with a net shares it with something
    count = collections.Counter(v[2] for v in pins.values())
    for xy, (ref, pin, net) in pins.items():
        if not net.startswith(('nc:', 'bus:')) and count[net] < 2:
            errors.append('%s%s on net %s is connected to nothing' % (ref, '.' + pin if pin else '', net))
    # the bus pins the netlist puts on the slot are where the fingers say
    reach = collections.defaultdict(list)
    for bp, net in ELF_NET.items():
        reach[net].append(bp in FINGERS.values())
    for net, ok in reach.items():
        if not any(ok) and net not in ('+5V_BUS', 'X23'):   # +5 V: PWR; X23: J5, a flying wire
            errors.append('bus net %s reaches no finger' % net)
    for bp, sig in B.AVI_BUS.items():
        if bp in EVEN and EVEN[bp].lstrip('/') != sig:
            errors.append('bus pin %d: EVEN says %s, buscard.AVI_BUS %s' % (bp, EVEN[bp], sig))
    return pins, cuts, segs, seg_net, links, errors


def assign(cost):
    """Minimum-cost assignment (Hungarian method) of rows to columns of a
    square cost matrix: returns the column for each row."""
    n = len(cost)
    INF = float('inf')
    u, v, p, way = [0] * (n + 1), [0] * (n + 1), [0] * (n + 1), [0] * (n + 1)
    for i in range(1, n + 1):
        p[0], j0 = i, 0
        minv, used = [INF] * (n + 1), [False] * (n + 1)
        while True:
            used[j0] = True
            i0, delta, j1 = p[j0], INF, 0
            for j in range(1, n + 1):
                if not used[j]:
                    cur = cost[i0 - 1][j - 1] - u[i0] - v[j]
                    if cur < minv[j]:
                        minv[j], way[j] = cur, j0
                    if minv[j] < delta:
                        delta, j1 = minv[j], j
            for j in range(n + 1):
                if used[j]:
                    u[p[j]] += delta
                    v[j] -= delta
                else:
                    minv[j] -= delta
            j0 = j1
            if p[j0] == 0:
                break
        while j0:
            j1 = way[j0]
            p[j0] = p[j1]
            j0 = j1
    col = [0] * n
    for j in range(1, n + 1):
        col[p[j] - 1] = j - 1
    return col


def perfboard():
    """Header P pins in the order of S then T, three to a column, and the
    module wires to them."""
    u1 = {}
    for _, label, net in B.PARTS['U1'][1]:
        u1[net] = SILK.get(net, {'GND': 'G'}.get(net, label.replace('GPIO', '')))
    gnd_pad = min(PAD['G'], key=lambda q: (-q[1], q[0]))      # bottom-left: P's ground pins go in first
    # The wires go on from the module's bottom row up, each lying over the
    # ones before it, and fill P from its row nearest the module outward:
    # a module row takes what is left of the P row being filled, then the
    # next. Within that, the shortest wires (a minimum-length matching does
    # not cross). The jumpers to S and T are loose, so P's order is free.
    slots = [[P_X + i // P_ROWS, P_Y + i % P_ROWS] for i in range(len(HEAD))]
    def pad_of(net):
        return gnd_pad if net == 'GND' else PAD[u1[net]][0]
    level = {h: len(CORE) - 1 - pad_of(n)[1] for h, (_, _, n) in enumerate(HEAD)}
    free, slot_of = set(range(len(slots))), {}
    for lv in sorted(set(level.values())):
        hs = [h for h in level if level[h] == lv]
        row0 = min(slots[j][1] for j in free)
        cand = sorted(free)
        cost = [[math.dist(pad_of(HEAD[h][2]), slots[j]) + 1000 * (slots[j][1] - row0) for j in cand]
                for h in hs] + [[0] * len(cand) for _ in range(len(cand) - len(hs))]
        for h, k in zip(hs, assign(cost)):
            slot_of[h] = cand[k]
            free.discard(cand[k])
    P = [None] * len(slots)
    for h, sl in slot_of.items():
        name, _, net = HEAD[h]
        P[sl] = {'name': 'P%d' % (sl + 1), 'at': slots[sl], 'net': net, 'to': name}
    wires, errors = [], []
    prev = None
    for p in P:
        net = p['net']
        if net == 'GND':                           # chain the ground pins, first one to the module's G pad
            if prev is None:
                wires.append((row_group(gnd_pad), 'G', gnd_pad, p))
            else:
                wires.append((row_group(gnd_pad), prev['name'], prev['at'], p))
            prev = p
            continue
        if net not in u1:
            errors.append('P pin net %s is not a module pad' % net)
            continue
        pad = PAD[u1[net]][0]
        wires.append((row_group(pad), u1[net], pad, p))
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
        if ref not in SB and ref not in NOT_ON_STRIP:
            errors.append('%s is not placed' % ref)
    for ref, p in SB.items():
        for pin, net in nets_of(ref).items():
            if pin not in p:
                errors.append('%s pin %s (%s) has no hole' % (ref, pin, net))
    items = []
    # bottom module row first, then up; in a row the ground chain, then left to right; SW3 last
    def step(w):
        if w['group'] == 'Port switch':
            return (99,)
        gnd = w['net'] == 'GND'
        return (int(w['group'].split()[2]), not gnd, 0 if gnd else w['ah'][0])
    pwires.sort(key=step)
    for w in pwires:
        w['id'] = 'p|%s|%s' % (w['a'], w['b']) if w['a'] != 'SW3' else 'p|%s|%s' % (w['ah'], w['bh'])
        items.append(w)
    items.append({'board': 'strip', 'group': 'Slot edge', 'id': 'e|fit', 'edge': 'fit'})
    items.append({'board': 'strip', 'group': 'Slot edge', 'id': 'e|edge', 'edge': 'edge'})
    for i, c in enumerate(sorted(cuts, key=lambda c: (c['y'], c['x']))):
        items.append({'board': 'strip', 'group': 'Cuts', 'id': 'c|%s|%s' % (c['x'], c['y']), 'cut': c})
    gorder = ['Data bus', 'Control', 'Interrupt, flag', 'Loader', 'X23', 'Ground', '+3.3 V', '+5 V']
    # links in groups, but never before one they lie over (l['after'], indices into links)
    key = {i: (gorder.index(GROUP_OF.get(l['net'], 'Ground')), l['net'], l['a']) for i, l in enumerate(links)}
    for i, l in enumerate(links):
        l['id'] = 'l|%s|%s|%s' % (l['net'], l['a'], l['b'])
    left, order = set(key), []
    while left:
        ready = [i for i in left if not set(links[i]['after']) & left] or list(left)   # a cycle: just go on
        i = min(ready, key=key.get)
        order.append(i)
        left.remove(i)
    for i in order:
        l = links[i]
        l.update({'board': 'strip', 'group': 'Links: ' + GROUP_OF.get(l['net'], 'Ground'),
                  'afterIds': [links[j]['id'] for j in l['after']]})
        items.append(l)
    # parts, low ones first
    rank = {'R': 0, 'D': 1, 'C': 2, 'J': 4, 'P': 4, 'U': 5}
    for ref in sorted(SB, key=lambda r: (rank[r[0]] + (2 if r.startswith('JP') else 0), r)):
        items.append({'board': 'strip', 'group': 'Parts', 'id': 'f|' + ref, 'ref': ref})
    for hname, rows in (('S', [h for h in HEAD if h[0][0] == 'S']), ('T', [h for h in HEAD if h[0][0] == 'T'])):
        items.append({'board': 'strip', 'group': 'Parts', 'id': 'f|' + hname, 'ref': hname,
                      'pins': [[h[0], list(h[1]), h[2]] for h in rows]})
    for pin, what in (('1', '+5V'), ('2', 'GND')):
        items.append({'board': 'strip', 'group': 'Power wires', 'id': 'w|PWR.' + pin, 'net': what,
                      'pwr': pin, 'bh': list(SB['PWR'][pin])})
    for p in P:
        s = next(h for h in HEAD if h[0] == p['to'])
        items.append({'board': 'both', 'group': 'Jumpers', 'id': 'j|%s|%s' % (p['name'], s[0]), 'net': p['net'],
                      'a': p['name'], 'b': s[0], 'ah': p['at'], 'bh': list(s[1])})
    parts = []
    for ref, p in SB.items():
        lab, nets = labels_of(ref), nets_of(ref)
        part = {'ref': ref, 'kind': KIND[ref[0]], 'title': title_of(ref), 'chip': CHIP.get(ref, ''),
                'pins': [{'n': n, 'at': list(xy), 'net': nets.get(n, ''), 'l': lab.get(n, n)} for n, xy in p.items()]}
        if ref.startswith('JP'):
            part['kind'] = 'jp'
        cells, fit = body(ref)
        part['fit'] = fit
        if ref in TIPS:
            part['tip'] = TIPS[ref]
        if ref in DECOUPLE:
            part['decouple'] = {'chip': DECOUPLE[ref][0], 'loop': LOOPS.get(ref)}
        if fit == 'standing':                     # the body goes over the end with the most room
            taken = set(pins) | {xy for r2 in SB for xy in body(r2)[0]}
            room = lambda h: sum((h[0] + dx, h[1] + dy) not in taken for dx in (-1, 0, 1) for dy in (-1, 0, 1))
            part['bodyAt'] = list(max(p.values(), key=room))
        if ref in CHIPS:
            part['orient'], part['rows'] = CHIPS[ref][3], CHIPS[ref][4]
        parts.append(part)
    stats = {'perf': len(pwires),
             'cuts': len(cuts), 'knife': sum(1 for c in cuts if c['gap']), 'links': len(links),
             'jumpers': len(P), 'linkmm': sum(l['mm'] for l in links)}
    core = [{'l': v, 'at': [c, r], 'inner': (c, r) in INNER} for r, row in enumerate(CORE)
            for c, v in enumerate(row) if v]
    sw3 = {'ref': 'SW3', 'kind': 'dip', 'chip': 'DIP switch', 'title': B.PARTS['SW3'][0],
           'pins': [{'n': n, 'at': list(xy), 'net': nets_of('SW3')[n], 'l': n} for n, xy in PERF_SW3.items()]}
    return {'items': items, 'parts': parts, 'segs': [s + [n] for s, n in zip(segs, seg_net)],
            'head': [{'name': n, 'at': list(xy), 'net': net} for n, xy, net in HEAD], 'P': P,
            'fingers': [{'x': x, 'pin': bp, 'sig': EVEN[bp], 'used': bp in ELF_NET} for x, bp in FINGERS.items()],
            'slot': [FINGER_ROW - SLOT_ROWS + 1, FINGER_ROW],
            'core': core, 'sw3': sw3, 'size': [SB_W, SB_H], 'missing': sorted(MISSING), 'stats': stats,
            'lanes': LANE, 'coreNames': G.CORE_NAMES,
            'checks': {'gnd': next(x for x, bp in FINGERS.items() if bp == 80) + 1,
                       'dma': next(x for x, bp in FINGERS.items() if bp == 12) + 1,
                       'endwise': next(x for x, bp in FINGERS.items() if bp == 8) + 1}}, errors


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
        print('ok   stage 2 build guide: perfboard %d wires, %d jumpers, stripboard %d cuts '
              '(%d with a knife), %d links (%.1f m)' % (st['perf'], st['jumpers'], st['cuts'],
                                                         st['knife'], st['links'], st['linkmm'] / 1000))
    sys.exit(1 if errors else 0)


if __name__ == '__main__':
    main()
