I'm picking up the cosmac-vdp project (COSMAC VDP: a modern DVI video
card for CDP1802 systems, RP2350B on a Waveshare Core2350B module).
Before we do anything else, read these files in order:

1. CLAUDE.md — commands, layout and the rules that matter
2. SPEC.md — the card's contract (v0.2, plus §3.4 the program loader)
3. plans/outstanding-questions.md — concerns ranked by severity
4. bringup/BRINGUP.md and bringup/BUSCARD.md — the breadboard bring-up

Then summarize:

- Where we left off (2026-12-05, main; make test: pass). Main is the
  breadboard bring-up. Stage 1 (Core2350B + HDMI breakout + test pattern)
  has an interactive wiring guide, `bringup/hdmi.html`, generated from
  `wiring.py` by `hdmiguide.py`, live at
  https://jhitesma.github.io/cosmac-vdp/bringup/hdmi.html and as the
  private artifact "VDP HDMI wiring". Stage 2 (the perfboard Elf II bus
  card, with an Arduino Nano running cosmac-loader) has `BUSCARD.md` and
  the build checklist; the bill of materials is `bringup/bom-tht.csv`
  (`BOM.md`), brought over from the card branch along with SPEC §3.4 and
  the loader GPIO in `pins.h`.
- The assembled AVI Elf II card is on the `elf2-card` branch, NOT merged:
  routed (Quilter, fixed in KiCad), DRC clean, quoted at $156.49 for 5
  boards with Economic SMD assembly, parked until the breadboard bring-up
  proves the design (Q-17; that branch's pickup-prompt.md and
  pcb/elf2/ORDER.md say how to resume). Keep main's bringup/ and SPEC.md
  changes mergeable into it.
- Still open: Q-02 the module/bring-up on hardware, Q-15's unconfirmed
  items, the bus-monitor firmware (BUSCARD.md step 3), Q-16 loader items,
  GitHub #1 (CLKOUT) and #2 (bus timing) for SPEC v0.3 (Q-13, Q-14), Q-04
  clock plan, Q-11, and the RP2350 firmware for SPEC v0.2.
- First thing to discuss: the user's questions and ideas about the HDMI
  wiring guide page (bringup/hdmiguide.py + hdmiguide.in.html), then the
  stage 1 build itself.

Don't propose code yet. After your summary, ask me how to proceed.
