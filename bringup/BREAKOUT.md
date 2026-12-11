# Interim: the loader and Q terminal through a TXB0108 breakout

**Correction 2026-12-10:** the chip marked **YF08E** is a **TXS0108E**,
not a TXB0108 (TI's package addenda: TXB0108 PW is marked YE08,
TXS0108E PW YF08E; the seller's listing agrees). The TXS0108E is a pass
transistor with smart pull-ups on both sides (4 kΩ while high, 40 kΩ
while low; off when OE is low), meant for open-drain lines like the EF
inputs. Where this page says TXB0108, read the breakout. **Screen every
board before wiring it:** three of the user's first four were dead (no
pull-ups, nothing passed, with VCCA, VCCB and OE right on the chip's
legs). Test: VA to 3V, VB to the module's VB pad, GND, OE to VA, nothing
else; A1-A3 must read 3.3 V and B1-B3 5 V on the scope, and grounding
An must pull Bn low and grounding Bn pull An low.

Until the stripboard's parts arrive, a WCMCU-0108 breakout (TI TXS0108E,
marked YF08E: 8 channels, auto-direction, 1.4-3.6 V on A, 1.65-5.5 V on B)
can carry the three loader lines between the stage 1 perfboard and the
Elf II. That is enough to test the RP2350 loader on the real Elf and the
Q terminal (`web/examples/qterm.asm`): the Elf printing text on HDMI. It
can't carry the data bus (13 lines), so not the card itself.

Firmware: **`build/fw/cosmac_vdp_txb.uf2`** (`make fw` builds both). It
differs from `cosmac_vdp.uf2` only in the loader pins: inverted (the TXB0108
doesn't invert, the 74LVC06A does) and the breakout's OE on GPIO 11. It is
the whole card's firmware: with no bus card, GPIO 10 (host power) reads 0,
so the bus side stays off and the screen shows the card's power-on text
screen.

## Wiring

GPIO numbers are the stripboard v2 map (`firmware/src/pins.h`), so the
module pads used here are the ones header P will use later.

| Breakout | To | Signal |
|---|---|---|
| VA (VCCA) | module **3V** pad | +3.3 V |
| VB (VCCB) | Elf II **+5 V** (slot pin 2 or 4, or DM2 pin 2) | +5 V |
| GND | module **G** pad and Elf II GND (slot pin 80 or 82) | ground, both sides |
| OE | module pad **11** | enable, driven by the firmware |
| A1 | module pad **4** | loader clock |
| B1 | slot pin **74** (/EF3) | |
| A2 | module pad **5** | loader data |
| B2 | slot pin **66** (/EF1) | |
| A3 | module pad **6** | Q in (loader and Q terminal) |
| B3 | slot pin **18** (Q) | |

Leave A4-A8/B4-B8 unconnected. Keep the wires short, under about 15 cm:
the TXB0108's one-shot edge boosters dislike long, loaded lines.

**Remove the CDP1861 first** (Elf II off). Its EFX output drives /EF1,
the loader's data line, every frame whether or not the display is on, so
with it fitted every load fails: the PC sends the whole file, the
bootstrap stays at 0000 and Q never comes on ("Q stayed off").

Before wiring OE:
- **OE has no pull-up on the WCMCU-0108** (checked 2026-12-07: the board
  carries only the chip and two decoupling capacitors). So until the
  firmware drives GPIO 11, OE is held low by the RP2350's reset-default pad
  pull-down and the breakout stays in high impedance: the Elf sees nothing
  during the module's boot. (A breakout with its own OE pull-up to VA would
  enable early and drive the EF lines low for a few milliseconds, harmless
  only with the Elf in RESET.)
- VA must not exceed VB: power the Elf before, or with, the module. With
  either supply off, the TXB0108 puts all outputs in high impedance (TI
  data sheet, "VCC isolation"), so neither side back-feeds the other.

The Elf's 22 kΩ pull-ups on EF1 and EF3 load the TXB0108's outputs (TI
asks for pull-ups above about 50 kΩ): low is then about 0.8 V, inside the
1802's 1.5 V input low limit, but with less margin than the 74LVC06A
gives. The card's /FLAG (EF2) isn't wired here, so nothing else uses
those lines.

## Tests

1. **Loader:** `cosmac-load keyin --host avi-elf-ii --clock-ef 3 --data-ef 1`
   prints the bootstrap; key it in, then
   `cosmac-load send --host avi-elf-ii --clock-ef 3 --data-ef 1 --port /dev/ttyACM1 build/qterm.hex`
   (`make demo` writes it).
2. **Q terminal:** run the program. Lines of
   `COSMAC ELF II ON Q, LINE nn` scroll on HDMI (the first character
   clears the power-on banner; the text goes into the card's own text
   layer), on the first USB serial
   port (`/dev/ttyACM0`), and the line number counts on the hex display.
   1200 baud, 8N1, LSB first; Q on = start and 0 bits. One bit is 93
   instructions at 1.79 MHz (`qterm.asm`); the decoder tolerates about
   ±3 %.
3. **Tektronix 4014 graphics** (SPEC §3.5): send `build/tekdemo.hex`
   the same way and run it. The screen turns black and the Elf draws a
   green curve-stitched star, line by line (about 6 s at 1200 baud), with
   a title and a caption; then it clears and draws it again. The console
   prints `[Tektronix 4014 graphics]`. `firmware/test/tek_test.c` runs the
   same program on the reference CPU and renders the frame the card should
   show (`build/tek.ppm` after `make test`). The bytes are xterm's too: a
   serial adapter on Q into `xterm -tn tek4014` draws the same star.
4. **ReGIS graphics at 4800 baud** (SPEC §3.5): send `build/regisdemo.hex`
   and run it. The card finds the faster speed by itself. A VT340-style
   picture draws in about a second: a title, concentric circles whose
   radii the 1802 computes and sends in decimal, a filled triangle, a
   curve, a row of flowers from one macrograph; then the Elf leaves ReGIS
   and prints a line of text over the picture. The console prints
   `[ReGIS graphics, 4800 baud]`. `make test` renders the same frame
   (`build/regis_m/regisdemo.ppm`). If 4800 is unreliable on the real
   wiring, set `N = 11` (2400) or `N = 26` (1200) in `regisdemo.asm`: the
   card follows.
