# Interim: the loader and Q terminal through a TXS0108E breakout

Until the stripboard is built, a WCMCU-0108 level-shifter breakout
carries the three loader lines between the stage 1 perfboard and the
Elf II. That is enough to load programs into the real Elf through the
card's USB port, and for the Q terminal: text, Tektronix 4014 and ReGIS
graphics drawn by the 1802 on HDMI. It can't carry the data bus (13
lines), so not the card on the ports.

**Confirmed on hardware, 2026-12-11/12:** the EF-line loader loads
programs into an AVI Elf II, and every Q-terminal demo runs: `qterm`,
`tekdemo`, `tekscene`, `regisdemo`, `regisscene` and `life5` (all its
keys), drawing the same pictures as the emulator. Q at 4800 baud: 3
framing errors in 108,951 bytes. Recordings:
[YouTube playlist](https://www.youtube.com/playlist?list=PLX9XPnw_PhqE).
The bring-up story, including what went wrong, is in
`plans/outstanding-questions.md`, Q-15.

**The chip is a TI TXS0108E** (marked YF08E: 8 channels, 1.4-3.6 V on A,
1.65-5.5 V on B; TI's package addenda give YF08E for the TXS0108E and
YE08 for the TXB0108, which this page first assumed). It is a pass
transistor per channel with smart pull-ups on both sides (4 kΩ while a
line is high, 40 kΩ while it is low, off when OE is low; data sheet
SCES642L §7.3.5) and edge accelerators, meant for open-drain lines like
the EF inputs.

Firmware: **`build/fw/cosmac_vdp_txb.uf2`** (`make fw` builds both). It
differs from `cosmac_vdp.uf2` only in the loader pins: inverted (the
breakout doesn't invert, the 74LVC06A does) and the breakout's OE on GPIO
11. It is the whole card's firmware: with no bus card, GPIO 10 (host
power) reads 0, so the bus side stays off and the screen shows the
card's power-on text screen.

## Screen every board first

Three of the first four boards tried were dead: no pull-ups and nothing
passed, with VCCA, VCCB and OE right on the chip's own legs (reviews of
these boards report 2-3 bad in 6). Before wiring one in, with nothing
else connected:

1. VA to the module's **3V** pad, VB to the module's **VB** pad (USB
   5 V), GND to **G**, OE straight to VA. Plug in USB.
2. On the scope (or a meter with a high input impedance): A1-A3 read
   3.3 V and B1-B3 5 V, from the chip's own pull-ups. 0 V on an
   unconnected pin means a dead chip.
3. For channels 1-3: jumper An to GND, Bn drops to about 0 V; jumper Bn
   to GND, An drops to about 0 V.

Then wire it as below and run the slow wire test (Q-15: the loader's
`T` 60000 60000, then `D` 2 FF 00) on the bench, VB still from the
module: B1 pulses 16 times to about 0 V, B2 is low for a second, then
high. Only then move VB to the Elf (never both: that joins the USB and
Elf 5 V rails).

## Wiring

GPIO numbers are the stripboard v2 map (`firmware/src/pins.h`), so the
module pads used here are the ones header P will use later. A wire-by-wire
page to tick off exists as the private artifact "VDP breakout wiring".

| Breakout | To | Signal |
|---|---|---|
| VA (VCCA) | module **3V** pad | +3.3 V |
| VB (VCCB) | Elf II **+5 V** (slot pin 2 or 4, or DM2 pin 2) | +5 V |
| GND | module **G** pad and Elf II GND (slot pin 80 or 82) | ground, both sides |
| OE | module pad **11** | enable, driven by the firmware |
| A1 | module pad **4** | loader clock |
| B1 | slot pin **74** (/EF3, 1802 pin 22) | |
| A2 | module pad **5** | loader data |
| B2 | slot pin **66** (/EF1, 1802 pin 24) | |
| A3 | module pad **6** | Q in (loader and Q terminal) |
| B3 | slot pin **18** (Q, 1802 pin 4) | |

The slot pins are all on the even row of contacts (the right-hand row,
seen from the front of the Elf II); pin 2n is the n-th contact from the
+5 V end: 18 is the 9th, 66 the 33rd, 74 the 37th, 80 the 40th. Beep each
wire through to the 1802's own pin before powering up (the 1802's EF pins:
24 /EF1, 23 /EF2, 22 /EF3, 21 /EF4).

Leave A4-A8/B4-B8 unconnected. Keep the wires short, under about 15 cm,
and the ground solid: a loose wire on the Q path gave about one framing
error in 13 bytes until it was found.

**Remove the CDP1861 first** (Elf II off). Its EFX output drives /EF1,
the loader's data line, every frame whether or not the display is on, so
with it fitted every load fails: the PC sends the whole file, the
bootstrap stays at 0000 and Q never comes on ("Q stayed off").
cosmac-loader's own default for the Elf II stays EF2/EF3 (so the 1861 can
stay in for everyday loading); here, pass `--clock-ef 3 --data-ef 1` (on
its web page: Advanced, Clock /EF 3, Data /EF 1). Ignore the "Arduino D2
-> /EF2" wiring text it prints under the bootstrap: it is the profile's
fixed text and doesn't follow the override.

Before wiring OE:
- **OE has no pull-up on the WCMCU-0108** (checked 2026-12-07: the board
  carries only the chip and two decoupling capacitors). So until the
  firmware drives GPIO 11, OE is held low by the RP2350's reset-default pad
  pull-down and the breakout stays in high impedance: the Elf sees nothing
  during the module's boot.
- VA must not exceed VB while running. Either supply may come up first
  (TI data sheet §9); power the Elf before, or with, the module.

The Elf's 22 kΩ pull-ups on EF1 and EF3 sit in parallel with the chip's
own B-side pull-ups; driven low through the pass transistor by the
RP2350's push-pull output, the lines go well under the 1802's 1.5 V
input low limit. **Known quirk:** on 2026-12-11 the loader loaded only
with the scope probe on B1 (the clock), though it had worked the night
before: probably the edge accelerators ringing on the long clock wire,
damped by the probe's 10-15 pF. If loads fail, try 100 pF from B1 and
B2 to GND. The stripboard's 74LVC06A doesn't have the problem.

## Tests

1. **Loader:** `cosmac-load keyin --host avi-elf-ii --clock-ef 3 --data-ef 1`
   prints the bootstrap; key it in (RESET, LOAD, the bytes, RESET, RUN),
   then
   `cosmac-load send --host avi-elf-ii --clock-ef 3 --data-ef 1 --port /dev/ttyACM1 build/qterm.hex`
   (`make demo` writes it). The loader is the card's second USB serial
   port (on Windows the COM port whose hardware ID ends in MI_02; the
   console is MI_00). **If nothing loads,** key in this program at 0000,
   which shows the loader lines on the hex display (01 = EF1, 10 = EF3):
   `F8 00 B2 F8 30 A2 E2 F8 00 3C 0D F9 01 3E 11 F9 10 52 64 22 30 07`.
   It reads 00 at rest; the slow wire test above should show 01/11, then
   00/10.
2. **Q terminal:** run the program. Lines of
   `COSMAC ELF II ON Q, LINE nn` scroll on HDMI (the first character
   clears the power-on banner; the text goes into the card's own text
   layer), on the first USB serial
   port (`/dev/ttyACM0`), and the line number counts on the hex display.
   1200 baud, 8N1, LSB first; Q on = start and 0 bits. One bit is 93
   instructions at 1.79 MHz (`qterm.asm`); the decoder tolerates about
   ±3 %. The console's `s` gives the baud found, framing errors (about 0)
   and the edge ring peak.
3. **Tektronix 4014 graphics** (SPEC §3.5): send `build/tekdemo.hex`
   the same way and run it. The screen turns black and the Elf draws a
   green curve-stitched star, line by line (about 6 s at 1200 baud), with
   a title and a caption; then it clears and draws it again. The console
   prints `[Tektronix 4014 graphics]`. `firmware/test/tek_test.c` runs the
   same program on the reference CPU and renders the frame the card should
   show (`build/tek.ppm` after `make test`). The bytes are xterm's too: a
   serial adapter on Q into `xterm -tn tek4014` draws the same star.
   `build/tekscene.hex` is the longer show at 4800 baud.
4. **ReGIS graphics at 4800 baud** (SPEC §3.5): send `build/regisdemo.hex`
   and run it. The card finds the faster speed by itself. A VT340-style
   picture draws in about a second: a title, concentric circles whose
   radii the 1802 computes and sends in decimal, a filled triangle, a
   curve, a row of flowers from one macrograph; then the Elf leaves ReGIS
   and prints a line of text over the picture. The console prints
   `[ReGIS graphics, 4800 baud]`. `make test` renders the same frame
   (`build/regis_m/regisdemo.ppm`). If 4800 is unreliable on the real
   wiring, set `N = 11` (2400) or `N = 26` (1200) in `regisdemo.asm`: the
   card follows. `build/regisscene.hex` is the showpiece (its ball is
   translucent and tears by design: it is drawn live over Q).
5. **LIFE-5** (`build/life5.hex`): colour Life in ReGIS. Keys: a digit on
   the switches, then IN: 0 counter, 1 new soup, 2 background, 3 colour.
