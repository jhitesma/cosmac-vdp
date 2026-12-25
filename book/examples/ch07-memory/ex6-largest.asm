; ex6-largest.asm (chapter 7, exercise 6): finds the largest byte in a
; table of twelve, counting them as unsigned (0-255), and shows it: C8.

STACK   = 0x7FFF
COUNT   = 12

        .org 0
        LDI HIGH(STACK)
        PHI R2
        LDI LOW(STACK)
        PLO R2
        SEX R2

        LDI HIGH(TABLE)
        PHI R7
        LDI LOW(TABLE)
        PLO R7
        LDI COUNT
        PLO R9                  ; R9.0 = entries to look at
        LDI 0
        PLO RB                  ; RB.0 = the largest so far
        SEX R7                  ; X = R7: SD and LDX read the entry
LG1:    GLO RB
        SD                      ; entry - largest; DF = 0 on a borrow
        BNF LG2                 ; a borrow: the entry is smaller
        LDX
        PLO RB                  ; a new largest
LG2:    IRX
        DEC R9
        GLO R9
        BNZ LG1
        SEX R2

        GLO RB
        STR R2
        OUT 4
        DEC R2
        IDL

TABLE:  .db 0x3C, 0x91, 0x07, 0x55, 0xC8, 0x7F
        .db 0x00, 0xC7, 0x12, 0xA0, 0x80, 0x64
