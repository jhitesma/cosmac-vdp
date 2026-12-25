; ex6-putc9600.asm (chapter 9, exercise 6): hello.asm at 9600 baud,
; with a PUTC that has no delay loop at all. Every bit is 11.5
; instruction times; NOP, at 1.5, supplies the half.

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
        .db HIGH(PRINT), LOW(PRINT)
        .db "HELLO FROM THE ELF II", 13, 10, 0
        IDL

; PUTC at 9600 baud: every bit is 11.5 instruction times, 102.8 us,
; 9,727 baud (1.3 % fast). Uses RF only.
PUTC:   PHI RF                  ; the bits to send
        LDI 8
        PLO RF                  ; bits left
        SEQ                     ; start bit
        NOP                     ; 6.5 of pads: the start bit is 11.5
        GLO RF
        GLO RF
        GLO RF
        GLO RF
        GLO RF
PC1:    GHI RF
        SHR                     ; DF = the next bit, LSB first
        PHI RF
        BDF PC2
        SEQ                     ; 0: Q on
        BR PC3
PC2:    REQ                     ; 1: Q off
        BR PC3
PC3:    NOP                     ; 2.5 of pads: 11.5 a bit
        GLO RF
        DEC RF
        GLO RF
        BNZ PC1
        GLO RF                  ; 4 pads: the last bit is 11.5
        GLO RF
        GLO RF
        GLO RF
        REQ                     ; stop bit: RET and the next call hold it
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
