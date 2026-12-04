# COSMAC VDP card for the AVI Elf II

An assembled SMD card for the Elf II's 86-pin bus: the circuit of
`bringup/buscard.py`, with an RP2350B on the board in place of the
Core2350B module, HDMI and USB-C, and the program loader of SPEC §3.4.
It's rev A and still a draft: placed, not routed.

| File | What it is | Edit it? |
|---|---|---|
| `card.py` | The netlist: every part, pin and net, with LCSC numbers. Writes the schematic and checks it | **Yes**, for any circuit change |
| `cosmac-vdp-elf2.kicad_sch` | Generated schematic: each pin carries a net label | No: regenerate it (`make pcb`) |
| `board.py` | Makes the starting board: outline, footprints, nets, placement, planes | Only to start over |
| `cosmac-vdp-elf2.kicad_pcb` | The layout | Yes, in KiCad. After a circuit change: *Tools → Update PCB from Schematic* |
| `cosmac_vdp.pretty/`, `cosmac_vdp.kicad_sym` | Project footprints and the Elf II bus symbol | Generated ones (`ELF2_Bus_Edge_86`, the symbol) are overwritten by `card.py` |

```
make pcb      # regenerate the schematic, KiCad ERC, netlist check, DRC
make test     # includes card.py --check (skipped without KiCad's libraries)
```

`card.py` checks:

- every net has two or more pins;
- the RP2350B's GPIO match `firmware/src/pins.h`, so one firmware runs on
  the module and on this card;
- P1's pins match the AVI main board's bus;
- every fitted part has an LCSC number.

`make pcb` then has KiCad confirm that the drawn schematic has no ERC
errors, and that the netlist it extracts is exactly `card.py`'s.

## The card

- **Outline:** 177.8 × 65 mm, plus the edge tab, which is 111.506 ×
  9.017 mm and starts 33.401 mm from the left. The width and tab are the AVI
  prototyping card's; the card is about half its height.
- **Edge fingers:** 1.397 × 8.89 mm on a 2.54 mm pitch. Odd pins are on
  the back and even pins on the front (component side). Seen from the
  front, pin 1/2 is at the right end. All of this was measured from the AVI
  Gerbers, which also name the net on each pad of the main board's
  connector. Order **gold fingers, ENIG, 30° bevel**. Nothing goes on the
  tab: no pours, no vias.
- **Jumpers:** they stand upright, 8 mm apart along the top edge. Each has
  its function and JP number on the silkscreen, grouped as TO BUS (INT,
  FLAG), PULL-UPS, RESET, X23 and LOADER (LD CLK on EF3, LD DAT on EF1).
  The port switch is marked with its bit weights, 1, 2 and 4 (ON = 1).
  Settings for the Elf II are in `bringup/BUSCARD.md`.
- **Silkscreen hints:** the front has the Elf II setup notes under the
  jumpers, the loader options, the port key and a title. The back has J1's
  pinout, row by row beside its pins, plus the port and jumper settings,
  the loader command and how to update the firmware. They're in
  `board.py` (FRONT_NOTES, BACK_NOTES): keep them in step with BUSCARD.md
  and SPEC.md.
- **J1 is fitted,** so the card can serve other hosts over a cable. Its
  pin 2 is the bus 5 V, so the silkscreen warns against feeding 5 V into
  J1 while the card is in a slot.
- **Connectors:** HDMI and USB-C sit on the right-hand end, which faces the
  back of the Elf II when the card is in a slot with its components facing
  right. J1 (the SPEC header, for a cable host) is on the left end. The
  jumpers, the port switch, the buttons and the SWD/UART headers are along
  the top edge.
- **Layers:** 4 (JLCPCB JLC04161H-7628): signal, GND, +3V3, signal. Both
  outer layers have ground pours.
- **RP2350B:** follows Raspberry Pi's RP2350B minimal design R4-S1 (MIT
  licence). The chip and core-inductor footprints are copied from it.
  The inductor's dot (pad 1) goes to +1V1, as on that board, and it must
  be placed exactly the way round it is there. The crystal is the
  reference's ABM8-272-T3, with 15 pF load caps and 1 kΩ on XOUT.
- **Program loader:** U5's spare open-drain inverters drive /EF3 and /EF1,
  through JP7 and JP8. Q (bus pin 18) comes in on U3's spare channel.

## Routing

```
make pcb-new     # start the board over: card.py's parts, placement, the RP2350B core
make pcb-route   # Freerouting, GND stitching, DRC (about 2 minutes)
```

`board.py` copies the RP2350B core from Raspberry Pi's reference board
(fetched by make and checked against its SHA-256). That covers the
regulator, crystal, decoupling, flash and USB parts, their tracks and vias,
and the board's small copper zones. The tracks are locked, so the
autorouter keeps them, and two details are added as locked tracks:

- **the +1V1 ring** around U1's centre pad (the router can't see zones, and
  routed through it);
- **VREG_LX's joint** to L1, whose 0.3 mm zone neck doesn't fill under our
  clearances.

`route.py` routes everything else on a copy of the board without the outer
GND pours, so every GND pad gets its own via to the In1 plane. Then it adds
GND stitching vias on a 4 mm grid, and one into any pour island without a
via.

Rev A status, 2026-12-04: the board here is a Freerouting pass, to be
replaced by a Quilter route. It fails DRC on 43 holes under 0.3 mm since
the rule above was added (its stitching and core vias). Before that it was
DRC clean with 0 unrouted. It's an
autorouted first pass: 492 vias and about 8 m of track, with long diagonal
runs. HSTX pairs are within 3 mm, and TMDS pairs within 19 mm (about
120 ps, well inside DVI's 0.15-bit intra-pair skew budget of about
600 ps). To review or redo before ordering:

- the router joined the +5 V fingers 2-4 (front) and 1-3 (back) with a
  track across the tab: move those joints onto the card body;
- tidy the long diagonal runs, or reroute (Q-17: Quilter is an option);
- impedance: HDMI pairs are 0.2/0.2 mm (about 100 Ω on JLC04161H-7628 by
  IPC-2141; check with JLCPCB's calculator).

## Routing with an outside router

`make pcb-export` writes `build/cosmac-vdp-elf2-unrouted.zip`: the project
with every part placed, nothing routed except the RP2350B core, and the
parts that must not move locked. Locked are P1, J1, J2 (HDMI), J6 (USB-C),
J3, J4, SW1-SW3, D4, the jumpers, and the core copied from Raspberry Pi
(U1, L1, Y1, U12 and their passives). Tell the router:

- **Stackup:** 4 layers, JLCPCB JLC04161H-7628, 1.6 mm. In1 is a solid GND
  plane and In2 a +3V3 plane: no signals on either.
- **Rules:** 0.1 mm minimum track and space; **every hole 0.3 mm or more**,
  vias 0.45/0.3 mm minimum (0.5/0.3 default); 0.2 mm from any hole to other
  copper on every layer, planes included; 0.25 mm hole to hole; 0.3 mm
  copper to the board edge. A via hole under 0.3 mm moves the board to a
  dearer JLCPCB process (4-wire Kelvin test, TG155): about $33 → $90 for
  five bare boards. So the RP2350B core's vias and U1's thermal vias are
  drilled 0.3 mm, not the reference's 0.25 mm.
- **The edge tab:** nothing on it but the fingers. No tracks, vias or
  pour. Tracks join each finger at its top end, on the card body.
- **Differential pairs:** TMDS_D0/D1/D2/CK and HSTX_D0/D1/D2/CK (P/N),
  100 Ω; USB_DP/USB_DN and USB_DP_C/USB_DN_C, 90 Ω. Keep each pair
  together.
- **Keep:** every locked track, via and zone around U1. Don't route under
  U1, inside its ring of pins.

For a JLCPCB quote or order, `make pcb-fab` writes `build/elf2-fab/`: the
Gerber and drill zip, the BOM (bom-pcb.csv without the hand-fitted shunts)
and the CPL, separately and all in one zip (`-jlcpcb.zip`).
`build/elf2-fab-partial/` has the same board with a BOM and CPL for
partial assembly: JLCPCB fits only what's hard by hand (U1, the crystal,
L1, the 0402s, the USON ESD chips, HDMI and USB-C, all on the top) and the
rest is soldered by hand. `build/elf2-fab-smd/` has every SMD part
assembled and leaves the through-hole J1 and jumpers to fit by hand. Set `FAB_PCB=path/to/board.kicad_pcb` for a board that isn't
yet in the repo. It plots the zone fills as stored, so refill first.

`make pcb-export-placed PLACE_FROM=board.kicad_pcb` writes
`build/elf2-export-placed/`: the same, with the parts placed as on another
board (a placer's earlier run), all on the top side, to route only.
`PLACE_OVERRIDE` in `board.py` fixes parts whose place won't do.

Bring the result back as the routed `.kicad_pcb`. `make pcb` then checks
it: KiCad's netlist must still be card.py's, and DRC must be clean.

## Next

1. **Check the placement** against the Elf II itself.
2. **A routing pass worth ordering:** tidy this one in KiCad, or try a
   better router (Q-17).
3. **Firmware:** a board file for the card (16 MB flash, PSRAM on GPIO 47),
   and the loader bridge on a second USB serial interface (Q-16).
