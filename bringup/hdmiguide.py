#!/usr/bin/env python3
"""Stage 1 wiring guide: the Core2350B, the HDMI breakout and the USB-C
breakout drawn hole for hole on a 2.54 mm grid, one tick-off item per wire,
generated from the netlists (wiring.py; D1 from buscard.py, as the whole
perfboard is built in checklist.py).

The page places the boards like the real perfboard: the module can be turned,
each breakout sits on a side of it, face up or face down, and the whole
thing can be seen from above or from the wiring side.

Pad maps (component side, as photographed):
- Core2350B: read from the silkscreen on Waveshare's product photo of the
  module (chip up, FPC connector top right), checked against the pin count of
  Waveshare's pin-definition diagram (48 GPIO, 6 GND, 10 power/system pads).
- HDMI breakout ("J-19P", seller's picture): two rows of ten holes, the
  connector below. Top row 18, 16 .. 2 and an unlabelled hole above pin 1,
  which the seller's schematic calls 20 "EH" (the shell); bottom row 19 .. 1.
  Pin names are the HDMI type A pinout.
- USB-C breakout (seller's picture): one row of six holes below the
  connector: CC2, D+, D-, CC1, GND, VBUS.

Run: python3 bringup/hdmiguide.py [out.html]  (default bringup/hdmi.html)
Exit status 1 if a netlist pin is missing from a pad map."""
import importlib.util, json, os, sys

HERE = os.path.dirname(os.path.abspath(__file__))


def load(name):
    spec = importlib.util.spec_from_file_location(name, os.path.join(HERE, name + '.py'))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


W, BC = load('wiring'), load('buscard')

_ = None
CORE = [  # 10 x 10 pads, row 0 at the top; None = no pad
    ['G', '0', 'VB', '3E', 'RU', 'U+', 'U-', 'BS', '47', 'G'],
    ['2', '1', '3V', 'G', 'AV', 'SC', 'G', 'SD', '46', '45'],
    ['4', '3', _, _, _, _, _, _, '43', '44'],
    ['6', '5', _, _, _, _, _, _, '41', '42'],
    ['8', '7', _, _, _, _, _, _, '39', '40'],
    ['10', '9', _, _, _, _, _, _, '37', '38'],
    ['12', '11', _, _, _, _, _, _, '35', '36'],
    ['14', '13', _, _, _, _, _, _, '33', '34'],
    ['15', '16', '18', '20', '22', '24', '26', '28', '31', '32'],
    ['G', '17', '19', '21', '23', '25', '27', '29', '30', 'G'],
]
CORE_NAMES = {'G': 'GND', 'VB': 'VBUS (5 V)', '3V': '3V3 out', '3E': '3V3_EN', 'RU': 'RUN',
              'U+': 'USB D+', 'U-': 'USB D-', 'BS': 'BOOTSEL', 'AV': 'ADC_VREF',
              'SC': 'SWCLK', 'SD': 'SWDIO'}
HDMI = [['18', '16', '14', '12', '10', '8', '6', '4', '2', '20'],
        ['19', '17', '15', '13', '11', '9', '7', '5', '3', '1']]
HDMI_NAMES = {'1': 'TMDS D2+', '2': 'D2 shield', '3': 'TMDS D2-', '4': 'TMDS D1+', '5': 'D1 shield',
              '6': 'TMDS D1-', '7': 'TMDS D0+', '8': 'D0 shield', '9': 'TMDS D0-', '10': 'TMDS CK+',
              '11': 'CK shield', '12': 'TMDS CK-', '13': 'CEC', '14': 'reserved', '15': 'SCL (DDC)',
              '16': 'SDA (DDC)', '17': 'DDC/CEC GND', '18': '+5 V', '19': 'Hot plug detect',
              '20': 'shell (EH)'}
USB = ['CC2', 'D+', 'D-', 'CC1', 'GND', 'VBUS']
USB_NAMES = {'CC2': 'CC2', 'D+': 'D+', 'D-': 'D-', 'CC1': 'CC1', 'GND': 'GND', 'VBUS': 'VBUS (5 V in)'}
SILK = {'VBUS': 'VB', 'GND': 'G', 'USBD_P': 'U+', 'USBD_N': 'U-'}
PAIRS = {'CK': 'Clock pair', 'D0': 'Data 0 pair', 'D1': 'Data 1 pair', 'D2': 'Data 2 pair'}

# Board drawings, component side, in units of the 2.54 mm pitch; pads at integer
# positions. 'out' points from the board's pins towards its connector, the
# edge that faces away from the module.
BOARDS = {
    'core': {'name': 'Core2350B', 'outline': [-0.6, -0.6, 9.6, 9.6],
             'pads': [{'l': v, 'x': c, 'y': r} for r, row in enumerate(CORE) for c, v in enumerate(row) if v],
             'deco': [{'k': 'chip', 'r': [1.7, 3.1, 5.8, 7.3], 't': 'RP2350B'},
                      {'k': 'fpc', 'r': [5.6, 1.4, 7.7, 2.9]}]},
    'hdmi': {'name': 'HDMI breakout', 'outline': [-2.4, -1.3, 10.6, 9.2], 'out': [0, 1],
             'pads': [{'l': v, 'x': c, 'y': r} for r, row in enumerate(HDMI) for c, v in enumerate(row)],
             'deco': [{'k': 'conn', 'r': [1.4, 5.6, 7.8, 10.4], 't': 'HDMI'},
                      {'k': 'hole', 'c': [-0.5, 8.0, 0.6]}, {'k': 'hole', 'c': [9.7, 8.0, 0.6]},
                      {'k': 'box', 'r': [-0.7, -0.7, 9.7, 1.7]}]},
    'usb': {'name': 'USB-C breakout', 'outline': [-1.85, -4.55, 6.8, 0.45], 'out': [0, -1],
            'pads': [{'l': v, 'x': i, 'y': 0} for i, v in enumerate(USB)],
            'deco': [{'k': 'conn', 'r': [0.7, -5.25, 4.3, -2.0], 't': 'USB-C'},
                     {'k': 'hole', 'c': [-0.85, -3.6, 0.65]}, {'k': 'hole', 'c': [5.85, -3.6, 0.65]}]},
}


def find(grid, label):
    hits = [(r, c) for r, row in enumerate(grid) for c, v in enumerate(row) if v == label]
    if len(hits) != 1:
        sys.exit('pad %r found %d times' % (label, len(hits)))
    return hits[0]


def build():
    u1 = {net: label for _, label, net in W.PARTS['U1'][1]}
    j2 = {}
    for pin, _, net in W.PARTS['J2'][1]:
        j2.setdefault(net, []).append(pin)
    j6 = {label: net for _, label, net in W.PARTS['J6'][1]}
    d1 = {pin: net for pin, _, net in BC.PARTS['D1'][1]}
    assert BC.PARTS['J6'][1][0][2] == d1['A'] == 'USB_VBUS', 'D1 anode is not on the USB VBUS'
    for name in ('D+', 'D-', 'GND', 'VBUS'):
        assert name in j6, 'wiring.py J6 has no %s' % name
    for label in ('12', 'VB', 'U+', 'U-', 'G'):
        assert any(label in row for row in CORE)

    core = lambda label: {'b': 'core', 'l': label}
    hdmi = lambda pin: {'b': 'hdmi', 'l': pin}
    usb = lambda pin: {'b': 'usb', 'l': pin}
    items = []
    # grounds: the five breakout pins chained along the header, then one wire to the module
    gnd = sorted(j2['GND'], key=lambda p: -find(HDMI, p)[1])
    for a, b in zip(gnd, gnd[1:]):
        items.append({'id': 'gnd-%s-%s' % (a, b), 'group': 'Ground', 'a': hdmi(a), 'b': hdmi(b), 'lane': 'g',
                      'sig': 'GND', 'note': 'A short bare link between two ground pins of the breakout.'})
    items.append({'id': 'gnd-hdmi', 'group': 'Ground', 'a': core('G'), 'b': hdmi(gnd[-1]), 'lane': 'g',
                  'sig': 'GND', 'note': 'Any G pad of the module will do; the page picks the nearest.'})
    assert j6['GND'] == 'GND'
    items.append({'id': 'gnd-usb', 'group': 'Ground', 'a': core('G'), 'b': usb('GND'), 'lane': 'g', 'sig': 'GND',
                  'note': 'Any G pad of the module will do; the page picks the nearest.'})
    # power: USB VBUS through D1 to the module, module VBUS to HDMI pin 18
    items.append({'id': 'pwr-usb', 'group': 'Power', 'a': core(SILK[u1['+5V']]), 'b': usb('VBUS'), 'lane': 'p',
                  'via': 'D1', 'vianote': '1N5817, band (cathode) towards the module', 'sig': '+5 V',
                  'note': 'D1 is on the whole perfboard (checklist.py): it stops the Elf\'s 5 V (through D2, '
                          'stage 2) from feeding back into the USB port.'})
    for pin in j2['+5V']:
        items.append({'id': 'pwr-hdmi', 'group': 'Power', 'a': core(SILK[u1['+5V']]), 'b': hdmi(pin), 'lane': 'p',
                      'sig': '+5 V', 'note': 'Lets the monitor see a source; no resistor.'})
    # USB data
    for name, net in (('D+', 'USB_DP'), ('D-', 'USB_DN')):
        assert j6[name] == net
        items.append({'id': 'usb-' + ('p' if name == 'D+' else 'n'), 'group': 'USB', 'a': core(SILK[u1[net]]),
                      'b': usb(name), 'lane': 'u', 'sig': 'USB ' + name, 'pair': 'u',
                      'note': 'Full-speed USB: short and side by side is plenty.'})
    items[-2]['partner'], items[-1]['partner'] = items[-1]['id'], items[-2]['id']
    # buttons: each pulls a module pad to G (no adapter board, so no buttons on the module)
    for ref, pad, net, what in (('SW1', 'BS', 'BOOTSEL', 'BOOTSEL'), ('SW2', 'RU', 'RUN', 'RESET')):
        assert [n for _, _, n in W.PARTS[ref][1]] == [net, 'GND'], ref
        items.append({'id': 'btn-' + ref.lower(), 'group': 'Buttons', 'a': core(pad), 'b': core('G'), 'lane': 'b',
                      'via': ref, 'vianote': what + ' pushbutton: one side to the pad, the other to G',
                      'sig': what, 'note': 'Load firmware: hold BOOTSEL, press and release RESET, release BOOTSEL; '
                      'the module appears as a USB drive (RP2350). Without the buttons, a wire from BS to G while '
                      'plugging in USB does the same.' if ref == 'SW1' else 'Pulls RUN low: resets the RP2350.'})
    # video: GPIO -> resistor -> HDMI, in pairs
    order = ['TMDS_CKP', 'TMDS_CKN', 'TMDS_D0P', 'TMDS_D0N', 'TMDS_D1P', 'TMDS_D1N', 'TMDS_D2P', 'TMDS_D2N']
    sigs = []
    for i in range(1, 9):
        ref = 'R%d' % i
        hstx, tmds = W.PARTS[ref][1][0][2], W.PARTS[ref][1][1][2]
        gpio = u1[hstx].replace('GPIO', '')
        pin = j2[tmds][0]
        sigs.append((order.index(tmds), {
            'id': 'sig-gp' + gpio, 'group': PAIRS[tmds[5:7]], 'pair': tmds[5:7].lower(),
            'a': core(gpio), 'b': hdmi(pin), 'via': ref, 'vianote': '270 Ω, at the module end',
            'sig': HDMI_NAMES[pin].replace('TMDS ', ''), 'lane': tmds[5:7].lower(),
            'note': hstx.replace('HSTX', 'HSTX output ')}))
    sigs = [s for _, s in sorted(sigs)]
    for a, b in zip(sigs[0::2], sigs[1::2]):
        a['partner'], b['partner'] = b['id'], a['id']
    items += sigs
    for it in items:   # every end must be a pad of its board
        for end in (it['a'], it['b']):
            assert any(p['l'] == end['l'] for p in BOARDS[end['b']]['pads']), end
    nc = [p for p in W.NOT_CONNECTED['J2'].replace(',', ' ').split() if p.isdigit()] + ['20']
    return {'boards': BOARDS, 'coreNames': CORE_NAMES, 'hdmiNames': HDMI_NAMES, 'usbNames': USB_NAMES,
            'items': items, 'nc': nc}


def main():
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, 'hdmi.html')
    blob = json.dumps(build(), separators=(',', ':'), ensure_ascii=False).replace('<', '\\u003c')
    tpl = open(os.path.join(HERE, 'hdmiguide.in.html'), encoding='utf-8').read()
    with open(out, 'w', encoding='utf-8', newline='\n') as f:
        f.write(tpl.replace('__DATA__', blob))


if __name__ == '__main__':
    main()
