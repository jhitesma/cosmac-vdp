# vdp-bench

The COSMAC VDP bench app: one window, one executable, nothing to install.

- **Console**: the card's first USB serial port. Click the console and type; the
  card's commands are single keys. **Capture** records everything it prints
  to `build/console/capture-*.txt` until you stop it, then shows it.
- **Quick checks**: one click sends the keys, waits until the card has
  answered and gone quiet, and opens the answer in a window with **Copy**
  (to paste into a chat). Each answer is also saved in `build/console/`.
  Status (`s`), Clear counters (`c`), Hold test (`c`, `H` five times, `s`:
  Q-27's blit rescue), PSRAM test (`M`, Elf idle), Draw costs (`k`), Power-on
  reset (`p`: clears VRAM too; Elf idle), Help (`h`), and **Keys** for any sequence (`300ms` waits, e.g. `c 500ms b s`).
- **DMA load** (SPEC §3.4): pick a `.hex` from `build/` (or Browse), the RAM
  size, fill, clock and wait, then Load; RUN up on the Elf when it says
  armed. The same steps as `tools/vdp-dmaload.py` (`src/dmaload.rs`).
- **Flash the card**: the card into BOOTSEL (its console port opened at 1200
  baud), the UF2 copied to the RP2350 drive (picotool if no drive mounts),
  then the console reconnects. The default is `build/fw/cosmac_vdp.uf2`.

The ports are found by the card's USB IDs (2E8A:0009, interfaces "COSMAC VDP
console" and "COSMAC VDP loader"); untick **Find the card** to pick them by
hand. One program at a time can hold a port: close other terminals on them
first. Settings are kept in `build/vdp-bench.json`.

## Running it

- **Windows**: double-click `build\vdp-bench.exe` (from the repo folder:
  it finds `build/` from where it sits).
- **Linux**: `build/vdp-bench`. Your user needs access to the serial
  ports (the `dialout` group on most distributions).
- **macOS**: build it there (below); the app is not signed.

## Building

`make bench-app` (in the dev container: Rust and MinGW are in it) runs the
tests and writes `build/vdp-bench.exe` (Windows, cross-compiled) and
`build/vdp-bench` (Linux). By hand, anywhere Rust is installed:
`cargo build --release` in this folder.
