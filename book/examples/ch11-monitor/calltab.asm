; calltab.asm (chapter 11): calls the subroutines a table lists, in
; the table's order, through CALLR7, which writes each address into
; its own SCRT call. Prints THREE ONE TWO ONE and stops.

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

MAIN:   LDI HIGH(SUBS)
        PHI R8
        LDI LOW(SUBS)
        PLO R8
        LDI 4
        PLO RB                  ; entries in the table
CT1:    LDA R8                  ; the next address, high byte first
        PHI R7
        LDA R8
        PLO R7
        SEP R4
        .db HIGH(CALLR7), LOW(CALLR7)
        DEC RB
        GLO RB
        BNZ CT1
        SEP R4
        .db HIGH(PRINT), LOW(PRINT)
        .db 13, 10, 0
        IDL

ONE:    SEP R4
        .db HIGH(PRINT), LOW(PRINT)
        .db "ONE ", 0
        SEP R5
TWO:    SEP R4
        .db HIGH(PRINT), LOW(PRINT)
        .db "TWO ", 0
        SEP R5
THREE:  SEP R4
        .db HIGH(PRINT), LOW(PRINT)
        .db "THREE ", 0
        SEP R5

; CALLR7: call the subroutine at R7 by SCRT, D passed through both
; ways. It writes R7 into the address bytes of its own call at CR1.
; Uses RE, RF.
CALLR7: PLO RE                  ; keep D
        LDI HIGH(CR1+1)
        PHI RF
        LDI LOW(CR1+1)
        PLO RF
        GHI R7
        STR RF
        INC RF
        GLO R7
        STR RF
        GLO RE
CR1:    SEP R4
        .db 0, 0                ; R7, written above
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

SUBS:   .db HIGH(THREE), LOW(THREE)
        .db HIGH(ONE), LOW(ONE)
        .db HIGH(TWO), LOW(TWO)
        .db HIGH(ONE), LOW(ONE)
