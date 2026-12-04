#!/usr/bin/env python3
"""Fabrication files for JLCPCB: Gerbers + drill (zipped), BOM and CPL, and
all of them in one zip.

Plots the zone fills stored in the board (it doesn't refill them), so the
board should come straight from KiCad or the router with its zones filled.
The BOM is bringup/bom.py's bom-pcb.csv, less the lines JLCPCB can't place
(no LCSC number or no designator: the hand-fitted shunts); the CPL lists the BOM's parts only.

With --partial, JLCPCB places only PARTIAL (the parts that are hard to
solder by hand) and the rest are left off the BOM and CPL, to be fitted by
hand.

With --smd, JLCPCB places every surface-mount part and the through-hole
ones (THT: the J1 header and the jumpers) are fitted by hand.

Run: python3 pcb/fab.py BOARD.kicad_pcb BOM.csv OUTDIR [--partial | --smd]"""
import csv, os, shutil, subprocess, sys, zipfile

# Hard by hand: the QFN, 0402s, no-lead and fine-pitch parts, the crystal
# (pads underneath), the 0.5 mm HDMI and USB-C connectors.
PARTIAL = {'U1', 'L1', 'Y1', 'U8', 'U9', 'J2', 'J6'}
THT = ('PinHeader', 'IDC-Header')     # footprints JLCPCB would fit by hand
LAYERS = 'F.Cu,In1.Cu,In2.Cu,B.Cu,F.Paste,B.Paste,F.SilkS,B.SilkS,F.Mask,B.Mask,Edge.Cuts'


def main(board, bom, out, partial=False, smd=False):
    name = os.path.splitext(os.path.basename(board))[0]
    g = os.path.join(out, 'gerbers')
    shutil.rmtree(out, ignore_errors=True)
    os.makedirs(g)
    run = lambda *a: subprocess.run(['kicad-cli', 'pcb', 'export'] + list(a) + [board], check=True, capture_output=True)
    run('gerbers', '-o', g + '/', '-l', LAYERS, '--subtract-soldermask')
    run('drill', '-o', g + '/', '--format', 'excellon', '-u', 'mm', '--excellon-separate-th')
    for f in os.listdir(g):   # name files by type, not by the board's layer names (a router may rename those)
        ext = os.path.splitext(f)[1]
        new = name + ('-' + f.rsplit('-', 1)[1] if ext == '.drl' else ext)
        os.rename(os.path.join(g, f), os.path.join(g, new))
    with zipfile.ZipFile(os.path.join(out, name + '-gerbers.zip'), 'w', zipfile.ZIP_DEFLATED) as z:
        for f in sorted(os.listdir(g)):
            z.write(os.path.join(g, f), f)

    rows = [r for r in csv.DictReader(open(bom)) if r['LCSC Part #'].strip() and r['Designator'].strip()]
    if partial:
        keep = []
        for r in rows:
            ds = [d.strip() for d in r['Designator'].split(',')
                  if d.strip() in PARTIAL or '0402' in r['Footprint']]
            if ds:
                keep.append(dict(r, Designator=','.join(ds), Quantity=str(len(ds))))
        rows = keep
    if smd:
        rows = [r for r in rows if not r['Footprint'].startswith(THT)]
    refs = {d.strip() for r in rows for d in r['Designator'].split(',') if d.strip()}
    with open(os.path.join(out, name + '-bom.csv'), 'w', newline='') as f:
        w = csv.DictWriter(f, fieldnames=list(rows[0].keys()))
        w.writeheader()
        w.writerows(rows)

    pos = os.path.join(out, 'pos.csv')
    run('pos', '-o', pos, '--format', 'csv', '--units', 'mm', '--side', 'both')
    placed = set()
    with open(os.path.join(out, name + '-cpl.csv'), 'w', newline='') as f:
        w = csv.writer(f)
        w.writerow(['Designator', 'Mid X', 'Mid Y', 'Layer', 'Rotation'])
        for r in csv.DictReader(open(pos)):
            if r['Ref'] in refs:
                placed.add(r['Ref'])
                w.writerow([r['Ref'], r['PosX'] + 'mm', r['PosY'] + 'mm',
                            'Top' if r['Side'] == 'top' else 'Bottom', r['Rot']])
    os.remove(pos)
    with zipfile.ZipFile(os.path.join(out, name + '-jlcpcb.zip'), 'w', zipfile.ZIP_DEFLATED) as z:
        for f in sorted(os.listdir(g)):
            z.write(os.path.join(g, f), f)
        for f in (name + '-bom.csv', name + '-cpl.csv'):
            z.write(os.path.join(out, f), f)
    if refs - placed:
        sys.exit('in the BOM but not on the board: ' + ', '.join(sorted(refs - placed)))
    sides = {}
    for r in csv.DictReader(open(os.path.join(out, name + '-cpl.csv'))):
        sides.setdefault(r['Layer'], []).append(r['Designator'])
    print('%s: %d BOM lines, %d parts placed (%s)' % (out, len(rows), len(placed),
          ', '.join('%s %d' % (k, len(v)) for k, v in sorted(sides.items()))))
    if 'Bottom' in sides:
        print('bottom side:', ', '.join(sorted(sides['Bottom'])))


if __name__ == '__main__':
    main(*sys.argv[1:4], partial='--partial' in sys.argv, smd='--smd' in sys.argv)
