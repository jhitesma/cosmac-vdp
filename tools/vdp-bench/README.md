# vdp-bench

The COSMAC VDP bench app: one window, one executable, nothing to install.

- **Console**: the card's first USB serial port. Click the console and type; the
  card's commands are single keys. **Capture** records everything it prints
  to `capture-*.txt` in the output folder until you stop it, then shows it.
- **Quick checks**: one click sends the keys, waits until the card has
  answered and gone quiet, and opens the answer in a window with **Copy**
  (to paste into a chat). Each answer is also saved in the output folder.
  Status (`s`), Clear counters (`c`), Hold test (`c`, `H` five times, `s`:
  Q-27's blit rescue), PSRAM test (`M`, Elf idle), Draw costs (`k`), Power-on
  reset (`p`: clears VRAM too; Elf idle), Help (`h`), and **Keys** for any sequence (`300ms` waits, e.g. `c 500ms b s`).
- **DMA load** (SPEC §3.4): pick a `.hex` from the programs folder (or Browse), the RAM
  size, fill, clock and wait, then Load; RUN up on the Elf when it says
  armed. The same steps as `tools/vdp-dmaload.py` (`src/dmaload.rs`).
- **Flash the card**: the card into BOOTSEL (its console port opened at 1200
  baud), the UF2 copied to the RP2350 drive (picotool if no drive mounts),
  then the console reconnects. The default is `cosmac_vdp.uf2` in the
  firmware folder.

## Folders

Three folders, set under **Folders** (Browse, Default, Open); a missing one
just means empty lists until it exists or another is chosen:

| | In the repo | Elsewhere (a release) |
|---|---|---|
| Programs (`.hex`) | `build/` | `programs/` beside the app, else the app's folder |
| Firmware (`.uf2`) | `build/fw/` | `firmware/` beside the app, else the app's folder |
| Output (answers, captures) | `build/console/` | `Documents/COSMAC VDP` |
| Settings | `build/vdp-bench.json` | `%APPDATA%\cosmac-vdp`, `~/Library/Application Support/cosmac-vdp`, `~/.config/cosmac-vdp` |

"The repo" is a folder above the app (or the working folder) holding
`SPEC.md` and `firmware/`. A release can ship the app with `programs/`
and `firmware/` beside it and need nothing else.

The ports are found by the card's USB IDs (2E8A:0009, interfaces "COSMAC VDP
console" and "COSMAC VDP loader"); untick **Find the card** to pick them by
hand. One program at a time can hold a port: close other terminals on them
first.

## Running it

- **Windows**: double-click `vdp-bench.exe` (in the repo, `build\vdp-bench.exe`).
- **Linux**: `build/vdp-bench`. Your user needs access to the serial
  ports (the `dialout` group on most distributions).
- **macOS**: build it there (below); the app is not signed.

## Building

`make bench-app` (in the dev container: Rust and MinGW are in it) runs the
tests and writes `build/vdp-bench.exe` (Windows, cross-compiled) and
`build/vdp-bench` (Linux). By hand, anywhere Rust is installed:
`cargo build --release` in this folder.
