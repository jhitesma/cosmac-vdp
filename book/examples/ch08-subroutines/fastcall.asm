; fastcall.asm (chapter 8): a subroutine called with a bare SEP R7.
; SHOW puts D on the hex display and waits half a second; MAIN calls
; it four times. Watch the display: 11, 22, 33, 44, then the CPU stops.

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

MAIN:   LDI HIGH(SHOW)          ; R7 is SHOW's own program counter
        PHI R7
        LDI LOW(SHOW)
        PLO R7
        LDI 0x11
        SEP R7
        LDI 0x22
        SEP R7
        LDI 0x33
        SEP R7
        LDI 0x44
        SEP R7
        IDL

; SHOW: D to the display, then half a second. Call with SEP R7 (R7 =
; SHOW); returns by SEP R3 with R7 = SHOW again. Uses RE, RF.
        SEP R3                  ; the return, placed before the entry
SHOW:   STR R2
        OUT 4
        DEC R2
        LDI 50                  ; 50 hundredths
        PLO RF
SH1:    LDI 0                   ; chapter 4's loop: 1,120 a hundredth
        PLO RE
SH2:    DEC RE
        GLO RE
        BNZ SH2
        LDI 115
        PLO RE
SH3:    DEC RE
        GLO RE
        BNZ SH3
        DEC RF
        GLO RF
        BNZ SH1
        BR SHOW-1               ; out through the SEP R3: R7 = SHOW
