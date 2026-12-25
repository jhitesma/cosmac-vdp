; ex7-divide.asm (chapter 5, exercise 7): DIVIDEND / DIVISOR by shift
; and subtract. The display shows the quotient; press IN for the
; remainder. 200 / 7 is 28 remainder 4: 1C, then 04.

STACK   = 0x7FFF

        .org 0
        LDI HIGH(STACK)
        PHI R2
        LDI LOW(STACK)
        PLO R2
        SEX R2
        LDI HIGH(DIVIDEND)
        PHI R9
        LDI LOW(DIVIDEND)
        PLO R9
        LDA R9                  ; R7.0 = the dividend, becoming the quotient
        PLO R7
        LDN R9                  ; the divisor stays at M(R2)
        STR R2
        LDI 0                   ; R7.1 = the remainder
        PHI R7
        LDI 8                   ; one pass per quotient bit
        PLO R8
DV1:    GLO R7                  ; remainder and dividend left one bit
        SHL
        PLO R7
        GHI R7
        SHLC
        PHI R7
        BNF DV2                 ; no ninth bit: try the divisor
        SM                      ; a ninth bit: it always goes
        BR DV3
DV2:    SM
        BNF DV4                 ; a borrow: it did not go
DV3:    PHI R7
        INC R7                  ; quotient bit 1 (bit 0 was 0)
DV4:    DEC R8
        GLO R8
        BNZ DV1
        GLO R7
        STR R2
        OUT 4
        DEC R2
PRESS:  BN4 PRESS               ; wait for IN
FREE:   B4 FREE                 ; and for its release
        GHI R7
        STR R2
        OUT 4
        DEC R2
        IDL

DIVIDEND:
        .db 200
DIVISOR:
        .db 7
