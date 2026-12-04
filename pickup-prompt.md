I'm picking up the cosmac-vdp project (COSMAC VDP: a modern DVI video
card for CDP1802 systems, RP2350B on a Waveshare Core2350B module).
Before we do anything else, read these files in order:

1. CLAUDE.md — commands, layout and the rules that matter
2. SPEC.md — the card's contract (v0.2)
3. plans/outstanding-questions.md — concerns ranked by severity

Then summarize:

- Where we left off (last commit: e1c9055 on main; make test: pass; CI test
  and the Pages deploy green). Last session (2026-12-03) built the OUT 2
  demos in web/examples/ (first in the emulator's menu; `make demo` writes
  Intel HEX for cosmac-loader): out2.asm for a 32K Elf II, with the Pixie
  spaceship from the PE Elf's Table II turning into a 16-colour version,
  plasma + greetings scroller (dedicated to Ed Keefe; AVI ELF II team, Bob
  Armstrong, the Weisbeckers, Lee Hart), copper bars over a 3-D floor, 64
  vector balls computed live (hex display: CPU 99%), and a smooth title
  zoom; plus two PE Elf intros under 143 bytes (out2-pe.asm XOR texture,
  out2-pe-copper.asm copper bars). tools/demotables.py generates out2.asm's
  data; model/test/demos.test.js checks the demos. OUT 2 is the firmware's
  final torture test (Q-11 note); Q-12 records that its floor writes the
  palette mid-frame, beyond what the spec promises.
- Carry-over: GitHub issues #1 (CLKOUT register) and #2 (bus timing up to
  12 MHz), raised for LIFE-4 in cosmac-color-life (life-4-vdp branch). Our
  review is posted as comments on both; waiting for the other agent's
  replies before drafting SPEC v0.3 (Q-13, Q-14). Still open from before:
  Q-04 clock plan, the RP2350 firmware for SPEC v0.2 (PIO bus capture,
  PSRAM VRAM, HSTX rendering, blitter), Q-11, Q-02 (board on order), Q-03.
- First thing to discuss: the replies on #1 and #2 (check them with
  `gh issue view 1 --comments` and `gh issue view 2 --comments`), and then
  whether to draft SPEC v0.3 or start the firmware architecture (Q-04).

Don't propose code yet. After your summary, ask me how to proceed.
