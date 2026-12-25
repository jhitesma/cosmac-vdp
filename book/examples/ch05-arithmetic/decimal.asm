; decimal.asm (chapter 5): the display counts 00 to 99 once a second,
; in decimal. Each digit is a nibble that never goes past 9 (binary-
; coded decimal), so the hex display reads as a decimal one.

STACK   = 0x7FFF

        .org 0
        LDI HIGH(STACK)
        PHI R2
        LDI LOW(STACK)
        PLO R2
        SEX R2
        LDI 0                   ; the count: two decimal digits in R7.0
        PLO R7
SHOW:   GLO R7
        STR R2
        OUT 4
        DEC R2
        LDI 100                 ; a second is 100 hundredths
        PLO R8
DL1:    LDI 0                   ; 256 turns of 3
        PLO R9
DL2:    DEC R9
        GLO R9
        BNZ DL2
        LDI 115                 ; 115 more
        PLO R9
DL3:    DEC R9
        GLO R9
        BNZ DL3
        DEC R8
        GLO R8
        BNZ DL1
        GLO R7                  ; one more
        ADI 1
        PLO R7
        ANI 0x0F                ; units digit 10?
        XRI 0x0A
        BNZ SHOW
        GLO R7                  ; 6 more turns 0x0A into 0x10
        ADI 6
        PLO R7
        XRI 0xA0                ; and after 99 comes 00
        BNZ SHOW
        PLO R7                  ; D = 0 here
        BR SHOW
