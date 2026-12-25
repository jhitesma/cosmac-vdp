; loop1.asm (chapter 11): a command loop that knows one command.
; At the prompt > enter D D and IN: it dumps 0x0000-0x007F, 8 lines
; of 16 bytes. Any other entry prints ?.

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
        .db "ONE COMMAND: DD", 13, 10, 0
ML1:    SEP R4
        .db HIGH(PRINT), LOW(PRINT)
        .db ">", 0
        SEP R4
        .db HIGH(GETX), LOW(GETX)
        XRI 0xDD
        BNZ ML2
        SEP R4
        .db HIGH(DUMP), LOW(DUMP)
        BR ML1
ML2:    SEP R4
        .db HIGH(PRINT), LOW(PRINT)
        .db " ?", 13, 10, 0
        BR ML1

; DUMP: 128 bytes from RA = 0x0000, 8 lines of 16. Uses RA, RB.
DUMP:   SEP R4
        .db HIGH(PRINT), LOW(PRINT)
        .db 13, 10, 0
        LDI 0
        PHI RA
        PLO RA
        LDI 8
        PLO RB                  ; lines left
DD1:    GHI RA                  ; the line's address
        SEP R4
        .db HIGH(PUTHEX), LOW(PUTHEX)
        GLO RA
        SEP R4
        .db HIGH(PUTHEX), LOW(PUTHEX)
        SEP R4
        .db HIGH(PRINT), LOW(PRINT)
        .db ":", 0
        LDI 16
        PHI RB                  ; bytes left on the line
DD2:    SEP R4
        .db HIGH(PRINT), LOW(PRINT)
        .db " ", 0
        LDA RA
        SEP R4
        .db HIGH(PUTHEX), LOW(PUTHEX)
        GHI RB
        SMI 1
        PHI RB
        BNZ DD2
        SEP R4
        .db HIGH(PRINT), LOW(PRINT)
        .db 13, 10, 0
        DEC RB
        GLO RB
        BNZ DD1
        SEP R5

; GETX: GETB, then echo the entry as two hex digits, new or not.
; D = the entry. Uses R9, RE, RF.
GETX:   SEP R4
        .db HIGH(GETB), LOW(GETB)
        PHI R9
        SEP R4
        .db HIGH(PUTHEX), LOW(PUTHEX)
        GHI R9
        SEP R5

; GETB: one entry, two keys and IN. D = the keypad byte when IN comes
; up; DF = 1 if no key changed the byte since the last entry. The hex
; display shows each new keypad byte. Uses R9.0, RE, RF.
GETB:   LDI 0
        PLO R9                  ; 1 once a key changes the byte
GB1:    SEP R4
        .db HIGH(KEYED), LOW(KEYED)
        BZ GB2
        LDI 1
        PLO R9
        INP 4                   ; show the new byte
        OUT 4
        DEC R2
GB2:    BN4 GB1                 ; until IN goes down
        LDI 2                   ; 20 ms for the contacts to settle
        SEP R4
        .db HIGH(DELAY), LOW(DELAY)
GB3:    B4 GB3                  ; until it comes up
        LDI 2
        SEP R4
        .db HIGH(DELAY), LOW(DELAY)
        SEP R4                  ; a key in the last moment?
        .db HIGH(KEYED), LOW(KEYED)
        BZ GB4
        LDI 1
        PLO R9
GB4:    GLO R9
        SDI 0                   ; DF = 1 if no key was seen
        INP 4                   ; the entry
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

; DELAY: wait D hundredths of a second (D = 0 waits 256). Each one is
; 1,120 instruction times, 10.01 ms at 1.79 MHz. Uses RE, RF.
DELAY:  PLO RF
DL1:    LDI 0                   ; 256 turns of 3
        PLO RE
DL2:    DEC RE
        GLO RE
        BNZ DL2
        LDI 115                 ; 115 more
        PLO RE
DL3:    DEC RE
        GLO RE
        BNZ DL3
        DEC RF
        GLO RF
        BNZ DL1
        SEP R5

; KEYED: did the keypad byte change? D = the last key + 1 if it did,
; else 0. INP 4 also stores the byte at M(R2). Uses RE, RF.
KEYED:  INP 4
        PLO RE
        LDI HIGH(KEYB)
        PHI RF
        LDI LOW(KEYB)
        PLO RF
        LDN RF                  ; the byte last seen
        STR R2
        GLO RE
        STR RF                  ; remember the new one
        XOR
        BZ KD9
        GLO RE
        ANI 0x0F
        ADI 1
KD9:    SEP R5
KEYB:   .db 0
