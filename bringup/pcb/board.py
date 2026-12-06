#!/usr/bin/env python3
"""COSMAC VDP bring-up board: create the KiCad board from netlist.py.

Writes cosmac-vdp-bringup.kicad_pcb and .kicad_pro: a 2-layer board no
bigger than 100 x 100 mm (JLCPCB's cheapest size), every footprint placed
with its nets, GND pours on both sides. It doesn't route (route.py does).

Made to be etched at home as well as ordered:
- 0.3 mm tracks and 0.25 mm clearance (one track between 2.54 mm pins),
  0.6 mm for power;
- vias 1.4 mm with a 0.7 mm drill, big enough for a wire through when the
  holes aren't plated;
- route.py steers the autorouter to the bottom layer, so that most joints
  are on the solder side.

Once routing starts the .kicad_pcb is the layout's source; this refuses to
overwrite it without --force.

Run with KiCad's Python:  python3 bringup/pcb/board.py [--force]"""
import importlib.util, json, os, sys

import pcbnew

HERE = os.path.dirname(os.path.abspath(__file__))
NAME = 'cosmac-vdp-bringup'
OUT = os.path.join(HERE, NAME + '.kicad_pcb')
FPDIR = os.environ.get('KICAD_FOOTPRINT_DIR', '/usr/share/kicad/footprints')
spec = importlib.util.spec_from_file_location('netlist', os.path.join(HERE, 'netlist.py'))
NL = importlib.util.module_from_spec(spec)
spec.loader.exec_module(NL)
G = NL.G
P = 2.54
W, H = 100.0, 100.0
OX, OY = 50.0, 50.0          # the board's top-left corner on KiCad's page

TRACK, CLEAR, POWER = 0.3, 0.25, 0.6   # one 0.3 mm track between 2.54 mm pins
VIA, VIA_DRILL = 1.4, 0.7
POWER_NETS = ('GND', '+5V_BUS', '+5V_MOD', '+3V3', 'USB_VBUS')

# ref -> (x, y, rotation in degrees, KiCad's counter-clockwise); board mm.
# Footprint origins: the module and breakouts at their pad centre, DIPs and
# headers at pin 1, axial parts at pad 1.
PLACE = {
    'U1': (36, 42, 0),
    'J2': (6, 49, -90),
    'J6': (12, 5, 0),
    'U4': (24, 22, 90),
    'U2': (24, 66, 90),
    'U3': (52, 40, 0),
    'U5': (53, 24, 0),
    'U6': (72, 62, 0),
    'U7': (50, 78, -90),
    'J1': (88, 30, 0),
    'J3': (3, 20, 0), 'J4': (3, 10, 0), 'J5': (95, 70, 0), 'J7': (72, 87, 90),
    'D1': (24.5, 9, 0), 'D2': (78, 4, 0), 'D3': (84, 76, 0),
    'SW1': (38, 3.5, 0), 'SW2': (48, 3.5, 0), 'SW3': (64, 34, 0), 'SW4': (52, 70, 0),
    'C1': (22, 70, 0), 'C2': (50, 66, 0), 'C3': (57, 31, 0), 'C4': (19, 20, 90), 'C5': (70, 58, 0),
    'C6': (88, 22, 0), 'C7': (93, 82, 0),
    'R19': (84, 64, 0), 'R20': (84, 67, 0), 'R21': (84, 70, 0), 'R22': (84, 73, 0),
    'R23': (60, 80, 0), 'R24': (60, 83, 0),
}
for _i in range(8):
    # R1-R8 in the HDMI pins' order, GPIO end (pad 1) towards the module
    PLACE['R%d' % (5, 6, 7, 8, 1, 2, 3, 4)[_i]] = (20.6, 37 + 3.1 * _i, 180)
    PLACE['R%d' % (_i + 11)] = (62, 6 + 3.1 * _i, 0)
    PLACE['JP%d' % (_i + 1)] = (60 + 3.6 * _i, 93, 0)

# Parts that sit flat on their pins (sockets, headers, breakouts): no top-side
# tracks under them, so every joint can be soldered from below on a board
# without plated holes. (ref, margin mm)
NO_TOP = ('U1', 'U7', 'J1', 'J2', 'J6')


def mm(v):
    return pcbnew.FromMM(v)


def pt(x, y):
    return pcbnew.VECTOR2I(mm(OX + x), mm(OY + y))


# ------------------------------------------------------------ own footprints
def own_footprint(board, name):
    """The module socket and the two breakouts, from hdmiguide's pad maps.
    Origin at the middle of the pads; the breakout bodies are drawn on
    silkscreen where they sit over the board, on Fab in full."""
    fp = pcbnew.FOOTPRINT(board)
    fp.SetFPIDAsString('bringup:' + name)
    lines = []

    def pad(num, x, y, size=1.6, drill=0.9):
        p = pcbnew.PAD(fp)
        p.SetNumber(num)
        p.SetAttribute(pcbnew.PAD_ATTRIB_PTH)
        p.SetShape(pcbnew.PAD_SHAPE_CIRCLE)
        p.SetSize(pcbnew.VECTOR2I(mm(size), mm(size)))
        p.SetDrillSize(pcbnew.VECTOR2I(mm(drill), mm(drill)))
        p.SetLayerSet(pcbnew.PAD.PTHMask())
        p.SetPosition(pcbnew.VECTOR2I(mm(x), mm(y)))
        fp.Add(p)

    def rect(layer, x0, y0, x1, y1, width=0.12):
        for a, b in (((x0, y0), (x1, y0)), ((x1, y0), (x1, y1)), ((x1, y1), (x0, y1)), ((x0, y1), (x0, y0))):
            s = pcbnew.PCB_SHAPE(fp)
            s.SetShape(pcbnew.SHAPE_T_SEGMENT)
            s.SetStart(pcbnew.VECTOR2I(mm(a[0]), mm(a[1])))
            s.SetEnd(pcbnew.VECTOR2I(mm(b[0]), mm(b[1])))
            s.SetLayer(layer)
            s.SetWidth(mm(width))
            fp.Add(s)

    if name == 'Core2350B_Socket':
        for r, row in enumerate(G.CORE):
            for c, label in enumerate(row):
                if label:
                    pad(label, (c - 4.5) * P, (r - 4.5) * P)
        rect(pcbnew.F_SilkS, -12.9, -12.9, 12.9, 12.9)
        rect(pcbnew.F_CrtYd, -13.2, -13.2, 13.2, 13.2, 0.05)
        rect(pcbnew.F_Fab, -12.7, -12.7, 12.7, 12.7, 0.1)
    elif name == 'HDMI_Breakout_J19P':
        # fitted face down (connector side to this board), so the pad map is
        # mirrored; the connector points along +y, off the board's edge
        for r, row in enumerate(G.HDMI):
            for c, label in enumerate(row):
                pad(label, (4.5 - c) * P, (r - 0.5) * P)
        x0, y0, x1, y1 = G.BOARDS['hdmi']['outline']
        rect(pcbnew.F_Fab, (4.5 - x1) * P, (y0 - 0.5) * P, (4.5 - x0) * P, (y1 - 0.5) * P, 0.1)
        rect(pcbnew.F_CrtYd, (4.5 - x1) * P, (y0 - 0.5) * P, (4.5 - x0) * P, 2.2, 0.05)
    elif name == 'USBC_Breakout_6P':
        for i, label in enumerate(G.USB):
            pad(label, (i - 2.5) * P, 0)
        x0, y0, x1, y1 = G.BOARDS['usb']['outline']
        rect(pcbnew.F_Fab, (x0 - 2.5) * P, y0 * P, (x1 - 2.5) * P, y1 * P, 0.1)
        rect(pcbnew.F_CrtYd, (x0 - 2.5) * P, -2.2, (x1 - 2.5) * P, y1 * P, 0.05)
    else:
        sys.exit('no footprint ' + name)
    return fp


def load_fp(board, fpid):
    lib, name = fpid.split(':')
    if lib == 'bringup':
        return own_footprint(board, name)
    fp = pcbnew.FootprintLoad(os.path.join(FPDIR, lib + '.pretty'), name)
    if fp is None:
        sys.exit('footprint %s not found' % fpid)
    fp.SetFPIDAsString(fpid)
    return fp


# ------------------------------------------------------------ board items
def outline(board):
    r = 3.0     # rounded corners
    import math
    pts = []
    for cx, cy, a0 in ((W - r, r, -90), (W - r, H - r, 0), (r, H - r, 90), (r, r, 180)):
        for k in range(0, 91, 15):
            a = math.radians(a0 + k)
            pts.append((cx + r * math.cos(a), cy + r * math.sin(a)))
    for a, b in zip(pts, pts[1:] + pts[:1]):
        s = pcbnew.PCB_SHAPE(board)
        s.SetShape(pcbnew.SHAPE_T_SEGMENT)
        s.SetStart(pt(*a)); s.SetEnd(pt(*b))
        s.SetLayer(pcbnew.Edge_Cuts); s.SetWidth(mm(0.1))
        board.Add(s)


def zone(board, layer, net, name):
    z = pcbnew.ZONE(board)
    z.SetLayer(layer)
    z.SetNet(net)
    o = z.Outline()
    o.NewOutline()
    for x, y in ((0, 0), (W, 0), (W, H), (0, H)):
        o.Append(mm(OX + x), mm(OY + y))
    z.SetMinThickness(mm(0.3))
    z.SetLocalClearance(mm(0.4))          # wide gaps etch cleanly at home
    z.SetPadConnection(pcbnew.ZONE_CONNECTION_THERMAL)
    z.SetThermalReliefGap(mm(0.4))
    z.SetThermalReliefSpokeWidth(mm(0.5))
    z.SetIslandRemovalMode(pcbnew.ISLAND_REMOVAL_MODE_ALWAYS)
    z.SetZoneName(name)
    board.Add(z)


def silk(board, x, y, text, size=1.2, back=False):
    t = pcbnew.PCB_TEXT(board)
    t.SetText(text)
    t.SetPosition(pt(x, y))
    t.SetLayer(pcbnew.B_SilkS if back else pcbnew.F_SilkS)
    t.SetMirrored(back)
    t.SetTextSize(pcbnew.VECTOR2I(mm(size), mm(size)))
    t.SetTextThickness(mm(0.18 if size >= 1.2 else 0.15))
    board.Add(t)


def fanout(board, nets):
    """The module's inner ring is boxed in by the outer ring: give each inner
    pad that has a net a short bottom-side track out through the gap beside
    it (one 0.3 mm track fits between two 2.54 mm pads), locked, for the
    router to carry on from. Left column: down half a pitch, then out left;
    right column: down, then out right; bottom row: right, then down; top
    row: left, then up."""
    x0, y0, rot = PLACE['U1']
    assert rot == 0
    at = lambda c, r: (x0 + (c - 4.5) * P, y0 + (r - 4.5) * P)
    out = 1.9          # how far past the outer ring's centres the stub ends
    n = 0
    for r, row in enumerate(G.CORE):
        for c, label in enumerate(row):
            net = NL.PARTS['U1']['pins'].get(label)
            if not net or not (r in (1, 8) or c in (1, 8)) or r in (0, 9) or c in (0, 9):
                continue
            x, y = at(c, r)
            if c == 1 and r < 8:
                path = [(x, y), (x, y + P / 2), (at(0, r)[0] - out, y + P / 2)]
            elif c == 8 and 1 < r < 8:
                path = [(x, y), (x, y + P / 2), (at(9, r)[0] + out, y + P / 2)]
            elif r == 8:
                path = [(x, y), (x + P / 2, y), (x + P / 2, at(c, 9)[1] + out)]
            else:            # top row
                path = [(x, y), (x - P / 2, y), (x - P / 2, at(c, 0)[1] - out)]
            for a, b in zip(path, path[1:]):
                t = pcbnew.PCB_TRACK(board)
                t.SetStart(pt(*a)); t.SetEnd(pt(*b))
                t.SetLayer(pcbnew.B_Cu); t.SetWidth(mm(TRACK))
                t.SetNet(nets[net]); t.SetLocked(True)
                board.Add(t)
            n += 1
    return n


def edge_keepout(board, width=0.6):
    """No copper within width of the straight edges (the router keeps only
    its track clearance from the board outline)."""
    for x0, y0, x1, y1 in ((0, 0, W, width), (0, H - width, W, H), (0, 0, width, H), (W - width, 0, W, H)):
        z = pcbnew.ZONE(board)
        z.SetIsRuleArea(True)
        z.SetDoNotAllowTracks(True); z.SetDoNotAllowVias(True)
        z.SetDoNotAllowPads(False); z.SetDoNotAllowZoneFills(False); z.SetDoNotAllowFootprints(False)
        z.SetLayerSet(pcbnew.LSET.AllCuMask())
        o = z.Outline()
        o.NewOutline()
        for x, y in ((x0, y0), (x1, y0), (x1, y1), (x0, y1)):
            o.Append(mm(OX + x), mm(OY + y))
        z.SetZoneName('edge keepout')
        board.Add(z)


def no_top_tracks(board):
    """A rule area on the top copper over each part in NO_TOP: no tracks or vias."""
    for fp in board.GetFootprints():
        if fp.GetReference() not in NO_TOP:
            continue
        bb = None
        for pad in fp.Pads():
            b = pad.GetBoundingBox()
            if bb is None:
                bb = b
            else:
                bb.Merge(b)
        bb.Inflate(mm(0.6))
        z = pcbnew.ZONE(board)
        z.SetIsRuleArea(True)
        z.SetDoNotAllowTracks(True)
        z.SetDoNotAllowVias(True)
        z.SetDoNotAllowPads(False)
        z.SetDoNotAllowZoneFills(False)
        z.SetDoNotAllowFootprints(False)
        z.SetLayer(pcbnew.F_Cu)
        o = z.Outline()
        o.NewOutline()
        for x, y in ((bb.GetLeft(), bb.GetTop()), (bb.GetRight(), bb.GetTop()),
                     (bb.GetRight(), bb.GetBottom()), (bb.GetLeft(), bb.GetBottom())):
            o.Append(x, y)
        z.SetZoneName('no top tracks: ' + fp.GetReference())
        board.Add(z)


def netclass(name, track, clear, via=VIA, drill=VIA_DRILL):
    return {'name': name, 'track_width': track, 'clearance': clear, 'via_diameter': via,
            'via_drill': drill, 'microvia_diameter': 0.3, 'microvia_drill': 0.1,
            'bus_width': 12, 'wire_width': 6, 'line_style': 0, 'schematic_color': 'rgba(0, 0, 0, 0.000)',
            'pcb_color': 'rgba(0, 0, 0, 0.000)', 'priority': 0}


def write_project():
    """The rules live in the project file (KiCad adds its own settings to it)."""
    pro = {'meta': {'filename': NAME + '.kicad_pro', 'version': 3},
           'net_settings': {'meta': {'version': 4},
                            'classes': [netclass('Default', TRACK, CLEAR), netclass('Power', POWER, CLEAR)],
                            'netclass_patterns': [{'netclass': 'Power', 'pattern': n} for n in POWER_NETS]},
           # JLCPCB 2-layer limits are far finer; these are for home etching
           'board': {'design_settings': {'rules': {
               'min_clearance': 0.25, 'min_track_width': 0.25, 'min_via_diameter': 1.2,
               'min_through_hole_diameter': 0.6, 'min_via_annular_width': 0.3,
               'min_hole_to_hole': 0.5, 'min_hole_clearance': 0.25, 'min_copper_edge_clearance': 0.5,
               'min_silk_clearance': 0.0, 'min_text_height': 0.8, 'min_text_thickness': 0.12}}},
           'sheets': [['00000000-0000-0000-0000-000000000001', 'Root']]}
    path = os.path.join(HERE, NAME + '.kicad_pro')
    if os.path.exists(path):         # keep what KiCad added; the rules are ours
        old = json.load(open(path))
        old['net_settings'].update(pro['net_settings'])
        old.setdefault('board', {}).setdefault('design_settings', {}).setdefault('rules', {}).update(
            pro['board']['design_settings']['rules'])
        pro = old
    open(path, 'w').write(json.dumps(pro, indent=2) + '\n')


def main():
    if os.path.exists(OUT) and '--force' not in sys.argv:
        sys.exit('%s exists: it is the layout now; use --force to start over' % OUT)
    errs = NL.check(NL.PARTS)
    if errs:
        sys.exit('\n'.join(errs))
    write_project()
    board = pcbnew.BOARD()
    board.SetCopperLayerCount(2)
    ds = board.GetDesignSettings()
    ds.m_TrackMinWidth = mm(0.25)
    ds.m_MinClearance = mm(0.25)
    ds.m_ViasMinSize = mm(1.2)
    ds.m_MinThroughDrill = mm(0.6)
    ds.m_CopperEdgeClearance = mm(0.5)
    nets = {}
    for name in sorted({n for p in NL.PARTS.values() for n in p['pins'].values()}):
        n = pcbnew.NETINFO_ITEM(board, name)
        board.Add(n)
        nets[name] = n
    outline(board)
    missing = [r for r in NL.PARTS if r not in PLACE]
    if missing:
        sys.exit('no placement for: ' + ' '.join(missing))
    for ref, p in NL.PARTS.items():
        fp = load_fp(board, p['fp'])
        fp.SetReference(ref)
        fp.SetValue(p['title'][:40])
        fp.Value().SetVisible(False)
        board.Add(fp)
        x, y, rot = PLACE[ref]
        fp.SetPosition(pt(x, y))
        fp.SetOrientationDegrees(rot)
        for pad in fp.Pads():
            net = p['pins'].get(pad.GetNumber())
            if net:
                pad.SetNet(nets[net])
    for x, y in ((3.5, H - 3.5), (W - 3.5, 3.5), (W - 3.5, H - 3.5)):   # top left: the USB breakout
        if (x, y) in HOLES_OFF:
            continue
        fp = load_fp(board, 'MountingHole:MountingHole_3.2mm_M3')
        fp.SetReference('')
        fp.Reference().SetVisible(False)
        fp.Value().SetVisible(False)
        fp.SetPosition(pt(x, y))
        board.Add(fp)
    print('fanout stubs:', fanout(board, nets))
    no_top_tracks(board)
    edge_keepout(board)
    for x, y, text, size in LABELS:
        silk(board, x, y, text, size)
    zone(board, pcbnew.B_Cu, nets['GND'], 'GND pour bottom')
    zone(board, pcbnew.F_Cu, nets['GND'], 'GND pour top')
    pcbnew.ZONE_FILLER(board).Fill(board.Zones())
    board.Save(OUT)
    print('wrote %s: %d footprints, %d nets' % (os.path.relpath(OUT), len(NL.PARTS), len(nets)))


HOLES_OFF = set()
LABELS = []

if __name__ == '__main__':
    main()
