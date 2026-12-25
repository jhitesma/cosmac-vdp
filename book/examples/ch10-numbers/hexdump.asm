; hexdump.asm (chapter 10): the first 128 bytes of memory, which hold
; this program, as 8 lines of an address, 16 bytes in hex and the same
; bytes as characters. Watch the Q terminal; it ends at IDL.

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
        PHI RA                  ; RA walks memory from 0x0000
        PLO RA
        LDI 8
        PLO R9                  ; lines left
HD1:    GHI RA                  ; the address, high byte first
        SEP R4
        .db HIGH(PUTHEX), LOW(PUTHEX)
        GLO RA
        SEP R4
        .db HIGH(PUTHEX), LOW(PUTHEX)
        SEP R4
        .db HIGH(PRINT), LOW(PRINT)
        .db ":", 0
        LDI 16
        PLO RB                  ; bytes left on this line
HD2:    LDI 0x20                ; ' '
        SEP R4
        .db HIGH(PUTC), LOW(PUTC)
        LDA RA
        SEP R4
        .db HIGH(PUTHEX), LOW(PUTHEX)
        DEC RB
        GLO RB
        BNZ HD2
        GLO RA                  ; back to the line's first byte
        SMI 16
        PLO RA
        GHI RA
        SMBI 0
        PHI RA
        SEP R4
        .db HIGH(PRINT), LOW(PRINT)
        .db "  ", 0
        LDI 16
        PLO RB
HD3:    LDA RA
        PLO R8                  ; keep the byte
        SMI 0x20
        BNF HD4                 ; below ' ': a control code
        GLO R8
        SMI 0x7F
        BDF HD4                 ; DEL and the top half
        GLO R8                  ; printable: send it as it is
        BR HD5
HD4:    LDI 0x2E                ; '.' for everything else
HD5:    SEP R4
        .db HIGH(PUTC), LOW(PUTC)
        DEC RB
        GLO RB
        BNZ HD3
        SEP R4
        .db HIGH(PRINT), LOW(PRINT)
        .db 13, 10, 0
        DEC R9
        GLO R9
        BNZ HD1
        IDL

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

; PUTHEX: send D as two hex digits. PUTDIG: send D (0-15) as one.
; Uses RE, RF, and one byte at M(R2) while it works.
PUTHEX: STXD                    ; keep the byte
        SHR
        SHR
        SHR
        SHR
        SEP R4
        .db HIGH(PUTDIG), LOW(PUTDIG)
        IRX
        LDX
        ANI 0x0F                ; on into PUTDIG with the low digit
PUTDIG: SMI 10
        BDF PD1
        ADI 10 + 0x30           ; 0-9: '0'-'9'
        BR PD2
PD1:    ADI 0x41                ; 10-15: 'A'-'F'
PD2:    SEP R4
        .db HIGH(PUTC), LOW(PUTC)
        SEP R5
