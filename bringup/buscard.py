#!/usr/bin/env python3
"""COSMAC VDP bring-up, stage 2: the 1802 bus interface on perfboard, cabled to
an AVI Elf II slot. Netlist -> buscard.svg, with connectivity checks.

Net-label style, as in wiring.py: pins with the same net name are connected.
Stage 1 (wiring.py: USB, buttons, HDMI, the HSTX resistors) stays as it is,
except that the module's 5 V comes through D1/D2 (net +5V_MOD here, +5V there).

Chip pin numbers are the standard 20-pin '245 and 14-pin '06 / '27 pinouts
(TI data sheets SN74LVC245A, SN74AHCT245, SN74LVC06A, CD74HC27). Elf II bus
pins are from the AVI ELF II main-board schematic (AVIELF2v1, 2023-10-23).

Checks (exit 1 on failure):
- every net has two or more pins, no pin is listed twice;
- every module GPIO matches firmware/src/pins.h;
- every Elf II bus pin used carries the signal the AVI schematic gives it.

Run: python3 bringup/buscard.py [out.svg]"""
import collections, html, os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))
PINS_H = os.path.join(HERE, '..', 'firmware', 'src', 'pins.h')

DN = ['D%d' % i for i in range(8)]

# part -> (title, [(pin, label, net)])
PARTS = {}
def part(ref, title, pins):
    PARTS[ref] = (title, pins)

part('U1', 'Waveshare Core2350B1 (bus side; video and USB as in wiring.svg)',
     [('VB', 'VBUS', '+5V_MOD'), ('3V', '3V3', '+3V3'), ('G', 'GND', 'GND')] +
     # GPIO 2-11: slow lines, outside the bus PIO's window (pins.h)
     [('2', 'GPIO2', 'INT_3V'), ('3', 'GPIO3', 'FLAG_3V'), ('4', 'GPIO4', 'LDR_CLK_3V'),
      ('5', 'GPIO5', 'LDR_DAT_3V'), ('6', 'GPIO6', 'Q_3V'), ('7', 'GPIO7', 'PSEL0'),
      ('8', 'GPIO8', 'PSEL1'), ('9', 'GPIO9', 'PSEL2'), ('10', 'GPIO10', 'HOSTPWR_3V')] +
     # GPIO 20-46: every bus line, in the window of a PIO block with base 16
     [('%d' % (20 + i), 'GPIO%d' % (20 + i), 'DIN%d' % i) for i in range(8)] +
     [('28', 'GPIO28', 'N0_3V'), ('29', 'GPIO29', 'N1_3V'), ('30', 'GPIO30', 'N2_3V')] +
     [('%d' % (31 + i), 'GPIO%d' % (31 + i), 'DOUT%d' % i) for i in range(8)] +
     [('40', 'GPIO40', 'MRD_3V'), ('41', 'GPIO41', 'TPB_3V'), ('42', 'GPIO42', 'CLEAR_3V'),
      ('43', 'GPIO43', 'DOE'), ('44', 'GPIO44', 'DMA_3V')])

part('J6', 'USB breakout (stage 1; VBUS now via D1)', [('VBUS', 'VBUS', 'USB_VBUS'), ('GND', 'GND', 'GND')])
part('J2', 'HDMI breakout (stage 1; pin 18 now on +5V_MOD)', [('18', '+5 V', '+5V_MOD')])
part('D1', '1N5817 Schottky: USB 5 V to module', [('A', 'A', 'USB_VBUS'), ('K', 'K', '+5V_MOD')])
part('D2', '1N5817 Schottky: bus 5 V to module', [('A', 'A', '+5V_BUS'), ('K', 'K', '+5V_MOD')])

part('U2', '74LVC245A at 3.3 V: data bus in (B to A)',
     [('1', 'DIR', 'GND'), ('19', '/OE', 'GND'), ('20', 'VCC', '+3V3'), ('10', 'GND', 'GND')] +
     [('%d' % (2 + i), 'A%d' % (i + 1), 'DIN%d' % i) for i in range(8)] +
     [('%d' % (18 - i), 'B%d' % (i + 1), DN[i]) for i in range(8)])

part('U3', '74LVC245A at 3.3 V: control in (B to A)',
     [('1', 'DIR', 'GND'), ('19', '/OE', 'GND'), ('20', 'VCC', '+3V3'), ('10', 'GND', 'GND'),
      ('2', 'A1', 'N0_3V'), ('3', 'A2', 'N1_3V'), ('4', 'A3', 'N2_3V'), ('5', 'A4', 'MRD_3V'),
      ('6', 'A5', 'TPB_3V'), ('7', 'A6', 'CLEAR_3V'),
      ('18', 'B1', 'N0'), ('17', 'B2', 'N1'), ('16', 'B3', 'N2'), ('15', 'B4', 'MRD'),
      ('14', 'B5', 'TPB'), ('13', 'B6', 'CLEAR_IN'), ('12', 'B7', 'Q'), ('11', 'B8', '+5V_BUS'),
      ('8', 'A7', 'Q_3V'), ('9', 'A8', 'HOSTPWR_3V')])
# B8 on the bus's +5 V: A8 reads 1 only while the host is powered (and the
# card is in its slot), so the firmware leaves the bus alone otherwise
# (Ioff: U3 B inputs take no current from an unpowered host).

part('U4', '74AHCT245 at 5 V: data bus out (A to B), INP cycles only',
     [('1', 'DIR', '+5V_BUS'), ('19', '/OE', 'OE5_N'), ('20', 'VCC', '+5V_BUS'), ('10', 'GND', 'GND')] +
     [('%d' % (2 + i), 'A%d' % (i + 1), 'DOUT%d' % i) for i in range(8)] +
     [('%d' % (18 - i), 'B%d' % (i + 1), 'DB%d' % i) for i in range(8)])

for i in range(8):
    part('R%d' % (i + 11), '220 Ω series, U4 to the bus', [('1', '1', 'DB%d' % i), ('2', '2', DN[i])])

part('U5', '74LVC06A at 3.3 V: inverting open-drain outputs (5 V tolerant)',
     [('14', 'VCC', '+3V3'), ('7', 'GND', 'GND'),
      ('1', '1A', 'DOE'), ('2', '1Y', 'OE5_N'),
      ('3', '2A', 'INT_3V'), ('4', '2Y', 'INT_OD'),
      ('5', '3A', 'FLAG_3V'), ('6', '3Y', 'FLAG_OD'),
      ('9', '4A', 'LDR_CLK_3V'), ('8', '4Y', 'LDR_CLK_OD'),
      ('11', '5A', 'LDR_DAT_3V'), ('10', '5Y', 'LDR_DAT_OD'),
      ('13', '6A', 'DMA_3V'), ('12', '6Y', 'DMA_OD')])
part('R19', '2.2 kΩ: U4 /OE pull-up (off unless the RP2350 drives DOE)', [('1', '1', '+5V_BUS'), ('2', '2', 'OE5_N')])

# Pull-downs. U5's inputs come over loose jumper wires: if one falls off, or
# the module is unplugged, the input must read 0 (U4 off, nothing pulled),
# not float. The RP2350's own pull-downs are not enough on their own
# (design review 2026-12-07; erratum RP2350-E9). The N lines and TPB read 0
# with the card out of its slot.
for i, net in enumerate(['DOE', 'INT_3V', 'FLAG_3V', 'LDR_CLK_3V', 'LDR_DAT_3V', 'DMA_3V']):
    part('R%d' % (23 + i), '10 kΩ: %s pull-down (U5 input)' % net, [('1', '1', net), ('2', '2', 'GND')])
for i, net in enumerate(['N0', 'N1', 'N2', 'TPB']):
    part('R%d' % (29 + i), '100 kΩ: %s pull-down (bus side)' % net, [('1', '1', net), ('2', '2', 'GND')])

part('JP1', 'Jumper: /INT out', [('1', '1', 'INT_OD'), ('2', '2', '/INT')])
part('JP2', 'Jumper: /FLAG out', [('1', '1', 'FLAG_OD'), ('2', '2', '/FLAG')])
part('R20', '10 kΩ: /INT pull-up', [('1', '1', '+5V_BUS'), ('2', '2', 'PU_INT')])
part('JP3', 'Jumper: /INT pull-up (off on the Elf II)', [('1', '1', 'PU_INT'), ('2', '2', '/INT')])
part('R21', '10 kΩ: /FLAG pull-up', [('1', '1', '+5V_BUS'), ('2', '2', 'PU_FLAG')])
part('JP4', 'Jumper: /FLAG pull-up (off on the Elf II)', [('1', '1', 'PU_FLAG'), ('2', '2', '/FLAG')])
part('JP5', 'Jumper: reset with the host (/CLEAR)', [('1', '1', '/CLEAR'), ('2', '2', 'CLEAR_IN')])
part('R22', '10 kΩ: /CLEAR inactive when JP5 is off', [('1', '1', '+3V3'), ('2', '2', 'CLEAR_IN')])

part('U6', '74HC27 at 5 V: X23 = N2 · /N1 · /N0 (port 4 decoded)',
     [('14', 'VCC', '+5V_BUS'), ('7', 'GND', 'GND'),
      ('1', '1A', 'N2'), ('2', '1B', 'N2'), ('13', '1C', 'N2'), ('12', '1Y', 'N2_N'),
      ('3', '2A', 'N0'), ('4', '2B', 'N1'), ('5', '2C', 'N2_N'), ('6', '2Y', 'X23_DRV'),
      ('9', '3A', 'GND'), ('10', '3B', 'GND'), ('11', '3C', 'GND')])
part('D3', '1N4148: X23 wired-OR, as on the Elf II cards', [('A', 'A', 'X23_DRV'), ('K', 'K', 'X23_D')])
part('JP6', 'Jumper: drive X23 (only with no other card fitted)', [('1', '1', 'X23_D'), ('2', '2', 'X23')])

part('SW3', '3-way DIP switch: port P (closed = 1; S1 = bit 0)',
     [('1', '1', 'PSEL0'), ('2', '2', 'PSEL1'), ('3', '3', 'PSEL2'),
      ('4', '4', 'GND'), ('5', '5', 'GND'), ('6', '6', 'GND')])

for i, net in enumerate(['+3V3'] * 3 + ['+5V_BUS'] * 3):
    part('C%d' % (i + 1), '100 nF at %s' % ['U2', 'U3', 'U5', 'U4', 'U6', 'J1'][i],
         [('1', '1', net), ('2', '2', 'GND')])
part('C7', '10 µF bulk, +5V_BUS', [('1', '+', '+5V_BUS'), ('2', '-', 'GND')])

# The program loader (SPEC 3.4): the RP2350 runs cosmac-loader's bridge on a
# second USB serial port (firmware/src/loader.c), as on the Elf II card.
# /FLAG owns EF2 (the demos test it with B2), so the loader uses EF3 (clock)
# and EF1 (data: free while the 1861 is out): cosmac-load --clock-ef 3
# --data-ef 1. U5's spare gates pull them low; Q comes in on U3's spare
# channel so the tool can read the result.
part('JP7', 'Jumper: loader clock to /EF3', [('1', '1', 'LDR_CLK_OD'), ('2', '2', '/EF3')])
part('JP8', 'Jumper: loader data to /EF1', [('1', '1', 'LDR_DAT_OD'), ('2', '2', '/EF1')])
# The Elf II pulls EF1-EF4 up (RN3, 22 kΩ) and DMA-IN (RN1), so the open-drain
# outputs need no pull-ups here.
# Loading over DMA (Q-19, SPEC 3.4): U5's last gate pulls /DMA_IN, bus pin
# 12. The DM headers don't carry it: one harness wire from J7 pin 5 to an
# empty slot's pin 12 (or RN1's DMA_IN pin).
part('JP9', 'Jumper: DMA load request to /DMA_IN', [('1', '1', 'DMA_OD'), ('2', '2', '/DMA_IN')])
part('J7', 'Loader header, 1 × 5: to the Elf II harness', [('1', '1', '/EF3'), ('2', '2', 'Q'),
     ('3', '3', '/EF1'), ('4', '4', 'GND'), ('5', '5', '/DMA_IN')])

J1 = {1: 'GND', 2: '+5V_BUS', 3: 'D0', 4: 'D1', 5: 'D2', 6: 'D3', 7: 'D4', 8: 'D5', 9: 'D6',
      10: 'D7', 11: 'N0', 12: 'N1', 13: 'N2', 14: 'MRD', 15: 'TPB', 16: '/CLEAR', 17: '/INT',
      18: '/FLAG', 19: 'GND'}
part('J1', 'SPEC §3.1 header J1, 2 × 10 (pin 20 CLKOUT not fitted)',
     [(str(n), str(n), net) for n, net in J1.items()])
part('J5', 'X23 pin (Elf II only)', [('1', '1', 'X23')])

# The harness: Dupont wires from J1/J5 to sockets in an empty Elf II slot.
# bus pin -> (net here, signal name on the AVI schematic)
ELF = {1: ('+5V_BUS', '+5V'), 3: ('+5V_BUS', '+5V'), 80: ('GND', 'GND'), 82: ('GND', 'GND'),
       62: ('D0', 'D0'), 58: ('D1', 'D1'), 54: ('D2', 'D2'), 50: ('D3', 'D3'),
       46: ('D4', 'D4'), 42: ('D5', 'D5'), 38: ('D6', 'D6'), 34: ('D7', 'D7'),
       76: ('N0', 'N0'), 72: ('N1', 'N1'), 68: ('N2', 'N2'), 30: ('MRD', 'MRD'),
       32: ('TPB', 'TPB'), 14: ('/CLEAR', 'RUN'), 12: ('/DMA_IN', 'DMA_IN'),
       18: ('Q', 'Q'), 66: ('/EF1', 'EF1'), 74: ('/EF3', 'EF3'), 20: ('/INT', 'INT'), 70: ('/FLAG', 'EF2'),
       23: ('X23', 'X23')}
part('ELF', 'Elf II bus slot (86-pin): the PCB, or a pogo fixture',
     [(str(p), sig, net) for p, (net, sig) in ELF.items()])

# Bring-up harness: Dupont wires from J1 to the main board's DM2-DM4 headers
# (2 x 8, 0.1 in, where the VIP Keyboard plugs in), so the slots stay free
# for real connectors. No INT or X23 there: run on ports 2/3 (SW3 = 2).
DM = {'DM2-2': ('+5V_BUS', '+5V'), 'DM2-4': ('+5V_BUS', '+5V'),
      'DM2-6': ('GND', 'GND'), 'DM2-8': ('GND', 'GND'),
      'DM2-15': ('D0', 'D0'), 'DM2-13': ('D1', 'D1'), 'DM2-11': ('D2', 'D2'), 'DM2-9': ('D3', 'D3'),
      'DM2-7': ('D4', 'D4'), 'DM2-5': ('D5', 'D5'), 'DM2-3': ('D6', 'D6'), 'DM2-1': ('D7', 'D7'),
      'DM3-1': ('N0', 'N0'), 'DM3-3': ('N1', 'N1'), 'DM3-5': ('N2', 'N2'), 'DM3-6': ('/FLAG', 'EF2'),
      'DM4-8': ('MRD', 'MRD'), 'DM4-4': ('TPB', 'TPB'), 'DM4-10': ('/CLEAR', 'RUN'),
      'DM3-4': ('/EF3', 'EF3'), 'DM3-8': ('/EF1', 'EF1'), 'DM2-16': ('Q', 'Q')}
part('DM', 'Harness to Elf II DM2-DM4 (no INT or X23; loader on EF1, EF3, Q)',
     [(p, sig, net) for p, (net, sig) in DM.items()])

# AVI ELF II main board, headers DM2-DM4 (AVIELF2v1-Sch.pdf), every pin.
AVI_DM = {'DM2-1': 'D7', 'DM2-3': 'D6', 'DM2-5': 'D5', 'DM2-7': 'D4', 'DM2-9': 'D3',
          'DM2-11': 'D2', 'DM2-13': 'D1', 'DM2-15': 'D0', 'DM2-2': '+5V', 'DM2-4': '+5V',
          'DM2-6': 'GND', 'DM2-8': 'GND', 'DM2-16': 'Q',
          'DM3-1': 'N0', 'DM3-3': 'N1', 'DM3-5': 'N2', 'DM3-7': 'SC0', 'DM3-9': 'SC1',
          'DM3-2': 'EF4', 'DM3-4': 'EF3', 'DM3-6': 'EF2', 'DM3-8': 'EF1', 'DM3-16': 'X45',
          'DM4-4': 'TPB', 'DM4-6': 'TPA', 'DM4-8': 'MRD', 'DM4-10': 'RUN', 'DM4-12': 'LOAD',
          'DM4-14': 'MWR', 'DM4-16': 'IN'}

# AVI ELF II main board, connector P1-P5 (AVIELF2v1-Sch.pdf), even pins and
# the odd pins used here. Checked against ELF above.
AVI_BUS = {1: '+5V', 2: '+5V', 3: '+5V', 4: '+5V', 5: 'GND', 7: 'GND', 80: 'GND', 82: 'GND',
           12: 'DMA_IN', 14: 'RUN', 18: 'Q', 20: 'INT', 23: 'X23', 30: 'MRD', 32: 'TPB', 34: 'D7', 38: 'D6',
           42: 'D5', 46: 'D4', 50: 'D3', 54: 'D2', 58: 'D1', 62: 'D0', 66: 'EF1',
           68: 'N2', 70: 'EF2', 72: 'N1', 74: 'EF3', 76: 'N0', 78: 'EF4'}

NOT_FITTED = {'U6': '3Y open'}


def pins_h():
    defs = {}
    for m in re.finditer(r'#define\s+PIN_(\w+)\s+(\d+)', open(PINS_H).read()):
        defs[m.group(1)] = int(m.group(2))
    want = {}
    for i in range(8):
        want[defs['DOUT_BASE'] + i] = 'DOUT%d' % i
        want[defs['DIN_BASE'] + i] = 'DIN%d' % i
    for i in range(3):
        want[defs['PSEL_BASE'] + i] = 'PSEL%d' % i
    for k, net in [('DOE', 'DOE'), ('TPB', 'TPB_3V'), ('N0', 'N0_3V'), ('N1', 'N1_3V'),
                   ('N2', 'N2_3V'), ('MRD', 'MRD_3V'), ('CLEAR', 'CLEAR_3V'),
                   ('INT', 'INT_3V'), ('FLAG', 'FLAG_3V'), ('LDR_CLK', 'LDR_CLK_3V'),
                   ('LDR_DAT', 'LDR_DAT_3V'), ('LDR_Q', 'Q_3V'), ('LDR_DMA', 'DMA_3V'),
                   ('HOSTPWR', 'HOSTPWR_3V')]:
        want[defs[k]] = net
    return want


def check():
    nets = collections.defaultdict(list)
    errors = []
    for ref, (_, pins) in PARTS.items():
        seen = set()
        for pin, label, net in pins:
            if pin in seen:
                errors.append('%s pin %s listed twice' % (ref, pin))
            seen.add(pin)
            nets[net].append('%s.%s' % (ref, pin))
    for net, members in sorted(nets.items()):
        if len(members) < 2:
            errors.append('net %s has one pin: %s' % (net, members[0]))
    # module GPIO against pins.h
    have = {int(label[4:]): net for _, label, net in PARTS['U1'][1] if label.startswith('GPIO')}
    want = pins_h()
    for g in sorted(set(have) | set(want)):
        if have.get(g) != want.get(g):
            errors.append('GPIO%d: netlist %s, pins.h %s' % (g, have.get(g), want.get(g)))
    # harness against the AVI schematic
    for p, (net, sig) in ELF.items():
        if AVI_BUS.get(p) != sig:
            errors.append('Elf II bus pin %d is %s on the AVI schematic, not %s' % (p, AVI_BUS.get(p), sig))
    for p, (net, sig) in DM.items():
        if AVI_DM.get(p) != sig:
            errors.append('Elf II header %s is %s on the AVI schematic, not %s' % (p, AVI_DM.get(p), sig))
    return nets, errors


def svg(path):
    out = ['<text x="20" y="28" class="t">COSMAC VDP stage 2: 1802 bus interface (AVI Elf II). '
           'Pins with the same net name are connected</text>']
    order = [['U1', 'D1', 'D2', 'J6', 'J2'],
             ['U2', 'U3', 'U4'] + ['R%d' % i for i in range(11, 19)],
             ['U5', 'R19', 'JP1', 'JP2', 'R20', 'JP3', 'R21', 'JP4', 'JP5', 'R22',
              'U6', 'D3', 'JP6', 'SW3'] + ['C%d' % i for i in range(1, 8)],
             ['J1', 'J5', 'JP7', 'JP8', 'JP9', 'J7', 'DM', 'ELF']]
    xs = [40, 450, 860, 1270]
    W, bottom = 1680, 0
    for x, refs in zip(xs, order):
        y = 50
        for ref in refs:
            title, pins = PARTS[ref]
            if len(pins) <= 2 and ref[0] in 'RCDJ' and ref not in ('J2', 'J5', 'J6'):
                # two-pin parts: one line
                a, b = pins[0][2], pins[-1][2]
                out.append('<text x="%d" y="%d" class="r">%s</text>' % (x, y + 12, ref))
                out.append('<text x="%d" y="%d" class="n">%s — %s</text>' % (x + 40, y + 12, html.escape(a), html.escape(b)))
                out.append('<text x="%d" y="%d" class="s">%s</text>' % (x + 40, y + 26, html.escape(title)))
                y += 36
                continue
            h = 34 + 16 * len(pins)
            out.append('<rect x="%d" y="%d" width="250" height="%d" class="b"/>' % (x, y, h))
            out.append('<text x="%d" y="%d" class="r">%s</text>' % (x + 6, y + 14, ref))
            words, line, lines = title.split(), '', []
            for wd in words:
                if len(line) + len(wd) > 38:
                    lines.append(line); line = ''
                line += wd + ' '
            lines.append(line)
            for k, ln in enumerate(lines[:2]):
                out.append('<text x="%d" y="%d" class="s">%s</text>' % (x + 40, y + 14 + 12 * k, html.escape(ln)))
            for i, (pin, label, net) in enumerate(pins):
                py = y + 44 + 16 * i
                name = label if pin == label else '%s %s' % (pin, label)
                out.append('<text x="%d" y="%d" class="p">%s</text>' % (x + 8, py, html.escape(name)))
                out.append('<line x1="%d" y1="%d" x2="%d" y2="%d" class="w"/>' % (x + 250, py - 4, x + 275, py - 4))
                out.append('<text x="%d" y="%d" class="n">%s</text>' % (x + 279, py, html.escape(net)))
            if ref in NOT_FITTED:
                out.append('<text x="%d" y="%d" class="s">%s</text>' % (x + 8, y + h + 12, NOT_FITTED[ref]))
                h += 14
            y += h + 18
        bottom = max(bottom, y)
    notes = [
        'Power: the Elf II bus +5 V feeds U4, U6 and the pull-ups directly, and the module through D2. USB 5 V reaches the module only through D1, never the bus.',
        'Reset-safe: R23-R28 hold U5 inputs at 0 (and RP2350 GPIO start as inputs with pull-downs), so U5 releases OE5_N (R19 holds U4 off), /INT, /FLAG, the loader EFs and /DMA_IN. U3 A8 (GPIO 10) reads 1 only while the host is powered.',
        'Elf II settings: 1861 removed; /FLAG to EF2 (bus pin 70); JP3/JP4 off (the Elf II has 22 kΩ pull-ups); JP6 on only with no other card in the system.',
        'Main-board J4 stays on N2 while the card is on ports 2/3 (SW3 = 2). For ports 6/7 (SW3 = 6), move it to X23 and fit JP6.',
        'Bring-up uses the DM harness (ports 2/3, /INT not connected). The ELF slot pins are for the PCB, or a pogo-pin fixture pressed onto an empty slot.',
        'Loader (SPEC 3.4): the RP2350 is a cosmac-loader bridge on its second USB serial port. GPIO 4/5 via U5 to /EF3 (clock) and /EF1 (data), Q via U3 to GPIO 6; cosmac-load --clock-ef 3 --data-ef 1. DMA loading: GPIO 44 via U5 to /DMA_IN (bus pin 12).',
    ]
    for i, n in enumerate(notes):
        out.append('<text x="20" y="%d" class="s">%s</text>' % (bottom + 20 + 18 * i, html.escape(n)))
    H = bottom + 20 + 18 * len(notes) + 10
    doc = ('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 %d %d" width="%d" height="%d" '
           'font-family="DejaVu Sans, Arial, sans-serif">\n<style>'
           '.b{fill:#fffdf6;stroke:#333;stroke-width:1.2}.w{stroke:#333;stroke-width:1.2}'
           '.t{font-size:15px;font-weight:bold}.r{font-size:12px;font-weight:bold}'
           '.s{font-size:10.5px;fill:#444}.p{font-size:11px}.n{font-size:11px;fill:#a03010;font-weight:bold}'
           '</style>\n<rect width="100%%" height="100%%" fill="#fff"/>\n%s\n</svg>\n') % (W, H, W, H, '\n'.join(out))
    with open(path, 'w') as f:
        f.write(doc)


if __name__ == '__main__':
    nets, errors = check()
    for e in errors:
        print('FAIL', e)
    if not errors:
        print('ok   bus card netlist: %d parts, %d nets, GPIO match pins.h, Elf II pins match the AVI schematic'
              % (len(PARTS), len(nets)))
    svg(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, 'buscard.svg'))
    sys.exit(1 if errors else 0)
