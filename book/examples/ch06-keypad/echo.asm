; echo.asm (chapter 6): the hex display shows the keypad byte, always.
; Press keys: the last one appears on the right, the one before it on
; the left. A third press of the same key changes nothing.

STACK   = 0x7FFF

        .org 0
        LDI HIGH(STACK)
        PHI R2
        LDI LOW(STACK)
        PLO R2
        SEX R2
EC1:    INP 4                   ; D and M(R2) both get the byte
        OUT 4                   ; so OUT can send it from M(R2)
        DEC R2                  ; OUT moved R2 on; put it back
        BR EC1
