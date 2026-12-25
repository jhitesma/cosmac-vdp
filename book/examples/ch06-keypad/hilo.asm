; hilo.asm (chapter 6): guess the number, 00 to FF.
; Press IN to start. Each guess is two keys and IN. The display shows
; how many guesses have missed (left digit) and A if the last one was
; above the number, B if below. A hit shows the guess and lights Q;
; IN starts a new game.

STACK   = 0x7FFF

        .org 0
        LDI HIGH(STACK)
        PHI R2
        LDI LOW(STACK)
        PLO R2
        SEX R2
        LDI 0
        STR R2
        OUT 4
        DEC R2
HL1:    INC R9                  ; count until IN: the time is the seed
        BN4 HL1
        LDI 0                   ; 770 instruction times: let the
        PLO RC                  ; contacts settle, as chapter 4
HL7:    DEC RC
        GLO RC
        BNZ HL7
        REQ
        LDI 0
        STR R2
        OUT 4
        DEC R2
        GHI R9
        PHI RE
        GLO R9
        ORI 1                   ; a state of 0 would stay 0
        PLO RE
        GHI RE                  ; high ^= (high << 7 | low >> 1)
        SHR
        GLO RE
        SHRC
        STR R2
        GHI RE
        XOR
        PHI RE
        GLO RE                  ; low ^= low << 7
        SHR
        LDI 0
        SHRC
        STR R2
        GLO RE
        XOR
        PLO RE
        GHI RE                  ; low ^= high >> 1
        SHR
        STR R2
        GLO RE
        XOR
        PLO RE
        STR R2                  ; high ^= low
        GHI RE
        XOR
        PHI RE
        GLO RE
        PLO R8                  ; R8.0 = the number
        LDI 0
        PLO R7                  ; R7.0 = misses
HL2:    B4 HL2                  ; wait for IN to come up
        LDI 0                   ; 770 instruction times: let the
        PLO RC                  ; contacts settle again
HL8:    DEC RC
        GLO RC
        BNZ HL8
HL3:    BN4 HL3                 ; and go down: a guess
        LDI 0                   ; 770 instruction times: let the
        PLO RC                  ; contacts settle, as chapter 4
HL9:    DEC RC
        GLO RC
        BNZ HL9
        INP 4                   ; the guess, also at M(R2)
        PLO RA
        GLO R8
        STR R2
        GLO RA
        SM                      ; guess - number: DF = 1, no borrow
        BZ HIT
        LDI 0x0A                ; DF = 1: above
        BDF HL4
        LDI 0x0B                ; DF = 0: below
HL4:    PLO RB
        GLO R7
        XRI 15
        BZ HL5                  ; the count stops at F
        INC R7
HL5:    GLO R7                  ; misses in the high digit
        SHL
        SHL
        SHL
        SHL
        STR R2
        GLO RB
        OR
        STR R2
        OUT 4
        DEC R2
        BR HL2

HIT:    GLO RA
        STR R2
        OUT 4
        DEC R2
        SEQ
HL6:    B4 HL6                  ; IN up, then a new game
        LDI 0                   ; 770 instruction times: let the
        PLO RC                  ; contacts settle again
HL0:    DEC RC
        GLO RC
        BNZ HL0
        BR HL1
