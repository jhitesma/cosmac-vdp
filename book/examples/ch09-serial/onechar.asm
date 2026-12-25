; onechar.asm (chapter 9): the letter A sent on Q one bit at a time,
; written out in full: a start bit, the eight bits of 0x41 from the
; lowest up, and a stop bit, each 93 instruction times long.
; The Q terminal clears the card's screen and shows A at the top left.

BITW    = 29                    ; WAITB's count: a bit is 6 + 3 x 29 = 93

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

MAIN:   LDI HIGH(WAITB)
        PHI R7
        LDI LOW(WAITB)
        PLO R7
        SEQ                     ; start bit
        SEP R7
        REQ                     ; bit 0 of 0x41 = 0100 0001 is 1
        SEP R7
        SEQ                     ; bit 1: 0
        SEP R7
        SEQ                     ; bit 2: 0
        SEP R7
        SEQ                     ; bit 3: 0
        SEP R7
        SEQ                     ; bit 4: 0
        SEP R7
        SEQ                     ; bit 5: 0
        SEP R7
        REQ                     ; bit 6: 1
        SEP R7
        SEQ                     ; bit 7: 0
        SEP R7
        REQ                     ; stop bit
        SEP R7
        IDL

; WAITB: a fast call on R7. With the SEQ or REQ before the SEP R7 it
; makes one bit: 1 + 1 + 2 + 3 x BITW + 1 + 1 instruction times.
        SEP R3
WAITB:  LDI BITW
        PLO RE
WB1:    DEC RE
        GLO RE
        BNZ WB1
        BR WAITB-1
