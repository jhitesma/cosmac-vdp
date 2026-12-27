I'm picking up the cosmac-vdp project (COSMAC VDP: a modern DVI video
card for CDP1802 systems, RP2350B on a Waveshare Core2350B module).
Before we do anything else, read these files in order:

1. CLAUDE.md: commands, layout and the rules that matter (the model and the
   firmware are now SPEC v0.3; `src/hostclk.c` is new).
2. SPEC.md: the card's contract. New in v0.3: §4.7 the host clock, which
   is `CLKOUT` (0x0F, 100 kHz units, power-on 18) and `HOSTCLK` (0x70-0x71,
   10 kHz units, measured from TPB), and §3.4 `A` with 0 kHz. §3.2 is the
   bus timing behind Q-28.
3. plans/outstanding-questions.md: concerns ranked by severity. Read Q-13
   (the clock: decided, built and run on the Elf from 1.8 to 6.46 MHz),
   Q-28 (staging limits back-to-back reads to about 3 MHz; the busworst
   baseline at 6.46 MHz) and Q-27 (its 2026-12-27 note on the stuck video).

Then summarize:

- Where we left off. Last commit: 7522799, which passes make test and
  builds with make fw. **Main is 13 commits ahead of origin, unpushed**
  (7c352c2 .. 7522799): the clock wiring guide, SPEC v0.3, HOSTCLK, the
  bench results, and the load and video fixes. Push only when the user
  says so. The book is on branch `book` (bccd4a3, pushed).
- What was proven on the bench (2026-12-27):
  - The Elf II runs on the card's clock (GPIO 0 through U6's spare NOR
    gate to bus pin 6, with A16 pulled; see `bringup/clock.html`).
  - HOSTCLK matches CLKOUT and the scope at every step.
  - LIFE-4's key 6 and its status bar work.
  - LIFE-4 and OUT 2 run cleanly up to 6.46 MHz. busworst does not:
    7.7 % of INPs wrong there, and the first T5 errors.
  - A load armed with RUN up used to come out wrong. RUN's contacts bounce
    on the way down, and the card took a bounce for RUN. The fix: the
    load waits for /CLEAR to be low for 20 ms; tested clean.
  - The stuck video: once, every line was late until a restart (a lost
    frame commit). video.c now repairs the frame count; it has not
    recurred, and the stall behind it is not found.
- Open threads:
  - Q-28's staging under about 1 µs: the main job for any clock above
    about 3 MHz. One 6.46 MHz error was `staged 00, bus 10`: perhaps a
    drive-time limit, not staging.
  - Not yet tried on the bench:
    - the bench app `build/vdp-bench-v03b.exe` (the Clear button, console
      focus after leaving the window, the new armed wording);
    - more loads armed with RUN up.
  - Busworst errors after LIFE-4 that the console `p` cleared, but not
    `r`? The user was to repeat this; there is no answer yet.
  - Book (branch `book`): the user edits chapter by chapter. v0.3 makes
    the chapters' banner text "COSMAC VDP v0.2  256K" and ch12's id.asm
    VERSION/CAPS values stale.
  - Later:
    - the second Core2350B as the 6.4 MHz test host (wire-wrapped, no
      solder);
    - a 47 Ω series resistor at the clock gate's output;
    - republish the emulator artifact;
    - a LIFE-4 PR back to cosmac-color-life.
- First thing to be ready to discuss: what's outstanding, starting with
  pushing main and how to attack Q-28's staging time.

Working notes:
- The user's Elf is an AVI ELF II: no toggle switches, a 4-digit address
  display. The clock is now the card's: the Elf boots at 1.8 MHz, and the
  console's + / - step it.
- Scope: a Rigol at 192.168.1.183:5555 (SCPI). Use `tools/scope-shot.ps1`,
  or raw SCPI from the container. Open a fresh connection after a "measure
  error!".
- PIO2 is full (bus_dmaload takes 31 of 32 instructions), so check
  `pio_can_add_program`: `pio_add_program` fails without stopping.
- The bench app's exe may be locked on Windows while it runs: copy to a
  new name.
- Commit as you go and note what is untested. Spec changes are the
  user's call.

Don't propose code yet. After your summary, ask me how to proceed.
