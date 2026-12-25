; ex7-sixtieth.asm (chapter 4, exercise 7): the display counts sixtieths
; of a second. Two sixtieths of 1,864 instruction times and one of 1,865 make
; three sixtieths 7 parts in a million short.

STACK   = 0x7FFF

        .org 0
        LDI HIGH(STACK)
        PHI R2
        LDI LOW(STACK)
        PLO R2
        SEX R2
        LDI 0
        PLO R7
        LDI 3                   ; every third sixtieth is long
        PLO R8
SIXTH:  GLO R7                  ; show the count
        STR R2
        OUT 4
        DEC R2
        INC R7
        DEC R8
        GLO R8
        BZ TK1                  ; the third sixtieth
        BR TK2
TK1:    LDI 3                   ; one instruction time longer
        PLO R8
TK2:    LDI 0                   ; 256 turns of 3
        PLO RE
TK3:    DEC RE
        GLO RE
        BNZ TK3
        LDI 0                   ; 256 more
        PLO RE
TK4:    DEC RE
        GLO RE
        BNZ TK4
        LDI 104                 ; and 104
        PLO RE
TK5:    DEC RE
        GLO RE
        BNZ TK5
        BR SIXTH
