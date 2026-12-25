; poke.asm (chapter 2): the stack prologue, then three bytes shown
; through memory with STR R2 / OUT 4 / DEC R2. The assembler works
; out all three: 7F, FF, then A5, where the 1802 stops at IDL.

STACK   = 0x7FFF

        .org 0
        LDI HIGH(STACK)
        PHI R2
        LDI LOW(STACK)
        PLO R2
        SEX R2
        LDI HIGH(STACK)                 ; 0x7F
        STR R2
        OUT 4
        DEC R2
        LDI LOW(STACK)                  ; 0xFF
        STR R2
        OUT 4
        DEC R2
        LDI 0x5A ^ 0xFF                 ; 0xA5, every bit of 0x5A flipped
        STR R2
        OUT 4
        DEC R2
        IDL
