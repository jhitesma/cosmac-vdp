# Roadmap

The order the card is being built in. The spec leads, the reference model
follows it, the firmware matches the model, and hardware is proven on the
bench before anything is committed to a PCB. Details and history of each
step are in `outstanding-questions.md` (the Q numbers below).

## Done

- **Spec v0.2, reference model, emulator, conformance suite** (Q-05, Q-06,
  Q-07). The emulator is on GitHub Pages.
- **Stage 1 hardware: video out.** Core2350B and HDMI on perfboard; the
  whole card's firmware runs on it with no late lines (Q-02, Q-11).
- **The Q terminal on a real Elf II** (2026-12-11/12), through an interim
  TXS0108E breakout: the EF-line loader, text, Tektronix 4014 and ReGIS,
  every Q demo including LIFE-5 (Q-15, Q-24). LIFE-5 went to
  jhitesma/cosmac-color-life as its sixth unit.

## Now (2026-12-27): the firmware meets the spec

Stage 2 is done: the card runs on the Elf II (video, bus, both loaders,
the host clock; LIFE-4 and OUT 2 to 6.46 MHz). The final hardware (Q-17,
Q-18) waits until the firmware meets SPEC §3.2's bus timing:

1. Back-to-back accesses at the host's top clock (Q-28): a diagnostic
   build to find where the staging time goes, then the fixes, measured
   with busworst at each CLKOUT step; then the spec's guaranteed clock,
   decided from the data (6.4 MHz: likely an average 1802's reach at 5 V,
   Q-14; the old plan was 8 MHz).
2. How fast the Elf's own 1802 goes before it fails (Q-14).
3. **Sprites** (Q-07, registers 0x80-0xBF): wanted, not deferred. Spec
   first, then the model, then the firmware.

**Alongside: finish the book** (branch `book`, "Programming the CDP1802",
18 chapters drafted). The user edits chapter by chapter and Claude
applies the notes (chapter 1 done, bccd4a3); the chapters' banner text
("COSMAC VDP v0.2 256K") and ch12's id.asm VERSION/CAPS values are stale
since SPEC v0.3. Finished means every chapter edited, its examples and
tests passing, and the pages built.

## Done: stage 2, the Elf II bus card (stripboard)

The card on the 1802's ports, on the 41 × 34 stripboard that is also the
Elf II slot card (`bringup/bus.html`, Q-15, Q-20).

1. A minimal test with the specified parts: the 74LVC06A's two loader
   gates and one 74LVC245A channel for Q (planned in Q-15).
2. Build the stripboard, then `bringup/BUSCARD.md`'s steps: the bus
   monitor, INP answers, the conformance suite on hardware (Q-11), DMA
   loading (Q-19).
3. **The gate for what follows: LIFE-4 and OUT 2 (`out2.asm`, the PE Elf
   demos) running on real hardware.** LIFE-4 here means an ELF II build of
   it, as LIFE-0 has its own board and an ELF II build: its ELF II support
   was left unfinished in jhitesma/cosmac-color-life until this card
   proved viable (user, 2026-12-12). It differs from LIFE-4's own board in:
   - the clock: the ELF II's fixed 1.79 MHz, no CLKOUT (key 6 has nothing
     to do), so a generation takes several times longer (estimate it in
     the emulator; the 160 × 116 field may suit it better);
   - memory: 32 KB of RAM from 0000, loaded by cosmac-loader or DMA, not
     ROM at 0000 and RAM at 8000 with variables at FF00;
   - keys: a digit on the switches (INP 4) and IN (EF4), as LIFE-0 and
     LIFE-5 on the ELF II, not the 74C922 on INP 1 and EF3;
   - the card: ports 2 and 3 as now, but its /FLAG on EF2 through the bus
     card, not EF1.
   It belongs in cosmac-color-life's LIFE-4 unit, as a second build with
   its own tests against the reference Life.
   **2026-12-21 (user): LIFE-4 runs on the Elf II** (`web/examples/life4.asm`,
   DMA-loaded): 320 × 232 slow as the model predicts (~18 s a generation,
   not yet timed on the Elf), 80 × 58 about 1 s as predicted, key 5
   cycles back to 320 × 232, and the status bar is right. A long run at
   320 × 232 reached generation 1360 the same afternoon, five times round
   the 238 birth slots, with the ages' colours right (old still lifes
   white, nothing stale). OUT 2 ran clean earlier the same day (0 late
   lines).

## Next: experiment before the hardware is final

Once that gate is passed, and before the PCB is finalized, try what the
stripboard can be extended to do, so a PCB revision carries every line
those features need:

- **Historic COSMAC video chips, emulated on the card** (Q-25): TMS9918A,
  CDP1861 Pixie, CDP1864, CDP1869/1870 VIS, each a card mode that runs
  software written for the real chip.
- Anything else found worth trying by then (the CLKOUT register, Q-13 and
  Q-23; memory on the card, Q-21, shelved).

## Then: final hardware

- The assembled Elf II card (`elf2-card` branch, rev A, Q-17), updated with
  whatever the experiments added, and the through-hole bring-up PCB (Q-18).

## Later: software for it

- Games built around the card's strengths (the 1802 decides, the card moves
  pixels): a visually rich match-three, then a Zelda-style exploration and
  puzzle game. Not designed yet (user, 2026-12-12).
