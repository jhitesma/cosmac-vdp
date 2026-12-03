# COSMAC VDP — specification

**Version 0.1 (draft, 2026-12-02).** A modern video display processor for
CDP1802 systems: digital video out, switchable resolutions, text, tiles and
bitmaps, connected to any 1802 through a generic header. This document is
the contract; the JavaScript emulator model is the reference implementation,
and hardware implementations (RP2350 first, FPGA possibly later) conform to it.

## 1. Goals

- **General purpose.** Usable by any 1802 program, not only Life: text
  consoles, games, plotting, demos.
- **Resolution versus speed, on the fly.** The video output never changes, so
  switching modes is instant and glitch-free; software trades resolution for
  speed at run time.
- **Any 1802 system.** Connects through a 20-pin header and two I/O ports; no
  DMA, no interrupts required, no wait states, no sync rules.
- **Fits the 1802's habits.** An unrolled run of `OUT` instructions streams
  memory to video RAM at one byte per two machine cycles.

Non-goals for v0.1: sprites, sound, keyboard input (reserved for later).

## 2. Video output

| Property | Value |
|---|---|
| Timing | 640 × 480 at 59.94 Hz (25.175 MHz pixel clock), fixed |
| Output | DVI (digital, HDMI connector). Implementations may add VGA |
| Picture | A **window** (default: the whole 640 × 480) showing two layers over a backdrop; outside the window, the backdrop colour (a border) |
| Colour | 256-entry palette, 24-bit RGB entries (implementations may quantise to no less than 12 bits) |
| VRAM | At least 256 KiB, 24-bit addresses; size readable in `VRAM_SIZE` |

### 2.1 Layers and modes

Two layers, **L0** (back) and **L1** (front), each with its own type,
scale, colour depth and VRAM base. Colour index 0 of L1 can be transparent,
showing L0, then the backdrop.

| Type | Scale | Resolution at scale ×1 / ×2 / ×4 / ×8 / ×16 | Colours |
|---|---|---|---|
| Bitmap | H and V separately | 640 / 320 / 160 / 80 / 40 wide; 480 / 240 / 120 / 60 / 30 high | 1, 2, 4 or 8 bpp |
| Text | H and V separately | 80 / 40 / 20 columns; 60 or 30 rows (8 × 8 or 8 × 16 glyphs) at ×1 | Per character: foreground and background |
| Tile | H and V separately | 8 × 8 tiles; map size set by stride | 1, 2, 4 or 8 bpp |

Horizontal and vertical scales are independent, so for example 320 × 480
or 160 × 60 are both valid. A bitmap layer with 8 bpp at ×4 gives 160 × 120
"cells", each with its own colour: the shape a Life program wants.

**Memory needed for one bitmap page** (KiB):

| Resolution | 1 bpp | 2 bpp | 4 bpp | 8 bpp |
|---|---|---|---|---|
| 640 × 480 | 37.5 | 75 | 150 | 300 * |
| 320 × 240 | 9.4 | 18.8 | 37.5 | 75 |
| 160 × 120 | 2.3 | 4.7 | 9.4 | 18.8 |
| 80 × 60 | 0.6 | 1.2 | 2.3 | 4.7 |

\* Needs `VRAM_SIZE` ≥ 512 KiB; not available on a minimum 256 KiB device.

### 2.2 Pixel formats

- **Bitmap:** row-major from the layer's `BASE`, `STRIDE` bytes per row (0
  means the natural width). Pixels are packed most-significant bits first.
  For bpp < 8, the layer's `PAL_OFFSET` is added to each pixel value.
- **Text:** the map at `BASE` holds 2 bytes per character: the character code,
  then an attribute with the foreground in the low nibble and the background
  in the high nibble (palette `PAL_OFFSET` + nibble). Glyphs are 8 pixels
  wide, 1 bpp, 8 or 16 rows, at `PATTERN` + code × rows.
- **Tile:** the map at `BASE` holds 2 bytes per tile, little-endian: bits
  0–9 tile number, bit 10 horizontal flip, bit 11 vertical flip, bits 12–15
  palette bank (added as bank × 16 for 4 bpp, bank × 4 for 2 bpp). Tiles are
  8 × 8 at the layer's bpp, at `PATTERN` + tile × (8 × bpp) bytes.

## 3. Host connection

### 3.1 Header J1 (2 × 10, 0.1 in, keyed IDC)

| Pin | Signal | Dir | Pin | Signal | Dir |
|---|---|---|---|---|---|
| 1 | GND | — | 2 | +5 V | power in |
| 3 | D0 | i/o | 4 | D1 | i/o |
| 5 | D2 | i/o | 6 | D3 | i/o |
| 7 | D4 | i/o | 8 | D5 | i/o |
| 9 | D6 | i/o | 10 | D7 | i/o |
| 11 | N0 | in | 12 | N1 | in |
| 13 | N2 | in | 14 | MRD | in |
| 15 | TPB | in | 16 | /CLEAR | in |
| 17 | /INT | out, open drain | 18 | /FLAG | out, open drain |
| 19 | GND | — | 20 | CLKOUT | out, optional |

- **Levels:** inputs accept 5 V CMOS or TTL. D0–D7 are driven by the card
  only during its own `INP` cycles, at 5 V CMOS levels (the 1802 needs about
  3.5 V for a high).
- **/INT and /FLAG** are open drain, each with a jumper to disconnect it and a
  jumper for an on-card 10 kΩ pull-up. The host's adapter cable routes /FLAG
  to whichever EF input is free, and /INT to the 1802's INTERRUPT if wanted.
- **/CLEAR** (optional) resets the card's registers to their defaults with
  the host. Leave it unconnected to keep the picture through a host reset.
- **CLKOUT** (optional, off by default) can supply the host's 1802 clock from
  the card's oscillator.
- **Power:** +5 V from the header (budget 300 mA), or from the card's own USB
  connector while developing; the two never back-feed each other.

### 3.2 Ports and bus cycles

The card uses two consecutive I/O ports: **data port P** and **control port
P + 1**. P is set by switches on the card, 1 to 6; the default is **2**
(ports 2 and 3). The card itself decodes all three N lines, but many hosts
do not, so the default keeps N2 low:

- The original Popular Electronics Elf decodes its port 4 switches and
  display from N2 alone, so every port from 4 to 7 also reaches them.
- Early Membership Cards use OUT 5 or 7 (N0 with N2) for the LEDs; later
  revisions decode port 4. Either way N2 is involved.
- Port 1 is the usual CDP1861 port. Port 3 sets N0, so on a host whose 1861
  is selected by N0 alone, move the card (P = 5 or 6 where N2 is fully
  decoded) or fully decode the 1861.
- On a machine that also has a CDP1864, avoid N = 5 and 7 (N0 with N2 is
  illegal for the 1864).

The adapter for each host (cable or bus card) is listed in §3.3.

- **`OUT p`** (MRD low): the card latches D0–D7 on TPB.
- **`INP p`** (MRD high): the card drives D0–D7 from no later than 200 ns
  after N becomes valid until N returns to 0.
- **No wait states.** The 1802 cannot be held off, so every access completes
  in its own cycle. A card must accept back-to-back accesses at the fastest
  1802 rate: one per two machine cycles, 2.5 µs at a 6.4 MHz clock. Reads
  are answered from a prefetch buffer (see `VDATA`).

### 3.3 Host adapters

J1 carries raw 1802 bus signals, so each host needs an adapter that brings
out D0–D7, N0–N2, MRD, TPB, /CLEAR, an EF input and +5 V. None of these is
designed yet; the table records what is known.

| Host | Adapter | /FLAG to | Notes |
|---|---|---|---|
| Original PE Elf | Wired to the 1802 (or a 40-pin clip on its socket) | EF2 or EF3 (EF4 is the IN button; EF1 if no 1861) | Port 4 decoded by N2 alone |
| AVI Elf II reproduction | Card for the 86-pin bus | EF2 or EF3 (EF4 is IN; EF1 is the 1861) | Ports 1 and 4 in use; check its decoding |
| 1802 Membership Card | Cable to the 30-pin header, if it carries the bus; otherwise to the 1802 | EF1 or EF2 (EF3 is serial, EF4 is IN) | Header pin assignments to confirm from the schematic |

## 4. Programming model

- **Write the control port:** select a register (0–255).
- **Read the control port:** `STATUS` (below), at any time.
- **Write or read the data port:** write or read the selected register. After
  each data-port access the selection advances by one, except on the
  **stream registers** (`VDATA0`, `VDATA1`, `PAL_DATA`), which stay selected.

So one select followed by several data writes fills consecutive registers,
and one select of `VDATA0` followed by an unrolled run of `OUT P`
instructions (with X pointing at the source) copies memory to VRAM:

```
; ports 2 (data) and 3 (control); R2 is the stack, RF points at the source
        SEX  R2
        LDI  0x15      ; VDATA0
        STR  R2
        OUT  3         ; select VDATA0 (OUT sends M(R2), then R2 + 1)
        DEC  R2
        SEX  RF        ; X -> source bytes in 1802 memory
        OUT  2         ; byte 1 -> VRAM at ADDR0; RF advances
        OUT  2         ; byte 2
        ...            ; each OUT: 2 machine cycles per byte
```

### 4.1 STATUS (read the control port)

| Bit | Name | Meaning |
|---|---|---|
| 7 | VBLANK | 1 during vertical blanking |
| 6 | BUSY | Blitter running |
| 5 | IRQ | An enabled interrupt is pending |
| 4 | LINE | The raster has passed `IRQ_LINE` this frame |
| 3 | COMMIT | A commit is waiting for the next vertical blank |
| 2–0 | — | Reads 0 |

### 4.2 Register map

Registers marked **S** are shadowed: writes take effect at the start of the
next vertical blank, all together (see `CTRL`). Unlisted addresses are
reserved: reads return 0, writes are ignored.

| Addr | Name | Notes |
|---|---|---|
| 00–03 | `ID` | Read only: `C`, `V`, `D`, `P` |
| 04 | `VERSION` | Read only: major × 16 + minor (0x01 for v0.1) |
| 05 | `VRAM_SIZE` | Read only: size in 64 KiB units (4 = 256 KiB) |
| 06 | `CAPS` | Read only: bit 0 blitter, bit 1 DVI, bit 2 VGA, bit 3 sprites |
| 07 | `PORT` | Read only: the data port number P |
| 08 | `CTRL` | Bit 0 `COMMIT` (write 1: apply shadow registers at the next vertical blank; reads 1 until done). Bit 1 `AUTO` (default 1: apply them every vertical blank). Bit 2 `DISPLAY` (default 1; 0 shows the backdrop only). Bit 7 `RESET` (write 1: restore all defaults) |
| 09 | `IRQ_ENABLE` | Bit 0 vertical blank, bit 1 line match, bit 2 blitter done |
| 0A | `IRQ_STATUS` | Same bits; write 1 to clear |
| 0B–0C | `IRQ_LINE` | Raster line for the line match, 0–524 (0–479 visible) |
| 0D | `FLAG_SRC` | What drives /FLAG: 0 vertical blank (default), 1 IRQ pending, 2 blitter busy, 3 line match |
| 0E | `BACKDROP` | **S** Palette index for the border and behind both layers |
| 10–12 | `ADDR0` | VRAM pointer 0, little-endian, 24 bits |
| 13–14 | `STEP0` | Signed 16-bit step added after each `VDATA0` access (default 1) |
| 15 | `VDATA0` | Stream: read or write VRAM at `ADDR0`, then step |
| 18–1A | `ADDR1` | VRAM pointer 1 |
| 1B–1C | `STEP1` | Step for pointer 1 |
| 1D | `VDATA1` | Stream: as `VDATA0` with pointer 1 |
| 20 | `PAL_INDEX` | Palette entry for `PAL_DATA` |
| 21 | `PAL_DATA` | Stream: R, G, B; after B the index advances |
| 28–2F | `WINDOW` | **S** X, Y, W, H of the window in output pixels, 16 bits each (default 0, 0, 640, 480) |
| 30–3F | `L0` | **S** Layer 0, layout below |
| 40–4F | `L1` | **S** Layer 1, layout below |
| 60–62 | `BLT_SRC` | Blitter source address |
| 63–65 | `BLT_DST` | Blitter destination address |
| 66–67 | `BLT_W` | Width in bytes |
| 68–69 | `BLT_H` | Height in rows |
| 6A–6B | `BLT_SSTRIDE` | Source stride in bytes |
| 6C–6D | `BLT_DSTRIDE` | Destination stride in bytes |
| 6E | `BLT_VALUE` | Fill value, or the transparent value for op 2 |
| 6F | `BLT_OP` | Writing starts the operation: 0 fill, 1 copy, 2 copy skipping `BLT_VALUE`. Copies handle overlap |
| 80–FF | — | Reserved for sprites, sound and input |

**Layer registers** (offset from 0x30 for L0, 0x40 for L1):

| Off | Name | Notes |
|---|---|---|
| +0 | `TYPE` | Bits 1–0: 0 off, 1 bitmap, 2 text, 3 tile. Bits 3–2: bpp 1, 2, 4, 8 (bitmap and tile). Bit 4: text glyphs 8 × 16 (else 8 × 8). Bit 5: colour 0 transparent (L1) |
| +1 | `SCALE` | Bits 2–0 horizontal, bits 6–4 vertical: 0 ×1, 1 ×2, 2 ×4, 3 ×8, 4 ×16 |
| +2–+4 | `BASE` | Bitmap data, or the text/tile map |
| +5–+6 | `PATTERN` | Font or tile patterns, address bits 8–23 (256-byte aligned) |
| +7–+8 | `STRIDE` | Bytes per row (0 = natural width) |
| +9–+A | `SCROLL_X` | Pixels, at the layer's own scale |
| +B–+C | `SCROLL_Y` | Pixels |
| +D | `PAL_OFFSET` | Added to colour indices for bpp < 8 and text attributes |
| +E–+F | — | Reserved |

### 4.3 VRAM access

- Writing any byte of `ADDR0` restarts pointer 0 and prefetches the byte at
  the new address; each `VDATA0` read returns the prefetched byte, steps, and
  prefetches again. Pointer 1 works the same way, independently.
- `VDATA` accesses are allowed while the blitter runs; the card serialises
  them in order. Blitter registers must not be written while `BUSY` is set.
- Writes reach the screen no later than the next frame.

### 4.4 Double buffering and mode switches

With `AUTO` = 1 (the default), shadow registers apply at every vertical
blank, so simple programs never think about it. For tear-free page flips
or multi-register mode changes, clear `AUTO`, write the new `BASE`,
`TYPE`, `SCALE` and so on, then set `COMMIT`: everything changes together at
the next vertical blank, and `STATUS.COMMIT` clears when it has.

## 5. Power-on and reset state

- L1: text, 80 × 30 with 8 × 16 glyphs, light grey on dark blue, map at
  0x00000; L0 off; window full screen; `AUTO` and `DISPLAY` on.
- Palette: entries 0–15 a classic 16-colour set, 16–231 a 6 × 6 × 6 RGB cube,
  232–255 a grey ramp (the xterm 256-colour layout).
- Fonts in VRAM: 8 × 8 at `VRAM_SIZE` − 6 KiB, 8 × 16 at `VRAM_SIZE` −
  4 KiB (both overwritable).
- The screen shows a one-line banner with the version and VRAM size; the
  host clears it by writing the map.

## 6. Implementations

- **Reference:** a JavaScript model of this spec, with conformance tests, so
  host software can be written and checked before hardware exists.
- **v1 hardware:** RP2350B on a Waveshare Core2350B module (48 GPIO on
  0.1 in headers, 2 or 8 MB PSRAM): HSTX for DVI, PIO state machines to catch
  the 1802's bus cycles, 74LVC245 on inputs and 74AHCT245 for the data bus
  back to the host. Breadboard bring-up and the first firmware (a DVI test
  pattern) are in `bringup/` and `firmware/`.
- **Possible v2:** an FPGA (for example a Tang Nano 20K with HDMI and
  64 Mbit SDRAM), with more VRAM bandwidth than QSPI PSRAM.

## 7. Open for v0.2

- Sprites (count, size, priority) in 0x80–0xBF.
- Whether to add a simple sound generator and a PS/2 or USB keyboard port,
  making the card a complete terminal.
- Line-by-line effects (per-line scroll or palette changes via the line match).
- Exact pin timing for 1802 clocks above 3.2 MHz (5 V parts) once measured.
