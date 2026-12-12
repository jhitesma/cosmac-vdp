I'm picking up the cosmac-vdp project (COSMAC VDP: a modern DVI video
card for CDP1802 systems, RP2350B on a Waveshare Core2350B module).
Before we do anything else, read these files in order:

1. CLAUDE.md — commands, layout and the rules that matter
2. plans/roadmap.md — the order of work (new 2026-12-12): stage 2 now,
   then the gate (an ELF II build of LIFE-4, and OUT 2, on hardware),
   then experiments (Q-25) before the final PCB
3. plans/outstanding-questions.md — concerns ranked by severity; Q-15
   (stage 2 and the breakout bring-up), Q-24 (LIFE-5), Q-25 (historic
   COSMAC video chips as card modes, an idea for later)
4. bringup/BUSCARD.md and bringup/bus.html (busguide.py) — the stripboard
   build, next
5. SPEC.md §3.5 — the Q terminal (changed 2026-12-12: a register reset
   from outside also resets the terminal)

Then summarize:

- Where we left off (last commit: the session wrap after 675aa64, pushed;
  make test: pass). On a real AVI ELF II through the interim TXS0108E
  breakout, the EF-line loader works and every Q demo runs, matching the
  emulator: qterm, tekdemo, tekscene, regisdemo, regisscene, LIFE-5 with
  all keys (Q at 4800 baud: 3 framing errors in 108,951 bytes;
  recordings: https://www.youtube.com/playlist?list=PLX9XPnw_PhqE).
  Fixed and pushed 2026-12-12, **not yet flashed to the board**:
  regisdemo starts with ESC c; the console's `r` (and /CLEAR,
  CTRL.RESET) resets the Q terminal so ReGIS shows again (flash the new
  `cosmac_vdp_txb.uf2`, resend regisdemo.hex).
- LIFE-5 in jhitesma/cosmac-color-life: branch `life5-cosmac-vdp-q`
  pushed (unit `variants/cosmac-vdp-q`, its source moved there; that repo
  now vendors this repo's model at af54a60 incl. qterm/regis/machine).
  **The PR isn't opened yet**: `gh` in the container isn't logged in
  (`! gh auth login`, or the user opens
  https://github.com/jhitesma/cosmac-color-life/compare/main...life5-cosmac-vdp-q;
  the description was drafted in the session's scratchpad: rewrite it
  from the branch's commit message if lost). After it merges: delete
  `tools/life5.py` and its staleness test here, mark
  `web/examples/life5.asm` as a copy, update CLAUDE.md (Q-24).
- Open from the hardware runs (Q-15): the loader needed the scope probe
  on B1 once (TXS0108E ringing; 100 pF on B1/B2 to try); one-off
  vertical stripes on HDMI; **slowest line 37-38 us of 31.7** under
  ReGIS/tekscene (0 late; wall-clock incl. interrupts; measure per core
  without them); edge ring peak 90 against an estimate of ~1 for LIFE-5
  (likely console printing stalling core 0); the both-edges skip in
  `qterm_rp.c` is a latent weakness.
- Next on hardware: the stripboard parts arrived; the minimal 74LVC06A +
  74LVC245A loader/Q test (Q-15) or straight to the stripboard (bus.html;
  its first step checks orientation in the slot). Normal
  `cosmac_vdp.uf2` with the real level shifters, not `_txb`.
- Setup: Windows, Git Bash, cosmac-loader at /d/gits/cosmac-loader with a
  .venv (`python bin/cosmac-load ... --clock-ef 3 --data-ef 1`; its
  defaults stay EF2/EF3, decided 2026-12-09); console
  `python -m serial.tools.miniterm COMx 115200` (console MI_00, loader
  MI_02).

First thing to discuss: the stripboard build (or the minimal test
first), and opening the LIFE-5 PR.

Don't propose code yet. After your summary, ask me how to proceed.
