#!/usr/bin/env python3
"""COSMAC VDP breadboard bring-up: netlist -> wiring.svg and a connectivity check.

Net-label style like the Life units' schematics: pins with the same net name
are connected. The Core2350B is a module, so its pins are named by their
silkscreen labels (P1-P4 headers) rather than numbered here; HDMI type A pin
numbers are from the HDMI 1.4 connector pinout.

Run: python3 cards/cosmac-vdp/bringup/wiring.py [out.svg]
Exit status 1 on a net with fewer than two pins or a pin on two nets."""
import collections, html, os, sys

# part -> (title, [(pin, label, net)], side) ; side 'R' draws pins on the right
PARTS = {
 'U1': ('Waveshare Core2350B1 (RP2350B, 2 MB PSRAM)', [
     ('P2', 'VBUS',    '+5V'),
     ('P2', 'GND',     'GND'),
     ('P2', 'USBD_P',  'USB_DP'),
     ('P2', 'USBD_N',  'USB_DN'),
     ('P2', 'BOOTSEL', 'BOOTSEL'),
     ('P2', 'RUN',     'RUN'),
     ('P2', 'SWCLK',   'SWCLK'),
     ('P2', 'SWD',     'SWDIO'),
     ('P1', 'GPIO0',   'UART_TX'),
     ('P1', 'GPIO1',   'UART_RX'),
     ('P1', 'GPIO12',  'HSTX0'),
     ('P1', 'GPIO13',  'HSTX1'),
     ('P1', 'GPIO14',  'HSTX2'),
     ('P3', 'GPIO15',  'HSTX3'),
     ('P3', 'GPIO16',  'HSTX4'),
     ('P3', 'GPIO17',  'HSTX5'),
     ('P3', 'GPIO18',  'HSTX6'),
     ('P3', 'GPIO19',  'HSTX7'),
 ], 'R'),
 'J1': ('USB breakout (USB-C or micro-B)', [
     ('', 'VBUS', '+5V'), ('', 'D+', 'USB_DP'), ('', 'D-', 'USB_DN'), ('', 'GND', 'GND'),
 ], 'L'),
 'SW1': ('BOOTSEL pushbutton', [('1', '1', 'BOOTSEL'), ('2', '2', 'GND')], 'L'),
 'SW2': ('RESET pushbutton', [('1', '1', 'RUN'), ('2', '2', 'GND')], 'L'),
 'J2': ('HDMI type A breakout', [
     ('1', 'TMDS D2+', 'TMDS_D2P'), ('2', 'D2 shield', 'GND'), ('3', 'TMDS D2-', 'TMDS_D2N'),
     ('4', 'TMDS D1+', 'TMDS_D1P'), ('5', 'D1 shield', 'GND'), ('6', 'TMDS D1-', 'TMDS_D1N'),
     ('7', 'TMDS D0+', 'TMDS_D0P'), ('8', 'D0 shield', 'GND'), ('9', 'TMDS D0-', 'TMDS_D0N'),
     ('10', 'TMDS CK+', 'TMDS_CKP'), ('11', 'CK shield', 'GND'), ('12', 'TMDS CK-', 'TMDS_CKN'),
     ('17', 'DDC GND', 'GND'), ('18', '+5 V', '+5V'),
 ], 'L'),
 'J3': ('SWD to debug probe (optional)', [
     ('1', 'SWCLK', 'SWCLK'), ('2', 'SWDIO', 'SWDIO'), ('3', 'GND', 'GND'),
 ], 'L'),
 'J4': ('3.3 V USB-serial adapter (optional)', [
     ('1', 'RX', 'UART_TX'), ('2', 'TX', 'UART_RX'), ('3', 'GND', 'GND'),
 ], 'L'),
}
# HSTX output -> resistor -> HDMI lane (Pico DVI Sock order, as in firmware/src/dvi.c)
HSTX = [('HSTX0', 'TMDS_D0P'), ('HSTX1', 'TMDS_D0N'), ('HSTX2', 'TMDS_CKP'), ('HSTX3', 'TMDS_CKN'),
        ('HSTX4', 'TMDS_D2P'), ('HSTX5', 'TMDS_D2N'), ('HSTX6', 'TMDS_D1P'), ('HSTX7', 'TMDS_D1N')]
for i, (a, b) in enumerate(HSTX, 1):
    PARTS['R%d' % i] = ('270 Ω, 1/4 W', [('1', '1', a), ('2', '2', b)], 'L')

NOT_CONNECTED = {'J2': '13, 14, 15 SCL, 16 SDA, 19 HPD'}


def check():
    nets = collections.defaultdict(list)
    errors = []
    for ref, (_, pins, _) in PARTS.items():
        seen = set()
        for hdr, label, net in pins:
            key = (hdr, label)
            if key in seen:
                errors.append('%s %s %s used twice' % (ref, hdr, label))
            seen.add(key)
            nets[net].append('%s.%s' % (ref, label))
    for net, members in sorted(nets.items()):
        if len(members) < 2:
            errors.append('net %s has one pin: %s' % (net, members[0]))
    return nets, errors


def svg(path):
    out = []
    x0, y, W = 20, 50, 1380
    out.append('<text x="20" y="28" class="t">COSMAC VDP breadboard bring-up: '
               'pins with the same net name are connected</text>')
    col_x = {'U1': 40}
    # U1 on the left, everything else stacked in two columns on the right.
    def box(ref, x, y):
        title, pins, side = PARTS[ref]
        h = 34 + 18 * len(pins)
        w = 300 if ref == 'U1' else 280
        out.append('<rect x="%d" y="%d" width="%d" height="%d" class="b"/>' % (x, y, w, h))
        out.append('<text x="%d" y="%d" class="r">%s</text>' % (x + 8, y + 16, ref))
        out.append('<text x="%d" y="%d" class="s">%s</text>' % (x + 44, y + 16, html.escape(title)))
        for i, (hdr, label, net) in enumerate(pins):
            py = y + 36 + 18 * i
            name = ('%s %s' % (hdr, label)).strip() if ref == 'U1' else \
                   (label if hdr == label else '%s %s' % (hdr, label))
            if side == 'R':
                out.append('<text x="%d" y="%d" class="p">%s</text>' % (x + 8, py, html.escape(name)))
                out.append('<line x1="%d" y1="%d" x2="%d" y2="%d" class="w"/>' % (x + w, py - 4, x + w + 30, py - 4))
                out.append('<text x="%d" y="%d" class="n">%s</text>' % (x + w + 34, py, net))
            else:
                out.append('<text x="%d" y="%d" class="p" text-anchor="end">%s</text>' % (x + w - 8, py, html.escape(name)))
                out.append('<line x1="%d" y1="%d" x2="%d" y2="%d" class="w"/>' % (x - 30, py - 4, x, py - 4))
                out.append('<text x="%d" y="%d" class="n" text-anchor="end">%s</text>' % (x - 34, py, net))
        if ref in NOT_CONNECTED:
            out.append('<text x="%d" y="%d" class="s">not connected: %s</text>' % (x + 8, y + h + 14, NOT_CONNECTED[ref]))
            h += 16
        return h

    h_u1 = box('U1', 40, y)
    cols = [(560, ['J1', 'SW1', 'SW2', 'J3', 'J4']), (1060, ['J2'] + ['R%d' % i for i in range(1, 9)])]
    bottom = y + h_u1
    for cx, refs in cols:
        cy = y
        for ref in refs:
            if ref.startswith('R'):
                # resistors: compact rows
                _, pins, _ = PARTS[ref]
                out.append('<text x="%d" y="%d" class="n" text-anchor="end">%s</text>' % (cx - 34, cy + 12, pins[0][2]))
                out.append('<line x1="%d" y1="%d" x2="%d" y2="%d" class="w"/>' % (cx - 30, cy + 8, cx, cy + 8))
                out.append('<rect x="%d" y="%d" width="60" height="16" class="b"/>' % (cx, cy))
                out.append('<text x="%d" y="%d" class="r">%s</text>' % (cx + 6, cy + 12, ref))
                out.append('<line x1="%d" y1="%d" x2="%d" y2="%d" class="w"/>' % (cx + 60, cy + 8, cx + 90, cy + 8))
                out.append('<text x="%d" y="%d" class="n">%s</text>' % (cx + 94, cy + 12, pins[1][2]))
                cy += 24
            else:
                cy += box(ref, cx, cy) + 24
        if refs[-1].startswith('R'):
            out.append('<text x="%d" y="%d" class="s">R1-R8: 270 Ω, at the GPIO end, wires under 10 cm</text>' % (cx - 160, cy + 10))
            cy += 20
        bottom = max(bottom, cy)
    notes = [
        'J1: a USB-C breakout needs 5.1 kΩ pull-downs on CC1 and CC2 (most have them). Power: USB VBUS (5 V) feeds the Core2350B and HDMI pin 18. No other supply while bring-up runs from USB.',
        'Load firmware: hold BOOTSEL, press and release RESET, release BOOTSEL; the board appears as a USB drive; copy cosmac_vdp.uf2.',
        'HDMI lanes: keep each +/- pair twisted or side by side and the same length; ground the four shield pins and DDC ground.',
        'J4 is a 3.3 V logic adapter only. The 1802 bus and its 74LVC245 / 74AHCT245 buffers come after the picture works.',
    ]
    for i, n in enumerate(notes):
        out.append('<text x="20" y="%d" class="s">%s</text>' % (bottom + 30 + 18 * i, html.escape(n)))
    H = bottom + 30 + 18 * len(notes) + 10
    doc = ('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 %d %d" width="%d" height="%d" '
           'font-family="DejaVu Sans, Arial, sans-serif">\n<style>'
           '.b{fill:#fffdf6;stroke:#333;stroke-width:1.2}.w{stroke:#333;stroke-width:1.2}'
           '.t{font-size:15px;font-weight:bold}.r{font-size:12px;font-weight:bold}'
           '.s{font-size:11px;fill:#444}.p{font-size:11.5px}.n{font-size:11.5px;fill:#a03010;font-weight:bold}'
           '</style>\n<rect width="100%%" height="100%%" fill="#fff"/>\n%s\n</svg>\n') % (W, H, W, H, '\n'.join(out))
    with open(path, 'w') as f:
        f.write(doc)


if __name__ == '__main__':
    nets, errors = check()
    for e in errors:
        print('FAIL', e)
    if not errors:
        print('ok   bring-up wiring: %d parts, %d nets, every net has two or more pins' % (len(PARTS), len(nets)))
    svg(sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), 'wiring.svg'))
    sys.exit(1 if errors else 0)
