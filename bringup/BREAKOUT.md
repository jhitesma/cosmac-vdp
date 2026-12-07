# Interim: the loader and Q terminal through a TXB0108 breakout

Until the stripboard's parts arrive, a WCMCU-0108 breakout (TI TXB0108,
marked YF08E: 8 channels, auto-direction, 1.2-3.6 V on A, 1.65-5.5 V on B)
can carry the three loader lines between the stage 1 perfboard and the
Elf II. That is enough to test the RP2350 loader on the real Elf and the
Q terminal (`web/examples/qterm.asm`): the Elf printing text on HDMI. It
can't carry the data bus (13 lines), so not the card itself.

Firmware: **`build/fw/cosmac_vdp_txb.uf2`** (`make fw` builds both). It
differs from `cosmac_vdp.uf2` only in the loader pins: inverted (the TXB0108
doesn't invert, the 74LVC06A does) and the breakout's OE on GPIO 11.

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

Check on your breakout before wiring OE:
- **Is OE pulled up on the board?** If it has its own resistor to VA, the
  RP2350's weak pull-down can't hold it low at power-up, and the EF lines
  are driven low for the few milliseconds before the firmware runs (the
  pins start low, which the inverted firmware reads as asserted). Harmless
  if the Elf is in RESET when the module powers up; otherwise remove or
  lift that resistor.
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
   `COSMAC ELF II ON Q, LINE nn` scroll on HDMI (the test pattern gives way
   to a blue text screen at the first character), on the first USB serial
   port (`/dev/ttyACM0`), and the line number counts on the hex display.
   1200 baud, 8N1, LSB first; Q on = start and 0 bits. One bit is 93
   instructions at 1.79 MHz (`qterm.asm`); the decoder tolerates about
   ±3 %.
