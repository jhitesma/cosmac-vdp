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
