# ReGIS on the COSMAC VDP — a proposal (Q-24)

Status: **built 2026-12-07** (user: "go with your proposal", text over the
picture as on a VT340, 2400/4800 if reliable). SPEC §3.5 lists the subset;
`plans/regis-reference.md` has what the manual fixes and where the card
chooses. `model/regis.js` (the emulator) and `firmware/src/regis.c` draw
identical frames: `make test` compares three hand-written scripts, 100
random ones and `web/examples/regisdemo.asm` (an 1802 at 4800 baud through
the Q decoder). Not yet seen on hardware.

## Why

The cosmacelf list's graphics thread (Q-24) settled on nothing, but ReGIS
came up twice: suggested in Feb 2025, and reviewed in Nov 2025 as "a good
candidate for 1802-like systems" whose weak point is decimal ASCII
coordinates, with the VT340's macrographs singled out as "very handy and
very efficient". A 2016 list topic (groups.io/g/cosmacelf/topic/30342112)
mentions ReGIS too; nothing in the thread shows an 1802 drawing ReGIS on
real hardware. Bob Kuczewski noted ReGIS is rarely compiled into xterm,
so there is nowhere easy to run it today. A card that draws ReGIS from an
Elf would be a first as far as the thread shows.

Two things make ReGIS a better fit for the Elf than it first looks:

- **It is what BASIC prints.** `PR "V[";X;",";Y;"]"` draws a line. Tek
  4014 needs each coordinate split into four 5-bit bytes (the thread's
  `Send_Coord` subroutine); ReGIS needs nothing. Every 1802 BASIC can do
  it, and so can a monitor's string-print routine.
- **Macrographs** (`@:A … @;` defines A, `@A` replays it): a drawing sent
  once and replayed with one or two bytes. At 1200 baud that is the
  difference between seconds and milliseconds per repeat.

## The reference

DEC, *VT330/VT340 Programmer Reference Manual, Volume 2: Graphics
Programming* (EK-VT3XX-GP), Part 1 "ReGIS Programming", chapters 1-12,
online at https://vt100.net/docs/vt3xx-gp/. The target is the VT340: an
800 × 480 bitmap, 16 colours from 4096, two pages. Exact syntax is taken
from the manual when each command is built; the notes below are the
outline, to be checked chapter by chapter.

## Proposed first subset

ReGIS is entered with `ESC P p` (DCS, final `p`; `ESC P 1 p` resumes
where the last session left off) and left with `ESC \` (ST). Inside,
commands are a letter followed by options in parentheses and coordinates
in brackets, with `;` as a separator.

| Command | First subset | Later |
|---|---|---|
| S Screen | `S(E)` erase, `S(I n)` background, `S(A[x,y][x,y])` addressing, `S(M …)` colour map (index, RGB as HLS or the letter colours) | scrolling, pages, `S(H…)` hardcopy |
| P Position | `P[x,y]` absolute, `P[+dx,-dy]` relative, `P[]` | `P(B)…(E)` stacks, pixel-vector digits `P1` |
| V Vector | `V[x,y]…` lines, `V[]` a dot, relative coordinates | `V(B)/(S)…(E)` bounded / unbounded sequences |
| C Curve | `C[x,y]` circle through a point, `C(C)[x,y]` circle about a point, `C(A±deg)` arcs | `C(B)/(S)…(E)` interpolated curves |
| F Fill | `F(V…)` polygon, `F(C…)` disc | fill patterns |
| W Writing | `W(V)` overlay, `W(R)` replace, `W(E)` erase, `W(C)` complement, `W(I n)` colour | line patterns `W(P…)`, shading `W(S…)`, negative |
| T Text | `T'…'` / `T"…"` in the card's font, `T(S n)` sizes | italics, direction, `T(B…)` cell control, `L` loadable characters |
| @ Macrographs | `@:X … @;` define, `@X` invoke, `@.` clear | |
| R Report | none: the card has no way to answer over Q | over the bus, later |

## On the card

- **Picture:** L0 as a 640 × 480 4 bpp bitmap (150 KB at VRAM 0x10000;
  it ends below the fonts at 0x3E800), 16 colours through palette entries
  the colour map sets. The VT340's 800 × 480 has non-square pixels on a
  4:3 screen; x × 4/5 onto our square 640 × 480 keeps shapes true and y
  maps 1:1, so a ReGIS circle stays round.
- **Text over graphics:** as on a VT340, text keeps printing over the
  picture after `ESC \`: L1 stays the text layer, with transparent
  backgrounds while ReGIS has drawn anything.
- **Input:** the Q terminal (SPEC §3.5) at 1200 baud now; a port register
  fed over the bus later (a SPEC change, after the stripboard). Faster Q
  rates (2400-4800) are a decoder setting plus an 1802 bit loop.
- **Spec, model, firmware:** SPEC §3.5 gains ReGIS; `model/qterm.js`
  implements it first (the emulator shows it); the firmware's C follows,
  and `make test` keeps both drawing the same frames, as for Tek.
- **An outside check:** xterm can be built with ReGIS
  (`--enable-regis-graphics`, VT340 emulation) and run headless (Xvfb):
  the same streams drawn by xterm and by the model, compared by eye. Not
  byte for byte (fonts and rounding differ), but it catches misreadings
  of the manual.

## Demos on the Elf

1. A fixed ReGIS script in an 1802 program (a scene with colour, circles,
   fills and text), sent with the existing `putc` at 1200 baud.
2. A macrograph demo: define a shape once, then replay it across the
   screen with a few bytes each.
3. A computed one, with a 16-bit binary-to-decimal routine on the 1802
   (e.g. the moving sticks from the thread, Bob's benchmark), to show the
   cost of decimal coordinates honestly.

## Questions for the user (answered 2026-12-07: the subset as proposed; text over the picture; 4800 baud, found by the card)

1. The first subset above: right size, or start smaller (P, V, S(E), W(I)
   only) and see it on hardware sooner?
2. Text over graphics as on a VT340 (L1 on top, transparent), or graphics
   alone while ReGIS is active?
3. Serial speed: stay at 1200 baud for now, or add 2400/4800 (the 1802
   loop is the limit, not the card)?
