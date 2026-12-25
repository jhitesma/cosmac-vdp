; ex1-loop.asm (chapter 4, exercise 1): how long after reset does Q light?

STACK   = 0x7FFF

        .org 0
        LDI HIGH(STACK)
        PHI R2
        LDI LOW(STACK)
        PLO R2
        SEX R2
        LDI 10
        PLO R7
EL1:    LDI 200
        PLO R8
EL2:    DEC R8
        GLO R8
        BNZ EL2
        DEC R7
        GLO R7
        LBNZ EL1
        SEQ
        IDL
