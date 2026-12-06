#!/usr/bin/env python3
"""Autoroute the bring-up board with Freerouting, then fill the pours and
report what matters for etching it at home.

The DSN given to Freerouting carries its own autoroute settings: vias are
dear and the top layer costs more than the bottom, so most tracks end up on
the solder side, where every through-hole joint can be soldered. The report
then counts vias (a wire through each, if the holes aren't plated) and
top-side joints under parts that sit flat on the board (sockets, headers),
which can't be soldered from above.

The board is saved in place: commit first, git is the undo.

Run with KiCad's Python: python3 bringup/pcb/route.py [passes]   (default 30)
                         python3 bringup/pcb/route.py --report"""
import os, re, subprocess, sys

import pcbnew

HERE = os.path.dirname(os.path.abspath(__file__))
PCB = os.path.join(HERE, 'cosmac-vdp-bringup.kicad_pcb')
WORK = os.path.join(HERE, '..', '..', 'build', 'bringup-pcb')
PAIRS = [('TMDS_D0P', 'TMDS_D0N'), ('TMDS_D1P', 'TMDS_D1N'), ('TMDS_D2P', 'TMDS_D2N'),
         ('TMDS_CKP', 'TMDS_CKN'), ('HSTX0', 'HSTX1'), ('HSTX6', 'HSTX7'), ('HSTX4', 'HSTX5'),
         ('HSTX2', 'HSTX3'), ('USB_DP', 'USB_DN')]   # HSTX0/1 feed D0, 6/7 D1, 4/5 D2, 2/3 CK
# parts whose body covers the top of their pads once fitted
FLAT = ('U1', 'U2', 'U3', 'U4', 'U6', 'U7', 'J1', 'J2', 'J6', 'SW3')

SETTINGS = """  (autoroute_settings
    (fanout off) (autoroute on) (postroute on) (vias on)
    (via_costs %(via)d) (plane_via_costs 5) (start_ripup_costs 100) (start_pass_no 1)
    (layer_rule F.Cu (active on) (preferred_direction horizontal)
      (preferred_direction_trace_costs %(top)s) (against_preferred_direction_trace_costs %(top_x)s))
    (layer_rule B.Cu (active on) (preferred_direction vertical)
      (preferred_direction_trace_costs 1.0) (against_preferred_direction_trace_costs 1.2))
  )
"""


def stage(name, *args):
    """Each step runs in a process of its own: the KiCad bindings hand back
    broken objects after items are deleted."""
    subprocess.run([sys.executable, os.path.abspath(__file__), '--' + name] + list(args), check=True)


def export(dsn):
    board = pcbnew.LoadBoard(PCB)
    # no pours (every GND pin gets a track) and no old routing; the locked
    # fanout stubs and the rule areas stay
    doomed = [z for z in board.Zones() if not z.GetIsRuleArea()] + \
             [t for t in board.GetTracks() if not t.IsLocked()]
    for item in doomed:
        board.Remove(item)
    if not pcbnew.ExportSpecctraDSN(board, dsn):
        sys.exit('DSN export failed')
    text = open(dsn).read()
    i = text.index('    (boundary')        # after the layers, which the settings name
    text = text[:i] + SETTINGS % {'via': 150, 'top': '2.5', 'top_x': '3.5'} + text[i:]
    open(dsn, 'w').write(text)


def import_ses(ses):
    board = pcbnew.LoadBoard(PCB)
    for t in [t for t in board.GetTracks() if not t.IsLocked()]:
        board.Remove(t)
    board.Save(PCB)
    board = pcbnew.LoadBoard(PCB)
    if not pcbnew.ImportSpecctraSES(board, ses):
        sys.exit('SES import failed')
    pcbnew.ZONE_FILLER(board).Fill(board.Zones())
    board.Save(PCB)


def report():
    board = pcbnew.LoadBoard(PCB)
    tracks = [t for t in board.GetTracks() if not isinstance(t, pcbnew.PCB_VIA)]
    vias = [t for t in board.GetTracks() if isinstance(t, pcbnew.PCB_VIA)]
    top = [t for t in tracks if t.GetLayer() == pcbnew.F_Cu]
    L = lambda ts: sum(pcbnew.ToMM(t.GetLength()) for t in ts)
    print('tracks %.0f mm (top %.0f mm), vias %d' % (L(tracks), L(top), len(vias)))
    # top-side joints under flat parts: a top track ending on one of their pads
    bad = []
    for fp in board.GetFootprints():
        if fp.GetReference() not in FLAT:
            continue
        for pad in fp.Pads():
            box = pad.GetBoundingBox()
            if any(t.GetNetCode() == pad.GetNetCode() and (box.Contains(t.GetStart()) or box.Contains(t.GetEnd()))
                   for t in top):
                bad.append('%s.%s' % (fp.GetReference(), pad.GetNumber()))
    print('top-side joints under flat parts: %d %s' % (len(bad), ' '.join(bad)))
    lens = {}
    for t in tracks:
        lens[t.GetNetname()] = lens.get(t.GetNetname(), 0) + pcbnew.ToMM(t.GetLength())
    print('pair            P mm   N mm  diff')
    for p, n in PAIRS:
        print('%-12s  %6.1f %6.1f %5.1f' % (p, lens.get(p, 0), lens.get(n, 0), abs(lens.get(p, 0) - lens.get(n, 0))))


def main():
    a = sys.argv[1:]
    if a and a[0] == '--export':
        return export(a[1])
    if a and a[0] == '--import':
        return import_ses(a[1])
    if a and a[0] == '--report':
        return report()
    passes = a[0] if a else '30'
    os.makedirs(WORK, exist_ok=True)
    dsn, ses = os.path.join(WORK, 'bringup.dsn'), os.path.join(WORK, 'bringup.ses')
    stage('export', dsn)
    subprocess.run(['freerouting', '-de', dsn, '-do', ses, '-mp', passes, '--gui.enabled=false'], check=True,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    stage('import', ses)
    stage('report')


if __name__ == '__main__':
    main()
