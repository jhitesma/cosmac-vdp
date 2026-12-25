; xorshift.asm (chapter 5): each press of IN shows the next pseudo-random
; byte. The generator is xorshift16 from the seed AC E1, the sequence
; SNAKE uses; R7 holds its 16-bit state.

STACK   = 0x7FFF

        .org 0
        LDI HIGH(STACK)
        PHI R2
        LDI LOW(STACK)
        PLO R2
        SEX R2
        LDI 0xAC                ; the seed: anything but 0
        PHI R7
        LDI 0xE1
        PLO R7
PRESS:  BN4 PRESS               ; wait for IN
FREE:   B4 FREE                 ; and for its release
STEP:   GHI R7                  ; high ^= (high << 7 | low >> 1)
        SHR
        GLO R7
        SHRC
        STR R2
        GHI R7
        XOR
        PHI R7
        GLO R7                  ; low ^= low << 7
        SHR
        LDI 0
        SHRC
        STR R2
        GLO R7
        XOR
        PLO R7
        GHI R7                  ; low ^= high >> 1
        SHR
        STR R2
        GLO R7
        XOR
        PLO R7
        STR R2                  ; high ^= low
        GHI R7
        XOR
        PHI R7
SHOW:   GLO R7                  ; the low byte, as RAND will return it
        STR R2
        OUT 4
        DEC R2
        BR PRESS
