; chain.asm (chapter 8): one fast-call routine calling another.
; SHOW (on R7) shows D, then calls PAUSE (on R8) for the wait. PAUSE
; returns with SEP R7, so only code running on R7 may call it.
; The display shows 11, 22, 33, 44, half a second each, then stops.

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

MAIN:   LDI HIGH(SHOW)
        PHI R7
        LDI LOW(SHOW)
        PLO R7
        LDI HIGH(PAUSE)
        PHI R8
        LDI LOW(PAUSE)
        PLO R8
        LDI 0x11
        SEP R7
        LDI 0x22
        SEP R7
        LDI 0x33
        SEP R7
        LDI 0x44
        SEP R7
        IDL

; SHOW: D to the display, then PAUSE. SEP R7 from code on R3.
        SEP R3
SHOW:   STR R2
        OUT 4
        DEC R2
        LDI 50
        SEP R8                  ; PAUSE comes back here, on R7
        BR SHOW-1

; PAUSE: wait D hundredths. SEP R8 from code on R7 only. Uses RE, RF.
        SEP R7                  ; back to SHOW, not to MAIN
PAUSE:  PLO RF
PA1:    LDI 0
        PLO RE
PA2:    DEC RE
        GLO RE
        BNZ PA2
        LDI 115
        PLO RE
PA3:    DEC RE
        GLO RE
        BNZ PA3
        DEC RF
        GLO RF
        BNZ PA1
        BR PAUSE-1
