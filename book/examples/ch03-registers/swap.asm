; swap.asm (chapter 3): swap R7 and R8 a byte at a time, through D and
; one byte of RAM. Step it with the register panel in view: R7 starts
; at 1234 and R8 at ABCD, and they end the other way round. The display
; shows the new R7.1, AB.

STACK   = 0x7FFF

        .org 0
        LDI HIGH(STACK)
        PHI R2
        LDI LOW(STACK)
        PLO R2
        SEX R2
        LDI 0x12
        PHI R7
        LDI 0x34
        PLO R7                  ; R7 = 0x1234
        LDI 0xAB
        PHI R8
        LDI 0xCD
        PLO R8                  ; R8 = 0xABCD
        GHI R7                  ; park R7.1 in the stack byte
        STR R2
        GHI R8
        PHI R7
        LDN R2                  ; the old R7.1 comes back
        PHI R8
        GLO R7                  ; the low halves the same way
        STR R2
        GLO R8
        PLO R7
        LDN R2
        PLO R8
        GHI R7
        STR R2
        OUT 4                   ; the display shows AB
        DEC R2
        IDL
