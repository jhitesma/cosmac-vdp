; echoes.asm (chapter 8): ECHOES, a memory game for the ELF II keypad.
; Press IN to start. The display plays a sequence of keys, one every
; 0.6 s, as the key's place in the sequence (high digit) and the key
; (low digit). Press the same keys in order. Each round adds a key.
; A wrong key shows EE, then the round reached; 32 keys right shows
; CC. IN starts again.

MAXLEN  = 32                    ; keys in a won game
SEQ     = 0x7000                ; the sequence, a key a byte

; ---- Startup: R2 the stack, R3 the PC, R4 CALL, R5 RETURN (SCRT)
STACK   = 0x7FFF

        .org 0
        DIS                     ; X = P = 0, interrupts off
        .db 0x00
        LDI HIGH(STACK)
        PHI R2
        LDI LOW(STACK)
        PLO R2
        LDI HIGH(CALL)
        PHI R4
        LDI LOW(CALL)
        PLO R4
        LDI HIGH(RET)
        PHI R5
        LDI LOW(RET)
        PLO R5
        LDI HIGH(MAIN)
        PHI R3
        LDI LOW(MAIN)
        PLO R3
        SEX R2
        SEP R3                  ; on to MAIN, with R3 as the PC

; ---- SCRT: call with SEP R4 / .db HIGH(sub), LOW(sub); return with SEP R5
        SEP R3
CALL:   PHI RF
        SEX R2
        GHI R6
        STXD
        GLO R6
        STXD
        GHI R3
        PHI R6
        GLO R3
        PLO R6
        LDA R6
        PHI R3
        LDA R6
        PLO R3
        GHI RF
        BR CALL-1
        SEP R3
RET:    PHI RF
        SEX R2
        GHI R6
        PHI R3
        GLO R6
        PLO R3
        INC R2
        LDA R2
        PLO R6
        LDN R2
        PHI R6
        GHI RF
        BR RET-1

MAIN:   LDI 0xEC                ; the title
        STR R2
        OUT 4
        DEC R2
WAITIN: SEP R4                  ; stir RAND until IN is pressed
        .db HIGH(RAND), LOW(RAND)
        BN4 WAITIN
MN1:    B4 MN1                  ; and released
        LDI 0                   ; R9 = keys in the sequence
        PHI R9
        PLO R9
        INP 4                   ; the key before the first one
        ANI 0x0F
        PLO RA                  ; RA.0 = the last key drawn

; ---- a round: one more key, play them all, the player repeats them
ROUND:  SEP R4
        .db HIGH(RAND), LOW(RAND)
        ANI 0x0F
        STR R2
        GLO RA
        XOR                     ; the same as the key before?
        BZ ROUND                ; then draw again
        LDN R2
        PLO RA
        LDI HIGH(SEQ)           ; SEQ + R9 (SEQ starts a page)
        PHI R7
        GLO R9
        PLO R7
        GLO RA
        STR R7
        INC R9
        LDI 100                 ; a second's rest
        SEP R4
        .db HIGH(DELAY), LOW(DELAY)
        SEP R4
        .db HIGH(FIRST), LOW(FIRST)
RD1:    LDA R7                  ; play: place and key, 0.6 s each
        SEP R4
        .db HIGH(PLACE), LOW(PLACE)
        LDI 60
        SEP R4
        .db HIGH(DELAY), LOW(DELAY)
        SEP R4
        .db HIGH(NEXT), LOW(NEXT)
        BNZ RD1
        SEP R4                  ; forget keys pressed while it played
        .db HIGH(KEYED), LOW(KEYED)
        SEP R4
        .db HIGH(FIRST), LOW(FIRST)
RD2:    SEP R4                  ; the player's turn
        .db HIGH(KEYED), LOW(KEYED)
        BZ RD2
        SMI 1                   ; the key pressed
        PLO RB
        SEP R4
        .db HIGH(PLACE), LOW(PLACE)
        LDA R7                  ; the key wanted
        STR R2
        GLO RB
        XOR
        BNZ MISS
        SEP R4
        .db HIGH(NEXT), LOW(NEXT)
        BNZ RD2
        GLO R9                  ; all of them right
        XRI MAXLEN
        BNZ ROUND
        LDI 0xCC                ; the whole game: CC
        STR R2
        OUT 4
        DEC R2
        BR WAITIN

MISS:   LDI 0xEE
        STR R2
        OUT 4
        DEC R2
        LDI 100
        SEP R4
        .db HIGH(DELAY), LOW(DELAY)
        GLO R9                  ; the round reached
        STR R2
        OUT 4
        DEC R2
        BR WAITIN

; FIRST: R7 = SEQ, R8.0 = 0x10 (place 1), R8.1 = R9.0 (keys to go).
FIRST:  LDI HIGH(SEQ)
        PHI R7
        LDI LOW(SEQ)
        PLO R7
        LDI 0x10
        PLO R8
        GLO R9
        PHI R8
        SEP R5

; PLACE: show the key in D (0-F) beside its place, R8.0's high digit.
PLACE:  STR R2
        GLO R8
        OR
        STR R2
        OUT 4
        DEC R2
        SEP R5

; NEXT: on to the next place; D = keys still to go (0 at the end).
NEXT:   GLO R8
        ADI 0x10
        PLO R8
        GHI R8
        SMI 1
        PHI R8
        SEP R5

; KEYED: did the keypad byte change? D = the last key + 1 if it did,
; else 0. INP 4 also stores the byte at M(R2). Uses RE, RF.
KEYED:  INP 4
        PLO RE
        LDI HIGH(KEYB)
        PHI RF
        LDI LOW(KEYB)
        PLO RF
        LDN RF                  ; the byte last seen
        STR R2
        GLO RE
        STR RF                  ; remember the new one
        XOR
        BZ KD9
        GLO RE
        ANI 0x0F
        ADI 1
KD9:    SEP R5
KEYB:   .db 0

; RAND: D = a random byte (xorshift16: x ^= x << 7, x ^= x >> 9,
; x ^= x << 8), the state in the two bytes at SEED. Uses RE, RF.
RAND:   LDI HIGH(SEED)
        PHI RF
        LDI LOW(SEED)
        PLO RF
        LDA RF
        PHI RE
        LDN RF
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
        DEC RF                  ; store the state, high byte first
        STR RF
        INC RF
        GLO RE
        STR RF
        SEP R5
SEED:   .db 0xAC, 0xE1

; DELAY: wait D hundredths of a second (D = 0 waits 256). Each one is
; 1,120 instruction times, 10.01 ms at 1.79 MHz. Uses RE, RF.
DELAY:  PLO RF
DL1:    LDI 0                   ; 256 turns of 3
        PLO RE
DL2:    DEC RE
        GLO RE
        BNZ DL2
        LDI 115                 ; 115 more
        PLO RE
DL3:    DEC RE
        GLO RE
        BNZ DL3
        DEC RF
        GLO RF
        BNZ DL1
        SEP R5
