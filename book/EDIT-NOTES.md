# Edit notes: making the book read as one author

These notes come from reading chapters 1 to 17 (`book/out/*.html`) and the
SNAKE draft (`book/snake/src.html`) in order. Chapters 1 to 17 are already close
to STYLE.md. Their prose has almost none of the generated cadence the user
named, no contractions, no softeners, and every chapter has real exercises.
Most of the work left comes from seventeen writers working in parallel: the same
explanation turns up three or four times, a few conventions differ from chapter
to chapter, and SNAKE was written before any of the rest and re-teaches
everything. In each section below, "cut" means delete and leave a pointer back
to the chapter that teaches the idea. Quoted text is the current wording, and an
arrow (→) gives a rewrite.

---

## 1. Whole-book issues

### 1.1 Explanations given more than once

Each idea should be explained once, in the chapter PLAN.md assigns it to. Later
chapters use the idea with a pointer back. These are the repeats a reader runs
into, with the chapter that keeps the explanation in bold.

| Idea | Explained in | Action |
|---|---|---|
| Opcode = I nibble + N nibble, 11 register rows, 176 opcodes, `0x60` is `IRX`, `0x68` undefined, `0x00` is `IDL` | ch01 (brief), **ch02**, ch03 (again, in full, with the same counts), ch05 (first paragraph), ch06 (the I/O row), ch12 (the I/O row) | Keep ch01's short "why hex suits" and ch02's table. In ch03 cut "Sixteen registers in four bits" down to Figure 3.1 and the "what it costs" table. Cut the opcode-format paragraph that opens ch05 and the port-encoding paragraphs in ch06 and ch12. |
| RCA notation R(X), M(R(X)), `.0`/`.1` | ch01 (for its table), ch02 (again), **ch03** | ch02 should add only R(N) and the halves and point back to ch01. Keep ch03's section, but drop its re-derivation of `OUT 4` at reset (ch01 did that). |
| The reset state, and the warning that the emulator zeroes registers but the hardware does not | ch01 twice ("A program is bytes", "On a real ELF II"), ch03 again, ch07 (memory not cleared) | Say it once in ch01. ch03 can say it in one sentence. ch07's point about RAM not being cleared is a different point and stays. |
| Instruction time = 2 machine cycles = 8.94 µs, 111,861 a second | ch01, ch02, ch03, **ch04**, ch13 (recap) | ch01 defines it and ch04 owns time. Cut the definitions in ch02 ("A machine cycle is eight clocks ... which is one instruction time, 8.94 µs") and in ch03 ("Two machine cycles of 8 clocks each are the instruction time"). |
| The short branch's page is the page of its address byte | ch01 (ex 7), **ch02** (with a figure), ch04 (a whole section) | Cut ch04's "Pages and the reach of a short branch" to one paragraph. Keep only what is new there, the 3 against 3.5 instruction times of a delay loop. |
| `STR R2 / OUT 4 / DEC R2`, and why the `DEC` comes after | **ch02**, ch03 (the paragraph "Two of the six instructions are there only for the display ..."), SNAKE | Cut it in ch03 to "chapter 2's idiom". |
| The delay unit: 256 + 115 turns, 2 + 768 + 2 + 345 + 3 = 1,120 | **ch04**, ch05 (`decimal.asm`), ch06 (`enter.asm`), ch07 (`stack.asm`), ch08 (`DELAY`) | ch05, ch06 and ch07: "chapter 4's hundredth, 1,120 instruction times". ch08 may keep one sentence of the arithmetic because it packages the loop. |
| Debouncing IN | **ch04**, ch06 (a one-sentence recap, fine), ch11 ("A push button's contacts bounce for a few milliseconds ...") | Cut ch11's explanation to "the settling pauses of chapter 4". |
| XOR as the equality test | **ch05**, ch06 (fine, it is used there), ch07 ("`XOR` of two equal bytes is zero, and of two different bytes is not, so it is the 1802's test for equality") | Cut ch07's sentence. |
| Which instructions leave DF alone | **ch05** ("One fact about DF runs through the whole chapter ..."), ch07 (grid), ch10 (`fib.asm`), ch14, ch15 (ex 6), ch16 (three times) | ch05 should give the full list once, perhaps as a short table. Later chapters write "(none of these touches DF)" with no list, or leave it out. |
| DF = 1 means no borrow, the opposite of the Z80 | **ch05**, then reminders in ch06, ch09, ch10, ch12, ch14 | One parenthetical reminder in Part II is enough, ch09's `HEXCH`. Cut the rest. |
| Nibble splitting and joining (`ANI 0x0F`, four `SHR`s, `OR`) | ch05 (masks), ch06 (a section with a table) | PLAN gives this to ch06, but ch05 already covers it. Keep ch06's table and replace ch06's opening paragraph with a pointer to ch05. |
| `HEXCH` / `PUTDIG`: `SMI 10`, DF, `ADI 10 + 0x30` | **ch09**, ch10 (all over again), ch12 (`colors.asm`, again) | ch10: "`PUTDIG` is chapter 9's `HEXCH` followed by a call of `PUTC`". Keep only the fall-through into `PUTDIG` from `PUTHEX`, which is new. Cut ch12's explanation entirely. |
| `INP` stores at M(R(X)) and leaves R(X) alone | **ch06**, ch12 ("Look at the third column again ..."), ch14, ch15 | ch14 and ch15 already point back correctly. Cut ch12's paragraph to one clause. |
| The Q terminal ignores long Q levels | **ch01**, ch04 (blink), ch06 (hilo), ch07 (grid) | Cut the reassurances in ch04, ch06 and ch07. ch01 has already said it, and a reader who wonders will try it. |
| Shadowed registers, `AUTO`, the pending copy | ch12 (preview), **ch13**, ch16 (a paragraph on `WINDOW`) | Cut ch16's paragraph to "`WINDOW` and `BACKDROP` are shadowed (chapter 13)" and keep only the iris's reason for writing right after `WAITVB`. |
| SCRT, the fast call, `WAITVB`, `STREAM`, `WREGS`, the 64-byte grid, the variables page, `INCD`, xorshift | ch05 to ch17 | SNAKE re-explains all of these. See the snake section. |

### 1.2 Conventions that differ between chapters

- **Hex in prose without code font.** PLAN 2.1 asks for code font on every
  hex value in prose. These chapters break it, counting outside `<code>`,
  `<pre>` and SVG: ch16 (44 values, for example "0x60 to 0x6F", "0x00000",
  "0x20", "0x04000"), ch06 (12, for example "`OUT 4` moves R2 to 0x8000"), SNAKE (11,
  for example "(0x0140, 0x00F0)", "`TYPE` 0x2B", "(0x30)"), ch05 (8, the R7 column of
  the 13 × 11 table), ch11 (6, for example "0x00 can never be a command", "the
  loader's fill byte, 0x00"), ch07 (3, including "0x88"), ch13 (2,
  "`TYPE` 0x02, `PATTERN` 0x03E8" in a figure caption), ch08 (1). Wrap them all
  in `<code>`.
- **"×" or "x".** Every chapter writes "×" in prose for products and
  dimensions ("160 × 120", "2 × 160"), except ch14, which uses the letter x 41
  times ("160 x 120", "40 x 37 + 50", "16 x 16"). Change ch14's prose to "×"
  (comments inside listings stay ASCII). The scale notation "x4" / "×4" is also
  mixed. ch14 writes "x4" and "x2", while ch15 and ch16 write "×1" and "×4".
  Use "×4" in prose.
- **"32 KB" or "32K".** PLAN and most chapters write "32 KB". ch12 ("4,800
  bytes of the ELF II's 32K"), ch13 ("outside the ELF II's 32K", "a 32K ELF
  II") and ch17 ("the 32K of an ELF II") write "32K". Use "32 KB".
- **"instruction-time" with a hyphen.** PLAN 2.4 says no hyphen, even as an
  adjective. ch09 has "93-instruction-time bits", "a 15-instruction-time bit",
  "46.5-instruction-time bits" and "a 93-instruction-time stop bit". ch14 has
  "three-instruction-time polling loop". SNAKE has it 13 times. Rewrite, for
  example "every edge comes a whole number of bits of 93 instruction times after
  the one before".
- **"1,200 baud" or "1200 baud".** ch09 and ch11 write 1200, and ch10 twice
  writes "1,200 baud". Use 1200 (a rate name, like 9600).
- **"tick"** (PLAN 2.5 forbids it). ch04's exercise 7 answer uses "tick"
  nine times for a sixtieth of a second ("the ticks must not all be the same
  length", "two ticks of 1,864"). → "step" or "sixtieth": "the sixtieths must
  not all be the same length; two of 1,864 instruction times and one of 1,865
  make 5,593".
- **"jump"** (PLAN 2.5: "short branch, long branch, skip", not jump). ch04
  writes "R0 jumping back by two bytes" and "`BN4` jumps over the `LDI 10`" →
  "R0 going back", "`BN4` branches over". ch07 has "a jump of 56 bytes to the
  start of the next row" → "a step of 56 bytes". ch11 has "a jump through the
  register", "The 1802's own jump through a register is `SEP R7`" and "a short
  table of jumps" → "loading R3 directly", "the 1802's way to go to an address
  in a register is `SEP R7`", "a table of long branches". The visual sense in
  ch05 ("where the jump is") and ch15 ("the floor jumps back") is fine.
- **The two `RET`s.** ch08 says "In this chapter `RET` always means the
  routine". ch13 then says "From here on, `RET` on its own means the 1802's
  instruction". Chapters 14 to 17 and SNAKE then write `CALL` and `RET` for the
  SCRT routines again (for example ch17: "`CALL` loads R3 ..."). Choose one rule
  and state it in ch13: "the `RET` instruction" against "SCRT's `RET`" whenever
  both could be meant, and plain `RET` for the routine in chapters that take no
  interrupts. Then check ch14 to SNAKE against it.
- **Program names used in two chapters.** `decimal.asm` (ch05's BCD counter
  and ch10's `PUTDEC`), `hello.asm` (ch09, ch12) and `lines.asm` (ch09,
  ch14). The names are fixed by PLAN, so every cross-chapter mention must say
  which one: "chapter 5's `decimal.asm`". ch06 already does. ch13, which
  mentions "chapter 10's sieve", is fine.
- **Captions of exercise listings.** ch07 captions the exercise 2 program
  "Listing 7.7, ex2-pushpop.asm". It is not one of the chapter's listings, and
  ch01, ch02 and ch04 caption these "Exercise N.K, the program to ...". →
  "Exercise 7.2, the program to run."
- **A listing with no caption.** ch17 ("A page for the variables", the
  `LDI V_DIRTY / PLO RD / LDN RD` excerpt) is a `data-kind="other"` listing with
  no `data-cap`. Give it one: "The two instructions that reach a variable, and
  the load."
- **"frame" before chapter 13 defines it.** ch12 measures in frames ("34.5
  frames", "14.2 frames", "2.57 frames", "about five frames") without saying
  what one is. ch08 mentioned "a frame of 1,866 instruction times" in passing.
  At ch12's first use add "a frame, one picture of the card's 59.94 Hz output
  and 1,866 instruction times (chapter 13 explains the timing)".
- **111,861 or 111,860.8.** ch01 and PLAN say 111,861, and ch04 says
  "111,860.8 of them in a second" in its timing section and 111,860.78 in
  `seconds.asm`. Use 111,861 in prose and the exact figure only where
  `seconds.asm` needs it.
- **"This chapter" self-reference.** It appears 4 to 12 times a chapter (ch03
  12, ch12 10, ch01 and ch13 9). Each one is harmless, but together they
  sound like a lecturer. Cut about half. The sentences usually stand without
  the phrase: "This chapter goes through the registers properly, because ..."
  → "The registers deserve a proper look, because ...".
- **Standfirsts.** Most standfirsts say concretely what the programs do.
  ch04 ("By the end of this chapter you can branch on any condition ...")
  and ch07 ("By the end of this chapter you will walk, copy and search ...")
  use the formula STYLE.md bans. → ch04: "The 1802 has no timer and no clock
  to read, so a program that waits half a second does it by counting its own
  instructions: every branch and skip, loops that last exactly as long as
  they were meant to, and the IN button." ch07: "... so every byte a program
  reads or writes is reached through a register. The programs walk, copy and
  search memory that way, look answers up in page-aligned tables, keep a
  stack growing down from `0x7FFF` and find a cell of a grid by bit arithmetic
  alone." ch05 and ch15 ("you will ...") are borderline. Change them to the
  same declarative form so all eighteen standfirsts match.
- **"cheap insurance"** appears in ch02 (`SEX R2`) and again in ch10 (the
  `SMBI 0`). Keep it in one place only.
- **Contents link.** Every footer links `index.html`, which does not exist
  in `book/out/` yet. The review pass has to write it (PLAN 4.1).

### 1.3 Voice

Chapters 1 to 17 are consistent with each other and with STYLE.md. The few
places they slip are listed under each chapter. They fall into three kinds,
none of them frequent:

- teacherly asides: "Hold that thought", "Note that after `0x000F` comes
  `0x0010`", "Look at the third column again", "Look at the keypad again";
- the paragraph that ends on a short verdict: "For a light that nobody times,
  either would be fine.", "That separation is useful.", "That is the general
  trade.";
- the occasional setup line: "here is what it means exactly, because the
  exact version has a corner that catches people", "Its strategy fits in a
  sentence."

SNAKE is the exception. It has every pattern the user named, plus
contractions (15; chapters 1 to 17 have none), "colour" (19 times), "ELF"
without "II", and "instructions" where the book says "instruction times".

### 1.4 Transitions and difficulty

- The closing paragraphs that hand over to the next chapter work well and
  are consistent. Keep them all. SNAKE needs one at its start, and ch17's
  closing paragraph already lists what SNAKE adds. SNAKE's opening should
  pick that list up.
- The difficulty curve is even, with two spikes. ch06's exercise 8 (138
  lines) is far beyond the rest of Part I's exercises. It is marked Harder,
  which is right, but its answer text ("Typing each digit as a single key
  fails ...") is dense enough to need a short worked example before the
  listing: the keys for `7777`, `7 8 7 8 7 8 7 8`, with the byte after each.
  ch13 covers three large subjects (timing, shadowing, interrupts) and is the
  heaviest chapter before 17. That is acceptable, because the interrupt half
  is self-contained, but its standfirst should not promise all four things in
  one breath.
- ch03 is the lightest chapter (about 5,800 words, of which a third repeats
  ch02). Once the opcode-map section is cut it will be short. If it needs
  weight, give it one more program: a 16-bit count with `DEC` and the
  two-byte zero test that ch07 later introduces would fit, or move that test
  here from ch07.

---

## ch01-binary-hex

The voice is good and the pace suits a first chapter. Few edits.

- "Learn this table in both directions; every chapter after this one assumes it."
  → "Every chapter after this one reads hex against this table without
  looking it up." (Says the same thing without the instruction.)
- "This first program is a small accident of the reset state, but a useful one,
  and it shows early what sets the 1802 apart ..." The sentence is long and
  ends on a general claim. → "The program works only because of the reset
  state, and it shows the thing that sets the 1802 apart from most
  processors of its time: the registers that fetch instructions and the
  registers that address data are the same sixteen, chosen by P and X." (One
  colon, used for the definition, is fine.)
- "Reset sets P to 0, X to 0 and R0 to `0x0000`, and turns Q off." Add "and
  sets IE to 1" so ch08's `DIS` has something to refer back to.
- The section "On a real ELF II" repeats the reset-and-registers warning
  from "A program is bytes" ("The emulator clears them and a real 1802 does
  not ..."). Keep one of the two.
- "71.5 µs" in "Eight `OUT 4` instructions take eight instruction times,
  71.5 µs" matches 8 × 8.94. PLAN says 72 µs, and the chapter is right.
- Exercises: good, with a mix of checks, a program and two harder problems.

## ch02-assembler

- "Before letting it do the work we will do it by hand, because the 1802
  makes hand assembly unusually pleasant, ..." Fine. Keep.
- "Hold that thought for the next section." → cut, since the next section
  opens with labels anyway.
- Exercise 1 answer: "Note that after `0x000F` comes `0x0010`." Talks down;
  cut.
- The paragraph before the first instruction table re-explains the machine
  cycle and the instruction time ("A machine cycle is eight clocks of the 1.79
  MHz clock; every instruction here takes two of them, one to fetch and one to
  execute, which is one instruction time, 8.94 µs."). → "Every instruction
  here takes two machine cycles, one instruction time (chapter 1)."
- The same paragraph re-teaches the RCA notation. Keep R(N) and the `.0`/`.1`
  halves, and point back to chapter 1 for R(X) and M(R(X)).
- "Pages and the short branch" redefines the page ("Memory on the 1802 is
  divided, for one purpose, into pages of 256 bytes ..."), which ch01 defined.
  → open with "Chapter 1 defined a page and showed in its last exercise that
  a `BR` cannot leave one. The precise rule is ...", and keep the figure and
  the address-byte corner. This is the chapter that owns the rule.
- "This is the most important idiom in the book for the card." Keep. It is
  specific and true.
- The errors section is excellent: real messages in a real order.

## ch03-registers

- Cut most of "Sixteen registers in four bits". Its second and third
  paragraphs ("Eleven rows of sixteen are 176 opcodes, more than two thirds of
  the 256 ... `0x00` would be `LDN R0`, and is `IDL` instead") restate ch02's
  "One byte, two nibbles" almost number for number. Keep Figure 3.1, one
  sentence pointing to ch02's table, and the cost table ("Wanted / On the 1802
  / Where"), which is new and good.
- "RCA's notation": the last paragraph ("Written in the notation, `OUT 4` is
  ... That explains chapter 1's first program ...") explains chapter 1's
  program a third time. Cut it to its final two sentences about `LDI`.
- "Reset sets very little. ..." Cut this paragraph to two sentences. ch01
  said it, and the sentence about `count16.asm` setting R7 is the only new part.
- `count16.asm`: "Two of the six instructions are there only for the display.
  `OUT 4` sends M(R(X)), and D is not in memory, so `STR R2` first puts R7.1
  into the stack byte. ..." → "Two of the six instructions are chapter 2's
  `STR R2 / OUT 4 / DEC R2` around the `OUT`." Cut the rest.
- Standfirst: "count to 65,535 one instruction at a time" is not quite true,
  since the loop is six instructions. → "count to 65,535 with `INC`".
- "On this machine subroutine calls and interrupts both come down to changing
  which register P names." A paragraph-ending summary. → cut, or fold it into
  the sentence before: "... the code R1 points at runs, so an interrupt, like
  chapter 8's subroutine call, is a change of P."
- With the repeats cut the chapter is short. See 1.4 for a suggested addition.
- Exercise 3 calls `ADI` "looking ahead, just as a puzzle". It is phrased well
  now. Keep it.

## ch04-branches

- Standfirst: see 1.2.
- "Pages and the reach of a short branch": "Chapter 2 gave this as a rule the
  assembler enforces; here is what it means exactly, because the exact version
  has a corner that catches people." Chapter 2 already gave the exact version
  with a figure. Cut the section to one paragraph: "Chapter 2's page rule
  matters most in loops. When a loop will not fit in its page, `.page` moves
  it and leaves bytes empty behind it, or a long branch reaches back at a
  byte and half an instruction time a turn. In a delay loop that is 3.5
  instruction times a turn against 3, a sixth slower, and all its timing
  arithmetic changes." Keep the assembler message listing if you like, but it
  duplicates ch02's.
- "Counting instruction times" re-derives the clock and the instruction time.
  Keep it, since this chapter owns time, but drop "The ELF II's 1802 runs from a
  3.579545 MHz crystal divided by two, 1,789,773 Hz", which ch01 gave.
- "Stepping through 256 turns by hand gets old quickly, which is the point of
  the next section." Fine, dry. Keep.
- "For a light that nobody times, either would be fine." Ends on a verdict.
  → "Neither matters for a light, and both would matter for a clock, which
  is the next program." (It bridges to seconds.asm.)
- Blink paragraph: "Q also reaches the card, whose Q terminal listens to it
  for serial text (chapter 9); a level held for half a second is nothing like
  a character to it, and the screen stays as it was." Cut (see 1.1).
- "Nobody could see 8.94 µs, but the habit matters." Keep.
- Exercise 5 answer: "`BN4` jumps over the `LDI 10`" → "branches over".
- Exercise 7 answer: replace "tick" throughout (see 1.2).

## ch05-arithmetic

- First section, second paragraph ("The reason is the instruction format. An
  1802 opcode is one byte, four bits of what to do and four bits of which
  register or port. ...") is the fourth telling of the opcode format. Keep
  the reason that is new here, that RCA fixed one operand as D and the other
  as "wherever X points", in two sentences: "An add that named two registers
  would not fit in one byte (chapter 2), so RCA fixed one operand as D and the
  other as M(R(X)), and set X with a separate instruction, which stays set
  across any number of operations."
- `decimal.asm`: the paragraph "The wait is chapter 4's delay loop ... The
  inner loop `DEC`, `GLO`, `BNZ` takes 3 instruction times a turn. A count of 0
  gives 256 turns, ..." → "The wait is chapter 4's hundredth of 1,120
  instruction times, a hundred of them." Keep the rest: the 112,012, the lap
  of 11,201,252, and two minutes a day.
- "If you have written assembly for one of those, this is the convention to
  relearn." Good. Keep it, because it speaks to the reader the book means.
- "Signed bytes are about to matter for addresses." Good forward link.
- The DF-preservation paragraph ("One fact about DF runs through the whole
  chapter ...") should become the book's one complete list (see 1.1). Make
  it a sentence later chapters can cite.
- The 13 × 11 table's R7 column has unformatted hex (see 1.2).
- Exercises: strong. Exercise 7 (divide) feeds ch10, which says so.

## ch06-keypad

- First section, second paragraph ("The input instructions sit in the same
  opcode group as `OUT`. An opcode `0x6N` is an I/O instruction whenever N is
  not 0 or 8 ...") repeats ch02. Keep what is new: the N lines, the ELF II's
  decoding of port 4 from N2 (SPEC 3.2 confirms it), and why `INP 0` is
  refused. Cut the rest.
- `enter.asm`: "Between bytes sits chapter 4's delay loop in the shape chapter 8
  packages as `DELAY`. 256 and then 115 turns of `DEC`, `GLO`, `BNZ` make a
  hundredth of a second, and RF.0 counts 100 of them. Each hundredth is 1,120
  instruction times, ..." → "Between bytes sits chapter 4's one-second delay,
  112,002 instruction times with its loads." Keep the 112,010.
- "Two digits in one byte": the first paragraph repeats ch05's "Masks" (see
  1.1). → "Chapter 5's masks and shifts do all of it; the table collects them
  for the keypad." Keep the table.
- `hilo.asm`: "Holding Q on for as long as the player looks at the result is
  not a problem for the card's Q terminal, which decodes nothing from it and
  leaves the screen alone." Cut.
- "Look at the keypad again." (opening "The cross") → "On the keypad the 5
  sits in the middle of a cross, ..."
- `hilo.asm` paragraph: "since after a subtraction on the 1802 DF = 1 means
  there was no borrow" → "(DF = 1: no borrow, chapter 5)".
- Exercise 8's answer needs a worked line before its listing (see 1.4).

## ch07-memory

- Standfirst: see 1.2.
- "Look through the 1802's instruction set for an instruction that loads D from
  an address written into the instruction, as a 6502 or a Z80 can load from
  one, and you will not find it." This works as an opening, but it leans
  toward the rhetorical opener. → "No 1802 instruction loads D from an address
  written into the instruction, as a 6502 or a Z80 can."
- The "One curiosity falls out of the encoding" paragraph (`LDA R0` = `LDI`)
  repeats ch03's `pcreg.asm` section, which made the same point. Cut it.
- `sum.asm`: "(a count of 0 runs 256, because the first `DEC` takes it to
  `0xFF`)". Keep. It is short and this is where it is used.
- `copy.asm` "Checking with XOR": "`XOR` of two equal bytes is zero, and of two
  different bytes is not, so it is the 1802's test for equality." Cut it (ch05).
- `stack.asm`: "The wait between pops is the hundredths loop from chapter 4 ...
  Its 256 turns and then 115 turns of `DEC RE / GLO RE / BNZ`, plus seven
  instructions around them, make 1,120 instruction times, 10.01 ms." → "The
  wait between pops is chapter 4's hundredth, a hundred times." Keep the
  112,012.
- `grid.asm`: "a loop inside a loop, eight cells and then a jump of 56 bytes"
  → "a step of 56 bytes". Cut the closing sentence about the Q terminal ("Q also
  reaches the card's Q terminal, but ...") or reduce it to the test's claim.
- "On the 1802 only arithmetic and shifts write DF; logic instructions leave it
  alone. A bit can wait in DF across any run of instructions that do not write
  it." → "(chapter 5's rule: logic leaves DF alone)".
- Exercise 2's listing caption (see 1.2).
- "Two instructions an entry is not much, but the habit of pointing X at the
  data you are consuming is worth having from the start, because chapter 12
  streams whole tables to the card the same way." "The habit ... is worth
  having" is a little parental. → "Two instructions an entry is not much, but
  chapter 12 streams whole tables to the card this way, where the saving is
  every byte."

## ch08-subroutines

This is one of the best chapters, so the edits are small.

- "`DELAY`": "The inner part of `DELAY` is chapter 4's loop. `DEC RE` / `GLO RE`
  / `BNZ` takes three instruction times a pass, and RE.0 starting at 0 gives 256
  passes ..." This is the packaging chapter, so one sentence of it may stay.
  → "The inner part of `DELAY` is chapter 4's hundredth, 1,120 instruction
  times; RF.0 counts them, so with D = n `DELAY` takes 1 + 1,120 n + 1, the
  ones being its `PLO RF` and its `SEP R5`."
- "The interesting constraint comes from the keypad." Keep. The point
  that follows makes it earn the adjective.
- "and that is why SNAKE gives its two most-called subroutines registers of
  their own and fast calls" ("CALL and RET, line by line"). Good, and SNAKE
  should point back to it.
- "`SEP R7` executed while P is already 7 sets P to 7, which changes nothing;
  the instruction is a no-op". ch03 said it too ("A `SEP` to the register that
  is already the program counter changes nothing"). Cut ch03's or this one.
  This one is where it matters, so cut ch03's.
- Exercises: good. Exercise 5 (Hanoi) is a well-chosen harder problem.

## ch09-serial

This is a strong chapter. Its measured tables (`BITN` 24 to 30) are the
model for "show the cycle count".

- Hyphenated "instruction-time" compounds, four of them (see 1.2).
- "Q is one bit of output. Chapter 4 used it to light an LED for half a second
  at a time." Chapter 1 introduced Q and chapter 4 blinked it. → "Chapter 1 lit
  the Q LED and chapter 4 blinked it."
- "Keys to text": "Input stays on the keypad. The Q terminal only receives, and
  nothing in this ELF II brings serial in (a receive routine would sample an EF
  line ...)". Fine, and PLAN wants it here. ch11 repeats it and should cut its
  copy.
- PLAN says "9600 is out of reach". The chapter shows 9600 working without
  the delay loop (exercise 6), which is better. Check that no later chapter
  says 9600 cannot be done (none does now).
- `HEXCH`: keep this as the one full explanation of the hex-digit conversion
  (see 1.1).

## ch10-numbers

- "Two hex digits from a byte": cut the second half of the first section
  ("Start with `PUTDIG`, which takes a nibble in D. `SMI 10` subtracts 10 and
  leaves DF = 1 if there was no borrow ... (on the 1802 DF after a subtraction
  means 'no borrow', the opposite of what many processors do; chapter 5 went
  through it) ...") to "`PUTDIG` is chapter 9's `HEXCH` with a call of `PUTC`
  at the end." Keep the paragraph on `PUTHEX`'s `STXD` and the fall-through into
  `PUTDIG`, which is new and well explained.
- "1,200 baud" twice → "1200 baud".
- `fib.asm`: "That order is safe because `GHI`, `GLO`, `PHI` and `PLO` do not
  touch DF. On the 1802 only the additions, subtractions and shifts change DF
  (even `AND`, `OR` and `XOR` leave it alone), so the register moves carry the
  flag through." → "That order is safe because register moves leave DF alone
  (chapter 5)."
- "and the two instructions that handle the high byte are cheap insurance"
  (ch02 used "cheap insurance"). → "and the two instructions that handle the
  high byte cost two instruction times a line".
- "And it grows with the number." (in "Which method is faster") is a fragment
  standing as a paragraph beat. → "It also grows with the number: the 32-bit
  version in exercise 7 is ..." (or join it with a comma to the previous
  sentence).
- `decimal.asm` here and `decimal.asm` in ch05 (see 1.2). The opening of
  `tens.asm`'s header says "the same six numbers as decimal.asm". Make it
  "as decimal.asm below".
- "A sieve" has no voice issues. The breakdown of 24,017 is the kind of
  precision the book should have everywhere.

## ch11-monitor

- "A serial receive routine would read the incoming bits on one of the EF
  lines, the way `PUTC` sends them on Q, but nothing on this ELF II is wired to
  send them, and the card's Q terminal only listens." ch09 said it. → "Its
  input is the keypad and IN (chapter 9 explains why there is no serial input
  here)."
- "One entry": "Chapter 6 gave two ways to read the keypad. A key can be seen as a
  change ... which loses the third press of the same key in a row because the
  74C173 and the MM74C922 then hold the same digit twice and the byte does not
  move." This recap is fine and is what makes `GETB` readable. Shorten its
  hardware clause to "(chapter 6's third-press problem)".
- "The two calls to `DELAY` are for a real ELF II more than for the emulator. A
  push button's contacts bounce for a few milliseconds ..." → "The two calls to
  `DELAY`, 20 ms each, are chapter 4's settling pauses after the press and the
  release."
- "jump" three times (see 1.2). "a jump through the register" → "to load R3
  with the address and carry on". "The 1802's own jump through a register is
  `SEP R7`" → "The 1802's own way to go to an address held in a register is
  `SEP R7`".
- Unformatted `0x00` four times and "0x99" (see 1.2).
- "In practice that means you wait for the prompt, or for the address at the
  start of an `EE` line, before pressing IN." Good; this is what a person at
  the bench needs.
- The RCA VIP paragraph matches PLAN (one paragraph, facts that check). Keep it.

## ch12-card

- "frame" is used before ch13 defines it (see 1.2).
- "Two ports and a selection", second paragraph ("The 1802 has very little room
  for I/O. An `OUT` or `INP` carries its port number in the low three bits of
  the opcode ..."). Cut it to "Port 4 is already the keypad and the hex
  display, and seven output ports could never reach 256 registers, so the
  card takes two and uses one to say which register the other reaches."
- "Look at the third column again, because the two directions differ in a way the
  programs below depend on. `OUT` adds one to R(X) after sending, ... `INP`
  ... leaves R(X) where it was ..." Talks down and repeats ch06. → "As chapter 6
  showed, `INP` stores at M(R(X)) and leaves R(X) where it was, so a run of
  `INP`s writes every byte to one place unless something moves R(X) in
  between."
- `colors.asm`: "`HEXCH` turns a nibble into its ASCII digit by subtracting 10
  and looking at DF. After `SMI 10`, DF is 1 if there was no borrow, that is if
  D was 10 or more (chapter 5). The digits 0 to 9 then need `0x3A` ..." → "`HEXCH`
  is chapter 9's." Keep `PAIR` and the loop structure.
- "That separation is useful." (after `step.asm`) ends on a verdict. → join it to
  the next sentence: "Keeping codes and attributes apart in this way lets a
  program that highlights a menu entry, or marks text as selected, rewrite
  the attributes and leave the codes alone."
- "32K" → "32 KB" (in `clear.asm`).
- The `WREGS` wrong-count paragraph (1.3 million bytes, 46.8 seconds) is dry
  humor that comes from the machine. Keep it.

## ch13-frames

- "32K" twice → "32 KB".
- The two `RET`s (see 1.2). This chapter is where the rule must be stated
  for the rest of the book.
- "VBLANK is in bit 7 on purpose. `SHL` moves bit 7 into DF, ... and that is
  the whole of `WAITVB`". Fine.
- Standfirst: it lists four things joined by "and"/"so that" ("wait for the
  vertical blank, fit their work into ..., change registers without tearing
  the picture and let the card interrupt ..."). This is the list cadence in
  miniature. → "The card starts a new picture every 16.68 ms whether the 1802
  is ready or not. The programs here wait for the vertical blank, measure how
  much work fits in a frame's 1,866 instruction times, and change registers
  without tearing the picture; the last ones let the card interrupt the 1802
  instead."
- The figure caption "A whole frame after a switch to 8 × 8: `TYPE` 0x02,
  `PATTERN` 0x03E8." has unformatted hex.
- "Two consequences shape every program in Part III." followed by two. Fine.
- The firmware 60.00 Hz note (Q-04) is exactly the hardware honesty CLAUDE.md
  asks for. Keep it.
- Exercise 1's answer ("A change per line is possible, as exercise 8 shows,
  and a change within one is not.") is fine.

## ch14-bitmaps

- Prose "x" for "×" (41 places) and "x4"/"x2" for scales (see 1.2). The two
  tables (offsets, SPEC 2.1's sizes) use "x" too. Change them as well.
- "Turn the card's screen into a grid of pixels you address one by one: ..."
  (standfirst) uses an imperative with a colon, unlike every other
  standfirst. → "A bitmap layer makes the screen a grid of pixels addressed
  one by one. The programs compute where a pixel lives in VRAM at each color
  depth, plot it, draw lines with nothing but byte arithmetic, and make a
  still picture move by rewriting 48 bytes of palette a frame."
- `PLOT`: "`STXD` stores D at M(R2) and moves R2 down, so it pushes; ..." This is
  ch07's. Keep the packet idea and cut the definition.
- `LINE`: "Chapter 5 showed that `SM` leaves DF = 1 if there was no borrow
  and DF = 0 if the result went below zero." This one is justified, because the
  whole trick rests on it. Keep it, but make it a clause: "Because `SM` leaves
  DF = 0 exactly when the result went below zero (chapter 5), the question the
  algorithm asks ..."
- "The comparison sets the pattern for the rest of the book." Fine.
- "That is the general trade." Ends on a verdict. → fold it in: "The general
  trade is that the lower depths save VRAM and give finer pixels, but ..."
- "three-instruction-time" → "three-instruction".
- Exercise 8 (double buffering) is well judged. It needs ch13's `COMMIT` and
  ch13 points ahead to it.

## ch15-tiles

- "its arithmetic was unkind to a CPU that sends one byte per instruction".
  Good, dry. Keep.
- "The order of `MAIN` is deliberate." Short setup line. → "`MAIN` writes the
  register table first because its first entry resets the card, palette
  included, so any palette change has to come after it."
- `drift.asm`: there is a stray summary text "The whole of drift.asm" before
  Listing 15.2 (it shows as a paragraph in the text). If it is a `<details>`
  summary, that is fine, but no other chapter folds a listing. Either fold
  long listings everywhere or nowhere.
- "Measured with the harness's `work()` ... the loop costs 55 instruction
  times a frame". SNAKE quotes 40 for the same floor drift (`FLOORSC`). Say in
  SNAKE why the numbers differ (40 leaves out the `WAITVB` call).
- `tiletext.asm`: SNAKE numbers its font tiles 2(c − 32) + 1 and 2(c − 32) + 2,
  and this chapter numbers them 2c and 2c + 1. Both are right, but the SNAKE
  chapter should note the difference in one clause, since a reader will have
  just learned 2c.
- "VAULTS, in the repository's examples, solves the same problem the same
  way." ch06 and ch16 also mention VAULTS. Three mentions of a program the book
  never shows is enough. Keep this one and ch06's.

## ch16-blitter

- Unformatted hex, 44 values (see 1.2). This is the main fix in this chapter.
- "`WINDOW` and `BACKDROP` are shadowed registers, as both layers' registers
  are (chapter 13). A write goes into the pending copy, and with `AUTO` set,
  as it is from power-on, all the pending copies are applied together at the
  start of the next vertical blank. ..." → "`WINDOW` and `BACKDROP` are
  shadowed (chapter 13), so the only way to tear the window is to be writing
  its eight bytes when a blank begins." Keep the iris's reason.
- `INIT`: "That is why the floor is tile 0." Fine.
- `DRAWC`: "The 38 instruction times of arithmetic before the wait run while the
  blitter may still be working on the cell before, so on the card the 1802 and
  the blitter overlap." Good. ch17 and SNAKE should use the same wording when
  they mention it.
- `iris.asm`: "`STR`, `INC` and `GHI` in between leave DF alone." Cut it (see
  1.1).
- Exercise 4's answer says SNAKE's iris slides the picture with the corner.
  SNAKE's iris caption agrees ("Layers are anchored to the window's top-left
  corner, so the picture moves with that corner"). Keep both, and have SNAKE
  point to this exercise.
- The section count is 10 plus exercises, within PLAN.

## ch17-budget

- "32K" → "32 KB" ("the 32K of an ELF II").
- The listing with no caption (see 1.2).
- "Its strategy fits in a sentence. It goes straight on while ... `THINK` is
  that sentence in 1802." This is a setup and reveal, though a light one. →
  "Its strategy is to go straight on while the cell ahead is floor and, when it
  is not, to turn to whichever side is floor, tossing a coin when both are.
  `THINK` looks at the cell ahead ..."
- "SNAKE, the next chapter, is built the same way with more in every part,
  and its listing will look familiar once this one has been through your
  hands." Keep. This is the hand-over SNAKE must answer.
- "Nothing crashes; the next frame's work starts a frame late". Keep.
- The R0/R1 paragraph ("R0 and R1 are free for this in TRAIL and in SNAKE,
  though not in general ...") is the one place the book explains this. SNAKE
  should cut its own copy and point here.
- The ten-round measurement table (92, 630, 745, 1,018, 1,109.5, 56,248) is
  exactly what SNAKE's budget section should be compared against.
- Exercise 7's solution ("wins all ten") is a good stretch problem.

---

## snake

SNAKE has to read as chapter 18 of this book, not as a standalone article.
Chapters 7, 8, 12, 13, 15, 16 and 17 have now taught everything it
explains, so the chapter can be roughly half its length in prose while
keeping every figure, measured number and listing. The edits below take the
draft from the top.

### Format (PLAN 4.2 and section 7)

- Link `book.css` and delete the inline `<style>` (the CSS is the same).
  Add the chart classes it needs (`.bar`, `.tl`, `.chip`) as a small `<style>`
  of under 30 lines, if `book.css` does not already have them.
- `<title>Inside SNAKE · Programming the 1802</title>`, and add the
  `<meta name="description">` the other chapters have.
- Kicker: "The last chapter · A whole game" → `Chapter 18 · Part III: Video`.
- Footer: add `<p><a href="ch17-budget.html" rel="prev">← Chapter 17: A game on
  a budget</a> · <a href="index.html">Contents</a></p>` above the existing
  sentence, and no next link. Reword the existing sentence to match the other
  footers ("The program in this chapter is `web/examples/snake.asm` ... every
  number quoted here was measured on the project's reference model").
- Sections: 14 now, and PLAN allows 6 to 12. Once the ports section is cut
  into "The shape of the program" (see below) and "Text" is merged with
  "Time" or "Demo", it is 12 including Exercises. Rename the nav links to match.
- Listings: every program listing needs `data-from="snake.asm"` and the
  caption form "Excerpt from snake.asm. ...". Two of the current excerpts
  contain "..." lines (the `BLK` + `DM1` excerpt in Metacells, and the fast-call
  excerpt in Calls), which breaks the rule that an excerpt is a run of whole
  lines. Split each into two excerpts, or use the complete routine. Copy
  `web/examples/snake.asm` to `book/examples/snake/` and add
  `book/test/snake.test.mjs`, which checks the excerpts and every number the
  prose quotes. Neither exists yet.
- The four `.figs` items are fine. "1,866 instruction-times in one frame at 1.79
  MHz: the whole budget" → "1,866 instruction times in a frame at 1.79 MHz".
- Terms: "colour" → "color" (19 places, headings and captions included);
  "instruction-times" → "instruction times" (13); "ELF" → "ELF II" ("that ELF
  five whole frames", "the ELF's own two-digit hex display", "before the ELF
  runs it", "the way the ELF's keypad delivers them"); "centre" → "center";
  "neighbour" → "neighbor"; "instructions a second / per frame" → "instruction
  times"; "CALL and RETURN" → "SCRT's `CALL` and `RET`"; `RD.1` = 78 → `0x78`;
  "registers 10–12" / "(15)" → `0x10`-`0x12` / `0x15`; all hex in code font
  (11 places, see 1.2). Remove all 15 contractions, since no other chapter has
  one.

### Numbers to reconcile with earlier chapters (test before publishing)

- The budget chart's caption says the figures are "timing each subroutine from
  entry to return, call overhead included". `KEYED` is shown at 25, but an
  SCRT call and return alone is 33 (chapter 8), and `snake.asm`'s `KEYED` is 14
  instructions. `FLOORSC` is shown at 40, while chapter 15 measured the same
  drift at 55 with the `WAITVB` call. So at least some bars leave the call out.
  Re-measure in `snake.test.mjs` and make the caption say what was measured.
- `DRAWP` 68 here, against TRAIL's `DRAWP` 77 (chapter 17) and `DRAWC` 89 with
  its call (chapter 16). Add one sentence on where the 9 go: SNAKE takes the
  row's address from `ROWTAB` instead of shifting (chapter 16 says so), which
  more than pays for the group byte.
- "the blitter does it for 244" against chapter 16's fill at 92. Say what
  the 244 includes (`CLRREGS`, the `BWAIT`, `METAREGS`?).
- `RAND` "costs 54 instruction-times a byte" against chapter 8's lib `RAND` at
  72 a call. Say whether 54 is SNAKE's version with its seed on the variables
  page, and whether the call is included.
- "about 112,000 instructions a second", "about 1,866 instructions per frame"
  → "111,861 instruction times a second, 1,866 a frame" (chapter 4,
  chapter 13).
- "called with a bare `SEP R1`. They return with `SEP R3`, which costs one
  instruction each way." and in the register table "The hottest calls cost one
  instruction instead of thirty-three". Chapter 8 measured a fast call at 3
  instruction times (`SEP`, `BR NAME-1`, `SEP R3`). → "cost 3 instruction times
  of overhead instead of 33".

### Section by section

**Hero standfirst.** "Everything in this book comes together in one program:
2,400 lines of 1802 assembly that play a smooth, colourful SNAKE on a stock AVI
ELF II at 1.79 MHz. Rewriting the screen just once would take that ELF five
whole frames, so SNAKE never does it. It follows one rule instead: the 1802
keeps the game, and the card keeps the picture." (Colon joints, "just", a
setup and reveal, and a closing slogan.)
→ "SNAKE is 2,400 lines of 1802 assembly, a complete game for a stock AVI ELF
II at 1.79 MHz, and it is built the way chapter 17 built TRAIL: the game in
RAM, the picture in VRAM, and no frame that rewrites more than four cells of
the map."

**Start from the budget.**
- "Earlier chapters went through the 1802's instructions one by one. A game has
  to think about them as a total. The AVI ELF II runs its CDP1802 at 1.79 MHz.
  A machine cycle takes eight clocks, ... That leaves about 1,866 instructions
  per frame, ..." Re-teaches chapter 4 and chapter 13 and misdescribes what
  the earlier chapters did. → "Chapter 13 measured the frame at 1,866
  instruction times, and chapter 17 spent them on TRAIL, whose worst frame in
  ten rounds was 1,109.5. SNAKE does more in a frame than TRAIL: it has five
  status fields instead of three, apples to place, a light running along the
  body, and a demo player that thinks. The bars below are its routines,
  measured on the model over 8,000 frames of the demo against the frame's
  1,866."
- "Sending one byte to the card is one `OUT` instruction, about 8.9 µs. ...
  Redrawing the screen is therefore off the table, and the whole program is
  designed around that fact:" and the three bullets "Change only what changed
  / Hand anything bulk to the card / Spread work over frames". PLAN 7 names
  this as the list drawn into a conclusion. Cut both. Chapter 16 measured the
  9,600-byte clear and chapter 17 drew the lesson. If a bridge is wanted: "The
  9,600-byte map of layer 1 would take more than five frames to rewrite by
  `OUT` (chapter 16), so nothing in SNAKE's play loop touches more than the
  cells that changed."
- "Here is what the parts of SNAKE actually cost, measured ..." → folded into
  the first rewrite above.
- "Most of this chapter explains decisions like those two." Cut (a punchline
  ending).

**The shape of the program.**
- "Control moves between them with long branches. There is no scheduler or state
  machine, just code that reads in the same order as the game plays:" → "Control
  passes between them by long branches, as between TRAIL's three loops, and the
  program counter is the only record of which loop is running (chapter 17)."
- "Memory: two address spaces": all of it is chapter 12 (VRAM through
  registers) and chapter 17 ("State in RAM, picture in VRAM"). Cut it to the
  figure and one sentence: "SNAKE keeps TRAIL's split: the grid at `0x7000` and
  the variables at `0x7800` hold the game, and VRAM holds two maps, the tiles
  and the metacell library." Cut "SNAKE never reads the picture back ... reads
  are undefined." (chapter 16, chapter 17).
- "Registers have jobs": "An 1802 program with sixteen registers and no rules
  soon can't remember which register is free. SNAKE fixes the roles ..." →
  "SNAKE's registers follow the book's table (chapter 8), with chapter 17's
  additions." Keep the table, with the fixes listed under Numbers and Terms.

**Talking to the card: two ports.** PLAN 7 says to cut this to a paragraph
that keeps only what is SNAKE's. Delete the explanation of ports, `OUT`, the
two idioms and `WREGS` (chapter 12), and delete the `WREGS` listing, which is
`book/lib/wregs.asm`. Keep `INITREGS` and the window's starting point. Merge
what is left into "The shape of the program" as a subsection "Setup as data":
→ "SNAKE's setup is data. `WREGS` and `STREAM` in `book/lib` came from SNAKE,
and its whole register setup is one `WREGS` table, `INITREGS`, the first thing
it sends:" [listing] "The window starts as a point at the center of the screen,
X = `0x0140`, Y = `0x00F0`, with width and height 0, so the screen shows only
the black backdrop while the tiles load; the iris opens it later. At boot
`STREAM` sends 6,752 bytes of tiles, 1,280 of metacells and the palette,
13,676 instruction times, about an eighth of a second, all of it behind the
closed window."
- Cut "So nothing shows while the tiles load." (PLAN 7, setup and reveal.)
- Cut "Unlike other registers, a stream register stays selected ..." and
  "SNAKE's `STREAM` unrolls the loop eight times: ... 13 in all, against 48".
  Chapter 12 measured both. Delete the `STREAM` listing.

**Two layers.**
- "Layer 0: a floor for free": the wrap explanation repeats chapter 15. →
  "Layer 0 is chapter 15's `floor.asm`, which was SNAKE's floor first: an 8 × 8
  map of 128 bytes that the card repeats over the screen." Keep the drift cost,
  and say how the 40 relates to chapter 15's 55.
- "`TYPE` 0x2B means a tile map (3), 4 bpp (bits 3–2 = 10) and colour 0
  transparent (bit 5), so wherever a tile has colour 0 the floor shows through.
  That's why the snake can sit on the floor without the floor ever being redrawn
  around it." → "Layer 1's `TYPE` is `0x2B`, chapter 15's transparent 4 bpp
  tile layer, so the floor shows through the snake's color 0 and is never
  redrawn around it."
- "That bank number turns out to be the most useful animation tool the card has
  (see Colour)." → "SNAKE animates nearly everything through that bank (see
  Color)."
- Keep the register table.

**Metacells.** Chapter 16 built metacells from scratch and named them as
SNAKE's design. Keep what is particular to SNAKE: five groups of 32, banks 1
to 4 baked into groups 0 to 3, the group in the source's middle byte (chapter
16's last exercise), `ROWTAB`, and the 68. Cut the general explanation in the
first two paragraphs to one sentence pointing to chapter 16. Keep both figures.
- "Note the busy wait before the record is sent. The card ignores blitter
  registers while a blit is running, so a write too soon would be lost without
  any error. A blit this small finishes quickly, so the loop rarely goes round.
  A careful program still checks, because the spec promises no speed." This
  is the imperative "Note", re-teaching chapter 16 and a punchline. → cut,
  or one clause: "`DM1` is chapter 16's inline wait for `BUSY`."
- "Done by `OUT` the clear would cost five frames; this way it costs 244
  instruction-times." → keep with the reconciliation above.

**The grid.**
- "The rest is a deliberate waste of space, because with 64-byte rows a cell's
  address is pure bit arithmetic" (chapter 7, chapter 17). → "The rows are
  chapter 7's 64 bytes; the row is `(high − 0x70) × 4 + low ÷ 64`, the column
  `low & 0x3F`, and `DTAB` holds chapter 17's four steps."
- "That last field is the cleverest thing in the program. Each segment records
  which way the next one is, so the body is a linked list stored in the grid
  itself." → "The direction field makes the body a linked list stored in the
  grid: each segment records which way the next one, toward the head, lies."
- "There's no array of segments to shift and no length limit except the size of
  the field." → "No array of segments is kept or shifted, and the snake's length
  is limited only by the field."
- "Every move redraws exactly the cells that changed, and no more:" → "A move
  redraws four cells." (and keep the bullets, which are the move's steps, not a
  rhetorical list).
- "That's four metacell blits for about 630 instruction-times, a third of a
  frame, with all the game logic included." → "The four blits and the logic
  around them cost about 630 instruction times, a third of a frame; TRAIL's
  move of two cycles cost 745 (chapter 17)."

**Colour is the cheapest animation.** Rename it: → "Animation by palette
bank". Chapter 15's `banks.asm` taught the mechanism, so open with that:
"Chapter 15's `banks.asm` recolored every ball in a bank by rewriting nine
palette bytes. SNAKE's snake uses four banks, 1 to 4, ..." Cut "Change the 48
bytes of a bank's colours and every tile drawn in that bank changes at once,
wherever it is on the screen. The map is never touched."
- "The program draws nothing; the snake changes colour by itself." → "No cell
  is drawn during it."
- The palette caution paragraph repeats chapter 13 and chapter 14 on the palette
  not being shadowed. Keep only SNAKE's case: "SNAKE writes its palette soon
  after the blank begins, and the 192 bytes of the shimmer can run into the
  field's first rows, where a segment then changes a frame early."

**The window.**
- "That's eight bytes a frame for 24 frames, read from a table that the Python
  tool computed." → "Eight bytes a frame for 24 frames come from a 192-byte
  table that `tools/snake.py` computes. Chapter 16's `iris.asm` uses the same
  curve and stores only the sizes."
- Cut the shadowing paragraph ("Unlike the palette, `WINDOW` is a shadowed
  register ...") to its last sentence, about the closed window as a curtain.
  Point to chapter 16's exercise 4 for the picture moving with the corner.

**Time.**
- Cut the `WAITVB` explanation and its listing. Chapter 13 explained it and
  chapter 17 copied SNAKE's version with its frame counter. → "Every loop
  begins with SNAKE's `WAITVB`, the one chapter 17 copied, which counts frames
  in `V_FRAME`."
- "Done together they might overrun. So `PLAY` counts down the frames between
  moves and gives each job a frame of its own:" → "A move costs a third of a
  frame and placing an apple up to 811 instruction times, so `PLAY` never does
  both in one frame:" (the colon leads into the timeline figure and stays).
- "This 'mark it now, draw it later' pattern is the single most useful habit for
  a program on a budget." Cut it. Chapter 13 named the pattern and chapter 17
  measured it. Point back: "the dirty bits of chapter 13's `clock.asm` and
  chapter 17's `STATUS1`".
- "The keypad, and why SNAKE suits it" re-explains chapter 6. → "SNAKE needs no
  answer to chapter 6's third press, since pressing the direction the snake
  already has means nothing in SNAKE. Its `TURN` is TRAIL's with the pause key
  put back (chapter 17)." Cut "Some games have to work around that." and the
  queue explanation (chapter 17).

**Text without a text layer.**
- "The card has a text mode, but both layers are already in use as tile maps.
  So SNAKE's text is tiles too." → "Both layers are tile maps, so SNAKE's text
  is tiles, as in chapter 15's `tiletext.asm`, but shaded on a PC and numbered
  2(c − 32) + 1 over 2(c − 32) + 2 instead of 2c over 2c + 1."
- "Numbers as text" re-explains `INCD` (chapter 10, chapter 17). Cut it to
  "The score is five ASCII digits counted by `INCD` (chapter 10)". Cut "It's a
  good trade on an 1802, which has no divide instruction ..." (chapter 10
  measured the trade). Cut "That output costs one instruction." (a punchline),
  or fold it in: "... to the ELF II's hex display with one `OUT 4`".

**Calls.** Chapter 8 taught SCRT line by line and chapter 17 taught SNAKE's
two fast calls. PLAN 7: "The SCRT section can point to chapter 8 and keep only
SNAKE's fast calls." Cut the first paragraph to "SNAKE's subroutines are SCRT
calls (chapter 8), except the two that run most often." Keep the fast-call
listing (split, see Format).
- "The trick is the `SEP R3` placed before the label." (named in PLAN 7) → cut.
  The listing caption already says it, and chapter 8 introduced it.
- "The cost: these routines can't call others, and they take their arguments in
  fixed registers." → "Neither routine can call another, and both take their
  arguments in fixed registers."
- Cut the R0/DMA paragraph and point to chapter 17's "Fast calls on R0 and R1".
- "One page of variables" → one sentence: "SNAKE's 42 variables live on page
  `0x78`, TRAIL's arrangement (chapter 17)." Cut "Each name in the source is
  just an offset".

**The demo.**
- "It's deliberately simple, and it loses eventually, which is right for a demo."
  (named in PLAN 7) → "`THINK` looks no further than the cell beyond each
  choice, and in a long demo the snake boxes itself in sooner or later."
- "and that's why the demo's move frames use 70–90% of the frame". Make it
  agree with the budget section ("usually reach 73%, worst 93%").
- "Random numbers": cut to "`RAND` is chapter 5's xorshift16 as chapter 8
  packaged it, with its seed on the variables page; ..." plus the reconciled
  cost. "The person's reaction time is the source of randomness." (named in
  PLAN 7) → cut. The previous sentence already says it.

**What Python does.**
- "That split is the design advice of this chapter in small. Work that only has
  to be done once belongs on the big computer, ahead of time. The 1802's time is
  for what can only be known while the game runs." Stacked aphorisms. →
  "`tools/snake.py` does on a PC everything that can be computed before the
  game runs, so the 1802 computes only what depends on play."
- "aren't written by hand" → "are not written by hand". "can't drift" →
  "cannot drift".

**Where to go from here → Exercises.** Cut "Keep the truth in RAM. Change only
what changed. Give the card the bulk, and give each job its own frame." (named
in PLAN 7). Turn the bullets into `<ol class="ex">` with answers, and add
checkable questions, as PLAN 4.2 requires:
1. (check) SNAKE's `DRAWP` costs 68 and TRAIL's 77. Where does the difference
   come from? Answer: `ROWTAB` against shifting (chapter 16's remark), less the
   group byte.
2. (check) Why does a segment's direction point toward the head and not toward
   the tail? Answer: `TAILMV` starts at the tail and must find the next
   segment, and the head end grows by writing the old head's direction.
3. (check, from the current first bullet) Let the floor drift during play: from
   the measured `FLOORSC` and the worst frame (93 %), does it fit? Answer with
   the numbers.
4. (program) Give the walls a pulse in a bank of their own (the current second
   bullet), with a tested solution in `book/examples/snake/`.
5. (program) A fifth snake bank: the shimmer grows from 192 to 240 palette
   bytes. Compute its cost from `SHIMSTEP`'s 432 for 192, and say whether it
   fits beside a move.
6. (harder) Interrupts instead of polling. The current bullet mentions only the
   selection hazard. It must also say that R1 is `DRAWP`'s program counter, so
   an interrupt routine needs `DRAWP` moved off R1 first (chapter 17's "Fast
   calls on R0 and R1"), and that the startup's `DIS` would have to be
   followed by chapter 13's `RET` with an inline byte.
7. (harder, open) A new game on the same skeleton (Sokoban, Boulder Dash),
   pointing to VAULTS as a worked example in the repository.

End with no summary. If anything, end with one sentence: the repository's
other games (`gems.asm`, `lander.asm`, `artillery.asm`, `vaults.asm`) are built
on the same skeleton, which gives a reader somewhere to go.
