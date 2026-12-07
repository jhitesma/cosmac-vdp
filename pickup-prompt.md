I'm picking up the cosmac-vdp project (COSMAC VDP: a modern DVI video
card for CDP1802 systems, RP2350B on a Waveshare Core2350B module).
Before we do anything else, read these files in order:

1. CLAUDE.md — commands, layout and the rules that matter
2. SPEC.md — the card's contract (v0.2; §3.4 the program loader, now
   with the DMA-load commands and memory map; §3.2 SW3 0/7 = off the bus;
   §4.3 data-port reads while BUSY)
3. plans/outstanding-questions.md — concerns ranked by severity
   (this session touched Q-04, Q-11, Q-13, Q-15, Q-17, Q-19, Q-20 and
   added Q-21 card memory, shelved; Q-22 USB power for the host, shelved;
   Q-23 the design review)
4. bringup/BUSCARD.md (stage 2, now with "What this build can test") and
   bringup/BREAKOUT.md (the interim TXB0108 wiring)

Then summarize:

- Where we left off (2026-12-07, main at the fw-f4 commit; make test:
  pass; make fw: builds cosmac_vdp.uf2 and cosmac_vdp_txb.uf2). Hardware: only the stage 1 perfboard exists
  (test pattern on HDMI works). Stage 2 parts are ordered (a spare of
  each chip), arriving in a few days to a week; the design they were
  ordered for is tagged `stage2-strip-v1`. Since then, "stripboard v2"
  (no new chips): 10 kΩ pull-downs on U5's inputs, 100 kΩ on N0-N2/TPB,
  host-power sense (U3 B8 -> GPIO 10), and a GPIO remap putting every
  bus line incl. /DMA_IN and /CLEAR in 20-46 (one PIO block, base 16),
  slow lines on 2-10, 39/45/46/11 kept for card memory. bus.html: 107
  cuts, 56 links, 36 jumpers, header P matched to the module pads, a
  second orientation check (strip 4 to RN1 pin 3). The user builds from
  the current bus.html, not the tag. The GitHub Pages site now has a
  work-in-progress landing page; the emulator moved to /emulator/.
- Firmware: all four steps written (Q-11; tags fw-f1, fw-f2, fw-f4).
  The whole card runs on the RP2350 in principle: fast span renderer on
  both cores (host-tested line for line against the reference), the bus
  in PIO with INP staging (replayed against the model in make test), DMA
  loading (tools/vdp-dmaload.py, SPEC §3.4 now defines its commands and
  memory map), a console (s, m, d, r). NOTHING of F3/F4 has run on
  hardware yet. INP answers start off (console d) until the bus monitor
  is checked (BUSCARD.md steps 1-6).
- Tabled until the current build is tested: driving the Elf II's clock
  from the card (Q-13 has the Elf's clock circuit and the experiment:
  pull A16, flying wire to CLOCK, U6's spare gate, ideally a 74HCT27).
  The parked elf2-card PCB (Q-17) needs the GPIO remap and the review's
  changes before it could be ordered.
- First thing to discuss: flashing cosmac_vdp_txb.uf2 on the perfboard
  (the power-on screen should replace the test pattern; `s` on the
  console gives render times and late lines), then the breakout test
  (wiring per BREAKOUT.md; its OE has no pull-up, so no board change is
  needed; the loader on the real Elf, then qterm.asm), and whether they
  found more TXB0108 boards.

Don't propose code yet. After your summary, ask me how to proceed.
