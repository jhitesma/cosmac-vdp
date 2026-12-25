; ex6-sum.asm (chapter 6, exercise 6): the sum of two entered bytes.
; Two keys and IN, twice. The display shows the first byte, then the
; low byte of the sum; Q lights if the sum carried past FF.

STACK   = 0x7FFF

        .org 0
        LDI HIGH(STACK)
        PHI R2
        LDI LOW(STACK)
        PLO R2
        SEX R2
        LDI 0
        STR R2
        OUT 4
        DEC R2
SU1:    BN4 SU1                 ; the first byte
        LDI 0                   ; 770 instruction times: let the
        PLO RE                  ; contacts settle, as chapter 4
SU5:    DEC RE
        GLO RE
        BNZ SU5
        INP 4
        PLO R7
        OUT 4
        DEC R2
SU2:    B4 SU2                  ; IN up
        LDI 0                   ; 770 instruction times: let the
        PLO RE                  ; contacts settle again
SU6:    DEC RE
        GLO RE
        BNZ SU6
SU3:    BN4 SU3                 ; the second byte
        INP 4                   ; at M(R2): the operand of ADD
        GLO R7
        ADD                     ; DF = the carry
        STR R2
        OUT 4
        DEC R2
        BNF SU4
        SEQ
SU4:    IDL
