; ex4-sum2.asm (chapter 8, exercise 4): SUM2 adds its two inline bytes.
; The display shows 25 + 13 = 38. Press IN: it shows 99 + 99, which is
; 0x132, as 32, and Q lights for the carry SUM2 hands back in DF.

; ---- Startup: R2 the stack, R3 the PC, R4 CALL, R5 RETURN (SCRT)
STACK   = 0x7FFF

        .org 0
        DIS                     ; X = P = 0, interrupts off
        .db 0x00
        LDI HIGH(STACK)
        PHI R2
        LDI LOW(STACK)
        PLO R2
        LDI HIGH(CALL)
        PHI R4
        LDI LOW(CALL)
        PLO R4
        LDI HIGH(RET)
        PHI R5
        LDI LOW(RET)
        PLO R5
        LDI HIGH(MAIN)
        PHI R3
        LDI LOW(MAIN)
        PLO R3
        SEX R2
        SEP R3                  ; on to MAIN, with R3 as the PC

; ---- SCRT: call with SEP R4 / .db HIGH(sub), LOW(sub); return with SEP R5
        SEP R3
CALL:   PHI RF
        SEX R2
        GHI R6
        STXD
        GLO R6
        STXD
        GHI R3
        PHI R6
        GLO R3
        PLO R6
        LDA R6
        PHI R3
        LDA R6
        PLO R3
        GHI RF
        BR CALL-1
        SEP R3
RET:    PHI RF
        SEX R2
        GHI R6
        PHI R3
        GLO R6
        PLO R3
        INC R2
        LDA R2
        PLO R6
        LDN R2
        PHI R6
        GHI RF
        BR RET-1

MAIN:   SEP R4
        .db HIGH(SUM2), LOW(SUM2)
        .db 0x25, 0x13
MN1:    BN4 MN1                 ; wait for IN
        SEP R4
        .db HIGH(SUM2), LOW(SUM2)
        .db 0x99, 0x99
        BNF MN2                 ; DF came back through RET
        SEQ
MN2:    IDL

; SUM2: show the sum of the two inline bytes; DF = the carry out.
SUM2:   LDA R6
        STR R2
        LDA R6
        ADD
        STR R2
        OUT 4
        DEC R2
        SEP R5
