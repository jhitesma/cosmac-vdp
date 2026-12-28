# Q-28: the bus timing model against the bench (third revision, 2026-12-28)

Scope: `model/cardtiming.js`, `model/test/cardtiming.test.js`, `tools/q28-timing.mjs`
(`model/machine.js` is as committed in 94fd4a0). No firmware changed by me. This revision is not
committed. `node tools/q28-timing.mjs` prints the model beside every bench run.

## 0. Where the model stands

The scope replaced the three numbers the last revision had only fitted, and the lean build at
4 MHz now comes out right with nothing fitted to it. Above about 4.5 MHz the model gives the total
within a factor of 1.5 and says which test class fails, but it does not reproduce the T1 / T2 split
at 5.04 MHz, and it should not be used for that.

| Was fitted | Fit | Scope | Effect of using the scope's figure |
|---|---|---|---|
| Read budget at 4.0 MHz | 2415 ns | 2448 ns | |
| Read budget at 5.04 MHz | 1925 ns | 1964 ns | Budget is 9.38 clocks + 103 ns; 1666 ns at 6 MHz |
| Doorbell's service, entry to end | 1.71 us | 1.60 us (1.56-1.62) | Lean at 4 MHz: 2.02 % (bench 2.02 and 1.92) |
| Select, entry to staged | 0.98 us | 1.144 us (1.10-1.18) | A select costs the mean, not 40 cycles less |
| VDATA read over a select | +140 cycles | +85 cycles (1.47 us group) | The checker's cost in fbdd85c had to come back (below) |
| TPB to entry | 310-390 ns | 300 ns (296-304) | Entry has almost no jitter |

## 1. The three misses, and what each one was

**fbdd85c at 5.04 MHz (predicted 3.3 %, measured 7.74 %, T4 1.2 against 9.7 a round).**
The model looked at the ring at the wrong points of `service()`'s trailing loop. The code reads
the ring's pointer, then pays for the call, then checks the FIFO and ring again before it gives up
a try; the model paid first and never re-checked. With the loop in the code's order the model
gives T4 at 11 of 16 and T1 + T2 at 0 for 14 of 16 starting phases.

**Why T4 fails there and T1 / T2 do not.** In fbdd85c a VDATA read's answer is staged about 1.9 us
after its TPB; a select's about 1.3 us. The budget is 2.45 us at 4 MHz, 1.96 at 5.04 and 1.67
at 6. T4 crosses its budget between 4.2 and 5.5 MHz; selects cross theirs only when something
delays them.

**The lean build at 5.04 MHz (predicted 6.5 %, T1 2, T2 17, T4 6; measured 10.9 %, T1 15.9,
T2 0.75, T4 5.05).** That prediction was made at "5.0 MHz", a clock the card cannot make, and
before the scope. At 5.04 MHz a line is exactly 160 host clocks, so T1 (272 clocks a pass) and T2
(528) meet the doorbell at the same few places every pass. In the model T1 + T2 are then all or
nothing with the starting phase:

| Lean at 5.04 MHz | Wrong | T1 | T2 | T4 a round |
|---|---|---|---|---|
| Bench | 10.9 % | 15.9 | 0.75 | 5.05 |
| Model, 12 of 16 starting phases | 4.6 % | 0 | 0 | 3-4.5 |
| Model, the other 4 | 12.4 % | 38 | 85 | 3-3.5 |

The bench sits between the two, with T1 failing and T2 not. **The model does not reproduce that
split, and I do not know why.** The scope agrees on the cause (every one of the 175 late port-3
cycles followed the doorbell), so the mechanism is right and the phase bookkeeping is not. My
best guess is that the model re-randomises the phase differently from the Elf between rounds
(blit lengths in T5, the `INC RC` an error adds); a capture triggered on a T2 select would show
where the doorbell really falls against it.

**The T1 / T2 split in general.** At 4.0 MHz, where the loops sweep every phase, the split is
right in direction and T1 is close (4.1 against 3.8 a round) but T2 is low (1.1 against 1.7).
So "T1 + T2 together" is the figure to trust, not each alone.

## 2. Model against bench, every run

300 frames a phase, four phases; "a round" is busworst's own screen count.

| Build, clock | Wrong INPs: bench | model | Other checks (bench / model) |
|---|---|---|---|
| fbdd85c, 1.8 MHz | 0 | 0 | |
| fbdd85c, 4.0 MHz | 0.09 % (two runs) | 0.05 % | T1 + T2: 0 / 0. T4 only in both. Later drain: 36 / 38 % |
| fbdd85c, 5.04 MHz | 7.74 % | 11.2 % (14 of 16 phases) | T4 9.7 / 11 of 16. T1 + T2: 0.44 / 0. Later drain: 38 / 42 % |
| fbdd85c, 6.0 MHz | 16.6 % | 16.7 % | Later drain: 41 / 42 % |
| fe8eb5b, 6.0 MHz | 31.6 % | 31.6 % (fitted) | |
| lean, 4.0 MHz | 2.02 %, 1.92 % | 2.02 % | T1 3.8 / 4.1, T2 1.7 / 1.1, T4 1.0 / 0.9 a round. Entry 1-1.5 us: 5.5 / 6.1 % |
| lean, 5.04 MHz | 10.9 % | 4.6 or 12.4 % by phase | See section 1 |
| lean, 6.0 MHz | 16.4 % | 12.8 % | T2 23.8 / 23.5 a round. T4 16 / 11.6 of 16. Entry 0.5-0.75 us: 29.2 / 29.2 % |

What is still fitted:

- **fbdd85c's INP checker, 70 cycles before staging for a data INP.** It is bounded by fe8eb5b's
  profile (37 on average over all cycles, 221 at the longest) and fitted to T4 at 4 and 5.04 MHz.
- **fe8eb5b's first-word cost** (250 cycles against 226-245 from its own profile). A select there
  is staged 1.65 us after TPB against 1.67 allowed; three cycles less gives 21 % instead of
  32 %.
- fbdd85c's polling lengths (to "by later drain" at 4 MHz), tail-chain and exit costs.

What is still off:

- fbdd85c at 5.04 MHz is 45 % high in total while its last-read count is close.
- The lean build's T4 at 6 MHz (11.6 against 16 of 16).
- The T1 / T2 split at 5.04 MHz, as above.

## 3. Why the lean build is worse at 4 MHz: now measured

1. **The doorbell handler's interrupts-off window. Confirmed by the scope.** Every late port-3
   cycle at both clocks followed a doorbell service that began before its TPB. The service runs
   1.60 us with interrupts off; the bus service then enters about 0.1 us later and stages
   1.14 us after that, 2.46-2.73 us after TPB against 2.45 allowed. With the measured lock,
   select cost and budget, and nothing fitted, the model gives 2.02 % (T1 4.1, T2 1.1, T4 0.9 a
   round); with the lock cut to its drain and restage it gives 0.
2. **The handler did not get shorter (measured).** 355 cycles to staged against 357, and 737 in
   all, which leaves 0.6 us before the next back-to-back cycle at 4 MHz.
3. **Nothing random is involved.** Entry is 300 ns ± 4 and a select's path 1.144 us ± 0.04. The
   flat ~3 cycles an instruction is still unexplained.

## 4. Bench steps that would settle what is left, cheapest first

1. **Lean build at 3.19 and 4.5 MHz**, where the phases sweep. Model: 0.1 % at 3.19 (T4 only,
   about 0.2 a round); 1.9 % at 4.5 with T1 + T2 near 29 a round and T4 near 0. These are the
   first predictions made with measured parameters.
2. **A capture at 5.04 MHz triggered on a T2 select** (N0 rising after a data-port cycle about
   12 us earlier), to see where the doorbell falls against it. That is the T1 / T2 split.
3. **N1 on a fourth probe instead of the clock**, so data-port cycles can be told apart: which
   of the 1.28 / 1.47 / 1.6 us groups is a VDATA read is inferred from their shares, not seen.
4. **fbdd85c with GPIO 45 on the scope at 4 or 5.04 MHz**: its service length and polling, which
   are the remaining fitted numbers for that build. Only worth it if fbdd85c still matters.
5. Read the 6 MHz screen before 500 rounds (did T1 / T2 wrap); the model says T2 did not.
6. `s` with core 1 held: whether the 3 cycles an instruction is contention.

## 5. Firmware changes the model favours

Predicted wrong INPs, %, at clocks where the phases sweep, with the measured parameters. The
candidates' own costs are estimates.

| Build | 3.19 | 4.0 | 4.5 | 4.755 | 5.48 | 6.0 | 6.46 MHz |
|---|---|---|---|---|---|---|---|
| fbdd85c | 0 | 0.05 | 3.5 | 4.7 | 16.5 | 16.8 | 18.2 |
| Lean as built | 0.1 | 2.0 | 1.9 | 0.8 | 11.3 | 12.8 | 17.6 |
| A: short doorbell lock | 0 | 0 | 0.04 | 0.04 | 5.8 | 11.6 | 15.9 |
| B: no profile, checker and meters out of the handler | 0 | 0.6 | 1.5 | 2.1 | 7.3 | 5.4 | 15.3 |
| A + B | 0 | 0 | 0 | 0 | 0.1 | 1.6 | 15.7 |
| A + B + VDATA staged ahead (fix 4) | 0 | 0 | 0 | 0 | 0 | 0.1 | 0.4 |

1. **Cut the doorbell's lock (A). High confidence, about 85 %,** that it clears T1 / T2 up to
   about 5 MHz: the cause is measured, not inferred. It needs a design decision: the raster
   would run with the bus interrupt able to apply a cycle mid-way, which `raster()`'s comment
   forbids. Polling the ring at the end of the lock, as fbdd85c did, is the smaller change but
   saves less (the lock still delays the cycle; it only skips the entry).
2. **Take the profile, checker and meters out of the PIO handler (B), about 60 %.** With A it
   moves the wall from about 5 to about 6 MHz in the model. Its costs are my estimates.
3. **Stage the next VDATA byte ahead (fix 4), about 45 %.** At 6.46 MHz a VDATA read's 1.47 us
   plus entry is past the 1.55 us budget whatever else is done, so the spec's 6.4 MHz needs it.
4. Preemptible blit steps do nothing for busworst in the model. Selects by DMA (fix 5) are not
   modelled; the last row leaves T1 + T2 at about 5 a round at 6.46 MHz, which is what it would
   address.

How far to trust the table: the 4 MHz column and row A rest on measurements. From 5.48 MHz up the
figures are within a few percent of several budgets at once and should be read as "clean",
"marginal" or "fails", not as numbers.

## 6. Changes in this revision

- `model/cardtiming.js`:
  - measured values for the read budget (`readClk` -0.12, `readNs` 63), entry (38 cycles, almost
    no jitter), the cost by cycle kind, the doorbell's service (402 cycles) and the entry after a
    lock (`pendEntry`);
  - `service()`'s trailing loop in the code's order, and an empty first drain returns at once;
  - `inpCheck` for fbdd85c and fe8eb5b; `phase`; `BENCH` has the three new runs.
- `tools/q28-timing.mjs`: `cardClock()` snaps to clk_sys / n; `busworstPhases()` averages over
  starting phases and reports the range; `--phases N`.
- `model/test/cardtiming.test.js`: tests for fbdd85c and the lean build at 5.04 MHz (8 tests).
- Q-28's notes in `plans/outstanding-questions.md` still describe the first model; not edited.
