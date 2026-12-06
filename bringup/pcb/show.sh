#!/bin/sh
# Render the bring-up board to PNG (front, back): show.sh OUTDIR
set -e
d=$(dirname "$0"); out=${1:-build/bringup-pcb}; mkdir -p "$out"
for side in F B; do
  kicad-cli pcb export svg --mode-single --fit-page-to-board --exclude-drawing-sheet \
    --layers Edge.Cuts,$side.Cu,$side.SilkS,F.Fab,F.CrtYd --theme user -o "$out/$side.svg" "$d/cosmac-vdp-bringup.kicad_pcb" >/dev/null
  rsvg-convert -w 1400 -b white "$out/$side.svg" -o "$out/$side.png"
done
