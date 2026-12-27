# Q-28: the bus timing model, rebuilt against the bench (2026-12-27)

Scope: `model/cardtiming.js` (rewritten), `model/test/cardtiming.test.js`, `tools/q28-timing.mjs`,
and three small edits in `model/machine.js`. No firmware changed, nothing committed.
`node tools/q28-timing.mjs` prints the model beside every bench run.

## 1. What the old model got wrong

It fitted four effective costs and a random jitter to one night's error totals, then predicted the
lean build by guessing which costs the restructure removed. Three specific faults:

- **It only looked at error rates.** `s` also prints which path applied each cycle, how long each
  waited for its interrupt and how many landed during a service. Those were never compared, so a
  wrong structure could still hit four totals.
- **It had no interrupt masking.** The lean build's doorbell handler runs its drain, raster and
  restage with interrupts off. The old model's `bellPreempt` treated that part as merely "short".
- **Its jitter was invented.** The profile's longest segments sit close to their means (to the word
  66 / 77, staging 82 / 97, applying 136 / 251 over 9.4M handlers). There is no long random tail
  inside a handler, so the spread in `s` is the kind of cycle, not noise.

## 2. The new model

A small discrete-event simulation of core 0, structured as the firmware source is:

- A CPU with a thread level, interrupt priorities, interrupts-off steps and tail-chaining.
- PIO1's interrupt flag as the code handles it: cleared on entry, so a word the handler's own
  polling catches leaves a second, empty service behind.
- Core 1's doorbell every 31.75 us.
- Each build's handlers as step sequences, with the ring read where the code reads it:
  `service()` for fbdd85c and fe8eb5b, `on_pio` / `on_bell` for the lean build.
- The blitter: BUSY staged, steps with interrupts off, data cycles held, `service()` at the end.
- The card's own meters, taken where the firmware takes them, so runs compare bin for bin.

Parameter status (all marked in the source as [M] measured, [C] from code, [F] fitted, [G] guess):

| Parameter | Value | Status |
|---|---|---|
| Lean handler segments | 66 / 66 / 139 / 82 / 214, 737 in all | Measured (lean profile, 4 and 6 MHz) |
| Blit step | 360 cycles (1.43 us), 171 steps per 32 KB | Measured (three runs agree) |
| fe8eb5b segments | 81 / 56 / 37 / 96 / 124 / 184 | Measured (profile, 6 MHz) |
| TPB to interrupt | 150 ns | Computed from `bus.pio` |
| Interrupt to entry stamp | 40-60 cycles | Fitted to the 0.3-0.5 us bin (83-86 % in every run) |
| fbdd85c's costs | profile build less the profile | Inferred; only `apply + stamp` is pinned by `s` |
| fbdd85c's polling length | middle 115, poll period 135 | Fitted to "by later drain" 36 % at 4 MHz |
| **Read budget** | 9.5 host clocks + 40 ns | **Fitted, not measured** (`readNs` 0) |
| **Doorbell lock (lean)** | 438 cycles, 1.74 us | **Fitted, not measured** |
| **Cost by cycle kind** | select -40, VDATA read +100 cycles | **Fitted**, bounded by the profile's longest (251) |
| Tail-chain, exit | 16, 10 cycles | Fitted to the 0.5-0.75 us bin at 6 MHz |

## 3. Model against bench

480 frames a run (about 100-160 rounds). "Per round" is busworst's own count on the screen.

| Build, clock | Wrong INPs: bench | model | Other checks (bench / model) |
|---|---|---|---|
| fbdd85c, 1.8 MHz | 0 | 0 | |
| fbdd85c, 4.0 MHz | 0.09 % (two runs) | 0.16 % | T1 + T2: 0 / 0. Later drain: 36 / 38 %. Entry over 1 us: 5.9 / 4.5 % |
| fbdd85c, 6.0 MHz | 16.6 % | 11.7 % | Later drain: 41 / 38 % |
| fe8eb5b, 6.0 MHz | 31.6 % | 30.4 % | Later drain: 41 / 42 % |
| lean, 4.0 MHz | 2.02 % | 2.09 % | T1 3.77 / 4.26, T2 1.75 / 1.84, T4 1.02 / 0.93 a round. Entry 1-1.5 us: 5.5 / 5.2 % |
| lean, 6.0 MHz | 16.4 % | 14.5 % | Entry 0.5-0.75 us: 29.2 / 26.8 %. Later drain: 7.8 / 6.3 %. T2 23.8 / 25.0 a round. T4 16 / 7.9 of 16 |

What is a fit and what is not:

- **Fitted to these numbers:** the read budget, the doorbell lock, the kind costs, fbdd85c's polling
  length and `end`, fe8eb5b's `applyFirst` (268 against 263 measured).
- **Not fitted, came out of the structure:** the lean build's TPB -> entry bins at both clocks, the
  later-drain shares in the lean build, T1 > T2 at 4 MHz and T2 >> T1 at 6 MHz (a phase effect of the
  loop lengths against the line), and that fbdd85c's errors at 4 MHz are in T4 only.

Where it is off, and should not be trusted:

- **fbdd85c at 6 MHz is 30 % low** (179 against 255 wrong a round). Its T1 / T2 share is probably
  too small; the screen counts for that run were not noted, so I cannot say which test.
- **T4 at 6 MHz in the lean build is half of what the Elf shows** (7.9 against 16 of 16 last reads
  wrong). The handler's time per cycle is within a few percent of the 2.67 us between reads, so the
  result flips with small cost errors. Read the model's T4 figures at 5 MHz and above as "fails
  badly", not as a number.
- **fe8eb5b's fit is a knife edge.** Its select is staged about 1.56 us after TPB and the budget is
  1.62 us. Moving `readNs` from 0 to 50 ns takes that build from 30 % to 12 %, and barely moves the others.

## 4. Why the lean build is worse at 4 MHz, ranked by confidence

**1. The doorbell handler's interrupts-off window (high confidence in the mechanism, about 80 %).**
In fbdd85c both interrupts ran `service()`, which polls the ring after its raster, so a select that
landed during a line's service waited at most the raster and skipped interrupt entry. In the lean
build `on_bell` holds interrupts off for drain + raster + restage + pins, about 1.7 us by the fit.
A select landing there waits the rest of the lock, then pays a full entry and the full path, and
misses the 2.4 us budget.

- The Elf: T1 and T2 went from 0 errors in 696,000 pairs to 3.8 and 1.75 a round.
- The model: one lock length reproduces T1, T2, T4 and the total, and the 1-1.5 us bump in the
  entry bins that fbdd85c does not have in that shape.
- The model with the lock cut to the drain and restage: 0 errors at 4 MHz.
- T4 at 4 MHz is the same cause. A doorbell that fires during a PIO handler runs straight after it,
  lock first, in the 0.6 us gap before the next read's interrupt.

The lock's length is fitted, not measured. If it is really 1.2 us, something else carries part of
T1 / T2.

**2. The handler did not get shorter (certain; it is measured).** Entry to staged is 355 cycles
against 357 before. The checker moved after staging, but the profile is always on (my estimate: about 12 cycles a
segment), and the handler in all is 737 cycles (2.9 us). At 4 MHz that leaves 0.6 us
before the next back-to-back cycle, so any delay carries into the next read. fbdd85c hid this
because its long service picked up the following cycle by polling (37 % of cycles).

**3. Nothing random is needed (fairly confident, about 70 %).** No SRAM-contention jitter, no DMA
priority effect, no blit steps: with blit steps set to nothing the model's lean figures do not move.
What is still unexplained is the flat ~3 cycles an instruction (`vdp_bus_cycle`: ~40 instructions,
~140 cycles). It does not explain the regression, but it decides how much a trim can gain.

At 6 MHz the wall is different, which is why the two builds measure the same there:

- A VDATA read's answer is staged about 1.7 us after its TPB, against a 1.62 us budget, in every
  build. The pointer step and prefetch refill add ~100 cycles to "applying".
- The lean handler (3.3 us a cycle with entry and exit) is longer than the 2.67 us between reads.
- fe8eb5b doubled the errors because its extra ~55 cycles put selects on the budget's edge.

## 5. What the data cannot separate, and what would, cheapest first

| # | Bench step | Effort | What it settles |
|---|---|---|---|
| 1 | fbdd85c (flashed now) at 5.0 MHz, note the screen early | No reflash | An out-of-sample check. Model: 3.3 % wrong; T1 1.6, T2 3.3, T4 1.2 a round |
| 2 | Lean build at 3.2 and 5.0 MHz | One reflash | Model: 0.2 % at 3.2 (T4 only), 6.5 % at 5.0 (T1 2, T2 17, T4 6 a round) |
| 3 | Read the screen at 6 MHz before 500 rounds | None | Whether T1 / T2 wrapped. The model says they did not (T2 25 against 23.8 a round) |
| 4 | Scope TPB, N0 and GPIO 45 (the service pin) at 4 MHz | A scope shot, no firmware | The read budget directly (`readNs`); the handler's length; the doorbell's lock, since the pin is high across it |
| 5 | `s` with core 1 held (the bench app's Hold test) | None | Whether the 3 cycles an instruction is contention with core 1 and the video DMA: the profile drops, or it does not |
| 6 | A DWT meter around `on_bell`'s lock, average and longest | ~6 lines | Replaces the fitted 1.74 us |
| 7 | Wrong INPs counted by the cycle before them (select / data write / VDATA read) | ~10 lines | The T1 + T2 against T4 split at any clock, with no counter to wrap |
| 8 | A late entry tagged with the region it waited behind (doorbell lock, blit step, neither) | ~15 lines | Whether anything besides the lock delays entries |
| 9 | The profile split by cycle kind | ~15 lines | The +100 cycles of a VDATA read, which is the 6 MHz wall |
| 10 | A build with the profile compiled out | A build | The profile's own cost (model: ~36-48 cycles a first word) |

Steps 1 to 3 test the model before anything is built. If step 1 or 2 lands outside a factor of two,
the model is still wrong and the list in section 6 should wait.

## 6. Firmware changes the model favours

Predicted busworst wrong INPs, % (candidates' costs are estimates; nothing here is measured):

| Build | 3.2 | 4.0 | 5.0 | 6.0 | 6.4 MHz |
|---|---|---|---|---|---|
| fbdd85c (fit) | 0 | 0.16 | 3.3 | 11.7 | 15.0 |
| Lean as built (fit) | 0.23 | 2.1 | 6.5 | 14.5 | 16.8 |
| A: short doorbell lock | 0 | 0 | 5.1 | 13.0 | 16.2 |
| B: no profile, checker and meters out of the handler | 0.15 | 0.8 | 2.6 | 17 | 15 |
| A + B | 0 | 0 | 0.1 | 15 | 14 |
| A + B + VDATA staged ahead (fix 4) | 0 | 0 | 0 | 0.02 | 0.35 |

1. **Cut the doorbell's lock to what must be atomic** (A). Confidence about 75 % that it clears T1
   and T2 at 4 MHz; the size depends on the fitted lock. It needs a design decision: the raster
   then runs with the bus interrupt able to apply a cycle in the middle of it, which the current
   comment in `raster()` forbids for a reason. Polling the ring at the end of the lock, as
   fbdd85c's service did, is the smaller change.
2. **Take the profile, checker and meters out of the PIO handler** (B). Confidence about 60 %. It
   shortens the handler from ~737 to ~440 cycles (estimated), which is what back-to-back reads need at 4-5 MHz.
   Alone it does not fix T1 / T2.
3. **Stage the next VDATA byte ahead** (fix 4). Confidence about 40 %: it is the only thing in the
   table that moves 6 MHz, but the prediction leans on three fitted numbers (the budget, the kind
   costs, a guessed 60 cycles for the extra staging).
4. **Preemptible blit steps:** no effect on busworst in the model (T5 is 0.03 errors a round). Still
   right for out2, but not for this problem.
5. **Selects by DMA lookup (fix 5):** not modelled this time. At 6.4 MHz the table's last row leaves
   T1 / T2 at ~2.6 a round, which is what it would address.

## 7. Changes to know about

- `FW_2026_12_27` is now `FW_DIAG`; `FW_PROFILE`, `FW_LEAN_BELL`, `FW_LEAN_BARE`,
  `FW_LEAN_BARE_BELL`, `FW_LEAN_BARE_BELL_AHEAD` are new; `FW_LEAN_AHEAD` and
  `FW_LEAN_AHEAD_DMA` are gone. `BENCH` in `cardtiming.js` holds the bench figures.
- `model/machine.js` (not on the list of files I was given, but `timedInp` is the model): it now
  tells the timing model when an OUT starts a blit and when a read is a VDATA read, answers
  STATUS.BUSY from what was staged, and adds `readNs` to the read time.
- `build/bench-runs/2026-12-27-night-diag-and-profile-6mhz.txt`: the raw `s` outputs of last night's
  6 MHz runs, recovered from the session log (they were only quoted in Q-28).
- Q-28's notes in `plans/outstanding-questions.md` still describe the old model and its
  predictions; I did not edit them.
