; ex6-regs.asm (chapter 11, exercise 6): kmon with FF, which prints
; D, DF and R7-RD as the code CC last called left them.
; Every entry is two keys and IN. At the prompt > the first entry is
; the command: AD, then two entries, sets the address; DD dumps 128
; bytes from it; EE stores entries there until IN with no new key;
; CC calls it as an SCRT subroutine. Anything else prints ?.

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
        .db "KMON, A KEYPAD MONITOR", 13, 10, 0
ML1:    SEP R4
        .db HIGH(PRINT), LOW(PRINT)
        .db ">", 0
        SEP R4
        .db HIGH(GETX), LOW(GETX)
        STR R2                  ; the command, for XOR
        LDI HIGH(CMDS)
        PHI RA
        LDI LOW(CMDS)
        PLO RA
ML2:    LDA RA                  ; a command byte from the table
        BZ ML3                  ; 0 ends the table: not found
        XOR
        BZ ML4
        INC RA                  ; past its handler's address
        INC RA
        BR ML2
ML3:    SEP R4
        .db HIGH(PRINT), LOW(PRINT)
        .db " ?", 13, 10, 0
        BR ML1
ML4:    LDA RA                  ; the handler's address
        PHI R7
        LDN RA
        PLO R7
        SEP R4
        .db HIGH(CALLR7), LOW(CALLR7)
        BR ML1

; AD hh ll: the address becomes hhll.
CMDAD:  SEP R4
        .db HIGH(PRINT), LOW(PRINT)
        .db " ", 0
        SEP R4
        .db HIGH(GETX), LOW(GETX)
        PHI R8
        SEP R4
        .db HIGH(GETX), LOW(GETX)
        PLO R8
        LDI HIGH(ADDR)
        PHI RA
        LDI LOW(ADDR)
        PLO RA
        GHI R8
        STR RA
        INC RA
        GLO R8
        STR RA
        SEP R4
        .db HIGH(PRINT), LOW(PRINT)
        .db 13, 10, 0
        SEP R5

; DD: 128 bytes from the address, 8 lines of 16.
CMDDD:  SEP R4
        .db HIGH(PRINT), LOW(PRINT)
        .db 13, 10, 0
        SEP R4
        .db HIGH(LDADDR), LOW(LDADDR)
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

        .page                   ; EE's branches stay in one page

; EE: store entries from the address, a line each, until an IN with
; no new key. Each line shows the byte read back from memory.
CMDEE:  SEP R4
        .db HIGH(PRINT), LOW(PRINT)
        .db 13, 10, 0
        SEP R4
        .db HIGH(LDADDR), LOW(LDADDR)
EE1:    GHI RA
        SEP R4
        .db HIGH(PUTHEX), LOW(PUTHEX)
        GLO RA
        SEP R4
        .db HIGH(PUTHEX), LOW(PUTHEX)
        SEP R4
        .db HIGH(PRINT), LOW(PRINT)
        .db ": ", 0
        SEP R4
        .db HIGH(GETB), LOW(GETB)
        BDF EE2                 ; IN alone: the end
        STR RA
        LDN RA                  ; what the memory holds now
        SEP R4
        .db HIGH(PUTHEX), LOW(PUTHEX)
        INC RA
        SEP R4
        .db HIGH(PRINT), LOW(PRINT)
        .db 13, 10, 0
        BR EE1
EE2:    SEP R4
        .db HIGH(PRINT), LOW(PRINT)
        .db 13, 10, 0
        SEP R5

; CC: call the address as an SCRT subroutine, then print OK.
CMDCC:  SEP R4
        .db HIGH(PRINT), LOW(PRINT)
        .db 13, 10, 0
        SEP R4
        .db HIGH(LDADDR), LOW(LDADDR)
        GHI RA
        PHI R7
        GLO RA
        PLO R7
        SEP R4
        .db HIGH(CALLR7), LOW(CALLR7)
        PLO RE                  ; D as the code left it
        LDI 0
        SHLC                    ; D = DF
        PHI RE
        LDI HIGH(SAVED)
        PHI RF
        LDI LOW(SAVED)
        PLO RF
        GLO RE
        STR RF
        INC RF
        GHI RE
        STR RF
        INC RF
        GHI R7
        STR RF
        INC RF
        GLO R7
        STR RF
        INC RF
        GHI R8
        STR RF
        INC RF
        GLO R8
        STR RF
        INC RF
        GHI R9
        STR RF
        INC RF
        GLO R9
        STR RF
        INC RF
        GHI RA
        STR RF
        INC RF
        GLO RA
        STR RF
        INC RF
        GHI RB
        STR RF
        INC RF
        GLO RB
        STR RF
        INC RF
        GHI RC
        STR RF
        INC RF
        GLO RC
        STR RF
        INC RF
        GHI RD
        STR RF
        INC RF
        GLO RD
        STR RF
        SEP R4
        .db HIGH(PRINT), LOW(PRINT)
        .db "OK", 13, 10, 0
        SEP R5

; FF: print what CC saved: D and DF, then R7-RD.
CMDFF:  SEP R4
        .db HIGH(PRINT), LOW(PRINT)
        .db 13, 10, "D=", 0
        LDI HIGH(SAVED)
        PHI RA
        LDI LOW(SAVED)
        PLO RA
        LDA RA
        SEP R4
        .db HIGH(PUTHEX), LOW(PUTHEX)
        SEP R4
        .db HIGH(PRINT), LOW(PRINT)
        .db " DF=", 0
        LDA RA
        SEP R4
        .db HIGH(PUTDIG), LOW(PUTDIG)
        SEP R4
        .db HIGH(PRINT), LOW(PRINT)
        .db 13, 10, 0
        LDI 7
        PLO RB                  ; the register's number
FF1:    SEP R4
        .db HIGH(PRINT), LOW(PRINT)
        .db "R", 0
        GLO RB
        SEP R4
        .db HIGH(PUTDIG), LOW(PUTDIG)
        SEP R4
        .db HIGH(PRINT), LOW(PRINT)
        .db "=", 0
        LDA RA
        SEP R4
        .db HIGH(PUTHEX), LOW(PUTHEX)
        LDA RA
        SEP R4
        .db HIGH(PUTHEX), LOW(PUTHEX)
        SEP R4
        .db HIGH(PRINT), LOW(PRINT)
        .db " ", 0
        INC RB
        GLO RB
        XRI 14                  ; past RD?
        BNZ FF1
        SEP R4
        .db HIGH(PRINT), LOW(PRINT)
        .db 13, 10, 0
        SEP R5

; LDADDR: RA = the address. Uses RF.
LDADDR: LDI HIGH(ADDR)
        PHI RF
        LDI LOW(ADDR)
        PLO RF
        LDA RF
        PHI RA
        LDN RF
        PLO RA
        SEP R5

        .page                   ; the branches below stay in their pages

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

; The commands: the command byte, then its handler's address; 0 ends.
CMDS:   .db 0xAD, HIGH(CMDAD), LOW(CMDAD)
        .db 0xDD, HIGH(CMDDD), LOW(CMDDD)
        .db 0xEE, HIGH(CMDEE), LOW(CMDEE)
        .db 0xCC, HIGH(CMDCC), LOW(CMDCC)
        .db 0xFF, HIGH(CMDFF), LOW(CMDFF)
        .db 0
ADDR:   .db 0x00, 0x00          ; the address the commands work on
; What CC saved: D, DF, then R7-RD, high byte first.
SAVED:  .db 0, 0, 0, 0, 0, 0, 0, 0
        .db 0, 0, 0, 0, 0, 0, 0, 0
