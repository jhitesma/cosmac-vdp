# The book's voice

This is a book on programming the CDP1802, from binary up to a complete video
game (SNAKE) on an AVI ELF II with the COSMAC VDP card. Every chapter is
written by a different hand and must read as one author wrote it. These rules
come from the person the book is for; follow them over any habit of your own.

## Who is reading

A college student: bright, willing to work, new to assembly language and to
this machine. They may have written some Python or C. They do not need to be
told that something is "exciting" or "powerful", that a mistake is "okay", or
that they "might be wondering". Write to them as a colleague who knows the
machine well and is explaining it over a bench, not as a teacher addressing a
class. Assume they will reread a hard paragraph; do not pre-chew it.

Never talk down. No "don't worry", "simply", "just", "easy", "as you can
see", "it's that simple", "let's dive in", "in this chapter we will learn".
No cheerleading, no praise for the reader, no "great job".

## Rhythm: avoid the generated cadence

The person who asked for this book noticed a pattern in the draft chapter and
called it out: "this, this and this... so this." It sounds generated and gets
repetitive fast. Specifically, do not:

- list three things and then draw a conclusion from them, paragraph after
  paragraph ("The CPU is slow, memory is small and the screen is big. So the
  card does the drawing.");
- reach for groups of three by default (three adjectives, three clauses,
  three examples). Use two, or four, or one, as the content needs;
- write the setup-and-reveal line ("Here's the thing:", "The trick?", "The
  answer is simple:", "It turns out that...", "Not X, but Y.", "X isn't
  just Y, it's Z.");
- end paragraphs on a short punchy summary sentence ("And that's the whole
  idea.", "That's the point.", "Simple, but effective.");
- open sections with a rhetorical question;
- use colons and em dashes as the main joint between clauses. One em dash a
  page is plenty; prefer a full stop or a comma;
- stack short fragments for drama ("Four cycles. Every time. No exceptions.");
- write headings like "Why this matters", "The big picture", "Putting it all
  together", "Wrapping up", "Key takeaways".

Instead: vary sentence length the way a person does when they are thinking
about the subject and not about the prose. Let a paragraph run long when the
idea needs it. Connect ideas with the reason that connects them ("because the
1802 has no call instruction, ..."), not with a colon. Prefer the concrete
case to the general statement: show the byte, the register, the cycle count.
Say a thing once.

A test for every paragraph: could it have been written about any CPU, by
someone who has not used this one? If so, cut it or make it specific.

## Register

- Plain, precise English. American spelling is fine; be consistent
  ("color" in prose, but register and label names as the hardware spells them,
  e.g. `PAL_DATA`).
- Technical terms are defined once, where first needed, then used without
  apology. The glossary of terms the plan fixes (book/PLAN.md) wins over
  synonyms: if the plan says "instruction time", do not also say "tick".
- Numbers: the book's assembler (`tools/asm1802.py`) takes Python
  expressions, so hex is `0x7F` in code. Prose follows PLAN.md's convention
  exactly (`7FH` and `$7F` never appear, since the assembler rejects them).
- First person plural ("we") sparingly, for working through a program
  together. Second person ("you") for what the reader does at the keyboard.
  Never "I".
- Humour is allowed when it is dry and comes from the machine itself. No
  jokes for their own sake.

## What a chapter contains

- Real programs the reader types into the emulator
  (https://jhitesma.github.io/cosmac-vdp/emulator/, Ctrl+Enter assembles and
  runs) or into an ELF II, and runs. Every listing in the book assembles with
  `tools/asm1802.py` and does what the text says it does, checked by a test.
- Prose that explains *why* the code is shaped the way it is, not a
  line-by-line paraphrase of the comments.
- Exercises at the end: a few that check understanding, at least one that
  makes the reader write a program, and one harder problem that stretches.
  Answers for the checkable ones go in a `<details>` block; programming
  exercises get a worked solution that is also tested.
- No summary section. The chapter ends with its exercises, and optionally one
  short paragraph pointing to what the next chapter needs from this one.

## Before and after

Too generated:

> The 1802 has sixteen registers, no stack pointer and no call instruction.
> So how does it call subroutines? Here's the trick: any register can be the
> program counter. That's the key to everything.

Better:

> Any of the 1802's sixteen 16-bit registers can be the program counter; a
> four-bit register called P says which one. `SEP R5` sets P to 5, and the
> next instruction comes from wherever R5 points. That is the whole of the
> 1802's subroutine call, and the rest of this chapter is about living with
> how little it does: R5 now points just past the routine's last
> instruction, nothing remembers where you came from, and the routine cannot
> call another one the same way without help.
