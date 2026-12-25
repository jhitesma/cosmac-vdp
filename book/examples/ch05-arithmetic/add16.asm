; add16.asm (chapter 5): adds two 16-bit numbers a byte at a time.
; The display shows the high byte of the sum; press IN for the low byte.
; Q lights if the sum carried out of 16 bits.

STACK   = 0x7FFF

        .org 0
        LDI HIGH(STACK)
        PHI R2
        LDI LOW(STACK)
        PLO R2
        SEX R2
        LDI HIGH(NUMA)          ; R9 walks the four bytes of data
        PHI R9
        LDI LOW(NUMA)
        PLO R9
        LDA R9                  ; R7 = NUMA
        PHI R7
        LDA R9
        PLO R7
        LDA R9                  ; R8 = NUMB
        PHI R8
        LDA R9
        PLO R8
SUM:    GLO R8                  ; low bytes first: their carry goes to DF
        STR R2
        GLO R7
        ADD
        PLO R7
        GHI R8                  ; high bytes, plus that carry
        STR R2
        GHI R7
        ADC
        PHI R7
        BNF SUMHI               ; DF = the carry out of bit 15
        SEQ
SUMHI:  GHI R7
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

NUMA:   .db 0x3A, 0x9C          ; 0x3A9C, high byte first
NUMB:   .db 0xE5, 0xF7          ; 0xE5F7
