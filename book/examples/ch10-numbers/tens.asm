; tens.asm (chapter 10): the same six numbers as decimal.asm below, by
; PUTTEN, which subtracts powers of ten instead of dividing. Watch the
; Q terminal; it ends at IDL.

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

MAIN:   LDI HIGH(VALUES)
        PHI RC
        LDI LOW(VALUES)
        PLO RC
        LDI 6
        PLO RB                  ; values left
TN1:    LDA RC                  ; the next value, high byte first
        PHI R7
        LDA RC
        PLO R7
        SEP R4
        .db HIGH(PUTTEN), LOW(PUTTEN)
        SEP R4
        .db HIGH(PRINT), LOW(PRINT)
        .db 13, 10, 0
        DEC RB
        GLO RB
        BNZ TN1
        IDL

; PUTTEN: send R7 as an unsigned decimal number, with no leading zeros,
; by subtracting each power of ten as often as it fits. R7 is left 0.
; Uses R8 (the power), R9.0 (the digit), R9.1 (0 until a digit is
; sent), RA (the table), RE, RF.
PUTTEN: LDI HIGH(POWERS)
        PHI RA
        LDI LOW(POWERS)
        PLO RA
        LDI 0
        PHI R9                  ; nothing sent yet
PT1:    LDA RA                  ; the next power of ten
        PHI R8
        LDA RA
        PLO R8
        LDI 0x30                ; '0': the digit counts up from here
        PLO R9
PT2:    GLO R8                  ; R7 - R8, low byte first
        STR R2
        GLO R7
        SM
        PLO RF
        GHI R8
        STR R2
        GHI R7
        SMB
        BNF PT3                 ; a borrow: R8 no longer fits
        PHI R7                  ; it fits: R7 = R7 - R8
        GLO RF
        PLO R7
        INC R9                  ; and one more in this digit
        BR PT2
PT3:    GLO R9
        XRI 0x30
        BNZ PT4                 ; a digit 1-9 is always sent
        GHI R9
        BNZ PT4                 ; a 0 after the first digit sent
        GLO R8
        XRI 1
        BNZ PT5                 ; and a 0 in the ones, so 0 prints "0"
PT4:    GLO R9
        SEP R4
        .db HIGH(PUTC), LOW(PUTC)
        LDI 1
        PHI R9                  ; from now on zeros are sent too
PT5:    GLO R8
        XRI 1
        BNZ PT1                 ; on to the next power, until the ones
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

POWERS: .db HIGH(10000), LOW(10000), HIGH(1000), LOW(1000)
        .db HIGH(100), LOW(100), HIGH(10), LOW(10), HIGH(1), LOW(1)
VALUES: .db HIGH(0), LOW(0), HIGH(1), LOW(1), HIGH(10), LOW(10)
        .db HIGH(255), LOW(255), HIGH(1000), LOW(1000)
        .db HIGH(65535), LOW(65535)
