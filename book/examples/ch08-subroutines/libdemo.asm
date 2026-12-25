; libdemo.asm (chapter 8): KEYED, RAND and DELAY from book/lib.
; Press a key: the display shows a random byte for a second, then the
; key you pressed. RAND starts from the same seed every run, so the
; first key always gives 0F, the second A5.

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

MAIN:   SEP R4                  ; forget whatever the keypad held
        .db HIGH(KEYED), LOW(KEYED)
MN1:    SEP R4
        .db HIGH(KEYED), LOW(KEYED)
        BZ MN1                  ; no change, no key
        SMI 1                   ; the key itself, 0-F
        PLO R7
        SEP R4
        .db HIGH(RAND), LOW(RAND)
        STR R2
        OUT 4
        DEC R2
        LDI 100
        SEP R4
        .db HIGH(DELAY), LOW(DELAY)
        GLO R7
        STR R2
        OUT 4
        DEC R2
        BR MN1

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
