#!/usr/bin/env python3
"""Stage 2 stripboard test plan, chips out: bustest.html, a tick-off page.

Generated from busguide.py's layout (the same holes, cuts and links as
bus.html), so every check names real points on the board:

1. Look: cuts and solder bridges.
2. The power rails: no shorts, every socket's supply pins on their rail.
3. Every net in one piece: one point of each net against each of its others.
4. No shorts between neighbours: every pair of nets whose copper lies side by
   side (next strip, or across a cut), with the reading to expect. Without
   chips the only paths between nets are the resistors, so each reading is
   worked out from them (caps open, diodes flagged).
5. Resistors and diodes in place.
6. Voltages: 5 V into PWR on the bench, then in the Elf II.
7. The jumper settings, for these tests and for the first power-up with chips.

Run: python3 bringup/bustest.py [out.html]   (default bringup/bustest.html)
Exit 1 if a net can't be tested (no point to probe)."""
import collections, html, importlib.util, json, math, os, sys

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location('busguide', os.path.join(HERE, 'busguide.py'))
G = importlib.util.module_from_spec(spec)
spec.loader.exec_module(G)
B = G.B

OHMS = {**{'R%d' % i: 220 for i in range(11, 19)}, 'R19': 2200,
        **{'R%d' % i: 10e3 for i in range(20, 29)}, **{'R%d' % i: 100e3 for i in range(29, 33)}}
DIODES = {'D2': ('+5V_BUS', '+5V_MOD'), 'D3': ('X23_DRV', 'X23_D')}     # anode net, cathode net
RAILS = ('GND', '+5V_BUS', '+3V3')


def ordinal(n):
    return '%d%s' % (n, 'th' if 10 <= n % 100 <= 20 else {1: 'st', 2: 'nd', 3: 'rd'}.get(n % 10, 'th'))


def hole(xy):
    """Where to probe, copper side up with the fingers towards you: the
    strip as bus.html numbers it (from the left on the parts side, so from
    the right here), counted from the nearer edge, and the hole from the top."""
    x, y, w = xy[0] + 1, xy[1] + 1, G.SB_W
    edge = '%s from the right' % ordinal(x) if x <= (w + 1) // 2 else '%s from the left' % ordinal(w + 1 - x)
    return 'strip %d, hole %d: %s' % (x, y, edge)


def name(ref, pin, xy, net):
    """A point to put a probe on, as the builder sees it."""
    if ref == 'finger':
        return 'finger %s (strip %d, bottom edge)' % (pin, xy[0] + 1)
    if ref[0] in 'ST' and not pin:
        return 'header %s (%s)' % (ref, hole(xy))
    if ref == 'PWR':
        return 'PWR %s pin (%s)' % ('+5 V' if pin == '1' else 'GND', hole(xy))
    if ref[0] == 'U':
        return '%s pin %s (%s)' % (ref, pin, hole(xy))
    if ref[0] == 'D':
        return '%s %s (%s)' % (ref, 'anode' if pin == 'A' else 'cathode, banded end', hole(xy))
    if ref == 'C7':
        return 'C7 %s lead (%s)' % ('+' if pin == '1' else '−', hole(xy))
    if ref.startswith('JP') or ref == 'J5':
        return '%s pin %s (%s)' % (ref, pin, hole(xy))
    return '%s lead %s (%s)' % (ref, pin, hole(xy))


EASE = {'U': 0, 'S': 1, 'T': 1, 'J': 2, 'P': 2, 'f': 3, 'R': 4, 'C': 4, 'D': 4}


def net_label(net):
    if net.startswith('bus:'):
        return 'unused finger (Elf %s)' % net[4:]
    if net.startswith('nc:'):
        return '%s pin %s (not connected)' % tuple(net[3:].split('.'))
    return net


def fmt_ohms(r):
    if r is None or r > 5e6:
        return None
    for unit, div in (('MΩ', 1e6), ('kΩ', 1e3), ('Ω', 1)):
        if r >= div:
            v = r / div
            return '≈ %s %s' % (('%.0f' if v >= 9.95 else '%.1f') % v, unit)
    return '≈ 0 Ω'


def resistance(edges, a, b):
    """Resistance between nets a and b through the resistors only, or None."""
    adj = collections.defaultdict(list)
    for u, v, r in edges:
        adj[u].append(v); adj[v].append(u)
    comp, stack = {a}, [a]
    while stack:
        for v in adj[stack.pop()]:
            if v not in comp:
                comp.add(v); stack.append(v)
    if b not in comp:
        return None
    if a == b:
        return 0.0
    nodes = sorted(comp - {b})                    # b is the reference, 1 A into a
    idx = {n: i for i, n in enumerate(nodes)}
    n = len(nodes)
    M = [[0.0] * (n + 1) for _ in range(n)]
    for u, v, r in edges:
        if u not in comp:
            continue
        g = 1 / r
        for p, q in ((u, v), (v, u)):
            if p in idx:
                M[idx[p]][idx[p]] += g
                if q in idx:
                    M[idx[p]][idx[q]] -= g
    M[idx[a]][n] = 1.0
    for c in range(n):                            # Gauss-Jordan
        p = max(range(c, n), key=lambda r: abs(M[r][c]))
        M[c], M[p] = M[p], M[c]
        for r in range(n):
            if r != c and M[r][c]:
                f = M[r][c] / M[c][c]
                for k in range(c, n + 1):
                    M[r][k] -= f * M[c][k]
    return M[idx[a]][n] / M[idx[a]][idx[a]]


def plan():
    pins, cuts, segs, seg_net, links, errors = G.stripboard()
    points = collections.defaultdict(list)       # net -> [(ease, label, xy)]
    for xy, (ref, pin, net) in pins.items():
        points[net].append((EASE[ref[0]], name(ref, pin, xy, net), xy, ref))
    for net in points:
        points[net].sort(key=lambda p: (p[0], p[2][1], p[2][0]))
    edges = [(B.PARTS[r][1][0][2], B.PARTS[r][1][1][2], OHMS[r]) for r in OHMS]
    dnets = {n for pair in DIODES.values() for n in pair}

    def expect(a, b):
        if {a, b} in ({'+5V_BUS', 'GND'}, {'+3V3', 'GND'}):
            return 'open: climbs to OL as the capacitors charge'
        via = [d for d, (an, ca) in DIODES.items() if {an, ca} == {a, b}]
        if via:
            return 'open one way; diode test: about %s V with red on the anode' % ('0.2' if via[0] == 'D2' else '0.6')
        r = resistance(edges, a, b)
        txt = fmt_ohms(r)
        if txt is None:
            # a path only through a diode (its other side on resistors) can read high, not OL
            rd = resistance(edges + [(an, ca, 1.0) for an, ca in DIODES.values()], a, b)
            return 'open (OL)' + (', or high through a diode' if fmt_ohms(rd) else '')
        return txt

    def explain(a, b):
        r = resistance(edges, a, b)
        if r is None or r > 5e6:
            return ''
        on = [ref for ref in OHMS if {B.PARTS[ref][1][0][2], B.PARTS[ref][1][1][2]} == {a, b}]
        return 'through ' + on[0] if on else 'two pull-downs in series through GND'

    sections = []

    # 1. Look
    sections.append(('look', 'Look first', 'Copper side up, under a bright light and a magnifier. bus.html\'s "Cuts only" and "Copper side" views show where every cut should be.', [
        ('look|cuts', 'Every cut: %d drilled (the copper gone right round the hole) and %d knife cuts (a clear gap across the track). No copper whisker bridging any of them.' % (
            sum(1 for c in cuts if not c['gap']), sum(1 for c in cuts if c['gap'])), ''),
        ('look|bridges', 'No solder between strips, along every row of socket and header pins especially. A thin blade or a fine brush run down each gap.', ''),
        ('look|flux', 'Flux cleaned off (alcohol and a brush): it can leak enough to spoil the 100 kΩ readings below.', ''),
        ('look|corners', 'Strips 1–2 and 40–41: not bridged at the top corners.', ''),
        ('look|fingers', 'The fingers: clean, untinned, each unused one cut at hole row 31 (between the strip and its finger).', ''),
    ]))

    # 2. Power rails
    rows = []
    gnd_ref = 'PWR GND pin (%s)' % hole(G.SB['PWR']['2'])
    v5_ref = 'PWR +5 V pin (%s)' % hole(G.SB['PWR']['1'])
    rows.append(('rail|5-g', '%s to %s' % (v5_ref, gnd_ref), 'no short: starts low and climbs to open as C7 (10 µF) charges. Swap the leads and it climbs again.'))
    rows.append(('rail|3-g', 'header T4 (+3V3, %s) to %s' % (hole(G.HEAD[-1][1]), gnd_ref), 'no short: climbs to open (C1–C3 charging)'))
    rows.append(('rail|3-5', 'header T4 (+3V3) to %s' % v5_ref, 'open'))
    rows.append(('rail|m-g', 'header S10 (+5V_MOD, %s) to %s' % (hole(next(h[1] for h in G.HEAD if h[0] == 'S10')), gnd_ref), 'open'))
    for ref, vp, gp in (('U2', '20', '10'), ('U3', '20', '10'), ('U4', '20', '10'), ('U5', '14', '7'), ('U6', '14', '7')):
        vnet = B.PARTS[ref][1]
        vn = next(n for p, _, n in vnet if p == vp)
        rows.append(('rail|%s' % ref, '%s pin %s (VCC) to %s; pin %s (GND) to %s' % (
            ref, vp, 'header T4' if vn == '+3V3' else v5_ref, gp, gnd_ref),
            'both beep (%s)' % ('3.3 V chip' if vn == '+3V3' else '5 V chip')))
    rows.append(('rail|ties', 'Pins tied to a rail: U2 and U3 pins 1 and 19 to GND; U4 pin 1 and U3 pin 11 to +5 V; U6 pins 9, 10, 11 to GND', 'all beep'))
    rows.append(('rail|fgnd', 'finger 80 (strip %d, GND) to %s' % (next(x for x, bp in G.FINGERS.items() if bp == 80) + 1, gnd_ref), 'beeps'))
    rows.append(('rail|5v-st', 'PWR +5 V pin against every S and T header pin in turn (they go to the module\'s GPIO)',
                 'none beeps; only S10 (+5V_MOD) reads a diode on diode test (about 0.2 V, red on +5 V). 0 V there: D2 is bridged.'))
    sections.append(('rail', 'Power rails', 'Meter on continuity (beep) unless it says otherwise. Chips out, no jumper wires, every jumper shunt (JP1–JP9) off, the board out of the slot. Pass this before anything else.', rows))

    # 3. Every net in one piece
    rows = []
    for net in sorted(points, key=lambda n: (n not in RAILS, n)):
        if net.startswith(('nc:', 'bus:')):
            continue
        pts = points[net]
        if len(pts) < 2:
            errors.append('net %s has one point' % net)
            continue
        fingers = [p for p in pts if p[3] == 'finger']
        ref = fingers[0] if fingers else pts[0]
        others = [p[1] for p in pts if p is not ref]
        rows.append(('net|' + net, '<b>%s</b>: from %s to %s' % (html.escape(net), html.escape(ref[1]), ', '.join(map(html.escape, others))),
                     'every one beeps'))
    sections.append(('net', 'Every net in one piece', 'One probe on the first point, the other on each of the rest in turn. A socket pin is probed inside its socket (a needle or a cut-off resistor lead in the contact if your probe is too thick): that checks the socket\'s joint too.', rows, True))

    # 4. Neighbours
    seen, rows = {}, []
    for i, (x, a, b) in enumerate(segs):
        for j, (x2, a2, b2) in enumerate(segs):
            if j <= i:
                continue
            n1, n2 = seg_net[i], seg_net[j]
            if not n1 or not n2 or n1 == n2:
                continue
            side = abs(x - x2) == 1 and min(b, b2) >= max(a, a2)
            cut = x == x2 and (0 < a2 - b <= 2 or 0 < a - b2 <= 2)
            if not (side or cut):
                continue
            key = tuple(sorted((n1, n2)))
            where = (min(x, x2), max(a, a2))
            if key in seen:
                continue
            seen[key] = where
            pa = min(points[n1], key=lambda p: (min(math.dist(p[2], q[2]) for q in points[n2]), p[0]))
            pb = min(points[n2], key=lambda q: (math.dist(pa[2], q[2]), q[0]))
            what = expect(n1, n2)
            why = explain(n1, n2)
            rows.append((where, ('pair|%s|%s' % key, '%s – %s: %s and %s' % (
                html.escape(net_label(n1)), html.escape(net_label(n2)), html.escape(pa[1]), html.escape(pb[1])),
                what + ('' if not why or what.startswith('open') else ' (%s)' % why))))
    rows = [r for _, r in sorted(rows, key=lambda r: (r[0][0], r[0][1]))]
    sections.append(('pair', 'No shorts between neighbours', 'Every pair of nets whose copper runs side by side (the next strip along, or the other side of a cut), left to right across the board. Meter on resistance: "open" is OL (or many MΩ); a reading in ohms is the resistors, as given. A beep where it says open is a bridge or a missed cut: look between those two strips near the points named.', rows, True))

    # 5. Resistors and diodes
    rows = []
    for ref in sorted(OHMS, key=lambda r: int(r[1:])):
        (p1, _, n1), (p2, _, n2) = B.PARTS[ref][1][:2]
        r = resistance(edges, n1, n2)
        rows.append(('res|' + ref, '%s (%s): %s to %s' % (ref, B.PARTS[ref][0].split(':')[0], html.escape(name(ref, '1', G.SB[ref]['1'], n1)), html.escape(name(ref, '2', G.SB[ref]['2'], n2))),
                     fmt_ohms(r) + ('' if abs(r - OHMS[ref]) < 1 else ' (its own value with the others in parallel)')))
    for d, (an, ca) in DIODES.items():
        rows.append(('dio|' + d, '%s on diode test: red on the anode (%s), black on the cathode (%s); then reversed' % (
            d, hole(G.SB[d]['A']), hole(G.SB[d]['K'])), 'about %s V one way, OL the other' % ('0.2' if d == 'D2' else '0.6')))
    sections.append(('res', 'Resistors and diodes', 'Right value in the right place: a 10 kΩ where a 100 kΩ should be reads 10 times low. Readings within 5 % are fine.', rows))

    # 6. Voltages
    J = lambda ref, pin: hole(G.SB[ref][pin])
    rows = [
        ('v5|feed', 'Board out of the slot. 5 V into PWR: +5 V on %s, ground on %s. A bench supply limited to 100 mA, or a USB breakout\'s 5 V and GND.' % (J('PWR', '1'), J('PWR', '2')),
         'with chips out it draws nothing once C7 has charged'),
        ('v5|5v', 'Black on PWR GND. U4 pins 20 and 1, U6 pin 14, U3 pin 11', '5 V'),
        ('v5|pu', 'U4 pin 19 and U5 pin 2 (OE5_N, through R19); JP3 pin 1 (PU_INT, R20); JP4 pin 1 (PU_FLAG, R21)', '5 V (no load on them yet)'),
        ('v5|mod', 'Header S10 (+5V_MOD, through D2)', 'a little under 5 V'),
        ('v5|33', 'Header T4 (+3V3); U2 and U3 pin 20; U5 pin 14', '0 V: nothing of the 5 V reaches the 3.3 V side'),
        ('v5|st', 'Every S and T header pin but S10, and every finger', '0 V'),
        ('v3|feed', 'Optional, if you have a 3.3 V supply (or two AA cells, about 3 V): 5 V off, 3.3 V on header T4, ground on PWR GND', ''),
        ('v3|33', 'U2 and U3 pin 20, U5 pin 14', '3.3 V'),
        ('v3|clr', 'U3 pin 13 and JP5 pin 2 (CLEAR_IN, through R22)', '3.3 V'),
        ('v3|5v', 'PWR +5 V pin, U4 pin 20', '0 V: the 3.3 V doesn\'t leak back'),
    ]
    sections.append(('v5', 'Voltages on the bench', 'Meter on DC volts. Chips out, shunts off.', rows))
    rows = [
        ('elf|prep', 'Elf II off. Its CDP1861 out (it must come out anyway: it answers the card\'s port 3 and drives /EF1). Main-board J4 on N2; J+8V and J−8V open.', ''),
        ('elf|jp', 'Shunts for this test: JP1, JP2, JP7, JP8 on; JP3, JP4, JP5, JP6, JP9 off (the table below)', ''),
        ('elf|wires', 'Find the 5 V and ground pins of Slot 5\'s header before wiring them. Slot 5\'s right-hand row is the even pins: its top pin is pin 2 (silkscreen \u201c&gt; +5V\u201d), and the pin after EF4 near its bottom is pin 80 (\u201c&gt;GND\u201d). Elf off: pin 80 to a known ground beeps (the 7805 regulator\'s metal tab, if yours is a TO-220 7805: its tab is ground). Elf on, meter on DC volts: black on pin 80, red on pin 2. Then Elf off. Make the two power wires red (+5 V, pin 2) and black (GND, pin 80), so they can\'t be swapped.', 'beeps; then 4.9–5.1 V. About 8 V means a +8V pin: wrong pin. Minus anything: probes or pins swapped. Don\'t wire anything until it reads 5 V'),
        ('elf|in', 'Elf off. Card into Slot 1 or 2, copper toward the even contacts (the right-hand row, as Slot 5\'s labels show: the way bus.html\'s first checks proved). Red wire from PWR +5 V to Slot 5 pin 2, black wire from PWR GND to Slot 5 pin 80.', ''),
        ('elf|short', 'Still off: Slot 5 pin 2 to pin 80 on resistance', 'climbs to OL as before. A low reading: card out, back to the neighbour checks'),
        ('elf|on', 'Elf on, a finger on the card\'s C7 and D2 for the first seconds', 'it starts as it does without the card; nothing warms. If it doesn\'t start or anything warms: off at once'),
        ('elf|5v', 'Black on PWR GND. PWR +5 V pin, U4 pin 20, U6 pin 14', '5 V (the Elf\'s rail)'),
        ('elf|st', 'Header T4 (+3V3) and every S and T pin but S10', 'about 0 V'),
        ('elf|pullup', 'The Elf\'s pull-ups through the fingers and shunts: JP1 pin 2 and U5 pin 4 (/INT); JP2 pin 2 and U5 pin 6 (/EF2, /FLAG); JP7 pin 2 and U5 pin 8 (/EF3); JP8 pin 2 and U5 pin 10 (/EF1); JP9 pin 2 (/DMA_IN)', '5 V each'),
        ('elf|clear', 'JP5 pin 1 (/CLEAR, slot pin 14, RUN): the Elf running, then held in reset', '5 V, then 0 V. (JP5 stays off here: with it on and no module, RUN would charge the 3.3 V rail to 5 V through R22.)'),
        ('elf|n', 'U3 pins 18, 17, 16 (N0, N1, N2), U6 pins 1, 3, 4', '0 V'),
        ('elf|q', 'U3 pin 12 (Q). Then key in 7B 00 at address 0 (SEQ, IDL) and run it', '0 V, then 5 V with the Elf\'s Q LED lit; reset: 0 V'),
        ('elf|prog', 'The Elf works normally with the card in: key in and run 90 B1 F8 0F A1 E1 6C 64 21 30 06 at address 0 (switches to the display, INP 4 / OUT 4)', 'the display follows the switches'),
        ('elf|off', 'Elf off, then the card out. Never plug or unplug it with the Elf on.', ''),
    ]
    sections.append(('elf', 'Voltages in the Elf II', 'Chips still out, module not connected. This proves the fingers meet the slot and the Elf\'s signals reach the sockets.', rows))

    rows = [
        ('chip|fw', 'Module: the interim breakout\'s wires off pads 4, 5, 6, 11; cosmac_vdp.uf2 flashed (not cosmac_vdp_txb.uf2, which would hold /EF3 and /EF1 low)', ''),
        ('chip|d1', 'D1 fitted on the perfboard (USB 5 V to the module only: the Elf\'s 5 V can\'t reach the USB port)', ''),
        ('chip|wires', 'Header P and the jumper wires fitted (bus.html, Jumpers). Then, chips still out and everything off: every S and T pin to its P pin', 'each beeps'),
        ('chip|vcc', 'bus.html\'s last "Before power" check: module on USB, Elf on, chips out: at each socket VCC to GND', '5 V at U4 and U6, 3.3 V at U2, U3, U5'),
        ('chip|in', 'Everything off. Chips in, pin 1 as bus.html rings it: U2–U5 notch to the right, U6 to the left; U5\'s adapter the way its step shows. Each chip\'s legs all in their contacts.', ''),
        ('chip|steps', 'BUSCARD.md\'s bring-up steps, in order: stage 1 from USB alone (the power-on screen), then the Elf on with INP answers off (console d: the firmware starts with them on), the switches-to-display program unchanged, then the loader, the bus monitor, and only then INP answers on (d)', ''),
    ]
    sections.append(('chip', 'Then: the chips', 'After the perfboard is joined to it. The points that protect the boards and the Elf; BUSCARD.md has the full steps.', rows))

    # 7. Jumpers
    jp = []
    setting = {'JP1': ('on', 'on', '/INT to the bus'), 'JP2': ('on', 'on', '/FLAG to /EF2'),
               'JP3': ('off', 'off', '/INT pull-up: the Elf II has its own (22 kΩ)'),
               'JP4': ('off', 'off', '/FLAG pull-up: the Elf II has its own'),
               'JP5': ('off', 'on', 'card resets with the host (RUN). Your choice later: off keeps the picture through a host reset'),
               'JP6': ('off', 'off', 'drives X23: only for ports 6/7, with J4 on X23 and no other card driving it'),
               'JP7': ('on', 'on', 'loader clock on /EF3'), 'JP8': ('on', 'on', 'loader data on /EF1'),
               'JP9': ('off', 'off', '/DMA_IN: off until DMA loading is tried')}
    for ref in sorted(setting, key=lambda r: int(r[2:])):
        a, b = G.SB[ref]['1'], G.SB[ref]['2']
        t, c, why = setting[ref]
        jp.append((ref, '%s and %s' % (hole(a), hole(b)), t, c, why))
    return sections, jp, errors


STOP = {'rail': 'Stop here if any of these fails: a short on a rail, or +5 V reaching an S or T pin.',
        'pair': 'Every beep where it says open is a bridge or a missed cut: fix it before any power.',
        'v5': 'Only on to the Elf when these all read right.',
        'elf': 'Only on to the chips when the Elf ran normally with the card in.'}

CSS = """
:root[data-theme=light]{color-scheme:light}:root[data-theme=dark]{color-scheme:dark}
:root{color-scheme:light dark;--bg:light-dark(#fff,#0c1411);--ink:light-dark(#14201a,#e6eee9);--mute:light-dark(#5b6b62,#9db0a5);--rule:light-dark(#dde5e0,#24342c);--pcb:light-dark(#1d5a3c,#163f2b);--pcbink:#f1f7f3;--soft:light-dark(#f2f6f3,#14201a);--done:light-dark(#1d5a3c,#4fc184)}
*{box-sizing:border-box}
body{margin:0;background:var(--bg);color:var(--ink);font:16px/1.5 Barlow,system-ui,sans-serif}
h1,h2{font-family:"Barlow Condensed",Barlow,sans-serif;letter-spacing:-.01em}
.band{padding:clamp(20px,3vw,40px) max(4vw,16px)}
.top{background:var(--pcb);color:var(--pcbink)}
.in{max-width:1100px;margin:auto}
h1{font-size:clamp(32px,4.6vw,48px);line-height:1.05;margin:0 0 8px}
.top p{margin:0 0 6px;max-width:72ch;opacity:.92}
.top a{color:inherit}
.prog{font:700 28px "Barlow Condensed",sans-serif;margin-top:10px}
h2{font-size:30px;margin:34px 0 4px;display:flex;justify-content:space-between;align-items:baseline;gap:10px}
h2 small{font:500 15px Barlow,sans-serif;color:var(--mute)}
.lead{color:var(--mute);margin:0 0 10px;max-width:80ch}
table{border-collapse:collapse;width:100%}
td,th{border-top:1px solid var(--rule);padding:7px 8px;vertical-align:top;text-align:left}
th{font-size:14px;color:var(--mute);font-weight:600}
td.c{width:40px}
td.c input{width:22px;height:22px;accent-color:var(--done);cursor:pointer;margin:0}
td.e{width:34%;color:var(--mute)}
tr.done td:not(.c){opacity:.5}
tr.done td.w{text-decoration:line-through}
button{font:600 15px Barlow,sans-serif;min-height:40px;padding:0 14px;border-radius:9px;border:1px solid var(--rule);background:var(--bg);color:var(--ink);cursor:pointer}
.rules{background:var(--soft);border-radius:14px;padding:14px 20px;margin:8px 0 0}
.rules li{margin:4px 0}
.nav{display:flex;flex-wrap:wrap;gap:6px 16px;margin:14px 0 0;font-weight:600}
.nav a{color:inherit}
.stop{border-left:4px solid #c8401c;padding:6px 12px;margin:10px 0 0;font-weight:600}
html{scroll-padding-top:16px}
.jp td:nth-child(3),.jp td:nth-child(4){font-weight:600;white-space:nowrap}
@media print{.top{background:none;color:#000}button{display:none}td.c input{accent-color:#000}}
"""

JS = """
const KEY='cosmac-vdp-bustest';let t={};try{t=JSON.parse(localStorage.getItem(KEY)||'{}')||{}}catch(e){}
const boxes=[...document.querySelectorAll('input[data-id]')];
function show(){let n=0;for(const b of boxes){b.checked=!!t[b.dataset.id];b.closest('tr').classList.toggle('done',b.checked);n+=b.checked}
document.getElementById('n').textContent=n;document.getElementById('tot').textContent=boxes.length;
for(const s of document.querySelectorAll('section[data-s]')){const bs=[...s.querySelectorAll('input[data-id]')];s.querySelector('h2 small').textContent=bs.filter(b=>b.checked).length+' / '+bs.length}}
for(const b of boxes)b.addEventListener('change',()=>{if(b.checked)t[b.dataset.id]=1;else delete t[b.dataset.id];try{localStorage.setItem(KEY,JSON.stringify(t))}catch(e){}show()});
const cf=document.getElementById('confirm');document.getElementById('clear').addEventListener('click',()=>cf.hidden=false);
document.getElementById('no').addEventListener('click',()=>cf.hidden=true);
document.getElementById('yes').addEventListener('click',()=>{t={};try{localStorage.removeItem(KEY)}catch(e){}cf.hidden=true;show()});
show();
"""


def render(sections, jp):
    out = ['<!DOCTYPE html>\n<html lang="en">\n<head>\n<meta charset="utf-8">\n'
           '<meta name="viewport" content="width=device-width, initial-scale=1">\n'
           '<title>VDP stage 2: testing the stripboard, chips out</title>\n'
           '<meta name="claude:search" content="A tick-off test plan for a hand-built stripboard bus card before its chips go in: visual checks, power-rail shorts, continuity of every net, shorts between neighbouring strips with expected resistances, bench and in-system voltage checks, and jumper settings. Checklist tables with tick boxes saved in the browser, a green circuit-board header band.">\n'
           '<link rel="preconnect" href="https://fonts.googleapis.com">\n'
           '<link href="https://fonts.googleapis.com/css2?family=Barlow+Condensed:wght@600;700&family=Barlow:wght@400;500;600&display=swap" rel="stylesheet">\n'
           '<style>' + CSS + '</style>\n</head>\n<body>\n<header class="band top"><div class="in">\n'
           '<a href="https://jhitesma.github.io/cosmac-vdp/" style="font-size:14px;opacity:.75;text-decoration:none">&larr; COSMAC VDP: project home and other guides</a>\n'
           '<h1>Testing the stripboard, chips out</h1>\n'
           '<p>Everything that can be checked before the chips go in and before the perfboard is joined to it: the copper with a meter, then the voltages on the bench and in the Elf II. '
           'Points are named as in <a href="https://jhitesma.github.io/cosmac-vdp/bringup/bus.html">bus.html</a> and placed for probing on the copper side: hold the board copper side up, fingers towards you. '
           'Strips keep bus.html\'s numbers (counted from the left on the parts side, so from the right on the copper), '
           'each also counted from the nearer edge; holes count from the top, the end away from the fingers. '
           'Any hole on the same piece of strip will do; bus.html\'s "Pick net" lights up a net to find it.</p>\n'
           '<p>Work down the page in order. Each stage must pass before the next: the meter checks before any power, the bench before the Elf, the Elf before the chips.</p>\n'
           '<div class="prog"><span id="n">0</span> / <span id="tot">0</span> checks done</div>\n'
           '<div class="nav">' + ''.join('<a href="#%s" style="color:inherit">%s</a>' % (s[0], s[1]) for s in sections) + '<a href="#jumpers" style="color:inherit">Jumper shunts</a></div>\n'
           '</div></header>\n<main class="band"><div class="in">\n'
           '<div class="rules"><b>Rules that protect the boards and the Elf</b><ul>'
           '<li>Any check that fails: stop, find it, fix it, and repeat that stage from its top.</li>'
           '<li>No power until the rails and the S/T header sweep pass. The S and T pins go to the module\'s GPIO, which 5 V destroys.</li>'
           '<li>First power from a current-limited bench supply (100 mA), not the Elf.</li>'
           '<li>The Elf off whenever the card or a wire goes in or comes out.</li>'
           '<li>Chips out for everything on this page; the perfboard not connected.</li>'
           '<li>Power off at once if anything warms, smells, or the Elf behaves differently.</li></ul></div>\n']
    for sec in sections:
        sid, title, lead, rows = sec[:4]
        out.append('<section data-s="%s" id="%s"><h2>%s <small></small></h2>\n<p class="lead">%s</p>\n<table>\n' % (sid, sid, title, lead))
        out.append('<tr><th></th><th>Check</th><th>Expect</th></tr>\n')
        for rid, what, exp in rows:
            out.append('<tr><td class="c"><input type="checkbox" data-id="%s" aria-label="done"></td><td class="w">%s</td><td class="e">%s</td></tr>\n'
                       % (html.escape(rid), what, html.escape(exp)))
        out.append('</table>\n')
        if sid in STOP:
            out.append('<p class="stop">%s</p>\n' % STOP[sid])
        out.append('</section>\n')
    out.append('<section id="jumpers"><h2>Jumper shunts <small></small></h2>\n<p class="lead">Every shunt off for the meter checks above. '
               '"Elf test" is the in-slot voltage test; "first power-up" is for when the chips go in, with the card on ports 2 and 3: '
               'SW3 on the perfboard set to 2 (switch 2 closed, 1 and 3 open), main-board J4 on N2, the Elf\'s 1861 out. '
               'For ports 6 and 7 later: SW3 to 6, J4 to X23, JP6 on (BUSCARD.md).</p>\n'
               '<table class="jp">\n<tr><th>Jumper</th><th>Holes</th><th>Elf test</th><th>First power-up</th><th>What it does</th></tr>\n')
    for ref, holes, t, c, why in jp:
        out.append('<tr><td><b>%s</b></td><td>%s</td><td>%s</td><td>%s</td><td>%s</td></tr>\n' % (ref, holes, t, c, html.escape(why)))
    out.append('</table></section>\n')
    out.append('<p><button id="clear">Clear all ticks</button> <span id="confirm" hidden>Clear every tick? <button id="yes">Clear</button> <button id="no">Keep</button></span></p>\n</div></main>\n'
               '<footer class="band" style="padding-top:0;color:var(--mute);font-size:15px"><div class="in">Generated from the bus card netlist and the stripboard layout by '
               '<a href="https://github.com/jhitesma/cosmac-vdp/blob/main/bringup/bustest.py"><code>bringup/bustest.py</code></a>. Ticks are kept in this browser.</div></footer>\n'
               '<script>' + JS + '</script>\n</body>\n</html>\n')
    return ''.join(out)


def main():
    sections, jp, errors = plan()
    for e in errors:
        print('FAIL', e)
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, 'bustest.html')
    with open(out, 'w', encoding='utf-8', newline='\n') as f:
        f.write(render(sections, jp))
    n = {s[0]: len(s[3]) for s in sections}
    if not errors:
        print('ok   stripboard test plan: %d nets, %d neighbour pairs, %d checks in all'
              % (n['net'], n['pair'], sum(n.values())))
    sys.exit(1 if errors else 0)


if __name__ == '__main__':
    main()
