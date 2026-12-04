# COSMAC VDP bring-up on a breadboard

The first step is a picture on a monitor. The 1802 bus is stage 2
(`BUSCARD.md`). The Core2350B's inner ring of pins keeps it off a
breadboard, so build on perfboard (see `BUSCARD.md`, "Building it"). This
uses a bare Waveshare **Core2350B1** (RP2350B, 2 MB PSRAM) without its USB
adapter board.

![Wiring](wiring.svg)

`wiring.svg` is generated from the netlist in `wiring.py`, which also checks
that every net has at least two pins (`make test` runs it). The Core2350B's
pins are named by their silkscreen labels. USB, BOOTSEL, RUN and SWD are on
header **P2**; GPIO 0–14 on **P1**; GPIO 15–29 on **P3**.

## Parts

| Ref | Part | Notes |
|---|---|---|
| U1 | Waveshare Core2350B1 | Any Core2350B works; B0 has no PSRAM |
| J6 | USB breakout, USB-C or micro-B | A USB-C breakout needs 5.1 kΩ pull-downs on CC1 and CC2 (most include them) |
| SW1, SW2 | Two pushbuttons | BOOTSEL and RESET (the adapter board would have had these) |
| J2 | HDMI type A breakout | Any breakout that brings out all 19 pins |
| R1–R8 | 270 Ω, 1/4 W | One per HSTX pin, at the GPIO end |
| J3 | Debug probe (optional) | A Raspberry Pi Debug Probe, or a Pico running `debugprobe` |
| J4 | 3.3 V USB-serial adapter (optional) | Second console on GPIO 0/1, 115200 baud |

## Wiring notes

- **USB:** J6's D+ and D− go straight to P2 `USBD_P` and `USBD_N`. The module
  has its own series resistors. USB here is 12 Mbit/s, so breadboard wires are
  fine.
- **Video:** GPIO 12–19 go through R1–R8 to the HDMI pins, in the Pico DVI Sock
  order used by `firmware/src/dvi.c`:

  | GPIO | Signal | HDMI pin |
  |---|---|---|
  | 12 | D0+ | 7 |
  | 13 | D0− | 9 |
  | 14 | CK+ | 10 |
  | 15 | CK− | 12 |
  | 16 | D2+ | 1 |
  | 17 | D2− | 3 |
  | 18 | D1+ | 4 |
  | 19 | D1− | 6 |

  Ground HDMI pins 2, 5, 8, 11 and 17, and connect 5 V to pin 18 (some monitors
  won't detect a source without it). Leave 13–16 and 19 open. Keep the eight
  wires short (under 10 cm) and each +/− pair together.
- **Power:** USB VBUS powers everything during bring-up. Don't connect another
  supply at the same time.

## Building and loading the firmware

From the repo root in the dev container:

```
make fw              # -> build/fw/cosmac_vdp.uf2
```

To load it, hold **BOOTSEL**, press and release **RESET**, then release
BOOTSEL. The board appears as a USB drive (`RP2350`); copy `cosmac_vdp.uf2`
to it. The board restarts and runs the firmware.

## What you should see

![Test pattern](testpattern.png)

- **On the monitor:** 640 × 480 at 60 Hz, showing:
  - eight colour bars across the top;
  - a 16 × 16 grid of all 256 colours;
  - bands of 1- and 2-pixel vertical lines;
  - red, green and blue ramps;
  - a 1-pixel white border;
  - a white box bouncing across the bars.
- **The LED** (GPIO 39) toggles once a second.
- **USB serial** (`/dev/ttyACM0`, or a COM port on Windows) prints a line once
  a second. It should report `clk_sys 126000000 Hz, 60 frames/s`.

## If it doesn't work

| Symptom | Check |
|---|---|
| No USB drive in BOOTSEL mode | D+/D− swapped; BOOTSEL must be held while RUN is released |
| "No signal" | HDMI pin 18 has 5 V; the clock pair (GPIO 14/15 to HDMI 10/12); grounds |
| Picture with sparkles or dropouts | Shorten the video wires; keep each pair together; check R1–R8 |
| Red and blue swapped | The D0 and D2 pairs are swapped (blue is lane 0, red is lane 2) |
| Colours wrong in one channel only | That lane's + and − are swapped, or one wire is open |
| Box not moving, but serial reports 60 frames/s | Firmware fault: report it |
| Serial reports fewer than 60 frames/s | The DMA interrupt is falling behind: report it |

If "no signal" persists, try another monitor or TV. Most accept DVI over
HDMI, and the 640 × 480 timing here is the standard VESA mode.
