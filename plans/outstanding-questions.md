# Outstanding questions

Open concerns, ranked by severity. Resolved items stay, with a
**Decided/Resolved YYYY-MM-DD:** line, so the reasoning and alternatives
remain visible. Tiers: 🔴 blocks work or makes a design wrong · 🟠 must be
settled before building hardware · 🟡 open decision · ⚪ minor / cosmetic.

## Decisions carried over

The card started as `cards/cosmac-vdp/` in jhitesma/cosmac-color-life (its
Q-22 has the full history) and moved here on 2026-12-03 with its git history.

- **2026-12-02 (user):** a modern, general-purpose video card for any 1802
  system (not only Life), with resolution switchable on the fly.
- **2026-12-02 (user):** connects through a **generic header**, not the
  1802/Mini bus: the user's own machines need it.
- **2026-12-02:** platform **RP2350B** (HSTX DVI, PIO bus capture, 48 GPIO).
  An FPGA build stays a possible second implementation of the same spec.
  ESP32-S3 (VGA only, shared PSRAM bandwidth), STM32H7 (external HDMI
  transmitter and SDRAM) and Raspberry Pi boards (boot time, GPIO jitter) were
  set aside. The RP2040 has no HSTX; the RP2350A (Pico 2, RP2350-Tiny) has too
  few spare GPIO and no PSRAM. The Waveshare RP2350-PiZero's mini-HDMI is on
  GPIO 32-39, out of HSTX's reach.
- **2026-12-02 (user):** target hosts are the user's original Popular
  Electronics Elf, the AVI Elf II reproduction (no BASIC/Math board, none
  planned) and an 1802 Membership Card.
- **2026-12-02:** default ports **2 and 3**. The Elf decodes port 4 from N2
  alone and the Membership Card's LED port also uses N2, so ports 4-7 collide.
- **2026-12-02 (user):** bring-up module is a bare **Waveshare Core2350B1**
  (2 MB PSRAM, ordered, no USB adapter): USB, BOOTSEL and RUN wired from header
  P2 on a breadboard. 2 MB covers every spec mode.
- **2026-12-03 (user):** the card gets its own repo (this one). A GitHub
  Pages site comes later, once the card works.

## 🔴 Blocking

### Q-01 · Dev container not yet built anywhere
The Dockerfile (ARM toolchain, Pico SDK 2.3.1 with TinyUSB, picotool 2.3.1,
Raspberry Pi's OpenOCD fork, KiCad 10) and post-create (native Claude Code,
Freerouting, Playwright) were written without a Docker build. Each build step
was run natively on Ubuntu 24.04 first: picotool and OpenOCD (with only the
jimtcl submodule, `./bootstrap nosubmodule`) built, and `make test` and
`make fw` pass.
**Action:** open the repo in VS Code, let the container build, run
`make tools`; fix anything that fails.
**Until resolved:** treat the firmware toolchain in the container as unverified.
**Resolved 2026-12-03:** the container built and this session runs in it.
`make tools` lists every tool (arm-none-eabi-gcc 13.2.1, Pico SDK at
/opt/pico-sdk, picotool 2.3.1, OpenOCD 0.12.0+dev, kicad-cli 10.0.8,
Freerouting, Playwright 1.65.2, Claude Code); `make test` passes and a clean
`make fw` builds `cosmac_vdp.uf2`. The container wrote
`.devcontainer/devcontainer-lock.json` (pinned feature digests).

### Q-28 · The firmware doesn't yet meet SPEC §3.2's bus timing
Raised 2026-12-20 (A/B logs, Fable's review). Two places where the card
as built falls short of the contract. Neither is measured as a failure
yet on the Elf (1.79 MHz); both are blocking for the fabbed card, which
must meet the spec or the spec must change first.
- **Back-to-back accesses** (§3.2: one per two machine cycles, 2.5 us at
  6.4 MHz). An INP answers from the one word core 0 staged into PIO0; an
  OUT is applied, and the next answer staged, in `service()` (bus.c), an
  interrupt. After an OUT's TPB the new word must be in the FIFO before N
  of the next execute cycle: about 5 us at 1.79 MHz, about 1.4 us at
  6.4 MHz. Normal services take a few us; but once a frame the line-480
  commit takes ~21 us (`vdp_core.c` walks all 256 registers), and blit
  steps on core 0 run with interrupts off (up to 15 us measured). A
  select-then-read inside those windows reads stale data. At 6.4 MHz the
  budget leaves no room for anything slow on core 0 at all.
- **Drive time** (§3.2: D0-D7 driven no later than 200 ns after N is
  valid). The firmware waits 1300 ns of N with /MRD high before driving,
  because an OUT's execute cycle starts with N valid and /MRD high for
  ~1.5 clocks (~740 ns at 1.79 MHz; DS Fig. 4). 1300 ns is longer than a
  whole machine cycle at 6.4 MHz. The A/B found the 80 ns wait gives 0
  errors on this Elf, so the long wait is not needed for correctness
  here; the right wait follows the host's clock (1.5 clocks plus margin).
**Action:** (1) `bringup/hwtest/busworst.asm`: back-to-back select/read,
address/read, streamed reads and BUSY after BLT_OP, counted on the Elf
and on the HDMI screen; measure the failure rate now (Fable's prediction:
~0.1-0.2 % of pairs, at vertical blank). (2) Make the commit cheap and
keep core 0's interrupts-off regions under ~1 us; rerun (prediction: 0).
(3) A timing model in `make test` (answer each INP from the word staged
N us earlier). (4) Decide how the drive wait tracks the host clock, and
how 6.4 MHz is verified without a 6.4 MHz host (a test host: a second
RP2350 driving the bus as an 1802 would). **Until resolved:** the spec's
timing is a claim the firmware hasn't shown it meets; don't order the
fabbed card on it.
**2026-12-21, busworst on the Elf (1.79 MHz, load test `b` x3 on, 120 s
a run):** before the fix (`build/console/bw2`), 868 rounds: T1 454 errors
in 444,416 pairs (0.10 %), T2 408 (0.09 %), T3 139 of 222,208 (0.06 %),
T4 25 of 13,888 (0.18 %), T5 0; the card's checker counted 1,078 stale
answers (e.g. a stream read returning the previous byte). Fable had
predicted 0.1-0.2 %. **The fix:** the line-480 commit copies the
shadowed registers as 0x0E plus one 40-byte run instead of walking all
256. After it (`bw3`), 925 rounds, **0 errors in every test**, 0 at the
card's checker; longest service 27.5 -> 10.7 us. So at 1.79 MHz the
back-to-back case now holds. **Still open:** a blit step takes up to
214 us with interrupts off (a 32 KB fill, T5; one blit 42 ms) and holds
the line tick off 52 us: harmless to T1-T4 (they never overlap a blit),
but it makes late lines and would starve the bus service; what the
10.7 us service is; 6.4 MHz; the drive wait. Found on the way: the
model ran busworst clean while the Elf hung, because the assembler's
JSON fills gaps with FF (harmless SMI) and a DMA load fills them with 00
(IDL); the program fell through a `.page` gap. Tests that load programs
into the model should fill gaps with 00 like the hardware.
**2026-12-21 (night), the rendering side of the spec:** every layer type,
bpp and scale now draws its worst case within two cores' time on the card
(Q-27: worst 90 %), after the renderer rewrite; what remains is core 0's
main loop holding off its share of the lines (Q-27). The bus side (6.4 MHz,
the drive wait) is unchanged.
**2026-12-22, the drive time fixed (firmware; not yet run with a host):**
an INP is now known by its opcode, not by waiting out /MRD. An I/O
instruction's execute cycle always follows its own fetch, whose byte is on
the bus at that fetch's TPB, so PIO0 runs two state machines: `bus_fetch`
reads D0-D7 at every TPB (~100 ns in, once per TPB) and, if the byte is
0x68 | N for N = P or P + 1 *and N is 0 at that TPB* (a fetch; an `OUT 4`
of 6A, or an `INP 4` answered 6B, are not), sets IRQ 4; `bus_inp` then
drives as soon as N appears (40 ns for N to settle and the fetch's RAM to
let go, then N read again for the register: data or STATUS), until N is 0,
aborting if a TPB comes first (an 1804-6 `RLXA` is 68 6N). The answers sit
in the RX FIFO's registers (RP2350 FJOIN_RX_GET; one per port, P & 3 and
(P + 1) & 3), read as the INP is driven, so the newest is always used and
`stage()` no longer clears a FIFO. It also ends Q-15's start-of-OUT drive
for good. The 1300/80 ns confirm and console `w` are gone. **Checked by a
cycle-level simulation** (`firmware/test/piosim.py`: the assembled words of
`bus.pio.h`, both state machines at 252 MHz with the input synchroniser,
against an 1802 bus at 1.79, 3.2 and 6.4 MHz, P = 1, 2, 3, 6, 0 or 40 ns of
skew between N0-N2, with OUTs of 6A, other ports answering 6A/6B, DMA
cycles, long branches and RLXA mixed in): every INP driven 55-98 ns after
N (+15 ns for U5/U4) with the right byte at TPB, nothing driven in any
other cycle. It found one bug on the way (at 3.2 MHz and below, `bus_fetch`
looked at one TPB two or three times, and the extra IRQ made `bus_inp`
drive the next `OUT`): fixed by waiting for TPB low first. **Next:**
busworst and out2 on the Elf (prediction: 0 errors, `inp_wrong` 0); later,
the second RP2350 as a 6.4 MHz host. The back-to-back budget (the CPU
staging after an `OUT`) is still open.
**2026-12-23, on the Elf at 1.79 MHz (this firmware):** out2 (by DMA),
`vdatatest` and `busworst` all clean. `vdatatest`: ~800,000 INP reads, the
Elf's right digit 0 throughout. `busworst` (all five tests, s captured
before and after with `tools/vdp-bench`): 470,556 INP reads and 1.2 M I/O
cycles, the Elf's right digit 0 throughout, ring peak 1, 0 late lines;
the card's INP checker added no mismatch (12 in all since boot, every one
`bus 06, meant 07`: the STATUS race in its own checking, not the bus).
So the 40 ns drive works on real hardware at 1.79 MHz. **Still open:**
6.4 MHz (the second RP2350 as host, or the card's own host clock, Q-13)
and the back-to-back budget.

**2026-12-23, the back-to-back budget measured (ea7424b's meter, on the
Elf at 1.79 MHz):** every I/O cycle of ours is stamped as it lands
(a chained DMA copies a 63 MHz PWM counter beside each ring word) and
timed to its answer staged; `s` prints the bins. busworst: 1.22 M cycles,
none under 1 µs, 0.10 % within 6.4 MHz's 1.4 µs, 98 % in 2-5 µs, the
longest 31 µs; out2: 7.4 M cycles, 0.03 % within 1.4 µs, 98 % in 2-5 µs,
184 over 10 µs (behind blit steps). Both clean at 1.79 MHz (busworst 0
wrong; out2 4 of 698k, the STATUS race), whose budget is ~5 µs. **So 6.4
MHz would fail today:** the answer was staged only at the end of the
whole service (line catch-up, debounce, the ring polled again).
**Fix, not yet run on the Elf:** stage each cycle's answer as it is
applied, in drain(), and time each cycle on its own (the bins in ticks,
no division in the service). Expected: most cycles under 1 µs; what is
left over is the interrupt's entry and blit steps (up to 15 µs, interrupts
off), the next to shorten if the meter says so.
**2026-12-23, the fix on the Elf (busworst, 1.79 MHz):** 1.61 M cycles,
622,674 INP reads, 0 wrong, ring peak 1. Within 1.4 µs: 40.38 % (was
0.10 %); by bin 0 / 8,306 / 640,439 / 922,156 / 35,654 / 0 (≤0.5, 1, 1.4,
2, 5, 10 µs), 1 longer (28.9 µs). Nothing under 0.5 µs: a fixed ~1 µs a
cycle (the interrupt's entry, the ring, applying the cycle) is what to cut
next for 6.4 MHz.
**2026-12-27, a real fast host: the Elf at 3.19 MHz on the card's clock
(Q-13):** busworst T4 (16 INPs back to back) fails, 3 errors in ~1,500
rounds; T1-T3 and T5 clean; 2.0-3.0 MHz clean. The card's checker: wrong
INPs read the stream's previous byte (`bus 66, meant 99, staged 99`), with
the longest staging since clearing only 3.49 us. In T4 the next INP is
driven ~9.5 host clocks after the last one's TPB: ~3.0 us at 3.19 MHz
(5.3 at 1.79), and 117k of 2.85M cycles were staged in 2-5 us. So the
card's ordinary staging time, not only its blit-step tail (8 over 10 us,
to 29.4, before the clear), limits back-to-back reads to about 3 MHz
today. Cutting the fixed ~1 us a cycle is the main job, not a nicety.
At 3.6 MHz (window ~2.6 us): T4 1 per ~1,100 rounds, the card's checker 15
wrong of 5.3M. At 4.0 MHz (~2.4 us), 1,960 rounds: T1 32, T2 22, T4 3, T3
and T5 0; the checker 104 wrong of 5.15M INPs, all the stream's or the
register's previous value (`bus BB, meant 55, staged 55`); staging 13.7M
cycles, 655k (4.8 %) in 2-5 us, 2 over 10 us. The 1802ACE itself ran
every step to 4.0 MHz (1.25 x its rating) without a crash, and LIFE-4
ran right at 3.6 MHz (DMA-loaded with Clock kHz 3600).
At 6.46 MHz (window ~1.5 us; SPEC v0.3 firmware, CLKOUT 64), 219 rounds:
T1 2,060, T2 1,243, T3 0, T4 2,168, T5 20 (the first T5 errors: BUSY read
before the BLT_OP write is applied); the checker 90,281 wrong of 1.17M INPs
(7.7 %, last `bus 10, meant 00, staged 00`); staging 9.73M cycles, 46 %
within 1.4 us, 3,353 over 10 us and the longest 422 us (cycles waited
behind blits: 506 us). LIFE-4 at the same clock: 125,028 INPs, none wrong.
**2026-12-27 (night), Fable's review and the diagnostic builds.** A
read-only review (Fable) ranked the fixes: (1) a fast PIO interrupt that
only applies and stages, the rest at a lower priority; (2) blit steps
with interrupts on; (3) a trimmed path; (4) each port's next answer
(stream byte, BUSY) staged ahead in the two spare FJOIN_RX_GET registers,
for 6.4 MHz; (5) select -> read by a DMA lookup; not a core of its own.
Then two builds (fbdd85c, fe8eb5b) put meters in `s`; busworst on the Elf:
- 1.8 MHz: 2.76M cycles, 0 wrong; TPB -> service entry 0.3-0.5 us for
  2.29M, entry -> staged 1-1.5 us for 1.75M and 1.5-2 for 0.70M. The line
  interrupt applied only 14k cycles: its tick is not the cause.
- 4.0 MHz: 541 wrong of 587k INPs (0.09 %), every one late, every one the
  first in its drain; 584k of 1.58M cycles landed while a service ran.
- 6.0 MHz: 362,514 wrong of 2.18M (16.6 %), every one late (the bus had
  what was staged as it was driven), none never staged: so (f), `bus 10,
  meant 00`, is staging, not the drive. Cycles applied after a blit (the
  "other" path) are the 430+ us tail.
- The profile (6 MHz, CPU cycles of a service's first cycle, average and
  longest): entry to the word 81 (90), word and blit checks 56 (75), the
  INP checker 37 (221), applying 96 (225), working out and staging 124
  (149): ~394 to staged, ~1.56 us, plus the meters 184 (209) after it.
  No single hog: the whole path is slow. Target: ~150 cycles to staged.
**2026-12-27 (night, no bench): a timing model, and the lean path.**
- `model/cardtiming.js` (4c63d22) simulates core 0's bus service (the PIO
  interrupt, the line doorbell, the drains, costs in clk_sys cycles, a
  seeded jitter for SRAM contention); `Machine({ timing })` answers each
  INP P from what had been staged by then. Fitted to tonight's runs: 0 /
  0.36 / 15.7 / 35.5 % wrong (bench 0 / 0.09 / 16.6 / 31.6 at 1.79, 4.0,
  6.0 and 6.0 with the profile). The fitted `pre` (150 cycles) is ~0.58 of
  the profile's own figure, so changes are scaled by that; the fit can't
  tell where the rest of the time goes (the read point in the 1802's
  execute cycle and the IRQ entry trade off). The meter's "landed while a
  service ran" is probably inflated (a stamp can land just after the
  service's entry stamp): not used for the fit.
- Predictions, busworst % wrong at 4 / 5 / 6 / 6.46 / 8 MHz: tonight's
  firmware 0.39 / 13.6 / 15.4 / 20.0 / 79.5; the lean PIO path (fixes 1 +
  3, `FW_LEAN`) 0 / 0 / 0.09 / 0.34 / 1.5 (at twice its estimated cost: 0 /
  0.14 / 0.75 / 2.4); with the doorbell left at the same priority 1.7 at 6;
  + fix 4 about the same (T1/T2, select then read, are what is left); + fix
  5 (select by DMA) 0 everywhere to 8 MHz. `tools/q28-timing.mjs` runs
  these; `model/test/cardtiming.test.js` keeps the fit and the predictions.
- Built (3266929, 5bd8714; make test passes, not yet on the card): the PIO
  interrupt only drains, applies and stages, then waits for a word still on
  its way (bounded) instead of another interrupt; the checker (now against
  the answer staged before the cycle) and the meters run after each answer
  is staged; the doorbell is at priority 0x40, its drain, raster and restage
  with interrupts off, its slow side with them on; `vdp_bus_cycle()` applies
  a cycle and works out the next answer in one call (selects and STATUS
  inline). The profile's segments are now: to the word, word + checks,
  applying + the answer, staging, checker + meters, the whole PIO handler.
- **Next on the bench:** flash, busworst at 4.0, 5.0, 6.0 and 6.46 MHz (`c`,
  a minute or two, `s`); then LIFE-4 and out2 at 6.46 (no regressions: 0
  late lines, loads, the Q terminal). Compare with the predictions; if the
  lean path lands near them, refit and decide on fix 5 (T1/T2) or on the
  spec's clock. Fix 2 (preemptible blit steps) is still open: steps of up to
  1.8 us run with interrupts off.
**2026-12-27 (bench): the lean build regressed; the model rebuilt with Fable.**
The lean build (5bd8714, profile always on) measured 2.02 % wrong at 4.0
MHz (T1 / T2 mostly) and 16.4 % at 6.0; fbdd85c rerun at 4.0: 0.088 %
(T4 only). The old model had predicted 0 at 4 MHz: it fitted totals and
guessed which costs the restructure removed, but entry-to-staged was
unchanged (355 cycles vs 357) and the whole handler is 737 cycles (2.9 us).
The user's point, taken: the model leads what gets built, so it must match
the bench first. Fable rebuilt `model/cardtiming.js` (FW_DIAG, FW_PROFILE,
the lean variants, `BENCH`): no random jitter, costs by cycle kind,
interrupts-off windows; it reproduces all seven runs (1.8 / 4.0 / 6.0 diag,
6.0 profile, 4.0 / 6.0 lean) within ~30 %, including the lean regression
and which tests fail. Its reading: the lean `on_bell` holds interrupts off
across drain + raster + restage + pins (fitted 1.74 us), where fbdd85c's
service polled the ring after its raster; and the handler didn't get
shorter. Raw runs and the report: `plans/bench-runs/`
(`fable-model-report.md`). Fitted, not measured: the read budget (9.5 host
clocks + 40 ns), the doorbell lock, the cost by cycle kind.
- **Next: test the model before building anything.** Its predictions:
  fbdd85c (flashed now) at 5.0 MHz 3.3 % (T1 1.6, T2 3.3, T4 1.2 a round);
  the lean build at 3.2 MHz 0.2 % (T4 only) and 5.0 MHz 6.5 % (T1 2, T2 17,
  T4 6 a round). Then a scope on TPB, N0 and GPIO 45 (the service pin) at 4
  MHz for the read budget and the doorbell lock. Only if these land: the
  model favours a shorter doorbell lock (A) plus the profile, checker and
  meters out of the PIO handler (B), then the next VDATA byte staged ahead
  (fix 4) for 6 MHz.
**Corrected 2026-12-28 (afternoon): the "clean to 8.13 MHz" below is wrong for
T1-T4.** busworst wrote its test data (VRAM 030000-0F, IRQ_LINE, STEP1) once,
at load; every reflash zeroed it, and from about 02:00 every flash was done
under a running busworst, so T1-T4 compared 00 with 00 and could not fail
(the logs' wrong-INP snapshots show only 00/01/10/FF from then, never the
pattern). Only T5 (BUSY after BLT_OP) was measured. With the data back
(13:39, after the host reset and restarted busworst), same firmware: T1, T2
and T5 0 wrong at 6.46 MHz, T3/T4 (streamed VDATA0) ~14 % wrong at 4.5 and
6.46 MHz, 0 at 1.8: the stream's staging falls behind (the bus shows a byte
2-4 times running). busworst now writes its test data again every round
(not yet loaded on the Elf); no result counts unless a snapshot shows the
pattern. Still open: the stream read-ahead (fix 4) is needed after all.
**2026-12-28 evening (bench, busworst's data checked present in every run):
clean 1.8-7.0 MHz.** Old firmware with real data: T3/T4 13-15 % wrong from
3.19 MHz. Fixed in steps (45cd4d6, 73504ea): stream INPs the short way
(vdp_read_stream) and staged ahead (read_ahead: the byte after every INP
waiting); the drain re-reads the ring before leaving; a blit's end no longer
runs service() with interrupts off; the doorbell's STATUS restage and line
480's commit/palette trimmed (the locked line start 300 -> 164 cycles).
Result: 0 wrong at every step 1.8-7.0 MHz, 5.04-7.0 at 4 phases each (0.9-1.2 M
reads a clock), no late BUSY. **Still failing at 7.4 MHz and up**: T5's BUSY
after BLT_OP (hundreds a minute) and from 7.875 T3/T4 again. Method notes:
step the clock away and back between runs (busworst keeps step with the
video at a clock, so one run is one phase); count only runs whose wrong-INP
snapshots show the pattern; the trace build (cmake -DVDP_TRACE=ON) is too
slow to show the real failures above 6 MHz. Lead for 8 MHz: the CPU's bus
path costs ~2 cycles an instruction (dependent byte loads; X key: the stream
step alone 104 cycles), so a PIO + DMA stream (PIO2 when no load is armed)
is the likely way, not more trimming.
**2026-12-28 (bench, unattended through the bench agent): busworst clean to
8.13 MHz (WRONG for T1-T4, see above).** The scope showed the doorbell's lock behind every late answer and
the CPU's floor (1.45 us TPB -> staged) too close to 6.4 MHz's budget, so the
answers were moved off the CPU's critical path where possible (commits
45dd313 .. 9e5d8e9; `plans/bench-runs/2026-12-28-*`):
- bus_sel (PIO1's last 15 instructions) + two DMA channels answer a register
  select from `sel_tab`, the CPU's table of every register's read value
  (kept per cycle, `vdp_table_after`, checked exact in make test); the CPU
  never stages over a newer lookup (channel b's read address as the flag).
- The doorbell no longer drains with interrupts off; only each line start
  and STATUS's restage are locked. BUSY is set in the bus interrupt's first
  lines when the next word starts a blit. A fast path for data OUTs to
  plain registers stages the next answer straight from the table. The
  profile and the staging meters are off by default (console P, T).
- bus_mon's and tpb_count's TPB qualifier scale with the host clock (60 % of
  a TPB): the fixed 123 ns missed every TPB above ~7.8 MHz.
- Clock steps 7.0-8.13 MHz added (the Elf's 1802ACE ran busworst at 8.13).
- Ruled out by measurement: SRAM contention with core 1 (C key), code fetch
  from SRAM vs flash (6 %, X key), register access cost (~3 cycles).
Result (wrong data INPs; late BUSY after a blit's start): 0 at 1.8, 4.0,
5.04, 6.46, 7.64, 7.875, 8.13 MHz (0.6-1.7 M reads each); 7.4 MHz 1 late BUSY.
(The T4 stream read-ahead "not needed": wrong, see the correction above.)
- **Still to do before calling SPEC 3.2 met:** LIFE-4, OUT 2, the loaders and
  the Q terminal on this firmware (the user's to run); `s` showed one
  41-140 us interrupts-off window (service() at a blit's end?) that an INP
  would miss; bus_sel's lookup channel has no recovery beyond the next
  select; meters on (T) still make 6+ MHz fail, so diagnostics change timing.
- Side issue seen: after the console's power-on reset at 6 MHz the console
  showed CLKOUT 18 and HOSTCLK 0 kHz with 6000 kHz still on the pin;
  fbdd85c at 4.0 MHz also showed HOSTCLK 0 kHz. Not looked into yet.
**Decided 2026-12-28 (user):** 6.4 MHz (SPEC 3.2) is met by busworst;
pause the timing work and check the card thoroughly on hardware before any
more firmware changes. 8 MHz is welcome if realistic but not required.
LIFE-4's plan in cosmac-color-life went further (a 12 MHz, overvolted
1802); the user doesn't want overclocking for its own sake: it was there to
bring LIFE-4's generation times near the earlier versions'.
**2026-12-28 evening (bench): the video can stop for good.** Twice at
6.46 MHz under busworst (once after ~3 h, once within minutes) the card sent
~167 frames a second (lines too short) and the monitor lost the picture; the
bus stayed clean (0 wrong) and only a reboot brought it back. Cause: the
DVI's DMA interrupt (core 1) took its two channels to finish in turn; once
it was a whole block late both had finished, the chain had restarted the
one not reloaded, and every reload after that hit the running channel.
945ed14 checks which channel finished and, out of step, resets the HSTX and
starts again at a frame (counted in s). Since then: 2 restarts in ~1 h,
both in vertical blank (DVI line 4) with both channels done, so core 1's
interrupt was held off for over a line (31.7 us): what holds core 1 that
long is not known yet. busworst at 6.46 after the flash: ~4,500 rounds, T1-T5
no new errors (snapshots by the bench agent's obs; the T4 000B on screen is
the reflash's own round: the Elf freezes with CLKOUT and resumes on a card
with no test data).
**Resolved 2026-12-28 (bench): what held core 1.** A build recording the
interrupted PC put it just after `msr PRIMASK` in `video_render_one`:
core 1 spun on the video ring's lock with interrupts off while core 0 held
it, and in vertical blank both cores poll the ring nonstop. 1c81687 checks
whether a line can be claimed without the lock and waits for the lock with
interrupts on. Soak at 6.46 MHz under busworst, 22:33-00:02 UTC (~1.5 h,
146 M lines, 166 M INP reads): 0 DVI restarts (13 in the 2 h before it),
longest gap between DVI interrupts 31 us (a line is 31.7), 0 wrong, 0
late lines; busworst's T rows unchanged between snapshots from 22:47 to
00:01 (the counts on them are earlier reflashes' rounds).
**2026-12-29 (bench, user): ~21 h on the same flash.** 2,162 M lines (0
late), 2,460 M INP reads (0 wrong), 0 DVI restarts, longest DVI interrupt
gap still 31 us. The user flipped RUN after ~15 h: the card counted 1 reset
and 2 host-power blips under 100 us (filtered, host off 0 times), so a RUN
flip on this Elf makes short blips on the power sense. busworst then ran
~6 h from zero with T1-T5 clean on screen.
**2026-12-29 (bench): restarts again, rare and not from the lock.** out2 at
6.46 (DMA-loaded, the bench app open) then LIFE-4 at 8.13: 8, then 12 more
DVI restarts in ~10 min each, every one with core 1 asleep in WFE
(interrupts on), so nothing on core 1 held them off. 985e9d8 meters the
active line's tight spot (the pixel channel reloaded while the 9-word
command list runs; FIFO 8 words): LIFE-4 at 8.13 for 36 min, 0 restarts,
the least left 3 of 9 words with the FIFO full, core 0 idle. Tried as
triggers (bench agent, LIFE-4 running): `H` x5, `k` (1,411 late lines,
its own doing), 40 `s` in a row: none; `p` once: 1 restart (DVI line 3,
75 us after the interrupt before: over a line late, FIFO 7, core 0 in the
main loop), then `p` x4: none; `+` at the top of the range: 1 (line 4, 0
us after the one before, core 0 in its line interrupt). Both at the start
of vertical blank, where the earlier ones were too. What delays core 1's
interrupt by a line or more while it sleeps is not found; the bus fabric
(core 0 writing, DMA at high priority) is the suspect, not proven. Also
seen in out2 at 6.46, separate: core 0 in one bus service up to 11 ms (4,359
words, the host streaming as fast as they are applied), so its raster and
the lines it had claimed waited: 35 late lines, ring peak 111.
**Resolved 2026-12-30 (bench): the trigger was a DMA load, the weakness
the split line.** The count, read before and after each load (the bench
app open for the load only): 51 -> 60 in one out2 load, and 49 overnight
had come with the load before. The last of those came mid-picture 31 us
after the interrupt before, about 1 us late: an active line went as two
blocks (the 9-word command list, then the pixels), and the pixels' channel
had to be reloaded while the list ran, ~1 us with the FIFO 8 words deep;
the DMA loader reads its image from PSRAM through the XIP cache, so any
stall of that order restarted the output. bd98d7c sends each visible line
as one block (the commands kept in front of each ring slot): the margin
meter went from 3 of 9 words left to 320 of 329 (~30 us). Since: four out2
loads by DMA (the bench app, RUN, as the user always does), each followed
by 2 min at 6.46 MHz: 0 restarts, 0 resyncs. The 62 us "longest gap" at
DVI line 47 is not lateness: a blank line's few command words finish
their DMA early, so the gap stretches where blank meets picture. Still to
do: core 0's long bus services at 6.46 (up to 11 ms, 4,358 words, around
the load; ~1.2 ms in the show), which make the raster jumps (28,562 after
the four loads) and late lines (41, 26 of them core 0's).
**2026-12-30 (bench): the long services, measured and one fix tried.**
The bus profile (`P`) with out2 at 6.46: the handler costs ~826 CPU cycles
(3.3 us) a word on average, the plain-write path ~600, while the host sends
a word every 2.48 us: core 0 can't keep up with a stream, and everything
below the bus interrupt waits. Not memory contention (`C`, core 1 held:
the same costs). 51dbafe did the doorbell's line work from the drain,
between words, once two lines behind: out2 drew wrong (no checkerboard,
stars, plasma or first ship; the wipes another colour), with 391 resyncs
(the doorbell's raster loop, cut into, went round the frame: ead4247) and
then, with that fixed, 25 wrong INPs that were not the STATUS race ("bus
04, meant 00"): the line work restaged STATUS and the select table over
answers staged for words still waiting, the read-ahead's among them. Taken
out again; kept: a line whose slot is still being drawn 8 lines on is
skipped (it went out late anyway, and drawing over the slot mixed two
lines), and the raster loop follows the line now. `make test` cannot see
any of this: bus.c and video.c run only on the card. What remains is the
cost per word; until it is cut, out2 at 6.46 has late lines and the raster
lags behind long services, as on bd98d7c (which draws out2 right).
On the card, 1a4b19a with an out2 load at 6.46: 1 DVI restart (DVI line 4,
core 1 asleep: the vertical-blank kind, unexplained, seen twice the day
before with `p` and `+`), its resync and 524-line jump, and 1 "bus 04,
meant 00" (bd98d7c shows that too, once per load, in out2's first reads).
Inconclusive on one load; the card was put back on bd98d7c. Open: the
vertical-blank restarts (console `W`, core 1 kept awake, is ready to try)
and cutting the bus handler's cost per word.
**2026-12-30 (user):** out2 on bd98d7c at 6.46 MHz overnight, after a full
reboot and a DMA load, ~9.5 h (frame 2047635): 0 DVI restarts (not even the
vertical-blank kind), 0 resyncs, 60 late lines in 983 million, the margin
320 of 329 words all night. The cost per word is unchanged: 1.7 million
raster jumps (the most 483 lines), the longest service 11.0 ms, and 6432 of
8.6 million INP 2 not what the card meant (0.075 %, the same rate as a
single load: "bus 06, meant 07, staged 00", all but one first in their
drain after a select). The 245344 Q framing errors are out2 switching Q in
time with the plasma scene's scroller, read as 1200 baud: harmless. Still
unexplained: "STATUS right after a blit started, BUSY clear" (1088; earlier
runs 120-3252).

## 🟠 Before building hardware

### Q-02 · Bring-up untested on hardware
The firmware (`firmware/`) builds but has not run. Unconfirmed: the
Core2350B's header pin positions (wiring is by silkscreen label), the LED pin
(GPIO 39, from the SDK's board file), and the RGB332 lane order of the HSTX
TMDS encoder (if red and blue are swapped on screen, the fix is in
`firmware/src/dvi.c`, not the wiring).
**Action:** when the Core2350B1 arrives, follow `bringup/BRINGUP.md`; record
results here.
**2026-12-03 (user):** Waveshare's pinout and dimension images (pasted by the
user; the wiki refuses automated fetches): 25.4 mm square, outer and inner
ring of pins on a 2.54 mm grid (not breadboard-friendly; perfboard fits),
every GPIO 0-47 brought out (47 is PSRAM CS), and VBUS is the only 5 V
input (no VSYS). Header positions are now known; the LED on GPIO 39 and the
HSTX lane order are still to confirm on hardware.
**2026-12-06 (user): first picture.** Stage 1 on perfboard (wired from
`bringup/hdmi.html`, BOOTSEL and RESET buttons added that day) shows the
test pattern "exactly as expected", the box moving. So the pad map, the
HSTX pin order (Pico DVI Sock), the 270 Ω series resistors with
straight-cut perfboard wires, and `dvi.c` work on real hardware. Still to
note: the LED on GPIO 39 and the USB serial line (60 frames/s).
**Resolved 2026-12-06: HSTX lane order.** The user's photo of the monitor
matches `testpattern.png`: bars white, yellow, cyan, green, magenta, red,
blue, black; red, green and blue ramps in place. No swap in `dvi.c`.
**2026-12-06 (user): hand wiring is the hard part.** The module's inner
ring and the HDMI breakout face down left no room for wires: R1-R8 are
wired lead to lead, and keeping them from shorting was "really difficult".
Stage 2 (three ICs, about 40 more wires) on the same perfboard
would be much worse; how to build it is open (see Q-17).
**Resolved 2026-12-27 (user):** the card is up and running on the Elf II (video, bus, loaders, host clock); nothing left to prove for bring-up. The build method question went to Q-17/Q-18, both parked.

### Q-03 · Host connections for the user's three machines
Spec §3.3 lists the adapters. Still to confirm from schematics:
- Does the Membership Card's 30-pin header carry N0-N2, TPB, MRD and the data
  bus? If not, its adapter connects at the 1802 itself.
- How the AVI Elf II decodes its ports.
- Whether port 3 (N0 set) disturbs an 1861 selected by N0 alone on these hosts.
**Action:** check the schematics; update SPEC.md §3.2-3.3.
**Resolved 2026-12-03 (AVI Elf II part):** from the AVI ELF II repo
schematics (main board, Hyperboard rev 1, ELF II SD Card, STG ELF 2K Disk,
VIP Keyboard), recorded in SPEC.md §3.3 "AVI Elf II". Every J1 signal is
on the 86-pin bus, so the adapter is a plug-in bus card. On the stock board
the 1861 is on N0 (ports 1/3/5/7) and the keypad/display on N2 (4-7), so
ports 2 and 3 work only with the 1861 removed (the user's plan when using
the card). The user has a Hyperboard rev 1, an ELF II SD Card and an STG
ELF 2K Disk card, all unbuilt; first use is the bare board (P = 2), then the
SD Card (P = 2, or 6 with the VIP Keyboard) or the Hyperboard (P = 5, or 2
with its UART on 6 & 7). Every card drives `X23`, so main-board J4 moves
there whenever P is 4 or above. Membership Card part still open.
**Decided 2026-12-03 (user):** the card should work with the bare board and
with each of the three cards (one at a time), so the Elf II default is
P = 6 with main-board J4 on `X23`, and the bus card drives `X23` (jumpered) when
it is the only card. Using the Hyperboard's parallel ports (CDP1852) needs
P = 5 instead (SPEC.md §3.3).
**Note:** programs name the ports through `DATA`/`CTRL` equates, so P = 5
or 6 means re-assembling them with new values.
**Idea 2026-12-22 (user), for the Membership Card later:** wire its front
switches (RUN, LOAD, MP, IN, the data toggles) so the card can work them as
well as a person can. The card could then drive the whole Elf for
unattended tests: reset, load, run, single-step, flip RUN (today a test
needs someone at RUN; the bench agent can only reach the card). Free GPIO
for it: 0/1 (the UART is gone), 45-46 (Q-21); more needs an expander.
Not started.
**Decided 2026-12-27 (user):** a nice-to-have, not a need. RUN is a switch on the Elf II, not a button, and the Elf is not to be modified for it, so no remote RUN.

### Q-15 · Elf II bus card (stage 2 bring-up)
Designed 2026-12-03: `bringup/BUSCARD.md`, netlist `bringup/buscard.py`,
GPIO map `firmware/src/pins.h`. 74LVC245A ×2 in, 74AHCT245 out (220 Ω
series), 74LVC06A open-drain for U4 /OE, /INT and /FLAG (reset-safe), 74HC27
+ diode + jumper for X23, three port-select switches, USB and bus 5 V
diode-ORed into the module's VBUS. **Decided 2026-12-03 (user):** no soldering
into the expansion slots (they get real connectors later). Bring-up wires J1
to the main board's DM2-DM4 headers instead (D0-D7, N0-N2, MRD, TPB, RUN,
EF2, +5 V, GND; no INT, no X23), so it runs on ports 2/3 with /INT
unconnected. A pogo-pin fixture pressed onto an empty slot is the fallback
if INT or X23 is needed before the PCB.
Still to confirm:
- The module's VBUS input path: whether it tolerates ~4.6 V after a
  Schottky (its regulator's dropout) and whether anything on the module
  back-feeds the pin.
- 74LVC06A partial power-down (outputs high-impedance with VCC = 0) and the
  74AHCT245's input behaviour with VCC = 0 and 3.3 V on its inputs (USB
  powered, Elf off): check the TI data sheets.
  **Resolved 2026-12-04:** SN74LVC06A (SCAS596N) and SN74LVC245A
  (SCAS218X §9.1) specify Ioff (±10 µA at 5.5 V, VCC = 0): safe.
  SN74AHCT245 (SCLS233S) has no Ioff; its I/O clamp to VCC (§6.1, IOK
  ±20 mA), so a DOUT GPIO driven high with the Elf off back-powers the
  Elf's 5 V rail through U4. **Firmware rule:** DOUT stays low (or input with
  pull-down) except while DOE is asserted during the card's own INP cycle,
  which can't happen with the Elf off. For the PCB, consider a dual-supply
  74LVC8T245 in place of U4.
- Current draw from the Elf II's 7805 (module + HDMI + logic), once built.
- For the PCB: which face of the edge tab carries the odd pins, and board
  thickness (1.6 mm assumed).
- How to reach DM2-DM4 among the keys: underside headers or a wired
  pigtail to a 2 x 10 IDC socket (BUSCARD.md). **2026-12-03 (user):** the
  keys are soldered to the main board (so no VIP Keyboard); DM headers not
  fitted and possibly hard to reach, but the user prefers them.
- Firmware: the bus-monitor step (BUSCARD.md step 3) does not exist yet.
**2026-12-03:** the build checklist (`bringup/checklist.html`, generated from
both netlists, 237 items) is published as the private claude.ai artifact "VDP
bus card wiring" (https://claude.ai/artifact/W8mcsPSuWdSNKV5RE4txAn); ticks
are kept in its db, so republish it after any netlist change. Part references
are now unique across both stages (stage 1 USB is J6; bus card R11-R22, SW3).
**2026-12-04:** BOMs generated from the netlists (`bringup/bom.py`,
`BOM.md`): `bom-tht.csv` for DigiKey/Mouser upload (all MPNs checked live
on DigiKey; Mouser unconfirmed, its site timed out) and a draft
`bom-pcb.csv` for JLCPCB/PCBWay. Changes forced by availability: no DIP
74LVC06A exists (SOIC-14 + Chip Quik PA0003C adapter); SN74HC27N for the
NRND CD74HC27E. The Core2350B's 64 pins are four 2 × 8 headers (Zephyr
board page), socketed with 2 × 8 female headers. Tayda: site blocks
automated access, so commodity lines carry a search term, not a SKU; it
appears to stock no LVC/AHCT logic. Still open: the Saiko BRK-HDMI-A
breakout's pin labels.
**Action:** build on perfboard after stage 1 works; record results here.
**Decided 2026-12-06 (user):** build stage 2 on a stripboard (41 strips ×
34 holes) beside the stage 1 perfboard, joined by loose jumper wires:
`bringup/bus.html` (busguide.py) is the step-by-step guide, `bom-strip.csv`
the parts. The Nano is dropped (Q-16): the RP2350 is the loader. Not built
yet; parts to order.
**2026-12-06:** parts ordered, with a spare of each chip; the design as
ordered is tagged `stage2-strip-v1`.
**Decided 2026-12-07 (user): stripboard v2**, from the design review (Q-23)
and before any stage 2 wiring. No new chips; resistors from stock:
- 10 kΩ pull-downs R23-R28 on all six 74LVC06A inputs (DOE, INT, FLAG,
  loader clock and data, DMA): a loose jumper wire or an unplugged module
  must leave U4 off and every open-drain line released, not floating.
- 100 kΩ pull-downs R29-R32 on N0-N2 and TPB (bus side), so they read 0
  with the card out of its slot.
- Host-power sense: U3 B8 on +5V_BUS, A8 to GPIO 10. The firmware leaves
  the bus alone (DOUT low, DOE off, no decoding) unless it reads 1. Not a
  guarantee on its own: an unpowered U4 back-fed through DOUT could lift
  +5V_BUS, so the rule above (DOUT low except during an INP) stands.
- GPIO remap (pins.h): every bus line, /DMA_IN and /CLEAR included, in
  20-46, one PIO block with base 16; slow lines (INT, FLAG, loader EFs, Q,
  port switch, power sense) on 2-10; 39, 45, 46 and 11 kept for card
  memory (Q-21). GPIO 35 is no longer reserved for CLKOUT (Q-13). The
  firmware drives DOE, INT, FLAG and DMA low as outputs from the start.
Result: bus.html 107 cuts (6 by knife), 56 links, 36 jumpers, 42 perfboard
wires; `BUSCARD.md` "What this build can test" lists every option against
it. **Open:** SW3 = 0 or 7 is undefined in SPEC §3.2 and pins.h (propose:
card off the bus). For the bus-monitor step: at the end of an OUT cycle
/MRD may rise before N clears, a brief false INP; log the N-to-/MRD skew
before ever enabling DOE, and commit an INP's side effects (VDATA advance)
only at TPB.
**2026-12-07: interim breakout (F1).** Until the parts arrive, a
WCMCU-0108 (TI TXB0108, chip marked YF08E; the user may have more) carries
the loader's three lines: `bringup/BREAKOUT.md`, firmware
`cosmac_vdp_txb.uf2` (loader pins inverted, OE on GPIO 11). **Resolved
2026-12-07 (user):** the breakout has no OE pull-up (only the chip and two
capacitors), so the RP2350's reset pull-down on GPIO 11 keeps it disabled
until the firmware enables it. The Elf's 22 kΩ EF
pull-ups load the TXB0108 (TI wants above about 50 kΩ): about 0.8 V low,
inside the 1802's 1.5 V limit.
**2026-12-08 (user): breakout on the Elf II, loader fails; the TXB0108
doesn't pass A to B.** Wired from the "VDP breakout wiring" artifact
(private, made this session; ticks in localStorage). Done and good: the
loader bridge answers on USB ("bridge ready (protocol 1)"); the bootstrap
`keyin` prints for `--clock-ef 3 --data-ef 1` decodes correctly (B3/BN3
clock, BN1 data; the "Wiring: Arduino D2 /EF2" block the tool prints under
it is generic and wrong for these flags); the user beeped slot pins 74/66/18/80
to 1802 pins 21/24/4/20 as Claude told them, **but /EF3 is 1802 pin 22**
(24 /EF1, 23 /EF2, 22 /EF3, 21 /EF4; caught 2026-12-09): if 74 beeped to
21, the clock wire is on /EF4 (slot 78), to re-check (the even row is the right-hand row seen from the
front; pin 2n is the n-th contact from the +5 V end). `send` sent
everything (273 bytes, 1.0 s) but "Q stayed off", the Q LED stayed off
and the bootstrap was still at 0000. **Found:** the CDP1861 was fitted;
its EFX drives /EF1 (the data line) every frame, so it must come out
(now in BREAKOUT.md). Pulled, still no load. The ground from the Elf to
the breakout had been loose for part of the evening (re-soldered). An EF
display program (Q-11-style bench test: EF1 → 01, EF3 → 10 on the hex
display, `F8 00 B2 F8 30 A2 E2 F8 00 3C 0D F9 01 3E 11 F9 10 52 64 22 30 07`
at 0000) read 00 throughout a slow send (loader `T` 60000/60000 then `D`
FF 00, so 60 ms phases). Scope: OE 3.3 V, idle A1/A2 3.3 V and B1/B2 5 V
(correct), A1 clocks and A2 shifts during the slow send, but **B1/B2 stay
at 5 V**, even with B1 off the slot (47-100 kΩ to VB). VA/VB/OE/GND all
right against the breakout's GND. Data sheet checked (TI SCES643L, rev.
Feb 2026): pin-out matches the breakout's labels; OE active high
referenced to VCCA; §9 "any power supply can be ramped up first", but OE
"must not be enabled until VCCA and VCCB are fully ramped and stable";
§8.2.2 VOL = VCC × 4.5 kΩ / (Rpu + 4.5 kΩ), 0.85 V with 22 kΩ. **Not yet
known:** whether the chip is dead (the user doubts it) or something on
the board between header and die; the Q path (B3 → A3 → GPIO 6) is
untested. **Next, in order:** (1) restart the module (USB replug; no reset
button on this build) with the Elf already on, so OE rises after both
supplies, then the slow test; (2) scope on the chip's own legs (TSSOP-20:
2 VCCA, 19 VCCB, 10 OE, 11 GND; pin 1 A1 → pin 20 B1, pin 3 A2 → pin 18
B2); (3) B3 through 1 kΩ to VB, then GND, reading the loader's `Q`
command (no Elf: GPIO 6 is input only); (4) bench test with VB from the
module's VB pad, B side unwired. **If the chip is dead:** a spare WCMCU
(test unloaded first), or no level shifter: an NPN per EF line (4.7 kΩ
base from GPIO 4/5, collector to slot 74/66, emitter GND), a 10k/20k
divider from Q (slot 18) to GPIO 6, and the normal `cosmac_vdp.uf2` (its
polarity, 1 = pull low, suits the transistors; the `_txb` build would
assert both at idle).
**Plan 2026-12-08 (user):** the stripboard's DigiKey order has shipped
(usually a day or two). Before building the whole stripboard, a minimal
test with the specified parts brings up loading and Q: U5 74LVC06A (on
its SOIC adapter) at 3.3 V with only the loader gates, as in buscard.py:
gate 4 (pin 9 ← GPIO 4, pin 8 → slot 74 /EF3) and gate 5 (pin 11 ← GPIO
5, pin 10 → slot 66 /EF1), 10 kΩ pull-downs on pins 9 and 11 (as
R26 and R27 on the stripboard), unused inputs (1, 3, 5, 13) to GND; U3 74LVC245A at
3.3 V, DIR (1) and /OE (19) to GND, only channel 7: B7 (pin 12) ← Q
(slot 18), A7 (pin 8) → GPIO 6, unused B inputs to GND; 100 nF on each
VCC; module G to Elf GND. Normal `cosmac_vdp.uf2` (not `_txb`). The
parts then move to the stripboard's sockets. A guide page for it is
still to make.
**2026-12-09 (user):** the parts are due Tuesday. The WCMCU used was
suspect from the start: a cat had dragged it (bagged, legs not yet
fitted) into another room. The user ordered 12 and will look for
another; test it unloaded first (B side unwired, VB from the module's VB
pad, scope on B1 during the slow test). For that interim test it may
also use cosmac-loader's default lines (clock /EF2 slot 70, data /EF3
slot 74, no `--clock-ef`/`--data-ef`), leaving the 1861 in; /EF2 is only
taken by the card's /FLAG. **Decided 2026-12-09 (user):** no
change to cosmac-loader's `avi-elf-ii` (EF2/EF3; changing it would force
the 1861 out for everyday loading) and no new profile: the EF-line loader
on EF3/EF1 is only for the interim breakout and stripboard bring-up,
since the full card loads by DMA (Q-19). Pass `--clock-ef 3 --data-ef 1`
(web page: Advanced → Clock /EF 3, Data /EF 1, remembered by the
browser). Upstream bug, not yet filed: the CLI prints the profile's
fixed wiring text (Arduino D2 → /EF2 ...) under a bootstrap built for
overridden EF lines.
**2026-12-10 (user): this WCMCU is dead (A to B).** A solder blob had
bridged several B pins; cleaned. Bench test with no Elf (VB from the
module's VB pad): supplies and OE right on the chip's own legs (2, 19,
10, 11), the legs beep to the header, A1 pulses on the chip leg during
the slow test, B1 on the chip leg (pin 20) never moves. Next: a spare
board, bench-tested the same way before it goes near the Elf; else the
74LVC06A/74LVC245 minimal test when the parts arrive.
**Correction 2026-12-10 (user):** the second board came from a separate,
unopened package of 6 (two packages), so "a bad batch" was Claude's
assumption, not a finding. **The chips are TXS0108E, not TXB0108**
(marking YF08E = TXS0108E PW in TI's addendum; TXB0108 PW is YE08; the
listing says TXS0108E): a pass transistor with smart pull-ups (4 kΩ
high / 40 kΩ low, off with OE low; data sheet SCES642L §7.3.5), no
power sequencing needed (§9). The dead boards showed no pull-ups at all
(unloaded A and B at 0 V on the scope; B read 5 V only with the Elf's
pull-ups), with VCCA, VCCB, OE right on the legs and OE steady on the
scope. **Boards 1-3 failed, board 4 passed** a screening test (VA, VB
from the module's VB pad, GND, OE; pull-ups present; grounding An pulls
Bn low and back), now in BREAKOUT.md. Reviews of these boards report
2-3 bad in 6.
**2026-12-11 (user): the EF-line loader works; Q is noisy.** Board 4 on
the Elf (VB on Elf +5 V, B1 slot 74, B2 slot 66, B3 slot 18, 1861 out,
`--clock-ef 3 --data-ef 1`): qterm.hex loaded and runs; its lines scroll
on HDMI and the console. But `cosmac-load` still reported Q not seen at
the end of the load, and the text has errors: console `s` gave 1200
baud found, **2438 framing errors in 31,617 bytes** (~1 in 13), edge ring
peak 27-34 of 1024 (no overflow). The errors are nearly all a 1 bit read
as 0 just after a 0 bit or the start bit (A→@ 41→40, M→L, I→H, Q→A
51→41, E→A, space→NUL), and CR/LF are lost (lines merge): the card sees
the Q-on to Q-off change late, or extra edges around it. Claude's
hypothesis was the TXS0108E's one-shots ringing on the long A3/B3 wires,
but **the user scoped A3 and B3 and they look about the same**, so that
is not shown. Not yet checked: pad 6 against 1802 pin 4 at a fine time
base around the falling edge (fall time, glitches); how qterm.c turns
edge times into bits (`firmware/src/qterm.c`; edges are stamped in a
GPIO ISR on core 0, `qterm_rp.c`, default priority, while core 0's main
loop also renders lines, `main.c` up to 4 a pass, and the bus/line
events run at the highest priority) and whether anything delays that
ISR by a large fraction of a bit (833 us); the 1802's own bit timing
(qterm.asm, 93 instructions a bit; is the Elf's crystal 1.79 MHz?).
Ready to try: Q through a 10k/20k divider to pad 6 instead of the
TXS0108E. **Also seen:** slowest line 26-28 us of 31.7 with qterm's text
scrolling, and core 0 had drawn ~4.08 M of 23 M lines, against 16 us
and ~1,000 lines on a still screen (2026-12-07): no late lines yet, but
the margin is thin; find what costs that (scrolling? the console's USB
printf of each character?).
**2026-12-12: two pre-build reviews of the stripboard guide** (Fable
agents, read-only, each with its own connectivity check rebuilt from
bus.html's data). The first found the guide drew every chip notch-left
with "pin 1 bottom-left" though U2-U5 are placed notch right: fitted as
drawn, four chips backwards with VCC and GND swapped (U4 on 5 V). Also
orientation check 2 named strip 4 (/LOAD) for /DMA_IN (strip 5), bodies
that overlapped, resistors on 3-hole spans, U5's adapter in a machined
socket, no pre-power steps. All fixed (f02d826): bodies modelled in
busguide.py, U5 on the user's 0.6 in adapter (pin rows 6 steps apart: 7 holes, on two
1x7 female headers), parts re-placed by search. The second found no
shorts, opens, reversed chips or wrong supplies; its fit and text points
are fixed too: links that ran over other pins (now avoided, three long
ones marked "route round, not straight" with realistic lengths), the
standing resistors' body side, header S's real pieces, the outer strips
cut at the slot mouth, the 3.3 V check needing USB and the S10/T4 wires.
Left as is: JP1/JP2's shunts sit tight between S's Dupont housings
(tweezers). The guide also gained zoom, a hole readout under the pointer,
and a cuts-only view (user, for checking at the bench).
**2026-12-12: decoupling, and a third review.** The user saw C1-C5 weren't
at their chips: their paths to the chips' other supply pins were 67-161
mm. busguide.py now ties each 100 nF to its chip (DECOUPLE): own return
links, loops measured through copper and wire (at most twice the chip's
diagonal plus 30 mm, a rule of thumb). A third Fable review then found no
electrical error (its own netlist rebuild matches) but that links were
measured straight through sockets and U5's female headers, and C4 sat in
a header row: sockets and the adapter's headers are now walls a link goes
round (its length estimated round the nearer end), capacitors stay out
of the header rows. Loops now 54-71 mm (the reviewer's own routing gave
about 68-71). 117 cuts (8 knife), 62 links.
**2026-12-12: a fourth check; links routed for real.** It found link
lengths still understated and routes that didn't exist (one corner per
obstacle, legs never checked). busguide.py now routes every link on the
hole grid (A*, 8 ways): never over another part's pin or a header pin,
never across a socket (pin rows included) or U5's headers, not diagonally
between two blocked holes, not into the slot; no link ends in a header
row. The guide draws those routes. That exposed a closed pocket at the
top right (S housings, JP1/JP2, R24/R25, the corner): R23 and R24 now lie
flat under U5's adapter (about 8 mm clear, by U5's input and GND pins),
C4 sits by U4's VCC pin (12/2-11/2), and a 5 V-to-every-S/T-pin meter
check was added. Decoupling loops 64-94 mm: C3's (U5) is long because
U5's GND pin is reachable only through the adapter's open side; the
limit is twice the chip's diagonal + 35 mm (+25 for the adapter), rules
of thumb. 115 cuts (6 knife), 60 links, about 2 m of wire.
**2026-12-12: a fifth review: ready to build.** It walked all 60 routes
hole by hole (all clear and shortest possible), rebuilt the copper
independently (no shorts, no opens) and measured the decoupling loops as
the guide gives them. Its one electrical point: U4, the 5 V bus driver,
reached the power input only through link chains (GND 227 mm, +5 V 167
mm). PWR moved down a row (GND now 12 mm) and FEEDS gives U4's VCC its
own link from PWR (45 mm). Also: the +5 V-to-S/T check excepts S10
(D2's diode drop), thin link wire recommended (not required: links can rise over parts, user), fit tips for R23, R25, C1,
C5, C6.
**2026-12-13 (user): the stripboard's cuts are done.** A sixth check (on
the PWR move and U4's feed) found it ready to build; its notes are in
the guide (PWR fit after U4's socket, C6 lean, S10 reads ~0.2 V on diode
test, 0 V = D2 bridged). The guide gained click-to-select, bundled links
drawn side by side with a fitting order, and the note that links may run
on the copper side (user: links and parts can go either side; all
soldering is copper side; thin wire is preference). The user made all
115 cuts, beeping each (knife cuts too); Claude compared photos against
the cut map: every drilled cut in place, none extra. **Next:** links,
sockets and parts, then the Before-power list.
**2026-12-14 (user, mid-build): the guide's fitting order is wrong in
places. Logged only: finish the build first, then revise with the rest
of the user's notes.** (1) Flat resistors and diodes should go in first,
before the links: some now have to go in under link wires, which is
hard. Standing ones still go last. (2) The IC sockets should go in early
too, since some links route round them. (3) With the sockets in, the
links that now route round them could run straighter on the copper side
(they are insulated). So busguide.py's order would be: flat parts,
sockets, then links (copper-side ones over the socket pins allowed),
then standing parts and the rest. Also on the page: net highlighting
(pick a net; its strips, links and pins light up, with a beep list).
**2026-12-15 (user): the stripboard is built** (sockets, parts, headers,
links, wires; no chips yet). Its test plan is `bringup/bustest.html`
(from `bustest.py`, on the site): cuts by eye, rails, every net in one
piece, all 258 neighbouring net pairs with the reading the resistors
give, resistors and diodes, bench volts (5 V at 100 mA limit), then volts
in the Elf (PWR wires to Slot 5 pins 2/80, card in Slot 1 or 2), stop
points, and a jumper table (Elf test: JP1, JP2, JP7, JP8 on, rest off;
first power-up also JP5, SW3 = 2, J4 on N2, 1861 out). **Next:** the
user works through it, then fits the chips. The user's Elf (an AVI
Elf II, newer than the manual's photo) has C16-C20 near the slots
unfitted; the user plans C16 (Slot 5) and C19/C20 (Slots 1/2). Their
values and rails are unconfirmed (no Rev D schematic found): check the
AVI manual's parts list.
**Lead (2026-12-11, Claude and a Fable review agent):** `on_edge`
(`qterm_rp.c`) drops an interrupt that has both RISE and FALL latched,
taking it for a short pulse; but fall-rise-fall (a bounce on the falling
edge, Q on to Q off) latches both too, and then the net fall is lost.
The level comes from the event bits, never from the pin, so the decoder
(`qterm.c` `edge`/`advance`) keeps Q on: every 1 until the next real
edge reads 0, exactly the errors seen; a lost fall before the stop bit
is a framing error and state 2 then waits for a fall, swallowing the
next start (merged lines). The window is the GPIO IRQ's latency
(default priority; the bus/line `service()` runs above it every line),
so a bounce of a few us, invisible at 100 us/div, is enough. Tests:
scope pad 6, single shot, falling trigger, 100-500 ns/div, short ground
lead, against 1802 pin 4; firmware: count "both" events in `s`, or read
`gpio_get()` in the ISR and record an edge whenever the pin differs from
the last recorded level (likely the fix whatever the analogue cause).
The 10k/20k divider (no one-shots) is the hardware A/B. The review
agent was pointed at the skip logic among other things, so its
agreement is not fully independent.
**Resolved 2026-12-11 (user, lunchtime): Q was a loose wire.** Q looks
clean on the scope now; regisdemo and regisscene both ran on the Elf
(user videos, not committed). Console during regisscene: 35,262 bytes
at 4800 baud, **2 framing errors**, edge ring peak 101 of 1024 (make
test estimates 166 for regisscene). The both-edges skip above is still
a latent weakness (a real bounce would lose an edge) but not the cause
here. Also seen: the loader loaded only with the scope probe on B1
(clock): probably the TXS0108E's one-shots ringing on the long clock
wire, damped by the probe's ~10-15 pF (try 100 pF from B1 and B2 to
GND; the stripboard's 74LVC06A removes it); the first regisdemo run
showed regular vertical stripes over the whole picture, border
included, gone after a reset of the RP2350 (DVI link or the capture
device; if it recurs, look on the monitor and check `s`); in
regisscene the ball is translucent by design (complemented plane 3,
entries 9-14 amber) and tears because each move is drawn live over Q
with no double buffering or vblank wait.
**2026-12-11: slowest line 38 us of 31.7 during regisscene** (0 late;
core 0 drew 1.30 M of 9.35 M lines), after 16 us on a still text screen
and 26-28 us with qterm text scrolling. The figure is wall-clock per
line, so a core 0 line interrupted by the bus/line service, Q edges or
USB counts that time too. To do: record which core drew the slowest
line and its time with interrupts excluded, before trusting the margin.
**2026-12-12 (user): tekdemo runs on the Elf** through the breakout:
`[Tektronix 4014 graphics]`, 5459 bytes at 1200 baud, 1 framing error
(likely at a start-up or hand-over, not counted further), edge ring
peak 19 of 1024; slowest line 31 us of 31.7, 0 late (core 0 drew 482 k
of 3.56 M lines). **tekscene runs too:** 42,938 bytes at 4800 baud, 2
framing errors, edge ring peak 72 of 1024; slowest line 38 us of 31.7,
0 late (core 0 drew 1.21 M of 10.1 M lines). **LIFE-5 runs too** (same
boot, after tekscene): ~37,700 more bytes at 4800 baud with 1 more
framing error (3 in all); the edge ring peak rose from 72 to **90**,
where make test's replay estimates ~1 for LIFE-5. Likely cause: the
model doesn't stall core 0's main loop, the card does while it prints
to the USB console (the `s` status itself, the `[text]`/`[ReGIS]` lines
and the counter's text); unconfirmed. Harmless at 90 of 1024, but the
estimate and the board disagree. Slowest line 38 us, 0 late. **All
LIFE-5 keys work as in the emulator (user):** 0 counter, 1 new soup, 2
background, 3 colour. A further 28,300 bytes with no new framing errors
(3 in 108,951), ring peak still 90, slowest line 37 us, 0 late.
**2026-12-07: firmware (F4).** SW3 = 0 or 7 takes the card off the bus,
as proposed above (SPEC §3.2 now says so; user to confirm). The firmware
starts with INP answers off (console `d` turns them on) so D0-D7 are
never driven before the bus monitor has been checked (BUSCARD.md step 4);
`bus_inp` re-checks N and /MRD 80 ns after it first sees an input cycle
(`CONFIRM_NS`), so the end-of-OUT overlap must be shorter than that.
**2026-12-19/20: stage 2 on the Elf II (user's stripboard + perfboard).**
Build faults found and fixed: +3V3 link strip 41/10 to 34/9 fell out when
U5's headers were soldered (U2/U3 unpowered: "host off"); a copper thread
left in strip 15's cut at hole 7 (DIN7 to D6: U2 drove D7 onto D6, every
byte had D6 = D7, the card out of the slot was fine); DOUT3 and DOUT5
swapped (08 read back as 20). That swap is undone by crossing the S4/S6
jumper wires; **unchecked whether the swap is the jumpers or the
perfboard wires from pads 34/36**, so bus.html may be wrong for those two.
**Proven on hardware:** OUT to the card (text, streams, register bursts),
single INP answers on all 8 bits (register 6E written and read back),
the blitter (`blit.asm` = the model's frame), /INT and /FLAG
(`bringup/hwtest/irqshow.asm` shows 44), tile mode (`tiles.asm` = the
model), bounce (/FLAG vertical blank, transparent layer), the Q terminal
(regisscene, LIFE-5) and the EF-line loader from the web loader on COM7.
**Decided 2026-12-20 (user):** the firmware starts with INP answers on
(`VDP_BUS_DRIVE`, off only in the breakout build); a first bring-up types
`d` until step 4 (BUSCARD.md).
**Open: sustained INP from the card upsets the Elf.** `out2.asm` goes
wrong at "title zoom", its first stream of reads (font read back, then
blits): scattered blocks, overwritten glyphs, the next scene never set
up. `bringup/hwtest/vdatatest.asm` (256 VDATA0 reads per pass) counts
errors in bursts, the 1802 restarts or runs into its data table, and
stray characters appear on screen. With INP answers off the same test
leaves the screen clean (its reads are then junk, expected). The card's
own check (`s`: each INP P's byte on the bus at TPB against what it
meant) saw **0 wrong in 116,955 reads**. Not the cause: a stale BUSY at
blit start (fixed anyway: `bus_starts_blit` stages BUSY before a blit's
setup), blits in slices (`-DVDP_SYNC_BLIT=ON` fails the same), an 80 ns
confirm (480 ns, at a quarter PIO clock, fails the same; reverted).
Suspected: the card's drive disturbs the Elf electrically (U4 switching 8
lines, ground returning over the loose Dupont bundle, the Slot 5 power
wires and finger 80) or drives outside the INP window. **Action:**
scope OE5_N (U4 pin 19) against /MRD, then TPB and the Elf's clock,
during `vdatatest`; try a second short ground. A fabbed card (ground
plane, module beside the fingers) may not show it: note it, don't
redesign the test build around it.
**Resolved 2026-12-20 (bench, scope, two Fable reviews): the upset is gone.**
`vdatatest` (DMA-loaded) ran 60 s clean: 656,841 INP reads, 0 wrong at the
card and 0 at the Elf; `out2` ran start to finish (to THE END) with 0
resets and 0 blips. What changed, all at once (which one mattered is the
A/B still to run, below):
- **The card drove the bus at the start of every OUT to its ports.**
  CDP1802 data sheet (Intersil CDP1802A/AC/BC, 1997, Fig. 4, Fig. 11): in
  an OUT execute cycle N is valid from 0.0 + 300 ns but /MRD falls only
  after 1.5, so "N set and /MRD high" holds ~740 ns; the 80 ns confirm
  passed and U4 drove ~650 ns, then fought the RAM as /MRD fell. Now the
  confirm is 1300 ns (PIO0 at clk_sys / 12): the INP byte is still on the
  bus long before /MWR rises at 7.0 (~3.9 us). Console `w` toggles back to
  80 ns.
- **The release edge:** DOUT went to 00 4 ns after DOE off while U4's /OE
  rose slowly through R19, putting 00 on all eight lines at every release
  (after the store, so logically harmless, but an eight-line edge). Now
  DOUT is zeroed 31 PIO cycles later (`z`: at once / later / never).
- **TPB qualification** in bus_mon (and the DMA loader): a TPB counts only
  if still high 123 ns after rising and low 123 ns after falling. Noise
  on TPB_3V was counted as extra pulses (seen as a DMA load shifted by
  three bytes, Q-19).
- **/CLEAR and host power** are acted on after 100 us (`f`), shorter blips
  counted in `s`: 0 counted all day, so not a cause here.
- Jumpers JP1, JP2, JP7, JP8 off (only JP5, JP9 on), removing /INT,
  /FLAG and the EF lines as noise victims (Fable's first hypothesis).
- Not the cause, found on the way: the stripboard's PWR ground Dupont wire
  broke mid-morning (pin snapped in its housing; replaced). It was intact
  the night before, so it doesn't explain Q-15, but loads during the break
  were garbage.
Also measured (DS Fig. 4): /MWR is low 5.0-7.0, TPB 6.5-7.5, /DMA-IN and
/INT sampled at 7.0, D latched at 7.5, N cleared after 0.0 of the next
cycle; releasing on N = 0 is safe. **Still to do:** the A/B (with
`vdatatest` running: `w`, then `z` twice, then `f`, then JP1, JP7, JP8,
JP2 back one at a time) to learn which fix the fabbed card needs; the
remaining INP mismatches in out2 ("bus 06, meant 07, staged 06": a stale
staged answer) are the service timing of Q-27, not the bus.
**A/B done 2026-12-20 (evening, `vdatatest`, 120 s a step, ~1.31M INP
reads each, `build/console/ab0`-`ab9`): 0 wrong in every step.** Baseline;
80 ns confirm (`w`); DOUT zeroed at once (`z`); filter off (`f`); all
three at once (the first firmware's bus); then JP1, JP7, JP8, JP2 back on
one at a time (all on now); then a load test (`b`: each line drawn 3 more
times, both cores busy): still 0. So none of the console-switchable fixes
nor the jumpers was the cure. What was: the replaced PWR ground wire (it
may have been failing before it broke) or the TPB qualification (phantom
cycles), neither switchable; the defaults stay (cheap, and Fig. 4 backs
the 1300 ns confirm). **The out2 mismatches are not bus errors:** out2
reads port 2 only for `IRQ_STATUS` ($0A, its vertical-blank poll), and
every mismatch is 06 vs 07, bit 0, the vertical-blank latch. A poll that
lands as line 480 is applied gets the value from before it, and the
checker compares with the value after; the bit stays latched, so the next
poll sees it. The checker needs to compare with the state the read was
answered from. **New, general (from the same logs): the service can start
22-24 us late** ("line tick waited", "longest service"), even under
vdatatest with no blits. SPEC §3.2 requires an INP to reflect an OUT two
machine cycles earlier (8.9 us at 1.79 MHz, 2.5 us at 6.4 MHz), so a
select-then-read at full speed can return stale data. vdatatest reads
once per 8 instructions and can't see it; the host tests check results,
not timing. **Action:** a worst-case bus test program from the spec
(back-to-back OUT/INP), then find what delays the service (the service
pin on the scope).
**Resolved 2026-12-27 (user):** stage 2 works on the Elf II. Its last open item, the worst-case bus test and the service delay, is `busworst.asm` and lives on in Q-28.

### Q-16 · cosmac-loader on the card, and the chip-down PCB
**Decided 2026-12-04 (user):** the card carries
[cosmac-loader](https://github.com/jhitesma/cosmac-loader). Perfboard: a
socketed Arduino Nano (U7, `buscard.py`) running the unmodified firmware,
clock on /EF3 and data on /EF1 (EF2 is /FLAG; EF1 is free with the 1861
out), Q to D4, `--clock-ef 3 --data-ef 1`. **Decided 2026-12-04 (user):**
the assembled SMD PCB puts the RP2350B on the board (Raspberry Pi's RP2350B
minimal design) instead of the Core2350B module, which LCSC doesn't stock,
and **the RP2350 is the loader there** (no Nano, one USB-C). Rejected:
ATmega328P + CH340C or ATmega32U4 on the PCB (second USB port, and the
bootloader has to be burned over ISP).
To do for the PCB:
- Netlist: U5 4A/5A from two free GPIO (40, 41 proposed) to /EF3 and /EF1
  (open drain, so nothing back-feeds a powered-off Elf); Q through U3 B7 to
  GPIO 42. Check that the Elf II pulls EF1 and EF3 up (it pulls EF2: RN1/RN3).
  **Resolved 2026-12-06:** it does: RN3 (22 kΩ) pulls EF1-EF4 up
  (AVIELF2v1-Sch.pdf), so no pull-ups on the card or the perfboard.
- Firmware: a second USB CDC interface speaking the loader's serial
  protocol (`docs/PROTOCOL.md` there: 'I', 'T', ... at the bridge); the
  `cosmac-load` tool then works unchanged. Maybe a `vdp` host profile in
  cosmac-loader.
- SPEC: the loader is a card feature the host sees (EF lines), so it gets a
  short SPEC section before the firmware does it.
- Parts: `bom-pcb.csv`. Before layout: the ME6211C33 LDO's dropout at
  300 mA (the reference NCP1117 needs Vin ≥ 4.75 V, too much after D2);
  thin LCSC stock for SN74AHCT245DWR and APS6404L; the gold-finger cost
  (JLCPCB quote); the Pico SDK board file for the card.
**2026-12-04:** SPEC §3.4 (program loader) written; `pins.h` has
PIN_LED 39, PIN_LDR_CLK 40, PIN_LDR_DAT 41, PIN_LDR_Q 42. Netlist done in
`pcb/elf2/card.py` (Q-17). Still to do: the firmware's second CDC
interface and loader bridge.
**Decided 2026-12-06 (user):** the Nano is dropped from the perfboard too:
the RP2350 is the loader everywhere, wired as on the card (U5 4/5 to /EF3,
/EF1 via JP7/JP8; Q via U3 B7/A7 to GPIO 42), and porting the bridge to the
firmware is the next priority.
**2026-12-06:** firmware done, untested on hardware: `src/loader.c` (the
sketch's commands, and its wire edge for edge, checked by
`test/loader_test.c` in `make test`) on the second USB CDC port, with the
bit timing from a timer alarm. The unmodified `cosmac-load send` drove a
host build of it over a pty: 135/135 bytes (stage 2 + qblink) arrived as
the tool computed them. Still open: a hardware test on the Elf II; the USB
IDs are the SDK's (2E8A:0009) until we get a PID of our own.
**Resolved 2026-12-27 (user):** stale. The RP2350's loader (the EF-line bridge, `src/loader.c`) has loaded programs on the Elf II since 2026-12-11 (Q-15), and the DMA loader (Q-19) since; both are used all the time. Left over, minor: the USB IDs are still the SDK's (2E8A:0009).

### Q-17 · AVI Elf II card PCB (rev A)
**On the `elf2-card` branch, parked (2026-12-05):** routed, DRC clean,
quoted at $156.49 for 5; not ordered until the breadboard bring-up proves
the design. `pcb/` exists only on that branch.
**Decided 2026-12-04 (user):** half height, 177.8 × 65 mm plus the AVI edge
tab; HDMI and USB-C on the end that faces the back of the Elf II (the
right-hand end seen from the component side, the pin-1 end); 4 layers.
Done: `pcb/elf2/card.py` netlist and generated schematic (95 parts, 119
nets, KiCad ERC clean, KiCad's netlist identical); `board.py` made the
first placed board (DRC: no errors, 329 unrouted). Facts settled from the
AVI Gerbers (KiCad pad and net attributes): all 86 bus pins (Q is 18; 9/11
are +8 V and 15 is −8 V, left unconnected); even fingers on the front,
odd on the back, pin 1/2 at the right end seen from the front; finger
1.397 × 8.89 mm. Raspberry Pi's RP2350B minimal design (MIT) supplied the
RP2350B and inductor footprints: the inductor's dot is pad 1, on +1V1.
**Resolved 2026-12-04 (user):** slot spacing is generous and no other card
is fitted, so part height is no constraint. **Decided 2026-12-04 (user):**
J1 stays fitted, so the same card can drive other hosts over a cable;
silkscreen warns "NO 5 V IN J1 WHILE IN A SLOT" (J1 pin 2 is the bus 5 V).
**2026-12-04 (user):** the jumpers were too close and unlabelled. They now
stand upright 8 mm apart along the top edge, each with its function and JP
number on the silkscreen (INT, FLAG, INT PU, FLAG PU, RESET, X23, LD CLK
EF3, LD DAT EF1), grouped TO BUS / PULL-UPS / LOADER; SW3 is marked with
bit weights 1, 2, 4 and "PORT ON=1". **2026-12-04 (user):** use the free
space for silkscreen hints: front has the Elf II setup notes, the loader
options and a title; back has J1's pinout plus a settings and usage summary.
Open:
- HDMI-001S and TYPE-C-31-M-12 overhang at the board edge: placed flush
  with the footprint body's front; check against the data sheets.
- Impedance: 100 Ω differential for TMDS and 90 Ω for USB on JLC04161H-7628,
  from JLCPCB's calculator (the netclasses have placeholders 0.2/0.2 and
  0.3/0.15 mm).
- HDMI +5 V (pin 18) comes straight off +5V_MOD; consider a small
  polyfuse.
- Routing: **2026-12-04:** first full route committed (`make pcb-new` then
  `make pcb-route`): RP2350B core copied from Raspberry Pi's reference
  board (parts, tracks, vias, zones; its 0402 footprints), the rest by
  Freerouting, GND stitching. DRC clean, 0 unrouted, but messy (492 vias,
  ~8 m of track) and it bridged +5 V fingers across the tab. **User
  (2026-12-04):** Freerouting is messy on anything non-trivial; a third-party
  router is fine if free or nearly so. Candidate: Quilter (free for
  non-commercial use; the user signs up; P1, J2, J6, the jumper row and the
  copied RP2350B core must be locked). Alternatives: DeepPCB (KiCad plugin,
  pay as you go), or a hand tidy in KiCad. Impedance placeholders: HDMI
  0.2/0.2 mm (~100 Ω), USB 0.25/0.15 mm (~90 Ω) by IPC-2141; confirm with
  JLCPCB's calculator.
- **Decided 2026-12-04 (user): routing by Quilter** (free, non-commercial).
  Learned: Quilter reads only numbered symbol body styles (`card.py`
  `single_style()` fixed a "pin count mismatch U1 54/81"); it deletes
  existing pours (our outer GND pours and the reference's small zones
  around U1); its floorplan regions must not contain locked parts; and its
  **stackup class sets the via size and is fixed per project** (a reply to
  its agent can change the routing but not the vias). Snapshots 10, 14 and 15
  (in `build/` on the first computer, not committed) used the "4 mil / 4 mil"
  class: 0.25/0.15 mm vias, 0.1 mm hole clearance. Good routing (≈300 vias,
  6 m, pairs matched within 3 mm) but not orderable cheaply.
- **Resolved 2026-12-04: JLCPCB price.** Five boards: $33 bare; $246 with
  full assembly (≈$50 a board: acceptable, user); $81 partial. **Any via
  hole under 0.3 mm forces 4-wire Kelvin test and TG155: $33 → $90 bare.**
  JLCPCB limits (jlcpcb.com/capabilities/pcb-capabilities): via hole to
  track 0.2 mm, inner-layer via hole to copper 0.2 mm, hole to hole 0.2 mm,
  via pad ≥ hole + 0.1 mm. So: every hole ≥ 0.3 mm (project rules, the
  copied core's vias and U1's thermal vias now 0.3 mm; commit ac541ea).
  **Decided (user):** JLCPCB assembles every SMD part; the user fits the
  through-hole J1 and jumpers. Every part on the top side, so Economic
  single-sided assembly is possible.
- **In progress:** a Quilter run on `build/elf2-export-placed/` (made by
  `make pcb-export-placed PLACE_FROM=<Snapshot 14>`: Quilter's placement,
  every part on top, C3 moved by U2's VCC pin, our planes and rules), with
  class "JLCPCB 4-Layer (with power plane) | 6 mil / 6 mil" and via diameter
  lowered to 20 mil (hole 12 mil). Its result is on the user's other
  computer. **Action:** check vias first (all holes ≥ 0.3 mm), then bring
  it into `pcb/elf2/`: refill planes with our rules and fix any broken
  necks, trim In1/In2 off the edge tab (they overlap the tab keepout), add
  back the outer GND pours and stitching (`route.py --stitch`), check the
  silkscreen, `make pcb` clean, then `make pcb-fab` and quote. The board in
  `pcb/elf2/` is still the Freerouting pass and now fails DRC on 43 holes
  under 0.3 mm; it gets replaced.
- **Resolved 2026-12-05: routing.** Quilter snapshot 12 (the run above)
  is the board in `pcb/elf2/`, fixed in KiCad: every hole ≥ 0.3 mm, all
  parts on top, In2 power only (Quilter had put 8 signal nets on it; they
  were rerouted on the outer layers with Freerouting, everything else
  locked), planes refilled with our rules and cut off the tab, +5V_BUS
  joined by a band along the body's bottom edge instead of over the tab,
  the core's zones and outer GND pours restored, power tracks widened.
  `make pcb`: ERC clean, netlist matches, DRC clean, 0 unrouted. Details in
  `pcb/elf2/README.md`. **User (2026-12-05):** Quilter has reached its
  limits here; further changes are by hand in KiCad. Learned: Quilter
  also widens keepouts to every layer, routes plane necks over the tab,
  and its signal pours on a power layer don't survive our clearances.
  **Next:** `make pcb-fab`, a JLCPCB quote (full SMD assembly), check the
  placement against the Elf II.
- **Resolved 2026-12-05: impedance** (JLCPCB's calculator, user). Coplanar
  differential, 0.16 mm spacing, 0.25 mm to the pour: 100 Ω needs 0.181 mm
  on JLC04161H-3313A (first listed, cheapest; L1-L2 0.206 mm) and 0.213 mm
  on 7628A; 7628B/C need 0.249 mm. Our 0.201 mm pairs: ≈ 96 Ω on 3313A,
  ≈ 103 Ω on 7628A. Pairs unchanged. **Decided 2026-12-05 (user):** no
  impedance control. Choosing any of those stackups ("Special") rules out
  Economic assembly; JLCPCB's standard build has about 0.2 mm of prepreg
  under L1, like 3313A, so the pairs land at roughly 93-97 Ω, untested.
  If the order page shows a thick multi-sheet stackup, check again.
- **Decided 2026-12-05 (user): parked, not ordered.** Quote $156.49 for 5
  boards, Economic SMD assembly ($46.35 of it extended-part fees; hand-
  fitting or Basic swaps don't pay, see `pcb/elf2/ORDER.md`). Order once
  the breadboard bring-up proves the design; spares could sell for
  $40-50. The `elf2-card` branch stays unmerged until then.
- **2026-12-07: changes rev A needs before ordering** (design review and
  stripboard v2): the GPIO remap (pins.h changed on main; card.py's check
  will fail after a merge until the card follows it); 10 kΩ pull-downs on
  the 74LVC06A inputs; host-power sense (a spare 74LVC245 input on bus
  +5 V); the /DMA_IN net (GPIO 44 to bus pin 12) it doesn't have; a
  Schottky (BAT43/BAT85) for D3, since X23 crosses two diode drops into the
  main board's 47 kΩ (about 3.9 V against a 3.5 V CMOS VIH); a footprint
  or decision for CLKOUT (Q-13); and footprints kept free for card memory
  (Q-21). Also untested by the stripboard: the chip-down RP2350, crystal,
  flash, PSRAM, LDO, USB-C and ESD parts, the HDMI connector and the real
  finger geometry.
- **Decided 2026-12-21 (user), for the next revision of the Elf II card:**
  - **Drop J1** (the SPEC header): the 100 x 100 mm `bringup/pcb-smd` board
    serves cable hosts. Its ~20 bus tracks to the left end go, which eases
    routing for what is coming (joysticks, Q-29; the lines for the older
    video chips, Q-25; driving the 1802's clock, Q-13).
  - **SW3 (SMD DIP, an extended part) becomes a 2 x 3 header with
    shunts**, hand-fitted: ~$3 fee per order plus ~$0.30 a board.
  - **Swap every extended part that has a basic equivalent** (fees are $3
    per part type per order; 15 types were $46 of $156 on 2026-12-05).
  - **Size stays** 177.8 mm wide (the standard Elf II card): the Elf II has
    no guides or case that need it, but shrinking saves only a few
    dollars, as the boards are ~$8 of the order after the $25 fee.
  - **Re-quote first:** stock has moved since 2026-12-05 (the user saw at
    least one part out of stock).
  - **Drop X23 (U6 74HC27, D3, JP6)** (user, 2026-12-21). It decodes port 4
    fully for the main board's keypad/display (J4 moved to X23), freeing
    ports 5-7; the card on ports 2/3 doesn't need it. (X23 is an Elf II bus
    pin: the generic `pcb-smd` board has no use for it either.) U6 is an
    extended part: ~$3 off the fees.
  - **Drop the /INT and /FLAG pull-ups** (R20/JP3, R21/JP4; user,
    2026-12-21): the Elf II pulls both up itself (buscard.py: "off on the
    Elf II").
  - **Keep the EF-line loader** (JP7/JP8; user, 2026-12-21: may still be
    useful), though DMA loading works on the Elf II (Q-19).
  - Also kept: JP1/JP2 (/INT, /FLAG out), JP5 (reset with the host), D1/D2
    (USB or bus power), the port select (now a header), the buffers, PSRAM
    (the card's own memory).
**2026-12-27 (user):** still parked until the hardware is proven and the firmware meets the spec (Q-28).

### Q-18 · Through-hole bring-up PCB
Stage 1 on perfboard was hard to wire (Q-02, 2026-12-06), so stages 1 and 2
go on a 2-layer through-hole board instead (`bringup/pcb/`): the cheapest
way to prove the bus interface before the Elf II card (Q-17) is ordered.
**Decided 2026-12-06 (user):** 2 layers if at all possible (4 if needed);
designed to be etched at home (photo resist) as well as ordered; BOM for
Tayda, Mouser and DigiKey that lists common parts too.
Design choices: same netlist as the perfboard, plus the card's loader
circuit (U5 spare gates on GPIO 40/41 to /EF3, /EF1 via JP7/JP8; Q on U3's
spare channel to GPIO 42) with the Nano kept as an option; U5 as SOIC-14 on
the board; 100 × 100 mm (JLCPCB's cheapest size); 0.3/0.25 mm tracks and
gaps, 1.4/0.7 mm vias; no top tracks under parts that sit flat; the
module's inner ring fanned out by script, the rest by Freerouting steered to
the bottom layer.
**Paused 2026-12-06 (user):** stage 2 goes on perfboard first (the HSTX
pairs, the hard part, are already wired). Route at the pause (Freerouting,
60 passes): 5 connections unrouted, 84 vias, 8 track-width and 8 starved-
thermal DRC errors, 27 top-side joints all on DIP sockets and SW3. The Nano
is dropped (the RP2350 is the loader, Q-16), so on resuming remove U7, R23,
R24 and SW4 from the board, re-place, and re-route.
**Open:** a clean route (DRC with nothing unrouted); the HDMI and USB-C
breakout pin patterns are the user's two (J-19P, 6-pin USB-C) and aren't
sold by distributors.
**2026-12-06:** to judge stage 2 on perfboard, `bringup/bus.html` lays it
out next to the stage 1 build and routes every wire: 137 wires, about
3.4 m, 34 at the module (15 on the inner ring), and the 10 left-side GPIO
(2-11) can only leave over the top, past the video resistors. User to
decide perfboard vs PCB from it. **Decided 2026-12-06 (user):** keep stage 1
on its perfboard and build stage 2 on a stripboard (41 strips × 34 holes),
joined by loose jumper wires; `bus.html` is now that two-board guide
(41 perfboard wires, 35 jumpers, 75 cuts, 40 links).

**2026-12-16 to 12-18: KiCad trials with the Copper MCP** (untracked,
`bringup/pcb-copper/` and `bringup/pcb-smd/`, to be committed separately
after more work, user). pcb-copper: the through-hole board as a KiCad
schematic, 4 layers 120 × 100 mm, routed clean (0 DRC); quoted $32.40 for
5 + shipping, too much for hand assembly. pcb-smd: all SMD on one side,
HDMI and USB-C on one edge, Core2350B in sockets, headers and jumpers DNP
(fitted by hand), 4 layers 100 × 100 mm, routed clean; quoted $66 for 5
assembled ($88.33 shipped, before coupons). Parked: the stripboard build
goes on. The `elf2-card` branch's SW3 footprint (DSIC03LS) has a courtyard
smaller than its pads (±3.10 against ±5.45 mm): fix before ordering
(Q-17).
**2026-12-27 (user):** parked with Q-17, until the firmware meets the spec.

### Q-27 · Late lines during blits (the bus service runs too long)
Raised 2026-12-20, on hardware: during `out2.asm` the card reports tens of
thousands of late lines and a slowest line of 230-470 us (budget 31.7),
with blits either sliced or run at once. `service()` (core 0, highest
priority) runs the blitter: a copy's whole source into the scratch buffer
at setup, then 2048-byte slices after each I/O cycle and line tick, so
line rendering on core 0 and the raster's line events wait behind it.
Bounce, tiles and the Q demos stay at 0 late (slowest 19-29 us). The host
tests check what is drawn, not how long it takes. **Action:** bound
service() (the scratch copy in slices too, a time budget instead of 2048
bytes, or the blitter on core 0's main loop), and measure slices on the
board (GPIO 45 is high while service() runs). **Until resolved:** demos
that blit heavily tear.
**2026-12-20 (evening, three out2 runs on the Elf):** with Fable's rework
(blits on core 0's main loop in steps, service without blits, renderer
fast paths) late lines fell from 2.94M of 4.47M to 357k of 4.33M; the
picture breaks partway down the screen in heavy scenes (the 3-D floor,
vector balls): the ring's head start from vertical blank runs out. A late
line now repeats the line above instead of the slot's line of 8 ago.
`VIDEO_CORE0_AHEAD` 3 -> 1 (core 0 sat out when core 1 fell behind:
167k lines nobody claimed) gave 262k late. `BLIT_STEP` 96 -> 24 cut the
longest step only from 20 to 15 us, so steps are not what holds core 0
off (the service waits 22-24 us without blits too, Q-15). The host
measured the renderer, the card disagrees: **Action:** measure render
time per line on the card for fixed worst-case screens (no Elf), and put
the guaranteed load in the spec, rather than tuning to out2.
**2026-12-21 (after the commit and blit-step fixes, Q-28):** out2 looks
right except the vector balls: the top third is fine, then lines drop
(`out2d`: 247,725 late, split between the cores; core 0 averages 42 us a
line against core 1's 24, slowest 139/73). The bus side is clean (longest
service 12.2 us, no step over 20 us, ring peak 2). So the balls are
render time alone. **Reproducible glitch:** after `p` in the console
(power-on state, VRAM cleared) out2's first (pixie) starship misses a
line and the modern one shows a block of noise; runs straight after a DMA
load had shown both clean. Something depends on the card's state before
the run: chase it with `p` then out2 once the render benchmark is in.
Also: the first blit step runs in the service and its per-run setup isn't
in the budget (a 16-wide fill: 7.6 us for 192 bytes), adding to the bus
deadline.
**Next (built, not yet run):** console `k` measures the screen on show:
each line drawn on core 0 three times (fastest kept), average and slowest
line, lines over 31.7 us, the worst 32-line stretch as a share of two
cores' time, and the cost by 48-line band. `tools\console-log.ps1 out2k
-Seconds 150 -Start c -End s -Every 3` presses it every 3 s through out2.
**2026-12-21 (night), the renderer measured on the card and fixed:**
`k` on out2 (`build/console/out2k`, `out2l`) showed the balls scene, two
x2 bitmaps (2 bpp opaque under 4 bpp transparent), at 62-75 us a line
(122-140 % of two cores); the 2 bpp starfield alone 45 us for 80 bytes.
Not the bus, not interrupts (`k` with them off: the same), not the two
cores sharing SRAM (core 1 held: 45 -> 43), not the clock (a 100 us wait
is 25,074 cycles). The code: on this card a taken branch and a store to
an array cost several cycles each, and the general loops (`bms`, fetch
and expand) decided scale, bpp and transparency per pixel. Rewritten as
loops with those as constants that keep everything in registers
(`vdp_render_tmpl.h`: bmsn, bmlow, texts, tilen; fetch/expand removed;
pal565 doubled to 512 so index + tile bank needs no mask). The balls
scene: 64 -> 24 us a line (42 %), 0 late lines live; the user saw it
clean on the Elf (`build/out2-balls.hex`).
**The spec sweep** (`tools/scene-sweep.mjs`: every type, bpp and scale,
L0 opaque and L1 transparent, random pixels, odd scroll; measured on the
card by the scene bench, `build/bench/final1.out`): before, 21 of 50 over
two cores' time (tiles 2/4 bpp x1 at 385 %); after, **none**: the worst
are tiles at x1/x2 (74-90 %), 1/2/8 bpp bitmaps at x1 (71-81 %); text and
everything at x4 and up under 65 %. Live, a line costs ~20 % more than
the bench's best of three (both cores drawing, interrupts), and a scene
whose lines take over 31.7 us needs core 0's help continuously.
**What still loses lines: core 0's main loop.** With the scene on show
and the console quiet, bm2 x1 and tile2 x1 (81 %, 89 %) lose 12-16 lines
in 142,000, all explained by one 1.6 ms pass of the main loop (core 1
alone falls behind ~0.4 line a line; the ring holds ~6). A `printf` to
USB waits for the PC: passes of 75-750 ms measured (status `s` now shows
the longest pass and its part). Anything slow in the main loop (console
output, ReGIS drawing, the loaders) costs lines in a heavy scene; light
scenes (one core keeps up) lose none. **Decision needed:** core 0 draws
from a low-priority interrupt (immune to the main loop, but it then
delays blit steps and USB), and/or console output that never waits
(drop it when USB is full), and/or bound each main-loop task.
**Tools from this:** the bench agent (`tools/bench-agent.ps1`, Windows,
started once) runs jobs dropped in `build/bench/` (flash, load a scene,
keys) so the container measures the card unattended; `tools/scene-snap.mjs`
(model snapshots of any program), `scene-sweep.mjs`, console `U` (load a
scene, then `k`), `scene-bench.ps1`. The Q terminal's code now runs from
flash (`firmware/ld/`: RAM was full); check ReGIS/Tek speed on the Elf.
**2026-12-21 (day), on the Elf with this firmware:** out2 from a clean
reboot, the whole show: **0 late lines** in 5.7 M (core 0 drew 11 %). ReGIS
and Tek (regisscene, tekscene) still work with their code in flash. **But a
stalled main loop also stalls blits, and then the bus loses cycles:** the
same report had ring peak 1023 (of 1024: full) and cycles waiting 28.5 ms
behind a 102.8 ms blit, from the 103 ms console pass that printed `s`.
Blits step only in the main loop (`bus_blit_task`); cycles behind a blit
wait in the ring; at 1.79 MHz a 1024-entry ring is full in about 20-30 ms
of OUTs, and the DMA then overwrites unapplied cycles. So the decision
above is no longer only about late lines: any main-loop stall over ~20 ms
during a blit (a blocking printf, a long ReGIS pass) corrupts the host's
writes. Whatever is chosen must keep blit steps going when the main loop
is held, or never let it be held that long.
**Started 2026-12-21 (user: go ahead):** (1) the stall was the UART: the
console printed to UART0 as well as USB, and at 115200 baud a ~920-byte
`s` report holds the main loop 79 ms (measured with the bench agent; that
is 920 bytes at 11.5 KB/s). The UART console is gone (**Decided
2026-12-22, user:** never used; the USB console is what's used; GPIO 0/1
are now free); the same report now holds it **0.78 ms**. (2)
Blit rescue: service() checks every line; a blit the main loop hasn't
stepped for 500 us is stepped from a spare interrupt at the lowest
priority (below USB and the loader's alarm), up to 1 ms a go, counted in
`s` ("runs while the main loop was held"). Console `H` holds the main loop
100 ms on purpose to test it: with out2 running, `H` then `s` must show
rescues and a ring peak far below 1024. Not yet run with a host.
**2026-12-22, SRAM freed with the module's PSRAM:** SRAM was down to ~2.8
KB spare (VRAM 256 KB, code in RAM). The PSRAM (CS1 on GPIO 47) was never
set up; the SDK's `hardware_psram` now finds it at boot and main.c retimes
it after the clock change (84 MHz, clk_sys / 3). **The chip reports 8 MB,
not the 2 MB Waveshare lists**, and console `M` (an address pattern and its
complement over the 8128 KB nothing uses, written through the cache, read
around it) found 0 errors twice; so all 8 MB are real (2 MB aliased would
fail). Writes 8 KB/ms, uncached reads 20 KB/ms. The DMA loader's 64 KB image
moved there: **SRAM spare 2.8 -> 62.5 KB**. The linker is told 2 MB (the
listed size; another batch may have less). Not yet checked: a DMA load
from PSRAM on the Elf (user, later 2026-12-22: out2 by DMA, then `c`, `H`
a few times, `s`, which also covers the blit-rescue test above). Candidates to follow: the ReGIS/Tek screen (33 KB),
anything not timed to the line; VRAM, the renderer, the rings stay in SRAM.
**Resolved 2026-12-23, on the Elf (this firmware, out2 by DMA):** the DMA
load from PSRAM worked (65,536 bytes, out2 ran the whole show, 0 late
lines). Blit rescue: `c`, then `H` nine times (100 ms each), several
during the vector balls: **203 blit steps run while the main loop was
held, ring peak 1** (it was 1023 of 1024 before), 0 late lines, no visible
disruption (user). INP 2 mismatches 5 of 5753, all `bus 06, meant 07`:
the STATUS race noted in Q-03, not the bus. Q's 902 framing errors are
out2 blinking Q with its scroller, not a fault.

**Raised 2026-12-27 (bench):** after a DMA load (SNAKE, armed with RUN up)
the picture stayed broken (capture: colour bars) with 86 % of lines late on
every screen, even after `p`; a restart cleared it. Likely a lost commit:
core 0 held over a frame, service() moved the raster to the line a frame
short, card->frames stayed one behind the tickets and no line could be
claimed in time again. video.c now puts the frame count right at each
frame's top (Status: resyncs), and Status counts raster jumps over 8 lines
since boot. What held core 0 that long is not found; not seen again.
The load fix (wait for /CLEAR low 20 ms) held over several loads armed
with RUN up (user, same day).

### Q-04 · Clock plan for the full firmware
Bring-up runs clk_sys at 126 MHz because clk_hstx follows clk_sys and DVI
640 × 480 needs 5 × 25.2 MHz. The full card wants a faster CPU for bus capture,
the blitter and PSRAM: for example clk_sys 252 MHz with clk_hstx divided by 2
(needs a core-voltage bump; one RP2350-PiZero project runs 252 MHz at 1.20 V).
**Action:** decide when the bus-capture firmware starts; measure PSRAM
bandwidth against the 8 bpp full-screen mode.
**2026-12-07 (design review):** SPEC §2 says 25.175 MHz / 59.94 Hz (CEA-861);
`dvi.c` makes 25.2 MHz / 60.00 Hz (VESA). Frame-exact comparisons with the
model drift by 0.1 %: settle which one the spec means.
**2026-12-07 (F3):** clk_sys 252 MHz at 1.20 V with clk_hstx = clk_sys /
2 (build `-DVDP_SYS_MHZ=126` for the stock voltage and half the render
time); still 25.2 MHz / 60 Hz. PSRAM is unused: VRAM is 256 KB of SRAM
(about 80 KB of SRAM left).
**Decided 2026-12-27 (status):** the clock plan is done: clk_sys 252 MHz at 1.20 V, clk_hstx 126 MHz (CLAUDE.md). "PSRAM is unused" is stale: it holds the DMA load's 64 KB image (`dmaload.c`, `__uninitialized_psram`), set up in `main.c` at up to 90 MHz; VRAM is still SRAM. **Still open, a spec question (the user's call):** SPEC §1's table and §2.3 say 59.94 Hz / 25.175 MHz (CEA-861) while `dvi.c` makes 60.00 Hz / 25.2 MHz (VESA DMT). Either the spec says what the card makes, or the spec allows both.
**Decided 2026-12-27 (user): the spec matches the card.** SPEC §2.3
defines the timing in dots, lines and frames (800 × 525) and gives the v1
card's clock, 25.2 MHz / 60.00 Hz (25.175 MHz cannot be made from the
RP2350's clocks). The model runs at 25.2 MHz (`model/machine.js` DOT_HZ,
`elfgame.js`, `tools/demotables.py`); make test passed with no conformance
hash changed.

### Q-20 · The stripboard as an Elf II slot card (edge fingers)
Raised 2026-12-06 (user): the 41 × 34 stripboard fits an AVI Elf II slot:
its strips meet the slot's contacts at 2.54 mm and the board is the right
thickness, but the outer two strips at each end don't reach (the corner
cut-outs). The copper touches only one row of contacts.
**Finding (AVIELF2v1-Sch.pdf, P1-P5):** every signal the card uses is on
the even contacts: 2/4 +5V, 12 /DMA_IN, 14 RUN (/CLEAR), 18 Q, 20 /INT,
30 /MRD, 32 TPB, 34-62 D7..D0 (even pins, interleaved with A7..A0 on
36-64), 66 /EF1, 68 N2, 70 /EF2, 72 N1, 74 /EF3, 76 N0, 80/82 GND. The odd
side is the X/I decoded selects, ±8 V and +5V/GND (1, 3, 5, 7); only X23
(pin 23, port 4 decode, unused at ports 2/3) is out of reach. The full
even row: 2 +5V, 4 +5V, 6 CLOCK, 8 /CLOCK, 10 /LOAD, 12 /DMA_IN, 14 RUN,
16 /DMA_OUT, 18 Q, 20 /INT, 22 SC1, 24 /MWR, 26 SC0, 28 TPA, 30 /MRD,
32 TPB, 34 D7, 36 A7, 38 D6, 40 A6, 42 D5, 44 A5, 46 D4, 48 A4, 50 D3,
52 A3, 54 D2, 56 A2, 58 D1, 60 A1, 62 D0, 64 A0, 66 /EF1, 68 N2, 70 /EF2,
72 N1, 74 /EF3, 76 N0, 78 /EF4, 80 GND, 82 GND, 84 X84, 86 BUS_CLK.
So the slot would replace the whole DM harness, J1, J7 and the extra
/DMA_IN wire, and adds /INT (not on the DM headers).
**Catches:** +5 V (2, 4) and probably GND (80, 82) sit at the ends, where
the cut-out strips don't reach: likely two short power wires (e.g. to DM2
+5V/GND). Every strip under a finger is joined to that bus line, so all
fingers the card doesn't use must be cut just inside the edge, and no
solder on the finger rows. No key: mark it, as a one-contact shift or a
reversed board puts card lines on the wrong signals. Chamfer the edge so
bare FR4 doesn't scrape the slot's springs; clean the copper rather than
tin it.
**Resolved 2026-12-06 (user):** copper faces right (seen from the front
of the Elf), strip 3 meets pin 8 (/CLOCK) and strip 39 pin 80 (GND); the
first and last three even contacts (2, 4, 6 and 82, 84, 86) are out of
reach. **Done:** bus.html's stripboard is now the slot card: fingers as
fixed pins on hole row 34, rows 32-34 kept clear, every unused finger cut
at row 31, +5 V and GND in on a 2-pin PWR header (jumper wires to DM2), J1,
J7 and the DM harness gone from this build, X23 left on J5 for a flying
wire. 103 cuts, 52 links. bom-strip.csv follows. The guide's first step
beeps strip 39 to ground before any cut, to confirm the orientation.
**2026-12-15 (user):** the DM headers are taken (a matrix board uses
DM1-DM4), so the PWR wires go to Slot 5's pin headers, pins 2 and 80; the
card goes in Slot 1 or 2. bustest.html checks those pins with a meter
before they are wired.
**2026-12-07 (design review):** that check passes face-reversed too
(strip 39 then lands on odd pin 7, also GND), and reversed the N0 and N1
strips would sit on the ±8 V pins. Added a second check: strip 5 (written
"strip 4" until 2026-12-12: that is /LOAD, pin 10) beeps to
RN1 pin 3 on the main board (/DMA_IN, slot pin 12) only with the copper on
the even contacts. **Confirmed 2026-12-07 (user):** the corner copper is
missing (strips 1, 2, 40, 41 reach nothing) and the board sits in the slot
with no sideways play. **±8 V:** nothing on the main board makes 8 V: +8V
is the adapter's raw input after D3 (before the 7805), put on the bus by
jumper J+8V; −8 V would come from U1, not fitted (its silkscreen says
−12 V, for the giant board). The guide says to leave J+8V and J−8V open.

### Q-19 · Loading over DMA instead of the EF-line loader
Raised 2026-12-06 (user): load programs by DMA, so nothing is keyed in.
Findings, from the AVI ELF II schematic (AVIELF2v1-Sch.pdf, 2023-10-23, in
github.com/awasson/AVI-ELF-II `notes/ELF-II/`) and RCA MPM-201A (User
Manual for the CDP1802, 1976):
- **LOAD mode collides with the on-board keypad.** The keypad's 4016
  switches (A3, A4) put its 74C173/74C922 byte on the bus whenever
  A5C/A13A see (N2 or LOAD) and /MRD high and /MWR low: every DMA-in cycle
  in LOAD mode, which is how INPUT loads. The card's byte would fight it
  (220 Ω against the 4016), and the RAM's inputs are TTL level. This user's
  Elf has its keys on the main board, so A3/A4 are fitted.
- **RUN-mode DMA avoids it.** MPM-201A p. 71: "If a DMA request is present
  when the run switch is turned on, the machine will go into the DMA state
  immediately with R(0) as the program counter"; Fig. 87: "Execution starts
  at M(0000), or an S2 cycle follows if DMA was asserted". The N lines "are
  low at all times except when an Input/Output instruction is being
  executed" (p. 43), and LOAD is low in RUN, so the keypad stays off. So:
  the card holds /DMA_IN low while the Elf is in RESET; at RUN it streams
  the image into 0000 up, one S2 cycle per byte (8 clocks, about 0.15 s
  for 32 KB at 1.79 MHz), releases /DMA_IN during the last cycle, and the
  CPU fetches at R(0) = the next byte, where the stream ends with
  `C0 hh ll` (LBR to the program's start, P = X = 0 as after reset).
- **What it needs.** /DMA_IN is Elf II bus pin 12 (22 kΩ pull-up in RN1);
  it is not on DM2-DM4 (DM4 has LOAD, RUN, IN, MWR, TPA), so the harness
  needs one more wire (an empty slot's pin 12, or RN1's DMA_IN pin). U5's
  last spare gate (6A/6Y) can drive it from a free GPIO (43). The card
  sees the end of reset only with JP5 fitted (/CLEAR to GPIO 32). The 1802
  drives the bus to 0 in RESET, so DOE must stay off until /CLEAR rises.
- **Still to check:** Fig. 113 (DMA-IN timing): when /MWR rises relative
  to TPB, so the firmware knows when it may change the byte; image gaps
  are written (the stream is contiguous from 0000).
- **Effect on SPEC §3.4:** the EF clock/data lines, J7's EF pins, JP7/JP8
  and R23/R24 would give way to one /DMA_IN line, and the PC side becomes
  a new mode rather than cosmac-loader's protocol 1.
**Decided 2026-12-06 (user):** include DMA loading in the hardware, but
test the EF-line loader first. SPEC §3.4 has a DMA paragraph; GPIO 43 →
U5 6A/6Y → JP9 → J7 pin 5 → harness wire to bus pin 12. **Resolved
2026-12-06:** the Elf II already pulls EF1-EF4 up (RN3, 22 kΩ) and DMA-IN
(RN1), so the bus card's R23/R24 are gone (Q-16). Still to do: Fig. 113
timing and the firmware's DMA mode.
**Decided 2026-12-06 (user's correction):** the Elf II has no reset
button (RUN/LOAD/MEMORY PROTECT switches; RESET = RUN and LOAD down), and
most resets are a stop and restart of the program in memory, so a DMA load
happens only when the PC has armed one; an unarmed reset/RUN is untouched.
To settle from Fig. 113 / the state timing: whether /DMA-IN asserted on
/CLEAR's rising edge (seen on GPIO 32, JP5 on) is still sampled at the end
of the 9-clock initialization cycle. If so, the card asserts it at that
edge and never during RESET or LOAD; if not, it asserts it during RESET
while armed, and aborts without driving the bus if TPB pulses arrive while
/CLEAR is still low (that is LOAD mode). Also: JP5 on is needed to see
/CLEAR, so whether a host reset resets the card's registers should become
firmware policy rather than the jumper.
**Corrected 2026-12-07 (design review, confirmed):** the trailing
`C0 hh ll` is never executed. DMA-in stores at R(0) and increments it, and
after the last DMA cycle the CPU fetches at R(0) too: the address after
the last byte stored, not the branch. **Decided 2026-12-07 (user):** the PC
tells the loader the host's memory map, and the card streams the whole
64 K address space so R(0) wraps to 0000 (65,536 cycles, about 0.3 s at
1.79 MHz), the image where it belongs and filler elsewhere. The map is
needed because memory is not just 32 K or 64 K:
- stock AVI Elf II: 32 K CY62256 with A15 not decoded (its /CE is only
  RAM_CE, pin 69), so it repeats at 8000; the DIP switch (A8-A14 to RN4
  pull-downs) makes it smaller and repeat more often, down to 256 bytes. The
  image is repeated once per copy, or a later copy overwrites it;
- the ELF II SD card (128 K 628128, banked: 8000-BFFF is a 16 K window
  switched by a 74LS259 latch), the Hyperboard and the Elf 2K disk card
  ground RAM_CE and supply all memory themselves, each with a ROM that
  sits at 0000 after reset (BOOT flip-flops). DMA writes there are lost
  and the wrap ends in that ROM, so the program is started from its
  monitor; only the 64 K mapped at reset is loaded;
- writes to ROM or empty addresses are harmless; memory-mapped I/O at
  high addresses would be written, so the map can mark it.
SPEC §3.4 rewritten to match. /DMA_IN (GPIO 44) and /CLEAR (GPIO 42) are
now in the bus PIO's window, so the one-cycle release can be timed in PIO.
**2026-12-07: firmware written (F4), untested.** `dmaload.c` + PIO2
`bus_dmaload`; the serial commands (F, M, A, X, S) and the memory map
(applied by `tools/vdp-dmaload.py`: RAM size S repeats every S) are now
in SPEC §3.4. The data sheets (RCA/Intersil CDP1802) say the
initialization cycle is 9 clocks with DMA suppressed, but not whether it
shows a TPB, so the PIO decides by time: a TPB within 12 host clocks of
RUN is the initialization cycle's. `S` reports which; **record it here
after the first load** and then fix the behaviour. The window depends on
the clock given to `A`: a value far too low would take the first DMA
cycle's TPB for the initialization cycle's and store every byte one
address high, so the tool defaults to the Elf II's 1790 kHz.

**2026-12-20:** still untried on hardware. The web loader is the EF-line
protocol (no faster than the Arduino bridge); DMA loading is
`tools/vdp-dmaload.py` on the card's second port with JP9 fitted. On this
build it drives D0-D7 continuously, so it also tests the Q-15 upset. To
check a load without reading memory by hand: a self-checking image (code
plus known data; it shows 00 on the hex display if every byte is right).
**Resolved 2026-12-20: DMA loading works on the Elf II.** Three loads of
`build/dmacheck.hex` in a row checked 0100-7FFF byte for byte (00), then
vdatatest and out2 were loaded the same way: no bootstrap keyed in. From
Windows: `tools/vdp-dmaload.ps1` (PowerShell, nothing to install). Found
on the way:
- **The initialization cycle has a TPB** (scope, 4 channels on Slot 5:
  RUN, TPB, /DMA_IN, /MWR): ~4.5 us after RUN a TPB with no /MWR, then one
  /MWR + TPB per 4.5 us. The PIO's window skips it. `S` still reports
  "had a / had no TPB" inconsistently between good loads: the report is
  unreliable, the loads are not; to fix.
- **Spikes on RUN** (narrow, near full height, while the Elf is in reset)
  started a load early, before the real RUN; with the TPB noise that
  shifted one load by three bytes. bus_dmaload now needs /CLEAR still high
  123 ns after it rises, and asserts only /DMA_IN at RUN, turning U4 on
  after the initialization cycle (the 1802 drives 00 through it, DS Table
  2 note 2).
- The Elf II's RUN switch is latch-debounced (4049, AVIELF2v1-Sch.pdf), so
  switch bounce is not a risk; the dmaload abort checks now re-read
  /CLEAR and power after 100 us.
- Q-19's open timing question is closed by DS Fig. 4: /MWR rises ~half a
  clock before TPB falls, so changing the byte after TPB falls is safe.

## 🟡 Open decisions

### Q-23 · Design review, 2026-12-07
An independent review (another model, read-only, given the repo, the
`elf2-card` branch and the AVI schematics) before the stripboard is wired.
Its findings and where they went: the DMA end address (Q-19, fixed in
SPEC §3.4); the face-reversed slot check (Q-20, second check added); U5
input pull-downs and host-power sense (Q-15, stripboard v2); /DMA_IN and
/CLEAR outside the bus PIO window (fixed by the GPIO remap, Q-15); CLKOUT
(Q-13); X23 margin and rev A changes (Q-17); pixel clock (Q-04); INP
decode edges and SW3 = 0/7 (Q-15). Stale text it found: BUSCARD.md's
harness sections and JP1 note (rewritten), bom-strip.csv's link count
(now from the guide: 56 links). Checked with no issue: chip pinouts and
'245/'06/'27 polarities, the Elf II's drive of the card's lines (RUN by a
4049, /DMA_IN diode-isolated with RN1, EF1-4, /INT and D0-D7 22 kΩ
pull-ups), Ioff on the LVC parts, D1/D2, loader.c and loader_rp.c, dvi.c,
the elf2-card edge-finger arithmetic.

### Q-21 · Memory on the card (RAM, boot ROM, storage) — shelved
Raised 2026-12-07 (user): could the card add RAM and/or storage? How the
AVI expansion cards do it (their schematics in github.com/awasson/AVI-ELF-II
`notes/`): the ELF II SD card, the Hyperboard and the Elf 2K disk card all
tie **RAM_CE** (bus pin 69, odd side) to GND, switching the main board's
RAM off for good, and supply the whole 64 K themselves: each latches A8-A15
from the bus's A0-A7 at TPA (74HC573) and decodes its own RAM and ROM, with
a boot flip-flop that maps the ROM at 0000 after reset.
For the VDP card the same scheme would need: the bus's A0-A7 (separate
pins from D0-D7, 36-64 even, reachable by the fingers), TPA (28) and /MWR
(24) as inputs, RAM_CE grounded by a jumper or a slow open-drain output
(flying wire: pin 69 is out of the fingers' reach), and the card answering
every memory cycle (U4 drives reads). On the stripboard: one more
74LVC245A for A0-A7 sharing U2's GPIO through the two chips' /OE (one
select GPIO, 39), another input for TPA and /MWR (45, 46), RAM_CE on 11.
How much: the RP2350 has 520 KB; with 256 KB of VRAM and the firmware,
perhaps 200 KB is left, two or three 64 K banks. The module's 2 MB PSRAM
could hold more, but it is slower and shares the flash interface.
Worth it on a stock Elf II (more RAM, a boot ROM, storage behind a port);
not with an SD card, Hyperboard or disk card, which already supply memory
and would collide with it.
**Decided 2026-12-07 (user): shelved** until the video firmware works and
shows how much RAM is left. The DMA loader with a memory map (Q-19) needs
no boot ROM. Later idea (user): a version of Elf/OS
(github.com/fourstix/Elfos-Diskless-Rom; MiniDOS, github.com/dmadole/
MiniDOS-kernel) that uses the card for its console and, with card memory,
for RAM and a disk. A first step needs no card memory: a BIOS console that
writes to the card's text mode. Licences not checked yet. **2026-12-07:** the firmware drives GPIO
45 as a scope probe (`VDP_SERVICE_PIN`, bus.c); card memory would take
it back for TPA.

### Q-24 · ReGIS (and other serial graphics) on the card — idea
Raised 2026-12-07 (user), from the cosmacelf mailing list: a standard way
for an Elf to draw, such as DEC's ReGIS (VT125/VT240/VT330/VT340: text
commands inside `ESC P p … ESC \`: P position, V vectors, C circles and
arcs, F fill, T text, W writing modes, S screen, L character sets, @
macrographs, R reports). Feasible on this hardware, and without the bus:
- **Input:** the Q terminal already decodes serial text from Q (1200
  baud, `qterm.c`); ReGIS would be a parser behind it, switched on by the
  `ESC P p` introducer. ReGIS is compact (`V[100,100][200,200]`), so 1200
  baud draws something; a bit-banged 1802 at 1.79 MHz could likely send
  4800 (about 23 instructions a bit). Later the same parser could take
  bytes from a port register over the bus (a SPEC change).
- **Output:** the card's own layers: L0 a 640 × 480 4 bpp bitmap (150 KB,
  16 colours like a VT340), L1 the text layer over it (transparent 0), so
  text and graphics mix as on a VT terminal. ReGIS addresses 800 × 480 by
  default; scale x by 0.8 or set screen addressing to 640 × 480.
- **Size:** a useful subset (P, V, C, F, T, W, S) is a few thousand lines
  of C; xterm implements ReGIS (VT340 emulation) and would be the
  reference to compare against on the host. The protocol is DEC's,
  documented in the VT330/VT340 Programmer Reference Manual (vt100.net).
- **Alternatives:** Tektronix 4010/4014 vectors (simpler, widely
  supported), Sixel (DEC bitmaps), and ANSI/VT100 text first, which the Q
  terminal half does already.
- **The spec leads:** an optional card function like the loader (SPEC
  §3.4), with what owns the layers while it draws (a host program using
  the ports at the same time would collide).
**Action:** after the hardware bring-up; first decide the subset and the
serial speed, then SPEC, then the model (so the browser emulator can
show it), then firmware.
**2026-12-07: the list's discussion read** (user's saved copy of the
cosmacelf thread "Graphics Systems Proposed or Built for the 1802",
July 2024 to Nov 2025; not committed): Bob Kuczewski drove Tektronix 4014
vectors from 1802 BASIC on a Membership Card at 4800 baud into xterm
(`-tn tek4014`), and gnuplot writes the same bytes; ReGIS was suggested
but found awkward (decimal ASCII coordinates, rarely compiled into
xterm; VT340 macrographs liked); Bob's own 4-command byte protocol
(1 move, 2 draw, 3 colour, 4 clear; 256 × 256) goes to an OUT port (6
proposed) and so needs the bus; HPGL, Sixel, RasterTech, PostScript,
uPD7220, TMS9918 (pico9918) and CHIP-8 were mentioned too.
**Decided 2026-12-07 (user: a mode that runs on tonight's breakout):
Tektronix 4014 first**, as an experiment: `firmware/src/tek.c` behind the
Q terminal, SPEC §3.5 (marked experimental), demo
`web/examples/tekdemo.asm` (a curve-stitched star, 84 vectors, 841 bytes
at 1200 baud). `make test` runs the demo on the reference CPU through
the Q decoder into tek.c, checks all 84 vectors and renders the frame.
The rule "spec, then model, then firmware" is bent: the model doesn't
have it yet (add it to `model/` so the emulator can show it). Later
candidates: ReGIS, Bob's port protocol once the bus works (a port
register feeding the same drawing code), colour.
**2026-12-07:** the Q terminal is in the model too (`model/qterm.js`,
the emulator draws tekdemo; `make test` checks the model draws the
firmware's frame byte for byte). **Next (user): ReGIS**, which nobody on
the list has shown running from an Elf: proposal in `plans/regis.md`
(VT340 subset, 4 bpp L0, macrographs, BASIC-friendly decimal syntax; the
manual is vt100.net/docs/vt3xx-gp), three questions open there.
**Decided 2026-12-07 (user): ReGIS as proposed**, text printing over the
picture as on a VT340, and 2400/4800 baud if reliable. **Built:**
`model/regis.js` first (the emulator), then `firmware/src/regis.c` line
for line, routed by `screen.c` (ESC P p … ESC \ ReGIS, Tek, text; ESC c
resets); the Q decoder now finds 1200/2400/4800 by itself (re-decoding the
character in progress, back to 1200 after a second idle); the 1802 side's
send loop is 14 + 3N instructions a bit (N = 3: 4863 baud at 1.79 MHz).
`make test`: 3 scripts, 100 random scripts and `regisdemo.asm` drawn
byte-identically by the model and the firmware; the decoder at 2400 and
4800, +-3 %. The fonts table is now one copy (fonts.h with FONTS_DEFINE),
8 KB of RAM back; about 19 KB of SRAM free. Not yet on hardware.
**Next (user, 2026-12-07):** after the hardware test, bigger Tek and
ReGIS demos in the spirit of out2.asm, to show what the two methods can
do from an 1802.
**2026-12-07, built:** `web/examples/regisscene.asm` (ReGIS at 4800: a
loader screen while 3.5 KB of macrographs go across; a 36-disc tunnel
flown through by colour-map cycling with a glass ball bouncing under
gravity, computed on the 1802, drawn by complementing one bitplane; four
frames of a star prism in four bitplanes, flipped by the colour map with
phosphor trails; copper bars and a rainbow title; text over the picture)
and `tekscene.asm` (Tek 4014 at 4800: six epicycloids from sine-table
additions, a moiré, and a 48 × 128 hidden-line surface by floating
horizon, the 1802 encoding the 4014's addresses with bytes left out),
from `tools/regisscene.py` / `tekscene.py`. Each animation frame of
regisscene is a 2-byte macrograph call. Found on the way, both fixed:
(1) `qterm_rp.c` drew each byte with interrupts off, so a big fill (tens
of ms on the card) would have delayed Q's edge timestamps and garbled the
serial; it now draws with interrupts on, holding them off only around
register and palette writes (`qlock.h`), and the edge ring is 1024; (2)
`S(M…)` changes tore mid-frame; SPEC §3.5 now has them reach the palette
at the next vertical blank (`vdp_set_pal_at_vblank`, model `setPalAtVblank`).
`make test` replays each demo's Q edges in time against estimated drawing
costs (`QWORK`): regisscene peaks at 166 of 1024 edges waiting.
**On hardware, check:** the costs are guesses; the console's `s` now
shows the ring's peak (and the Q byte count, rate and framing errors):
run regisscene and compare with make test's 166. Still open from the list above:
ReGIS shading and italics (not needed by these demos).
**Next (user, 2026-12-07): LIFE-5, a colour Life in ReGIS over Q**, to
run on the real Elf II through the breakout before the bus card is built
(a few days off), then submitted as a PR to jhitesma/cosmac-color-life
(its units LIFE-0..4; LIFE-4 is the bus version on this card). No Tek
version (user: not worth it; a storage tube can't erase a cell). Order:
first any firmware/core changes needed to make it realistic on hardware,
then the LIFE-5 unit. Speed (user): Elfs commonly run serial at 9600 but
reliability slips quickly above that; an 8 kbaud-class bit loop is not
realistic in practice. The card decodes 1200-4800 today; whether to add
9600 is part of the first step. Sketch (not yet checked against the
cosmac-color-life code): the 1802 computes Life as now (LIFE-0's 64 x 32
engine the likely base, unread) and sends only births and deaths; a
draw-cell and an erase-cell macrograph (~2 bytes a call) and pixel-vector
moves with the PV multiplier set to a cell (`W(M n)`, 1 byte a neighbour
step), about 3-5 bytes per changed cell, ~100-150 changes/s at 4800;
ages through the colour map (as LIFE-4 keeps them in the palette): a cell
drawn in the index of its birth generation mod 8, one 2-byte macrograph
per generation rotating the map (1 green, 2 yellow, 3-4 red, 5-8 violet),
a cell repainted once into a fixed aqua index at age 9 and white at 16;
keypad rules (background, colour off) as colour-map changes, the
generation counter as ReGIS text. Check against make test's in-time
replay (QWORK) and on hardware with the console's `s`.
**Decided 2026-12-07 (user): the card decodes 9600 too, LIFE-5 plans on
4800**; measure in emulation now, on hardware later. **Done:** SPEC §3.5,
`qterm.c` and `model/qterm.js` take 1200/2400/4800/9600 (tests: each
found from 1200 at +-3 %, and 4800 straight on to 9600; the glitch test's
pulse is now 30 us, as 100 us is a bit at 9600). 9600 is out of reach of
a bit loop on a 1.79 MHz 1802 (11.7 instructions a bit), so it is for
faster hosts or a UART. **Fill rule changed (SPEC §3.5, model, firmware):**
a span covered its right end (`x <= xs[i+1]`) but rows were chosen by pixel
centre, so neighbouring fills overlapped a column and erasing a cell clipped
its neighbour; fills now cover pixels whose centres are inside, so with
`S(A[0,0][63,31])` a cell is exactly 10 x 15 pixels, `W(M1)` pixel vectors
move one cell, and fills tile (`firmware/test/regis/cells.rgs`, a model
test). The demos' frames moved by a pixel at right edges; the model and
firmware still match on all 113 frames. **Measured in emulation:**
LIFE-0's engine (cell by cell through column sums) is ~48 instructions a
cell, 98k a generation, 0.88 s at 1.79 MHz (on its 1861 with DMA, 1.8 s a
generation); LIFE-4's bit-sliced engine ~6 instructions a cell (its 320 x
232 field, early dense generations), so ~0.1-0.15 s for 64 x 32. Traffic
(reference Life, 12 soups at 25 %, 64 x 32 torus): births + deaths per
generation ~560 at first, ~330 by gen 6-20, ~180 by 21-100, ~80 after 300;
at ~5-5.7 bytes an event (a move as PV digits, relative or absolute,
whichever is shortest, plus a 2-byte macrograph call; repaints at ages 9
and 16; ~34 bytes a generation of colour, rotation and counter) that is
~2.7 KB a generation at first, ~1 KB by gen 21-100, ~450 bytes after 300:
at 4800 (230 instructions a byte, the CPU busy while sending) 5.5 s down to
0.9 s of sending a generation. Sending dominates, not computing.
**Decided 2026-12-07 (user): LIFE-4's engine; a slow start is fine.**
**Built:** `web/examples/life5.asm` (tables from `tools/life5.py`): LIFE-4's
bit-sliced engine at 64 x 32 whose RENDER queues changed bytes; a send pass
then repaints cells turning 9 (aqua, index 9) and 16 (white, 10) from a
birth slot per cell (RAM, slots 1-254, 255 = old), rotates the colour map
(@E..@L, one 2-byte call), and sends each birth/death as the shortest move
(pixel-vector digits, [+dx] or [x,y], in S(A[0,0][63,31]) cell units) plus
@A/@B; every macrograph ends by opening P. Counter on the text layer (ESC \
CR dddd ESC P p), last two digits on the hex display; keys 0-3 as LIFE-0
(switches + IN). Emulated at 1.79 MHz: the soup 9.4 s, dense generations
~5 s, sending 78 % of the time. `model/test/life5.test.js`: 40 generations
against Life with every cell's index, the slots wrapping, keys 0-3 (1 while
the engine runs); make test replays its Q edges through the firmware (at
most 1 of 1024 edges waiting). Found on the way: the engine uses RB and RC,
the putc entry points, so SENDGEN and SOUP reload them. **Next:** run it on
the Elf II through the breakout (`make demo` -> build/life5.hex,
cosmac-loader), then the PR to jhitesma/cosmac-color-life.
**Done 2026-12-12 (user, on the Elf II through the breakout):** every Q
demo runs on hardware and matches the emulator: qterm, tekdemo,
tekscene, regisdemo, regisscene, LIFE-5 with all four keys. 3 framing
errors in 108,951 bytes at 4800 baud; edge ring peak 90 of 1024 (101 in
regisscene), above make test's estimates for LIFE-5 (~1), probably
console printing stalling core 0 (Q-15). Recordings: YouTube playlist
https://www.youtube.com/playlist?list=PLX9XPnw_PhqE (the user's). Next
here: the PR to jhitesma/cosmac-color-life.
**2026-12-12: the PR's branch is pushed** (jhitesma/cosmac-color-life,
`life5-cosmac-vdp-q`, unit `variants/cosmac-vdp-q`, LIFE-5). Decided (user):
LIFE-5's source moves there (`rom/life.asm`, generator `rom/life5.py`);
this repo keeps `web/examples/life5.asm` as a copy for its tests and
emulator menu. **After the merge:** delete `tools/life5.py` and its
staleness test (`model/test/demos.test.js`), mark the copy's header with
where it comes from, update CLAUDE.md. That branch also vendors this
repo's model at af54a60 (qterm.js, regis.js, machine.js too).
**Fixed 2026-12-12 (user found, on the Elf):** (1) re-running regisdemo
left the previous run's text (and older qterm text) over the picture: its
S(E) erases only the picture and it never sent ESC c, unlike regisscene
and LIFE-5; it now starts with ESC c, CR. Left as it is (user, same day):
S(E) doesn't clear the text layer, though a VT340's does (they share one
bitmap there). (2) the console's `r` stopped ReGIS drawing for good:
`vdp_reset` turned the layers off but the terminal still had
`regis.shown`, so it drew into VRAM unseen; /CLEAR or CTRL.RESET from a
host program would do the same. SPEC §3.5 now says a register reset from
outside resets the terminal as ESC c does; the card counts its resets
(`resets` in vdp.js / vdp_core.c) and the terminal forgets its state when
the count moved since its last byte (its own ESC c and ESC ETX don't
count). Tests in model/test/qterm.test.js and firmware/test/regis_test.c.
Not yet on the board: flash the new cosmac_vdp_txb.uf2.

### Q-25 · Historic COSMAC video chips as card modes — idea
Raised 2026-12-12 (user): could the card also emulate the period video
chips of cosmac-color-life's units, above all RCA's own (the CDP1861
"Pixie" of the VIP and the Elf II, the CDP1864, the CDP1869/1870 VIS), so
software written for them runs unmodified? The RP2350 has the room: their
pictures (64 × 128 for the 1861) are trivial next to what it draws now.
The bus is the hard part, chip by chip:
- **TMS9918A (LIFE-3):** on I/O ports like this card's own registers, so
  the stage 2 bus card already sees all it needs. Firmware only: the
  9918's registers and 16 KB VRAM, its 256 × 192 picture scaled up, its
  interrupt on /INT or an EF line.
- **CDP1861:** fetches its picture by 1802 DMA-out cycles at exact times
  in each line, and raises INTERRUPT and EF1 in step with the frame. The
  card would drive /DMA_OUT and /INT at those times (PIO, cycle-exact) and
  read the data bus during the DMA cycles, which needs SC0/SC1 (slot pins
  26 and 22) to tell them apart: a couple more lines on the bus card. The
  Elf II's own 1861 must be out (it answers every odd port anyway).
- **CDP1864:** the 1861's scheme plus colour RAM selected by memory
  address: needs the address bus, which the card doesn't watch.
- **CDP1869/1870 VIS:** page and character memory mapped into the 1802's
  address space: needs the multiplexed address bus captured (A8-A15 at
  TPA). The largest bus-card change.
Each would be a SPEC section first, then the model (cosmac-color-life's
emulators of these chips are references to test against), then the
firmware. **Decided 2026-12-12 (user):** after the planned work: once
LIFE-4 (an ELF II build of it, still to write in cosmac-color-life) and
OUT 2 run on real hardware (stage 2, the stripboard), and
before the hardware and PCB are final, so a PCB revision carries any
lines these need. In `plans/roadmap.md`.

### Q-26 · A stripboard planner as its own tool — idea

**Raised 2026-12-14 (user), not started.** There are few good tools for
planning a stripboard build: a site where you upload a KiCad netlist (or
a schematic) and get the interactive stripboard viewer and checklist
could help hobbyists. Open: how much of busguide.py is general. Claude's
first read: general already are the cuts worked out from the placement
and nets, the strip pieces and their nets, link routing round bodies and
pins, the body and fit rules (flat/standing spans, nothing under a
socket), the decoupling-loop check, and the page (cut map, links, parts,
click-to-select, net highlight, ticks). Specific to this card: the
placement itself (hand-made, with a search only for the capacitors), the
two-board split with jumpers, the Elf II edge fingers, U5's adapter, the
fit tips, and the page's wording. The missing pieces for a general tool
are KiCad import (`kicad-cli sch export netlist`), footprints mapped to
stripboard bodies, and above all automatic placement. Look at VeroRoute,
DIYLC, Fritzing's stripboard view and LochMaster first, to see what they
already do. After the first build, with the fitting-order lessons (Q-15,
2026-12-14).
**2026-12-15:** an exploration of automatic placement is committed on
the local branch `stripboard-placer` (f1cada0, not pushed: rails, a
checker, Tango netlists, benchmarks in its README). The user wants it
spun off into its own repo with a Rust dev container, later.

### Q-29 · Game input: the keypad, or joysticks on the card — idea

**Raised 2026-12-21 (user), not started.** Games want four directions and
fire, read every frame. What the Elf II gives a program (AVIELF2v1-Sch.pdf,
2023-10-23, github.com/awasson/AVI-ELF-II `notes/ELF-II/`):
- `INP 4` reads the keypad: the MM74C922 (A10) drives D0-D3 with the last
  key directly (XOE tied low), and its DA clocks the 74C173 (A9), which
  holds the key before it on D4-D7. No EF line sees a key: DA goes only
  to the 74C173's clock and to **bus pin X47**. So a program can poll
  INP 4 and see a *different* key arrive, but not the same key pressed
  again, not whether a key is held, and never two keys at once (the 922
  encodes one), so no move-and-fire or diagonals.
- IN is EF4 (S1 through D6): one button that can be polled.
- **Cheap improvement:** the card is on the bus, so it could read X47
  (key down) on a spare GPIO and report "key held" in a register. Still
  one key at a time.

**Joysticks on the card.** Atari/C64/SMS-style DE-9 sticks are five
switches to ground (pins 1-4 up/down/left/right, 6 fire, 8 ground; leave
pin 7, +5 V, unconnected): GPIO with pull-ups at 3.3 V read them, no level
shifting, a series resistor each for ESD. Free GPIO today: 46, 47 and 45
(the scope pin, Q-15), and 0/1 if the debug UART goes (USB has the
console): five, one stick. Two sticks (10 inputs) need a 74HC165 pair
(3 GPIO) or an I2C expander (2 GPIO). Card side: a SPEC register (each
stick's five bits, plus "pressed since last read" so a short tap isn't
missed between frames), the model and the emulator (keyboard/gamepad
mapped to it), the firmware (sample in the service), conformance. Hardware:
DE-9 connectors and resistors on the stripboard; the final PCB carries
them (decide before it is final, as Q-25).
**2026-12-21, the VIP-keypad route (user's question):** the Elf II's DM1-DM4
headers ("for use with display adapters or VIP keyboard", AVIELF2v1-Sch)
carry only bus signals: DM1 A0-A15, DM2 D0-D7, +5 V, GND, /Q; DM3 N0-N2,
SC0/SC1, /EF1-/EF4, X45; DM4 TPA, TPB, /MRD, /MWR, RUN, LOAD, IN, eight
keyboard lines. Nothing on the main board scans a VIP keypad. On the VIP the
scan logic sits on its main board: `OUT 2` latches a key number into a
1-of-16 decoder that drives one matrix line, and /EF3 is low if that key is
down. That is the interactive read games want (held keys, several keys by
scanning; CHIP-8's SKP/SKNP rely on it), but on the Elf II it needs an
adapter with a latch and decoder, and VIP programs' `OUT 2` collides with
the card's port 2. Wiring sticks straight to EF lines gives at most four
inputs, shared with IN, /FLAG and the loader. **The card can give the same
read with no chips:** a program writes a key number to a card register
and the card drives /EF3 through the EF-line loader's gate (JP7/JP8, kept
on the Elf II card for this, Q-17) from its joystick inputs; the sticks
can also appear as VIP keys 2/4/6/8 and 5 for CHIP-8 games.
**Open (user):** one stick or two; connector (DE-9 Atari/C64 vs others);
whether the X47 keypad-held bit is worth a GPIO; a VIP-style EF3 read, a
register read, or both.
**2026-12-22, the games on the Elf (user):** SNAKE, GEMS and ARTILLERY
(c7a4290's builds) play correctly on the card with the stock keypad.
LANDER is not yet tried. A first GEMS run showed broken gems: the cause
was a stale `build/gems.hex` from before the last fixes, not the card. The
model draws the same picture from that file. Run `make demo` before
loading hex files on the Elf. So the keypad is enough for these games, and
joysticks stay an idea.
**Raised 2026-12-23 (VAULTS):** the sliding-block puzzle
(`web/examples/vaults.asm`) is tested on the model only, not yet on the
Elf. It is the first game where a key is often pressed several times
running (undo, or shoving a block on), and the keypad byte cannot show the
same key a third time in a row: the game says to press a spare key between,
and IN undoes any number of times. Whether that is livable on the real
keypad is for the bench; the card-side key read above would remove it.
**2026-12-24, on the Elf (user, rooms 1-5):** a shove right after a slide
right was not seen. VAULTS now has 5 = the last way again (6 5 6 5 ... to
keep going one way) and undo on IN only.
**Resolved 2026-12-24 (keytest on the user's Elf):** 9, 6, 6 read 69, 96,
66: the 74C173 holds the key *before*, as `model/test/elfgame.js` has it.
So a key twice running is seen and only a third is not; the missed shove
was most likely a third 6 (slide, slide on, shove). No change to
elfgame.js or the other games; VAULTS's test models the keypad the same
way again (it had assumed the worst, the new key in both nibbles).

### Q-22 · Powering the host from the card's USB — shelved
Raised 2026-12-07 (user). The AVI Elf II's supply: barrel jack → S5 →
D3 1N4001 → VR1 LM7805 → +5 V, with no diode from VO to VI, so feeding
+5 V back into VO with no adapter is not guaranteed safe for the 7805;
S5 wouldn't switch USB power; the card's D2 now stops USB 5 V reaching the
bus on purpose. Current: the 1861 is out with this card, and the user's
display is the MAX7219 matrix card, not TIL311s (those, and the giant
board's ±8 V, would be marked incompatible). Would need: a protection
diode on the host (or an ideal-diode / load switch on the card), a jumper,
and the 5 V budget (USB-C up to 3 A with CC advertised, 0.5 A from a PC
port). **Shelved 2026-12-07 (user).**

### Q-10 · Opcode 0x68 on an 1802, and the assembler's port check
0x68 would be `INP 0`. The CDP1802A data sheet (Intersil file 1305.2, 1999;
checked in the user's copy, 2026-12-03,
Tables 1 and 2) lists 60 (`IRX`), 61-67 and 69-6F, and omits 68 entirely; the
1804/1805/1806 use it as the prefix for extended opcodes. RCA's original
data sheet (CDP1802/CDP1802C, File No. 1023; user's scan, 2026-12-03) agrees:
p. 9 names "output instructions 61 through 67; input instructions 69 through
6F", Table I (p. 13) skips 68, and the input-cycle timing diagram (Fig. 17)
is labelled N = 9-F. Its p. 14 gives the mechanism: during an I/O
instruction the N lines copy the N register's low bits, and "the direction
of data flow is defined in the I/O instruction by bit N3 (internally) and is
indicated by the level of the MRD signal". Neither sheet says 68 executes as
an I/O instruction. Secondary sources
disagree on what an 1802 does with it: Emma 02 falls through to its generic
input path (bus to M(R(X)) and D, N = 0); a Hackaday FPGA 1802 log calls it a
NOP; formicapeak.com's 1802 notes say "destroying D" is probable. Table 2's
bus pattern for `IRX` (memory read, N = 0, like an `OUT`) suggests 68 runs as
an input cycle with N = 0, writing a floating bus to M(R(X)) and D, but that
is inference. The cosmac-color-life core's no-op was an unflagged choice.
Related: `tools/asm1802.py` emits `0x60 | n` / `0x68 | n` without a range
check, so `OUT 0` assembles to `IRX`, `INP 0` to 68, and ports > 7 to other
opcodes.
**Decided 2026-12-03 (user):** follow Emma 02: on an 1802, 68 executes as
`INP 0`, an input cycle with N = 000; the undriven bus goes to M(R(X)) and D.
The reference model does this (the host's `inp(0)` supplies the bus value),
the Emma differential includes 68, and `asm1802.py` rejects ports outside
1-7 (write `.db 0x68` to emit it on purpose). The same fix goes to
cosmac-color-life's four cores and assembler (where the
assembler came from): jhitesma/cosmac-color-life#1. Measuring a real 1802
(known byte at M(R(X)) and in D, execute 68, read both back) would still
confirm it.
**Raised 2026-12-21 (ARTILLERY):** the assembler doesn't reject a label
defined twice. The later definition silently wins, so ARTILLERY's routine
`CRATER` and its table `CRATER` (since renamed `CARVE` and `CRATERT`)
assembled without an error and ran wrong. **Action:** make a second
definition an error in `tools/asm1802.py` and `model/asm1802.js` together
(a test keeps them byte-identical), then reassemble every example.
**Resolved 2026-12-27 (labels):** a name defined twice (a label, or `NAME = EXPR`) is now an error in `tools/asm1802.py` and `model/asm1802.js` ("X already defined on line N"), tested in `model/test/asm1802.test.js`. Every `.asm` in the repo was assembled: only `out2.asm` had one, two `bx:` return stubs, each used only after its own definition (so it assembled right); the second is now `brx`, the same bytes.

### Q-05 · Spec v0.1 review
`SPEC.md` is a draft. **Action:** user review; settle anything that changes
the register map before the reference model is built against it.
**2026-12-03:** starting `model/vdp.js` turned up 26 places where v0.1 leaves
the model to guess (register readback, VRAM wrap, layer anchoring and
scroll wrap, transparency, exact palette, fonts and banner, reset scope,
frame timing, interrupt latching, blitter timing). Each has a recommended
answer in `plans/spec-review-v0.1.md`; awaiting the user's decisions, which
then go into SPEC.md v0.2.
**Decided 2026-12-03 (user):** all recommendations accepted, unscii fonts;
scroll wrap (B2) decided as full wrap with a new `ROWS` layer register (see
the review file for why). SPEC.md is now v0.2. A font of the card's own may
replace unscii later (SPEC §7).

### Q-06 · JavaScript reference model and conformance tests
**Resolved 2026-12-03:** done. CPU checked against Emma 02 (`make emma`),
card model per SPEC v0.2, 10 conformance programs in `make test`, browser
emulator live (Q-09). Running the suite against the firmware is Q-11.
Original note: A model of the spec that runs 1802 test programs (assembled with
`tools/asm1802.py`) against a standalone 1802 core, renders frames, and
becomes the conformance suite the firmware must pass. The cycle-counted 1802
cores in cosmac-color-life are machine-specific; extract a standalone CPU
from one of them.
**2026-12-03 (user):** verify the 1802 emulation against Emma 02
(https://www.emma02.hobby-site.com/, source github.com/etxmato/emma_02).
**2026-12-03 spike:** Emma 02's CPU (`src/cdp1802.cpp`) is tied to its
wxWidgets GUI, but its execute functions compile headless when extracted by
name and built against a ~120-line stub (fake wxString, no-op GUI calls, flat
64 KiB memory). Emma's licence allows use but not commercial use without
permission, and this repo will be MIT, so Emma is fetched at a pinned commit
and built at test time, never committed. Differential run: the
cosmac-color-life CPU (the tms9918 variant) matched Emma on 1000 random 64 KiB
images, 1.34 M instructions (D, DF, X, P, T, Q, IE, R0-RF and I/O every
instruction, memory at the end), once opcode 0x68 was excluded: Emma runs 68
on an 1802 as `INP 0` (D and M(R(X)) take the floating bus); the color-life
core treats it as a no-op. See Q-10 (decided: follow Emma). Not yet covered: interrupts, DMA, EF inputs,
varying INP data, cycle counts, short branches at a page's last byte.
**2026-12-03:** RCA File No. 1023, p. 13 note 2, settles the last of those:
a short branch loads the low byte of the program counter, "a branch within
the current 256-byte page of the memory, i.e., the page which holds the
branching address" (an address byte at xxFF branches within page xx). The
color-life core, Emma 02 and `asm1802.py`'s page check all agree; it needs a
directed test, not a decision.
**2026-12-03 progress:** the CPU is done. `model/cpu1802.js` (standalone, bus
callbacks, INT line, cycle counts, 68 as INP 0; no DMA, which the card does
not use) passes 13 data-sheet unit tests in `make test`, and `make emma`
matches Emma 02 step by step (registers, flags, cycles, every OUT/INP/memory
write) over 1000 random images plus a directed interrupt program: 4 M steps,
all 256 opcodes, ~1270 interrupts (~520 waking IDL), page-edge short branches.
Seven planted bugs (borrow, Cx cycles, IE on interrupt, page-edge branch, 68,
MARK, EF polarity) were each caught. One allowed accounting difference: Emma
counts IDL as 3 cycles (it books the first idle S1 at once), the model as 2
then 1 per idle cycle. Next: `model/vdp.js` (the card per SPEC.md) and the
conformance programs, after the spec review (Q-05).
**2026-12-03 progress:** the card model is done against SPEC v0.2:
`model/vdp.js` (registers, pointers, palette, layers with wrap, window,
shadow/commit, CEA timing, IRQ latching, /FLAG, blitter), `model/machine.js`
(CPU + 64 KiB + card on ports 2/3, exact cycle-to-dot conversion),
`model/fonts.js` (unscii, generated). 23 card unit tests plus the 13 CPU
ones. `conformance/` holds five 1802 programs (hello, chip8, console, regs,
irq) with hand-written RAM expectations and recorded frame hashes; all run in
`make test` and their frames were checked by eye. Planted card bugs (text
nibbles, vblank a line late, natural ROWS, unsigned STEP, default window)
are each caught; two needed new tests to be caught.
**2026-12-03 progress:** conformance now 10 programs: added tiles, layers
(transparency, scroll, explicit STRIDE/ROWS, window), commit (AUTO off,
COMMIT and STATUS bits), lineirq (line interrupt; IRQ bits latch while
disabled) and blit (2-D copy, overlap, copy-skip). Writing lineirq exposed a
programming hazard, now a note in SPEC §4: the register selection is shared
with interrupt routines, and stale IRQ_STATUS bits must be cleared before
enabling. Still open for Q-06: a way to run the suite against the firmware
(frame capture), when hardware exists.

### Q-07 · v0.2 features
Sprites (0x80-0xBF), sound, keyboard input: reserved in the register map, not
designed.
**2026-12-03:** SPEC v0.2 shipped without them; they are "later versions"
(SPEC §7), along with a COSMAC VDP font of its own to replace unscii.
**Decided 2026-12-27 (user):** sprites are wanted, in this plan, not
deferred (registers 0x80-0xBF are reserved for them; design them in the
spec first). Sound and keyboard input are not part of the plan (keyboard
input most likely came from an early idea of a full terminal on the card).

### Q-11 · Running the conformance suite against the firmware
The suite (`conformance/`) checks RAM bytes the 1802 program stores and a
SHA-256 of the final 640 x 480 frame. On hardware, something must play the
1802's part and something must read the frame back: e.g. a host-test mode in
the firmware that takes OUT/INP traffic over USB and returns RAM-equivalent
reads plus a framebuffer hash, or an HDMI capture. Note the model renders
each line at the start of that line; firmware rendering ahead of the beam
could differ only for VRAM/palette writes during the frame being checked,
and every conformance program has finished writing frames before that.
**Action:** decide with the firmware's bus-capture design (Q-04); the
RAM-expectation half needs a real or emulated 1802 on the header.
**2026-12-03 (user):** the OUT 2 demo (`web/examples/out2.asm`) is the final
torture test for the firmware, after the suite: COMMIT timing, same-frame
palette writes (Q-12), a fast blitter (64 blits per vector-balls pass),
VDATA reads, tiles, STEP 8 streams, the IRQ_STATUS vertical-blank latch, and
cosmac-loader feeding 26.6 KB through back-to-back cycles.
**2026-12-07: firmware plan (user agreed)**, in four steps:
F1 the Q terminal and a TXB0108 breakout build of the loader (done:
`qterm.c`, `term.c`, `cosmac_vdp_txb.uf2`, `bringup/BREAKOUT.md`; not yet
on hardware); F2 the card's core in portable C (done: `vdp_core.c`, a
line-for-line port of `model/vdp.js`; `make test` replays every
conformance program's and three demos' port traffic, recorded with its
timing from the model, and all 13 final frames match the model's hashes,
every INP reads the same); F3 the core on the RP2350: line-by-line
rendering on core 1 (the 300 KB test-pattern frame buffer can't sit beside
256 KB of VRAM in 520 KB), probably clk_sys 252 MHz (Q-04), the power-on
console on HDMI from USB power alone, the Q terminal drawing into the
card's own text layer; F4 with the stripboard: the bus PIO, the bus
monitor, INP, the full card, DMA loading. The trace replay is also a
ready-made form of this question's "host-test mode": the same traces could
be fed to the firmware over USB.
**Open for F2:** the C blitter's overlap-safe copy uses a scratch buffer;
copies larger than it fall back to a direction-chosen copy, which differs
from §4.6 only when source and destination overlap with different strides.
The core renders pixel by pixel like the model: correct, far too slow for
60 Hz on the RP2350 as is (F3 needs span-based renderers, kept identical
by the same replay test).
**2026-12-07 (user asked):** "done" for F1 and F2 means those steps, not
the firmware. The firmware on the chip today is the test pattern, the
loader and the Q terminal; the card itself (ports, registers, modes) runs
on the RP2350 only after F3 (the fast renderers, which are firmware) and
reaches the 1802 bus only after F4. F2 was kept on the host on purpose:
correctness first, proven against the model, then speed measured on the
chip with the slow renderer as the reference.
**2026-12-07: F3 and F4 written (user: "the full firmware built all the
way through so it's ready when the hardware is built"; tags `fw-f1`,
`fw-f2`, `fw-f4`).** F3: `vdp_render.c`, a span renderer (RGB565 through
a palette LUT, or indices), equal to the reference renderer on all 469,440
lines of the 13 replayed runs and on 4,000 random layer setups (`make
test`; planted bugs caught); `video.c`, an 8-line ring that both cores
render into from tickets, at most six lines ahead of the beam, a new
frame's lines only after its commit; `dvi.c` now RGB565 line by line;
clk_sys 252 MHz at 1.20 V, clk_hstx 126 MHz; `copy_to_ram`; the power-on
screen from USB power alone; the Q terminal writes the card's text map.
F4: `bus.pio` (PIO0 answers INP from a jump table on N patched for P,
PIO1 reports every I/O cycle at TPB into a DMA ring, PIO2 DMA loading),
`bus.c` (core 0 applies cycles and line events at top interrupt
priority, stages the next INP answers, /INT, /FLAG, /CLEAR, host power,
the port switch), `bus_core.c` (decode and staging, replayed in `make
test`: every INP staged before it came equals the model's), `dmaload.c`,
a console (status, bus monitor, INP answers on/off). F3 and F4 share
`main.c`, so they landed in one commit (`fw-f4`); F3 alone is not a
separate build. **Untested on hardware**; what only hardware can show:
render time per line (the console's `s`), the INP confirm window (80 ns),
staging latency for an OUT select followed by INP at 6.4 MHz, 252 MHz
stability at 1.20 V. A long blit runs inside the bus interrupt; STATUS
shows BUSY meanwhile and a data-port read then returns an undefined byte
(SPEC §4.3, new). Ticket counters wrap after 41 hours: one frame drawn a
line out, then resync.
**2026-12-07: review of F3/F4** (a second agent, read-only, given the
code): seven findings, all fixed before tagging `fw-f4`. bus_inp could
drive D0-D7 at the end of an OUT (it dispatched on N alone; now /MRD must
be high before N is looked at, again after the 80 ns confirm, and the
hold ends when /MRD falls); a cycle could wait a whole line if the ring
DMA hadn't landed it when the interrupt read the ring (the service now
looks again); a long blit ran inside the top-priority interrupt (now in
2 KB slices per service call, `vdp_blit_step`, with STATUS.BUSY; cycles
that would need it finished wait in the ring; `make test` checks 3,000
random blits in random steps against running them at once); the DMA
load's init-cycle report was always "had a TPB" (X left at -1); a load
ignored the host losing power (now stopped from the interrupt); F and M
answered K while armed (now E); and the staging time at 6.4 MHz is
tight (GPIO 45 now shows the service time on a scope; BUSCARD.md step 4).
**Next (user, 2026-12-07 evening):** the console on the stage 1 build,
then cosmac_vdp_txb.uf2 alone (power-on screen; `s` gives late lines and
the slowest line's render time), then the breakout test. Flashing needs
no BOOTSEL button: every build has the SDK's 1200-baud and picotool
(`load -f`) resets.
**2026-12-07, first full firmware on hardware (user; `cosmac_vdp_txb.uf2`,
stage 1 build, no host):** USB console works; the power-on screen is crisp
and steady on HDMI. But `s` shows **96 % of lines late** (3,181,872 of
3,298,560) and the slowest line 110 us (budget 31.7 us), in every window,
with core 0 drawing 36 % of lines. On a still screen a late line goes out
from its ring slot's last ticket, the same line of the previous frame
(480 is a multiple of 8), so it looks right; while core 0 prints the
status (several ms of USB and UART) core 1 alone falls further behind and
stale slots show the line 8 above: **visible echoes of the banner's rows
below it whenever `s` is pressed.** Not flash (the renderer, `line_src`
and fonts are at 0x2000xxxx; Release, -O3): the renderer itself is too
slow, ~27,700 cycles a line (~43 a pixel) against 8,000: every layer pixel
goes through a 16-bit buffer (`fetch`) and then the palette (`expand`), the
backdrop is filled first, the layers are decoded every line. **Next:** fast
paths (text: a glyph byte to 8 pixels through a 2-entry LUT; 4/8 bpp
bitmaps a byte at a time; no backdrop fill under an opaque layer; layers
decoded once a frame), so core 1 alone has margin; `make test` already
compares the fast renderer with the reference on every line. On hardware:
`s` with no echo and late lines ~0.
**Fixed 2026-12-07 (not yet on hardware):** `vdp_render_tmpl.h` draws the
common modes directly into the line, two pixels a 32-bit store: text at
scale 1 (a tight whole-cell loop through a 4-entry pair table kept per
attribute; a blank cell over a picture costs one test), 4 bpp bitmaps
through a 256-entry pair table per core (rebuilt only when the layer's 16
colours change), 8 bpp at any scale (2 x 2 as one doubled store), 1/2 bpp
skipping a transparent layer's zero bytes, the backdrop only where no
opaque layer covers it; tiles and scaled text or sub-byte bitmaps keep
fetch + expand. Still equal to the reference on every line (`make test`).
Measured as Cortex-M33 instructions a line (the renderer's own -O3 code run
in Unicorn, a scratch harness; old -> new): power-on text 16,705 -> 2,561,
ReGIS 4 bpp + transparent text 32,649 -> 4,860, 8 bpp 12,711 -> 3,327,
8 bpp at 2 x 2 (LIFE-4) 12,075 -> 2,355. The old text line took ~27,700
cycles on the board (~1.7 a counted instruction), so ~4,400 cycles (~17
us) now: core 1 alone covers the 8,000-cycle line. **On hardware:** `s`
pressed repeatedly with no echo, late lines ~0, slowest line well under
31.7 us.
**Resolved 2026-12-07 (user, on the board):** clean, no echo while `s`
prints; 0 late of 660,296 lines, slowest line 16 us of 31.7 (estimated
~17 from the instruction count), core 0 drawing only ~1,000 lines between
presses: core 1 carries the picture alone with half its time spare.
**2026-12-11/12 (user, on the Elf II through the breakout): F1 on
hardware.** The EF-line loader loads programs into the real Elf II and
the Q terminal decodes text, Tek 4014 and ReGIS at 1200 and 4800 baud
with ~1 framing error in 36,000 bytes; 0 late lines throughout, but the
slowest line reached 37-38 us of 31.7 under ReGIS and tekscene (26-28
with qterm text scrolling, 31 with tekdemo): wall-clock, so interrupts
are included; to measure per core without them (Q-15).

### Q-12 · Palette writes during the frame ("racing the beam")
The OUT 2 demo (`web/examples/out2.asm`) rewrites the floor's 128 palette
entries each frame between vertical blank and about line 110, while the beam
is still drawing the sky. The floor (lines 240-479) then never tears. The
model renders each line at its start, so this works there. SPEC §2.3 only
promises that palette writes "reach the screen no later than the next frame",
so firmware that renders far ahead of the beam (or buffers whole frames) could
show some floor lines a frame late. That is harmless (a one-frame-old colour)
but not identical to the model. The demo's other effects use COMMIT or
double-buffered palette halves, and need nothing beyond the spec.
**Action:** when the firmware's rendering pipeline is designed (Q-04), decide
how far ahead of the beam it renders, and whether SPEC §2.3 should promise
palette writes show from the next line (SPEC §7 already lists line effects).
**2026-12-07 (F3):** the firmware renders at most six lines (0.2 ms)
ahead of the beam, so the floor's palette writes land as in the model to
within a few lines; SPEC §6 says so for the v1 hardware.

### Q-13 · A CLKOUT register (GitHub #1)
LIFE-4 (cosmac-color-life, `life-4-vdp` branch) is a host with no clock of
its own: its CDP1802ACE runs from the card's CLKOUT (J1 pin 20), and its ROM
sets the speed at run time (1.8 to 12 MHz). SPEC v0.2 has the pin but no
register. Proposed in #1: `CLKOUT` at 0x0F, 100 kHz units, 0 = off, 3.2 MHz
from power-on, left alone by `CTRL.RESET` and /CLEAR, changes without runt
pulses. LIFE-4's emulator already implements it as a subclass of
`model/vdp.js` (vendored unmodified at 6e71652).
**2026-12-03:** reviewed on #1: accept, but promise "nearest, within about 2%,
jitter-free" (integer dividers of clk_sys; ties to Q-04); add a CAPS bit;
`model/machine.js` should follow the register. Open: whether 1802 reset under
CLEAR needs clock edges (check the data sheet), and so whether the host needs
a card-driven "clock good" (a J1 change: pin 16 is /CLEAR *in*).
**Action:** after the other agent's reply on #1, draft SPEC v0.3 (spec, then
model, then firmware).
**Decided 2026-12-27 (user): SPEC v0.3.** `CLKOUT` at 0x0F as agreed on #1
(100 kHz units; power-on 18 = 1.8 MHz; writes of 0 ignored, so a program
can't stop its own clock; not reset by `CTRL.RESET` or /CLEAR; `CAPS` bit
4), plus `HOSTCLK` at 0x70-0x71 (read only, 10 kHz units, the host clock
the card measures from TPB, 8 clocks a machine cycle, taken at each
vertical blank; reading 0x70 latches 0x71), §4.7; the loader's `A` with 0
kHz takes the card's own figure. Model (`cardClock`: the 1802 follows
CLKOUT; the emulator page does), C core, firmware (`hostclk.c`: PWM on GPIO
0 only while host power is sensed; TPB counted by a PIO1 state machine),
the PC loaders default to 0. LIFE-4's key 6 steps it.
**Resolved 2026-12-27 (bench):** v0.3 on the card works. The first build
put the TPB counter in PIO2, where bus_dmaload already takes 31 of 32
instructions: `pio_add_program` failed without stopping and the state
machine ran inside the loader's code (HOSTCLK 0). Moved to PIO1 beside
bus_mon, with a `pio_can_add_program` check; Status shows the counter's
state. Then HOSTCLK read 1800 kHz at CLKOUT 18 and 4000 at 40, LIFE-4's
bar matched the scope at each key 6 step, and at 4.0 MHz LIFE-4 ran with
5,796 INPs, none wrong, and no power blips.
Pushed further from the console (`+`): at 5.04 MHz (CLKOUT 50, measured
5040 kHz) the 1802ACE still runs LIFE-4, ~3 s a generation by hand, 35,970
INPs none wrong (LIFE-4's reads are not back-to-back: busworst's would
fail, Q-28). At 6.0 MHz (CLKOUT 60, measured 6000 kHz, twice the 1802's
rating; the chip cold to the touch) still running: 110,904 INPs none wrong,
staging 53 % over 1.4 us, the longest 4.46 us.
At the top step, 6.46 MHz (CLKOUT 64, clk_sys / 39), still running:
HOSTCLK 6461 kHz (every TPB seen, the 123 ns qualifier holds), 125,028
INPs none wrong. Higher needs more steps in hostclk.c's table.
OUT 2 at 6.46 MHz: no visual errors (the balls scene much faster).
**Idea logged 2026-12-05 (user), to settle before the card's design is
final:** the card could also clock the AVI Elf II itself, since the clock is
on its bus header: a jumper selects the card's clock, which defaults to the
standard 3.579545 MHz and can then be changed by software. Same register as
CLKOUT. To check then: which bus pin carries the clock and how the main
board's own oscillator is disabled or isolated; whether 3.579545 MHz can be
made exactly enough (an integer divider of clk_sys won't hit it; a PIO
fractional divider adds jitter); level shifting to 5 V; what happens to the
Elf II's timing (1861 video, cassette, serial) at other speeds. Like the
loader (SPEC 3.4), it would go into the spec as an optional card function.
**2026-12-07:** the stripboard v2 GPIO map no longer reserves GPIO 35 for
CLKOUT (it is DOUT4 now); 3.3 V also can't meet the 1802's 3.5 V VIH. If
CLKOUT or the Elf II clock idea is accepted, the PCB needs a free GPIO and
a 5 V buffer (for example U6 as 74HCT27, its spare gate) via a jumper.
**2026-12-07: how the AVI Elf II clocks itself** (AVIELF2v1-Sch.pdf): Y1
3.58 MHz in a 74LS00 oscillator (A15; buffered to bus pin 86 BUS_CLK),
divided by 2 in A16 (74HC74, S and R tied to +5 V): Q drives CLOCK (1802
pin 1, bus pin 6; R30 10 kΩ up, C10 330 pF to ground). Nothing on the bus
can stop A16, so the card can only clock the Elf with A16 pulled.
**Corrected 2026-12-22** (the schematic read again at 300 dpi): A16's /Q
(pin 6) goes to the 1861's clock input, not to /CLOCK. /CLOCK (bus pin 8)
is the 1802's XTAL pin 39 alone, its internal inverter's output, so it
follows CLOCK whoever drives it. With the 1861 out, the CLOCK net is the
only one to drive.
**2026-12-22, the experiment set up (user: "look at Q-13"; to overclock
the user's Elf II, a CDP1802ACE, as a fast host for Q-28):** A16 is
socketed (user), so pulling it hands CLOCK to the card and pushing it
back restores the stock Elf. The RAM is a CY62256-70 and the address latch a
74HC573 (schematic): fine well past 6 MHz. The keypad's INP 4 decode runs
through 4000-series gates (A5 4023, A13 4049) and may fail first.
*Hardware, not done yet:* U6's spare gate, **the fitted 74HC27 first**
(decided 2026-12-22: the user has no 74HCT27, and one part doesn't justify
an order). Its guaranteed VIH at 5 V is ~3.5 V, above the GPIO's 3.3, but an
HC input switches near VCC / 2 (~2.5 V), so it should work in practice.
Check before wiring CLOCK: with A16 still in, scope U6 pin 8 for a clean 0-5
V square at every step (or a meter: ~2.5 V DC). A **74HCT27** goes on the
next parts order either way;
its spare gate 3 (cut 3A-3C from GND) driven from GPIO 0 (free since the
UART went; J4 pin 1 on the perfboard); 3Y (U6 pin 8) by a flying wire to
CLOCK (an empty slot's pin 6, or A16's socket pin 5; the stripboard's
fingers stop short of pin 6). An HCT output drives C10's 330 pF in ~35 ns
edges. *Firmware, done:* `hostclk.c`, PWM on GPIO 0 at clk_sys / n (whole
n, jitter-free), from boot at 1.787 MHz (n = 141; the Elf's own is
1.790); console `+` / `-` step 1.79, 2.0, 2.5, 3.0, 3.19, 3.6, 4.0, 4.5,
5.04, 5.6, 6.0, 6.46 MHz (checked on the card by its dividers; no scope
yet). Period changes are latched at a period's end: no runt pulses. No
SPEC change (console only; the CLKOUT register of #1 would be its spec
form). **The run:** at each step up, vdatatest and busworst on the Elf,
until the 1802 or the card fails. The 1802AC is rated to 3.2 MHz at 5 V,
so above that it is the chip's own limit; the card's back-to-back staging
(Q-28) is expected to fail first, somewhere above 3 MHz.
**2026-12-27, the wiring guide:** `bringup/clock.html` (`clockguide.py`,
from busguide.py's layout; artifact "VDP clock wiring"). Changed from the
plan above: only 3A's ground link comes out (strip 2/16 to 8/16); 3B and 3C
stay grounded, so 3Y = NOT 3A. GPIO 0 and 3Y go on pigtails soldered on the
copper side at strip 8/18 and 9/18 (under U6's socket; the row above has
the N2 and N2_N links over it). The clock stays on the card's own module
(user: the final card both clocks the Elf and makes the video); the second
Core2350B is for the 6.4 MHz test host (Q-28), not built yet.
**2026-12-27, the gate on the scope (user wired it; A16 still in, Y
unloaded):** U6 3Y at the top step, 6.4619 MHz (252 MHz / 39): 0 to 5 V
(base -0.27 V, top 4.97 V), 78 / 76 ns high / low, edges of a few ns. So the
fitted 74HC27 takes the 3.3 V GPIO at full speed. About 1.6 V of ringing
on each edge with the probe's long ground lead (`build/scope/clock-y-6m4.png`);
to look at again on CLOCK itself, where C10 (330 pF) and R30 load it.
Next: pull A16, the lead to socket pin 5, and the run.
**2026-12-27, the Elf on the card's clock (A16 out, Y to socket pin 5):**
vdatatest clean at 1.79; busworst clean at 1.787 (1,162 rounds), 2.0, 2.494
and 3.003 MHz; LIFE-4 DMA-loaded at 2.494 MHz (bench app Clock kHz 2494)
ran right, a generation at 320 x 232 in ~9 s against ~12.5 s at 1.79 (the
clock ratio; the "18 s" in the notes was too slow). At CLOCK on the bus:
edges < 14 ns, 50 % duty, undershoot -0.8 V at 1.79 growing to -1.2 V at
3.19 (probe ground lead partly; a 47 ohm series resistor at Y is the cure).
**First errors at 3.19 MHz (the 3.2 step), T4 only** (16 INPs in a row):
2, then 3; see Q-28. **Found:** with the Elf off and the card on USB, GPIO 0
kept clocking the unpowered U6, feeding the Elf's 5 V rail through its
input: 600k /CLEAR and 1.18M host-power blips, 32,496 host-offs (0 once the
Elf was on). Fix: CLKOUT only while the card senses host +5 V (GPIO 10).
**Possible experiment on the stripboard, tabled 2026-12-07 (user) until
the current build is tested:** pull A16 (check whether it is socketed: if
not, it's a board mod; with it out the Elf won't run without the card); a
flying wire to CLOCK (bus pin 6 is past the corner cut-out: an empty
slot's pin 6 or A16's socket pin 5); U6's spare gate as the 5 V driver
(3A-3C from GPIO 11, 3Y to the wire; inverting, which doesn't matter; a
74HCT27 meets the 3.3 V input level, the fitted 74HC27 only typically);
PWM on GPIO 11 (126 MHz / 70 = 1.800 MHz, 0.6 % above the Elf's 1.7898;
the 1802ACE is rated to 3.2 MHz at 5 V); header P grows to 3 × 13. Not a
fit: the TXB0108 breakout (its 4 kΩ hold fights R30). It would prove the
idea and the speed range, not exact frequencies or the PCB circuit.

### Q-14 · Host bus timing above 6.4 MHz (GitHub #2)
#2 proposes guaranteeing back-to-back accesses for a 12 MHz 1802 (1.33 us
apart, TPB 83 ns wide). Reviewed on #2: TPB capture is easy for the PIO; the
hard parts are having each `INP` byte in the PIO FIFO within 200 ns of N
(after a select, about 330 cycles at 252 MHz to fetch the register's value;
after each `VDATA` read, a PSRAM prefetch in the same time) and sharing PSRAM
bandwidth between host writes, rendering and the blitter. Above 6.4 MHz the
1802 is overclocked, so no data sheet covers it.
**Recommendation (pending the other agent's reply):** state timing per 1802
machine cycle; guarantee 6.4 MHz; let each card report the host clock it has
been verified at (read-only register or CAPS field). Measure on the bring-up
board with a fast 1802 or a bus generator.
**Action:** settle with Q-04 and Q-13 in SPEC v0.3; measure when hardware exists.
**2026-12-27 (user): where 6.4 MHz came from.** The target in the
first spec (v0.1, acbcf49, 2026-12-02, written from cosmac-color-life's
video plans) does not record how it was chosen. LIFE-4 there planned on
an 8 MHz clock, which others have overclocked 1802s to, using Herb
Johnson's pages (retrotechnology.com/memship/1802_speed_tests.html and
1802ACT_tests.html). They report Harris CDP1802ACEs at 8-10 MHz at
4.5 V and some at 12 MHz at 5.0 V (Membership Card), Ian May's 18 chips
at 6.7-8.9 MHz reliable at 5 V (EElf, on-chip oscillator), and an 1806
to ~14.7 MHz at 5 V. The user's reading: 6.4 MHz was probably picked
from that data as a clock an average 1802 is likely to reach at the
normal 5 V, short of the plan's 8 MHz; it sits just under the slowest of
Ian May's chips, which fits. It is above the data sheets' 5 V ratings
(SPEC §4.7: 1802A 3.2 MHz, 1802BC 5 MHz); the number the spec
guarantees is open (Q-28).
**2026-12-27 (user):** wants to find how fast the Elf's 1802 actually runs before it fails (the card's CLKOUT steps it; LIFE-4 and OUT 2 ran clean at 6.46 MHz, the top step so far, on a 1802ACE rated 3.2 MHz at 5 V). Separate from what the card guarantees (Q-28).

## ⚪ Minor

### Q-08 · FPGA boards on hand
The user may have FPGA boards; not identified. Relevant only for a second
implementation.

### Q-09 · Project page
A GitHub Pages site with the spec, the reference model running in the browser
and firmware downloads, once the card works (user, 2026-12-03).
**2026-12-03 progress:** the browser emulator exists (user asked for it
ahead of the site): `web/index.html` + `model/`, built by `make site`, with an
Elf front panel (switches INP 4, hex display OUT 4, IN on EF4, Q), the
conformance programs and two demos. Published privately as the claude.ai
artifact "COSMAC VDP emulator"
(https://claude.ai/artifact/LxP89XkP7qy7cNzUTzU64T). The Pages site itself
(spec, firmware downloads) still waits for working hardware; `dist/` is
ready to be its emulator section.
**Decided 2026-12-03 (user):** the emulator goes live now on GitHub Pages
(source: GitHub Actions), at https://jhitesma.github.io/cosmac-vdp/, deployed
by `.github/workflows/pages.yml` on every push to main after `make test`.
The fuller site (spec, firmware downloads) still comes with hardware.
