; stack.asm (chapter 7): press keys (each one shows as you press it),
; then IN: the keys come back in reverse order, one a second, popped
; off the stack. Then enter another sequence. A key pressed three
; times running counts twice: the keypad byte does not change.

STACK   = 0x7FFF

        .org 0
        LDI HIGH(STACK)
        PHI R2
        LDI LOW(STACK)
        PLO R2
        SEX R2

ST1:    INP 4
        PLO RA                  ; RA.0 = the keypad byte last seen
ST2:    B4 ST3                  ; IN: play them back
        INP 4                   ; the new byte goes to M(R2), a free byte
        GLO RA
        XOR
        BZ ST2                  ; no change, no key
        LDX
        PLO RA
        ANI 0x0F                ; the key
        STR R2
        OUT 4
        DEC R2
        STXD                    ; push it
        BR ST2

ST3:    B4 ST3                  ; wait for IN's release
ST4:    GHI R2                  ; empty when R2 is back at STACK
        XRI HIGH(STACK)
        BNZ ST5
        GLO R2
        XRI LOW(STACK)
        BZ ST1
ST5:    IRX                     ; pop: the key is now at M(R2)
        OUT 4                   ; show it (R2 + 1)
        DEC R2                  ; R2 at the popped byte, free again

        LDI 100                 ; one second: 100 x 1,120 instruction times
        PLO RF
ST6:    LDI 0                   ; 256 turns of 3
        PLO RE
ST7:    DEC RE
        GLO RE
        BNZ ST7
        LDI 115                 ; 115 more
        PLO RE
ST8:    DEC RE
        GLO RE
        BNZ ST8
        DEC RF
        GLO RF
        BNZ ST6
        BR ST4
