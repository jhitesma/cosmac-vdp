#!/usr/bin/env python3
"""COSMAC VDP bills of materials, generated from the two netlists.

Four BOMs:

- bom-tht.csv: the through-hole perfboard build (stage 1 video, wiring.py,
  plus the stage 2 bus card, buscard.py), with the Core2350B module in
  sockets. Upload it to DigiKey's BOM Manager or Mouser's BOM Tool: both
  match on "Manufacturer Part Number" and take "Quantity". Lines marked
  commodity can come from Tayda instead (its "Tayda search" column; Tayda
  sells by its own SKUs and blocks automated lookups, so none are listed).
- bom-strip.csv: stage 2 on a stripboard beside the stage 1 perfboard
  (busguide.py), the build in progress: only the stage 2 parts.
- pcb/bom.csv: the paused through-hole bring-up PCB.
- bom-pcb.csv: the assembled AVI Elf II card (pcb/elf2/card.py), in
  JLCPCB's columns (Comment, Designator, Footprint, LCSC Part #) plus the
  MPN for PCBWay. Parts fitted by hand (P1 is the edge fingers; J3, J4
  optional headers; the jumper shunts) are left to the last line or out.

Part numbers were checked live on 2026-12-04 (DigiKey product pages; the
JLCPCB parts library and LCSC). Stock moves: re-check before ordering.

Checks (exit 1 on failure): every part in both netlists is on the THT BOM
exactly once (or listed in NOT_ORDERED), and every buscard.py part is on the
Elf II card or listed in PCB_REPLACED.

Run: python3 bringup/bom.py [outdir] [--boards N]
  outdir defaults to bringup/; --boards scales the THT order quantities."""
import collections, csv, importlib.util, io, os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))


def load(name):
    spec = importlib.util.spec_from_file_location(name, os.path.join(HERE, name + '.py'))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def expand(refs):
    """'R11-R18 C1' -> ['R11', ..., 'R18', 'C1']"""
    out = []
    for tok in refs.split():
        m = re.fullmatch(r'([A-Z]+)(\d+)-[A-Z]*(\d+)', tok)
        if m:
            out += ['%s%d' % (m.group(1), i) for i in range(int(m.group(2)), int(m.group(3)) + 1)]
        else:
            out.append(tok)
    return out


# ---------------------------------------------------------------- THT build
# (refs, qty per board, spares per order, manufacturer, MPN, DigiKey PN,
#  description, Tayda search text or '' if not a commodity part)
# qty is per board; refs that aren't netlist parts (sockets, harness) are in
# parentheses and not counted against the netlists.
THT = [
    ('U2 U3', 2, 1, 'Texas Instruments', 'SN74LVC245AN', '296-8503-5-ND',
     '74LVC245A octal transceiver, DIP-20 (data and control in, 5 V tolerant, Ioff)', ''),
    ('U4', 1, 1, 'Texas Instruments', 'SN74AHCT245N', '296-1476-5-ND',
     '74AHCT245 octal transceiver, DIP-20 (data out at 5 V)', ''),
    ('U5', 1, 1, 'Texas Instruments', 'SN74LVC06AD', '296-1696-5-ND',
     '74LVC06A hex inverter, open drain, SOIC-14 (no DIP exists): solder to the adapter', ''),
    ('(U5 adapter)', 1, 1, 'Chip Quik', 'PA0003C', '315-PA0003C-ND',
     'SOIC-14 to DIP-14 adapter for U5 (pins from the 1x40 header)', ''),
    ('U6', 1, 0, 'Texas Instruments', 'SN74HC27N', '296-12896-5-ND',
     '74HC27 triple 3-input NOR, DIP-14 (74HCT27 also works)', '74HC27 or 74HCT27 DIP-14'),
    ('D1 D2', 2, 3, 'onsemi', '1N5817G', '1N5817GOS-ND',
     '1N5817 Schottky 1 A 20 V, DO-41', '1N5817 Schottky DO-41'),
    ('D3', 1, 4, 'Vishay', '1N4148-TAP', '1N4148-TAPCT-ND',
     '1N4148 signal diode, DO-35', '1N4148 DO-35'),
    ('R1-R8', 8, 2, 'Yageo', 'MFR-25FBF52-270R', 'MFR-25FBF52-270R-ND',
     '270 Ω 1% 1/4 W metal film (HSTX to HDMI)', '270R 1/4W metal film 1%'),
    ('R11-R18', 8, 2, 'Yageo', 'MFR-25FBF52-220R', 'MFR-25FBF52-220R-ND',
     '220 Ω 1% 1/4 W metal film (U4 to the bus)', '220R 1/4W metal film 1%'),
    ('R19', 1, 4, 'Yageo', 'MFR-25FBF52-2K2', 'MFR-25FBF52-2K2-ND',
     '2.2 kΩ 1% 1/4 W metal film (U4 /OE pull-up)', '2.2K 1/4W metal film 1%'),
    ('R20-R28', 9, 2, 'Yageo', 'MFR-25FBF52-10K', '10.0KXBK-ND',
     '10 kΩ 1% 1/4 W metal film (pull-ups; pull-downs on U5\'s inputs)', '10K 1/4W metal film 1%'),
    ('R29-R32', 4, 2, 'Yageo', 'MFR-25FBF52-100K', '100KXBK-ND',
     '100 kΩ 1% 1/4 W metal film (pull-downs on N0-N2, TPB)', '100K 1/4W metal film 1%'),
    ('C1-C6', 6, 4, 'TDK', 'FG18X7R1H104KNT06', '445-173265-1-ND',
     '100 nF 50 V X7R ceramic, radial, 2.5 mm', '100nF 50V ceramic radial'),
    ('C7', 1, 1, 'KEMET', 'ESK106M025AC3AA', '399-ESK106M025AC3AA-ND',
     '10 µF 25 V electrolytic, radial 5 mm, 2 mm pitch', '10uF 25V electrolytic radial'),
    ('(sockets U2 U3 U4)', 3, 0, 'Mill-Max', '110-43-320-41-001000', 'ED90036-ND',
     'DIP-20 socket 0.3 in, machined', '20 pin machine tooled IC socket'),
    ('(sockets U5 U6)', 2, 0, 'Mill-Max', '110-43-314-41-001000', 'ED90033-ND',
     'DIP-14 socket 0.3 in, machined (U5 adapter plugs in)', '14 pin machine tooled IC socket'),
    ('(socket U1)', 4, 0, 'Sullins', 'PPPC082LFBN-RC', 'S7111-ND',
     '2x8 female header 2.54 mm: the Core2350B\'s four 2x8 headers', '2x8 female header 2.54mm'),
    ('SW3', 1, 0, 'CTS', '206-3ST', 'CT2063ST-ND',
     '3-position DIP switch, through-hole', '3 position DIP switch'),
    ('SW1 SW2', 2, 1, 'Omron', 'B3F-1000', 'SW400-ND',
     '6x6 mm tactile switch (BOOTSEL, RESET)', '6x6mm tactile switch through-hole'),
    ('JP1-JP9 J5 J7', 1, 1, 'Sullins', 'PRPC040SAAN-RC', 'S1011EC-40-ND',
     '1x40 break-away male header 2.54 mm (jumpers, J5, J7, U5 adapter pins)', '1x40 male header 2.54mm'),
    ('(shunts JP1-JP9)', 9, 1, 'Sullins', 'QPC02SXGN-RC', 'S9337-ND',
     'Jumper shunt 2.54 mm', 'jumper cap 2.54mm'),
    ('J1', 1, 0, 'Würth Elektronik', '61202021621', '732-2096-ND',
     '2x10 shrouded box header 2.54 mm, vertical (SPEC J1)', '2x10 box header IDC 2.54mm'),
    ('J6', 1, 0, 'Adafruit', '4090', '1528-2873-ND',
     'USB-C breakout, 5.1 kΩ CC pull-downs fitted', ''),
    ('J2', 1, 0, 'Saiko Systems', 'BRK-HDMI-A', '3457-BRK-HDMI-A-ND',
     'HDMI type A receptacle breakout (check its pinout against wiring.svg)', ''),
    ('(perfboard)', 1, 0, 'Twin Industries', '8000-410', '438-1039-ND',
     'Perfboard 254 x 102 mm, plated holes, a pad per hole', 'perfboard 2.54mm plated through hole'),
    ('DM', 3, 0, 'Sullins', 'PRPC008DAAN-RC', '35-PRPC008DAAN-RC-ND',
     'Harness: 2x8 male header 2.54 mm for Elf II DM2-DM4', '2x8 male header 2.54mm'),
    ('(harness wires)', 1, 0, 'Adafruit', '266', '1528-1379-ND',
     'Harness: 40 female-female jumper wires, 150 mm (J1 to DM2-DM4)', 'female-female dupont jumper wires'),
]

# ---------------------------------------------------------------- bring-up PCB
# bringup/pcb/: the same circuit on a 2-layer through-hole board (netlist.py).
# One line per kind of part, for DigiKey, Mouser (matches the MPN) and Tayda.
# The last field says whether a parts drawer usually has it: 'common' lines
# are on the list for completeness; skip them if you have them.
# (refs, qty per board, spares, manufacturer, MPN, DigiKey PN, description,
#  Tayda search, stash)
BOARD = [
    ('U2 U3', 2, 1, 'Texas Instruments', 'SN74LVC245AN', '296-8503-5-ND',
     '74LVC245A octal transceiver, DIP-20 (data and control in, 5 V tolerant)', '', ''),
    ('U4', 1, 1, 'Texas Instruments', 'SN74AHCT245N', '296-1476-5-ND',
     '74AHCT245 octal transceiver, DIP-20 (data out at 5 V)', '', ''),
    ('U5', 1, 1, 'Texas Instruments', 'SN74LVC06AD', '296-1696-5-ND',
     '74LVC06A hex inverter, open drain, SOIC-14: solders straight to the board', '', ''),
    ('U6', 1, 0, 'Texas Instruments', 'SN74HC27N', '296-12896-5-ND',
     '74HC27 triple 3-input NOR, DIP-14 (74HCT27 also works)', '74HC27 or 74HCT27 DIP-14', 'common'),
    ('D1 D2', 2, 3, 'onsemi', '1N5817G', '1N5817GOS-ND',
     '1N5817 Schottky 1 A 20 V, DO-41', '1N5817 Schottky DO-41', 'common'),
    ('D3', 1, 4, 'Vishay', '1N4148-TAP', '1N4148-TAPCT-ND',
     '1N4148 signal diode, DO-35', '1N4148 DO-35', 'common'),
    ('R1-R8', 8, 2, 'Yageo', 'MFR-25FBF52-270R', 'MFR-25FBF52-270R-ND',
     '270 Ω 1% 1/4 W metal film (HSTX to HDMI)', '270R 1/4W metal film 1%', 'common'),
    ('R11-R18', 8, 2, 'Yageo', 'MFR-25FBF52-220R', 'MFR-25FBF52-220R-ND',
     '220 Ω 1% 1/4 W metal film (U4 to the bus)', '220R 1/4W metal film 1%', 'common'),
    ('R19', 1, 4, 'Yageo', 'MFR-25FBF52-2K2', 'MFR-25FBF52-2K2-ND',
     '2.2 kΩ 1% 1/4 W metal film (U4 /OE pull-up)', '2.2K 1/4W metal film 1%', 'common'),
    ('R20-R28', 9, 2, 'Yageo', 'MFR-25FBF52-10K', '10.0KXBK-ND',
     '10 kΩ 1% 1/4 W metal film (pull-ups; pull-downs on U5\'s inputs)', '10K 1/4W metal film 1%', 'common'),
    ('R29-R32', 4, 2, 'Yageo', 'MFR-25FBF52-100K', '100KXBK-ND',
     '100 kΩ 1% 1/4 W metal film (pull-downs on N0-N2, TPB)', '100K 1/4W metal film 1%', 'common'),
    ('C1-C6', 6, 4, 'TDK', 'FG18X7R1H104KNT06', '445-173265-1-ND',
     '100 nF 50 V X7R ceramic, radial, 2.5 mm', '100nF 50V ceramic radial', 'common'),
    ('C7', 1, 1, 'KEMET', 'ESK106M025AC3AA', '399-ESK106M025AC3AA-ND',
     '10 µF 25 V electrolytic, radial 5 mm, 2 mm pitch', '10uF 25V electrolytic radial', 'common'),
    ('(sockets U2 U3 U4)', 3, 0, 'Mill-Max', '110-43-320-41-001000', 'ED90036-ND',
     'DIP-20 socket 0.3 in (machined; a plain one is fine)', '20 pin IC socket', 'common'),
    ('(socket U6)', 1, 0, 'Mill-Max', '110-43-314-41-001000', 'ED90033-ND',
     'DIP-14 socket 0.3 in (machined; a plain one is fine)', '14 pin IC socket', 'common'),
    ('(socket U1)', 4, 0, 'Sullins', 'PPPC082LFBN-RC', 'S7111-ND',
     '2x8 female header 2.54 mm: the Core2350B\'s four 2x8 headers', '2x8 female header 2.54mm', 'common'),
    ('SW1 SW2', 2, 1, 'Omron', 'B3F-1000', 'SW400-ND',
     '6x6 mm tactile switch (BOOTSEL, RESET)', '6x6mm tactile switch through-hole', 'common'),
    ('SW3', 1, 0, 'CTS', '206-3ST', 'CT2063ST-ND',
     '3-position DIP switch, through-hole', '3 position DIP switch', 'common'),
    ('JP1-JP9 J3 J4 J5 J7', 1, 1, 'Sullins', 'PRPC040SAAN-RC', 'S1011EC-40-ND',
     '1x40 break-away male header 2.54 mm (30 pins: jumpers, J3, J4, J5, J7)', '1x40 male header 2.54mm', 'common'),
    ('(shunts JP1-JP9)', 9, 1, 'Sullins', 'QPC02SXGN-RC', 'S9337-ND',
     'Jumper shunt 2.54 mm', 'jumper cap 2.54mm', 'common'),
    ('J1', 1, 0, 'Würth Elektronik', '61202021621', '732-2096-ND',
     '2x10 shrouded box header 2.54 mm, vertical (SPEC J1)', '2x10 box header IDC 2.54mm', 'common'),
    ('J2', 1, 0, '', 'J-19P HDMI breakout', '',
     'HDMI type A female breakout, two rows of ten 2.54 mm pins (sold as "HDMI female to DIP 2.54 mm" or '
     '"J-19P"): the board takes this pin pattern, fitted connector side down', '', ''),
    ('J6', 1, 0, '', 'USB-C 6-pin breakout', '',
     'USB-C female breakout with D+ and D-, one row of six pins: CC2 D+ D- CC1 GND VBUS (check the order '
     'printed on it; CC1 and CC2 need 5.1 kΩ to GND on the breakout)', '', ''),
    ('DM', 3, 0, 'Sullins', 'PRPC008DAAN-RC', '35-PRPC008DAAN-RC-ND',
     'Harness: 2x8 male header 2.54 mm for Elf II DM2-DM4', '2x8 male header 2.54mm', 'common'),
    ('(harness wires)', 1, 0, 'Adafruit', '266', '1528-1379-ND',
     'Harness: 40 female-female jumper wires, 150 mm (J1 to DM2-DM4)', 'female-female dupont jumper wires', 'common'),
    ('(standoffs)', 4, 0, 'Keystone', '25510', '',
     'M3 x 10 mm nylon hex standoff, female-female, plus 4 M3 x 6 screws (optional feet)', 'M3 nylon standoff', 'common'),
]
BOARD_NOT_ORDERED = {'U1': 'the Waveshare Core2350B1, from Waveshare',
                     'J3': 'debug probe (optional)', 'J4': 'USB-serial adapter (optional)'}
BOARD_HEAD = ['Quantity', 'Manufacturer Part Number', 'Manufacturer', 'DigiKey Part Number',
              'Customer Reference', 'Description', 'Per board', 'Tayda search', 'In most parts drawers']

# Netlist parts that aren't bought: the module is on order separately; J3/J4
# are tools you plug in; ELF is the PCB's edge connector.
NOT_ORDERED = {
    'U1': 'Waveshare Core2350B1, ordered from Waveshare (not stocked at DigiKey or Mouser)',
    'J3': 'debug probe (optional): Raspberry Pi Debug Probe, or a Pico running debugprobe',
    'J4': '3.3 V USB-serial adapter (optional)',
    'ELF': 'Elf II slot: the PCB\'s edge fingers, not part of the perfboard build',
}

# ---------------------------------------------------------------- SMD PCB
# The assembled card is pcb/elf2/card.py: its parts carry their footprints,
# LCSC numbers and MPNs, so bom-pcb.csv is generated from it. Bus card parts
# that the card replaces:
PCB_REPLACED = {
    'U1': 'the RP2350B on the card',
    'J7': 'EF1, EF3, Q and DMA_IN are edge fingers',
    'J5': 'X23 is an edge finger',
    'DM': 'the card plugs into a slot',
    'ELF': 'the edge fingers, P1',
}


# ---------------------------------------------------------------- stripboard
# Stage 2 on a stripboard beside the stage 1 perfboard (busguide.py, bus.html):
# the chips and their parts on the stripboard, header P and SW3 on the
# perfboard, jumper wires between. Stage 1's parts (module, R1-R8, D1, SW1,
# SW2, the breakouts) are already built and not on it. Same columns as
# pcb/bom.csv; 'common' lines are the ones a parts drawer usually has.
STRIP = [
    ('U2 U3', 2, 1, 'Texas Instruments', 'SN74LVC245AN', '296-8503-5-ND',
     '74LVC245A octal transceiver, DIP-20 (data and control in, 5 V tolerant, Ioff)', '', ''),
    ('U4', 1, 1, 'Texas Instruments', 'SN74AHCT245N', '296-1476-5-ND',
     '74AHCT245 octal transceiver, DIP-20 (data out at 5 V)', '', ''),
    ('U5', 1, 1, 'Texas Instruments', 'SN74LVC06AD', '296-1696-5-ND',
     '74LVC06A hex inverter, open drain, SOIC-14 (no DIP exists): solder to the adapter', '', ''),
    ('(U5 adapter)', 1, 1, 'Chip Quik', 'PA0003C', '315-PA0003C-ND',
     'SOIC-14 to DIP-14 adapter for U5 (pins from the 1x40 header). The layout is for a 0.6 in wide '
     'adapter, rows 6 holes apart (the user\'s); for this 0.3 in one set ADAPTER_GAP = 3 in busguide.py', '', ''),
    ('U6', 1, 0, 'Texas Instruments', 'SN74HC27N', '296-12896-5-ND',
     '74HC27 triple 3-input NOR, DIP-14 (74HCT27 also works)', '74HC27 or 74HCT27 DIP-14', 'common'),
    ('D2', 1, 2, 'onsemi', '1N5817G', '1N5817GOS-ND',
     '1N5817 Schottky 1 A 20 V, DO-41 (bus 5 V to the module)', '1N5817 Schottky DO-41', 'common'),
    ('D3', 1, 4, 'Vishay', '1N4148-TAP', '1N4148-TAPCT-ND',
     '1N4148 signal diode, DO-35 (X23)', '1N4148 DO-35', 'common'),
    ('R11-R18', 8, 2, 'Yageo', 'MFR-25FBF52-220R', 'MFR-25FBF52-220R-ND',
     '220 Ω 1% 1/4 W metal film (U4 to the bus)', '220R 1/4W metal film 1%', 'common'),
    ('R19', 1, 4, 'Yageo', 'MFR-25FBF52-2K2', 'MFR-25FBF52-2K2-ND',
     '2.2 kΩ 1% 1/4 W metal film (U4 /OE pull-up)', '2.2K 1/4W metal film 1%', 'common'),
    ('R20-R28', 9, 2, 'Yageo', 'MFR-25FBF52-10K', '10.0KXBK-ND',
     '10 kΩ 1% 1/4 W metal film (pull-ups; pull-downs on U5\'s inputs)', '10K 1/4W metal film 1%', 'common'),
    ('R29-R32', 4, 2, 'Yageo', 'MFR-25FBF52-100K', '100KXBK-ND',
     '100 kΩ 1% 1/4 W metal film (pull-downs on N0-N2, TPB)', '100K 1/4W metal film 1%', 'common'),
    ('C1-C6', 6, 4, 'TDK', 'FG18X7R1H104KNT06', '445-173265-1-ND',
     '100 nF 50 V X7R ceramic, radial, 2.5 mm', '100nF 50V ceramic radial', 'common'),
    ('C7', 1, 1, 'KEMET', 'ESK106M025AC3AA', '399-ESK106M025AC3AA-ND',
     '10 µF 25 V electrolytic, radial 5 mm, 2 mm pitch', '10uF 25V electrolytic radial', 'common'),
    ('(sockets U2 U3 U4)', 3, 0, 'Mill-Max', '110-43-320-41-001000', 'ED90036-ND',
     'DIP-20 socket 0.3 in (machined; a plain one is fine)', '20 pin IC socket', 'common'),
    ('(socket U6)', 1, 0, 'Mill-Max', '110-43-314-41-001000', 'ED90033-ND',
     'DIP-14 socket 0.3 in (machined or plain)', '14 pin IC socket', 'common'),
    ('(socket U5)', 2, 0, '', '', '',
     '1x7 female header 2.54 mm, for square pins (Dupont-style): U5\'s adapter plugs in. A machined '
     'round-pin socket won\'t take the adapter\'s square header pins', '1x7 female header 2.54mm', 'common'),
    ('SW3', 1, 0, 'CTS', '206-3ST', 'CT2063ST-ND',
     '3-position DIP switch, through-hole (on the perfboard, by header P)', '3 position DIP switch', 'common'),
    ('J5 JP1-JP9 PWR', 3, 0, 'Sullins', 'PRPC040SAAN-RC', 'S1011EC-40-ND',
     '1x40 break-away male header 2.54 mm: about 106 pins (stripboard headers S, T, PWR, J5, the '
     'jumpers; header P on the perfboard; U5\'s adapter pins)', '1x40 male header 2.54mm', 'common'),
    ('(shunts JP1-JP9)', 9, 1, 'Sullins', 'QPC02SXGN-RC', 'S9337-ND',
     'Jumper shunt 2.54 mm', 'jumper cap 2.54mm', 'common'),
    ('(jumper wires)', 1, 1, 'Adafruit', '266', '1528-1379-ND',
     '40 female-female jumper wires, 150 mm: 36 between the boards and 2 for +5 V and GND '
     '(the stripboard plugs into an Elf II slot itself, so no harness)',
     'female-female dupont jumper wires', 'common'),
    ('(stripboard)', 1, 0, '', '', '',
     'Stripboard 2.54 mm, 41 strips x 34 holes, 1.6 mm: it is also the slot card (bus.html)', 'stripboard', 'common'),
    ('(link wire)', 1, 0, '', '', '',
     'Insulated hook-up wire for the 60 links, about 2 m: any insulated hook-up wire; thin (e.g. 30 AWG wire-wrap) is easiest where several links share a gap',
     '30AWG wire wrap wire', 'common'),
]
STRIP_NOT_ORDERED = {}


def check_strip():
    """Every part busguide places (and SW3) once; nothing else."""
    BG = load('busguide')
    want = set(BG.SB) | {'SW3'}
    errors, seen = [], set()
    for refs, *_ in STRIP:
        if refs.startswith('('):
            continue
        for r in expand(refs):
            if r in seen:
                errors.append('stripboard BOM lists %s twice' % r)
            seen.add(r)
    for r in sorted(want - seen):
        errors.append('stripboard part %s is not on bom-strip.csv' % r)
    for r in sorted(seen - want):
        errors.append('bom-strip.csv part %s is not in the stripboard build' % r)
    return errors


def rows_strip(boards):
    for refs, qty, spare, mfr, mpn, dk, desc, tayda, stash in STRIP:
        yield [qty * boards + spare, mpn, mfr, dk, refs.strip('()'), desc, qty, tayda,
               'yes' if stash else '']


CARD = os.path.join(HERE, '..', 'pcb', 'elf2', 'card.py')


def load_card():
    """The Elf II card's netlist, or None where it isn't in the tree (it lives
    on the elf2-card branch until that is merged)."""
    if not os.path.exists(CARD):
        return None
    spec = importlib.util.spec_from_file_location('card', CARD)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


THT_HEAD = ['Quantity', 'Manufacturer Part Number', 'Manufacturer', 'DigiKey Part Number',
            'Customer Reference', 'Description', 'Per board', 'Tayda search']
PCB_HEAD = ['Comment', 'Designator', 'Footprint', 'LCSC Part #', 'Manufacturer', 'MPN', 'Quantity']


def check(W, B):
    errors = []
    parts = set(B.PARTS) | set(W.PARTS)
    seen = {}
    for refs, *_ in THT:
        if refs.startswith('('):
            continue
        for r in expand(refs):
            if r in seen:
                errors.append('THT BOM lists %s twice' % r)
            seen[r] = True
    for r in sorted(parts):
        if r not in seen and r not in NOT_ORDERED:
            errors.append('netlist part %s is not on the THT BOM' % r)
    for r in seen:
        if r not in parts:
            errors.append('THT BOM part %s is in neither netlist' % r)
    card = load_card()
    for r in sorted(B.PARTS) if card else []:
        if r not in card.PARTS and r not in PCB_REPLACED:
            errors.append('bus card part %s is not on the Elf II card' % r)
    return errors


def load_board():
    spec = importlib.util.spec_from_file_location('netlist', os.path.join(HERE, 'pcb', 'netlist.py'))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def check_board(N):
    errors, seen = [], set()
    for refs, *_ in BOARD:
        if refs.startswith('('):
            continue
        for r in expand(refs):
            if r in seen:
                errors.append('board BOM lists %s twice' % r)
            seen.add(r)
    for r in sorted(N.PARTS):
        if r not in seen and r not in BOARD_NOT_ORDERED:
            errors.append('board part %s is not on bringup/pcb/bom.csv' % r)
    for r in seen - set(N.PARTS) - {'DM'}:
        errors.append('board BOM part %s is not on the board' % r)
    return errors


def rows_board(boards):
    for refs, qty, spare, mfr, mpn, dk, desc, tayda, stash in BOARD:
        yield [qty * boards + spare, mpn, mfr, dk, refs.strip('()'), desc, qty, tayda,
               'yes' if stash else '']


def rows_tht(boards):
    for refs, qty, spare, mfr, mpn, dk, desc, tayda in THT:
        cref = refs.strip('()')
        yield [qty * boards + spare, mpn, mfr, dk, cref, desc, qty, tayda]


def rows_pcb():
    """JLCPCB's columns, one line per part kind, hand-fitted parts left out."""
    card = load_card()
    groups = collections.OrderedDict()
    for ref, p in card.PARTS.items():
        if p['fitted']:
            groups.setdefault((p['value'], p['fp'], p['lcsc'], p['mfr'], p['mpn']), []).append(ref)
    key = lambda r: (re.match(r'[A-Z]+', r).group(), int(re.search(r'\d+', r).group()))
    for (value, fp, lcsc, mfr, mpn), refs in sorted(groups.items(), key=lambda g: key(min(g[1], key=key))):
        refs.sort(key=key)
        yield [value, ','.join(refs), fp.split(':')[1], lcsc, mfr, mpn, len(refs)]
    lcsc, mfr, mpn, n = card.SHUNTS
    yield ['jumper shunt (not placed: fit by hand)', '', '2.54 mm', lcsc, mfr, mpn, n]


def write(path, head, rows):
    buf = io.StringIO()
    w = csv.writer(buf, lineterminator='\n')
    w.writerow(head)
    w.writerows(rows)
    with open(path, 'w', encoding='utf-8') as f:
        f.write(buf.getvalue())


if __name__ == '__main__':
    args = sys.argv[1:]
    boards = 1
    if '--boards' in args:
        i = args.index('--boards')
        boards = int(args[i + 1])
        del args[i:i + 2]
    outdir = args[0] if args else HERE
    errors = check(load('wiring'), load('buscard')) + check_board(load_board()) + check_strip()
    for e in errors:
        print('FAIL', e)
    os.makedirs(outdir, exist_ok=True)
    write(os.path.join(outdir, 'bom-tht.csv'), THT_HEAD, rows_tht(boards))
    write(os.path.join(outdir, 'bom-strip.csv'), BOARD_HEAD, rows_strip(boards))
    if load_card():
        write(os.path.join(outdir, 'bom-pcb.csv'), PCB_HEAD, rows_pcb())
    os.makedirs(os.path.join(outdir, 'pcb'), exist_ok=True)
    write(os.path.join(outdir, 'pcb', 'bom.csv'), BOARD_HEAD, rows_board(boards))
    if not errors:
        print('ok   BOMs cover both netlists and the stripboard build%s: %d THT lines'
              % (' and the Elf II card' if load_card() else ' (no pcb/elf2/card.py here: bom-pcb.csv skipped)', len(THT)))
    sys.exit(1 if errors else 0)
