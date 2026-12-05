#!/usr/bin/env python3
"""Stage 1 HDMI wiring guide: the Core2350B and the HDMI breakout drawn pin for
pin, one tick-off item per wire, generated from wiring.py's netlist.

Pad maps (component side, as photographed):
- Core2350B: read from the silkscreen on Waveshare's product photo of the
  module (chip up, FPC connector top right), checked against the pin count of
  Waveshare's pin-definition diagram (48 GPIO, 6 GND, 10 power/system pads).
- HDMI breakout ("J-19P", seller's picture): two rows of ten holes, the
  connector below. Top row 18, 16 .. 2 and an unlabelled hole above pin 1,
  which the seller's schematic calls 20 "EH" (the shell); bottom row 19 .. 1.
  Pin names are the HDMI type A pinout.

Run: python3 bringup/hdmiguide.py [out.html]  (default bringup/hdmi.html)
Exit status 1 if a netlist pin is missing from a pad map."""
import importlib.util, json, os, sys

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location('wiring', os.path.join(HERE, 'wiring.py'))
W = importlib.util.module_from_spec(spec)
spec.loader.exec_module(W)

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
MODULE_GND = (9, 0)   # the G pad nearest the HSTX pins: the module's tie to the GND rail
SILK = {'VBUS': 'VB', 'GND': 'G'}
PAIRS = {'CK': 'Clock pair', 'D0': 'Data 0 pair', 'D1': 'Data 1 pair', 'D2': 'Data 2 pair'}


def find(grid, label):
    hits = [(r, c) for r, row in enumerate(grid) for c, v in enumerate(row) if v == label]
    if len(hits) != 1:
        sys.exit('pad %r found %d times' % (label, len(hits)))
    return list(hits[0])


def build():
    u1 = {net: label for _, label, net in W.PARTS['U1'][1]}
    j2 = {net: [] for _, _, net in W.PARTS['J2'][1]}
    for pin, _, net in W.PARTS['J2'][1]:
        j2[net].append(pin)
    items = [{'id': 'gnd-mod', 'group': 'Ground', 'core': list(MODULE_GND), 'rail': 1,
              'sig': 'GND', 'lane': 'g',
              'note': 'Any G pad works; this one sits next to the HSTX pins.'}]
    for pin in j2['GND']:
        items.append({'id': 'gnd-' + pin, 'group': 'Ground', 'hdmi': find(HDMI, pin), 'rail': 1,
                      'sig': HDMI_NAMES[pin], 'lane': 'g'})
    for pin in j2['+5V']:
        items.append({'id': 'pwr-' + pin, 'group': 'Power', 'core': find(CORE, SILK[u1['+5V']]),
                      'hdmi': find(HDMI, pin), 'sig': '+5 V', 'lane': 'p',
                      'note': 'Lets the monitor see a source; no resistor.'})
    order = ['TMDS_CKP', 'TMDS_CKN', 'TMDS_D0P', 'TMDS_D0N', 'TMDS_D1P', 'TMDS_D1N', 'TMDS_D2P', 'TMDS_D2N']
    sigs = []
    for i in range(1, 9):
        ref = 'R%d' % i
        hstx, tmds = W.PARTS[ref][1][0][2], W.PARTS[ref][1][1][2]
        gpio = u1[hstx].replace('GPIO', '')
        pin = j2[tmds][0]
        sigs.append((order.index(tmds), {
            'id': 'sig-gp' + gpio, 'group': PAIRS[tmds[5:7]], 'pair': tmds[5:7].lower(), 'core': find(CORE, gpio), 'hdmi': find(HDMI, pin),
            'via': ref, 'sig': HDMI_NAMES[pin].replace('TMDS ', ''), 'lane': tmds[5:7].lower(),
            'note': hstx.replace('HSTX', 'HSTX output ')}))
    sigs = [s for _, s in sorted(sigs)]
    for a, b in zip(sigs[0::2], sigs[1::2]):   # + and - of one pair: matched length
        a['partner'], b['partner'] = b['id'], a['id']
    items += sigs
    nc = [p for p in W.NOT_CONNECTED['J2'].replace(',', ' ').split() if p.isdigit()] + ['20']
    return {'core': CORE, 'coreNames': CORE_NAMES, 'hdmi': HDMI, 'hdmiNames': HDMI_NAMES,
            'items': items, 'nc': nc}


def main():
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, 'hdmi.html')
    blob = json.dumps(build(), separators=(',', ':')).replace('<', '\\u003c')
    tpl = open(os.path.join(HERE, 'hdmiguide.in.html'), encoding='utf-8').read()
    with open(out, 'w', encoding='utf-8', newline='\n') as f:
        f.write(tpl.replace('__DATA__', blob))


if __name__ == '__main__':
    main()
