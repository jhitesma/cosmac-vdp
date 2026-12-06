#!/bin/sh
# The bring-up board's checks and fabrication files:
#   DRC (fails on any error or unrouted connection), front and back renders,
#   Gerbers + drill zipped for JLCPCB, and 1:1 PDFs of each copper layer
#   (mirrored as the toner transfer or photo-resist film needs them).
# Run: bringup/pcb/fab.sh OUTDIR
set -e
d=$(dirname "$0"); out=${1:-build/bringup-pcb}; pcb="$d/cosmac-vdp-bringup.kicad_pcb"
mkdir -p "$out/gerbers"
kicad-cli pcb drc --format json --exit-code-violations --refill-zones -o "$out/drc.json" "$pcb" >/dev/null \
  || { python3 -c "import json,sys; d=json.load(open('$out/drc.json'))
for v in d['violations']+d.get('unconnected_items',[]): print('FAIL DRC', v['type'], '/'.join(i['description'] for i in v['items']))"; exit 1; }
echo "ok   DRC: no violations, nothing unrouted"
"$d/show.sh" "$out" && echo "ok   renders: $out/F.png $out/B.png"
kicad-cli pcb export gerbers --layers F.Cu,B.Cu,F.Mask,B.Mask,F.SilkS,B.SilkS,Edge.Cuts \
  --subtract-soldermask -o "$out/gerbers/" "$pcb" >/dev/null
kicad-cli pcb export drill --format excellon --excellon-separate-th -o "$out/gerbers/" "$pcb" >/dev/null
(cd "$out/gerbers" && rm -f ../cosmac-vdp-bringup-gerbers.zip && zip -q ../cosmac-vdp-bringup-gerbers.zip *)
echo "ok   Gerbers: $out/cosmac-vdp-bringup-gerbers.zip"
# home etching: copper at 1:1 with the board edge and small drill marks, for
# printing on film and laying printed side down on the copper. So the top is
# mirrored and the bottom isn't (seen through the board from above, the
# bottom is already its own mirror image). Positive (black = copper) for
# positive resist, negative for dry film.
for neg in "" "--negative"; do
  sfx=$([ -n "$neg" ] && echo "-negative" || echo "")
  kicad-cli pcb export pdf --mode-single --layers F.Cu,Edge.Cuts --black-and-white --drill-shape-opt 1 \
    --mirror $neg -o "$out/etch-top$sfx.pdf" "$pcb" >/dev/null
  kicad-cli pcb export pdf --mode-single --layers B.Cu,Edge.Cuts --black-and-white --drill-shape-opt 1 \
    $neg -o "$out/etch-bottom$sfx.pdf" "$pcb" >/dev/null
done
echo "ok   etching films (1:1; -negative for dry film): $out/etch-*.pdf"
