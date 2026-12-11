I'm picking up the cosmac-vdp project (COSMAC VDP: a modern DVI video
card for CDP1802 systems, RP2350B on a Waveshare Core2350B module).
Before we do anything else, read these files in order:

1. CLAUDE.md — commands, layout and the rules that matter
2. SPEC.md — the card's contract (§3.4 the loader, §3.5 the Q terminal)
3. plans/outstanding-questions.md — concerns ranked by severity; Q-15's
   entries from 2026-12-08 to 2026-12-11 are the breakout bring-up
4. bringup/BREAKOUT.md — the level-shifter breakout (the chip is a
   TXS0108E, not a TXB0108; screen each board first; 1861 out)
5. firmware/src/qterm.c and qterm_rp.c — how Q edges become bytes

Then summarize:

- Where we left off (last commit: 24978e2 plus a session-wrap commit of notes; make test: pass; no
  firmware change since fw-f4's renderer fix, `cosmac_vdp_txb.uf2` on the
  board). **The EF-line loader works on the real Elf II** (2026-12-11):
  qterm.hex loads with `--clock-ef 3 --data-ef 1` through WCMCU board 4
  (boards 1-3 were dead TXS0108Es) and its text reaches HDMI and the
  console. Two problems remain: cosmac-load still says it didn't see Q at
  the end of the load, and **the Q terminal is noisy: 2438 framing
  errors in 31,617 bytes**, nearly all a 1 bit read as 0 right after a 0
  bit (the Q-on to Q-off change seen late), CR/LF lost. Edge ring peak
  27-34 of 1024, baud found 1200.
- The user scoped A3 and B3 and they look the same, so the TXS0108E
  ringing theory isn't shown. Candidates (Q-15): the edge's shape at pad
  6 against 1802 pin 4 at a fine time base; the decoder or the GPIO ISR
  timestamping (core 0); the Elf's bit timing. A cheap hardware test is
  ready: Q through a 10k/20k divider to pad 6, bypassing the breakout.
- Also seen: slowest line 26-28 us of 31.7 with text scrolling (16 us on
  a still screen), core 0 drawing ~18 % of lines. No late lines, thin
  margin; worth finding later.
- Setup: Windows, Git Bash, cosmac-loader at /d/gits/cosmac-loader with
  a .venv (`python bin/cosmac-load ...`), console via
  `python -m serial.tools.miniterm COMx 115200` (console MI_00, loader
  MI_02; numbers change on replug). The slow wire test and the EF
  display program are in Q-15. cosmac-loader stays on EF2/EF3 by default
  (decided 2026-12-09); this setup overrides on the command line.
- The stripboard parts (74LVC06A, 74LVC245A, ...) arrive Tuesday; a
  minimal loader + Q test with them is planned in Q-15 (normal
  `cosmac_vdp.uf2`).
- After Q is clean: tekdemo, regisdemo/regisscene, life5 on hardware,
  then the LIFE-5 PR to jhitesma/cosmac-color-life.

First thing to discuss: how to find where the Q errors come from (what
to scope, or what to read in qterm.c first).

Don't propose code yet. After your summary, ask me how to proceed.
