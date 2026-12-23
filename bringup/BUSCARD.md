# COSMAC VDP bus card for the AVI Elf II

Stage 2 of bring-up connects the card to a real 1802. Stage 1
(`BRINGUP.md`) only puts a picture on a monitor. This document covers the
bus interface: level shifting, port decoding, the Elf II-specific `X23`
output, and how the stripboard build reaches the Elf II's bus: it is a slot
card itself. A PCB comes later (see the end).

![Bus card netlist](buscard.svg)

Parts: `BOM.md` and `bom-strip.csv` (upload it to DigiKey or Mouser).
**Built on two boards:** the module stays on the stage 1 perfboard with a
header (P) below it, the chips go on a 41 × 34 stripboard, and jumper wires
join the two. `bus.html`
([live](https://jhitesma.github.io/cosmac-vdp/bringup/bus.html)) is the
step-by-step guide: the perfboard wires (module bottom row first, working up), every track
cut, link and part of the stripboard, and the jumpers, generated and
checked against this netlist by `busguide.py`. The stripboard is also the
slot card: its strips' ends are edge fingers on the slot's even contacts
(Q-20), which carry every signal the card uses, so there is no harness;
+5 V and GND come in on two jumper wires from another slot's pins 2
and 80 (one fitted with pin headers: the DM headers may be taken, as by
a matrix board). The parts were ordered
for the design tagged `stage2-strip-v1`; the current design ("v2") adds
pull-down resistors and host-power sense and moves the GPIO (Q-15), with
no new chips. `checklist.html` is the older single-perfboard plan, wired
to the DM headers (below).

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

### Reaching the Elf II bus: the stripboard is the slot card

The stripboard's strips run to its bottom edge, and with the copper facing
the slot's even contacts (to the right, seen from the front of the Elf II)
strips 3-39 meet even pins 8-80 (Q-20). The even row carries every signal
the card uses: D0-D7, N0-N2, /MRD, TPB, RUN (/CLEAR), Q, /INT, /EF1-/EF3,
/DMA_IN and GND, so there is no harness and /INT is connected. Every finger
the card doesn't use is cut at hole row 31, and hole rows 32-34 stay bare.
Two things are out of reach: +5 V (pins 2 and 4, past the corner cut-outs)
comes in on two jumper wires from the PWR header to another slot's
pins 2 (+5 V) and 80 (GND), checked with a meter first (`bustest.html`), and **X23** (pin
23, odd side) needs a flying wire from J5 if the card is to drive it (ports
6/7). Before cutting anything, `bus.html`'s first steps check the board's
orientation with a meter, both ends and both faces. Leave the main board's
J+8V and J−8V open.

### Older plan: headers DM2–DM4

`checklist.html` (the single-perfboard build) reaches the bus through the
main board's DM2-DM4 headers instead. Kept for reference:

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

### The program loader

The RP2350 is also a
[cosmac-loader](https://github.com/jhitesma/cosmac-loader) bridge (SPEC
§3.4), so the Elf II can be loaded from the PC while the card is fitted,
over the module's own USB. The firmware presents two USB serial ports: the
first is the console, the second speaks cosmac-loader's protocol, so
`cosmac-load` works unchanged. The loader's default lines won't do, because
the card's /FLAG is on /EF2 and the demos test it with `B2`. So GPIO 4
(clock) drives **/EF3** and GPIO 5 (data) drives **/EF1**, which is free
while the 1861 is out, through U5's spare open-drain gates and jumpers JP7
and JP8. Q comes back through U3's spare channel to GPIO 6. The Elf II
already pulls the EF lines up (RN3, 22 kΩ). For DMA loading (SPEC §3.4,
Q-19; the firmware does it, not yet tried on hardware), GPIO 44 drives **/DMA_IN** through U5's
last gate and JP9. On the stripboard the fingers carry all of these. In
the older DM-header plan, J7, a 1 × 5 header, carries them and GND to the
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
| Control in | U3 74LVC245A: N0–N2, MRD, TPB, /CLEAR, Q; B8 on bus +5 V | Same reason. A8 (GPIO 10) reads 1 only while the host is powered, so the firmware leaves the bus alone otherwise. R29–R32 (100 kΩ) pull N0–N2 and TPB to 0 with the card out of its slot. |
| Data out | U4 74AHCT245 at 5 V, A→B, enabled only on the card's INP cycles | TTL-level inputs take 3.3 V and drive a full 5 V CMOS high, which the 1802 needs (SN74AHCT245 data sheet). R11–R18 (220 Ω) limit the current if a firmware bug ever drives the bus at the same time as something else. |
| Open-drain outputs | U5 74LVC06A at 3.3 V: U4's /OE, /INT, /FLAG | Inverting, with open-drain outputs that tolerate 5 V (SN74LVC06A data sheet). Each output is active only while its input is high, and R23–R28 (10 kΩ) pull every input low, so the RP2350 in reset or BOOTSEL, an unplugged module or a loose jumper wire leaves the bus alone: R19 holds U4 off, and /INT, /FLAG, the loader's EF lines and /DMA_IN float to the host's pull-ups. |
| X23 | U6 74HC27, D3, JP6 | Port 4 fully decoded (N2·/N1·/N0), wire-ORed through a diode as the SD Card and Hyperboard do. Pure logic, so the keypad and display work even with no firmware running. Fit JP6 only with no other card in the system (the ELF 2K card drives X23 from a gate output). |
| Port select | SW3, three switches on GPIO 7–9 | P = 1–6 (SPEC §3.2). A closed switch is a 1 bit, S1 = bit 0. |
| Power | D2 1N5817 from bus +5 V, D1 1N5817 from USB | The module's VBUS pin is its only 5 V input. The two diodes let USB stay plugged in for loading firmware without feeding the Elf II's 5 V rail. U4, U6 and the pull-ups run straight from bus +5 V. |

The GPIO map is in `firmware/src/pins.h`, with the reasoning behind it.
Every bus line, /DMA_IN and /CLEAR included, is in GPIO 20–46, so one PIO
block (base 16) sees them all; the slow lines (/INT, /FLAG, the loader, the
port switch, power sense) are on GPIO 2–10. GPIO 45, 46 and 11 are kept
for memory on the card (Q-21, shelved; GPIO 11 is the interim breakout's
OE until then, and GPIO 45 a scope probe of the bus service); GPIO 39 is
the status LED. The card never drives the bus
except during an `INP` from its own ports. The
firmware raises DOE only then, and drops it when N returns to 0 (SPEC §3.2).

## Jumpers for the Elf II

| Jumper | Setting | Why |
|---|---|---|
| JP1, JP2 | On (with the DM harness, JP1 off: no /INT there) | /INT and /FLAG reach the bus |
| JP3, JP4 | Off | The Elf II already pulls INT and EF2 up (22 kΩ, RN1/RN3) |
| JP5 | Your choice | On: the card resets whenever the Elf is in RESET or LOAD. Off: the picture survives a host reset. |
| JP6 | On only with no other expansion card | Drives X23 |
| JP7, JP8 | On | The loader's clock on /EF3 and data on /EF1 |
| JP9 | Off until DMA loading is tried | /DMA_IN |
| SW3 | 2 for first tests; 6 for normal use | See below |

Main board: remove the 1861. It answers every odd port, the card's port 3
included, and its EFX output drives /EF1, the loader's data line, every
frame.

- **Ports 2 and 3 (SW3 = 2):** leave main-board J4 on N2 and JP6 off. This is
  the fewest changes, the only setting the DM harness supports, and the
  demos and conformance programs already use ports 2 and 3.
- **Ports 6 and 7 (SW3 = 6):** move J4 to X23 and fit JP6 (or let your
  Hyperboard, SD Card or ELF 2K card drive X23). This one setting then works
  with all three cards (SPEC §3.3, "AVI Elf II"). Programs need their
  `DATA`/`CTRL` equates set to 6 and 7.

## Bring-up steps

The firmware is complete (`build/fw/cosmac_vdp.uf2`, F1-F4 in Q-11): the
card, the bus, both loaders. Its console is the module's first USB serial
port (USB only; there is no UART console since 2026-12-22, Q-27): `h` help, `s` status (with a check of every
`INP P` answer against the byte on the bus at TPB), `m` bus monitor, `d`
INP answers on/off, `r` reset the card's registers, `p` the power-on state
without a power cycle (VRAM cleared; an Elf reset keeps VRAM, SPEC §5),
`c` clear the counters; and two bus settings to compare against the
first firmware (Q-15): `z` when DOUT is zeroed after an INP, `f` the
100 us filter on /CLEAR and host power. (An INP is known by its opcode,
read at its fetch, and answered ~40 ns after N: Q-28. The old `w`, a
1300 or 80 ns wait on N and /MRD, is gone.)
`tools/console-log.ps1 NAME` records the console to `build/console/`
(typing keys at the start and end, `m` by default) for when the monitor
scrolls too fast to copy.
To load the module without a BOOTSEL button, open either of its serial
ports at 1200 baud (PowerShell: `$p = New-Object System.IO.Ports.SerialPort
COM6,1200; $p.Open(); $p.Close()`) and copy the .uf2 to the drive.

0. **Before power** (bus.html lists these too; `bustest.html`
   ([live](https://jhitesma.github.io/cosmac-vdp/bringup/bustest.html)) is
   the full meter and voltage test of the stripboard with its chips out,
   generated from the layout by `bustest.py`): the interim breakout's
   wires off module pads 4, 5, 6 and 11, and **`cosmac_vdp.uf2`** flashed,
   not `cosmac_vdp_txb.uf2` (that build inverts the loader pins, which
   would hold /EF3 and /EF1 low through the 74LVC06A). D1 fitted on the
   perfboard. Chips out: no short from +5V_BUS or +3V3 to GND; then with
   the Elf on, each socket's VCC reads 5 V (U4, U6) or 3.3 V (U2, U3, U5).
   Each chip's pin 1 as bus.html rings it: U2-U5 notch right, U6 left.
1. **Stage 1 first.** From USB power alone the monitor shows the card's
   power-on screen (SPEC §5): an 80 × 30 blue text screen with
   `COSMAC VDP v0.2  256K` at the top. `s` shows 60 frames a second's
   worth of lines sent and none late.
2. **Plug in with the Elf II off,** fit the 1861 change and the jumpers
   above, then power the Elf on. The firmware starts with INP answers on;
   on a first bring-up type `d` in the console before powering the Elf, so
   it never drives D0-D7 until step 4 (and `d` again there). Check: U4 pin 19 is about 5 V;
   EF2 (slot pin 70) is high; `s` says host on (off with the Elf off); the
   card doesn't load the Elf. Toggle in a short program that copies the
   switches to the display with `INP 4`/`OUT 4`, and run it: it must
   behave exactly as without the card. With the J5 flying wire to slot pin
   23, JP6 fitted and J4 on X23, it must still work: that tests U6.
3. **The loader:** `cosmac-load keyin` and `send` (above), then a program
   from the PC.
4. **The bus monitor:** `m` prints every I/O cycle the card sees (`OUT 3
   15`, `INP 2 ..`). Run `OUT 2`/`OUT 3` loops and check the bytes. Then,
   with a scope if you have one, look at the end of an `OUT 2` cycle: /MRD
   may rise before N clears (Q-15); the card re-checks N and /MRD 80 ns
   after it first sees an input cycle (`CONFIRM_NS`, `bus.c`), so the
   overlap must be shorter than that. GPIO 45 (module pad) is high while
   the card applies cycles and stages the next INP answer: on a scope
   against TPB, its falling edge must come before the next INP's N (about
   5 µs after an `OUT` at 1.79 MHz). Then `d` turns INP answers on: an
   `INP 3` loop must read `STATUS` (0x80 in vertical blank, else 0x00 with
   the defaults), and `INP 2` after selecting register 0 must read `C`.
5. **The card:** the conformance programs, then the OUT 2 demo, from
   cosmac-loader (Q-11). `s` reports the slowest line's render time;
   "late" lines mean the renderer fell behind (a stale line showed).
6. **DMA loading** (SPEC §3.4, Q-19; proven 2026-12-20): JP9 on, M/P
   (memory protect) down, RUN down, then `tools/vdp-dmaload.py PROGRAM.hex
   --port /dev/ttyACM1 --ram-size 32` (Linux, macOS) or
   `powershell -ExecutionPolicy Bypass -File tools\vdp-dmaload.ps1
   PROGRAM.hex -Port COM7` (Windows), or the bench app's Load
   (`build/vdp-bench.exe`, `make bench-app`; also the console and reflashing), and
   RUN up when it says armed. The
   program starts at once. Check a load with `build/dmacheck.hex`
   (`make demo`): CC while it checks 0100-7FFF, then 00, or the count
   and the first wrong byte's address, found and expected bytes in turn.
   No bootstrap is keyed in.

## What this build can test

Every option discussed so far, against the stripboard v2 build:

| Option | What it needs | On this build | How to test it |
|---|---|---|---|
| DVI video | Stage 1 | Yes, working | Test pattern (done; tag `fw-f1`), then the power-on screen |
| The card on ports 2/3 | D0–D7, N0–N2, /MRD, TPB in; U4 out | Yes (fingers) | Bus monitor (`m`), then `d` and `INP 3`, then the conformance programs |
| Ports 1–6 by switch | SW3 | Yes | Change SW3; programs' port equates |
| Ports 6/7 on the Elf II (X23) | U6, D3, JP6, slot pin 23 | Yes, with a flying wire from J5 | Keypad and display still work with J4 on X23 |
| /FLAG | EF2, slot pin 70, JP2 | Yes | Programs testing `B2` |
| Interrupts | /INT, slot pin 20, JP1 | Yes | The `irq` and `lineirq` conformance programs |
| Host reset | RUN (pin 14), JP5 | Yes | Card registers after RESET, JP5 on and off |
| EF-line loader | /EF1, /EF3, Q; JP7, JP8 | Yes | `cosmac-load keyin`, `send` |
| DMA loading | /DMA_IN (pin 12), JP9; /CLEAR and TPB in the same PIO | Yes | `tools/vdp-dmaload.py` with a memory map (SPEC §3.4) |
| Host power and card-out safety | U3 B8 → GPIO 10; R23–R32 | Yes | GPIO 10 follows the Elf's power; bus reads 0 out of the slot |
| Hosts other than the Elf II (J1 cable) | J1 header | No (not on the stripboard) | Later, or on the PCB |
| Bus speed above 1.79 MHz | A faster host clock | No (the Elf II runs at 1.79 MHz) | Later |
| CLKOUT / clocking the Elf (Q-13) | A free GPIO and a 5 V buffer | No | Not in the pin map now |
| Memory on the card (Q-21) | A0–A7, TPA, /MWR, RAM_CE (pin 69) | No: fingers reachable, GPIO kept, 2 chips more | Shelved |
| The assembled card's own parts (Q-17) | Chip-down RP2350, flash, PSRAM, USB-C, HDMI, real fingers | No | The PCB itself |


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
