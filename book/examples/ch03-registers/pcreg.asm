; pcreg.asm (chapter 3): R0 is the program counter and also an ordinary
; register. Step it: GLO R0 reads the address of the next instruction
; (the display shows 08), INC R0 steps over a SEQ (Q stays off), LDA R0
; loads the byte after it (the display shows 5A), and DEC R0 loops on
; itself for ever.

STACK   = 0x7FFF

        .org 0
        LDI HIGH(STACK)
        PHI R2
        LDI LOW(STACK)
        PLO R2
        SEX R2
        GLO R0                  ; R0 already points past this
        STR R2
        OUT 4
        DEC R2
        INC R0                  ; over the next byte
        .db 0x7B                ; SEQ, which never runs
        LDA R0                  ; with P = 0 this acts as LDI
        .db 0x5A
        STR R2
        OUT 4
        DEC R2
STOP:   DEC R0                  ; R0 back onto this byte
