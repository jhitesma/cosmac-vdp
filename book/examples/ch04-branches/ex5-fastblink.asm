; ex5-fastblink.asm (chapter 4, exercise 5): blink.asm, but while IN is
; held each half of the blink is a tenth of a second instead of a half.

STACK   = 0x7FFF

        .org 0
        LDI HIGH(STACK)
        PHI R2
        LDI LOW(STACK)
        PLO R2
        SEX R2
FBLINK: BQ FB1                  ; Q is on: turn it off
        SEQ
        BR FB2
FB1:    REQ
        BR FB2                  ; evens the two paths
FB2:    LDI 50                  ; half a second...
        BN4 FB3
        LDI 10                  ; ...or a tenth while IN is held
FB3:    PLO RF
FB4:    LDI 0                   ; 256 turns of 3
        PLO RE
FB5:    DEC RE
        GLO RE
        BNZ FB5
        LDI 115                 ; 115 more
        PLO RE
FB6:    DEC RE
        GLO RE
        BNZ FB6
        DEC RF
        GLO RF
        BNZ FB4
        BR FBLINK
