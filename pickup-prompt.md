I'm picking up the cosmac-vdp project (COSMAC VDP: a modern DVI video
card for CDP1802 systems, RP2350B on a Waveshare Core2350B module), on the
`elf2-card` branch: the assembled AVI Elf II card. This branch is PARKED
(2026-12-05) and not merged into main; main carries the breadboard
bring-up. Before we do anything else, read these files in order:

1. CLAUDE.md — commands, layout and the rules that matter
2. SPEC.md — the card's contract (v0.2)
3. plans/outstanding-questions.md — Q-17 above all
4. pcb/elf2/README.md — the card, its routing and the impedance check
5. pcb/elf2/ORDER.md — the JLCPCB order settings and the quote

Then summarize:

- Where we left off (2026-12-05): the card is routed and ready to order.
  `pcb/elf2/cosmac-vdp-elf2.kicad_pcb` is Quilter's snapshot 12, fixed in
  KiCad (README "Rev A status": In2 power only, 8 nets rerouted with
  Freerouting, planes refilled and cut off the tab, +5V_BUS band, core
  zones and GND pours restored, power tracks widened). `make pcb`: ERC
  clean, netlist matches card.py, DRC clean, 0 unrouted; every hole
  ≥ 0.3 mm; every part on top. Impedance checked with JLCPCB's calculator:
  ≈ 96-103 Ω; order with no impedance control (a "Special" stackup rules
  out Economic assembly).
- Quote: $156.49 for 5 boards with Economic SMD assembly (`make pcb-fab`,
  the `build/elf2-fab-smd/` set; J1, JP1-JP8 and shunts by hand). Why it's
  parked: the user won't order until the breadboard bring-up on main
  (stage 1 video, stage 2 bus card) proves the design.
- When we come back: merge main into this branch (main has moved on),
  re-run `make test` and `make pcb`, check the placement against the Elf II,
  rebuild `make pcb-fab`, re-quote (stock and prices move), order.
- Still open: Q-15 items, the card's firmware board file (16 MB flash,
  PSRAM on GPIO 47), the loader's USB CDC bridge (Q-16), ME6211 dropout,
  an HDMI +5 V polyfuse, 74LVC8T245 for U4; GitHub #1/#2 for SPEC v0.3
  (Q-13, Q-14). No rev-x tag: nothing has been ordered.

Don't propose code yet. After your summary, ask me how to proceed.
