# COSMAC VDP bus card for the AVI Elf II

Stage 2 of bring-up connects the card to a real 1802. Stage 1
(`BRINGUP.md`) only puts a picture on a monitor. This document covers the
bus interface: level shifting, port decoding, the Elf II-specific `X23`
output, and how to reach the Elf II's bus without a card-edge connector.
The design is built on perfboard first. A PCB with edge fingers comes later
(see the end).

![Bus card netlist](buscard.svg)

Parts: `BOM.md` and `bom-tht.csv` (upload it to DigiKey or Mouser).
To build it, work from `checklist.html`: every placement, rail link and wire
of the whole perfboard (stage 1 included), in build order, to tick off.
It is generated from both netlists, so it always matches them. **Built on two
boards** (the plan now): the module stays on the stage 1 perfboard with a
header (P) below it, the chips go on a 41 × 34 stripboard, and jumper wires
join the two. `bus.html`
([live](https://jhitesma.github.io/cosmac-vdp/bringup/bus.html)) is the
step-by-step guide: the perfboard wires (inner ring first), every track
cut, link and part of the stripboard, and the jumpers, generated and
checked against this netlist by `busguide.py`. The stripboard is also the
slot card: its strips' ends are edge fingers on the slot's even contacts
(Q-20), which carry every signal the card uses, so there is no harness;
+5 V and GND come in on two jumper wires to DM2. `checklist.html` is the
older single-perfboard plan.

`buscard.svg` is generated from `buscard.py`, which also checks the design.
`make test` fails if any net has fewer than two pins, if a module GPIO
disagrees with `firmware/src/pins.h`, or if an Elf II bus pin disagrees with
the AVI schematic.

## Building it

**Easier: the bring-up PCB.** The same circuit, stage 1 included, on a
2-layer through-hole board you can order for a few dollars or etch at home:
[`pcb/README.md`](pcb/README.md). Stage 1 on perfboard showed how hard the
module's two rings of pins are to wire by hand. The perfboard notes below
still apply if you build it that way.

The Core2350B is 25.4 mm square, with an outer and an inner ring of pins,
all on a 2.54 mm grid (Waveshare's dimension drawing). It can't straddle a
breadboard, but it fits perfboard directly. Solder female header strips into
the perfboard in the module's pin pattern, and plug the module in on its own
male pins, so it stays removable. Stage 1's parts (USB breakout J6, buttons SW1/SW2,
HDMI breakout J2, R1–R8) go on the same perfboard. Keep the HDMI wires under
10 cm, so put the module near the HDMI breakout.

### Reaching the Elf II bus: headers DM2–DM4

The expansion slots stay empty for their real connectors. Bring-up taps the
bus at **DM1–DM4** instead, the main board's 2 × 8 headers (0.1 in),
which the schematic marks "optional for use with display adapters or VIP
keyboard". DM2–DM4 carry everything the card needs on ports 2 and 3. If
they aren't populated yet, fit ordinary 2 × 8 headers; that is what they are
for, and the VIP Keyboard plugs onto them later.

| Signal | J1 pin | Elf II header pin |
|---|---|---|
| +5 V | 2 | DM2-2 and DM2-4 (two wires) |
| GND | 1, 19 | DM2-6 and DM2-8 |
| D0 | 3 | DM2-15 |
| D1 | 4 | DM2-13 |
| D2 | 5 | DM2-11 |
| D3 | 6 | DM2-9 |
| D4 | 7 | DM2-7 |
| D5 | 8 | DM2-5 |
| D6 | 9 | DM2-3 |
| D7 | 10 | DM2-1 |
| N0 | 11 | DM3-1 |
| N1 | 12 | DM3-3 |
| N2 | 13 | DM3-5 |
| MRD | 14 | DM4-8 |
| TPB | 15 | DM4-4 |
| /CLEAR | 16 | DM4-10 (`RUN`, the 1802's CLEAR) |
| /FLAG | 18 | DM3-6 (EF2) |

**With keys soldered to the main board** (no raised keypad, so no VIP
Keyboard either), the DM footprints have nothing else to do, and they may sit
among the keys. If a 2 × 8 header won't fit on top, either:

- fit the headers **from the underside**, pins pointing down, and solder
  the short pins on the top side (only the pads need reaching, not room for a
  connector); or
- make a **pigtail**: solder 19 thin wires straight into the DM holes and
  end them in a 2 × 10 IDC socket wired in J1 order (the table above). Then
  one ribbon cable runs from the Elf II to the card's J1, and the wiring is
  done once.

That is 19 wires. Pin 1 of each header is marked on the main board's
silkscreen; check it before plugging in. Keep the wires under about 20 cm.
At 1.79 MHz with 220 Ω on the card's outputs, Dupont wires are fine.

Two signals are missing, and bring-up does without them:

- **INT** is only on the slots. The card's /INT stays unconnected (JP1
  off). Programs poll `STATUS`/`IRQ_STATUS` instead; the OUT 2 demo already
  does.
- **X23** is only on the slots, so the card runs on ports 2 and 3 (SW3 = 2)
  with main-board J4 left on N2. Ports 6 and 7 wait for the PCB, or for one
  of your expansion cards, which drive X23 themselves.

### Spring contacts in a slot, if you want the full bus

The test-fixture form of an "inverted pogo pin" is a bed of nails: pogo
pins with a pointed (cone or spear) tip, pressed into the plated holes so
the tip seats on the hole's rim. This holds nothing in the hole and leaves
the slot undamaged. No common off-the-shelf part expands inside a 1 mm
hole the way a cleco does (none found so far).

A fixture for one slot: perfboard, with pogo pins of about 1 mm barrel
diameter (the common P75 size) soldered in two rows 0.2 in apart, matching
the slot (2 × 43 holes, 0.1 in pitch, rows 0.2 in apart, 1.0 mm drills,
measured from the AVI main board's drill file). Fit only the ~21 positions
`ELF` lists in `buscard.svg`. Two unsoldered header pins in unused slot
holes locate it, and something has to hold it down against the springs: a
clamp, or screws to the board's mounting holes through standoffs. It works,
but it is fiddlier than the DM headers. Only take this route if you need INT
or X23 before the PCB exists.

### The program loader

The RP2350 is also a
[cosmac-loader](https://github.com/jhitesma/cosmac-loader) bridge (SPEC
§3.4), so the Elf II can be loaded from the PC while the card is fitted,
over the module's own USB. The firmware presents two USB serial ports: the
first is the console, the second speaks cosmac-loader's protocol, so
`cosmac-load` works unchanged. The loader's default lines won't do, because
the card's /FLAG is on /EF2 and the demos test it with `B2`. So GPIO 40
(clock) drives **/EF3** and GPIO 41 (data) drives **/EF1**, which is free
while the 1861 is out, through U5's spare open-drain gates and jumpers JP7
and JP8. Q comes back through U3's spare channel to GPIO 42. The Elf II
already pulls the EF lines up (RN3, 22 kΩ). For DMA loading (SPEC §3.4,
Q-19; firmware still to come), GPIO 43 drives **/DMA_IN** through U5's
last gate and JP9. J7, a 1 × 5 header, carries these lines and GND to the
harness:

| Signal | J7 pin | Elf II pin |
|---|---|---|
| /EF3 (loader clock) | 1 | DM3-4 |
| Q | 2 | DM2-16 |
| /EF1 (loader data) | 3 | DM3-8 |
| GND | 4 | (shared with J1) |
| /DMA_IN (DMA loading) | 5 | bus pin 12 of an empty slot, or RN1's DMA_IN pin: not on the DM headers |

```
bin/cosmac-load keyin --host avi-elf-ii --clock-ef 3 --data-ef 1
bin/cosmac-load send  --host avi-elf-ii --clock-ef 3 --data-ef 1 --port /dev/ttyACM1 program.hex
```

On Linux the second port is usually `/dev/ttyACM1` (the console is
`ttyACM0`); on Windows, the higher-numbered COM port of the pair; on macOS,
the `usbmodem` name ending in 3. The bootstrap's `B`/`BN` instructions
follow the EF numbers, so key in the bootstrap that `keyin` prints with
these options, not the default one. JP7 and JP8 come off if something else
on the Elf II needs EF1 or EF3.

## How it works

| Block | Part | Why |
|---|---|---|
| Data in | U2 74LVC245A at 3.3 V, B→A, always on | 5 V-tolerant inputs (SN74LVC245A data sheet). The RP2350's GPIO aren't 5 V-tolerant when unpowered. |
| Control in | U3 74LVC245A: N0–N2, MRD, TPB, /CLEAR | Same reason. B7/B8 are grounded. |
| Data out | U4 74AHCT245 at 5 V, A→B, enabled only on the card's INP cycles | TTL-level inputs take 3.3 V and drive a full 5 V CMOS high, which the 1802 needs (SN74AHCT245 data sheet). R11–R18 (220 Ω) limit the current if a firmware bug ever drives the bus at the same time as something else. |
| Open-drain outputs | U5 74LVC06A at 3.3 V: U4's /OE, /INT, /FLAG | Inverting, with open-drain outputs that tolerate 5 V (SN74LVC06A data sheet). Each output is active only while its GPIO is high, so the RP2350 in reset (inputs, pull-downs) or in BOOTSEL leaves the bus alone: R19 holds U4 off, and /INT and /FLAG float to the host's pull-ups. |
| X23 | U6 74HC27, D3, JP6 | Port 4 fully decoded (N2·/N1·/N0), wire-ORed through a diode as the SD Card and Hyperboard do. Pure logic, so the keypad and display work even with no firmware running. Fit JP6 only with no other card in the system (the ELF 2K card drives X23 from a gate output). |
| Port select | SW3, three switches on GPIO 36–38 | P = 1–6 (SPEC §3.2). A closed switch is a 1 bit, S1 = bit 0. |
| Power | D2 1N5817 from bus +5 V, D1 1N5817 from USB | The module's VBUS pin is its only 5 V input. The two diodes let USB stay plugged in for loading firmware without feeding the Elf II's 5 V rail. U4, U6 and the pull-ups run straight from bus +5 V. |

The GPIO map is in `firmware/src/pins.h`, with the reasoning behind it. All
bus signals are in GPIO 0–31, so one PIO block sees every one of them, and a
single 12-bit read from GPIO 20 samples D0–D7, N0–N2 and MRD together. The
card never drives the bus except during an `INP` from its own ports. The
firmware raises DOE only then, and drops it when N returns to 0 (SPEC §3.2).

## Jumpers for the Elf II

| Jumper | Setting | Why |
|---|---|---|
| JP1, JP2 | JP2 on; JP1 on only when /INT is wired (slot or PCB) | /INT and /FLAG reach the bus |
| JP3, JP4 | Off | The Elf II already pulls INT and EF2 up (22 kΩ, RN1/RN3) |
| JP5 | Your choice | On: the card resets whenever the Elf is in RESET or LOAD. Off: the picture survives a host reset. |
| JP6 | On only with no other expansion card | Drives X23 |
| JP7, JP8 | On | The loader's clock on /EF3 and data on /EF1 |
| JP9 | Off until DMA loading is tried | /DMA_IN |
| SW3 | 2 for first tests; 6 for normal use | See below |

Main board: remove the 1861 (it answers every odd port).

- **Ports 2 and 3 (SW3 = 2):** leave main-board J4 on N2 and JP6 off. This is
  the fewest changes, the only setting the DM harness supports, and the
  demos and conformance programs already use ports 2 and 3.
- **Ports 6 and 7 (SW3 = 6):** move J4 to X23 and fit JP6 (or let your
  Hyperboard, SD Card or ELF 2K card drive X23). This one setting then works
  with all three cards (SPEC §3.3, "AVI Elf II"). Programs need their
  `DATA`/`CTRL` equates set to 6 and 7.

## Bring-up steps

1. **Stage 1 first.** The test pattern works from USB power alone.
2. **Plug in with the Elf II off,** fit the 1861 change and the jumpers
   above, then power the Elf on, with the module running the stage-1
   firmware (it leaves the bus pins alone). Check: U4 pin 19 is about 5 V; EF2
   (DM3-6) is high; the card doesn't load the Elf. Toggle
   in a short program that copies the switches to the display with
   `INP 4`/`OUT 4`, and run it: it must behave exactly as without the card.
   With a slot connection (later), JP6 fitted and J4 on X23, it must still
   work: that tests U6.
3. **Bus-monitor firmware** (not written yet): a PIO program that logs each
   `OUT`/`INP` cycle (N, MRD, data) over USB serial. Run `OUT 2`/`OUT 3`
   loops on the Elf, check the log, then answer `INP 3` with a fixed byte.
4. **The card firmware**, then the conformance programs and the OUT 2 demo
   from cosmac-loader (Q-11).

## The PCB, later

Card geometry from the AVI ELF II prototyping card's Gerbers
(`gerbers/AVIELF2Prototyping`):

- board 177.80 × 118.11 mm (7.00 × 4.65 in);
- edge tab 111.51 mm wide and 9.02 mm deep, starting 33.40 mm from the
  board's left edge;
- 43 fingers per side on a 2.54 mm pitch, the first centred 2.41 mm in from
  the tab's left end.

Assume a 1.6 mm board; that and which face carries the odd pins are still
to check. The PCB is this netlist plus the HDMI connector and the module
footprint, in KiCad (in the dev container).
