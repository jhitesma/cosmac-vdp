I'm picking up the cosmac-vdp project (COSMAC VDP: a modern DVI video
card for CDP1802 systems, RP2350B on a Waveshare Core2350B module).
Before we do anything else, read these files in order:

1. CLAUDE.md — commands, layout and the rules that matter
2. SPEC.md — the card's contract
3. plans/outstanding-questions.md — concerns ranked by severity; read
   Q-15's 2026-12-14/15 entries (the stripboard is built; its test plan)
   and Q-26 (the stripboard placer)
4. bringup/BUSCARD.md and bringup/bustest.py — the bus card and the
   stripboard's chips-out test plan (bringup/bustest.html,
   https://jhitesma.github.io/cosmac-vdp/bringup/bustest.html)

Then summarize:

- Where we left off (last commit: 81dc669; make test: pass). The user
  finished building the stripboard (no chips in). bustest.html gives the
  checks in order: continuity and shorts (75 nets, 258 neighbour pairs
  with expected ohms), bench voltages, then voltages in the Elf with
  power from Slot 5 pins 2 (+5 V) and 80 (GND), checked with a meter
  first; the card goes in Slot 1 or 2. The user's DM1-DM4 headers are
  taken by a MAX7219 matrix board. Jumpers: JP1, JP2, JP7, JP8 on for
  the Elf test; add JP5 (user's choice), SW3 = 2, J4 on N2 for first
  power-up; 1861 stays out.
- The user's Elf has C16-C20 unfitted near the slots; they plan to fit
  C16 (Slot 5) and C19/C20 (Slots 1/2). Their values and rails are
  unconfirmed (no AVI Rev D schematic found); the manual's parts list
  says. Not needed by the card (it has C7 and per-chip 100 nF).
- New this restart: the user installed KiCad skills and an MCP server
  to improve Claude's KiCad work. Find out what they offer before using
  them; relevant to the parked elf2-card branch (Q-17) and bringup/pcb/
  (Q-18).
- Still open: the guide's fitting order (Q-15 2026-12-14, logged only;
  revise after the build with the user's notes); the stripboard placer
  on local branch `stripboard-placer` (f1cada0), to spin off into its
  own Rust repo later (Q-26); the LIFE-5 PR to jhitesma/cosmac-color-life
  (Q-24); per-core slowest-line timing (Q-11). Offered, not answered:
  print C1 etc. as "100 nF (0.1 µF, marked 104)" in bus.html (the user
  misread 100 nF as 1 nF). `.vscode/` is untracked on purpose.

First thing to discuss: the readings from bustest.html, and what the
new KiCad tools can do.

Don't propose code yet. After your summary, ask me how to proceed.
