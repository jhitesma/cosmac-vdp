; presses.asm (chapter 4): the display counts presses of IN, in hex.
; A press counts when the button comes back up.

STACK   = 0x7FFF

        .org 0
        LDI HIGH(STACK)
        PHI R2
        LDI LOW(STACK)
        PLO R2
        SEX R2
        LDI 0
        PLO R7
PRESS:  GLO R7                  ; show the count
        STR R2
        OUT 4
        DEC R2
PR1:    BN4 PR1                 ; wait for a press
        LDI 0                   ; 770 instruction times, 6.9 ms,
        PLO RE                  ; for the contacts to settle
PR2:    DEC RE
        GLO RE
        BNZ PR2
PR3:    B4 PR3                  ; wait for the release
        LDI 0                   ; and let them settle again
        PLO RE
PR4:    DEC RE
        GLO RE
        BNZ PR4
        INC R7
        BR PRESS
