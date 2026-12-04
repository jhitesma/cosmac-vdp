#!/usr/bin/env python3
"""COSMAC VDP AVI Elf II card: create the KiCad board from card.py's netlist.

Builds cosmac-vdp-elf2.kicad_pcb: the 4-layer outline (177.8 x 65 mm plus
the edge tab), every footprint with its nets and linked to its schematic
symbol, the first placement, the plane zones, and a keep-out on the tab.
It doesn't route.

This makes the starting board only. Once layout work begins, the
.kicad_pcb is the source for placement and routing; schematic changes reach
it through KiCad's "Update PCB from Schematic". So it refuses to overwrite
an existing board unless given --force.

Run with KiCad's Python (pcbnew):  python3 pcb/elf2/board.py [--force] [--out PATH]
    [--unplace | --place-from ROUTED.kicad_pcb]"""
import importlib.util, math, os, sys

import pcbnew

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location('card', os.path.join(HERE, 'card.py'))
card = importlib.util.module_from_spec(spec)
spec.loader.exec_module(card)
card.fill_u1()

FPDIR = os.environ.get('KICAD_FOOTPRINT_DIR', '/usr/share/kicad/footprints')
OUT = os.path.join(HERE, card.NAME + '.kicad_pcb')
if '--out' in sys.argv:
    OUT = sys.argv[sys.argv.index('--out') + 1]
# Placed for a reason (the slot, the case, the user, the reference board):
# locked, so neither a router nor a placer moves them.
FIXED = (['P1', 'J1', 'J2', 'J6', 'SW1', 'SW2', 'SW3', 'D4', 'J3', 'J4'] + ['JP%d' % i for i in range(1, 9)])

# Card outline (mm), origin top-left of the card, y down. The shoulder (the
# card's bottom edge beside the tab) is y = H; the tab hangs below it.
W, H = 177.8, 65.0
TAB_X0 = 33.401                       # tab's left end, as on the AVI cards
TAB_X1 = TAB_X0 + card.TAB_W
OX, OY = 40.0, 40.0                   # where the card sits on KiCad's page

# ref -> (x, y, rotation in degrees, back side?)  (card coordinates)
PLACE = {
    'P1': (TAB_X0 + card.TAB_W / 2, H, 0),
    # right end: video and USB at the edge, the RP2350B with HSTX facing them
    'J2': (W - 7.9, 18, 90), 'J6': (W - 3.65, 42, 90),
    'U8': (160.5, 13.5, 90), 'U9': (160.5, 22.5, 90),
    'U1': (138, 28, 180),
    'Y1': (138, 13, 0), 'R34': (143, 13, 90), 'C20': (134, 13, 90), 'C21': (143, 16.5, 0),
    'L1': (134, 39.5, 0), 'R35': (139, 39.5, 90), 'C22': (131, 37, 90), 'C23': (131, 41, 90), 'C24': (141.5, 39.5, 90),
    'U12': (127, 46, 0), 'C38': (127, 41, 0), 'U13': (131, 46.5, 0), 'R33': (126, 46.5, 90), 'C39': (131, 41.6, 0),
    'U10': (165, 42, 90), 'R25': (168.5, 34, 0), 'R26': (168.5, 50, 0), 'R27': (158, 40.5, 0), 'R28': (158, 43.5, 0),
    'U11': (160, 55, 0), 'C40': (155, 55, 90), 'C41': (165, 55, 90), 'C42': (152, 33, 90),
    'D1': (169, 59, 0), 'D2': (150, 60, 180), 'C7': (144, 60, 90),
    'SW1': (150, 5, 0), 'R29': (146, 9.5, 90), 'SW2': (158, 5, 0), 'R30': (162.5, 9.5, 90),
    'D4': (165, 4, 180), 'R31': (165, 7, 0),
    'J3': (122, 4, 90), 'J4': (112, 4, 90),
    # bus logic above the finger pins it serves
    'U4': (85, 50, 90), 'U2': (85, 34, 90), 'U3': (112, 40, 90), 'U5': (62, 40, 90), 'U6': (48, 28, 90),
    'C1': (85, 27, 0), 'C2': (112, 32, 0), 'C3': (62, 34, 0), 'C4': (85, 43, 0), 'C5': (48, 22, 0),
    'C6': (40, 58, 90), 'D3': (48, 34, 0),
    'R19': (72, 46, 90), 'R20': (40, 46, 90), 'R21': (40, 50, 90), 'R22': (119, 49, 90),
    # J1 on the free left end, jumpers and port switch along the top edge
    'J1': (12, 32, 0),
    'SW3': (88, 6.5, 270),
}
for i in range(8):            # HSTX series resistors, in the order of U1's pins (D1- at the top)
    PLACE['R%d' % (8 - i)] = (152, 10 + 2.2 * i, 0)
for i in range(8):            # U4's 220 ohm resistors, between U4 and the fingers
    PLACE['R%d' % (i + 11)] = (73 + 2.2 * i, 58, 90)
for i, ref in enumerate(['C25', 'C26', 'C27']):              # DVDD
    PLACE[ref] = (130 + 3 * i, 20, 0)
for i, ref in enumerate(['C%d' % n for n in range(28, 38)]):  # IOVDD and friends, around U1
    PLACE[ref] = (126 + (i % 5) * 3, 34 if i < 5 else 22.5, 0) if i < 5 else (147, 20 + 2 * (i - 5), 0)
PLACE['C37'] = (148.5, 33, 0)   # the others go where the reference board has its decoupling (transplant)


# Jumpers along the top edge, upright, 8 mm apart, each with its function
# printed under it: (ref, label, second line). Defaults for the Elf II are in
# BUSCARD.md ("Jumpers for the Elf II").
JUMPERS = [('JP1', 'INT', 'JP1'), ('JP2', 'FLAG', 'JP2'), ('JP3', 'INT PU', 'JP3'),
           ('JP4', 'FLAG PU', 'JP4'), ('JP5', 'RESET', 'JP5'), ('JP6', 'X23', 'JP6'),
           ('JP7', 'LD CLK', 'JP7 EF3'), ('JP8', 'LD DAT', 'JP8 EF1')]
JP_X0, JP_DX, JP_Y = 18.0, 8.0, 2.0
JP_SUB_DX = {'JP3': 2.7, 'JP4': 2.7, 'JP5': 2.7}   # second line beside the pull-up resistor below the jumper
for i, (ref, _, _) in enumerate(JUMPERS):
    PLACE[ref] = (JP_X0 + JP_DX * i, JP_Y, 0)

# Other silkscreen labels: (x, y, text, size); card coordinates.
JP_GROUPS = [(0, 1, 'TO BUS'), (2, 3, 'PULL-UPS'), (6, 7, 'LOADER')]   # first, last jumper, caption
LABELS = [(12.7, 24.6, 'J1 HOST (SPEC)', 1.0), (28, 40, 'NO 5 V IN J1', 0.9), (28, 41.8, 'WHILE IN A SLOT', 0.9),
          (112, 8.4, 'UART', 1.0), (112, 10.2, 'TX RX G', 0.8), (122, 8.4, 'SWD', 1.0), (122, 10.2, 'CLK DIO G', 0.8),
          (150, 1.2, 'BOOT', 1.0), (158, 1.2, 'RESET', 1.0), (165, 1.4, 'LED', 0.8)]

# Hints, where there is room (size 0.8 mm unless given). Front: setting the
# card up in the Elf II. Back: reference for using it, including J1's pinout
# for other hosts. Keep them in step with BUSCARD.md and SPEC.md.
FRONT_NOTES = [
    (31, 15.0, ['ELF II: REMOVE THE 1861', 'FLAG ON; INT ON TO USE IRQS', 'PULL-UPS OFF (ELF HAS 22K)',
                'RESET ON: CLEARS WITH THE HOST', 'X23 ON ONLY WITH NO OTHER CARD']),
    (66, 15.0, ['cosmac-load --clock-ef 3', '--data-ef 1', 'LOADER OFF IF EF1/EF3 IN USE']),
    (88, 14.6, ['2 = PORTS 2/3', '6 = 6/7, ELF J4 ON X23']),
    (100, 28.3, ['AVI ELF II CARD  REV A', 'github.com/jhitesma/cosmac-vdp']),
]
FRONT_LABELS = [(100, 26, 'COSMAC VDP', 1.5), (170, 27.5, 'HDMI', 1.0), (174.5, 49.6, 'USB', 1.0)]
BACK_NOTES = [
    (90, 21.5, ['COSMAC VDP - AVI ELF II CARD REV A', 'github.com/jhitesma/cosmac-vdp', '',
                'DATA PORT P, CONTROL PORT P+1; P SET BY SW3 (1-6)',
                'SW3=2: PORTS 2/3, ELF J4 ON N2 (DEFAULT)',
                'SW3=6: PORTS 6/7, ELF J4 ON X23, JP6 ON IF NO OTHER CARD',
                '/FLAG ON EF2   LOADER: CLOCK EF3, DATA EF1, Q IN',
                'cosmac-load --clock-ef 3 --data-ef 1',
                'USB: CONSOLE + LOADER   HDMI: 640x480 DVI',
                'FIRMWARE: HOLD BOOT, TAP RESET, COPY THE .UF2']),
]
J1_NAMES = {1: 'GND', 2: '+5V', 16: '/CLEAR', 17: '/INT', 18: '/FLAG', 19: 'GND', 20: 'CLKOUT nc'}

SMALL = ('0402', '0603', '0805', 'SOD-123', 'SOT-23', 'USON', 'Crystal', 'AOTA', 'LED_')


def mm(v):
    return pcbnew.FromMM(v)


def pt(x, y):
    return pcbnew.VECTOR2I(mm(OX + x), mm(OY + y))


def outline(board):
    poly = [(0, 0), (W, 0), (W, H), (TAB_X1, H), (TAB_X1, H + card.TAB_D), (TAB_X0, H + card.TAB_D),
            (TAB_X0, H), (0, H)]
    for a, b in zip(poly, poly[1:] + poly[:1]):
        s = pcbnew.PCB_SHAPE(board)
        s.SetShape(pcbnew.SHAPE_T_SEGMENT)
        s.SetStart(pt(*a)); s.SetEnd(pt(*b))
        s.SetLayer(pcbnew.Edge_Cuts); s.SetWidth(mm(0.1))
        board.Add(s)


def zone(board, layer, net, pts, priority=0, name=''):
    z = pcbnew.ZONE(board)
    z.SetLayer(layer)
    if net:
        z.SetNet(net)
    o = z.Outline()
    o.NewOutline()
    for x, y in pts:
        o.Append(mm(OX + x), mm(OY + y))
    z.SetAssignedPriority(priority)
    z.SetMinThickness(mm(0.2))
    z.SetLocalClearance(mm(0.25))
    z.SetPadConnection(pcbnew.ZONE_CONNECTION_FULL)
    z.SetIslandRemovalMode(pcbnew.ISLAND_REMOVAL_MODE_ALWAYS)
    if name:
        z.SetZoneName(name)
    board.Add(z)
    return z


def silk(board, x, y, text, size, back=False):
    t = pcbnew.PCB_TEXT(board)
    t.SetText(text)
    t.SetPosition(pt(x, y))
    t.SetLayer(pcbnew.B_SilkS if back else pcbnew.F_SilkS)
    t.SetMirrored(back)
    t.SetTextSize(pcbnew.VECTOR2I(mm(size), mm(size)))
    t.SetTextThickness(mm(0.15 if size >= 1 else 0.12))
    board.Add(t)


def silk_line(board, a, b):
    s = pcbnew.PCB_SHAPE(board)
    s.SetShape(pcbnew.SHAPE_T_SEGMENT)
    s.SetStart(pt(*a)); s.SetEnd(pt(*b))
    s.SetLayer(pcbnew.F_SilkS); s.SetWidth(mm(0.15))
    board.Add(s)


def j1_pinout(board):
    """J1's pinout on the back, one line per row of pins, level with the row."""
    j1 = card.PARTS['J1']['pins']
    x, y0 = PLACE['J1'][0], PLACE['J1'][1]

    def name(n):
        return J1_NAMES.get(n) or card.PARTS['J1']['pins'][str(n)]
    silk(board, x + 17, y0 - 3.2, 'J1 (SPEC 3.1)', 1.0, back=True)
    for row in range(10):
        a, b = 2 * row + 1, 2 * row + 2
        # seen from the back the even column is on the left, so it reads first
        silk(board, x + 17, y0 + 2.54 * row, '%s %d   %d %s' % (name(b), b, a, name(a)), 0.8, back=True)


def port_labels(board):
    """SW3: bit weight beside each switch (S1 = 1, S2 = 2, S3 = 4; closed = 1)"""
    fp = board.FindFootprintByReference('SW3')
    pads = {p.GetNumber(): p.GetPosition() for p in fp.Pads()}
    c = fp.GetPosition()
    for num, weight in (('1', '1'), ('2', '2'), ('3', '4')):
        pos = pads[num]
        out = 2.3 if pos.x > c.x else -2.3
        silk(board, pcbnew.ToMM(pos.x) - OX + out, pcbnew.ToMM(pos.y) - OY, weight, 1.0)
    silk(board, pcbnew.ToMM(c.x) - OX, 12.2, 'PORT  ON=1', 0.9)


def edge_keepout(board):
    """A 0.4 mm strip inside the card's edges (not the tab) that tracks and vias keep out of."""
    k = 0.4
    for x0, y0, x1, y1 in [(0, 0, W, k), (0, 0, k, H), (W - k, 0, W, H), (0, H - k, TAB_X0, H), (TAB_X1, H - k, W, H)]:
        z = pcbnew.ZONE(board)
        z.SetIsRuleArea(True)
        z.SetDoNotAllowTracks(True)
        z.SetDoNotAllowVias(True)
        z.SetDoNotAllowZoneFills(False)
        z.SetDoNotAllowPads(False)
        z.SetDoNotAllowFootprints(False)
        z.SetLayerSet(pcbnew.LSET.AllCuMask())
        o = z.Outline()
        o.NewOutline()
        for x, y in [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]:
            o.Append(mm(OX + x), mm(OY + y))
        board.Add(z)


def tab_keepout(board):
    """No pours or vias on the tab: the fingers are bevelled and gold-plated."""
    z = pcbnew.ZONE(board)
    z.SetIsRuleArea(True)
    z.SetDoNotAllowZoneFills(True)
    z.SetDoNotAllowVias(True)
    z.SetDoNotAllowTracks(False)
    z.SetDoNotAllowPads(False)
    z.SetDoNotAllowFootprints(False)
    z.SetLayerSet(pcbnew.LSET.AllCuMask())
    z.SetZoneName('tab: no pours or vias')
    o = z.Outline()
    o.NewOutline()
    for x, y in [(TAB_X0 - 0.5, H - 0.2), (TAB_X1 + 0.5, H - 0.2), (TAB_X1 + 0.5, H + card.TAB_D + 1),
                 (TAB_X0 - 0.5, H + card.TAB_D + 1)]:
        o.Append(mm(OX + x), mm(OY + y))
    board.Add(z)


# ------------------------------------------------- RP2350B core from the reference
# Raspberry Pi's RP2350B minimal design R4-S1 (MIT licence): its parts around
# the chip are placed, and its tracks and vias copied, relative to U1 (ours
# is turned 180 degrees). Set RP2350_REF to the unpacked design's
# .kicad_pcb (pip.raspberrypi.com/documents/RP-010329-CA).
REF_PARTS = {'U1': 'U1', 'L1': 'L1', 'C6': 'C22', 'C7': 'C23', 'C9': 'C24', 'R3': 'R35',
             'C10': 'C25', 'C11': 'C26', 'C8': 'C27', 'C12': 'C28', 'C13': 'C29', 'C14': 'C30',
             'C15': 'C31', 'C16': 'C32', 'C17': 'C33', 'C18': 'C34', 'C20': 'C35', 'C21': 'C36',
             'C3': 'C20', 'C4': 'C21', 'R2': 'R34', 'X1': 'Y1', 'R7': 'R27', 'R8': 'R28',
             'U3': 'U12', 'C2': 'C38'}
REF_NETS = {'+1V1': '+1V1', '+3V3': '+3V3', 'GND': 'GND', '/VREG_LX': 'VREG_LX',
            '/VREG_AVDD': 'VREG_AVDD', '/XIN': 'XIN', '/XOUT': 'XOUT', 'Net-(C4-Pad1)': 'XOUT_R',
            '/USB_D+': 'USB_DP_C', '/USB_D-': 'USB_DN_C', 'Net-(U1-USB_DP)': 'USB_DP',
            'Net-(U1-USB_DM)': 'USB_DN', '/QSPI_SD0': 'QSPI_SD0', '/QSPI_SD1': 'QSPI_SD1',
            '/QSPI_SD2': 'QSPI_SD2', '/QSPI_SD3': 'QSPI_SD3', '/QSPI_SCLK': 'QSPI_SCLK',
            '/QSPI_SS': 'QSPI_SS', '/FLASH_SS': 'QSPI_SS'}
PLACE_OVERRIDE = {     # ref: (x, y, deg) after --place-from, where the placer's spot won't do
    'C3': (164.455, 36.767, 90),   # Quilter put it on the back; on the top, by U2's VCC pin
}
MIN_DRILL = 0.3       # mm: JLCPCB's standard-price via hole
REF_RADIUS = 16.0     # mm around the reference's U1: tracks beyond it are not copied
REF_PCB = os.environ.get('RP2350_REF', os.path.join(HERE, '..', '..', 'build', 'rp2350-ref',
                         'RPI-RP2350B-MINIMAL_R4-S1_public', 'RPI-RP2350B-MINIMAL_R4-S1.kicad_pcb'))


def transplant(board):
    if not os.path.exists(REF_PCB):
        print('note: no reference board (make pcb-new fetches it): the RP2350B core is not copied')
        return
    ref = pcbnew.LoadBoard(REF_PCB)
    ru1, ou1 = ref.FindFootprintByReference('U1'), board.FindFootprintByReference('U1')
    rc, oc = ru1.GetPosition(), ou1.GetPosition()
    turn = ou1.GetOrientationDegrees() - ru1.GetOrientationDegrees()
    ca, sa = round(math.cos(math.radians(turn))), round(math.sin(math.radians(turn)))

    def xf(p):          # reference position -> ours (rotation by a multiple of 90 degrees)
        dx, dy = p.x - rc.x, p.y - rc.y
        return pcbnew.VECTOR2I(int(oc.x + dx * ca + dy * sa), int(oc.y - dx * sa + dy * ca))
    nets = {n: board.FindNet(o) for n, o in REF_NETS.items()}
    for r, o in REF_PARTS.items():
        rf, of = ref.FindFootprintByReference(r), board.FindFootprintByReference(o)
        of.SetLocked(True)
        of.SetPosition(xf(rf.GetPosition()))
        of.SetOrientationDegrees(rf.GetOrientationDegrees() + turn)
        # two-pad parts: turn ours end for end if its pads' nets come out swapped
        if len(of.Pads()) == 2:
            want = {pad.GetNumber(): REF_NETS.get(pad.GetNetname()) for pad in rf.Pads()}
            have = {pad.GetNumber(): pad.GetNetname() for pad in of.Pads()}
            if want != have and sorted(map(str, want.values())) == sorted(have.values()):
                of.SetOrientationDegrees(of.GetOrientationDegrees() + 180)
    lay = {pcbnew.F_Cu: pcbnew.F_Cu, pcbnew.B_Cu: pcbnew.B_Cu}
    copied = []
    for t in ref.GetTracks():
        if t.GetNetname() not in nets:
            continue
        pts = [t.GetPosition()] if isinstance(t, pcbnew.PCB_VIA) else [t.GetStart(), t.GetEnd()]
        if any(math.hypot(p.x - rc.x, p.y - rc.y) > mm(REF_RADIUS) for p in pts):
            continue
        if isinstance(t, pcbnew.PCB_VIA):
            n = pcbnew.PCB_VIA(board)
            n.SetPosition(xf(t.GetPosition()))
            n.SetWidth(t.GetWidth(pcbnew.F_Cu))
            n.SetDrill(max(t.GetDrillValue(), mm(MIN_DRILL)))   # the reference's 0.25 mm holes cost extra at JLCPCB
            n.SetLayerPair(pcbnew.F_Cu, pcbnew.B_Cu)
        else:
            n = pcbnew.PCB_TRACK(board)
            n.SetStart(xf(t.GetStart())); n.SetEnd(xf(t.GetEnd()))
            n.SetWidth(t.GetWidth())
            n.SetLayer(lay[t.GetLayer()])
        n.SetNet(nets[t.GetNetname()])
        n.SetLocked(True)           # the autorouter must keep the reference layout
        board.Add(n)
        copied.append(n)
    # the reference makes VREG_LX, +1V1 and the regulator's ground with small
    # copper zones, and keeps other copper out with rule areas: copy those near U1
    zones = 0
    for z in ref.Zones():
        bb = z.GetBoundingBox()
        corners = [pcbnew.VECTOR2I(bb.GetLeft(), bb.GetTop()), pcbnew.VECTOR2I(bb.GetRight(), bb.GetBottom())]
        if any(math.hypot(p.x - rc.x, p.y - rc.y) > mm(12) for p in corners):
            continue
        if not z.GetIsRuleArea() and z.GetNetname() not in nets:
            continue
        d = z.Duplicate(False).Cast()
        d.SetParent(board)
        d.Rotate(rc, pcbnew.EDA_ANGLE(turn, pcbnew.DEGREES_T))
        d.Move(oc - rc)
        if not z.GetIsRuleArea():
            d.SetNet(nets[z.GetNetname()])
        board.Add(d)
        zones += 1
    # +1V1 ring around U1's centre pad: the reference makes it a zone joining four
    # vias, which the autorouter can't see, so it runs tracks through it. A
    # locked loop of track through the four vias keeps it whole (U1-relative,
    # mm, in our orientation; the vias are the reference's, copied above).
    loop = [(-2.3, 0.2), (-2.3, -2.3), (-0.8, -2.3), (2.2, -2.3), (2.2, 0.2), (2.2, 2.2), (-1.7, 2.2),
            (-2.3, 2.2), (-2.3, 0.2)]
    for (x1, y1), (x2, y2) in zip(loop, loop[1:]):
        t = pcbnew.PCB_TRACK(board)
        t.SetStart(pcbnew.VECTOR2I(oc.x + mm(x1), oc.y + mm(y1)))
        t.SetEnd(pcbnew.VECTOR2I(oc.x + mm(x2), oc.y + mm(y2)))
        t.SetWidth(mm(0.3)); t.SetLayer(pcbnew.F_Cu)
        t.SetNet(nets['+1V1']); t.SetLocked(True)
        board.Add(t)
    # VREG_LX: the reference joins U1 pin 63 to L1 through a 0.3 mm neck of its
    # zone, which doesn't fill under our clearances; a track down the neck's
    # middle makes the joint explicit (pin, straight down, then to L1 pad 2)
    p63 = next(p for p in ou1.Pads() if p.GetNumber() == '63').GetPosition()
    l1 = next(p for p in board.FindFootprintByReference('L1').Pads() if p.GetNumber() == '2').GetPosition()
    knee = pcbnew.VECTOR2I(p63.x, l1.y - (p63.x - l1.x) - mm(0.2))
    for a, b in ((p63, knee), (knee, l1)):
        t = pcbnew.PCB_TRACK(board)
        t.SetStart(a); t.SetEnd(b); t.SetWidth(mm(0.25)); t.SetLayer(pcbnew.F_Cu)
        t.SetNet(nets['/VREG_LX']); t.SetLocked(True)
        board.Add(t)
    # prune what no longer leads anywhere: a track end must meet a pad or via
    # of its net, or another track of its net on its layer
    tol = mm(0.01)
    removed = 0
    while True:
        def touches(p, item):
            for fp in board.GetFootprints():
                for pad in fp.Pads():
                    if pad.GetNetCode() == item.GetNetCode() and pad.IsOnLayer(item.GetLayer()) and pad.HitTest(p):
                        return True
            for z in board.Zones():
                if (not z.GetIsRuleArea() and z.GetNetCode() == item.GetNetCode() and z.GetAssignedPriority() > 0
                        and z.IsOnLayer(item.GetLayer()) and z.Outline().Contains(p)):
                    return True
            for o in copied:
                if o is item or o.GetNetCode() != item.GetNetCode():
                    continue
                if isinstance(o, pcbnew.PCB_VIA):
                    if (o.GetPosition() - p).EuclideanNorm() <= tol:
                        return True
                elif o.GetLayer() == item.GetLayer() and (
                        (o.GetStart() - p).EuclideanNorm() <= tol or (o.GetEnd() - p).EuclideanNorm() <= tol):
                    return True
            return False
        dead = []
        for t in copied:
            if isinstance(t, pcbnew.PCB_VIA):
                ends = [x for x in copied if x is not t and not isinstance(x, pcbnew.PCB_VIA) and
                        x.GetNetCode() == t.GetNetCode() and
                        min((x.GetStart() - t.GetPosition()).EuclideanNorm(),
                            (x.GetEnd() - t.GetPosition()).EuclideanNorm()) <= tol]
                if not ends and t.GetNetname() not in ('GND', '+3V3'):
                    dead.append(t)
            elif not (touches(t.GetStart(), t) and touches(t.GetEnd(), t)):
                dead.append(t)
        if not dead:
            break
        for t in dead:
            board.Remove(t)
            copied.remove(t)
            removed += 1
    print('RP2350B core from the reference: %d parts placed, %d tracks and vias and %d zones copied, %d dangling pruned'
          % (len(REF_PARTS), len(copied), zones, removed))


def unplace(board):
    """Park every unlocked part outside the board, in rows below it (KiCad's
    'not yet placed'), for a placer to arrange. Locked parts stay."""
    x, y, row = 0.0, H + card.TAB_D + 10, 0.0
    for fp in sorted(board.GetFootprints(), key=lambda f: f.GetReference()):
        if fp.IsLocked():
            continue
        bb = fp.GetBoundingBox(False)
        w, h = pcbnew.ToMM(bb.GetWidth()), pcbnew.ToMM(bb.GetHeight())
        if x + w > W:
            x, y, row = 0.0, y + row + 3, 0.0
        fp.SetPosition(pt(x + w / 2, y + h / 2))
        x += w + 3
        row = max(row, h)
    print('unplaced: %d parts parked below the board' % sum(1 for f in board.GetFootprints() if not f.IsLocked()))


def place_from(board, path):
    """Unlocked parts take their position, rotation and side from another
    board of this card (a placer's), and every part goes on the top side,
    so JLCPCB can assemble the card in one pass."""
    other = {f.GetReference(): f for f in pcbnew.LoadBoard(path).GetFootprints()}
    for fp in board.GetFootprints():
        o = other.get(fp.GetReference())
        if fp.IsLocked() or o is None:
            continue
        if o.GetLayer() != fp.GetLayer():
            fp.Flip(fp.GetPosition(), pcbnew.FLIP_DIRECTION_LEFT_RIGHT)
        fp.SetPosition(o.GetPosition())
        fp.SetOrientation(o.GetOrientation())
        if fp.GetLayer() != pcbnew.F_Cu:
            print('note: %s is on the back in %s: moved to the front, check its place' % (fp.GetReference(), path))
            fp.Flip(fp.GetPosition(), pcbnew.FLIP_DIRECTION_LEFT_RIGHT)
    for ref, (x, y, a) in PLACE_OVERRIDE.items():
        fp = board.FindFootprintByReference(ref)
        fp.SetPosition(pt(x, y)); fp.SetOrientationDegrees(a)


def main():
    if os.path.exists(OUT) and '--force' not in sys.argv:
        sys.exit('%s exists: it is the layout now; use --force to start over' % OUT)
    board = pcbnew.BOARD()
    board.SetCopperLayerCount(4)
    board.SetLayerType(pcbnew.In1_Cu, pcbnew.LT_POWER)     # planes: the autorouter reaches them by vias
    board.SetLayerType(pcbnew.In2_Cu, pcbnew.LT_POWER)
    ds = board.GetDesignSettings()
    # JLCPCB 4-layer capabilities: 0.1 mm track and space; vias 0.45/0.3 mm or
    # more (smaller holes move the board to a dearer process: see card.py)
    ds.m_TrackMinWidth = mm(0.1)
    ds.m_MinClearance = mm(0.1)
    ds.m_ViasMinSize = mm(0.45)
    ds.m_MinThroughDrill = mm(0.3)
    ds.m_CopperEdgeClearance = mm(0.3)
    nets = {}
    for name in sorted(card.nets()):
        n = pcbnew.NETINFO_ITEM(board, name)
        board.Add(n)
        nets[name] = n
    outline(board)
    missing = [r for r in card.PARTS if r not in PLACE]
    if missing:
        sys.exit('no placement for: ' + ' '.join(missing))
    for ref, p in card.PARTS.items():
        lib, name = p['fp'].split(':')
        path = os.path.join(HERE, lib + '.pretty') if lib == card.PROJ_LIB else os.path.join(FPDIR, lib + '.pretty')
        fp = pcbnew.FootprintLoad(path, name)
        if fp is None:
            sys.exit('%s: footprint %s not found' % (ref, p['fp']))
        fp.SetFPIDAsString(p['fp'])
        fp.SetReference(ref)
        fp.SetValue(p['value'])
        fp.SetPath(pcbnew.KIID_PATH('/' + str(card.uid(ref, 1))))
        for k in ('LCSC', 'MPN', 'Manufacturer'):
            if p[k.lower() if k != 'Manufacturer' else 'mfr']:
                f = pcbnew.PCB_FIELD(fp, fp.GetNextFieldOrdinal() if hasattr(fp, 'GetNextFieldOrdinal') else 0, k)
                f.SetText(p[k.lower() if k != 'Manufacturer' else 'mfr'])
                f.SetVisible(False)
                f.SetLayer(pcbnew.F_Fab)
                fp.Add(f)
        board.Add(fp)
        if any(k in name for k in SMALL):    # too small for a legible reference: keep it on the fab layer
            fp.Reference().SetLayer(pcbnew.F_Fab)
        if ref in [j[0] for j in JUMPERS] or ref in ('SW3', 'J1', 'J3', 'J4', 'SW1', 'SW2'):
            fp.Reference().SetLayer(pcbnew.F_Fab)       # labelled by LABELS / JUMPERS instead
            for item in list(fp.GraphicalItems()):      # the DIP switch's own pad-number texts
                if isinstance(item, pcbnew.PCB_TEXT) and item.GetLayer() == pcbnew.F_SilkS and ref == 'SW3':
                    fp.Remove(item)
        x, y, rot = PLACE[ref][:3]
        fp.SetPosition(pt(x, y))
        fp.SetOrientationDegrees(rot)
        fp.SetLocked(ref in FIXED)
        for pad in fp.Pads():
            net = p['pins'].get(pad.GetNumber())
            if net:
                pad.SetNet(nets[net])
    for i, (ref, name, sub) in enumerate(JUMPERS):
        x = JP_X0 + JP_DX * i
        silk(board, x, JP_Y + 5.6, name, 1.0)
        silk(board, x + JP_SUB_DX.get(ref, 0), JP_Y + 7.3, sub, 0.8)
    for a, b, text in JP_GROUPS:     # a bracket under each group, caption below it
        x1, x2, y = JP_X0 + JP_DX * a - 2.5, JP_X0 + JP_DX * b + 2.5, JP_Y + 9.0
        silk_line(board, (x1, y - 0.6), (x1, y))
        silk_line(board, (x1, y), (x2, y))
        silk_line(board, (x2, y), (x2, y - 0.6))
        silk(board, (x1 + x2) / 2, y + 1.3, text, 0.8)
    for x, y, text, size in LABELS:
        silk(board, x, y, text, size)
    port_labels(board)
    for x, y, lines in FRONT_NOTES:
        for k, line in enumerate(lines):
            silk(board, x, y + 1.5 * k, line, 0.8)
    for x, y, text, size in FRONT_LABELS:
        silk(board, x, y, text, size)
    for x, y, lines in BACK_NOTES:
        for k, line in enumerate(lines):
            if line:
                silk(board, x, y + 1.6 * k, line, 1.0 if k == 0 else 0.8, back=True)
    j1_pinout(board)
    # planes: L2 ground, L3 3.3 V; ground pours on both outer layers
    whole = [(0, 0), (W, 0), (W, H), (0, H)]
    zone(board, pcbnew.In1_Cu, nets['GND'], whole, name='GND plane')
    zone(board, pcbnew.In2_Cu, nets['+3V3'], whole, name='+3V3 plane')
    zone(board, pcbnew.F_Cu, nets['GND'], whole, name='GND pour top')
    zone(board, pcbnew.B_Cu, nets['GND'], whole, name='GND pour bottom')
    tab_keepout(board)
    edge_keepout(board)
    transplant(board)
    if '--unplace' in sys.argv:
        unplace(board)
    if '--place-from' in sys.argv:
        place_from(board, sys.argv[sys.argv.index('--place-from') + 1])
    pcbnew.ZONE_FILLER(board).Fill(board.Zones())
    board.Save(OUT)
    print('wrote %s: %d footprints, %d nets' % (os.path.relpath(OUT), len(card.PARTS), len(nets)))


if __name__ == '__main__':
    main()
