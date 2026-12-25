; ex8-turns.asm (chapter 3, exercise 8): two program counters take
; turns. R0 counts R7 up, R3 counts R8 down; each shows its count's high
; byte, then hands the CPU to the other with SEP. Step it: the display
; alternates R7.1 and R8.1: 00, FF, 00, FF and on.

STACK   = 0x7FFF

        .org 0
        LDI HIGH(STACK)
        PHI R2
        LDI LOW(STACK)
        PLO R2
        SEX R2
        LDI HIGH(DOWN)
        PHI R3
        LDI LOW(DOWN)
        PLO R3
        LDI 0
        PHI R7
        PLO R7                  ; R7 = 0x0000
        PHI R8
        PLO R8                  ; R8 = 0x0000
UP:     INC R7
        GHI R7
        STR R2
        OUT 4
        DEC R2
        SEP R3                  ; R3's turn
        BR UP                   ; R0 comes back in here

DOWN:   DEC R8
        GHI R8
        STR R2
        OUT 4
        DEC R2
        SEP R0                  ; R0's turn
        BR DOWN                 ; R3 comes back in here
