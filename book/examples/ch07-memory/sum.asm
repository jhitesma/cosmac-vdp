; sum.asm (chapter 7): adds a table of ten 16-bit numbers, the powers
; of three from 1 to 19,683. The display shows the high byte of the
; total; press IN for the low byte. The total, 29,524, is 0x7354.

STACK   = 0x7FFF
COUNT   = 10                    ; entries in POWERS

        .org 0
        LDI HIGH(STACK)
        PHI R2
        LDI LOW(STACK)
        PLO R2
        SEX R2

        LDI HIGH(POWERS)
        PHI R7
        LDI LOW(POWERS)
        PLO R7
        LDI 0                   ; R8 = the total so far
        PHI R8
        PLO R8
        LDI COUNT
        PLO R9                  ; R9.0 = entries still to add
        SEX R7                  ; X = R7: ADD and ADC read the table
SM1:    GLO R8
        ADD                     ; the entry's low byte
        PLO R8
        IRX
        GHI R8
        ADC                     ; its high byte, plus the carry
        PHI R8
        IRX
        DEC R9
        GLO R9
        BNZ SM1
        SEX R2                  ; X = 2 again

        GHI R8
        STR R2
        OUT 4
        DEC R2
SM3:    BN4 SM3                 ; wait for IN
        GLO R8
        STR R2
        OUT 4
        DEC R2
        IDL

; low byte first, so the carry goes the way the table is read
POWERS: .db LOW(1), HIGH(1)
        .db LOW(3), HIGH(3)
        .db LOW(9), HIGH(9)
        .db LOW(27), HIGH(27)
        .db LOW(81), HIGH(81)
        .db LOW(243), HIGH(243)
        .db LOW(729), HIGH(729)
        .db LOW(2187), HIGH(2187)
        .db LOW(6561), HIGH(6561)
        .db LOW(19683), HIGH(19683)
