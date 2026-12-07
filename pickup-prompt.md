I'm picking up the cosmac-vdp project (COSMAC VDP: a modern DVI video
card for CDP1802 systems, RP2350B on a Waveshare Core2350B module).
Before we do anything else, read these files in order:

1. CLAUDE.md — commands, layout and the rules that matter
2. SPEC.md — the card's contract (v0.2; §3.4 the program loader, whose
   DMA paragraph was rewritten this session)
3. plans/outstanding-questions.md — concerns ranked by severity
   (this session touched Q-04, Q-11, Q-13, Q-15, Q-17, Q-19, Q-20 and
   added Q-21 card memory, shelved; Q-22 USB power for the host, shelved;
   Q-23 the design review)
4. bringup/BUSCARD.md (stage 2, now with "What this build can test") and
   bringup/BREAKOUT.md (the interim TXB0108 wiring)

Then summarize:

- Where we left off (2026-12-07, main at the session-wrap commit after
  cd0ec9c; make test: pass, 36 checks; make fw: builds cosmac_vdp.uf2
  and cosmac_vdp_txb.uf2). Hardware: only the stage 1 perfboard exists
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
- Firmware plan F1-F4 (Q-11); the firmware as a whole is NOT done: the
  card runs on the RP2350 only after F3. F1 done, untested on hardware: the Q
  terminal (web/examples/qterm.asm sends text on Q at 1200 baud; the card
  shows it on HDMI and the USB console) and the TXB0108 build of the
  loader. F2 done: firmware/src/vdp_core.c, a C port of model/vdp.js,
  bit-exact with the model on all conformance programs and three demos
  (trace replay in make test). Next: F3, the core on the RP2350 with
  line-by-line rendering on core 1 (span renderers, same replay test),
  then F4 with the stripboard.
- Tabled until the current build is tested: driving the Elf II's clock
  from the card (Q-13 has the Elf's clock circuit and the experiment:
  pull A16, flying wire to CLOCK, U6's spare gate, ideally a 74HCT27).
  The parked elf2-card PCB (Q-17) needs the GPIO remap and the review's
  changes before it could be ordered.
- First thing to discuss: the user's breakout test (wiring per
  BREAKOUT.md; its OE has no pull-up, so no board change is needed, the loader on the real Elf, then qterm.asm), whether
  they found more TXB0108 boards, and whether to start F3.

Don't propose code yet. After your summary, ask me how to proceed.
