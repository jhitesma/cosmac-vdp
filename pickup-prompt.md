I'm picking up the cosmac-vdp project (COSMAC VDP: a modern DVI video
card for CDP1802 systems, RP2350B on a Waveshare Core2350B module).
Before we do anything else, read these files in order:

1. CLAUDE.md — commands, layout and the rules that matter
2. SPEC.md — the card's contract (v0.2)
3. plans/outstanding-questions.md — concerns ranked by severity (Q-17 above all)
4. pcb/elf2/README.md — the AVI Elf II card, routing and fab files

Then summarize:

- Where we left off: branch `elf2-card` (pushed; last commit before the
  session wrap: ac541ea; make test: pass). I've moved to another computer
  and pulled this branch. Last session (2026-12-04/05): the BOMs
  (`bringup/bom-tht.csv` for DigiKey/Mouser, `bom-pcb.csv` for JLCPCB,
  `bringup/BOM.md`), the cosmac-loader on the card (SPEC §3.4, Q-16), and
  the assembled AVI Elf II card in `pcb/elf2/`: netlist `card.py`, board
  generator `board.py` (RP2350B core copied from Raspberry Pi's reference
  board, `make pcb-new`), Freerouting pipeline `route.py`, and fab files
  `pcb/fab.py` (`make pcb-fab`: Gerbers, drill, BOM, CPL; full, partial
  and SMD-only sets).
- Routing is moving to Quilter (Q-17). Its result from the latest run is on
  this computer, not in git: it routed `build/elf2-export-placed/` (rebuild
  that with `make pcb-export-placed PLACE_FROM=...` if needed; the earlier
  Quilter snapshots it was placed from are on the first computer) using the
  class "JLCPCB 4-Layer (with power plane) | 6 mil / 6 mil" with via
  diameter 20 mil, hole 12 mil. The hard requirement: every hole ≥ 0.3 mm,
  else JLCPCB's price for five bare boards goes from $33 to $90. Also: all
  parts on the top; In1 GND only; In2 +3V3/+5V_BUS/+5V_MOD only; 0.2 mm
  hole to copper on every layer.
- Then, to bring it in (Q-17 Action): check the vias, refill the planes
  with our rules and fix broken necks, trim the planes off the edge tab,
  add back the outer GND pours and stitching (`route.py --stitch`), check
  the silkscreen, `make pcb` clean, commit it as `pcb/elf2/` board, then
  `make pcb-fab` and a JLCPCB quote (full SMD assembly, user fits J1 and
  the jumpers; Economic if single-sided). The repo's board is still the old
  Freerouting pass and fails DRC on 43 small holes until it's replaced.
- Still open from before: Q-15 items, the bus-monitor firmware, the firmware
  board file for the card (16 MB flash, PSRAM on GPIO 47) and the loader's
  USB CDC bridge (Q-16), impedance check with JLCPCB's calculator, ME6211
  dropout, an HDMI +5 V polyfuse, 74LVC8T245 for U4; GitHub #1/#2 for SPEC
  v0.3 (Q-13, Q-14). No rev-x tag yet: nothing has been ordered.

First thing to discuss: where the new Quilter snapshot is (I'll copy it
into `build/`), and checking it.

Don't propose code yet. After your summary, ask me how to proceed.
