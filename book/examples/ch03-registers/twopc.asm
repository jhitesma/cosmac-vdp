; twopc.asm (chapter 3): two program counters. R0 runs the main code and
; SEP R3 hands the CPU to the code at OTHER; SEP R0 hands it back. The
; display reads 01 31 02 32 03: a 0 in the high digit when R0 ran it, a
; 3 when R3 did. Step it and watch R0 stand still while R3 runs.

STACK   = 0x7FFF

        .org 0
        LDI HIGH(STACK)
        PHI R2
        LDI LOW(STACK)
        PLO R2
        SEX R2
        LDI HIGH(OTHER)
        PHI R3
        LDI LOW(OTHER)
        PLO R3                  ; R3 points at OTHER, ready
        LDI 0x01
        STR R2
        OUT 4
        DEC R2
        SEP R3                  ; R3 is the program counter now
        LDI 0x02                ; R0 carries on from here
        STR R2
        OUT 4
        DEC R2
        SEP R3
        LDI 0x03
        STR R2
        OUT 4
        DEC R2
        IDL

OTHER:  LDI 0x31
        STR R2
        OUT 4
        DEC R2
        SEP R0                  ; back to R0, which never moved
        LDI 0x32                ; R3 carries on from here
        STR R2
        OUT 4
        DEC R2
        SEP R0
