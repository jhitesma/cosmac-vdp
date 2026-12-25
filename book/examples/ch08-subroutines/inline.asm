; inline.asm (chapter 8): arguments written after the call.
; SHOWN takes two bytes after its address: a value for the display
; and how long to show it, in hundredths of a second. The display
; counts down 03, 02, 01 a second each, shows 00 for a quarter of a
; second and goes round again.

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
        .db HIGH(SHOWN), LOW(SHOWN)
        .db 0x03, 100
        SEP R4
        .db HIGH(SHOWN), LOW(SHOWN)
        .db 0x02, 100
        SEP R4
        .db HIGH(SHOWN), LOW(SHOWN)
        .db 0x01, 100
        SEP R4
        .db HIGH(SHOWN), LOW(SHOWN)
        .db 0x00, 25
        BR MAIN

; SHOWN: show the inline byte, wait the inline hundredths, return past
; both. Uses RE, RF (through DELAY).
SHOWN:  LDA R6                  ; the value; R6 moves on to the time
        STR R2
        OUT 4
        DEC R2
        LDA R6                  ; the time; R6 is now the return address
        SEP R4
        .db HIGH(DELAY), LOW(DELAY)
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
