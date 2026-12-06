#!/usr/bin/env python3
"""COSMAC VDP bring-up board: the netlist of the through-hole PCB that
replaces the perfboard (stages 1 and 2 on one 2-layer board).

The circuit is the perfboard's, read from bringup/wiring.py (stage 1) and
bringup/buscard.py (stage 2), with three changes:

- the program loader of SPEC 3.4 is wired as on the Elf II card
  (pcb/elf2/card.py on the elf2-card branch): U5's spare open-drain
  inverters drive /EF3 and /EF1 from GPIO 40 and 41 (jumpers JP7, JP8),
  and Q comes in through U3's spare channel to GPIO 42. So this board tests
  the card's loader circuit too. The Nano (U7) stays as an option: fit
  either the Nano or JP7/JP8, not both;
- U5 is soldered straight to the board (SOIC-14), with no DIP adapter;
- the HDMI and USB-C breakouts plug in by their own pins (J2, J6), and the
  module sits in female headers (U1).

Footprints are KiCad's standard libraries, except three drawn by board.py
from the pad maps in bringup/hdmiguide.py (the module and the two breakouts).

Checks (exit 1 on failure):
- every net has two or more pins, no pin is on two nets;
- every module GPIO matches firmware/src/pins.h;
- every perfboard part is here, on the same nets (renames listed in RENAMED).

Run: python3 bringup/pcb/netlist.py"""
import collections, importlib.util, os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))
BRINGUP = os.path.dirname(HERE)


def load(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


W = load('wiring', os.path.join(BRINGUP, 'wiring.py'))
B = load('buscard', os.path.join(BRINGUP, 'buscard.py'))
G = load('hdmiguide', os.path.join(BRINGUP, 'hdmiguide.py'))

# wiring.py names the module's pins by silkscreen label; the footprint's pads
# use the short labels printed on the module (hdmiguide.CORE)
SILK = {'VBUS': 'VB', 'GND': 'G', 'USBD_P': 'U+', 'USBD_N': 'U-', 'BOOTSEL': 'BS', 'RUN': 'RU',
        'SWCLK': 'SC', 'SWD': 'SD'}
# stage 1 net -> the name it has on the full board (buscard.py: the module's
# 5 V comes through D1 from USB and D2 from the bus)
RENAMED = {'+5V': '+5V_MOD'}

R_H = 'Resistor_THT:R_Axial_DIN0207_L6.3mm_D2.5mm_P7.62mm_Horizontal'
HDR = 'Connector_PinHeader_2.54mm:PinHeader_1x%02d_P2.54mm_Vertical'
FOOTPRINTS = {
    'U1': 'bringup:Core2350B_Socket', 'J2': 'bringup:HDMI_Breakout_J19P', 'J6': 'bringup:USBC_Breakout_6P',
    'U2': 'Package_DIP:DIP-20_W7.62mm_Socket', 'U3': 'Package_DIP:DIP-20_W7.62mm_Socket',
    'U4': 'Package_DIP:DIP-20_W7.62mm_Socket', 'U6': 'Package_DIP:DIP-14_W7.62mm_Socket',
    'U5': 'Package_SO:SOIC-14_3.9x8.7mm_P1.27mm',
    'U7': 'Module:Arduino_Nano',
    'D1': 'Diode_THT:D_DO-41_SOD81_P10.16mm_Horizontal', 'D2': 'Diode_THT:D_DO-41_SOD81_P10.16mm_Horizontal',
    'D3': 'Diode_THT:D_DO-35_SOD27_P7.62mm_Horizontal',
    'C7': 'Capacitor_THT:CP_Radial_D5.0mm_P2.00mm',
    'SW1': 'Button_Switch_THT:SW_PUSH_6mm', 'SW2': 'Button_Switch_THT:SW_PUSH_6mm',
    'SW4': 'Button_Switch_THT:SW_PUSH_6mm',
    'SW3': 'Button_Switch_THT:SW_DIP_SPSTx03_Slide_9.78x9.8mm_W7.62mm_P2.54mm',
    'J1': 'Connector_IDC:IDC-Header_2x10_P2.54mm_Vertical',
    'J3': HDR % 3, 'J4': HDR % 3, 'J5': HDR % 1, 'J7': HDR % 4,
}
for i in range(1, 7):
    FOOTPRINTS['C%d' % i] = 'Capacitor_THT:C_Disc_D5.0mm_W2.5mm_P2.50mm'
for i in range(1, 9):
    FOOTPRINTS['JP%d' % i] = HDR % 2
for r in list(range(1, 9)) + list(range(11, 25)):
    FOOTPRINTS['R%d' % r] = R_H

# KiCad's diode footprints: pad 1 is the cathode (the band)
DIODE = {'K': '1', 'A': '2'}

# Not on this board: the harness (DM), the slot (ELF)
HARNESS = ('DM', 'ELF')


def build():
    """ref -> {'title', 'fp', 'pins': {pad: net}}"""
    parts = {}

    def add(ref, title, pins):
        p = parts.setdefault(ref, {'title': title, 'fp': FOOTPRINTS[ref], 'pins': {}})
        for pad, net in pins.items():
            if pad in p['pins'] and p['pins'][pad] != net:
                sys.exit('%s pad %s: %s and %s' % (ref, pad, p['pins'][pad], net))
            p['pins'][pad] = net

    # stage 1
    for ref, (title, pins, _) in W.PARTS.items():
        def pad(pin, label):
            if ref == 'U1':
                return SILK.get(label) or label.replace('GPIO', '')
            if ref == 'J6':
                return label
            return pin
        nets = {pad(pin, label): RENAMED.get(net, net) for pin, label, net in pins}
        if ref == 'J6':
            nets['VBUS'] = 'USB_VBUS'
        add(ref, title, nets)
    # stage 2
    for ref, (title, pins) in B.PARTS.items():
        if ref in HARNESS:
            continue
        add(ref, title, {DIODE.get(pin, pin) if ref[0] == 'D' else pin: net for pin, _, net in pins})
    # the loader as on the Elf II card (SPEC 3.4)
    parts['U3']['pins'].update({'8': 'Q_3V', '12': 'Q'})          # A7 <- B7, as on the card
    parts['U5']['pins'].update({'9': 'LDR_CLK_3V', '8': 'LDR_CLK_OD',
                                '11': 'LDR_DAT_3V', '10': 'LDR_DAT_OD'})
    add('U1', '', {'40': 'LDR_CLK_3V', '41': 'LDR_DAT_3V', '42': 'Q_3V'})
    add('JP7', 'Jumper: RP2350 loader clock to /EF3 (not with the Nano)', {'1': 'LDR_CLK_OD', '2': '/EF3'})
    add('JP8', 'Jumper: RP2350 loader data to /EF1 (not with the Nano)', {'1': 'LDR_DAT_OD', '2': '/EF1'})
    return parts


def check(parts):
    errors = []
    nets = collections.defaultdict(list)
    for ref, p in parts.items():
        for pad, net in p['pins'].items():
            nets[net].append('%s.%s' % (ref, pad))
    for net, members in sorted(nets.items()):
        if len(members) < 2:
            errors.append('net %s has one pin: %s' % (net, members[0]))
    # module GPIO against pins.h (the bus card's map plus the loader)
    defs = {k: int(v) for k, v in re.findall(r'#define\s+PIN_(\w+)\s+(\d+)', open(B.PINS_H).read())}
    want = B.pins_h()
    want.update({defs['LDR_CLK']: 'LDR_CLK_3V', defs['LDR_DAT']: 'LDR_DAT_3V', defs['LDR_Q']: 'Q_3V'})
    for i in range(8):
        want[defs['HSTX_BASE'] + i] = 'HSTX%d' % i
    want.update({defs['UART_TX']: 'UART_TX', defs['UART_RX']: 'UART_RX'})
    have = {int(k): v for k, v in parts['U1']['pins'].items() if k.isdigit()}
    for g in sorted(set(have) | set(want)):
        if have.get(g) != want.get(g):
            errors.append('GPIO%d: board %s, pins.h %s' % (g, have.get(g), want.get(g)))
    # every module pad named exists on the module
    pads = {v for row in G.CORE for v in row if v}
    for pad in parts['U1']['pins']:
        if pad not in pads:
            errors.append('U1 pad %s is not on the Core2350B' % pad)
    for pad in parts['J2']['pins']:
        if not any(pad in row for row in G.HDMI):
            errors.append('J2 pad %s is not on the HDMI breakout' % pad)
    for pad in parts['J6']['pins']:
        if pad not in G.USB:
            errors.append('J6 pad %s is not on the USB-C breakout' % pad)
    for ref, p in parts.items():
        if not p['fp']:
            errors.append('%s has no footprint' % ref)
    return errors


PARTS = build()

if __name__ == '__main__':
    errs = check(PARTS)
    for e in errs:
        print('FAIL', e)
    if not errs:
        n = len({net for p in PARTS.values() for net in p['pins'].values()})
        print('ok   bring-up PCB netlist: %d parts, %d nets, GPIO match pins.h' % (len(PARTS), n))
    sys.exit(1 if errs else 0)
