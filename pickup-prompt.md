I'm picking up the cosmac-vdp project (COSMAC VDP: a modern DVI video
card for CDP1802 systems, RP2350B on a Waveshare Core2350B module).
Before we do anything else, read these files in order:

1. CLAUDE.md — commands, layout and the rules that matter
2. SPEC.md — the card's contract (now v0.2)
3. plans/outstanding-questions.md — concerns ranked by severity

Then summarize:

- Where we left off (last commit: 6e71652; make test: pass; CI test, emma,
  firmware and the Pages deploy all green). Last session (2026-12-03):
  closed Q-01 (dev container works); decided opcode 0x68 runs as INP 0, as
  Emma 02 does (Q-10, reported upstream as jhitesma/cosmac-color-life#1);
  built model/cpu1802.js and checked it step by step against Emma 02
  (`make emma`); turned the spec review into SPEC v0.2 (Q-05, incl. the new
  ROWS register for full wrap-around, chosen for cheap console scrolling);
  built the card model (model/vdp.js, machine.js, fonts.js from unscii),
  10 conformance programs, and a browser emulator with an Elf front panel,
  now live at https://jhitesma.github.io/cosmac-vdp/ (deployed on every push
  to main after make test).
- Carry-over: Q-11 (how to run the conformance suite against real
  firmware); Q-04 (clock plan) and the RP2350 firmware that implements
  SPEC v0.2 (PIO bus capture, PSRAM VRAM, HSTX rendering) have not started;
  the Core2350B1 board is still on order (Q-02), and host adapter questions
  (Q-03) still need the three machines' schematics. Optional: measure 0x68
  on the real Elf (Q-10).
- First thing to discuss: what to tackle next while waiting for hardware —
  the firmware architecture for SPEC v0.2 (bus capture + rendering budget,
  which drives Q-04 and Q-11), or more work on the spec/emulator first.

Don't propose code yet. After your summary, ask me how to proceed.
