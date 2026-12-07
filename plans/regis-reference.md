# ReGIS: implementation notes (Q-24)

The reference is DEC's *VT330/VT340 Programmer Reference Manual, Volume 2:
Graphics Programming*, Part 1 (chapters 1-12), at
https://vt100.net/docs/vt3xx-gp/ (chapter N is `chapterN.html`). These
notes were extracted from chapters 1-7 and 9-11 on 2026-12-07 (chapter 8,
loadable character sets, not read); they record what `model/regis.js` and
`firmware/src/regis.c` follow and where they choose for themselves.
SPEC §3.5 lists the subset.

## What the manual fixes

- **Entry and exit** (ch. 1 §1.8): `ESC P p` / `ESC P 0p` resume where
  ReGIS was left, `ESC P 1p` starts at command level, `2p`/`3p` add a
  command display (not implemented: treated as 0/1). `ESC \` (ST) leaves.
  State persists between sessions (position, writing, text, map,
  macrographs).
- **Syntax** (ch. 1 §1.2-1.4): a letter outside parentheses and quotes is a
  command; arguments attach to the last command; options in `( )`, each
  suboption in its own parentheses (`W(I0,F3)`, `P(W(M100))`); coordinates
  `[x,y]`, `[x]`, `[,y]`, `[]` (= `[+0,+0]`); a leading `+`/`-` is relative;
  numbers are decimal with an optional fraction and exponent (`.1E3`),
  truncated to 16-bit integers; commas and spaces separate; control
  characters outside quotes are ignored; case doesn't matter outside
  quotes; `;` resynchronises (ends the command). Strings in `'…'` or
  `"…"`, a doubled quote is one quote, CR LF BS HT work inside text
  strings.
- **Addressing** (ch. 2 §2.1): default 800 × 480, `[0,0]` top left, y down;
  `S(A[x1,y1][x2,y2])` needs both corners, may invert axes.
- **Colour map** (ch. 2 §2.4): VT340 defaults (percent RGB) 0 black, 1
  blue 20/20/80, 2 red 80/13/13, 3 green 20/80/20, 4 magenta 80/20/80, 5
  cyan 20/80/80, 6 yellow 80/80/20, 7 grey 53, 8 grey 26, 9-14 the six
  colours less saturated (33/33/60 …), 15 grey 80. `S(M n(AH h L l S s))`,
  `S(M n(A letter))`; letters D R G B C Y M W. **DEC's hue: blue 0, red
  120, green 240.**
- **Writing** (ch. 3): overlay (default), replace, erase, complement;
  foreground default 7; standard patterns 0-9 (`00000000`, `11111111`,
  `11110000`, `11100100`, `10101010`, `11101010`, `10001000`, `10000100`,
  `11001000`, `10000110`), binary patterns of 2-8 bits, pattern multiplier
  default 2 (1-16), negative, plane mask `F`, PV multiplier `M` default 1.
  Pattern memory restarts at each command letter. Temporary write controls
  last until the next command letter.
- **Position and vectors** (ch. 4, 5): pixel vectors are digits 0-7 times
  the PV multiplier, 0 to the right, 2 up, 4 left, 6 down; `(B)`/`(S)`/`(E)`
  stacks, 16 deep; `V[]` is a dot; a bounded `V(B)…(E)` draws back to the
  start.
- **Curves** (ch. 6): `C[x,y]` circle about the current position through
  the point; `C(C)[x,y]` about the point through the current position;
  arcs `C(A±deg)` from the point about the current position (cursor back to
  the centre) and `C(A±deg C)` about the point from the current position
  (cursor to the arc's end); `+` counterclockwise; `C(B)…(E)` closed and
  `C(S)…(E)` open curves through points, `[]` repeats a point.
- **Text** (ch. 7): cell sizes S0 `[9,10]`/unit `[8,10]`, S1 `[9,20]`/`[8,20]`
  (default), S2-S16 `[9n,15n]`/`[8n,15n]`; spacing `T[dx,dy]` default
  `[9,0]`; characters drawn from the top-left of the cell at the cursor;
  CR returns to the column where the text command started.
- **Macrographs** (ch. 9): `@:X…@;` defines (A-Z, case-insensitive), `@X`
  invokes, `@.` clears all; at least 10,000 bytes; 16 levels of nesting.
- **Fill** (ch. 11): `F(V…)`, `F(C…)`; the current position is the first
  vertex; at least 3 vertices; the cursor returns to where it started.
- **Errors** (ch. 10): unexpected characters are ignored.

## Where the card chooses (gaps or inconsistencies in the manual)

- Pixel vector directions 1, 3, 5, 7 are only in a figure: taken as the
  diagonals between their neighbours (1 up-right, 3 up-left, 5 down-left, 7
  down-right).
- The letter colours have no numeric values in the manual: full-intensity
  primaries and white (`W(I(R))` picks the nearest map entry).
- Fill rule for self-crossing outlines: not documented; even-odd.
- Curves through points: "interpolated" without a formula; Catmull-Rom,
  16 steps a span. Circles and arcs: points at whole degrees, joined by
  lines, in screen space.
- Text uses the card's 8 × 16 font scaled to the unit cell.
- Fill uses up to 1,024 points (the manual: 256 vertices; a circle needs
  more here), a curve 64 points.
- Not implemented: shading `W(S…)`, text direction and italics, loadable
  alphabets `L`, reports `R`, scrolling `S[x,y]`, pages, the command
  display modes, hard copy.
- The manual's own inconsistencies (default monochrome maps, curve minimum
  points, the `S(C(I…` cursor syntax) don't affect this subset.
