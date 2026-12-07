#!/usr/bin/env python3
"""Build checklist for the whole perfboard (stage 1 video + stage 2 bus card),
generated from the two netlists, wiring.py and buscard.py.

Every wire is one tick-off item. Steps follow a build order; a wire appears
in the step of whichever of its two ends is placed later, so each step only
wires to parts already on the board. GND, +3V3 and +5V_BUS are rails: each
pin on them is one item, "to the rail". The Elf II harness (DM2-DM4) runs
from the card's J1 header. The slot pins (ELF) are not part of the build.

Stage 1's +5V net is split as in buscard.py: USB VBUS (J6) feeds D1, and the
module and HDMI pin 18 sit on +5V_MOD.

Run: python3 bringup/checklist.py [out.html]  (default bringup/checklist.html)
Exit status 1 if the two netlists disagree about a pin."""
import collections, importlib.util, json, os, sys

HERE = os.path.dirname(os.path.abspath(__file__))


def load(name):
    spec = importlib.util.spec_from_file_location(name, os.path.join(HERE, name + '.py'))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


W, B = load('wiring'), load('buscard')
RAILS = ['GND', '+3V3', '+5V_BUS']
SILK = {'VBUS': 'VB', '3V3': '3V', 'GND': 'G', 'USBD_P': 'U+', 'USBD_N': 'U-', 'BOOTSEL': 'BS',
        'RUN': 'RU', 'SWCLK': 'SC', 'SWD': 'SD'}
DIP = {'U2': 20, 'U3': 20, 'U4': 20, 'U5': 14, 'U6': 14}
PART_NAMES = {'U2': '74LVC245A', 'U3': '74LVC245A', 'U4': '74AHCT245', 'U5': '74LVC06A', 'U6': '74HC27'}

STEPS = [
    ('module', 'Module and USB', 'Sockets for the Core2350B in its pin pattern, the USB breakout, BOOTSEL and RESET buttons, and D1.',
     ['U1', 'J6', 'D1', 'SW1', 'SW2']),
    ('video', 'HDMI', 'Keep these eight wires under 10 cm, each +/- pair side by side. The resistors sit at the module end.',
     ['R%d' % i for i in range(1, 9)] + ['J2']),
    ('debug', 'Debug headers (optional)', 'SWD for a debug probe, and a second serial console. Skip if you have neither.',
     ['J3', 'J4']),
    ('j1', 'Header J1 and bus power', 'The 2 × 10 header the harness plugs into, and the diode that feeds the module from the Elf.',
     ['J1', 'D2', 'C7', 'C6']),
    ('u2', 'U2, data in', '74LVC245A at 3.3 V. Bus D0-D7 in, module GPIO 20-27 out.', ['U2', 'C1']),
    ('u3', 'U3, control in', '74LVC245A at 3.3 V. N0-N2, MRD, TPB, /CLEAR, Q and host power (B8 on +5 V) in.', ['U3', 'C2', 'JP5', 'R22']),
    ('u4', 'U4, data out', '74AHCT245 at 5 V. Drives the bus only during the card\'s own INP cycles.',
     ['U4', 'C4', 'R19'] + ['R%d' % i for i in range(11, 19)]),
    ('u5', 'U5, open-drain outputs', '74LVC06A at 3.3 V. Enables U4, and pulls /INT, /FLAG and the loader\'s /EF3 and /EF1 low.',
     ['U5', 'C3', 'JP1', 'JP2', 'R20', 'JP3', 'R21', 'JP4'] + ['R%d' % i for i in range(23, 29)]),
    ('pd', 'Bus pull-downs', '100 kΩ from N0-N2 and TPB to GND, so they read 0 with the card out of its slot.',
     ['R%d' % i for i in range(29, 33)]),
    ('u6', 'U6, X23 decode', '74HC27 at 5 V. Port 4 decoded for the Elf II keypad and display; JP6 stays off with the DM harness.',
     ['U6', 'C5', 'D3', 'JP6', 'J5']),
    ('sw', 'Port switch', 'Three switches to GND. Closed = 1, S1 = bit 0; set 2 for ports 2 and 3.', ['SW3']),
    ('loader', 'Program loader', 'The RP2350 is the cosmac-loader bridge (second USB serial port). Its clock reaches /EF3 and its data /EF1 through JP7 and JP8; Q comes back through U3. JP9 and J7 pin 5 are for DMA loading: one more harness wire, to an empty slot\'s pin 12.',
     ['JP7', 'JP8', 'JP9', 'J7']),
    ('harness', 'Harness to the Elf II', 'Dupont wires or a pigtail from J1 (and J7 for the loader) to the main board\'s DM2-DM4 headers. Check pin 1 of each header on the silkscreen first.',
     ['DM']),
]


def merge():
    parts, errors = {}, []

    def add(ref, title, key, label, net):
        p = parts.setdefault(ref, {'title': title, 'pins': collections.OrderedDict()})
        if key in p['pins'] and p['pins'][key][1] != net:
            errors.append('%s %s: %s in one netlist, %s in the other' % (ref, key, p['pins'][key][1], net))
        p['pins'].setdefault(key, (label, net))

    for ref, (title, pins) in B.PARTS.items():
        if ref == 'ELF':
            continue
        for pin, label, net in pins:
            add(ref, title, label if ref == 'U1' else pin, label, net)
    for ref, (title, pins, _) in W.PARTS.items():
        for hdr, label, net in pins:
            key = label if ref == 'U1' or not hdr else hdr
            if net == '+5V':
                net = 'USB_VBUS' if ref == 'J6' else '+5V_MOD'
            add(ref, title, key, label, net)
    for i in range(1, 9):   # stage 1 resistor titles come from wiring.py's loop
        parts['R%d' % i]['title'] = '270 Ω, HSTX to HDMI'
    return parts, errors


def where(ref, key, label):
    """How a builder finds this pin."""
    if ref == 'U1':
        if key.startswith('GPIO'):
            return 'module pin %s' % key[4:], 'GPIO %s' % key[4:]
        return 'module %s' % SILK.get(key, key), key
    if ref == 'DM':
        return 'Elf %s pin %s' % tuple(key.split('-')), ''
    if ref in DIP or ref.startswith('J') or ref.startswith('SW'):
        return '%s pin %s' % (ref, key), '' if label == key else label
    if ref.startswith('D'):
        return '%s %s' % (ref, 'cathode (band)' if key == 'K' else 'anode'), ''
    if ref == 'C7':
        return 'C7 %s' % ('+' if key == '1' else '−'), ''
    return '%s end %s' % (ref, key), ''


def build():
    parts, errors = merge()
    for _, _, _, refs in STEPS:
        for r in refs:
            if r not in parts:
                errors.append('step part %s not in either netlist' % r)
    placed = [r for s in STEPS for r in s[3]]
    for r in parts:
        if r not in placed:
            errors.append('part %s is in no step' % r)
    step_of = {r: i for i, s in enumerate(STEPS) for r in s[3]}
    order = {r: n for n, r in enumerate(placed)}
    items = [[] for _ in STEPS]

    def end(ref, key):
        label = parts[ref]['pins'][key][0]
        text, sub = where(ref, key, label)
        return {'ref': ref, 'key': key, 'text': text, 'sub': sub}

    for i, (_, _, _, refs) in enumerate(STEPS):
        for r in refs:
            if r != 'DM':
                items[i].append({'id': 'place:' + r, 'kind': 'place', 'ref': r,
                                 'name': PART_NAMES.get(r, ''), 'title': parts[r]['title']})
    nets = collections.defaultdict(list)
    for r in placed:
        for key, (label, net) in parts[r]['pins'].items():
            nets[net].append((r, key))
    j1 = collections.defaultdict(list)   # harness wires start at J1, or J7 for the loader
    for hdr in ('J1', 'J7'):
        for key, (label, net) in parts[hdr]['pins'].items():
            if net not in j1 or j1[net][0][0] == hdr:
                j1[net].append((hdr, key))
    used = collections.Counter()
    for net, members in nets.items():
        board = [m for m in members if m[0] != 'DM']
        for r, key in members:
            if r == 'DM':   # harness wire from J1 (or J7), spreading over its pins on that net
                opts = j1[net]
                hdr, jk = opts[used[net] % len(opts)]
                used[net] += 1
                items[step_of['DM']].append({'id': 'w:%s.%s|DM.%s' % (hdr, jk, key), 'kind': 'wire', 'net': net,
                                             'a': end(hdr, jk), 'b': end('DM', key)})
        if net in RAILS:
            for r, key in board:
                items[step_of[r]].append({'id': 'r:%s.%s' % (r, key), 'kind': 'rail', 'net': net, 'a': end(r, key)})
            continue
        board.sort(key=lambda m: (order[m[0]], list(parts[m[0]]['pins']).index(m[1])))
        for (ra, ka), (rb, kb) in zip(board, board[1:]):
            items[step_of[rb]].append({'id': 'w:%s.%s|%s.%s' % (ra, ka, rb, kb), 'kind': 'wire', 'net': net,
                                       'a': end(ra, ka), 'b': end(rb, kb)})
    chips = {}
    for r, n in DIP.items():
        chips[r] = {'n': n, 'name': PART_NAMES[r],
                    'pins': {k: [lab, net] for k, (lab, net) in parts[r]['pins'].items()}}
    ids = [it['id'] for s in items for it in s]
    dup = [i for i, c in collections.Counter(ids).items() if c > 1]
    errors += ['duplicate item %s' % d for d in dup]
    steps = [{'id': s[0], 'title': s[1], 'note': s[2], 'items': items[i]} for i, s in enumerate(STEPS)]
    return {'steps': steps, 'chips': chips, 'rails': RAILS}, errors


if __name__ == '__main__':
    data, errors = build()
    for e in errors:
        print('FAIL', e)
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, 'checklist.html')
    tpl = open(os.path.join(HERE, 'checklist.in.html'), encoding='utf-8').read()
    blob = json.dumps(data, ensure_ascii=False, separators=(',', ':')).replace('<', '\\u003c')
    with open(out, 'w', encoding='utf-8') as f:
        f.write(tpl.replace('__DATA__', blob))
    if not errors:
        n = sum(len(s['items']) for s in data['steps'])
        print('ok   build checklist: %d steps, %d items, both netlists agree' % (len(data['steps']), n))
    sys.exit(1 if errors else 0)
