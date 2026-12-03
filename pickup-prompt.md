I'm picking up the cosmac-vdp project (COSMAC VDP: a modern DVI video card
for CDP1802 systems, RP2350B on a Waveshare Core2350B module). Before we do
anything else, read these files in order:

1. CLAUDE.md — commands, layout and the rules that matter
2. SPEC.md — the card's contract (v0.1 draft)
3. plans/outstanding-questions.md — concerns ranked by severity

Then summarize:

- Where we left off: the card moved out of jhitesma/cosmac-color-life into
  this repo on 2026-12-03, with its history, a dev container (ARM toolchain,
  Pico SDK 2.3.1, picotool, OpenOCD, KiCad, native Claude Code with config
  kept across rebuilds) and CI. `make test` and `make fw` pass; the
  container itself has not been built yet (Q-01).
- The Core2350B1 is on order; bring-up (`bringup/BRINGUP.md`) waits for it
  (Q-02).
- Next job agreed: the JavaScript reference model of the spec and its
  conformance tests (Q-06), with a standalone 1802 core extracted from
  cosmac-color-life.

Don't propose code yet. After your summary, ask me how to proceed.
