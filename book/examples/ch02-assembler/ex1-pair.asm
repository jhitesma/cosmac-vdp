; ex1-pair.asm (chapter 2, exercise 1): assemble this by hand.
; R9 points at two bytes, which go to the display; then Q lights.

STACK   = 0x7FFF

        .org 0
        LDI HIGH(STACK)
        PHI R2
        LDI LOW(STACK)
        PLO R2
        SEX R2
        LDI HIGH(PAIR)
        PHI R9
        LDI LOW(PAIR)
        PLO R9
        SEX R9
        OUT 4
        OUT 4
        SEX R2
        SEQ
HOLD:   BR HOLD
PAIR:   .db 0x19, 0x02
