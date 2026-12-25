; ex8-four.asm (chapter 6, exercise 8): four hex digits by change alone.
; Type each digit d as d and then its partner F - d (7 is 7 8, 0 is 0 F).
; Left digit: digits taken. Right digit: 0 wants a digit, 1 its partner,
; E the last two keys were not a pair. EE at the start: press any key.
; After four digits the display shows them as two bytes, a second each.

STACK   = 0x7FFF

        .org 0
        LDI HIGH(STACK)
        PHI R2
        LDI LOW(STACK)
        PLO R2
        SEX R2
        LDI HIGH(KEYB)
        PHI RF
        LDI LOW(KEYB)
        PLO RF
        INP 4
        STR RF                  ; the starting byte is not a key
        PLO RE
        SHR
        SHR
        SHR
        SHR
        STR R2                  ; its high digit
        GLO RE
        ANI 0x0F
        XOR                     ; 0 if its two digits are equal
        BNZ FO1
        LDI 0xEE                ; kk: a first key k would not show
        STR R2
        OUT 4
        DEC R2
FO0:    INP 4                   ; so wait for one change first
        LDN RF
        XOR
        BZ FO0
        LDX
        STR RF
FO1:    LDI 0
        PLO R7                  ; R7.0 = digits taken
        PLO R8                  ; R8.0 = the state, 0, 1 or E
FO2:    GLO R7                  ; show digits and state
        SHL
        SHL
        SHL
        SHL
        STR R2
        GLO R8
        OR
        STR R2
        OUT 4
        DEC R2
FO3:    INP 4                   ; wait for a change, as exercise 5
        LDN RF
        XOR
        BZ FO3
        LDX
        STR RF
        ANI 0x0F                ; the key
        PLO RE
        GLO R8
        XRI 1
        BZ FO4                  ; state 1: this is the partner
        GLO RE                  ; state 0 or E: a digit
        PLO RA
        LDI 1
        PLO R8
        BR FO2
FO4:    GLO RA
        XRI 0x0F                ; F - d, for a nibble
        STR R2
        GLO RE
        XOR
        BZ FO5
        LDI 0x0E                ; not a pair: drop both
        PLO R8
        BR FO2
FO5:    PLO R8                  ; D = 0: state 0 again
        LDI 4
        PLO RC
FO6:    GLO R9                  ; R9 four bits left; four digits push
        SHL                     ; out whatever R9 held at the start
        PLO R9
        GHI R9
        SHLC
        PHI R9
        DEC RC
        GLO RC
        BNZ FO6
        GLO RA
        STR R2
        GLO R9
        OR                      ; the digit into the low four bits
        PLO R9
        INC R7
        GLO R7
        XRI 4
        BNZ FO2
        LDI HIGH(RES)
        PHI R8
        LDI LOW(RES)
        PLO R8
        GHI R9
        STR R8
        INC R8
        GLO R9
        STR R8
FO7:    GHI R9                  ; show one byte for a second
        STR R2
        OUT 4
        DEC R2
        LDI 100
        PLO RF
FD1:    LDI 0
        PLO RE
FD2:    DEC RE
        GLO RE
        BNZ FD2
        LDI 115
        PLO RE
FD3:    DEC RE
        GLO RE
        BNZ FD3
        DEC RF
        GLO RF
        BNZ FD1
        GHI R9                  ; swap R9's halves
        PLO RE
        GLO R9
        PHI R9
        GLO RE
        PLO R9
        BR FO7

KEYB:   .db 0
RES:    .db 0, 0
