I'm picking up the cosmac-vdp project (COSMAC VDP: a modern DVI video
card for CDP1802 systems, RP2350B on a Waveshare Core2350B module).
Before we do anything else, read these files in order:

1. CLAUDE.md — commands, layout and the rules that matter
2. SPEC.md — the card's contract
3. plans/outstanding-questions.md — concerns ranked by severity; read
   Q-15's 2026-12-19/20 entry (stage 2 on the Elf II), Q-27 (late lines
   during blits), Q-19's 2026-12-20 note (DMA loading) and Q-18's Copper
   note
4. bringup/BUSCARD.md (bring-up steps, console keys) and
   firmware/src/bus.c (the bus service, INP staging)

Then summarize:

- Where we left off (last commit: b5daaa9; make test: pass; make fw:
  builds). Stage 2 runs on the user's Elf II: writes, single INP reads
  (all 8 bits), blitter, /INT and /FLAG, tiles, bounce, the Q terminal
  and the web loader (cosmac-loader.hitesman.com on COM7) all proven.
  The firmware now starts with INP answers on; console `p` clears VRAM
  (an Elf reset keeps it); `s` checks every INP answer against the bus.
- The open fault (Q-15): sustained INP from the card upsets the Elf.
  out2.asm breaks at "title zoom"; bringup/hwtest/vdatatest.asm counts
  errors in bursts and the 1802 runs astray, yet the card saw 0 wrong
  bytes on the bus in 116,955 reads, and with INP answers off the 1802
  runs clean. Ruled out: stale BUSY at blit start (fixed anyway), sliced
  blits, the 80 ns confirm delay. Suspected: electrical disturbance from
  U4's drive over this build's loose Dupont bundle and long power/ground
  wires, or a drive outside the INP window. A Fable review of this was
  asked for at the end of the session; its findings may be in the
  conversation or still to be relayed.
- Next on the bench (user): the multi-channel scope on OE5_N (U4 pin 19)
  against /MRD, TPB and the Elf's clock during vdatatest; a DMA load
  (JP9, tools/vdp-dmaload.py) checked by a self-checking image, to be
  written; life5's dark right-hand edges on colour blocks seen through a
  USB capture dongle, to check on a real monitor. Also unchecked: whether
  the DOUT3/DOUT5 swap is in the jumpers (crossed back at S4/S6) or the
  perfboard wires from pads 34/36.
- Also open: Q-27, late lines (slowest line 230-470 us of 31.7) while
  out2 blits: service() runs the blitter on core 0. Copper KiCad trials
  (bringup/pcb-copper, bringup/pcb-smd) are untracked on purpose, to be
  committed separately; the elf2-card branch's DSIC03LS courtyard needs
  fixing (Q-18 note). videos/ (bench recordings) and .vscode/ stay out
  of git.

The first thing to be ready to discuss: the scope plan for the INP
upset, and how much to chase it on this test build versus the fabbed
card. Don't propose code yet. After your summary, ask me how to proceed.
