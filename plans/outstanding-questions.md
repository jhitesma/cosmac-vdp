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

### Q-05 · Spec v0.1 review
`SPEC.md` is a draft. **Action:** user review; settle anything that changes
the register map before the reference model is built against it.

### Q-06 · JavaScript reference model and conformance tests
Next job. A model of the spec that runs 1802 test programs (assembled with
`tools/asm1802.py`) against a standalone 1802 core, renders frames, and
becomes the conformance suite the firmware must pass. The cycle-counted 1802
cores in cosmac-color-life are machine-specific; extract a standalone CPU
from one of them.

### Q-07 · v0.2 features
Sprites (0x80-0xBF), sound, keyboard input: reserved in the register map, not
designed.

## ⚪ Minor

### Q-08 · FPGA boards on hand
The user may have FPGA boards; not identified. Relevant only for a second
implementation.

### Q-09 · Project page
A GitHub Pages site with the spec, the reference model running in the browser
and firmware downloads, once the card works (user, 2026-12-03).
