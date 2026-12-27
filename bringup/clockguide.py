#!/usr/bin/env python3
"""The Q-13 clock wiring guide: the card's GPIO 0 clock (firmware/src/hostclk.c)
through U6's spare 74HC27 gate to the AVI ELF II's CLOCK, with A16 pulled.
A sibling of bus.html: the stripboard is drawn from busguide.py's layout, so
the holes named here are the ones the stage 2 build used.

U6 is a triple 3-input NOR. Gate 3 (pins 9, 10, 11 in, 8 out) is spare, its
inputs on ground links. With 3B and 3C left on ground, 3Y = NOT 3A: lifting
the one link to 3A (pin 9) and feeding GPIO 0 there makes the gate a 5 V
inverting clock driver. Inverting doesn't matter for a clock.

Run: python3 bringup/clockguide.py [out.html]   (default bringup/clock.html)
Exit status 1 if the layout is not as this guide expects."""
import html, importlib.util, json, os, sys

HERE = os.path.dirname(os.path.abspath(__file__))


def load(name):
    spec = importlib.util.spec_from_file_location(name, os.path.join(HERE, name + '.py'))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


BG = load('busguide')
pins, cuts, segs, seg_net, links, errors = BG.stripboard()
U6 = BG.SB['U6']
A3, Y3, B3, C3 = (tuple(U6[p]) for p in ('9', '8', '10', '11'))
# The new wires go on the copper side, at the hole just below each pin: it is under U6's
# socket, so nothing on the parts side uses it, and the row above (where the 3A link ends) has
# the N2 and N2_N links lying over it.
HA = (A3[0], A3[1] + 1)
HY = (Y3[0], Y3[1] + 1)
seg_of = lambda xy: next(((sg, n) for sg, n in zip(segs, seg_net) if sg[0] == xy[0] and sg[1] <= xy[1] <= sg[2]), (None, None))
LINK = next(l for l in links if l['net'] == 'GND' and any(seg_of(tuple(e))[0] == seg_of(A3)[0] for e in (l['a'], l['b'])))
covered = {xy for ref in BG.SB for xy in BG.body(ref)[0]}

# what the guide relies on: a layout change should fail here, not on the bench
checks = [
    (pins[A3][2] == 'GND' and pins[Y3][2].startswith('nc:'), 'U6.9 is on GND and U6.8 is open'),
    (pins.get(B3, ('', '', ''))[2] == 'GND' and pins.get(C3, ('', '', ''))[2] == 'GND', 'U6.10 and U6.11 on GND'),
    (sum(1 for l in links if any(seg_of(tuple(e))[0] == seg_of(A3)[0] for e in (l['a'], l['b']))) == 1, 'one link only reaches 3A\'s strip'),
    (HA not in pins and HY not in pins, 'the two new holes are empty'),
    (HA in covered and HY in covered, 'the two new holes are under U6\'s socket'),
    (seg_of(HA)[0] == seg_of(A3)[0] and seg_of(HY)[0] == seg_of(Y3)[0], 'each new hole is on its pin\'s piece of strip'),
    (not any(p for xy, p in pins.items() if seg_of(xy)[0] == seg_of(Y3)[0] and xy != Y3), '3Y\'s strip has nothing else on it'),
]
fails = [m for ok, m in checks if not ok] + errors

sh = lambda xy: 'strip %d, hole %d' % (xy[0] + 1, xy[1] + 1)
CORE = BG.G.CORE
GPIO0 = next((c, r) for r, row in enumerate(CORE) for c, v in enumerate(row) if v == '0')

# ------------------------------------------------------------------ drawings
U = 26          # px per hole


def strip_svg(x0, y0, x1, y1, step, copper=False):
    """The stripboard, holes x0..x1 / y0..y1, from the parts side or (mirrored) the copper side.
    step: which change to show."""
    X = (lambda x: (x1 - x + 1.6) * U) if copper else (lambda x: (x - x0 + 1.6) * U)
    Y = lambda y: (y - y0 + 1.4) * U
    w, h = X(x1 + 1), Y(y1 + 1) + (U if step in ('tails', 'wires') else 0)
    w = max(w, X(x0 - 1)) if copper else w
    s = ['<svg viewBox="0 0 %d %d" role="img" aria-label="Stripboard around U6, %s side, strips %d to %d and holes %d to %d">'
         % (w, h, 'copper' if copper else 'parts', x0 + 1, x1 + 1, y0 + 1, y1 + 1)]
    s.append('<rect width="100%%" height="100%%" fill="var(--soft)"/><rect x="%d" y="%d" width="%d" height="%d" rx="6" fill="var(--board)"/>'
             % (X(x0 - .6), Y(y0 - .6), X(x1 + .6) - X(x0 - .6), Y(y1 + .6) - Y(y0 - .6)))
    for x in range(x0, x1 + 1):
        s.append('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" fill="var(--cu)" opacity="%s"/>'
                 % (X(x - .4) if not copper else X(x + .4), Y(y0 - .5), .8 * U, Y(y1 + .5) - Y(y0 - .5), '.95' if copper else '.3'))
        s.append('<text x="%.1f" y="%.1f" class="ax">%d</text>' % (X(x), Y(y0 - 1), x + 1))
    for y in range(y0, y1 + 1):
        s.append('<text x="%.1f" y="%.1f" class="ax">%d</text>' % (X((x1 + 1.1) if copper else (x0 - 1.1)), Y(y + .15), y + 1))
    for x in range(x0, x1 + 1):
        for y in range(y0, y1 + 1):
            s.append('<circle cx="%.1f" cy="%.1f" r="3.4" fill="var(--soft)"/>' % (X(x), Y(y)))
    for k in cuts:
        if x0 <= k['x'] <= x1 and y0 <= k['y'] <= y1:
            cx, cy = X(k['x']), Y(k['y'])
            s.append('<g stroke="var(--cut)" stroke-width="2.4" opacity=".55"><line x1="%.1f" y1="%.1f" x2="%.1f" y2="%.1f"/><line x1="%.1f" y1="%.1f" x2="%.1f" y2="%.1f"/></g>'
                     % (cx - 7, cy - 7, cx + 7, cy + 7, cx + 7, cy - 7, cx - 7, cy + 7))
    for l in ([] if copper else links):
        pts = [p for p in l['route']]
        if not any(x0 - 2 <= p[0] <= x1 + 2 and y0 - 2 <= p[1] <= y1 + 2 for p in pts):
            continue
        d = ' '.join('%.1f,%.1f' % (X(p[0]), Y(p[1])) for p in pts)
        if l is LINK:
            continue
        s.append('<polyline points="%s" fill="none" stroke="var(--g)" stroke-width="3.5" stroke-linecap="round" opacity=".55"/>' % d)
    # parts in the window
    for ref, p in BG.SB.items():
        xs = [xy[0] for xy in p.values()]
        ys = [xy[1] for xy in p.values()]
        if max(xs) < x0 or min(xs) > x1 or max(ys) < y0 or min(ys) > y1:
            continue
        if copper:
            if ref == 'U6':
                lo, hi = sorted((X(min(xs) - .45), X(max(xs) + .45)))
                s.append('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="4" fill="none" stroke="var(--ink)" stroke-width="1.5" stroke-dasharray="5 4" opacity=".6"/>'
                         % (lo, Y(min(ys) + .45) - .45 * U, hi - lo, Y(max(ys) - .45) - Y(min(ys) + .45) + .9 * U))
                s.append('<text x="%.1f" y="%.1f" class="pl">U6 socket on the other side</text>' % ((lo + hi) / 2, Y(max(ys) + 1.1)))
        elif ref in BG.CHIPS:
            s.append('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="4" fill="#26292d" opacity=".9"/>'
                     % (X(min(xs) - .45), Y(min(ys) + .45), X(max(xs) + .45) - X(min(xs) - .45), Y(max(ys) - .45) - Y(min(ys) + .45)))
            s.append('<circle cx="%.1f" cy="%.1f" r="6" fill="var(--board)"/>' % (X(min(xs) - .45), Y((min(ys) + max(ys)) / 2)))
            s.append('<text x="%.1f" y="%.1f" class="chip">%s 74HC27</text>' % (X((min(xs) + max(xs)) / 2), Y((min(ys) + max(ys)) / 2 + .2), ref))
        elif True:
            s.append('<line x1="%.1f" y1="%.1f" x2="%.1f" y2="%.1f" stroke="var(--part)" stroke-width="5" stroke-linecap="round" opacity=".55"/>'
                     % (X(xs[0]), Y(ys[0]), X(xs[-1]), Y(ys[-1])))
            s.append('<text x="%.1f" y="%.1f" class="pl">%s</text>' % (X((xs[0] + xs[-1]) / 2), Y((ys[0] + ys[-1]) / 2 - .35), ref))
        for xy in p.values():
            if x0 <= xy[0] <= x1 and y0 <= xy[1] <= y1:
                s.append('<circle cx="%.1f" cy="%.1f" r="5" fill="#d9b979" stroke="#6b5a32" stroke-width="1"/>' % (X(xy[0]), Y(xy[1])))
    # U6 pin labels for gate 3
    for pin, xy, lab in (('8', Y3, '8 3Y'), ('9', A3, '9 3A'), ('10', B3, '10'), ('11', C3, '11')):
        if copper:
            s.append('<text x="%.1f" y="%.1f" class="pn" style="fill:var(--ink)">%s</text>' % (X(xy[0]), Y(xy[1] - .55), lab))
            continue
        s.append('<text x="%.1f" y="%.1f" class="pn">%s</text>' % (X(xy[0]), Y(xy[1] + .62), lab))
    # the change
    d = ' '.join('%.1f,%.1f' % (X(p[0]), Y(p[1])) for p in LINK['route'])
    if step == 'link':
        s.append('<polyline points="%s" fill="none" stroke="var(--ink)" stroke-width="8" stroke-linecap="round"/>' % d)
        s.append('<polyline points="%s" fill="none" stroke="var(--cut)" stroke-width="4.5" stroke-linecap="round" stroke-dasharray="9 6"/>' % d)
        for e in (LINK['a'], LINK['b']):
            s.append(ring(X(e[0]), Y(e[1]), 'var(--cut)'))
    if step in ('tails', 'wires'):
        for xy, col, lab, dx in ((HA, 'var(--in)', 'A: from GPIO 0', -1), (HY, 'var(--out)', 'Y: to CLOCK', 1)):
            ex, ey = X(xy[0]) + 3.4 * U * dx * (-1 if copper else 1), Y(xy[1] + 4.2)
            s.append('<path d="M%.1f %.1f C %.1f %.1f, %.1f %.1f, %.1f %.1f" fill="none" stroke="var(--ink)" stroke-width="8" stroke-linecap="round"/>'
                     % (X(xy[0]), Y(xy[1]), X(xy[0]), Y(xy[1] + 2), ex, ey - U, ex, ey))
            s.append('<path d="M%.1f %.1f C %.1f %.1f, %.1f %.1f, %.1f %.1f" fill="none" stroke="%s" stroke-width="4.5" stroke-linecap="round"/>'
                     % (X(xy[0]), Y(xy[1]), X(xy[0]), Y(xy[1] + 2), ex, ey - U, ex, ey, col))
            s.append('<circle cx="%.1f" cy="%.1f" r="6" fill="#e6c25a" stroke="var(--ink)" stroke-width="2"/>' % (X(xy[0]), Y(xy[1])))
            s.append('<text x="%.1f" y="%.1f" class="wl" text-anchor="middle">%s</text>' % (ex, ey + 20, lab))
            if step == 'tails':
                s.append(ring(X(xy[0]), Y(xy[1]), col))
    s.append('</svg>')
    return ''.join(s)


def ring(cx, cy, col):
    return ('<circle cx="%.1f" cy="%.1f" r="13" fill="none" stroke="var(--ink)" stroke-width="6"/>'
            '<circle cx="%.1f" cy="%.1f" r="13" fill="none" stroke="%s" stroke-width="3"/>' % (cx, cy, cx, cy, col))


def module_svg():
    """The Core2350B's top two pad rows on the perfboard, parts side."""
    V = 40
    s = ['<svg viewBox="0 0 %d %d" role="img" aria-label="The Core2350B module on the perfboard, its top two rows of pads; GPIO 0 is the second pad from the left in the top row">' % (V * 11 + 20, V * 4.2)]
    s.append('<rect width="100%" height="100%" fill="var(--perf)"/>')
    s.append('<rect x="%d" y="%d" width="%d" height="%d" rx="8" fill="#1d1f22"/>' % (V * .45, V * .55, V * 10.1, V * 3.6))
    s.append('<text x="%d" y="%d" class="mod">Core2350B (USB-C edge at the top). GPIO 0: column 2, row 1</text>' % (V * 5.5, V * 3.75))
    for r in range(2):
        for c, v in enumerate(CORE[r]):
            if v is None:
                continue
            cx, cy = V * (c + 1), V * (r + 1.3)
            on = (c, r) == GPIO0
            s.append('<circle cx="%.1f" cy="%.1f" r="%d" fill="%s" stroke="#6b5a32"/>' % (cx, cy, 9 if on else 7, '#f0c040' if on else '#c9a85e'))
            s.append('<text x="%.1f" y="%.1f" class="pad">%s</text>' % (cx, cy + (24 if r else -14), html.escape(v)))
            if on:
                s.append(ring(cx, cy, 'var(--in)'))
    s.append('</svg>')
    return ''.join(s)


def a16_svg():
    """A16, a 74HC74, as a DIP-14 seen from above: pin 5 is 1Q, the 1802's CLOCK."""
    P = 34
    names = {1: '/1CLR', 2: '1D', 3: '1CLK', 4: '/1PRE', 5: '1Q', 6: '/1Q', 7: 'GND',
             8: '2Q', 9: '/2Q', 10: '/2PRE', 11: '2CLK', 12: '2D', 13: '/2CLR', 14: 'VCC'}
    w, h = P * 10, P * 9.4
    s = ['<svg viewBox="0 0 %d %d" role="img" aria-label="A16 socket, 14 pins seen from above, notch at the top; pin 5, the CLOCK output, is the fifth pin down on the left">' % (w, h)]
    s.append('<rect width="100%" height="100%" fill="var(--soft)"/>')
    s.append('<rect x="%d" y="%d" width="%d" height="%d" rx="6" fill="#3a3f45"/>' % (P * 3.4, P * .6, P * 3.2, P * 7.6))
    s.append('<path d="M%d %d a %d %d 0 0 0 %d 0" fill="var(--soft)"/>' % (P * 4.5, P * .6, P * .5, P * .5, P))
    s.append('<text x="%d" y="%d" class="chipw">A16 socket</text>' % (P * 5, P * 4.6))
    for i in range(1, 15):
        left = i <= 7
        row = i - 1 if left else 14 - i
        cx, cy = P * (3.4 if left else 6.6), P * (1.4 + row)
        on = i == 5
        s.append('<rect x="%.1f" y="%.1f" width="14" height="14" rx="3" fill="%s"/>' % (cx - 7, cy - 7, '#f0c040' if on else '#c9a85e'))
        s.append('<text x="%.1f" y="%.1f" class="pn2" text-anchor="%s">%d %s</text>' % (cx + (-14 if left else 14), cy + 4, 'end' if left else 'start', i, names[i]))
        if on:
            s.append(ring(cx, cy, 'var(--out)'))
    s.append('</svg>')
    return ''.join(s)


# ------------------------------------------------------------------ steps
WIN = (max(0, HA[0] - 7), A3[1] - 4, HA[0] + 5, A3[1] + 6)
STEPS = [
    ('prep', 'Before you start', None, [
        'Elf off, the card out of its slot and unplugged from USB.',
        'The card runs the normal build (<code>cosmac_vdp.uf2</code> from 79e7cb4 on). It already drives a clock on GPIO 0 from boot, 1.787 MHz, and the console status line shows <code>host clock out (GPIO 0, Q-13): 1787 kHz (+ / -)</code>. No firmware change is needed.',
        'Rule for the whole job: <b>never drive CLOCK with A16 in its socket.</b> A16 drives that net itself.',
    ]),
    ('link', 'Lift the ground link to 3A', 'link', [
        'This is the GND link from <b>%s</b> to <b>%s</b>, %d mm, drawn dashed red. It holds U6 pin 9 (gate 3\'s input A) at ground.' % (sh(LINK['a']), sh(LINK['b']), LINK['mm']),
        'Desolder both ends and take it out. It lies on top of the links to pins 10 and 11 (U6 3B and 3C); leave those two in. With 3B and 3C at ground, the gate\'s output is the inverse of 3A, which is all a clock needs.',
        '<b>Check:</b> U6 pin 9 no longer beeps to GND. Pins 10 and 11 still do.',
    ]),
    ('tails', 'Two pigtails on the copper side', 'tails', [
        'Turn the board over. Solder a short insulated wire (a pigtail, 10-15 cm, ending in a Dupont female or male end) to the copper of <b>%s</b>, on U6 pin 9\'s piece of strip: this is <b>A</b>, the gate\'s input. Solder a second one to <b>%s</b>, on U6 pin 8\'s strip: this is <b>Y</b>, the 5 V clock out.' % (sh(HA), sh(HY)),
        'Both holes are the ones just below the pins, under U6\'s socket, so nothing on the parts side uses them; the row above, where the old link ended, has the N2 and N2_N links lying over it. Tack the wire to the pad (or poke its end into the hole from the copper side), keep the joint low, and run the wires away from the slot edge. The board goes back in a slot, so nothing may stand off far enough to touch the next card.',
        'Nothing on the module is soldered: the far ends go on by wire-wrap or Dupont.',
        '<b>Check:</b> A beeps to U6 pin 9 and Y to U6 pin 8, and A, Y and GND don\'t beep to each other.',
    ]),
    ('gpio', 'GPIO 0 to pin A', 'module', [
        'On the perfboard, GPIO 0 is the module\'s top row, second pad from the left (perfboard column %d, row %d), between the corner GND and VB. Wrap one wire on it (if J4 is fitted, its pin 1 is the same net) and join it to the A pigtail with Dupont ends.' % (GPIO0[0] + 1, GPIO0[1] + 1),
        'Keep it short and away from the HDMI wires. It carries at most 6.4 MHz into one CMOS input, so 20-25 cm is fine.',
        '<b>Check:</b> the module\'s GPIO 0 pad beeps to U6 pin 9.',
    ]),
    ('scope', 'Prove the gate before it meets the Elf', 'wires-a', [
        'Card back in its slot, <b>A16 still in</b>, the Y pigtail\'s end taped or hanging free. Power the Elf; the card boots from the bus.',
        'Scope the Y pigtail against GND: a 0-5 V square wave at 1.787 MHz. With a meter instead: about 2.5 V DC. Before the change it sat at 5 V.',
        'Press <kbd>+</kbd> on the card\'s console up to 6.4 MHz and back with <kbd>-</kbd>, looking at each step. This is the test that matters: the fitted part is a 74HC27, whose guaranteed high input is 3.5 V at 5 V, above the GPIO\'s 3.3 V. An HC input switches near 2.5 V, so it should work; if the wave is ragged or missing at any speed, stop here (a 74HCT27 is the fix).',
    ]),
    ('a16', 'Pull A16', 'a16', [
        'Power off. Pull A16, the 74HC74 that halves the Elf\'s 3.58 MHz oscillator, from its socket, and keep it safe: putting it back (and the wire off) restores the stock Elf.',
        'From now on the Elf runs only when the card is running and clocking it.',
        '<b>Check:</b> with the Elf off, socket pin 5 beeps to pin 6 of an empty slot (the bus CLOCK). If it doesn\'t, find which socket pin does before going on.',
    ]),
    ('clock', 'Pin Y to CLOCK', 'wires', [
        'The Y pigtail (or a Dupont lead on it) to <b>A16\'s socket, pin 5</b>: a male end pushed into the socket. Pin 6 of an empty slot is the same net, if that is easier to reach; the stripboard\'s own fingers stop short of pin 6.',
        'Ground is already shared through the card\'s PWR wires.',
    ]),
    ('run', 'First run at 1.79 MHz', None, [
        'Elf in RESET, power on, wait for the card\'s picture, then RUN. The clock comes from the card at 1.787 MHz, 0.2 % under the Elf\'s own.',
        'Load and run <code>vdatatest</code>, then <code>busworst</code>, as on 2026-12-23: right digit 0 throughout.',
        'Load programs by DMA at this speed only: the PC tool tells the card\'s loader the Elf\'s clock, so a load at another speed would be timed wrong (a firmware fix is owed for that). Load first, then step up.',
    ]),
    ('up', 'Step up', None, [
        'With a program running, <kbd>+</kbd> on the console: 2.0, 2.5, 3.0, 3.2, 3.6, 4.0, 4.5, 5.0, 5.6, 6.0, 6.4 MHz. Changes are latched at the end of a period, so no runt pulses.',
        'At each step, run <code>vdatatest</code> and <code>busworst</code> and note the errors and where things first fail. The CDP1802AC is rated to 3.2 MHz at 5 V, so above that it is your chip\'s own limit; the keypad\'s 4000-series decode (A5, A13) may give out first, and the card\'s OUT-then-INP staging (Q-28) is expected to fail somewhere above 3 MHz.',
        'To undo: power off, take the Y lead out of A16\'s socket, put A16 back.',
    ]),
]


def figure(kind):
    if kind == 'link':
        return strip_svg(*WIN, 'link'), 'Stripboard, parts side, around U6. The dashed red link comes out.'
    if kind == 'tails':
        return strip_svg(*WIN, 'tails', copper=True), 'Copper side, mirrored: the strips run the same way, left and right swapped. The two pigtails go on the pads just below U6 pins 9 and 8.'
    if kind == 'module':
        return module_svg(), 'The module\'s top pad rows on the perfboard. GPIO 0, ringed, is on the outer ring: an easy wrap.'
    if kind in ('wires', 'wires-a'):
        return strip_svg(*WIN, 'wires', copper=True), 'Copper side: GPIO 0 comes in on A; Y goes to CLOCK (only once A16 is out).'
    if kind == 'a16':
        return a16_svg(), 'A16 seen from above, notch at the top. Pin 5, 1Q, drives the 1802\'s CLOCK; pin 6, /1Q, goes to the 1861.'
    return None


def page():
    tpl = open(os.path.join(HERE, 'busguide.in.html'), encoding='utf-8').read()
    root = tpl[tpl.index(':root'):tpl.index('*{box-sizing')]
    items = []
    for i, (sid, title, fig, paras) in enumerate(STEPS, 1):
        f = figure(fig) if fig else None
        body = ''.join('<p>%s</p>' % p for p in paras)
        figh = '<figure>%s<figcaption>%s</figcaption></figure>' % f if f else ''
        items.append('<section class="step" id="%s"><label class="tick"><input type="checkbox" data-id="%s">'
                     '<span class="no">%d</span><h2>%s</h2></label><div class="sb"><div class="tx">%s</div>%s</div></section>'
                     % (sid, sid, i, html.escape(title), body, figh))
    return '''<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>VDP clock wiring: the card clocks the AVI ELF II</title>
<meta name="claude:search" content="A bench wiring guide for one change to a hand-built 1802 video card: the card's microcontroller clocks an AVI ELF II through a spare 74HC27 gate on its stripboard. Step-by-step cards with stripboard drawings, a module pad map and a chip socket pinout, each with a meter or scope check and a tick box.">
<link rel="preconnect" href="https://fonts.googleapis.com">
<link href="https://fonts.googleapis.com/css2?family=Barlow+Condensed:wght@600;700&family=Barlow:wght@400;500;600&display=swap" rel="stylesheet">
<style>
''' + root + '''*{box-sizing:border-box;min-width:0}
body{margin:0;background:var(--bg);color:var(--ink);font:16px/1.55 Barlow,system-ui,sans-serif;overflow-x:clip}
h1,h2{font-family:"Barlow Condensed",Barlow,sans-serif;letter-spacing:-.01em;margin:0}
.top{background:var(--pcb);color:var(--pcbink);padding:clamp(20px,3vw,40px) max(4vw,16px)}
.in{max-width:1180px;margin:auto}
h1{font-size:clamp(32px,4.6vw,48px);line-height:1.05;margin-bottom:10px;font-weight:700}
.top p{margin:0 0 8px;max-width:72ch;opacity:.92}
.top code{background:color-mix(in srgb,var(--pcbink) 16%,transparent);color:var(--pcbink)}
.meter{height:10px;border-radius:5px;background:color-mix(in srgb,var(--pcbink) 22%,transparent);overflow:hidden;margin:14px 0 6px;max-width:520px}
.meter i{display:block;height:100%;background:#f3b47a;width:0;transition:width .3s}
main{padding:8px max(4vw,16px) 48px}
.step{border-bottom:1px solid var(--rule);padding:22px 0}
.tick{display:flex;align-items:center;gap:14px;cursor:pointer}
.tick input{width:26px;height:26px;accent-color:var(--done);flex:none}
.no{font:700 30px "Barlow Condensed",sans-serif;color:var(--mute);width:1.2em;text-align:right;flex:none}
h2{font-size:28px;font-weight:700}
.step.done h2{color:var(--done)}
.sb{display:grid;grid-template-columns:minmax(0,1fr) minmax(0,1.1fr);gap:28px;margin:10px 0 0 76px;align-items:start}
.sb p{margin:0 0 10px;max-width:68ch}
figure{margin:0;background:var(--soft);border-radius:12px;padding:8px}
figure svg{display:block;width:100%;height:auto}
figcaption{font-size:14px;color:var(--mute);padding:6px 4px 2px}
code,kbd{font:600 .92em ui-monospace,monospace;background:var(--soft);padding:1px 5px;border-radius:4px}
.ax{font-size:11px;fill:var(--mute);text-anchor:middle}
.chip{font:700 13px Barlow,sans-serif;fill:#e9eef2;text-anchor:middle}
.chipw{font:700 15px Barlow,sans-serif;fill:#e9eef2;text-anchor:middle}
.pl{font-size:10px;fill:var(--mute);text-anchor:middle}
.pn{font:700 10px Barlow,sans-serif;fill:#e9eef2;text-anchor:middle}
.pn2{font:600 13px Barlow,sans-serif;fill:var(--ink)}
.new{font:800 13px Barlow,sans-serif;fill:var(--ink);text-anchor:middle;stroke:var(--bg);stroke-width:3;paint-order:stroke}
.wl{font:700 13px Barlow,sans-serif;fill:var(--ink);stroke:var(--bg);stroke-width:3;paint-order:stroke}
.pad{font:600 11px Barlow,sans-serif;fill:#e9eef2;text-anchor:middle}
.mod{font:600 13px Barlow,sans-serif;fill:#aab3bb;text-anchor:middle}
@media(max-width:820px){.sb{grid-template-columns:minmax(0,1fr);margin-left:0}}
</style>
</head>
<body>
<header class="top"><div class="in">
<h1>The card clocks the Elf</h1>
<p>Q-13's experiment, wired. The card already makes a clock on GPIO 0 (<code>hostclk.c</code>). U6's spare 74HC27 gate on the stripboard lifts it to 5 V, and with A16 pulled it becomes the AVI ELF II's CLOCK, stepped from 1.79 to 6.4 MHz from the card's console.</p>
<p>One link out, two pigtails on the copper side, one wire from the module. Nothing is soldered to the module. Holes are named as in the stage 2 guide (bus.html): strip, then hole, counted from the top left of the parts side.</p>
<div class="meter"><i id="bar"></i></div><div id="status"></div>
</div></header>
<main><div class="in">
''' + '\n'.join(items) + '''
</div></main>
<script>
{
  const KEY = 'vdp-clock-guide', boxes = [...document.querySelectorAll('input[data-id]')];
  let saved = {};
  try { saved = JSON.parse(localStorage.getItem(KEY) || '{}'); } catch (e) {}
  const show = () => {
    const n = boxes.filter(b => b.checked).length;
    document.getElementById('bar').style.width = (100 * n / boxes.length) + '%';
    document.getElementById('status').textContent = n + ' of ' + boxes.length + ' steps done';
    for (const b of boxes) b.closest('.step').classList.toggle('done', b.checked);
  };
  for (const b of boxes) {
    b.checked = !!saved[b.dataset.id];
    b.addEventListener('change', () => {
      saved[b.dataset.id] = b.checked;
      try { localStorage.setItem(KEY, JSON.stringify(saved)); } catch (e) {}
      show();
    });
  }
  show();
}
</script>
</body>
</html>
'''


def main():
    for f in fails:
        print('FAIL', f)
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, 'clock.html')
    with open(out, 'w', encoding='utf-8', newline='\n') as f:
        f.write(page())
    if not fails:
        print('ok   clock guide: link %s -> %s out, pigtails at %s and %s' % (sh(LINK['a']), sh(LINK['b']), sh(HA), sh(HY)))
    sys.exit(1 if fails else 0)


if __name__ == '__main__':
    main()
