#!/usr/bin/env python3
"""Autoroute the Elf II card with Freerouting, then fill the zones.

Exports the board as Specctra DSN, runs Freerouting headless, imports the
session and refills every zone. Locked tracks (the RP2350B core copied from
Raspberry Pi's reference board) are kept. The board is saved in place, so
commit first: git is the undo.

Freerouting has no differential-pair routing: tighten the HSTX and USB
pairs afterwards with KiCad's interactive router if the length check (run
last) shows a mismatch worth fixing.

Run: python3 pcb/elf2/route.py [passes]   (default 40)
     python3 pcb/elf2/route.py --stitch   (only add GND stitching vias)"""
import os, subprocess, sys

import pcbnew

HERE = os.path.dirname(os.path.abspath(__file__))
PCB = os.path.join(HERE, 'cosmac-vdp-elf2.kicad_pcb')
WORK = os.path.join(HERE, '..', '..', 'build', 'elf2')
PAIRS = [('TMDS_D0P', 'TMDS_D0N'), ('TMDS_D1P', 'TMDS_D1N'), ('TMDS_D2P', 'TMDS_D2N'),
         ('TMDS_CKP', 'TMDS_CKN'), ('HSTX_D0P', 'HSTX_D0N'), ('HSTX_D1P', 'HSTX_D1N'),
         ('HSTX_D2P', 'HSTX_D2N'), ('HSTX_CKP', 'HSTX_CKN'), ('USB_DP', 'USB_DN'), ('USB_DP_C', 'USB_DN_C')]


STITCH_SIZES = {(0.6, 0.3), (0.45, 0.2)}   # mm: this script's vias (0.45/0.2 from before every hole was 0.3 mm), removed on a rerun


def is_stitch(v):
    return (isinstance(v, pcbnew.PCB_VIA) and v.GetNetname() == 'GND' and not v.IsLocked() and
            (round(pcbnew.ToMM(v.GetWidth(pcbnew.F_Cu)), 2), round(pcbnew.ToMM(v.GetDrillValue()), 2)) in STITCH_SIZES)


def holes(board):
    """(position, radius) of every drilled hole: vias and through-hole pads."""
    out = [(v.GetPosition(), v.GetDrillValue() // 2) for v in board.GetTracks() if isinstance(v, pcbnew.PCB_VIA)]
    for fp in board.GetFootprints():
        for pad in fp.Pads():
            if pad.GetDrillSize().x:
                out.append((pad.GetPosition(), max(pad.GetDrillSize().x, pad.GetDrillSize().y) // 2))
    return out


def clear_of_holes(p, drill, hs, gap=0.3):
    r = pcbnew.FromMM(drill / 2 + gap)
    return all((p - q).EuclideanNorm() >= r + qr for q, qr in hs)


def add_via(board, p, drill, size):
    v = pcbnew.PCB_VIA(board)
    v.SetPosition(p); v.SetDrill(pcbnew.FromMM(drill)); v.SetWidth(pcbnew.FromMM(size))
    v.SetLayerPair(pcbnew.F_Cu, pcbnew.B_Cu); v.SetNet(board.FindNet('GND'))
    board.Add(v)


def fill(board):
    pcbnew.ZONE_FILLER(board).Fill(board.Zones())


def island_vias(board, drill=0.3, size=0.6):
    """One small via into each top or bottom GND pour island that has none,
    where the other outer layer is also clear."""
    gnd = board.FindNet('GND')
    vias = [v.GetPosition() for v in board.GetTracks() if isinstance(v, pcbnew.PCB_VIA) and v.GetNetCode() == gnd.GetNetCode()]
    pours = {z.GetLayer(): z for z in board.Zones() if z.GetZoneName() in ('GND pour top', 'GND pour bottom')}
    clear = pcbnew.FromMM(size / 2 + 0.2)
    room = {}
    for layer, z in pours.items():
        f = z.GetFilledPolysList(layer).CloneDropTriangulation()
        f.Deflate(clear, pcbnew.CORNER_STRATEGY_ROUND_ALL_CORNERS, pcbnew.FromMM(0.01))
        room[layer] = f
    n = 0
    hs = holes(board)
    for layer, z in pours.items():
        other = room[pcbnew.B_Cu if layer == pcbnew.F_Cu else pcbnew.F_Cu]
        f = z.GetFilledPolysList(layer)
        for i in range(f.OutlineCount()):
            o = f.Outline(i)
            if any(o.PointInside(v) for v in vias):
                continue
            bb = o.BBox()
            step = pcbnew.FromMM(0.25)
            done = False
            x = bb.GetLeft()
            while x <= bb.GetRight() and not done:
                y = bb.GetTop()
                while y <= bb.GetBottom() and not done:
                    p = pcbnew.VECTOR2I(x, y)
                    if room[layer].Contains(p) and o.PointInside(p) and other.Contains(p) and clear_of_holes(p, drill, hs):
                        add_via(board, p, drill, size)
                        hs.append((p, pcbnew.FromMM(drill / 2)))
                        vias.append(p)
                        n += 1
                        done = True
                    y += step
                x += step
    return n


def silk_text_boxes(board, margin):
    """Bounding boxes of the silkscreen text, front and back, grown by margin:
    a via drilled through a letter takes a bite out of it."""
    silk = (pcbnew.F_SilkS, pcbnew.B_SilkS)
    items = [d for d in board.GetDrawings() if isinstance(d, pcbnew.PCB_TEXT) and d.GetLayer() in silk]
    for fp in board.GetFootprints():
        items += [t for t in (fp.Reference(), fp.Value()) if t.IsVisible() and t.GetLayer() in silk]
        items += [t for t in fp.GraphicalItems() if isinstance(t, pcbnew.PCB_TEXT) and t.GetLayer() in silk]
    boxes = []
    for t in items:
        b = t.GetBoundingBox()
        b.Inflate(margin)
        boxes.append(b)
    return boxes


def stitch(board, pitch=4.0, drill=0.3, size=0.6):
    """GND stitching vias on a grid, wherever both outer GND pours have room
    for one (so they tie the pours to the In1 plane, and pour islands to the rest)."""
    gnd = board.FindNet('GND')
    clear = pcbnew.FromMM(size / 2 + 0.25)
    room = None
    for z in board.Zones():
        if z.GetZoneName() in ('GND pour top', 'GND pour bottom'):
            f = z.GetFilledPolysList(z.GetLayer()).CloneDropTriangulation()
            f.Deflate(clear, pcbnew.CORNER_STRATEGY_ROUND_ALL_CORNERS, pcbnew.FromMM(0.01))
            room = f if room is None else room
            if room is not f:
                room.BooleanIntersection(f)
    bb = board.GetBoardEdgesBoundingBox()
    hs = holes(board)
    text = silk_text_boxes(board, pcbnew.FromMM(size / 2 + 0.2))
    step = pcbnew.FromMM(pitch)
    n = 0
    x = bb.GetLeft() + step // 2
    while x < bb.GetRight():
        y = bb.GetTop() + step // 2
        while y < bb.GetBottom():
            p = pcbnew.VECTOR2I(x, y)
            if room.Contains(p) and clear_of_holes(p, drill, hs) and not any(b.Contains(p) for b in text):
                add_via(board, p, drill, size)
                hs.append((p, pcbnew.FromMM(drill / 2)))
                n += 1
            y += step
        x += step
    return n


def lengths(board):
    """Routed length of each net, mm."""
    out = {}
    for t in board.GetTracks():
        if not isinstance(t, pcbnew.PCB_VIA):
            out[t.GetNetname()] = out.get(t.GetNetname(), 0) + pcbnew.ToMM(t.GetLength())
    return out


def post(board):
    """Stitching vias, replacing any from an earlier run. The KiCad bindings
    misbehave after items are deleted, so the vias are added in a fresh process."""
    old = [t for t in board.GetTracks() if is_stitch(t)]
    ends = {(v.GetPosition().x, v.GetPosition().y) for v in old}
    old += [t for t in board.GetTracks() if not isinstance(t, pcbnew.PCB_VIA) and t.GetNetname() == 'GND'
            and not t.IsLocked() and (t.GetEnd().x, t.GetEnd().y) in ends and t.GetWidth() == pcbnew.FromMM(0.2)]
    for v in old:
        board.Remove(v)
    fill(board)
    board.Save(PCB)
    subprocess.run([sys.executable, os.path.abspath(__file__), '--stitch-add'], check=True)


def add_stitching():
    board = pcbnew.LoadBoard(PCB)
    print('stitching vias:', stitch(board))
    fill(board)
    print('island vias:', island_vias(board))
    fill(board)
    board.Save(PCB)


def stage(name, *args):
    """Each step that deletes board items runs in a process of its own: the
    KiCad bindings hand back broken objects after a delete."""
    subprocess.run([sys.executable, os.path.abspath(__file__), '--' + name] + list(args), check=True)


def export(dsn):
    # The router gets the board without the outer GND pours: with them it
    # counts a pad as connected through pour that later fills as an island,
    # so it must give every GND pad its own via to the In1 plane instead.
    board = pcbnew.LoadBoard(PCB)
    for z in [z for z in board.Zones() if z.GetZoneName() in ('GND pour top', 'GND pour bottom')]:
        board.Remove(z)
    if not pcbnew.ExportSpecctraDSN(board, dsn):
        sys.exit('DSN export failed')


def import_ses(ses):
    board = pcbnew.LoadBoard(PCB)
    if not pcbnew.ImportSpecctraSES(board, ses):
        sys.exit('SES import failed')
    fill(board)
    board.Save(PCB)


def report():
    L = lengths(pcbnew.LoadBoard(PCB))
    print('pair         P mm    N mm   diff')
    for p, n in PAIRS:
        a, b = L.get(p, 0), L.get(n, 0)
        print('%-10s %6.1f  %6.1f  %5.1f' % (p[:-1], a, b, abs(a - b)))


def main():
    a = sys.argv[1:]
    if a and a[0] == '--export':
        return export(a[1])
    if a and a[0] == '--import':
        return import_ses(a[1])
    if a and a[0] == '--stitch-add':
        return add_stitching()
    if a and a[0] == '--stitch':          # only the stitching vias, on the board as it is
        return post(pcbnew.LoadBoard(PCB))
    passes = a[0] if a else '40'
    os.makedirs(WORK, exist_ok=True)
    dsn, ses = os.path.join(WORK, 'elf2.dsn'), os.path.join(WORK, 'elf2.ses')
    stage('export', dsn)
    subprocess.run(['freerouting', '-de', dsn, '-do', ses, '-mp', passes, '--gui.enabled=false'], check=True)
    stage('import', ses)
    stage('stitch')
    report()


if __name__ == '__main__':
    main()
