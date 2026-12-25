; mul8.asm (chapter 5): 8 x 8 -> 16 multiply by shift and add.
; The display shows the high byte of MCAND x MPLIER; press IN for the
; low byte. 200 x 123 = 24,600, which is 0x6018.

STACK   = 0x7FFF

        .org 0
        LDI HIGH(STACK)
        PHI R2
        LDI LOW(STACK)
        PLO R2
        SEX R2
        LDI HIGH(MCAND)
        PHI R9
        LDI LOW(MCAND)
        PLO R9
        LDA R9                  ; the multiplicand stays at M(R2)
        STR R2
        LDN R9                  ; R7 = 0x00, then the multiplier
        PLO R7
        LDI 0
        PHI R7
        LDI 8                   ; one pass per multiplier bit
        PLO R8
ML1:    GLO R7                  ; DF = the multiplier's next bit
        SHR
        BNF ML2                 ; a 0 adds nothing, and leaves DF = 0
        GHI R7
        ADD
        PHI R7                  ; DF = the add's carry, the product's bit 8
ML2:    GHI R7                  ; carry, high and low, right one bit
        SHRC
        PHI R7
        GLO R7
        SHRC
        PLO R7
        DEC R8
        GLO R8
        BNZ ML1
DONE:   GHI R7
        STR R2
        OUT 4
        DEC R2
PRESS:  BN4 PRESS               ; wait for IN
FREE:   B4 FREE                 ; and for its release
        GLO R7
        STR R2
        OUT 4
        DEC R2
        IDL

MCAND:  .db 200
MPLIER: .db 123
