; ex7-again.asm (chapter 6, exercise 7): cross.asm with 5 for "the last
; key again", so 6 6 5 moves the dot three columns. A key pressed three
; times running is invisible; 6 5 6 5 or 6 6 5 never is.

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
        LDI 0
        PLO R8                  ; R8.0 = the last key other than 5
        LDI 0x11
        PLO R7                  ; R7.0 = row and column, as shown
CR0:    GLO R7
        STR R2
        OUT 4
        DEC R2
CR1:    INP 4                   ; wait for a change
        PLO RE
        LDN RF
        STR R2
        GLO RE
        STR RF
        XOR
        BZ CR1
        GLO RE
        ANI 0x0F                ; the last key
        XRI 5
        BZ CR2                  ; 5: the key before it again
        XRI 5
        PLO R8
CR2:    GLO R8
        XRI 9
        BZ CRU
        XRI 9 ^ 4               ; undo the 9, test for 4
        BZ CRL
        XRI 4 ^ 6
        BZ CRR
        XRI 6 ^ 1
        BZ CRD
        BR CR1                  ; any other key

CRU:    GLO R7                  ; up: row - 1, unless row 0
        ANI 0xF0
        BZ CR1
        GLO R7
        SMI 0x10
        BR CR9
CRD:    GLO R7                  ; down: row + 1, unless row 3
        ANI 0xF0
        XRI 0x30
        BZ CR1
        GLO R7
        ADI 0x10
        BR CR9
CRL:    GLO R7                  ; left: column - 1, unless column 0
        ANI 0x0F
        BZ CR1
        GLO R7
        SMI 1
        BR CR9
CRR:    GLO R7                  ; right: column + 1, unless column 3
        ANI 0x0F
        XRI 3
        BZ CR1
        GLO R7
        ADI 1
CR9:    PLO R7
        BR CR0

KEYB:   .db 0
