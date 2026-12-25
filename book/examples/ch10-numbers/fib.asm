; fib.asm (chapter 10): the Fibonacci numbers that fit in 16 bits,
; 0 to 46368, one a line in decimal (PUTDEC and DIV16 from decimal.asm).
; Watch the Q terminal; it ends at IDL.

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

MAIN:   LDI 0
        PHI R8                  ; R8 = 0, the number to print
        PLO R8
        PHI R9                  ; R9 = 1, the one after it
        PLO RB                  ; RB.0 = 0: the last sum did not carry
        LDI 1
        PLO R9
FB1:    GHI R8                  ; print R8 through R7, which PUTDEC uses up
        PHI R7
        GLO R8
        PLO R7
        SEP R4
        .db HIGH(PUTDEC), LOW(PUTDEC)
        SEP R4
        .db HIGH(PRINT), LOW(PRINT)
        .db 13, 10, 0
        GLO RB
        BNZ FB3                 ; R9 had no room: R8 was the last
        GLO R8                  ; RA = R8 + R9
        STR R2
        GLO R9
        ADD
        PLO RA
        GHI R8
        STR R2
        GHI R9
        ADC                     ; DF = 1 if the sum needs 17 bits
        PHI RA
        GHI R9                  ; R8 = R9
        PHI R8
        GLO R9
        PLO R8
        GHI RA                  ; R9 = RA
        PHI R9
        GLO RA
        PLO R9
        BNF FB1                 ; none of these moves touch DF
        LDI 1
        PLO RB                  ; print R8 once more, then stop
        BR FB1
FB3:    IDL

; PUTDEC: send R7 as an unsigned decimal number, with no leading zeros.
; The digits come out of DIV16 last first, so they wait on the stack
; above a 0 that marks the end. R7 is left 0. Uses RE, RF.
PUTDEC: LDI 0
        STXD                    ; the end marker
PN1:    LDI 10
        SEP R4
        .db HIGH(DIV16), LOW(DIV16)
        ADI 0x30                ; the remainder as an ASCII digit
        STXD
        GHI R7                  ; until the quotient is 0
        BNZ PN1
        GLO R7
        BNZ PN1
PN2:    IRX                     ; pop the digits, first digit first
        LDX
        BZ PN3                  ; the marker: R2 is back where it was
        SEP R4
        .db HIGH(PUTC), LOW(PUTC)
        BR PN2
PN3:    SEP R5

; DIV16: R7 = R7 / D and D = the remainder, for a divisor of 1-255, by
; 16 steps of shift and subtract. Uses RE, RF and one byte at M(R2).
DIV16:  STR R2                  ; the divisor, for SM
        LDI 16
        PLO RE                  ; steps left
        LDI 0
        PLO RF                  ; the remainder so far
DV1:    GLO R7                  ; R7 one place left: the top bit to DF
        SHL
        PLO R7
        GHI R7
        SHLC
        PHI R7
        GLO RF                  ; and on into the remainder
        SHLC
        PLO RF
        BDF DV2                 ; a ninth bit: the divisor surely fits
        SM
        BNF DV3                 ; a borrow: it does not fit, the bit is 0
        BR DV4
DV2:    SM
DV4:    PLO RF                  ; it fits: keep the difference
        INC R7                  ; and make this bit of the quotient 1
DV3:    DEC RE
        GLO RE
        BNZ DV1
        GLO RF
        SEP R5

; PUTC: send D on Q as one 8N1 character at 1200 baud (1.79 MHz), for
; the card's Q terminal. Q on is a start bit or a 0. Every bit lasts
; 12 + 3 x BITN = 93 instruction times, 831 us. Uses RE, RF.
BITN    = 27
PUTC:   PHI RF                  ; the bits to send
        LDI 8
        PLO RF                  ; bits left
        SEQ                     ; start bit
        GLO RF                  ; 5 pads: the start bit is 93 too
        GLO RF
        GLO RF
        GLO RF
        GLO RF
PC1:    LDI BITN
        PLO RE
PC2:    DEC RE
        GLO RE
        BNZ PC2
        GHI RF
        SHR                     ; DF = the next bit, LSB first
        PHI RF
        BDF PC3
        SEQ                     ; 0: Q on
        BR PC4
PC3:    REQ                     ; 1: Q off
        BR PC4
PC4:    GLO RF                  ; pad
        DEC RF
        GLO RF
        BNZ PC1
        LDI BITN
        PLO RE
PC5:    DEC RE
        GLO RE
        BNZ PC5
        GLO RF                  ; 4 pads: the last data bit is 93 too
        GLO RF
        GLO RF
        GLO RF
        REQ                     ; stop bit
        LDI BITN
        PLO RE
PC6:    DEC RE                  ; hold it for at least a bit
        GLO RE
        BNZ PC6
        SEP R5

; PRINT: send the zero-ended string that follows the call
;         SEP R4 / .db HIGH(PRINT), LOW(PRINT) / .db "text", 0
; and return to the byte after its 0. Uses RE, RF.
PRINT:  LDA R6
        BZ PR9
        SEP R4
        .db HIGH(PUTC), LOW(PUTC)
        BR PRINT
PR9:    SEP R5

; PUTS: send the zero-ended string at R8; R8 is left just past the 0.
; Uses RE, RF.
PUTS:   LDA R8
        BZ PS9
        SEP R4
        .db HIGH(PUTC), LOW(PUTC)
        BR PUTS
PS9:    SEP R5
