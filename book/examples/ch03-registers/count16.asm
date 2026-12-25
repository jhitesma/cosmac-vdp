; count16.asm (chapter 3): R7 counts up for ever, and every pass sends
; its high byte, R7.1, to the display. At 1.79 MHz the display steps
; about 73 times a second and comes round to 00 every 3.5 seconds.

STACK   = 0x7FFF

        .org 0
        LDI HIGH(STACK)
        PHI R2
        LDI LOW(STACK)
        PLO R2
        SEX R2
        LDI 0                   ; reset leaves R7 as it was
        PHI R7
        PLO R7
LOOP:   INC R7                  ; R7.0 carries into R7.1
        GHI R7
        STR R2
        OUT 4                   ; the display shows R7.1
        DEC R2                  ; OUT moved R2 on: put it back
        BR LOOP
