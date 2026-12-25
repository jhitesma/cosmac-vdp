; ex5-todec.asm (chapter 5, exercise 5): the byte at NUM in decimal.
; The display shows the hundreds digit (255, 0xFF, shows 02); press IN for
; the tens and units (55).

STACK   = 0x7FFF

        .org 0
        LDI HIGH(STACK)
        PHI R2
        LDI LOW(STACK)
        PLO R2
        SEX R2
        LDI HIGH(NUM)
        PHI R9
        LDI LOW(NUM)
        PLO R9
        LDN R9                  ; R7.0 = what is left to count
        PLO R7
        LDI 0                   ; R8.0 counts hundreds
        PLO R8
HU1:    GLO R7
        SMI 100
        BNF HU2                 ; a borrow: fewer than 100 left
        PLO R7
        INC R8
        BR HU1
HU2:    GLO R8
        STR R2
        OUT 4
        DEC R2
PRESS:  BN4 PRESS               ; wait for IN
FREE:   B4 FREE                 ; and for its release
        LDI 0                   ; R8.0 counts tens
        PLO R8
TE1:    GLO R7
        SMI 10
        BNF TE2                 ; fewer than 10 left: R7.0 is the units
        PLO R7
        INC R8
        BR TE1
TE2:    GLO R8                  ; tens to the high nibble
        SHL
        SHL
        SHL
        SHL
        STR R2
        GLO R7                  ; units in the low one
        OR
        STR R2
        OUT 4
        DEC R2
        IDL

NUM:    .db 0xFF                ; 255
