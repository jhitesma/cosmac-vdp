; primes.asm (chapter 10): the sieve of Eratosthenes over 0-1023, a
; byte a number at 0x7000, then the primes it leaves, ten a line in
; decimal. Watch the Q terminal; it ends at IDL.

SIEVE   = 0x7000                ; 1024 bytes: 0 = still a candidate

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

MAIN:   LDI HIGH(SIEVE)         ; clear the sieve: every number a candidate
        PHI RA
        LDI LOW(SIEVE)
        PLO RA
SV1:    LDI 0
        STR RA
        INC RA
        GHI RA
        XRI HIGH(SIEVE + 1024)
        BNZ SV1
        LDI 2
        PLO R9                  ; p, the number whose multiples go
SV2:    LDI HIGH(SIEVE)
        PHI RA
        GLO R9
        PLO RA                  ; RA = SIEVE + p
        LDN RA
        BNZ SV4                 ; p is crossed out: so are its multiples
        GLO R9
        STR R2                  ; p, for ADD
SV3:    GLO RA                  ; RA = RA + p, the next multiple
        ADD
        PLO RA
        GHI RA
        ADCI 0
        PHI RA
        XRI HIGH(SIEVE + 1024)
        BZ SV4                  ; past 1023
        LDI 1
        STR RA                  ; cross it out
        BR SV3
SV4:    INC R9
        GLO R9
        XRI 32
        BNZ SV2                 ; p = 32 would start at 1024
SIEVED:
        LDI HIGH(SIEVE + 2)     ; now print what is left, from 2
        PHI RA
        LDI LOW(SIEVE + 2)
        PLO RA
        LDI 10
        PLO RB                  ; numbers left on this line
PR1:    LDN RA
        BNZ PR3                 ; crossed out
        GHI RA                  ; R7 = RA - SIEVE, the number
        SMI HIGH(SIEVE)
        PHI R7
        GLO RA
        PLO R7
        SEP R4
        .db HIGH(PUTDEC), LOW(PUTDEC)
        DEC RB
        GLO RB
        BZ PR2
        LDI 9                   ; TAB: the next column of eight
        SEP R4
        .db HIGH(PUTC), LOW(PUTC)
        BR PR3
PR2:    SEP R4                  ; the tenth: a new line
        .db HIGH(PRINT), LOW(PRINT)
        .db 13, 10, 0
        LDI 10
        PLO RB
PR3:    INC RA
        GHI RA
        XRI HIGH(SIEVE + 1024)
        BNZ PR1
        SEP R4
        .db HIGH(PRINT), LOW(PRINT)
        .db 13, 10, 0
        IDL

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

        .page                   ; PUTC's short branches stay in one page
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
