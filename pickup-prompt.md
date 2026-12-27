I'm picking up the cosmac-vdp project (COSMAC VDP: a modern DVI video
card for CDP1802 systems, RP2350B on a Waveshare Core2350B module).
Before we do anything else, read these files in order:

1. CLAUDE.md: commands, layout and the rules that matter (new:
   `model/cardtiming.js` and `tools/q28-timing.mjs`, the bus timing model).
2. SPEC.md: the card's contract. Changed last session: §2.3 defines video
   timing in dots, lines and frames (800 × 525); the v1 card's clock is
   25.2 MHz / 60.00 Hz, and the model now runs at 25.2 MHz (Q-04).
3. plans/outstanding-questions.md: concerns ranked by severity. Read Q-28
   in full, especially its 2026-12-27 night notes: Fable's ranked fixes, the
   diagnostic runs at 1.8 / 4.0 / 6.0 MHz, the profile, the timing model's
   fit and predictions, and the bench plan. Also Q-04, Q-07 and Q-14 (new
   decisions), and plans/roadmap.md's new "Now" section.

Then summarize:

- Where we left off. Last commit: see `git log -1` (a session wrap after
  0eb4b95); make test passes, make fw builds. **Main is 8 commits ahead of
  origin, unpushed** (fbdd85c .. 0eb4b95, plus the wrap): push only when
  the user says so.
- What the bench showed (2026-12-27 night, busworst): every wrong INP was
  late (staging), none was a drive fault. Q-28's (f) is answered. The cost
  is spread over the whole path, ~394 CPU cycles (~1.56 us) from service
  entry to the answer staged. The line tick is not the cause. 6.0 MHz:
  16.6 % of INPs wrong; 4.0: 0.09 %; 1.8: 0.
- Built overnight, **not yet run on the card** (build/fw/cosmac_vdp.uf2):
  - the lean bus path (3266929): the PIO interrupt only applies and stages;
    the line doorbell below it, at priority 0x40;
  - `vdp_bus_cycle()` (5bd8714).
  - The timing model predicts busworst clean to 5 MHz and ~0.1-0.3 % at
    6-6.46 MHz, with T1/T2 (select, then read) left over. A DMA lookup for
    selects (fix 5) would make it clean to 8 MHz.
- First thing: the bench run in Q-28's last note: busworst at 4.0, 5.0,
  6.0 and 6.46 MHz (`c`, a minute or two, `s`), then LIFE-4 and out2 at
  6.46 for regressions. Compare with the predictions; then decide on fix 5,
  fix 2 (blit steps with interrupts off, up to 1.8 us) or the spec's
  guaranteed clock. 6.4 MHz is probably where an average 1802 runs at
  5 V (the user's reading of the overclocking data, Q-14); the old plan
  was 8 MHz.
- Other open threads:
  - Sprites are wanted, not deferred (Q-07): spec first.
  - The book (branch `book`) is a roadmap task: the user edits chapter by
    chapter. v0.3 made the banner text and ch12's id.asm values stale.
  - How fast the Elf's own 1802 goes (Q-14).
  - Busworst errors after LIFE-4 that `p` cleared but `r` didn't: not
    repeated yet.

Working notes:
- The user's Elf is an AVI ELF II on the card's clock (boots at 1.8 MHz;
  the console's + / - step it). The user pastes `s` output from the card's
  console. The new firmware's `s` prints the staging by path, TPB to entry
  and entry to staged, wrong INPs as late or never staged, and a profile
  line. The profile's segments now: to the word, word + checks, applying +
  the answer, staging, checker + meters, the whole PIO handler.
- The timing model's costs are fitted, not measured one for one. Its `pre`
  is ~0.58 of the profile's figure, so scale estimates by that. Refit with
  the new run's numbers (the fit scripts were throwaway; `busworst()` in
  tools/q28-timing.mjs is the harness).
- PIO0 is full (32/32), PIO1 has 15 free, PIO2 1 free: fixes 4 and 5 need
  room made (Fable: move tpb_count or bus_fetch).
- Commit as you go and note what is untested. Spec changes are the user's
  call.

Don't propose code yet. After your summary, ask me how to proceed.
