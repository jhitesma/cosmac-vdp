I'm picking up the cosmac-vdp project (COSMAC VDP: a modern DVI video
card for CDP1802 systems, RP2350B on a Waveshare Core2350B module).
Before we do anything else, read these files in order:

1. CLAUDE.md: commands, layout and the rules that matter
2. SPEC.md: the card's contract
3. plans/outstanding-questions.md: concerns ranked by severity. Read Q-28's
   entries from 2026-12-28 evening to the end (the DVI restarts, the lock
   fix, the split-line fix, the long bus services, the catch-up that failed).

Then summarize:

- Where we left off. Last commit: the session wrap after 099b68d; make
  test passes. **Main is 5 commits ahead of origin, unpushed** (51dbafe,
  ead4247, 1a4b19a, 099b68d and the wrap): push only when the user says
  so. **The card runs bd98d7c** (build/fw/cosmac_vdp_xb5.uf2), the last
  firmware that draws out2 right; main's 1a4b19a was tried once on the card
  and was inconclusive (Q-28).
- Fixed this session: the DVI restarts from DMA loads (the split active
  line had ~1 us of margin; bd98d7c sends each line as one block, ~30 us;
  0 restarts in four out2 loads). Earlier: the video lock (1c81687), a
  21 h soak clean at 6.46 MHz under busworst.
- Still open:
  - rare DVI restarts at the start of vertical blank (DVI line 3-4, core 1
    asleep in WFE, the interrupt a line or more late): console `W` (core 1
    polls instead of sleeping) is built in for the A/B, not yet tried;
  - out2 at 6.46 MHz: core 0's bus handler costs ~3.3 us a word against
    2.48 us between the host's OUTs, so long services (to 11 ms), raster
    jumps and late lines. Cutting the cost per word is the real fix. The
    catch-up tried (doing the line work from the drain) broke out2's INP
    answers and was taken out: bus.c and video.c are not covered by make
    test, so check the card's own counters (resyncs, wrong INPs other than
    "06, meant 07" and the one "04, meant 00" per load, restarts) before
    asking the user to watch anything.
- The user has a new "fun project" to propose: ask about it first; it may
  take precedence over the open Q-28 items.

Bench notes: the bench agent (tools/bench-agent.ps1, jobs in build/bench/)
can flash, send console keys and take OBS screenshots; it needs the bench
app closed (COM6). A reflash freezes the Elf and wipes the card's state, so
programs must be reloaded by DMA by the user (RUN toggle, no reset button),
and the Elf's clock returns to 1.8 MHz (11 `+` = 6.46 MHz).

Don't propose code yet. After your summary, ask me how to proceed.
