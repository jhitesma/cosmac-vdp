I'm picking up the cosmac-vdp project (COSMAC VDP: a modern DVI video
card for CDP1802 systems, RP2350B on a Waveshare Core2350B module).
Before we do anything else, read these files in order:

1. CLAUDE.md — commands, layout and the rules that matter
2. SPEC.md — the card's contract (§3.4 the loader, §3.5 the Q terminal)
3. plans/outstanding-questions.md — concerns ranked by severity; Q-15's
   entries from 2026-12-08 to 2026-12-11 are the breakout bring-up
4. bringup/BREAKOUT.md — the interim level-shifter breakout (the chip is
   a TXS0108E; screen each board; the CDP1861 comes out)
5. bringup/BUSCARD.md and bringup/bus.html (busguide.py) — the
   stripboard build, next

Then summarize:

- Where we left off (last commit: 9fdbc2e, then this wrap; make test: pass; firmware
  unchanged, `cosmac_vdp_txb.uf2` on the board). **On the real Elf II
  through the breakout:** the EF-line loader works (`--clock-ef 3
  --data-ef 1`; cosmac-loader keeps its EF2/EF3 defaults, decided
  2026-12-09), qterm text, and regisdemo and regisscene run; the Q
  terminal is clean (2 framing errors in 35,262 bytes at 4800 baud
  during regisscene, edge ring peak 101 of 1024). Yesterday's Q noise was
  a loose wire. The translucent, tearing ball in regisscene is by design
  and the emulator shows the same.
- Open from the hardware runs (Q-15): the loader only loaded with the
  scope probe on B1 (TXS0108E ringing; try 100 pF on B1/B2 to GND);
  one-off vertical stripes over the first regisdemo picture, gone after
  a reset (DVI link or the capture device); **slowest line 38 us of
  31.7 during regisscene** (0 late; wall-clock, interrupts included;
  measure per core without interrupts before trusting the margin); the
  latent both-edges skip in `qterm_rp.c` (`on_edge` drops a real edge on
  a bounce; reading the pin's level in the ISR would fix it).
- tekdemo and tekscene work too (2026-12-12; tekscene: 2 framing
  errors in 42,938 bytes at 4800 baud, slowest line 38 us, 0 late). LIFE-5 runs too (ring peak 90 against an estimate of
  ~1: probably console printing stalling core 0; Q-15). All its keys (0 counter, 1 new soup, 2
  background, 3 colour) work as in the emulator. Next: the stripboard
  (DigiKey parts arrived; bus.html's first step checks the board's
  orientation in the slot). A minimal 74LVC06A + 74LVC245A loader/Q test
  is planned in Q-15 if wanted first.
- Fixed 2026-12-12, not yet on the board (flash the new
  `cosmac_vdp_txb.uf2`, `make demo` for regisdemo.hex): regisdemo now
  starts with ESC c; a register reset (console `r`, CTRL.RESET, /CLEAR)
  now resets the Q terminal too (SPEC §3.5), so ReGIS shows again.
- Setup: Windows, Git Bash, cosmac-loader at /d/gits/cosmac-loader with
  a .venv (`python bin/cosmac-load ...`); console via
  `python -m serial.tools.miniterm COMx 115200` (console MI_00, loader
  MI_02; numbers change on replug).
- Later: the LIFE-5 PR to jhitesma/cosmac-color-life; `gh` in the
  container isn't logged in (`! gh auth login`).

First thing to discuss: the stripboard build (screen, and the
console's `s` line), then the stripboard.

Don't propose code yet. After your summary, ask me how to proceed.
