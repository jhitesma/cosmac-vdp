; nested.asm (chapter 8): SCRT calls three levels deep.
; Each level adds 0x11 to D on the way in and takes it off on the way
; out, showing D each time for half a second. The display reads
; 11, 22, 33, 22, 11, 00, and R2 ends where it started, at 0x7FFF.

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
        SEP R4
        .db HIGH(LEV1), LOW(LEV1)
        SMI 0x11
        SEP R4
        .db HIGH(SHOWD), LOW(SHOWD)
        IDL

LEV1:   ADI 0x11
        SEP R4
        .db HIGH(SHOWD), LOW(SHOWD)
        SEP R4
        .db HIGH(LEV2), LOW(LEV2)
        SMI 0x11
        SEP R4
        .db HIGH(SHOWD), LOW(SHOWD)
        SEP R5

LEV2:   ADI 0x11
        SEP R4
        .db HIGH(SHOWD), LOW(SHOWD)
        SEP R4
        .db HIGH(LEV3), LOW(LEV3)
        SMI 0x11
        SEP R4
        .db HIGH(SHOWD), LOW(SHOWD)
        SEP R5

LEV3:   ADI 0x11
        SEP R4
        .db HIGH(SHOWD), LOW(SHOWD)
        SEP R5

; SHOWD: D to the display for half a second; D comes back unchanged.
; Uses RE, RF (through DELAY).
SHOWD:  STR R2
        OUT 4
        DEC R2
        STXD                    ; keep D on the stack across DELAY
        LDI 50
        SEP R4
        .db HIGH(DELAY), LOW(DELAY)
        IRX
        LDX                     ; D again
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
