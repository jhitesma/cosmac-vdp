; ex5-down.asm (chapter 3, exercise 5): R8 counts down from 0x0300 and
; the display shows R8.1: 03 for a single pass, then 02, 01, 00, FF, FE
; and on round, each for 1,536 instruction times.

STACK   = 0x7FFF

        .org 0
        LDI HIGH(STACK)
        PHI R2
        LDI LOW(STACK)
        PLO R2
        SEX R2
        LDI 0x03
        PHI R8
        LDI 0x00
        PLO R8                  ; R8 = 0x0300
DN1:    GHI R8                  ; show first, or 03 never shows
        STR R2
        OUT 4
        DEC R2
        DEC R8                  ; R8.0 borrows from R8.1
        BR DN1
