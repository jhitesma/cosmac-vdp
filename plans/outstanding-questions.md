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

## 🟠 Before building hardware

### Q-02 · Bring-up untested on hardware
The firmware (`firmware/`) builds but has not run. Unconfirmed: the
Core2350B's header pin positions (wiring is by silkscreen label), the LED pin
(GPIO 39, from the SDK's board file), and the RGB332 lane order of the HSTX
TMDS encoder (if red and blue are swapped on screen, the fix is in
`firmware/src/dvi.c`, not the wiring).
**Action:** when the Core2350B1 arrives, follow `bringup/BRINGUP.md`; record
results here.

### Q-03 · Host connections for the user's three machines
Spec §3.3 lists the adapters. Still to confirm from schematics:
- Does the Membership Card's 30-pin header carry N0-N2, TPB, MRD and the data
  bus? If not, its adapter connects at the 1802 itself.
- How the AVI Elf II decodes its ports.
- Whether port 3 (N0 set) disturbs an 1861 selected by N0 alone on these hosts.
**Action:** check the schematics; update SPEC.md §3.2-3.3.

### Q-04 · Clock plan for the full firmware
Bring-up runs clk_sys at 126 MHz because clk_hstx follows clk_sys and DVI
640 × 480 needs 5 × 25.2 MHz. The full card wants a faster CPU for bus capture,
the blitter and PSRAM: for example clk_sys 252 MHz with clk_hstx divided by 2
(needs a core-voltage bump; one RP2350-PiZero project runs 252 MHz at 1.20 V).
**Action:** decide when the bus-capture firmware starts; measure PSRAM
bandwidth against the 8 bpp full-screen mode.

## 🟡 Open decisions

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
