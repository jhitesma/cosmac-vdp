# COSMAC VDP

A modern video card for CDP1802 computers: the COSMAC Elf, Elf II, 1802
Membership Card, or anything else with an 1802 and a few spare I/O ports.

- **DVI/HDMI output**, always 640 × 480 at 60 Hz, so switching modes is
  instant.
- **Resolution versus speed, chosen at run time.** Two layers, each a bitmap,
  a text screen or a tile map, scaled ×1 to ×16 horizontally and vertically,
  1 to 8 bits per pixel, from a 256-colour palette.
- **Fits the 1802.** Two I/O ports, auto-stepping video-RAM pointers, and an
  unrolled run of `OUT` instructions streams one byte every two machine
  cycles. No DMA, interrupts or wait states required.
- **Generic 20-pin header**, with an adapter per host machine.
- **Graphics with no bus at all** (experimental): the card is also a serial
  terminal on the 1802's Q line, 1200 to 9600 baud found by itself, for
  text, Tektronix 4014 vectors and ReGIS (DEC VT340 colour graphics; SPEC
  §3.5). Demos: `tekscene`, `regisscene` and `life5` (colour Life) in the emulator.

Status: **work in progress.** Spec v0.2, the reference model and emulator
are done. Stage 1 (the RP2350 module and HDMI) runs the card's whole
firmware on a real monitor, with no late lines. Through an interim
level-shifter breakout (three wires: [`bringup/BREAKOUT.md`](bringup/BREAKOUT.md)),
a real AVI Elf II loads programs over the card's USB port and draws on
it over Q: text, Tektronix 4014 and ReGIS, every Q demo including LIFE-5,
matching the emulator (December 2026;
[recordings](https://www.youtube.com/playlist?list=PLX9XPnw_PhqE)).
Stage 2, the Elf II bus card that puts the card on the 1802's ports, is
being built. Project page, emulator and build guides:
**https://jhitesma.github.io/cosmac-vdp/**

| | |
|---|---|
| [`SPEC.md`](SPEC.md) | The specification: header, ports, registers, modes |
| [`bringup/BRINGUP.md`](bringup/BRINGUP.md) | Breadboard bring-up on a Waveshare Core2350B |
| [Emulator](https://jhitesma.github.io/cosmac-vdp/emulator/) | The reference model in the browser, with demos |
| [HDMI wiring guide](https://jhitesma.github.io/cosmac-vdp/bringup/hdmi.html) | Stage 1: Core2350B to HDMI breakout, wire by wire, to tick off |
| [Bus card guide](https://jhitesma.github.io/cosmac-vdp/bringup/bus.html) | Stage 2 on a stripboard that is also the Elf II slot card |
| [`firmware/`](firmware/) | RP2350 firmware (Pico SDK): the whole card |
| [`plans/outstanding-questions.md`](plans/outstanding-questions.md) | What's open |

## Building

Open the repo in VS Code and reopen it in the dev container. It has the ARM
toolchain, Pico SDK, picotool, OpenOCD, KiCad and Claude Code.

```
make test    # host tests
make fw      # firmware -> build/fw/cosmac_vdp.uf2
make tools   # toolchain versions
```

To load the firmware, hold BOOTSEL and press RESET; the board appears as a USB
drive. Copy `cosmac_vdp.uf2` onto it.

**Windows:** `.gitattributes` keeps every file LF, which the container's shell
scripts need. A checkout made before that file existed still has CRLF files. Fix
it once, then use *Dev Containers: Rebuild Container*:

```sh
git pull
git rm -rq --cached .
git reset --hard
```

## History

The card began in [cosmac-color-life](https://github.com/jhitesma/cosmac-color-life),
Conway's Life on theoretical 1802 machines, and moved here with its history.

## Licence

MIT. See [LICENSE](LICENSE).
