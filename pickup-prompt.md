I'm picking up the cosmac-vdp project (COSMAC VDP: a modern DVI video
card for CDP1802 systems, RP2350B on a Waveshare Core2350B module).
Before we do anything else, read these files in order:

1. CLAUDE.md — commands, layout and the rules that matter
2. plans/roadmap.md — stage 2 now, then the gate (an ELF II build of
   LIFE-4, and OUT 2, on hardware), then experiments (Q-25)
3. plans/outstanding-questions.md — Q-15's entries from 2026-12-12/13:
   six pre-build reviews of the stripboard guide and what changed
4. bringup/BUSCARD.md — the bus card and its bring-up steps (step 0:
   before power)
5. bringup/busguide.py — the stripboard layout generator (bodies,
   routed links, decoupling loops, FEEDS) behind bringup/bus.html

Then summarize:

- Where we left off (last commit: the session wrap after 73d7cf9; make
  test: pass). The stripboard guide
  (https://jhitesma.github.io/cosmac-vdp/bringup/bus.html) passed six
  Fable reviews (the first caught U2-U5 drawn backwards): 115 cuts (6
  knife), 60 routed links, U5 on the user's 0.6 in adapter on two 1x7
  female headers with R23/R24 flat under it, decoupling caps at their
  chips with their own return links, U4 fed straight from PWR. **The
  user has made and beeped all 115 cuts** (photos checked against the
  cut map: all present, none extra).
- Next at the bench: links (in the list's order: each goes in after any
  it lies over; they may run on either side), then resistors, diodes
  and caps (standing or flat as each step says), sockets, headers,
  jumpers; then the guide's Before-power list (cosmac_vdp.uf2 not _txb,
  shorts, +5 V against every S/T pin with S10 reading ~0.2 V on diode
  test, supplies at each socket with chips out), then BUSCARD.md's
  bring-up steps. U2-U5 notch right, U6 left.
- Still open: the LIFE-5 PR to jhitesma/cosmac-color-life (branch
  `life5-cosmac-vdp-q` pushed; `gh` in the container not logged in);
  after it merges, drop tools/life5.py here (Q-24). The slowest-line
  figure (37-38 us of 31.7 under ReGIS, wall-clock) still to measure
  per core without interrupts (Q-15/Q-11).
- The user builds on Windows; can run links and parts on either side of
  the board, solders on the copper side; uses 30 AWG wire-wrap and
  silicone wire by preference (not required).

First thing to discuss: how the links and parts went, and any readings
from the Before-power list.

Don't propose code yet. After your summary, ask me how to proceed.
