; blink.asm (chapter 4): Q on for half a second, off for half a second.
; Watch the Q LED. Each half takes 56,006 instruction times, 500.68 ms,
; so the light runs 0.14 % slow.

STACK   = 0x7FFF

        .org 0
        LDI HIGH(STACK)
        PHI R2
        LDI LOW(STACK)
        PLO R2
        SEX R2
BLINK:  BQ BL1                  ; Q is on: turn it off
        SEQ
        BR BL2
BL1:    REQ
        BR BL2                  ; goes nowhere: it evens the two paths
BL2:    LDI 50                  ; 50 hundredths
        PLO RF
DL1:    LDI 0                   ; 256 turns of 3
        PLO RE
DL2:    DEC RE
        GLO RE
        BNZ DL2
        LDI 115                 ; 115 more
        PLO RE
DL3:    DEC RE
        GLO RE
        BNZ DL3
        DEC RF
        GLO RF
        BNZ DL1
        BR BLINK
