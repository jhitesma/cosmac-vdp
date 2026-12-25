; ex4-five.asm (chapter 2, exercise 4): five bytes from a table that
; .org puts at 0x0100, one OUT 4 each. Press Pause, then Step: the
; display counts down 05 04 03 02 01, and the program starts over.

STACK   = 0x7FFF
TABLE   = 0x0100

        .org 0
        LDI HIGH(STACK)
        PHI R2
        LDI LOW(STACK)
        PLO R2
        SEX R2
AGAIN:  LDI HIGH(TABLE)
        PHI RA
        LDI LOW(TABLE)
        PLO RA
        SEX RA                          ; X = RA for the five OUTs
        OUT 4
        OUT 4
        OUT 4
        OUT 4
        OUT 4
        SEX R2
        BR AGAIN

        .org TABLE                      ; 0x0016-0x00FF stay unused
        .db 5, 4, 3, 2, 1
