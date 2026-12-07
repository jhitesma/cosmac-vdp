I'm picking up the cosmac-vdp project (COSMAC VDP: a modern DVI video
card for CDP1802 systems, RP2350B on a Waveshare Core2350B module).
Before we do anything else, read these files in order:

1. CLAUDE.md — commands, layout and the rules that matter
2. SPEC.md — the card's contract (v0.2; changed 2026-12-07: §3.2 SW3 0/7
   = off the bus, §3.4 the DMA-load commands and memory map, §4.3
   data-port reads while BUSY, §6 the firmware's RGB565 and render-ahead)
3. plans/outstanding-questions.md — concerns ranked by severity (Q-11 the
   firmware plan and its review, Q-15 the bus card and breakout, Q-19 DMA
   loading, Q-04 clocks)
4. bringup/BREAKOUT.md (tonight's wiring) and bringup/BUSCARD.md
   ("Bring-up steps" 1-6, rewritten for the finished firmware)

Then summarize:

- Where we left off (2026-12-07, last commit cba24d4; make test: pass;
  make fw: builds cosmac_vdp.uf2 and cosmac_vdp_txb.uf2). The firmware is
  complete and tagged: fw-f1 (test pattern, Q terminal), fw-f2 (C core,
  host only), fw-f4 (the whole card: span renderer on both cores, bus in
  PIO, DMA loading, console s/m/d/r; F3 and F4 share main.c). An
  independent review found 7 bugs; all fixed in cba24d4 before the tag.
  NOTHING since fw-f1 has run on hardware. Stripboard tags:
  stage2-strip-v1 (as ordered), stage2-strip-v2 (current design); its
  parts arrive in a few days to a week.
- The user's plan for the evening, in this order:
  1. Open the board's console COM port (115200 8N1; the speed is ignored,
     but 1200 reboots it to BOOTSEL) on the stage 1 test-pattern build
     still flashed: one status line a second, 60 frames/s expected.
  2. Flash build/fw/cosmac_vdp_txb.uf2 (1200-baud touch, or picotool
     load -f -x; no BOOTSEL button needed) with nothing else wired: the
     blue power-on screen "COSMAC VDP v0.2  256K"; on the console `s`:
     "late" lines should be 0, and the slowest line's render time (of
     31.7 us) is the first real measurement of the renderer at 252 MHz
     and 1.20 V. A second COM port (the loader) should appear.
  3. Wire the WCMCU-0108 breakout per BREAKOUT.md (Elf powered before or
     with the module), cosmac-load keyin + send build/qterm.hex, run it:
     text on HDMI and the console.
  4. Send build/tekdemo.hex and run it: Tektronix 4014 graphics over Q
     (SPEC §3.5, experimental, Q-24): a green curve-stitched star drawn
     line by line, as build/tek.ppm from make test shows.
  5. Send build/regisdemo.hex and run it: ReGIS (DEC VT340 graphics) at
     4800 baud, which the card finds by itself; a colour picture, then
     text over it (BREAKOUT.md test 4; build/regis_m/regisdemo.ppm is the
     expected frame). Nobody on the cosmacelf list has shown ReGIS from an
     Elf on real hardware.
- Q-24: graphics over Q, in the model (the emulator shows tekdemo and
  regisdemo) and the firmware, byte-identical in make test: Tektronix
  4014 (tek.c) and a VT340 ReGIS subset (regis.c; plans/regis.md,
  plans/regis-reference.md). The Q decoder finds 1200/2400/4800 baud.
  Later: ReGIS shading/italics/reports, an xterm cross-check, Bob
  Kuczewski's port protocol once the bus works.
- First thing to discuss: the user's hardware results from the evening's
  steps above (the `s` output, the breakout loader, qterm, tekdemo,
  regisdemo at 4800 baud), and where any step failed.
- Then (user, next session): push the two Q-terminal graphics methods
  further with bigger demos, as out2.asm does for the card's own modes:
  what Tek 4014 and ReGIS can show at 1200-4800 baud from an 1802 (e.g.
  ReGIS macrographs replayed for animation, colour-map cycling via
  S(M...), filled scenes, Tek line art), what the subset would need for
  them (shading, italics, more speed), and keeping the model and firmware
  byte-identical in make test.

Don't propose code yet. After your summary, ask me how to proceed.
