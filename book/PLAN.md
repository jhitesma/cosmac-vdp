# Programming the CDP1802: the plan

The book teaches 1802 assembly language on an AVI ELF II, from binary and
hex up to SNAKE. Seventeen chapters are written in parallel by different
writers who cannot see each other's drafts; the eighteenth, SNAKE, exists
as a draft. This file is what keeps them one book. Read it all, then
`book/STYLE.md` (the voice; it overrides any habit of yours), then your
own chapter's entry in section 6. Where this plan and STYLE.md disagree on
voice, STYLE.md wins; on facts, conventions and file formats, this plan
wins.

Contents: 1 the machine · 2 conventions · 3 the shared routines · 4 the
page · 5 tests · 6 the chapters · 7 notes on SNAKE · 8 what not to invent.

---

## 1. The machine the book is about

Write only about this machine. Every fact below is checked in the model or
cited from SPEC.md, `model/test/elfgame.js` or the AVI ELF II schematics as
the repository quotes them.

### Platform facts

The book's owner set these; every edit must respect them.

1. **The machine is an AVI ELF II** (Rev D variant,
   https://github.com/awasson/AVI-ELF-II), a modern recreation of the
   Netronics ELF II, not the original ELF II. What it has that the
   original did not: 32 KB of on-board RAM (it can be set for less, down
   to 256 bytes; the original ELF II had no 32K), modern keyswitches with
   improved debounce on the keypad, and several display options, including
   optional raised boards for an address display and the data display.
   Where the text means something AVI-specific (32 KB, for one), say
   "AVI ELF II". Do not credit the original with AVI
   features, and do not invent other differences.
2. **No toggle switches.** The AVI ELF II has none (the Popular
   Electronics ELF and the 1802 Membership Card do). Its input is the hex
   keypad (`INP 4`) and the IN button (EF4). The emulator shows eight
   toggle switches because it serves those other Elfs too; on it the
   switches and the keypad set the same INP 4 byte. The book never asks the
   reader to use the switches. Where they could confuse, one sentence says
   they are there for switch-panel Elfs and that AVI ELF II programs leave
   them alone. (The test harness's `switches()` and `{ switches }` set the
   INP 4 byte outright; tests may use them to set a starting byte, not to
   stand for something the reader does.)
3. **The Q LED is not always fitted.** Do not say the AVI ELF II has a Q
   LED. Say "the emulator's Q LED" or "the Q LED, if your board has one",
   and where it helps point out that the card's Q terminal and the
   emulator's register panel also show Q.
4. **The hex display is the two-digit data display on `OUT 4`.** The
   original ELF had only that. Some AVI ELF IIs (the author's among them)
   also have a four-digit address display beside it; it is not an output
   port, programs cannot write to it, and the book does not use it. Mention
   it at most once outside chapter 1 (chapter 6 does).

The card works with many 1802 systems; the book's focus on the AVI ELF II
is deliberate.

- **CPU:** RCA CDP1802 at 1.79 MHz: 1,789,773 Hz, the 3.579545 MHz
  colorburst crystal divided by 2 (`model/test/elfgame.js`).
- **RAM:** 32 KB, 0x0000-0x7FFF. Programs load at 0x0000. The emulator has
  64 KB, but book programs never touch 0x8000 or above (the test harness
  fails them if they do).
- **Reset:** X = 0, P = 0, R0 = 0, Q = 0, IE = 1. D, DF, T and R1-RF hold
  whatever they held (RCA data sheet, as `model/cpu1802.js` cites it). The
  model happens to start them at 0; programs must not rely on that.
- **Hex display:** two digits, written by `OUT 4` (the byte at M(R(X))).
  Shows 0-F in each digit. It holds the last byte written.
- **Keypad:** 16 keys laid out
  ```
  C D E F
  8 9 A B
  4 5 6 7
  0 1 2 3
  ```
  read by `INP 4`. The MM74C922 puts the last key pressed in D0-D3 and the
  74C173 the key before it in D4-D7, so the byte shifts one hex digit
  left per key: after 4 then 6 it reads 0x46. Nothing tells the program
  that a key is down, so a program sees a key only as a change of the
  byte. Pressing the same key a third time running changes nothing
  (0x66 stays 0x66) and is invisible. 9 4 6 1 make a cross around 5,
  which the games use for up, left, right, down.
- **IN button:** EF4. `B4` branches while it is held.
- **Q:** the 1802's Q output, with an LED if the board has one fitted
  (not every AVI ELF II does). On this machine Q also reaches the card, whose **Q terminal** decodes it as serial text.
- **EF lines:** EF4 is IN. EF2 is the card's /FLAG (by default low, so
  `B2` taken, during the vertical blank; SPEC 4.5). EF1 and EF3 are the
  card's loader lines on the real ELF II and read 0 in the emulator. Part I
  and Part II programs use only EF4.
- **The card, COSMAC VDP:** data port 2, control port 3 (SPEC 3.2, 4).
  `OUT 3` selects one of 256 registers, `INP 3` reads STATUS, `OUT 2` and
  `INP 2` write and read the selected register, after which the selection
  moves on by one, except on the stream registers. 640 x 480 at 59.94 Hz,
  two layers, a 256-entry palette, 256 KB of VRAM, a blitter. Its /INT is
  wired to the 1802's INTERRUPT.
- **The card at power-on:** layer 1 is an 80 x 30 text screen, its map at
  VRAM 0x00000, two bytes a character (code, then attribute: foreground in
  the low nibble, background in the high), every cell a space with
  attribute 0x47 (light grey on blue), row 0 starting with the banner
  `COSMAC VDP v0.2  256K`. Palette: xterm's 256 colors (SPEC 5).
- **Serial input does not exist.** The Q terminal only receives: the card
  has no way to answer over Q (SPEC 3.5 says so for ReGIS reports), and
  the ELF II has no serial input wired in this setup. Input is always the
  keypad and IN. A chapter may mention that a bit-banged receive would read
  an EF line, but no program in the book receives serial.

### Where readers run the programs

- **The emulator**, https://jhitesma.github.io/cosmac-vdp/emulator/
  (`web/index.html`): a source editor (Ctrl+Enter assembles and runs from
  0000; Tab inserts 8 spaces), the card's screen, the hex display and Q
  LED, eight toggle switches (for switch-panel Elfs; the AVI ELF II has
  none, and the book never uses them) and the AVI ELF II keypad (both feed
  the same INP 4 byte: a keypad key shifts it, a switch flips one bit), the IN
  button (Space on the keyboard; arrows give 9 4 6 1), Pause/Run, Step,
  Reset, a clock menu (1.79 MHz, 3.2, 6.4, as fast as it goes), the
  register panel (P, X, D, DF, IE, Q, T, R0-RF), and two tabs: "About this
  program" (every line of the source that starts with `;` in column 0) and
  "Listing" (addresses and bytes). Its Q terminal is always on: Q
  serial appears on the card's text screen.
- **A real AVI ELF II** with the card. Short programs can be keyed in
  through the AVI ELF II's LOAD mode as its manual describes (do not invent
  the procedure; say "as the ELF II manual describes"). Longer ones
  are loaded from a PC by the card's loader (SPEC 3.4,
  `tools/vdp-dmaload.py` or cosmac-loader with an Intel HEX file from
  `tools/asm1802.py SRC OUT.hex`). On hardware the Q terminal's text shows
  on the HDMI screen and on the card's USB console.

---

## 2. Conventions

### 2.1 Numbers

- **In code:** hex is `0x7F` (the assembler takes Python syntax; `7FH` and
  `$7F` never appear, even though the assembler quietly accepts `$`).
  Binary is `0b01111111` (no underscores: the JS assembler rejects them).
  Decimal is plain. There are no character literals: write `0x41` with a
  comment `; 'A'`, or put text in `.db "A"`.
- **In prose:** a hex value is written as in code, in code font:
  `0x7F`, `0x7FFF`. Decimal is plain text, with thousands separated by
  commas (1,866). Binary in prose is code font in groups of four with a
  space: `0111 1111`, and the sentence says it is binary the first few
  times in a chapter. Chapter 1 introduces all three.
- **Addresses:** CPU addresses with four hex digits (`0x0100`, `0x7FFF`).
  VRAM addresses with five (`0x04000`, `0x10000`), as SNAKE does.
- **Bytes of machine code** in a run: hex pairs separated by spaces, no
  prefix, in code font: "the bytes `F8 42 64`". Single opcodes `0xF8`.
- **The hex display** is written as its two digits in code font: "the
  display shows `3F`".
- **Register halves:** `R7.0` is the low byte, `R7.1` the high byte
  (RCA's notation, as SNAKE's "RF.1").
- **Instruction counts and times:** see 2.4. Quote measured numbers
  exactly as the test measures them.

### 2.2 Registers

| Register | Job | From |
|---|---|---|
| R0 | The program counter in chapters 1-7 (it is R0 at reset). From chapter 8: free; it is also the DMA pointer, so nothing in the book keeps a value in R0 except SNAKE's fast call (chapter 17 explains why that is safe there) | 1 |
| R1 | The interrupt program counter. Free unless the program takes interrupts | 13 |
| R2 | The stack pointer, and X almost all the time. It points at the first free byte: `STXD` pushes, `IRX` then `LDX` pops. `STR R2 / OUT n / DEC R2` sends a computed byte | 2 |
| R3 | The main program counter | 8 |
| R4, R5 | SCRT's CALL and RETURN routines (`SEP R4` calls, `SEP R5` returns) | 8 |
| R6 | SCRT's link register: the return address, saved on the stack by CALL | 8 |
| R7-RC | Arguments and working registers. A subroutine's comment says which it uses; the caller assumes those are changed | 3 |
| RD | Free in chapters 1-16. From chapter 17, RD.1 holds the variables' page (0x78), as in SNAKE | 17 |
| RE, RF | Scratch for the shared routines: every shared routine may change both, and SCRT itself uses RF.1 to carry D. Never keep anything in RE or RF across a call | 8 |

- **X:** every chapter from 2 on keeps X = 2 except for short, marked
  stretches (`SEX RA` to stream a table, then `SEX R2` again). Every
  subroutine is entered and left with X = 2.
- **D across SCRT calls:** CALL and RET both carry D through untouched
  (CALL parks it in RF.1). Subroutines take one byte in D and return one
  byte in D. Neither CALL nor RET touches DF, so DF can carry a yes/no
  result back; a chapter that relies on that says so and tests it.
- **Stack:** `STACK = 0x7FFF`. R2 starts there. (SNAKE's own stack is at
  0x7FF0; that is SNAKE's choice, not a contradiction.)

### 2.3 Source layout

- Mnemonics and register names in capitals: `LDI`, `R7`, `RA`.
- **Labels** in capitals, letters, digits and `_` (the listing script
  colors labels only if they match `^[A-Z_0-9]+:`). Routine names are
  words (`DELAY`, `PUTC`); labels inside a routine are a two-letter
  prefix and a digit (`DL1`, `DL2`, as SNAKE's `WR1`). Constants are
  `NAME = value`, also capitals. In chapter 17 and SNAKE, variables are
  `V_NAME` offsets into the variables' page.
- A name may be defined once only. The assembler silently takes the last
  definition of a duplicate (Q-10 in plans/outstanding-questions.md); the
  harness refuses duplicates, so the book never has one.
- **Columns:** label in column 1; mnemonic in column 9 (eight spaces, or
  the label, its colon and spaces up to column 9); comment `;` in column
  33. A label of seven or more characters goes on a line of its own.
  Spaces only, never tabs.
- **Comments:** one space after `;`. Comments say why, or what a value
  means, not what the mnemonic does (`; DF = the next bit, LSB first`, not
  `; shift right`).
- **Every program starts with a header comment** in column 0, two to six
  lines, which the emulator's About tab shows:
  ```
  ; blink.asm (chapter 4): Q on and off once a second.
  ; Watch the Q LED; the display counts the blinks in hex.
  ```
  Then a blank line, constants, the code, the data.
- **Load address:** `.org 0` at the top of every program.
- **Prologue, chapters 2-7** (R0 stays the PC):
  ```
  STACK   = 0x7FFF

          .org 0
          LDI HIGH(STACK)
          PHI R2
          LDI LOW(STACK)
          PLO R2
          SEX R2
  ```
  Chapter 1 programs have no prologue. From chapter 8, every program
  starts with `book/lib/scrt.asm` (section 3), which ends in `SEP R3` to
  `MAIN`.
- **Order inside a program:** header, constants, startup, `MAIN`, the
  program's own subroutines, shared routines, then data and variables.
  Variables are labelled bytes in the program (`COUNT: .db 0`) in chapters
  1-16; chapter 17 moves them to page 0x78.
- **Short branches** must stay in their 256-byte page; the assembler stops
  with "crosses page". Fix that with `.page` before the routine or with a
  long branch, and say which in the text if the reader will meet it. Never
  edit a shared routine to fix it.

### 2.4 Time

These are the book's units. Use exactly these words and numbers.

- **Clock:** 1.79 MHz (1,789,773 Hz).
- **Machine cycle:** 8 clocks, 4.47 µs.
- **Instruction time:** 2 machine cycles, 16 clocks, 8.94 µs. Almost every
  1802 instruction takes one instruction time. The exceptions are the
  0xC0-0xCF group (long branches, long skips, and `NOP`, which is 0xC4):
  3 machine cycles, 24 clocks, 13.4 µs, which the book writes as **1.5
  instruction times**. 111,861 instruction times make a second.
- **Frame:** one picture of the card's 59.94 Hz output: 16.68 ms, 3,732
  machine cycles, **1,866 instruction times**. Use "frame" for this only.
- Counts in prose are in instruction times ("the loop costs 3 instruction
  times a pass"). Write "instruction time" (no hyphen, also as an
  adjective: "1,866 instruction times"). Never "tick", "T-state", "clock"
  for a count, or bare "cycle".
- Fixed costs the book quotes (all measured by `book/test/lib.test.mjs` or
  computed here; use these values):
  - an SCRT call and return: 33 instruction times of overhead (`SEP R4`
    and CALL 18, `SEP R5` and RET 15);
  - `DELAY` with D = n: 1 + 1,120 n + 1 instruction times, 10.01 ms per
    unit;
  - one bit from `PUTC`: 93 instruction times, 831 µs, 1,202.8 baud (0.2 %
    fast); one `PUTC` call including the call: 958 instruction times
    (8.56 ms), so about 117 characters a second, two a frame;
  - `PUTHEX`: 1,996 instruction times with its calls;
  - `OUT` of one byte: 1 instruction time; 9,600 bytes by `OUT` take 9,600
    instruction times, more than five frames.

### 2.5 Glossary: the fixed terms

Use these words for these things, and no synonyms.

| Term | Means | Not |
|---|---|---|
| the 1802 | the CDP1802 CPU (first mention "the RCA CDP1802") | "the chip", "the processor" more than occasionally |
| AVI ELF II, the ELF II | the computer (always capitals) | Elf, ELF2, Elf II |
| the card | the COSMAC VDP | the VDP board, the GPU |
| the emulator | the browser page | the simulator |
| the model | the project's reference model in `model/` | |
| D | the 1802's 8-bit accumulator (call it "D" after chapter 3 defines it) | the accumulator, A |
| DF | the 1-bit carry/borrow flag (defined in chapter 3, used fully in chapter 5) | the carry flag, C |
| P, X | the 4-bit registers that name the program counter and the data pointer | |
| R(P), R(X), M(R(X)) | the register P or X names; the byte that register addresses (RCA's notation, introduced in chapter 3) | |
| program counter | the register P names | instruction pointer |
| stack pointer | R2 | SP |
| byte, nibble | 8 bits, 4 bits | nybble, octet |
| page | 256 bytes with the same high address byte | block |
| short branch, long branch, skip | 2-byte, 3-byte branches; the skip instructions | jump |
| subroutine | code entered by a call | function, procedure |
| SCRT | RCA's standard call and return technique (chapter 8) | |
| fast call | calling a subroutine with a bare `SEP Rn` | |
| link register | R6 under SCRT | |
| hex display, keypad, IN button (IN), Q LED | the ELF II's front panel | LEDs, buttons |
| the Q terminal | the card's decoder of serial text sent on Q | the serial port, UART |
| data port, control port | ports 2 and 3 | |
| select | write a register number to the control port | address |
| stream register | VDATA0, VDATA1, PAL_DATA: the selection stays on them | |
| VRAM | the card's 256 KB | video memory |
| layer (L0, L1), map, map entry, tile, bitmap | as SPEC 2 | sprite (the card has none) |
| palette, palette entry, palette bank | as SPEC 2.2 | color table, CLUT |
| vertical blank | lines 480-524; "the vertical blank" as an event is its start | vblank in prose (STATUS bit VBLANK is fine) |
| shadowed register | a register whose writes apply at the next vertical blank | |
| blitter, blit | the card's copy/fill engine; one operation of it | |
| metacell | SNAKE's 16 x 16 cell of 2 x 2 tiles, drawn by one blit | |
| window, backdrop | the WINDOW rectangle and the color outside it | |
| instruction time, machine cycle, frame | section 2.4 | tick, T-state |
| listing | a program as printed on the page | |

Spelling: American ("color", "center"). Register and label names as the
hardware and code spell them.

---

## 3. The shared routines

The assembler has no include, so every program is self-contained, and
routines that several chapters use are copied **unchanged** from
`book/lib/`. These files are written and tested
(`book/test/lib.test.mjs`); a chapter that uses one pastes the whole file,
comments included, and its test calls `assertLib(src, name)` to prove the
copy is exact. Do not edit them; if a routine does not suit, write your own
under another name and say why in the text. The chapter in the "From"
column is the one that explains the routine line by line; later chapters
use it with a sentence and a back-reference ("`PUTC` from chapter 9").

All of them are SCRT subroutines: call with `SEP R4` followed by
`.db HIGH(NAME), LOW(NAME)`, return with `SEP R5`, entered and left with
X = 2. All may change RE and RF.

| File | Routines | From | Takes | Gives | Also changes |
|---|---|---|---|---|---|
| `scrt.asm` | startup, `CALL`, `RET` | 8 | (startup: nothing; jumps to `MAIN` with R2 = 0x7FFF, R4, R5 set, X = 2, interrupts off) | D carried through calls and returns | RF.1 |
| `delay.asm` | `DELAY` | 8 | D = hundredths of a second (0 = 256) | | RE, RF |
| `keyed.asm` | `KEYED`, byte `KEYB` | 8 | | D = last key + 1 if the keypad byte changed since the last call, else 0 | RE, RF, M(R2) |
| `rand.asm` | `RAND`, two bytes `SEED` | 8 | | D = a random byte (xorshift16, SNAKE's sequence) | RE, RF |
| `putc.asm` | `PUTC`, constant `BITN` | 9 | D = a character | (Q off afterwards) | RE, RF, Q |
| `print.asm` | `PRINT`, `PUTS` | 9 | `PRINT`: a zero-ended string right after the call's two address bytes; `PUTS`: R8 = a zero-ended string | `PRINT` returns past the 0; `PUTS` leaves R8 past the 0 | RE, RF; `PUTS` R8 |
| `puthex.asm` | `PUTHEX`, `PUTDIG` | 10 | D = a byte (`PUTDIG`: 0-15) | | RE, RF, M(R2) |
| `incd.asm` | `INCD` | 10 | RA = the last of a run of ASCII digits | the digits plus one | RA (moves left with each carry) |
| `card.asm` | constants only | 12 | | the card's register numbers and STATUS bits by their SPEC names | |
| `wregs.asm` | `WREGS` | 12 | RA = a table `[register, count, count bytes]..., 0xFF` (count 0 = 256) | RA at the 0xFF | RF |
| `vram.asm` | `SETADDR`, `STREAM` | 12 | `SETADDR`: D = VRAM address bits 16-23, RC = bits 0-15; `STREAM`: RA = bytes, RB = how many groups of 8 | `SETADDR` leaves VDATA0 selected; `STREAM` leaves RA past the bytes, RB = 0 | RF; RA, RB |
| `waitvb.asm` | `WAITVB`, `BWAIT` | 13 (`BWAIT`: 16) | | `WAITVB` returns at the start of the next vertical blank; `BWAIT` when the blitter is idle | M(R2) |

`PRINT` with a CR LF: `.db "TEXT", 13, 10, 0`. There is no separate CRLF
routine.

Which file needs which: `print.asm` and `puthex.asm` need `putc.asm`;
`vram.asm`, `waitvb.asm` and anything using the card's register names
need `card.asm`. Programs before chapter 8 cannot use any of these (they
have no SCRT); chapters 4-7 write the same ideas inline, and chapter 8
packages them, so the code the reader met inline should be recognizably
the same as the `lib` version (chapter 4's delay loop is `DELAY`'s inner
loop, chapter 6's change test is `KEYED`'s, chapter 5's xorshift is
`RAND`'s arithmetic).

Routines a chapter defines for its own use, and later chapters may reuse
by copying from that chapter's example file, are listed in the chapter's
entry under "Defines". If you reuse one, copy it exactly and cite the
chapter.

---

## 4. The page

### 4.1 Files

- `book/out/<slug>.html`: the chapter, one self-contained HTML file.
- `book/out/img/<slug>/`: its PNG images, if any (screenshots from the
  model). Prefer inline SVG for diagrams. Generate PNGs with a script
  `book/tools/<slug>-figs.mjs` that uses the harness's `savePNG`, so they
  can be made again; the tests do not run it.
- `book/examples/<slug>/<name>.asm`: every program on the page, byte for
  byte (section 5). Exercise solutions are `ex<N>-<name>.asm`.
- `book/test/<slug>.test.mjs`: the chapter's test.
- `book/out/book.css` is a copy of `book/book.css`, made by the build; pages
  link `book.css` relatively. Do not edit `book/book.css`. A page may add a
  small `<style>` in its head for anything missing (keep it under 30
  lines, use the CSS variables `--ink --muted --rule --green --red
  --panel`, and work in light and dark).
- `book/out/index.html` (the contents) is written in the review pass, not
  by chapter writers.

### 4.2 Structure

Every chapter has the same skeleton as the SNAKE chapter: a dark header
with a kicker, the h1 and a standfirst, and a figure beside them; a sticky
nav of the sections; sections in `.wrap > .col`; listings; exercises as
the last section; a footer with the previous / contents / next links; the
listing script at the end. Copy this skeleton and fill it in:

```html
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Branches, loops and time · Programming the 1802</title>
<meta name="description" content="Chapter 4 of a book on programming the RCA CDP1802 on an AVI ELF II: ...">
<link rel="preconnect" href="https://fonts.googleapis.com">
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Fraunces:opsz,wght@9..144,600;9..144,800&family=Literata:ital,opsz,wght@0,7..72,400;0,7..72,600;1,7..72,400&family=JetBrains+Mono:wght@400;600&display=swap">
<link rel="stylesheet" href="book.css">
</head>
<body>
<header>
 <div class="wrap">
  <div class="hero">
   <div>
    <div class="kicker">Chapter 4 · Part I: The bare machine</div>
    <h1>Branches, loops and time</h1>
    <p class="stand">One or two sentences: what the reader will be able to
    do by the end, said concretely. <b>Bold</b> marks one key phrase at most.</p>
   </div>
   <figure class="shot">
    <svg viewBox="0 0 640 360" role="img" aria-label="...">...</svg>
    <figcaption>One sentence.</figcaption>
   </figure>
  </div>
 </div>
</header>

<nav><div class="wrap scroll">
 <a href="#loops">Loops</a><a href="#time">Counting time</a><a href="#exercises">Exercises</a>
</div></nav>

<main>
<section id="loops"><div class="wrap"><div class="col">
 <h2>A loop that counts</h2>
 <p>...</p>
 <div class="listing" data-file="count.asm" data-cap="Listing 4.1, count.asm. One sentence on what it does."><pre>; count.asm (chapter 4): ...
        .org 0
        ...</pre></div>
 <p>...</p>
</div></div></section>

<section id="exercises"><div class="wrap"><div class="col">
 <h2>Exercises</h2>
 <ol class="ex">
  <li><p>Question.</p>
   <details><summary>Answer</summary><p>...</p></details></li>
  <li><p>Write a program that ...</p>
   <details><summary>A solution</summary>
    <div class="listing" data-file="ex2-name.asm" data-cap="Exercise 4.2, a solution."><pre>...</pre></div>
   </details></li>
 </ol>
 <p>One optional short paragraph: what chapter 5 needs from this one.</p>
</div></div></section>
</main>

<footer><div class="wrap"><div class="col">
 <p><a href="ch03-registers.html" rel="prev">← Chapter 3: Registers, P and X</a> · <a href="index.html">Contents</a> · <a href="ch05-arithmetic.html" rel="next">Chapter 5: Arithmetic in D →</a></p>
 <p>The programs in this chapter are in <code>book/examples/ch04-branches/</code> in the COSMAC VDP repository. They run in the <a href="https://jhitesma.github.io/cosmac-vdp/emulator/">emulator</a> and on an AVI ELF II; every number quoted here was measured on the project's reference model.</p>
</div></div></footer>

<script>
{
for (const box of document.querySelectorAll('.listing')) {
 const pre = box.querySelector('pre'), raw = pre.textContent;
 const esc = t => t.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
 pre.innerHTML = raw.split('\n').map(line => {
  const i = line.indexOf(';');
  let code = i < 0 ? line : line.slice(0, i), com = i < 0 ? '' : line.slice(i);
  code = esc(code).replace(/^([A-Z_0-9]+:)/, '<span class="l">$1</span>');
  return code + (com ? `<span class="c">${esc(com)}</span>` : '');
 }).join('\n');
 const cap = document.createElement('div'); cap.className = 'cap'; cap.textContent = box.dataset.cap; box.append(cap);
 const b = document.createElement('button'); b.type = 'button'; b.textContent = 'Copy';
 b.addEventListener('click', async () => {
  try { await navigator.clipboard.writeText(raw); b.textContent = 'Copied'; }
  catch { b.textContent = 'Select and copy'; }
  setTimeout(() => (b.textContent = 'Copy'), 1600);
 });
 box.prepend(b);
}
}
</script>
</body>
</html>
```

Rules for the page:

- **Kicker:** `Chapter N · Part I: The bare machine`, `Part II: A serial
  console` or `Part III: Video` (the middle dot is U+00B7 with a space each
  side). SNAKE's is `Chapter 18 · Part III: Video`.
- **Title element:** `<chapter title> · Programming the 1802`.
- **The hero figure** is required: an inline SVG (the front panel, a
  register diagram, a timing diagram) or a PNG from the model
  (`<img src="img/<slug>/x.png" width="640" height="480" alt="...">`).
  The `.figs` row of four numbers that SNAKE has is optional; if used,
  exactly four items.
- **Sections:** 6 to 12, each a `<section id="short-id">` with an h2, and
  one nav link each, in order. The last is always `id="exercises"`, h2
  "Exercises". No section headed "Summary", "Introduction", "Wrapping up",
  "Why this matters" or the like.
- **Listings:** `<div class="listing" data-file="NAME.asm" data-cap="...">`
  for a whole program, `data-from="NAME.asm"` for an excerpt (a run of
  whole lines of that file), `data-kind="other"` for anything that is not a
  book program (a hex dump, an assembler error, the Q terminal's output).
  The `<pre>` starts with the first character of the first line (no
  newline after `<pre>`) and ends with the last character of the last line
  (no newline before `</pre>`); escape `&`, `<` and `>` as `&amp;`, `&lt;`,
  `&gt;`. No markup inside `<pre>`; the script adds the colors.
- **Captions:** `Listing N.M, name.asm. One or two sentences.` for
  programs, numbered in order within the chapter; `Excerpt from name.asm.
  ...` for excerpts; `Exercise N.K, a solution.` for solutions.
- **After each complete program**, a paragraph says what to do at the
  keyboard and what appears ("Press 4 and 6, then IN: the display shows
  `46` and Q lights"). That is the claim the test checks.
- **Instruction tables:** when a chapter introduces instructions, it gives
  them in a table with columns Instruction, Opcode, What it does, Machine
  cycles, using RCA's notation in the third column (`M(R(X)) → D; R(X) +
  1 → R(X)`), with every new instruction of the chapter in it.
- **Figures:** `<figure>` with an SVG (`role="img"` and an `aria-label`
  that says what it shows) or an `<img>` with width, height and alt, and a
  `<figcaption>`. SVG text uses `font-family="JetBrains Mono, monospace"`
  for code and `Literata, serif` for words, and `currentColor` so it works
  in dark mode; accent green `#3aa655`.
- **Links:** to other chapters by their file name (`ch08-subroutines.html#scrt`);
  to SPEC.md as
  `https://github.com/jhitesma/cosmac-vdp/blob/main/SPEC.md`; to the
  emulator by its URL.
- **Exercises:** `<ol class="ex">`, four to eight items: some that check
  understanding (answers in `<details><summary>Answer</summary>`), at
  least one that has the reader write a program (a tested solution in
  `<details><summary>A solution</summary>` with a listing), and one harder
  problem that stretches (a solution or a substantial hint).
- **Length:** 4,000 to 7,000 words of prose (listings not counted), three
  to eight complete programs, not counting exercise solutions.

---

## 5. Tests

`node --test book/test/` must pass. Each chapter adds
`book/test/<slug>.test.mjs`, which:

1. assembles every file in `book/examples/<slug>/` with the harness's
   `build()` (which also refuses duplicate names and bytes outside 32K),
   and runs each one;
2. checks on the model every claim the text makes about what a program
   does: the hex display after given keys and IN presses, the Q terminal's
   text, the card's registers, VRAM, palette or pixels, the memory a
   program leaves, and every time or count the prose quotes (to the
   instruction time where the text says an exact number; within the stated
   precision where it rounds);
3. calls `checkListings('<slug>')` once `book/out/<slug>.html` exists, so
   every listing on the page is byte-identical to its example file (write
   the page last, or skip that test with `{ skip: !existsSync(...) }`
   while drafting; it must run and pass when you hand in);
4. calls `assertLib(src, name)` for each shared routine a program copies;
5. checks exercise solutions the same way.

### The harness, `book/test/harness.mjs`

```js
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { elf, example, examples, lib, build, checkListings, assertLib,
         FRAME_IT, MC_PER_S } from './harness.mjs';

const e = elf(example('ch06-keypad', 'echo.asm'));   // a fresh ELF II, program loaded
e.keys('46');            // press 4, then 6, each followed by 6 frames
e.pressIN();             // IN held 3 frames, released, 3 more frames
assert.equal(e.hex, 0x46);
```

The `Elf` object:

| Member | What |
|---|---|
| `elf(src, { switches, ram, qterm })` | build and load `src`; a new machine |
| `example(slug, name)`, `examples(slug)`, `lib(name)` | read a chapter's example, list them, read a shared routine |
| `build(src)` | assemble as the emulator does; throws on duplicates and bytes at 0x8000 and above |
| `run({ mc } / { it } / { us } / { ms } / { s } / { frames })` | run for that long |
| `until(fn, { frames })`, `untilPC(label)`, `untilIdle()` | step until a condition (default limit 600 frames); return whether it happened |
| `cyclesBetween(fromLabel, toLabel)` | machine cycles from reaching one to reaching the other (halve for instruction times) |
| `work({ waitFrom, waitTo, frames })` | instruction times of work in each frame, excluding time with the PC in [waitFrom, waitTo) |
| `key(k)`, `keys('946', { gap })`, `switches(byte)` | the keypad (shifts the INP 4 byte); `switches` sets the byte outright (the emulator's toggle switches; never a reader action) |
| `pressIN(frames, after)`, `holdIN(down)` | the IN button |
| `hex`, `hexLog` | the display now; every `OUT 4` with its machine cycle |
| `q`, `qLog` | Q now; every change of Q with its machine cycle |
| `term`, `termBytes` | everything the Q terminal has decoded, as a string and as bytes |
| `mc`, `it`, `us`, `frames`, `idle`, `pc`, `d`, `df`, `r(n)` | time and CPU state |
| `sym(name)`, `peek(addr or label, len)`, `poke(addr, ...bytes)` | symbols and memory |
| `outside` | memory accesses at 0x8000 and above (assert 0) |
| `reg(n)`, `active(n)`, `vram`, `pal` | the card's registers (as written / as on screen), VRAM, palette |
| `screenText(row, col, len, { base, stride })`, `screenLines()` | characters from a text map (default the power-on one at 0x00000) |
| `render()`, `pixel(x, y)`, `savePNG(path)` | the picture with the registers as they are now |
| `checkListings(slug)`, `assertLib(src, name)` | the page against the examples; a shared routine copied exactly |

Notes:

- The model draws the picture only when `render()` is called, from the
  registers and VRAM at that moment, so a test of a palette effect
  should render at the frame it means.
- Q in Part I: the Q terminal is on in the emulator and in the harness. A
  Q pulse of a few milliseconds decodes as a garbage character on the
  card's screen; blinks of 100 ms and more give framing errors and print
  nothing. Part I programs blink slowly, and their tests assert
  `e.term === ''`.
- In Part III, Q stays off (SNAKE does the same): the Q terminal writes
  into the power-on text map, which Part III programs use.
- Do not test the emulator page itself; the model is what it runs.

---

## 6. The chapters

Seventeen chapters and SNAKE. "Introduces" lists what the chapter
explains; everything earlier chapters introduced may be used without
explanation. A chapter must not use an instruction or idea that a later
chapter introduces, except where its entry says so (then with one
sentence and a forward reference). Program names are fixed; their exact
behavior is fixed where the entry says so (the tests of later chapters do
not depend on them, but the text of later chapters may refer to them by
name). The writer may add programs and exercises.

### Part I: The bare machine

The hex display, the keypad, IN and Q. The card is in the emulator but
unused, except that its screen shows the power-on banner.

#### Chapter 1 · ch01-binary-hex · Binary, hex and the byte

- **Goals:** read and write numbers in binary, hex and decimal and
  convert between them; know what a bit, nibble, byte and address are;
  see that a program is bytes in memory; run a first program in the
  emulator and know what each part of the emulator is.
- **Introduces:** bits and place value; binary; hex digits as four bits;
  bytes (0-255, 0x00-0xFF), nibbles; 16-bit addresses (64 KB of address
  space, 32 KB of RAM on the ELF II); memory as numbered bytes; machine
  code as bytes; the notation of section 2.1; the emulator tour (editor,
  Ctrl+Enter, the hex display, Q LED, Step, Reset, register panel, the
  Listing tab); how a real ELF II gets a program (LOAD mode per its manual,
  or the card's loader). Five instructions, met first as bytes: `0x64`
  `OUT 4`, `0x7B` `SEQ`, `0x7A` `REQ`, `0x00` `IDL`, `0x30` `BR`. The trick
  that makes the first programs work: at reset X = P = 0, so `OUT 4` sends
  the byte after itself (R0 points there) and steps past it. Only `.org`
  and `.db` of the assembler, explained in a few lines (chapter 2 does the
  rest).
- **Programs:**
  - `show42.asm`: `.db 0x64, 0x42, 0x00`. The display shows `42`; the CPU
    stops at `IDL`.
  - `qon.asm`: `SEQ` then `IDL` as bytes: the Q LED lights.
  - `walk.asm`: eight `OUT 4` + byte pairs showing `01 02 04 08 10 20 40
    80`, then `BR` to itself. Run with Step: each press shows the next
    power of two, one bit moving left. At full speed only `80` is seen
    (the eight `OUT`s take eight instruction times, 72 µs).
  - `walk2.asm`: the same program written with mnemonics, which assembles
    to the same bytes (the test checks they are identical).
- **Exercises:** conversions both ways; the largest value in a nibble, a
  byte, 16 bits; what a given byte sequence shows; write a program that
  shows a two-digit date; harder: the same eight values in 16 bytes but
  counting down, and why a ninth `OUT 4` immediate of `0x100` cannot exist.
- **Defines:** nothing reused.

#### Chapter 2 · ch02-assembler · What an assembler does

- **Goals:** hand-assemble a short program from an opcode table; know what
  an assembler does with labels, constants and expressions in its two
  passes; read the listing; read and fix the assembler's errors.
- **Introduces:** the opcode format of the 1802, high nibble I (what) and
  low nibble N (which register or port), so most instructions are one
  byte; mnemonics; hand assembly; labels and the two passes; `NAME =
  value`; expressions, `HIGH()` and `LOW()`; `.org`, `.db` with numbers and
  strings, `.page`; comments; the listing (address, bytes, source); the
  errors "unknown", "crosses page", "port outside 1-7", "LDN R0 is IDL",
  "is not defined", and the harness's duplicate-name refusal. The short-
  branch page rule (2-byte branches hold only the low address byte).
  Instructions: `LDI`, `PHI`, `PLO`, `SEX`, `STR`, and `OUT n` from memory
  in general (`OUT 4` sends M(R(X)) and adds one to R(X)). The chapter 2-7
  prologue (section 2.3) and the idiom `STR R2 / OUT 4 / DEC R2`.
  Chapter 3 explains registers properly; here they are "sixteen 16-bit
  registers, R0 to RF, of which a program uses a few as pointers".
- **Programs:**
  - `handasm.asm`: a short program written twice, as `.db` bytes from the
    opcode table and as mnemonics (the test checks the two assemble to the
    same bytes).
  - `table.asm`: R7 set to a table with `HIGH`/`LOW`, `SEX R7`, then eight
    `OUT 4`: each sends the next table byte (Step shows them). The first
    look at the streaming idiom SNAKE uses to feed the card.
  - `poke.asm`: the prologue, then `LDI` / `STR R2` / `OUT 4` / `DEC R2` to
    show computed values; ends in `IDL` with the display at `A5`.
  - `errors.asm` is not a file: the broken source and the assembler's
    messages are shown as `data-kind="other"` listings, and the test
    asserts `build()` throws each message quoted.
- **Exercises:** hand-assemble a given listing; find the errors in a given
  source; what `HIGH(0x1234 + 0x10)` is; write a program that shows five
  values from a table at 0x0100 (with `.org`); harder: arrange code so a
  short branch would cross a page, and fix it two ways.
- **Defines:** the chapter 2-7 prologue.

#### Chapter 3 · ch03-registers · Registers, P and X

- **Goals:** know the 1802's programming model and what sets it apart:
  any of 16 registers can be the program counter and any can be the data
  pointer; move bytes between D and the register halves; count with a
  16-bit register; watch it all with Step and the register panel.
- **Introduces:** D (the accumulator), DF (a one-bit flag, carry and
  borrow, detail in chapter 5), R0-RF, the halves `.0` and `.1`, P and X,
  T, IE, Q; RCA's notation R(P), R(X), M(R(X)); why one-byte instructions
  with a register in N make the instruction set small and regular, and
  what it lacks (no call, no stack instructions as such, no compare, no
  index addressing). Instructions: `GLO`, `GHI`, `INC`, `DEC`, `LDN`,
  `LDA`, `SEP` (as "change which register is the program counter", with a
  demonstration; its use for subroutines waits for chapter 8). `LDN R0`
  does not exist (it is `IDL`).
- **Programs:**
  - `count16.asm`: R7 counts up for ever; its high byte goes to the
    display every pass. At 1.79 MHz the display steps about 70 times a
    second (the text gives the exact count from the loop length; the test
    measures the interval between changes).
  - `walk3.asm`: `LDA` walks a table into the display; `LDN` vs `LDA`.
  - `swap.asm`: swap R7 and R8 through D; check with Step.
  - `twopc.asm`: R0 runs a few instructions, `SEP R3` hands over to code
    at R3, `SEP R0` hands back; the display shows which ran. The register
    panel shows R0 frozen while R3 runs.
- **Exercises:** what registers hold after a given sequence; why `INC R7`
  is a 16-bit count but `GLO R7 / ADI 1` would not be (looking ahead,
  just as a puzzle with `INC` only); write a program that counts R8 down
  from 0x0300 and shows R8.1; harder: a program where two "program
  counters" take turns, each running a different count.
- **Defines:** nothing reused.

#### Chapter 4 · ch04-branches · Branches, loops and time

- **Goals:** write loops and decisions; count instruction times; build a
  delay of a given length exactly; use IN and Q.
- **Introduces:** every branch and skip: `BR`, `SKP` (= `NBR`), `BZ`,
  `BNZ`, `BDF`, `BNF` (DF set by `SHR`/`SHL` only as needed here; chapter 5
  explains DF fully), `BQ`, `BNQ`, `B1`-`B4`, `BN1`-`BN4`; `LBR`, `LBZ`,
  `LBNZ`, `LBDF`, `LBNF`, `LBQ`, `LBNQ`; `LSKP`, `LSZ`, `LSNZ`, `LSDF`,
  `LSNF`, `LSQ`, `LSNQ`, `LSIE`; `NOP`. The page rule again in practice.
  Time: section 2.4's units, the 1.5 instruction times of the 0xC_ group,
  computing a loop's time, nested loops, the error of a delay. IN on EF4:
  waiting for a press, for a release. Q as an output you can see.
- **Programs:**
  - `blink.asm`: Q on for half a second, off for half a second, for ever.
    The test measures the period from `qLog` and checks the text's figure
    (to the instruction time) and that `term` is empty.
  - `seconds.asm`: the display counts seconds in hex, from a delay loop
    computed in the text (its error quoted and checked).
  - `presses.asm`: the display counts IN presses (wait for press, wait for
    release).
  - `reaction.asm`: Q lights two seconds after start; press IN as fast as
    you can; the display shows the time in hundredths of a second (hex).
    The test presses IN at a known time and checks the value.
  - `skips.asm`: a short demonstration of a long skip replacing a branch
    around one instruction, with its cost.
- **Exercises:** time of a given loop; which branch to use in a given
  case; why a short branch is cheaper than a long one but cannot always be
  used; write a program that blinks Q faster while IN is held; harder: a
  delay of exactly 1/60 s, with the arithmetic and its remaining error.
- **Defines:** the inner delay loop `DEC / GLO / BNZ` that `DELAY`
  packages in chapter 8.

#### Chapter 5 · ch05-arithmetic · Arithmetic in D

- **Goals:** add, subtract, compare and do logic in D; use DF for carries
  and borrows; work with signed numbers; do 16-bit arithmetic a byte at a
  time; multiply by shifting and adding; make pseudo-random numbers.
- **Introduces:** `ADD`, `ADI`, `ADC`, `ADCI`, `SD`, `SDI`, `SDB`, `SDBI`,
  `SM`, `SMI`, `SMB`, `SMBI`, `AND`, `ANI`, `OR`, `ORI`, `XOR`, `XRI`,
  `SHL`, `SHLC`, `SHR`, `SHRC`, `LDX`; the memory operand M(R(X)) (why the
  1802's arithmetic reads memory, and `STR R2` then `ADD` as the way to add
  two values held in registers); DF as carry, and as "no borrow" after
  subtraction (DF = 1 means no borrow, the opposite of many CPUs); the
  "subtract from" instructions `SD`/`SDI`; two's complement and signed
  comparison; comparing by subtracting (`SMI` then `BDF`/`BZ`); masks;
  16-bit add and subtract; multiplication by shift-and-add; decimal digits
  on the hex display (counting so the display reads like decimal, with no
  decimal-adjust instruction); the xorshift16 random generator with the
  shift-by-7-and-9-as-one-shift-and-a-byte-swap explanation (SNAKE's
  "RAND" arithmetic, inline here).
- **Programs:**
  - `add16.asm`: adds two 16-bit constants; the display shows the high
    byte, then (after IN) the low; DF shows on Q.
  - `mul8.asm`: 8 x 8 -> 16 multiply by shift-and-add of two constants
    from the source; result high then low on the display with IN between.
    The test checks several products by poking the constants.
  - `decimal.asm`: the display counts 00 to 99 once a second, so it reads
    as decimal.
  - `xorshift.asm`: each IN press shows the next random byte; the test
    checks the sequence against the xorshift16 formula from seed `AC E1`.
  - `signed.asm`: compares two signed bytes and shows which is larger.
- **Exercises:** DF after given operations; two's complement by hand;
  why `SD` exists; write a program that adds the decimal digits of a byte
  for the display; harder: 16 x 16 -> 32 multiply, or an 8-bit divide with
  remainder by shift-and-subtract (its solution feeds chapter 10).
- **Defines:** the xorshift arithmetic that `RAND` packages.

#### Chapter 6 · ch06-keypad · The keypad and the IN button

- **Goals:** read the ELF II's keypad as the hardware really delivers it;
  tell keys apart with no key-down signal; enter a byte as the ELF II's own
  front panel does (two keys and IN); write a small game.
- **Introduces:** `INP n`, and its side effect: it stores the byte at
  M(R(X)) as well as in D (so X must point somewhere harmless); the
  keypad's hardware as section 1 describes it (MM74C922 and 74C173, no
  key-down line), the layout, and what the emulator's keypad does to the
  byte (its switches, for other Elfs, are left alone); two ways to read it: (a) a key is a change of the
  byte, compared with the byte last seen (`KEYED`'s logic, inline here),
  with the consequence that the third press of the same key in a row is
  invisible; (b) two keys then IN make a byte, read whole when IN is
  pressed, where repeats do not matter (that is how a data byte is entered
  in every later chapter); splitting a byte into nibbles and joining them;
  the keypad's cross 9 4 6 1.
- **Programs:**
  - `echo.asm`: the display always shows the INP 4 byte. Press 4 and 6:
    `46`.
  - `keycount.asm`: the display counts key events detected by change;
    pressing 7 three times counts two (the text explains why; the test
    shows it).
  - `enter.asm`: two keys and IN store a byte at the next address from
    0x0100 up, and the display shows how many are stored; IN with no new
    key ends, and the stored bytes replay on the display one per second.
  - `hilo.asm`: guess-the-number. The program picks a random byte (the
    chapter 5 xorshift, seeded by counting how long the player takes to
    press IN at the start). Each guess is two keys and IN. The display
    then shows the number of guesses so far in the high digit and `A`
    (too high, "above") or `B` (too low, "below") in the low digit; a hit
    shows the guess and lights Q. The test plays a binary search and
    checks every display value.
  - `cross.asm`: 9 4 6 1 move a "dot" on the display: the high digit is a
    row 0-3, the low digit a column 0-3, starting at `11`.
- **Exercises:** the INP 4 byte after a key sequence; which key sequences
  are invisible under change detection; write a program that shows the
  sum of two bytes entered with IN; harder: design a way to enter four
  identical hex digits under change detection alone, and code it.
- **Defines:** the change test that `KEYED` packages.

#### Chapter 7 · ch07-memory · Memory, tables and the stack

- **Goals:** use registers as pointers to walk, copy and search memory;
  look values up in tables; keep a stack; lay out data on a 32 KB ELF II.
- **Introduces:** `LDXA`, `STXD`, `IRX` (with `LDN`, `LDA`, `STR`, `LDX`
  revisited as addressing modes: the 1802 has only register-indirect
  addressing, with or without post-increment, and X-indirect with
  post-decrement for storing); the stack convention (R2 at the first free
  byte, `STXD` pushes, `IRX` + `LDX` pops; push several, pop in reverse);
  tables and lookup (a byte indexed by adding to a table's low address
  inside one page, and why tables are aligned to a page with `.page`);
  16-bit pointer arithmetic across pages; a two-dimensional grid with
  64-byte rows, whose address is pure bit arithmetic (SNAKE's grid,
  introduced small: a 8 x 8 grid, cell (r, c) at GRID + 64 r + c); the
  ELF II's memory map as the book uses it (program from 0x0000, data
  after it, stack down from 0x7FFF).
- **Programs:**
  - `sum.asm`: sums a table of 16-bit values; shows the total.
  - `copy.asm`: copies a block, then a reversed copy, then checks them;
    shows `00` for success (the test also checks memory).
  - `squares.asm`: a key 0-F shows its square from a page-aligned table
    (`0F` gives `E1`).
  - `stack.asm`: push the keys of an entered sequence, then pop and show
    them in reverse, one per second.
  - `grid.asm`: an 8 x 8 grid at 0x7000 with 64-byte rows; 9 4 6 1 move a
    marker, the cell's address shows on the display (row and column in
    the two digits), and IN marks the cell; the test checks the grid
    bytes.
- **Exercises:** the address of cell (r, c) for given values; what a
  sequence of `STXD` and `IRX`/`LDX` leaves; write a program that finds
  the largest byte in a table; harder: a "memory tape": record keypad
  key events with their times (in hundredths) and play them back with the
  same timing on the display.
- **Defines:** nothing in `lib`; `GRID + 64 r + c` as an idea that
  chapters 16, 17 and SNAKE use.

#### Chapter 8 · ch08-subroutines · Subroutines without a call instruction

- **Goals:** call and return with `SEP` alone, and see its limits; use
  RCA's SCRT for nesting calls; pass arguments in D, in registers and
  inline after the call; build programs from the shared routines; write
  Part I's closing game.
- **Introduces:** the fast call (`SEP Rn` into a routine, `SEP R3` back,
  the `SEP R3` placed just before the entry label and the routine ending
  with `BR NAME-1` so the register is left pointing at the entry again),
  and its limits (no nesting, one register per routine); moving the main
  program to R3, the startup block `book/lib/scrt.asm` line by line; CALL
  and RET line by line: the link register R6 saved on the stack, the two
  inline address bytes read with `LDA R6`, D carried in RF.1, the 33
  instruction times a call costs; inline arguments (read with `LDA R6`,
  as `PRINT` will); register conventions of section 2.2 as a contract;
  `DIS` in the startup (one sentence: it sets X and P from the byte after
  it and turns interrupts off; chapter 13 explains). Packages the earlier
  inline code as `DELAY`, `KEYED` and `RAND`, which from now on are copied
  from `book/lib`.
- **Programs:**
  - `fastcall.asm`: a fast-call subroutine that shows D on the display and
    waits; the main program calls it with `SEP R7` several times.
  - `nested.asm`: SCRT, three levels deep, each level adding to D and
    showing it; the test checks the display sequence and that R2 is back
    at 0x7FFF.
  - `inline.asm`: a subroutine `SHOWN` that reads its arguments inline:
    `SEP R4 / .db HIGH(SHOWN), LOW(SHOWN) / .db value, hundredths`, shows
    the value for that time and returns past them.
  - `libdemo.asm`: `KEYED`, `RAND` and `DELAY` together: each key shows a
    new random byte for a second.
  - `echoes.asm`: Part I's closing game, a memory game in the manner of
    Simon. The display shows a sequence of keys 0-F, one every 0.6 s, the
    sequence a key longer each round; the player repeats it on the keypad
    (read with `KEYED`). The sequence is drawn with `RAND` so that no key
    equals the one before it, which is exactly what makes every press
    visible to change detection (the text makes that point). A mistake
    shows `EE` and the round reached; IN starts again. The test plays
    rounds correctly and checks the display, then makes a mistake.
- **Exercises:** cost of a given call chain; why a fast-call routine
  cannot call another the same way; what breaks if a subroutine leaves X
  at RA; write a subroutine with two inline arguments that shows their
  sum; harder: a recursive subroutine (for example, counting the moves of
  a 4-disk Tower of Hanoi on the display), and the stack depth it needs.
- **Defines:** in `lib`: `scrt.asm`, `delay.asm`, `keyed.asm`,
  `rand.asm` (section 3). The fast-call shape (`SEP R3` before the entry,
  `BR NAME-1`), used again in chapter 17 and SNAKE.

### Part II: A serial console

The ELF II talks to a terminal by switching Q on and off; the card's Q
terminal decodes it and shows the text. Input stays on the keypad.

#### Chapter 9 · ch09-serial · Bits down a wire: serial on Q

- **Goals:** know asynchronous serial (start bit, eight data bits LSB
  first, stop bit; 8N1; baud) and why it is a timing problem; send it by
  bit-banging Q with exact timing; print text.
- **Introduces:** serial framing, 8N1, baud rates, the inverted sense on
  Q (Q on = start bit and 0, as an RS-232 driver on Q would make it; SPEC
  3.5); the Q terminal: its speeds and automatic rate detection, that its
  first character clears the screen, CR, LF, BS and TAB, scrolling at the
  bottom line, the 80 x 30 text screen it writes; ASCII (the table, codes
  32-126, control codes, '0' = 0x30, 'A' = 0x41); `PUTC` line by line:
  why every path through a bit is padded to the same 93 instruction
  times, 12 + 3 x `BITN`, the 0.2 % error, why 4800 is the fastest an
  1802 at 1.79 MHz can bit-bang and 9600 is out of reach (11.7
  instruction times a bit); strings, zero-ended; `PRINT` (inline string,
  read through R6, an SCRT trick) and `PUTS` (string at R8). The
  terminal's Tektronix 4014 and ReGIS modes get one paragraph and a
  pointer to `web/examples/tekdemo.asm` and `regisdemo.asm`; they are not
  taught.
- **Programs:**
  - `hello.asm`: prints `HELLO FROM THE ELF II` and CR LF, then `IDL`.
  - `ascii.asm`: prints the printable ASCII table, 16 characters a line
    with the row's hex code in front (using `PUTDIG`-like inline code, or
    a forward reference; `PUTHEX` is chapter 10's).
  - `lines.asm`: numbered lines once a second for ever, the count also on
    the hex display (a rewrite of `web/examples/qterm.asm` with the book's
    routines).
  - `keyecho.asm`: each key pressed prints its hex digit; IN prints CR LF.
  - `wrongbaud.asm`: `PUTC` with `BITN` changed (the text says to what):
    the terminal prints the wrong characters or nothing; the test checks
    the garbage the text quotes.
- **Exercises:** the bits on Q for a given character, drawn as a
  waveform; the time to print a full 80-character line; why `PUTC`'s pads
  are needed; write a program that prints the alphabet backwards; harder:
  a `PUTC` for 2400 baud, with its error, tested by the Q terminal.
- **Defines:** in `lib`: `putc.asm`, `print.asm`.

#### Chapter 10 · ch10-numbers · Printing numbers

- **Goals:** turn binary values into hex and decimal text; divide on a
  CPU with no divide instruction; keep numbers as ASCII digits when that
  is cheaper; print tables and dumps.
- **Introduces:** `PUTHEX`/`PUTDIG` line by line; 16-bit hex; binary to
  decimal by repeated subtraction of powers of ten and by shift-and-
  subtract division (a `DIV16` by 10 of the writer's design, defined and
  tested in this chapter); suppressing leading zeros; `PUTDEC` (16-bit
  unsigned in R7, the writer's design); counting directly in ASCII digits
  (`INCD` from `lib`, SNAKE's score) and when it beats converting; a
  formatted memory dump (address, 16 bytes, the printable characters).
- **Programs:**
  - `hexdump.asm`: dumps 0x0000-0x007F (the program itself) as 8 lines of
    address and 16 bytes, then `IDL`; the test compares with the
    assembled bytes.
  - `decimal.asm`: prints 0, 1, 10, 255, 1000, 65535 one per line with
    `PUTDEC`.
  - `fib.asm`: the Fibonacci numbers that fit in 16 bits, in decimal.
  - `primes.asm`: a sieve of Eratosthenes over 0-1023 in RAM, then the
    primes printed ten a line; the test checks against a JS sieve and
    quotes the time it takes.
  - `odometer.asm`: a five-digit ASCII counter with `INCD`, printed after
    each IN press; compares its cost with `PUTDEC`'s (both measured).
- **Exercises:** convert by hand the way `PUTDEC` does; the worst-case
  cost of `PUTDEC`; write a program that prints a multiplication table;
  harder: print a signed byte in decimal, or a 32-bit number.
- **Defines:** in `lib`: `puthex.asm`, `incd.asm`. `PUTDEC` and `DIV16`
  in `book/examples/ch10-numbers/decimal.asm` (chapter 11 may copy them).

#### Chapter 11 · ch11-monitor · A monitor: keypad in, terminal out

- **Goals:** design and write a program of a few hundred lines: a small
  resident monitor that examines, changes, dumps and runs memory, with the
  keypad as input and the Q terminal as output; dispatch on a command;
  run another program and get control back.
- **Introduces:** command dispatch through a table of addresses (a jump
  table: load R3, or call through a table entry with an SCRT call built
  in RAM); program structure for a larger program (a command loop, one
  subroutine per command); the keypad protocol of chapter 6 (two keys and
  IN make a byte; IN with no new key since the last IN means "done");
  calling the user's code as an SCRT subroutine so its `SEP R5` returns to
  the monitor; what a monitor ROM on other 1802 machines does (one
  paragraph, no invented details).
- **Program:** `kmon.asm`, the monitor. At start it prints a banner and a
  prompt `>`. Each entry is two keys and IN, echoed as two hex digits.
  The first entry of a command is the command byte:
  - `AD`, then two entries (high, low): set the address; prints it.
  - `DD`: dump 128 bytes from the address as 8 lines of 16, address
    first.
  - `EE`: enter bytes: each entry is stored at the address, which moves
    on, the line showing `ADDR: BYTE`; IN with no new keys ends.
  - `CC`: call the address as an SCRT subroutine; on return print `OK`.
  - anything else prints `?`.
  Also the smaller programs the chapter builds it from (the command loop
  first with one command, then the table). The test drives a session:
  set 0x7000, enter a six-byte program that shows `99` on the display and
  returns (`F8 99 52 64 22 D5`: `LDI 0x99 / STR R2 / OUT 4 / DEC R2 /
  SEP R5`; the test uses whatever the text uses), dump it,
  call it, and checks the terminal text and the display.
- **Exercises:** add a command (fill, or move a block); what happens if
  the called code does not keep R2 balanced; write `FF`, which prints the
  registers the user's code left; harder: make `EE` accept a run of the
  same hex digit through a different entry rule, and argue it is
  unambiguous.
- **Defines:** nothing in `lib`.

### Part III: Video

The card: two ports, registers, VRAM, layers, the palette, the blitter.
From here Q stays off.

#### Chapter 12 · ch12-card · Talking to the card

- **Goals:** select and write the card's registers; read STATUS and
  registers back; write VRAM through the address pointer and the stream
  register; put text and color on the power-on text screen; drive setup
  from tables.
- **Introduces:** the two ports and what OUT and INP do on each (SPEC 4);
  select-then-data, the selection moving on by one after each data
  access, and staying on the stream registers; reading registers back;
  the ID registers ("CVDP"), VERSION, VRAM_SIZE, CAPS; CTRL and its RESET
  bit; the VRAM pointer ADDR0 and VDATA0, STEP0; why the 1802's `OUT`,
  which sends M(R(X)) and moves R(X) on, makes a table in RAM stream to
  the card with nothing between the `OUT`s; the power-on text screen
  (SPEC 5): map at 0x00000, character and attribute pairs, 160 bytes a
  row, the 16 basic colors; `card.asm`, `WREGS`, `SETADDR`, `STREAM` (from
  `lib`), with STREAM's unrolling by eight (13 instruction times per 8
  bytes instead of 48) and what it saves; the cost of clearing the
  screen (4,800 bytes) by `OUT`.
- **Programs:**
  - `id.asm`: reads registers 0x00-0x07 into memory; the display shows
    VERSION (`02`); the test checks the bytes "CVDP", 0x02, VRAM_SIZE 4.
  - `hello.asm`: writes `HELLO, VIDEO` at row 2, column 4 in yellow on
    blue with `SETADDR` and `OUT 2`s.
  - `colors.asm`: a chart of all 16 x 16 foreground/background
    attributes, each cell showing its attribute in hex.
  - `clear.asm`: clears the screen with spaces on black by `STREAM`; the
    test measures its cost and the text quotes it.
  - `typer.asm`: a keypad typewriter: each key (by `KEYED`) writes its hex
    digit at a cursor that moves on; IN starts a new line; at row 30 it
    wraps to row 1.
  - `regs.asm`: the card set up from one `WREGS` table (backdrop and
    window changed, the text layer's palette offset changed), shown and
    measured against writing the registers one by one.
- **Exercises:** which register is selected after a given sequence of
  OUTs; why reading VDATA0 needs the prefetch (SPEC 4.3) and what a read
  after setting ADDR0 returns; write a program that draws a box with the
  code page 437 box characters (SPEC 5: codes 0-31 and 128-255 are CP437
  shapes); harder: scroll the text screen up a line by copying VRAM with
  reads and writes, and measure it.
- **Defines:** in `lib`: `card.asm`, `wregs.asm`, `vram.asm`.

#### Chapter 13 · ch13-frames · Frames, the vertical blank and interrupts

- **Goals:** synchronize with the picture; budget work per frame; change
  registers without tearing; scroll; take the card's interrupt.
- **Introduces:** the video timing (SPEC 2.3: 800 dots by 525 lines,
  lines 480-524 the vertical blank, 59.94 Hz) and what it means in
  instruction times (1,866 a frame; a line is 3.55); STATUS bits; `WAITVB`
  (from `lib`) and why it waits for the blank to end first; /FLAG on EF2
  (`B2`) as a cheaper wait; the frame budget and measuring work per frame;
  shadowed registers, AUTO and COMMIT (SPEC 4.4); scrolling a layer with
  SCROLL_X/SCROLL_Y and wrap-around (SPEC 2.2); "mark it now, draw it
  later" (a dirty flag per field, one field drawn per frame), which SNAKE
  uses; interrupts: the 1802's response (X and P into T, X = 2, P = 1, IE
  = 0, one machine cycle), R1 as the interrupt program counter, `SAV`,
  `MARK`, `RET`, `DIS` (and `DIS` in the startup block explained), saving
  D and DF on the stack without touching M(R2) (the main program's
  `STR R2 / OUT / DEC R2` keeps a live byte there, so the routine
  decrements R2 first), the routine shape with `RET` placed before the
  entry so R1 is left ready, IRQ_ENABLE, IRQ_STATUS (write 1 to clear;
  clear stale bits before enabling), and the selection hazard of SPEC 4: a
  routine that selects a register changes the main program's selection.
- **Programs:**
  - `frames.asm`: the display counts frames; after 600 frames it shows
    `58` (600 mod 256). The text derives it.
  - `clock.asm`: `MM:SS` on the text screen from frame counting (60
    frames, with a correction for 59.94 the text explains or leaves as an
    exercise), the digits counted with `INCD`.
  - `scroll.asm`: a message scrolled smoothly across the text layer by
    SCROLL_X, one pixel a frame, eight register bytes a frame.
  - `budget.asm`: fills each frame with a measured amount of work and
    shows how much fit; the text compares with 1,866.
  - `tear.asm`: changes a layer's registers mid-frame with AUTO off and
    then with COMMIT, showing why shadowing exists (the test checks the
    active registers change only at the blank).
  - `irqclock.asm`: an interrupt routine on R1 counts frames on the
    vertical blank interrupt and alone touches the card (it updates a
    seconds count on the screen), while the main loop computes something
    long (for example the chapter 10 sieve) and never touches the card.
- **Exercises:** the instruction times in one visible line; what `WAITVB`
  returns if called during the blank; why the interrupt routine must not
  write M(R2) first; write a program that blinks the backdrop once a
  second with no delay loop; harder: count lines with IRQ_LINE and change
  the backdrop at a given line (a "raster bar"), noting that palette and
  backdrop writes show at once.
- **Defines:** in `lib`: `waitvb.asm` (`WAITVB`; `BWAIT` is explained in
  chapter 16). The interrupt routine shape, in
  `book/examples/ch13-frames/irqclock.asm`.

#### Chapter 14 · ch14-bitmaps · Bitmaps and the palette

- **Goals:** set up a bitmap layer; compute a pixel's address and bits for
  each color depth; plot and draw lines; change the palette and animate
  with it; put text over a bitmap.
- **Introduces:** layer registers (SPEC 4.2 layer table) for a bitmap:
  TYPE, SCALE, BASE, STRIDE, ROWS, PAL_OFFSET; 1, 2, 4, 8 bpp, pixels
  packed most significant bits first (SPEC 2.2); scale and resolution
  (an 8 bpp layer at x4 is 160 x 120, 19,200 bytes); VRAM layout planning
  (the text map at 0x00000, bitmaps at 0x10000 and up); the palette:
  PAL_INDEX, PAL_DATA streaming R, G, B, the power-on xterm palette and its
  6 x 6 x 6 cube (index 16 + 36 r + 6 g + b); plotting (address from x
  and y by shifts and adds; read-modify-write for packed pixels, with
  VDATA reads and the prefetch); Bresenham's line; palette animation
  (changing entries instead of pixels; the palette is not shadowed);
  TYPE bit 5 (color 0 transparent) and the text layer over the bitmap.
- **Programs:**
  - `bars.asm`: an 8 bpp bitmap at x4 with vertical bars of the color
    cube; the test checks pixels.
  - `plot.asm`: a `PLOT` subroutine for 160 x 120 x 8 bpp (R7.0 = x, R7.1
    = y, D = color) drawing a border and a diagonal; its cost per pixel
    measured.
  - `lines.asm`: a `LINE` subroutine (Bresenham) drawing a star of lines;
    the test compares the pixels with a JS Bresenham.
  - `mono.asm`: 320 x 240 at 1 bpp, plotting by read-modify-write of one
    bit, and the cost compared with 8 bpp.
  - `cycle.asm`: diagonal stripes in 16 colors that move by rotating 16
    palette entries once a frame; no pixel is rewritten after setup (the
    test checks VRAM unchanged and the palette rotating).
  - `sketch.asm`: an etch-a-sketch: 9 4 6 1 move a cursor that draws, 5
    changes color, IN clears; text over the bitmap names the color.
- **Exercises:** VRAM bytes for a given resolution and depth (SPEC 2.1's
  table); the address and bit of a pixel; write a program that fills a
  circle (midpoint algorithm); harder: double buffering, drawing into a
  second bitmap and flipping BASE at the vertical blank with COMMIT.
- **Defines:** `PLOT` and `LINE` in `book/examples/ch14-bitmaps/` (not in
  `lib`; later chapters do not need them).

#### Chapter 15 · ch15-tiles · Tiles, maps and layers

- **Goals:** build pictures from tiles and maps; use palette banks to
  recolor without redrawing; repeat a small map over the screen; stack
  two layers with transparency; scroll a tile layer.
- **Introduces:** the tile layer (TYPE 3), tile patterns at PATTERN (256-
  byte aligned, address bits 8-23), 8 x 8 tiles at a chosen bpp (rows of
  bpp bytes; a 4 bpp tile is 32 bytes), the map entry (bits 0-9 tile,
  10 horizontal flip, 11 vertical flip, 12-15 palette bank, SPEC 2.2),
  palette banks at 4 bpp (bank x 16); STRIDE and ROWS for a map that
  wraps, so an 8 x 8 map repeats over the whole screen (SNAKE's floor,
  128 bytes of map); scrolling it for 4 register bytes a frame; L0 under
  L1, TYPE bit 5 transparency; drawing a multi-tile figure as several map
  entries; text made from tiles (the font's 8 x 16 glyph cut into two 8 x
  8 tiles, as SNAKE does, briefly); how tile data is prepared on a PC
  (a small Python script in the chapter text, its output pasted as
  `.db` lines; or tiles drawn by hand in binary in the source).
- **Programs:**
  - `floor.asm`: four 4 bpp tiles and an 8 x 8 map on L0 that the card
    repeats over the screen; the test checks pixels far apart repeat.
  - `drift.asm`: the floor scrolling diagonally, SCROLL_X and SCROLL_Y
    from a frame count; its cost per frame measured (about 40 instruction
    times, as SNAKE's title page).
  - `banks.asm`: one tile shape in sixteen banks across a row; a key
    rewrites one bank's colors and every tile of that bank changes.
  - `walker.asm`: L1, transparent, an 80 x 60 map over the floor; a 2 x 2
    tile figure moved by 9 4 6 1 one tile a step, facing left or right
    by the flip bit; the old position cleared.
  - `tiletext.asm`: a line of text drawn as tiles cut from the card's
    font (copied from VRAM at its power-on address, SPEC 5).
- **Exercises:** the map entry for a given tile, flips and bank; the VRAM
  cost of an 80 x 60 map at 2 bytes an entry; write a program that animates
  a tile by changing its pattern bytes (every copy on screen changes);
  harder: a parallax pair, the two layers scrolling at different speeds.
- **Defines:** nothing in `lib`.

#### Chapter 16 · ch16-blitter · The blitter and the window

- **Goals:** hand bulk copying and filling to the card; draw a 16 x 16
  cell with one blit; open and close the picture with the window;
  compare the costs with doing the work by `OUT`.
- **Introduces:** the blitter registers (SPEC 4.2, 4.6): BLT_SRC,
  BLT_DST, BLT_W, BLT_H, the two strides, BLT_VALUE, BLT_OP (0 fill, 1
  copy, 2 copy skipping a value); that writing BLT_OP starts it; BUSY and
  `BWAIT` (from `lib`), and that writes to blitter registers while busy
  are ignored, and VRAM reads while busy are undefined (the spec sets no
  speed; the model finishes at once, real hardware does not); setting the
  fixed registers once and sending only what changes; metacells: a
  library of ready-made 2 x 2 map entries in VRAM, one blit with source
  stride 4 and destination stride 160 per cell (SNAKE's design, built
  here from scratch); clearing a map by fill against clearing by `OUT`;
  the WINDOW register (shadowed: all eight bytes apply together at the
  blank), layers anchored to its corner, BACKDROP, CTRL.DISPLAY; an iris
  effect from a table of window sizes.
- **Programs:**
  - `clearcost.asm`: clears an 80 x 60 x 2-byte map once by `STREAM` and
    once by a blitter fill, and shows both costs (the test measures; the
    text quotes them).
  - `cells.asm`: a metacell library of four cell types (floor, wall, a
    gem, a cursor) and a `DRAWC` subroutine (R7.1 = row 0-29, R7.0 =
    column 0-39, D = type) drawing a walled field.
  - `paint.asm`: 9 4 6 1 move a cursor cell over a 40 x 30 field, keys
    0-3 choose the type to paint, IN paints; the field is also kept in a
    grid in RAM (64-byte rows, as chapter 7), and the test checks map and
    grid agree.
  - `iris.asm`: the picture opens from a point over 24 frames and closes
    again, from a 96-byte table of window rectangles.
  - `stamp.asm`: a 16 x 16 shape on an 8 bpp bitmap moved by
    transparent copy (op 2), with the background restored by copying from
    a clean copy kept in VRAM (LANDER's method).
- **Exercises:** blitter register values for a given rectangle; why the
  library's source stride is 4; write a program that scrolls a region of
  a map by one cell with a copy (copies handle overlap, SPEC 4.6); harder:
  a "wipe" transition using fills of growing height.
- **Defines:** `DRAWC` in `book/examples/ch16-blitter/cells.asm` (chapter
  17 copies it); in `lib`: `BWAIT` (already in `waitvb.asm`).

#### Chapter 17 · ch17-budget · A game on a budget

- **Goals:** structure a real-time game for an 1802 that has 1,866
  instruction times a frame: game state in RAM, picture in VRAM, change
  only what changed, one job per frame; measure the frame cost and keep it
  under budget. This is the last step before SNAKE, and SNAKE's
  structure should read as a larger version of this chapter's game.
- **Introduces:** the variables page (RD.1 = 0x78 for the whole program,
  `V_NAME` offsets, `LDI V_X / PLO RD / LDN RD`), SNAKE's `WAITVB` with
  its frame counter and SNAKE's `KEYED` on the variables page (copied
  from `web/examples/snake.asm` exactly, with the difference from the
  `lib` versions stated); the state/picture split (never read the screen
  back); a grid at 0x7000 with 64-byte rows and step offsets −64, +1, +64,
  −1 in a table; title loop, play loop, game over, all waiting for the
  vertical blank at the top; moves every few frames, a turn queue of two
  for keys that arrive between moves; the score as ASCII digits with
  `INCD`, drawn as text, and on the hex display; dirty flags so each frame
  redraws at most one field; fast calls on R1 for the hottest subroutine
  (and why R0 and R1 are free here: no DMA after loading, no interrupts),
  as SNAKE does; measuring with the harness's `work()`.
- **Program:** `trail.asm`, a light-cycle game. Two cycles on a 40 x 30
  field of 16 x 16 cells (metacells, `DRAWC` from chapter 16), each
  leaving a wall behind it that never goes away. The player steers with 9
  4 6 1; the computer's cycle looks one cell ahead in its direction and
  turns (left or right, chosen with `RAND` when both are free) when it is
  about to hit something. The first to hit a wall loses; the score is the
  rounds won by each, on the top text row and on the hex display (player
  in the high digit, computer in the low). IN starts a round. Built up in
  the chapter from smaller programs (`field.asm`: the walled field and
  grid; `ride.asm`: one cycle steered by the keypad, no opponent), each
  complete and tested. The test plays scripted rounds, checks the grid
  against the map after every move, and checks with `work()` that no
  frame of play exceeds 1,866 instruction times; the text quotes the
  measured costs of a move and a quiet frame.
- **Exercises:** the cost of a move from the measured parts; why the turn
  queue is needed; add a speed-up every round; harder: give the computer
  a better strategy (count free cells in each direction) and measure that
  it still fits in the frame.
- **Defines:** nothing in `lib`.

#### Chapter 18 · snake · Inside SNAKE

The existing chapter (`book/snake/src.html`, built by
`book/snake/build.py` into `book/out/snake.html`). See section 7.

---

## 7. Notes on the SNAKE chapter

SNAKE keeps its content, figures, listings and measured numbers. What it
needs from earlier chapters, all of which the plan above provides:

- SCRT, CALL and RET line by line, 33 instruction times a call (chapter
  8); the fast call with `SEP R3` before the entry (chapters 8 and 17).
- `SEX` and `OUT` streaming of tables, the select-then-data rule, the
  stream registers, `WREGS` and `STREAM` (chapters 2, 12).
- STATUS, the vertical blank, `WAITVB`, the frame budget of 1,866,
  "mark it now, draw it later" (chapter 13).
- Tile layers, map entries, palette banks, wrap with STRIDE and ROWS,
  transparency, text from tiles (chapter 15); the palette (chapter 14).
- The blitter, metacells, BUSY, WINDOW, the iris (chapter 16).
- The keypad byte and change detection, the third-press problem
  (chapter 6); `KEYED` on the variables page (chapter 17).
- Lookup tables and 64-byte-row grids (chapter 7); RAND's xorshift
  (chapters 5, 8); ASCII digits and `INCD` (chapter 10); the variables
  page RD.1 = 0x78 and the game-loop structure (chapter 17).

What should change in it, in the review pass (not by chapter writers):

- **Page format:** link `book.css` instead of its inline `<style>` (the
  two are the same CSS), kicker `Chapter 18 · Part III: Video`, title
  element `Inside SNAKE · Programming the 1802`, listing captions as
  `Listing 18.N, snake.asm. ...` (excerpts as `Excerpt from snake.asm`),
  `data-from="snake.asm"` on its listings with `snake.asm` copied to
  `book/examples/snake/` and a `book/test/snake.test.mjs` that checks the
  excerpts and the numbers it quotes, the footer's chapter links
  (previous: chapter 17; contents; no next), and its "Where to go from
  here" section turned into an "Exercises" section in the `.ex` format.
- **Terms:** "instruction-times" becomes "instruction times"; "colour"
  becomes "color" throughout (16 places); "ELF" stays "ELF II"; use the
  glossary's words.
- **Back-references instead of re-explanation:** "Talking to the card: two
  ports" re-teaches what chapter 12 taught; cut it to a paragraph that
  points there and keeps only what is particular to SNAKE (that setup is
  data, `INITREGS`). The opening "Earlier chapters went through the
  1802's instructions one by one" should name what the earlier chapters
  actually did (chapter 17's budget, chapter 13's frames). The SCRT
  section can point to chapter 8 and keep only SNAKE's fast calls.
- **Voice (STYLE.md):** it talks down in places and has the generated
  cadence the user named. Concretely:
  - the three-item lists drawn into a conclusion: the budget section's
    bullet list "Change only what changed / Hand anything bulk to the card
    / Spread work over frames" followed by its summary, and the closing
    "Keep the truth in RAM. Change only what changed. Give the card the
    bulk, and give each job its own frame." (stacked fragments; cut it);
  - setup-and-reveal lines: "Here is what the parts of SNAKE actually
    cost", "That last field is the cleverest thing in the program", "The
    trick is the SEP R3 placed before the label", "So nothing shows while
    the tiles load", "That's why the snake can sit on the floor...";
  - "Not X, but Y" and "There is no scheduler or state machine, just code
    that ...";
  - paragraph-ending punchlines: "Most of this chapter explains decisions
    like those two.", "It's deliberately simple, and it loses eventually,
    which is right for a demo.", "The person's reaction time is the
    source of randomness.", "This 'mark it now, draw it later' pattern is
    the single most useful habit for a program on a budget.";
  - colons as the main joint before lists and statements ("...is designed
    around that fact:", "...reads in the same order as the game plays:");
  - "simply"/"just" style softeners and praise of the code ("cleverest").
  Rewrite those sentences in the book's voice; keep every fact and number.

---

## 8. What not to invent

- No serial input, no keyboard, no joystick, no sound: the ELF II here has
  the keypad, IN, the hex display and Q, and the card has no input.
- No sprites: the card's sprite registers are reserved (SPEC 4.2, 7).
- Do not describe the ELF II's LOAD-mode procedure, its monitor
  (if any), its schematic or its connectors beyond what section 1 says;
  refer to the ELF II manual.
- Do not quote the blitter's speed on hardware: the spec sets none.
- Do not quote any time you have not measured on the model or computed
  from section 2.4. If a number appears in the prose, a test checks it.
- 1802 facts come from the RCA data sheet as `model/cpu1802.js` implements
  it (it is checked against Emma 02). If a behavior matters to the text
  (DF after `SHRC`, the interrupt response, `LDN R0`), check it in the
  model, not from memory.
