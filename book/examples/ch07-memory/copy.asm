; copy.asm (chapter 7): copies the first 300 bytes of memory, which
; hold this program, to 0x6000, then copies them again in reverse
; order to 0x6200, then checks both copies byte by byte. The display
; shows how many bytes were wrong: 00.

STACK   = 0x7FFF
LENGTH  = 300                   ; bytes to copy: more than a page
SRC     = 0x0000
DST     = 0x6000
REV     = 0x6200

        .org 0
        LDI HIGH(STACK)
        PHI R2
        LDI LOW(STACK)
        PLO R2
        SEX R2

; a forward copy, SRC to DST: LDA reads and steps, STR only writes
        LDI HIGH(SRC)
        PHI R7
        LDI LOW(SRC)
        PLO R7
        LDI HIGH(DST)
        PHI R8
        LDI LOW(DST)
        PLO R8
        LDI HIGH(LENGTH)
        PHI RC
        LDI LOW(LENGTH)
        PLO RC
CP1:    LDA R7
        STR R8
        INC R8
        DEC RC                  ; a 16-bit count: done when both halves are 0
        GLO RC
        BNZ CP1
        GHI RC
        BNZ CP1

; a reversed copy: SRC forward into REV backward, by STXD
        LDI HIGH(SRC)
        PHI R7
        LDI LOW(SRC)
        PLO R7
        LDI HIGH(REV + LENGTH - 1)
        PHI R9
        LDI LOW(REV + LENGTH - 1)
        PLO R9                  ; R9 = the last byte of REV's block
        LDI HIGH(LENGTH)
        PHI RC
        LDI LOW(LENGTH)
        PLO RC
        SEX R9                  ; X = R9 for STXD
CP2:    LDA R7
        STXD
        DEC RC
        GLO RC
        BNZ CP2
        GHI RC
        BNZ CP2

; check DST against SRC, both forward; RB.0 counts the bytes that differ
        LDI 0
        PLO RB
        LDI HIGH(SRC)
        PHI R7
        LDI LOW(SRC)
        PLO R7
        LDI HIGH(DST)
        PHI R8
        LDI LOW(DST)
        PLO R8
        LDI HIGH(LENGTH)
        PHI RC
        LDI LOW(LENGTH)
        PLO RC
        SEX R8                  ; X = R8: XOR reads the copy
CK1:    LDA R7
        XOR                     ; 0 if the two bytes agree
        IRX
        BZ CK2
        INC RB
CK2:    DEC RC
        GLO RC
        BNZ CK1
        GHI RC
        BNZ CK1

; check REV backward against DST forward
        LDI HIGH(DST)
        PHI R8
        LDI LOW(DST)
        PLO R8
        LDI HIGH(REV + LENGTH - 1)
        PHI R9
        LDI LOW(REV + LENGTH - 1)
        PLO R9
        LDI HIGH(LENGTH)
        PHI RC
        LDI LOW(LENGTH)
        PLO RC
        SEX R9                  ; X = R9: XOR reads the reversed copy
CK3:    LDA R8
        XOR
        DEC R9
        BZ CK4
        INC RB
CK4:    DEC RC
        GLO RC
        BNZ CK3
        GHI RC
        BNZ CK3
        SEX R2

        GLO RB                  ; the count of bad bytes
        STR R2
        OUT 4
        DEC R2
        IDL
