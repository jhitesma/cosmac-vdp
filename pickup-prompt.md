I'm picking up the cosmac-vdp project (COSMAC VDP: a modern DVI video
card for CDP1802 systems, RP2350B on a Waveshare Core2350B module).
Before we do anything else, read these files in order:

1. CLAUDE.md — commands, layout and the rules that matter
2. SPEC.md — the card's contract (v0.2)
3. plans/outstanding-questions.md — concerns ranked by severity

Then summarize:

- Where we left off (last commit: 196a2e5 on main, plus a session-wrap
  commit; make test: pass; make fw: builds). Last session (2026-12-03/04)
  worked out connecting the card to the user's AVI Elf II from its
  schematics (github.com/awasson/AVI-ELF-II): SPEC §3.3 "AVI Elf II" has
  the 86-pin bus pinout, port decoding of the main board, Hyperboard rev 1,
  ELF II SD Card, STG ELF 2K Disk and VIP Keyboard, and the decision
  (Q-03): P = 6 with main-board J4 on X23 serves the bare board and each
  card; the 1861 comes out when the VDP is in use. Then designed bring-up
  stage 2, the bus interface on perfboard: firmware/src/pins.h (GPIO map),
  bringup/buscard.py (netlist, checked against pins.h and the AVI
  schematic), bringup/BUSCARD.md, and bringup/checklist.html (every wire of
  the whole perfboard to tick off, published as the claude.ai artifact "VDP
  bus card wiring"). Bring-up taps the bus at the main board's DM2-DM4
  headers (the user won't solder into the empty slots; keys are soldered
  down, so no VIP Keyboard anyway): ports 2/3, no INT, no X23.
- Carry-over: Q-15's unconfirmed items (module VBUS input after a Schottky,
  74LVC06A/74AHCT245 power-off behaviour from the TI data sheets, current
  draw, how to reach DM2-DM4 among the keys); the bus-monitor firmware
  (BUSCARD.md step 3) is not written; the Core2350B1 is still on order
  (Q-02). Still open from before: GitHub #1 (CLKOUT) and #2 (bus timing) for
  SPEC v0.3 (Q-13, Q-14), Q-04 clock plan, Q-11, and the RP2350 firmware
  for SPEC v0.2. No rev-x tag exists: the bus card is an unbuilt design.
- First thing to discuss: what to do next while the board is on order:
  the TI data-sheet checks for Q-15, the bus-monitor PIO firmware against
  pins.h, or the replies on #1 and #2 (`gh issue view 1 --comments`,
  `gh issue view 2 --comments`) and SPEC v0.3.

Don't propose code yet. After your summary, ask me how to proceed.
