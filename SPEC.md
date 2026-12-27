# COSMAC VDP — specification

**Version 0.3 (draft, 2026-12-27; v0.2 2026-12-03).** A modern video display processor for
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

Non-goals for v0.2: sprites, sound, keyboard input (reserved for later).

Changes from v0.1 (the review in `plans/spec-review-v0.1.md`): exact video
timing, layer placement, natural sizes and wrap-around (new `ROWS` register),
transparency on both layers, register readback, VRAM address wrap, interrupt
latching, blitter rules, and the exact power-on palette, fonts and banner.

## 2. Video output

| Property | Value |
|---|---|
| Timing | 640 × 480, 800 × 525 dots a frame, fixed; v1: 60.00 Hz (25.2 MHz pixel clock); see §2.3 |
| Output | DVI (digital, HDMI connector). Implementations may add VGA |
| Picture | A **window** (default: the whole 640 × 480) showing two layers over a backdrop; outside the window, the backdrop colour (a border) |
| Colour | 256-entry palette, 24-bit RGB entries (implementations may quantise to no less than 12 bits) |
| VRAM | At least 256 KiB, 24-bit addresses; size readable in `VRAM_SIZE` |

### 2.1 Layers and modes

Two layers, **L0** (back) and **L1** (front), each with its own type,
scale, colour depth and VRAM base. Each output pixel inside the window shows
L1, or where L1 is off or transparent, L0, or where L0 is also off or
transparent, the backdrop (`BACKDROP`). Outside the window, and everywhere
when `CTRL.DISPLAY` is 0, the backdrop shows. The window is clipped to the
screen; a window with W or H of 0 shows only the backdrop.

A layer is anchored to the window: layer pixel (0, 0), before scrolling, is
the window's top-left output pixel, and each layer pixel covers scale H ×
scale V output pixels.

| Type | Scale | Resolution at scale ×1 / ×2 / ×4 / ×8 / ×16 | Colours |
|---|---|---|---|
| Bitmap | H and V separately | 640 / 320 / 160 / 80 / 40 wide; 480 / 240 / 120 / 60 / 30 high | 1, 2, 4 or 8 bpp |
| Text | H and V separately | 80 / 40 / 20 columns; 60 or 30 rows (8 × 8 or 8 × 16 glyphs) at ×1 | Per character: foreground and background |
| Tile | H and V separately | 8 × 8 tiles; map size set by stride | 1, 2, 4 or 8 bpp |

Horizontal and vertical scales are independent, so for example 320 × 480
or 160 × 60 are both valid. A bitmap layer with 8 bpp at ×4 gives 160 × 120
"cells", each with its own colour: the shape a Life program wants. Other
sizes come from the window: a CHIP-8 style 64 × 32 screen is a 1 bpp bitmap
at ×8 in a 512 × 256 window at (64, 112), a 256-byte frame with a border
round it.

**Memory needed for one bitmap page** (KiB):

| Resolution | 1 bpp | 2 bpp | 4 bpp | 8 bpp |
|---|---|---|---|---|
| 640 × 480 | 37.5 | 75 | 150 | 300 * |
| 320 × 240 | 9.4 | 18.8 | 37.5 | 75 |
| 160 × 120 | 2.3 | 4.7 | 9.4 | 18.8 |
| 80 × 60 | 0.6 | 1.2 | 2.3 | 4.7 |

\* Needs `VRAM_SIZE` ≥ 512 KiB; not available on a minimum 256 KiB device.

### 2.2 Pixel formats

- **Bitmap:** row-major from the layer's `BASE`, `STRIDE` bytes per row.
  Pixels are packed most-significant bits first. For bpp < 8, the layer's
  `PAL_OFFSET` is added to each pixel value (modulo 256).
- **Text:** the map at `BASE` holds 2 bytes per character: the character code,
  then an attribute with the foreground in the low nibble and the background
  in the high nibble (palette `PAL_OFFSET` + nibble, modulo 256). Glyphs are
  8 pixels wide, 1 bpp, 8 or 16 rows (bit 7 of each byte is the leftmost
  pixel), at `PATTERN` + code × rows.
- **Tile:** the map at `BASE` holds 2 bytes per tile, little-endian: bits
  0–9 tile number, bit 10 horizontal flip, bit 11 vertical flip, bits 12–15
  palette bank, added as bank × 16 at 4 bpp, bank × 4 at 2 bpp, bank × 2 at
  1 bpp, and ignored at 8 bpp (then `PAL_OFFSET` is added for bpp < 8, modulo
  256). Tiles are 8 × 8 at the layer's bpp, rows of bpp bytes, pixels most
  significant bits first, at `PATTERN` + tile × (8 × bpp) bytes.

**Size, wrap-around and scrolling.** A layer's data is a rectangle that
repeats in both directions:

- Width: `STRIDE` bytes per row, which is `STRIDE` × 8 / bpp pixels for a
  bitmap, and `STRIDE` / 2 columns (rounded down) for a text or tile map.
- Height: `ROWS` pixel rows for a bitmap, `ROWS` character or tile rows for a
  map.
- `STRIDE` = 0 and `ROWS` = 0 mean the **natural** size, just enough to cover
  the window as written: natural width nw = ceil(W / scale H) layer pixels
  and natural height nh = ceil(H / scale V). A bitmap's natural `STRIDE` is
  ceil(nw × bpp / 8) and its natural `ROWS` is nh; a map's natural `STRIDE` is
  2 × ceil(nw / 8) and its natural `ROWS` is ceil(nh / glyph or tile height).
- The layer pixel (x, y) shown at window pixel (wx, wy) is
  x = (floor(wx / scale H) + `SCROLL_X`) mod width in pixels and
  y = (floor(wy / scale V) + `SCROLL_Y`) mod height in pixels.

A layer whose width or height works out to 0 (for example a map with
`STRIDE` = 1) shows nothing, as if it were off.

So a text console scrolls by adding one row's height to `SCROLL_Y` and
clearing one map row, about 160 `OUT`s at 80 columns, and a tile or bitmap
playfield scrolls in any direction.

**Transparency.** With `TYPE` bit 5 set, a layer pixel whose raw value is 0
is transparent: a bitmap or tile pixel value of 0 before any `PAL_OFFSET` or
bank is added, or a text pixel whose foreground or background nibble is 0.

### 2.3 Video timing

640 × 480p (CEA-861, VESA DMT): 800 pixel clocks (dots) per line (640
visible), 525 lines per frame. Lines 0–479 are visible; lines 480–524 are
vertical blanking (`STATUS.VBLANK` = 1). "Vertical blank" as an event means
the start of line 480. VRAM and palette writes reach the screen no later
than the next frame.

The card's timing is defined in dots, lines and frames; the pixel clock is
the implementation's. The v1 card (RP2350) runs at 25.2 MHz: 60.00 Hz, a
line 31.75 µs (252 MHz / 10; the 25.175 MHz, 59.94 Hz of the standard
cannot be made from its clocks). Displays take either. A host program that
times itself by lines or frames (`STATUS`, the line and vertical-blank
interrupts) runs the same on any card; only wall-clock time differs, by
0.1 % between the two clocks. The reference model runs at 25.2 MHz.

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
  jumper for an on-card 10 kΩ pull-up. Each is pulled low while its condition
  is true (§4.5), so the 1802 reads the EF input as 1 then: `B2` branches
  while /FLAG on EF2 is active. The host's adapter cable routes /FLAG
  to whichever EF input is free, and /INT to the 1802's INTERRUPT if wanted.
- **/CLEAR** (optional) resets the card's registers to their defaults with
  the host. Leave it unconnected to keep the picture through a host reset.
- **CLKOUT** (optional) can supply the host's 1802 clock, at a speed the
  host sets in the `CLKOUT` register (§4.7). A host with its own oscillator
  leaves pin 20 unconnected. A host clocked by the card holds its 1802 in
  reset (CLEAR low) for at least 100 ms after +5 V appears on J1: CLKOUT runs
  within that time.
- **Power:** +5 V from the header (budget 300 mA), or from the card's own USB
  connector while developing; the two never back-feed each other.

### 3.2 Ports and bus cycles

The card uses two consecutive I/O ports: **data port P** and **control port
P + 1**. P is set by switches on the card, 1 to 6; the default is **2**
(ports 2 and 3). The other two settings, 0 and 7, take the card off the
bus: it decodes no port and never drives D0-D7 (the picture and the
loader still work). The card itself decodes all three N lines, but many hosts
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
| AVI Elf II reproduction | Card for the 86-pin bus | EF2 or EF3 (EF4 is IN; EF1 is the 1861) | Everything J1 needs is on the bus; ports below |
| 1802 Membership Card | Cable to the 30-pin header, if it carries the bus; otherwise to the 1802 | EF1 or EF2 (EF3 is serial, EF4 is IN) | Header pin assignments to confirm from the schematic |

#### AVI Elf II

From the AVI ELF II schematics (github.com/awasson/AVI-ELF-II, `notes/`;
main board dated 2023-10-23). The 86-pin bus carries D0–D7 (pins 62, 58,
54, 50, 46, 42, 38, 34), N0/N1/N2 (76/72/68), MRD (30), TPB (32), RUN (14,
the 1802's /CLEAR), INT (20), EF1–EF4 (66/70/74/78), +5 V (1–4) and GND (5,
7, 80, 82). The 1802 clock is 1.79 MHz. The project's prototyping card
(`gerbers/AVIELF2Prototyping`) has the edge connector with labelled fingers.

On the main board the keypad (INP 4) and data display (OUT 4) are selected
by jumper J4, which defaults to N2 alone, so they answer ports 4–7. The
1861's DISP ON is selected by J11/J12, which defaults to N0 alone, so it
answers ports 1, 3, 5 and 7. Every expansion card below drives `X23`
(port 4 fully decoded) and `I61`/`I69` (OUT 1/INP 1 fully decoded) on the
bus. Moving J4 to `X23` frees ports 5–7, and jumpering the 1861 to `I61`/`I69`
lets it stay fitted.

Rows below the first two assume the 1861 is removed or on `I61`/`I69`; on the
Hyperboard, the CDP1863 on OUT 1 then needs the 1861 removed.

| Configuration | Ports the host uses | Card port P |
|---|---|---|
| Main board alone, 1861 removed | 4 (seen on 4–7) | **2** |
| Main board alone, 1861 removed, bus card driving `X23`, J4 on `X23` | 4 | **6** (or 2, 3, 5) |
| Main board alone, 1861 fitted and on N0 | 1, 3, 5, 7 (1861); 4–7 | none: remove the 1861 |
| + ELF II SD Card | 1, 4, 5 (decoded only when N1 = 0) | **2**, or **6** with J4 on `X23` |
| + SD Card + VIP Keyboard (OUT 2 selects the key) | 1, 2 (OUT), 4, 5 | **6**, with J4 on `X23` |
| + Hyperboard rev 1, UART on 2 & 3, PFG on OUT 1, CDP1852 ports on 7 | 1, 2, 3, 4, 7 | **5**, with J4 on `X23` |
| + Hyperboard rev 1, UART on 6 & 7, CDP1852 ports not jumpered | 1, 4, 6, 7 | **2**, with J4 on `X23` |
| + Hyperboard rev 1, UART on 2 & 3, CDP1852 ports not jumpered | 1 or 5, 2, 3, 4 | **6**, with J4 on `X23` |
| + STG ELF 2K Disk card | 1, 2, 3, 4 | **5** or **6**, with J4 on `X23` |

**One setting for every configuration: P = 6, with main-board J4 on `X23`.**
Ports 6 and 7 are free with any one of the three cards. Each card drives
`X23`. With no card fitted, the VDP's bus card drives `X23` itself: N = 4
decoded, through a diode, the way the SD Card and Hyperboard do it. A jumper
disables that output whenever another card is fitted (the ELF 2K card drives
`X23` from a gate output, not a diode). The one thing given up is the
Hyperboard's CDP1852 parallel ports: they can only sit on 3 or 7, and 3 is the
UART's. To use them (the ASCII keyboard, for example), set P = 5 with the
Hyperboard; the SD Card uses port 5, so that setting does not work with it.

The Hyperboard's CDP1853s put a strobe for every port on the bus (`I61`–`I67`
for OUT 1–7, `I69`–`I6F` for INP 1–7); its UART (J14) takes 2 & 3 or 6 & 7,
its parallel ports (J4/J5) 3 or 7 and its CDP1863 (J3) OUT 1 or 5. Free EF
inputs depend on jumpers: the Hyperboard can use EF2 (cassette, J18), EF3
(input port, J16) and EF1–EF4 (UART, J13); the ELF 2K card reads serial on
EF3; the VIP Keyboard puts its key on EF2, EF3 or EF4. /FLAG is optional
(poll `STATUS` instead).

### 3.4 Program loader (optional)

A card may also be a [cosmac-loader](https://github.com/jhitesma/cosmac-loader)
bridge, so programs can be loaded from a PC over the card's USB port. It
then behaves exactly like that project's Arduino bridge:

- **Lines:** two open-drain outputs, loader **clock** and loader **data**,
  each with a jumper to disconnect it, and one input, **Q**, from the
  1802's Q output. An output pulls its /EF line low when asserted and
  releases it otherwise, so the host's pull-ups set the idle level and the
  card never back-feeds a powered-off host. They are separate from J1,
  which stays as in §3.1. The bus card brings them to the host's bus. A
  cable adapter brings them out on a header of its own.
- **USB:** the card's USB port presents a second serial interface, after
  the console, that speaks the cosmac-loader serial protocol (its
  `docs/PROTOCOL.md`, protocol 1). The `cosmac-load` tool then works
  unchanged; it is pointed at the EF lines with `--clock-ef` and
  `--data-ef`.
- **EF lines:** chosen per host so they don't collide with /FLAG. On the
  AVI Elf II, /FLAG is on EF2, the loader clock on **EF3** and the data on
  **EF1**, which is free while the 1861 is out. Q is bus pin 18.
- **DMA loading (optional, being tried on the bring-up board, Q-19):** a
  third open-drain output with its own jumper, to the host's **/DMA-IN**
  (Elf II bus pin 12). It is used only for a load the PC has asked for:
  a reset and RUN with nothing asked for is an ordinary restart, and the
  card leaves /DMA-IN alone. A load goes: the PC sends the image and the
  card arms; the user takes the host through RESET to RUN (on the Elf II:
  RUN down, LOAD down, then RUN up); at that RUN the card asserts /DMA-IN,
  and the 1802 performs DMA-in cycles before its first fetch (RCA MPM-201A
  p. 71, Fig. 87), storing the bytes the card drives at M(R(0)) from 0000
  upward. R(0) is also the program counter, so the CPU's first fetch is at
  the address after the last byte stored. The card therefore streams the
  whole 64 K address space, so R(0) wraps to 0000 (65,536 cycles, about
  0.3 s at 1.79 MHz): each byte of the image at its address, filler
  elsewhere, and the image repeated wherever the host's memory repeats
  (incomplete address decoding). The PC gives the host's memory map with
  the load; writes to ROM or empty addresses are lost harmlessly. The card
  releases /DMA-IN during the cycle that stores FFFF, so the CPU starts at
  0000; then it disarms. No bootstrap is keyed in. A host whose ROM sits
  at 0000 after reset starts in that ROM, and the program is started from
  there. The card never asserts /DMA-IN while the host runs, and never
  drives the bus while /CLEAR is low: in LOAD the Elf II's keypad drives
  the bus on every DMA-in cycle, so a load needs RUN. An armed load that
  isn't used within a timeout disarms. While a load is armed or running
  the card answers no `INP`.
  **Commands** (an extension of protocol 1 on the loader's serial port;
  cosmac-load never sends these letters; multi-byte values little-endian):
  `F b` fills the card's 64 KB image with b; `M lo hi n b1 … bn` stores n
  bytes (1–64) at hi:lo, wrapping at FFFF; `A klo khi s` arms the load for
  a host clock of khi:klo kHz, or the card's own figure if that is 0 (the
  last `HOSTCLK` it measured, else `CLKOUT`; §4.7), with a timeout of s
  seconds (0 = 60); `X`
  cancels. Each answers `K`, or `E` for a bad count or for `F`, `M` or
  `A` while a load is armed or running. `S` answers a status line (`idle`, `armed`,
  `loading`, `done …`, `aborted: …`) ending CR LF.
  **The memory map** is applied by the PC (`tools/vdp-dmaload.py`), which
  sends the whole 64 KB stream: RAM of size S repeats every S bytes, so
  each image byte is stored at its address in every copy, and the rest of
  RAM gets a fill byte. The card only streams the image.
  **Initialization cycle:** the 1802's 9-clock initialization cycle after
  RUN takes no DMA. Whether it shows a TPB pulse is not in the data sheets,
  so the card decides from the first TPB's time: one within 1.5 machine
  cycles (12 host clocks, from the clock given to `A`) of RUN belongs to
  the initialization cycle and does not advance the stream; `S` reports
  which was seen.
- **Independence:** loading works whatever the video registers hold, and
  neither function waits on the other. A load does not change the card's
  registers or VRAM.

### 3.5 Q terminal: text, Tektronix 4014 and ReGIS (optional, experimental)

A card with the loader's Q input (§3.4) may also be a serial terminal for
the host's Q output: 8N1, LSB first, inverted as an RS-232 driver on Q
would make it (Q on = space), so any 1802 can print or draw with a
bit-banged routine and nothing on the bus (`web/examples/qterm.asm`,
`tekdemo.asm`, `regisdemo.asm`).

- **Speed:** 1200, 2400, 4800 or 9600 baud, found by the card: an interval
  between Q edges well under a bit (below 3/4) that fits a faster rate
  (within 30 %) switches to it, and the character in progress is decoded
  again from its start, so nothing is lost; after a second with Q idle, or
  two framing errors in a row, it starts again from 1200. (9600 is for a
  faster-clocked host or a UART on Q: an 1802 at 1.79 MHz has about 11.7
  instructions a bit there, too few for a bit loop; 4800 is its rate.)
- **Text** goes to the power-on text map (§5: 80 × 30 at 0x00000,
  attribute 0x47; 0x07, transparent background, once ReGIS has drawn); the
  first character clears it. CR, LF, BS and TAB work; the bottom line
  scrolls.
- **Tektronix 4014** (the protocol the cosmacelf list has driven from 1802
  BASIC; `xterm -tn tek4014` and gnuplot speak it): GS, ESC FF or xterm's
  ESC [ ? 38 h enter Tek mode: L0 becomes a 640 × 480 1 bpp bitmap at VRAM
  0x10000 (value 1 is palette index 46, 0 transparent over a black
  backdrop) and L1 is turned off. GS starts a vector (its first address
  moves, the rest draw), FS plots points, US returns to text at the beam
  (the card's 8 × 16 font), ESC FF clears and homes, ESC ETX leaves Tek
  mode and restores the registers' power-on values (§5; VRAM is kept).
  Addresses are the 4014's HiY LoY HiX LoX bytes, with bytes left out as
  the 4014 allows; the 12-bit extra byte is accepted and its low bits
  ignored. Tek's 1024 × 780 maps to 640 × 480 (x × 5/8, y × 8/13, y
  upwards). Other escape sequences are consumed.
- **ReGIS** (DEC's VT330/VT340 graphics language, `plans/regis.md`): `ESC P
  p` (or `ESC P 0..3 p`) enters it and `ESC \` leaves it; the picture stays
  and text prints over it, as on a VT340. The picture is L0 as a 640 ×
  480 4 bpp bitmap at VRAM 0x10000 through palette entries 0xF0–0xFF (the
  VT340's 16-entry colour map, its default values), L1 stays the text
  layer with transparent backgrounds, the backdrop is map entry 0.
  Colour map changes (`S(M…)`, and the map ReGIS starts with) reach the
  palette together at the next vertical blank, not while a frame is
  drawn, so colour-map cycling doesn't tear.
  ReGIS's addresses (default 0–799 × 0–479, y down; `S(A…)` changes them)
  map to the screen as x × 640/800, y × 1, and curves are drawn in screen
  space, so a circle stays round. The commands are those of the VT340
  manual, in this subset: S (E, I, M colour map, A addressing), P and V
  (absolute, relative, omitted coordinates, pixel vectors 0–7, (B)/(S)/(E)
  stacks), C (circles both ways, arcs `C(A±n)` and `C(A±n C)`, closed and
  open curves through points `C(B)`/`C(S)…(E)`, drawn as Catmull-Rom
  splines), F (filled polygons and circles, even-odd), W (overlay,
  replace, erase, complement, colour by index, letter or HLS, standard and
  bit patterns with multiplier, negative, plane mask, PV multiplier, and
  temporary `X(W(…))` forms), T (strings with CR/LF/BS/HT, sizes S0–S16,
  unit and display cells, height, spacing `T[dx,dy]`, (B)/(E)), and
  macrographs (`@:X…@;`, `@X`, `@.`; 26, 10,000 bytes, 16 deep). Not yet:
  shading, text direction and italics, loadable alphabets (L), reports (R:
  the card has no way to answer over Q), scrolling, pages. A fill covers
  the pixels whose centres are inside the shape, so fills that share an
  edge tile without overlap (with `S(A[0,0][63,31])` a cell-unit square is
  exactly 10 × 15 pixels). Limits: a fill uses up to 1,024 points, a
  curve 64. The exact pixels are those of the
  reference model (`model/regis.js`), which the firmware matches.
- `ESC c` (RIS) resets it all: the card's power-on registers, Tek and
  ReGIS state, the text attribute.
- A register reset from anywhere else (§5: `CTRL.RESET`, /CLEAR, or the
  card's own console) resets the Q terminal's state the same way before
  it handles its next byte: Tek mode ends, ReGIS starts again (its next
  drawing sets its layers up and erases the picture), the text attribute
  is 0x47 again and the next character clears the text map. So the
  terminal never draws into layers a reset has turned off. Tek's own
  return to the power-on registers (ESC ETX) is not such a reset.
- Experimental, and a host program using the ports at the same time would
  see its registers changed.

## 4. Programming model

- **Write the control port:** select a register (0–255).
- **Read the control port:** `STATUS` (below), at any time.
- **Write or read the data port:** write or read the selected register. After
  each data-port access the selection advances by one (from 0xFF to 0x00),
  except on the **stream registers** (`VDATA0`, `VDATA1`, `PAL_DATA`), which
  stay selected.
- **Reading registers back:** every writable register reads back the value
  last written to it. For shadowed registers that is the pending value, not
  necessarily the one on screen. `ADDR0`, `ADDR1` and `PAL_INDEX` read
  their current value, which streaming advances. `CTRL`, `IRQ_STATUS` and
  the read-only registers read as described in the map.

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

There is one selection, shared by everything that talks to the card. An
interrupt routine that uses the card changes it, so a program that uses the
card both in and outside an interrupt routine either selects again after any
point where the routine may have run, or disables interrupts (`DIS`) around
each select-and-access sequence. Likewise clear stale `IRQ_STATUS` bits before
enabling an interrupt: they latch even while disabled (§4.5).

### 4.1 STATUS (read the control port)

| Bit | Name | Meaning |
|---|---|---|
| 7 | VBLANK | 1 during vertical blanking (lines 480–524) |
| 6 | BUSY | Blitter running |
| 5 | IRQ | An enabled interrupt is pending: (`IRQ_STATUS` & `IRQ_ENABLE`) ≠ 0 |
| 4 | LINE | Set at the start of line `IRQ_LINE`, cleared at the start of line 0 |
| 3 | COMMIT | A commit is waiting for the next vertical blank |
| 2–0 | — | Reads 0 |

### 4.2 Register map

Registers marked **S** are shadowed: writes take effect at the start of the
next vertical blank, all together (see `CTRL`). Unlisted addresses are
reserved: reads return 0, writes are ignored.

| Addr | Name | Notes |
|---|---|---|
| 00–03 | `ID` | Read only: `C`, `V`, `D`, `P` |
| 04 | `VERSION` | Read only: major × 16 + minor (0x03 for v0.3) |
| 05 | `VRAM_SIZE` | Read only: size in 64 KiB units (4 = 256 KiB) |
| 06 | `CAPS` | Read only: bit 0 blitter, bit 1 DVI, bit 2 VGA, bit 3 sprites, bit 4 `CLKOUT` (§4.7) |
| 07 | `PORT` | Read only: the data port number P |
| 08 | `CTRL` | Bit 0 `COMMIT` (write 1: apply shadow registers at the next vertical blank; reads 1 until done). Bit 1 `AUTO` (default 1: apply them every vertical blank). Bit 2 `DISPLAY` (default 1; 0 shows the backdrop only). Bit 7 `RESET` (write 1: restore register defaults, §5; reads 0) |
| 09 | `IRQ_ENABLE` | Bit 0 vertical blank, bit 1 line match, bit 2 blitter done |
| 0A | `IRQ_STATUS` | Same bits, latched on their events whether enabled or not; write 1 to clear |
| 0B–0C | `IRQ_LINE` | Raster line for the line match, 0–524 (0–479 visible; larger values never match) |
| 0D | `FLAG_SRC` | What pulls /FLAG low: 0 `STATUS.VBLANK` (default), 1 `STATUS.IRQ`, 2 `STATUS.BUSY`, 3 `STATUS.LINE`; 4–255 never |
| 0E | `BACKDROP` | **S** Palette index for the border and behind both layers (default 4) |
| 0F | `CLKOUT` | The host clock the card makes on J1 pin 20, in 100 kHz units (power-on 18 = 1.8 MHz); writes of 0 are ignored. Not reset by `CTRL.RESET` or /CLEAR. §4.7 |
| 10–12 | `ADDR0` | VRAM pointer 0, little-endian, 24 bits |
| 13–14 | `STEP0` | Signed 16-bit step added after each `VDATA0` access (default 1) |
| 15 | `VDATA0` | Stream: read or write VRAM at `ADDR0`, then step |
| 18–1A | `ADDR1` | VRAM pointer 1 |
| 1B–1C | `STEP1` | Step for pointer 1 |
| 1D | `VDATA1` | Stream: as `VDATA0` with pointer 1 |
| 20 | `PAL_INDEX` | Palette entry for `PAL_DATA` |
| 21 | `PAL_DATA` | Stream: R, G, B; after B the index advances (from 255 to 0). Writing `PAL_INDEX` restarts at R. Reads stream the stored 24-bit values the same way. Not shadowed: changes show at once |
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
| 6F | `BLT_OP` | Writing starts the operation: 0 fill, 1 copy, 2 copy skipping `BLT_VALUE`; 3–255 do nothing. Copies handle overlap. See §4.6 |
| 70–71 | `HOSTCLK` | Read only: the host's clock as the card measures it, in 10 kHz units, little-endian (179 = 1.79 MHz); 0 while the 1802 is stopped or in reset. Reading 0x70 latches 0x71. §4.7 |
| 80–FF | — | Reserved for sprites, sound and input |

**Layer registers** (offset from 0x30 for L0, 0x40 for L1):

| Off | Name | Notes |
|---|---|---|
| +0 | `TYPE` | Bits 1–0: 0 off, 1 bitmap, 2 text, 3 tile. Bits 3–2: bpp 1, 2, 4, 8 (bitmap and tile). Bit 4: text glyphs 8 × 16 (else 8 × 8). Bit 5: raw value 0 transparent (§2.2) |
| +1 | `SCALE` | Bits 2–0 horizontal, bits 6–4 vertical: 0 ×1, 1 ×2, 2 ×4, 3 ×8, 4–7 ×16 |
| +2–+4 | `BASE` | Bitmap data, or the text/tile map |
| +5–+6 | `PATTERN` | Font or tile patterns, address bits 8–23 (256-byte aligned) |
| +7–+8 | `STRIDE` | Bytes per row (0 = natural, §2.2) |
| +9–+A | `SCROLL_X` | Layer pixels, at the layer's own scale; wraps at the layer's width |
| +B–+C | `SCROLL_Y` | Layer pixels; wraps at the layer's height |
| +D | `PAL_OFFSET` | Added to colour indices for bpp < 8 and text attributes |
| +E–+F | `ROWS` | Rows before the layer wraps: pixel rows (bitmap) or map rows (text, tile); 0 = natural (§2.2) |

### 4.3 VRAM access

- **Addresses wrap.** Every VRAM address, whether from a pointer, a layer, a
  pattern or the blitter, is taken modulo `VRAM_SIZE` (a power of two), so
  nothing can reach outside VRAM. Pointers step with 24-bit wrap-around;
  `STEP` is signed, so 0xFFFF steps backwards.
- Writing any byte of `ADDR0` restarts pointer 0 and prefetches the byte at
  the new address (a three-byte write prefetches three times; the last one
  counts); each `VDATA0` read returns the prefetched byte, steps, and
  prefetches again. Pointer 1 works the same way, independently.
- `VDATA` accesses are allowed while the blitter runs; the card serialises
  them in order. Writes are queued behind the operation; a data-port read
  while `BUSY` is set returns an undefined byte (its side effects, the
  pointer step, still happen in order), so poll `BUSY` before reading.
- Writes reach the screen no later than the next frame.

### 4.4 Double buffering and mode switches

With `AUTO` = 1 (the default), shadow registers apply at every vertical
blank, so simple programs never think about it. For tear-free page flips
or multi-register mode changes, clear `AUTO`, write the new `BASE`,
`TYPE`, `SCALE` and so on, then set `COMMIT`: everything changes together at
the next vertical blank, and `STATUS.COMMIT` clears when it has.

### 4.5 Interrupts and /FLAG

`IRQ_STATUS` bits latch on their events, enabled or not: bit 0 at the start
of line 480 (vertical blank), bit 1 at the start of line `IRQ_LINE`, bit 2
when a blitter operation finishes. /INT is pulled low while
(`IRQ_STATUS` & `IRQ_ENABLE`) ≠ 0, the same condition as `STATUS.IRQ`; the
host clears it by writing 1s to `IRQ_STATUS`. /FLAG is pulled low while the
`STATUS` bit chosen by `FLAG_SRC` is 1.

### 4.6 Blitter

All blitter units are bytes and all addresses wrap as in §4.3, so a blit
cannot reach outside VRAM. Fill writes `BLT_VALUE` to `BLT_H` rows of
`BLT_W` bytes from `BLT_DST`, `BLT_DSTRIDE` apart; copies read rows from
`BLT_SRC`, `BLT_SSTRIDE` apart, and give the same result as if the whole
source were read before anything was written. Writes to blitter registers
while `BUSY` is set are ignored. The specification sets no speed: programs
poll `STATUS.BUSY` or wait for the blitter-done interrupt, and must not rely
on how long an operation takes. (The reference model finishes each
operation at once.)

### 4.7 Host clock

- **`CLKOUT` (0x0F)** asks for a host clock in 100 kHz units, 1–255 (0.1 to
  25.5 MHz). The card makes the nearest clean square wave it can, within
  about 2 % and without jitter, and gives it on J1 pin 20. A change takes
  effect at the end of the current clock period, so no high or low is ever
  shorter than the faster of the two speeds' (the 1802 is static: a long
  one does no harm). Reads return the value written. Writes of 0 are
  ignored, so a program cannot stop the clock it runs on. Power-on sets 18
  (1.8 MHz, a speed any 1802 runs at); `CTRL.RESET` and /CLEAR leave it
  alone, since a host clocked by the card would otherwise change speed
  under its own reset. A card without the output has `CAPS` bit 4 clear;
  there `CLKOUT` reads 0 and writes are ignored.
- **`HOSTCLK` (0x70–0x71)** is the host's clock as the card measures it,
  whoever makes it: the 1802 gives one TPB pulse per machine cycle of 8
  clocks, and the card counts them over each frame. It is updated at the
  start of every vertical blank, in 10 kHz units, and reads 0 while the 1802
  gives no TPB (stopped, or held in reset). Reading 0x70 latches 0x71, so a
  low byte then a high byte always belong together.
- **Speed limits are the host's.** The card makes what it is asked for; a
  program that asks for more than its 1802 or memory can take will crash.
  The CDP1802A is rated to 3.2 MHz at 5 V, the CDP1802BC to 5 MHz. Timing
  that depends on the clock (bit-banged serial, delay loops, the Q
  terminal's speed) follows it, and the loader (§3.4) takes the speed from
  the card's own figure when told 0.

## 5. Power-on and reset state

**Registers** (at power-on, on `CTRL.RESET` and on /CLEAR): everything 0
except as listed. Active and shadow copies both take these values, any
pending commit is dropped and the selected register is 0x00.

| Register | Default |
|---|---|
| `CTRL` | `AUTO` and `DISPLAY` on (0x06) |
| `BACKDROP` | 4 |
| `STEP0`, `STEP1` | 1 |
| `WINDOW` | 0, 0, 640, 480 |
| L1 `TYPE` | 0x12: text, 8 × 16 glyphs |
| L1 `PATTERN` | (`VRAM_SIZE` − 4 KiB) / 256: the 8 × 16 font (0x03F0 at 256 KiB) |
| L0 `TYPE` | 0: off |

`CLKOUT` is the exception: power-on sets it to 18 and `CTRL.RESET` and
/CLEAR leave it as it is (§4.7). `HOSTCLK` is a measurement, not a setting.

So L1 is an 80 × 30 text screen with its map at 0x00000 (natural `STRIDE`
160, natural `ROWS` 30), `PAL_OFFSET` 0.

**Palette** (restored with the registers), the xterm 256-colour layout with
xterm's default values (`XTerm-col.ad` and `256colres.pl` in xterm's sources):

- 0–15: 000000 cd0000 00cd00 cdcd00 0000ee cd00cd 00cdcd e5e5e5,
  7f7f7f ff0000 00ff00 ffff00 5c5cff ff00ff 00ffff ffffff.
- 16–231: a 6 × 6 × 6 cube, index 16 + 36r + 6g + b, each level 0 → 00 and
  n → 55 + 40n (00 5f 87 af d7 ff).
- 232–255: greys 8 + 10i (08 to ee).

**VRAM** is written only at power-on; `CTRL.RESET` and /CLEAR leave it
alone, so a host reset keeps the picture and any font it loaded.

- Fonts: unscii 2.1 (public domain; viznut/unscii on GitHub), 256 glyphs
  each: 8 × 8 (unscii-8) at `VRAM_SIZE` − 6 KiB and 8 × 16 (unscii-16) at
  `VRAM_SIZE` − 4 KiB. Codes 32–126 are ASCII; 0–31, 127 and 128–255 are
  the IBM PC code page 437 shapes (smileys, box drawing, blocks, accented
  letters), blank where unscii has no glyph of that size. The bitmaps are in
  `model/fonts.js`, generated by `tools/mkfont.py`; firmware uses the same
  bytes.
- Text map at 0x00000, 80 × 30 cells: every cell a space (0x20) with
  attribute 0x47 (light grey 7 on blue 4), except row 0, which starts with
  the banner `COSMAC VDP v0.3  256K` (the version, then `VRAM_SIZE` in KiB).
  The host clears it by writing the map.
- All other VRAM bytes are 0.

## 6. Implementations

- **Reference:** a JavaScript model of this spec (`model/`), so host software
  can be written and checked before hardware exists. The conformance suite
  (`conformance/`: 1802 programs, the RAM bytes they must store and the frame
  each must produce) is what an implementation must pass.
- **v1 hardware:** RP2350B on a Waveshare Core2350B module (48 GPIO on
  0.1 in headers, 2 or 8 MB PSRAM): HSTX for DVI, PIO state machines to catch
  the 1802's bus cycles, 74LVC245 on inputs and 74AHCT245 for the data bus
  back to the host. Breadboard bring-up is in `bringup/`; the firmware
  (`firmware/`) keeps 256 KiB of VRAM in the RP2350's SRAM, quantises the
  palette to RGB565, and draws each line at most six lines (about 0.2 ms)
  ahead of the beam, so VRAM and palette writes show within a few lines.
  Its blitter runs in slices between bus cycles and raster lines, with
  `STATUS.BUSY` set meanwhile.
- **v1 AVI Elf II card:** the same circuit with the RP2350B, 16 MB flash and
  8 MB PSRAM on a 4-layer card for the 86-pin bus, HDMI and USB-C, and the
  program loader of §3.4 (`pcb/elf2/` on the `elf2-card` branch: routed,
  parked until bring-up). The GPIO assignments match the
  module's, so one firmware serves both.
- **Possible v2:** an FPGA (for example a Tang Nano 20K with HDMI and
  64 Mbit SDRAM), with more VRAM bandwidth than QSPI PSRAM.

## 7. Open for later versions

- Sprites (count, size, priority) in 0x80–0xBF.
- Whether to add a simple sound generator and a PS/2 or USB keyboard port,
  making the card a complete terminal.
- Line-by-line effects (per-line scroll or palette changes via the line match).
- A COSMAC VDP font of its own, replacing unscii (changes the power-on
  picture and conformance hashes).
- Exact pin timing for 1802 clocks above 3.2 MHz (5 V parts) once measured.
