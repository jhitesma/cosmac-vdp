; table.asm (chapter 2): R7 points at a table of eight bytes, the
; squares of 0 to 7, and with X = 7 each OUT 4 sends the next one.
; Press Pause, then Step: the display shows 00 01 04 09 10 19 24 31,
; and the program starts over.

STACK   = 0x7FFF

        .org 0
        LDI HIGH(STACK)
        PHI R2
        LDI LOW(STACK)
        PLO R2
        SEX R2
SHOW:   LDI HIGH(SQUARES)               ; SQUARES is further down: pass 2
        PHI R7                          ; fills in its address
        LDI LOW(SQUARES)
        PLO R7
        SEX R7                          ; X = 7 while the table goes out
        OUT 4
        OUT 4
        OUT 4
        OUT 4
        OUT 4
        OUT 4
        OUT 4
        OUT 4                           ; R7 is now past the table
        SEX R2
        BR SHOW

SQUARES:
        .db 0, 1, 4, 9, 16, 25, 36, 49  ; decimal in, hex on the display
