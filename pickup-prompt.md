I'm picking up the cosmac-vdp project (COSMAC VDP: a modern DVI video
card for CDP1802 systems, RP2350B on a Waveshare Core2350B module).
Before we do anything else, read these files in order:

1. CLAUDE.md — commands, layout and the rules that matter (new: the scene
   bench and bench agent)
2. SPEC.md — the card's contract (§2.2 layers, §3.2 bus timing)
3. plans/outstanding-questions.md — concerns ranked by severity; read
   Q-28 (blocking: the spec's bus timing) and Q-27 (its 2026-12-21 night
   entry: the renderer measured and fixed, and what still loses lines)

Then summarize:

- Where we left off. Last commit: d04bcf4 (pushed). Everything since is
  **uncommitted** (the user asked for no more commits until they say):
  the renderer rewrite (`firmware/src/vdp_render*.{c,h}`, pal565 doubled
  in `vdp_core.{c,h}`), the Q terminal's code in flash
  (`firmware/ld/`, `firmware/CMakeLists.txt`), fonts in flash
  (`tools/mkfontc.py`, `fonts.h`), console `k`/`U` and the main-loop
  timing in `main.c`, `video_hold` in `video.{c,h}`, `BALLSONLY` in
  `web/examples/out2.asm` and the Makefile, new tools
  (`tools/bench-agent.ps1`, `scene-bench.ps1`, `scene-snap.mjs`,
  `scene-sweep.mjs`, `console-log.ps1 -Every`), docs. make test: pass
  (52 ok). make fw: builds, ~1 KB of RAM to spare.
- The renderer: every layer type, bpp and scale now draws its worst case
  within two cores' time on the card (was 21 of 50 over; worst now 90 %,
  tiles at x1/x2). The balls scene went 64 -> 24 us a line and the user
  saw it clean. Results: `build/bench/final1.out`.
- What still loses lines: core 0's main loop. In a heavy scene (lines
  over 31.7 us, so core 0 must help) any main-loop pass over ~1 ms costs
  a few lines; a printf to USB can wait 75-750 ms for the PC. A design
  decision is open (Q-27): core 0 drawing from a low-priority interrupt,
  console output that never waits, and/or bounded main-loop tasks.
- Not yet checked on the Elf: the full out2 with this firmware, and the
  Q terminal (ReGIS/Tek) now running from flash (slower on an XIP miss).
- Still open from before: Q-28's 6.4 MHz and 200 ns drive time (the user
  treats missing the spec as a serious failure: blocking; any spec change
  is the user's call), the 'p'-dependent out2 glitch, the INP checker's
  06/07 artefact. (Fixed 2026-12-21: out2's brown Pixie ship on a loop,
  entries 0-15 now re-sent; out2 now resets and clears the screen first.)

Working notes: the bench agent (`tools\bench-agent.ps1` on Windows) lets
you flash and measure the card yourself: drop `build/bench/NAME.job`
(write .tmp then mv), wait for NAME.done, read NAME.out. Use it instead
of asking the user for each run. Measure on the card before claiming a
speed-up; the host only proves the pixels are right. The user wants
fixes, not only measurements, and steps one at a time with predictions.

Don't propose code yet. After your summary, ask me how to proceed.
