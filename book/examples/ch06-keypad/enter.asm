; enter.asm (chapter 6): enter bytes as the ELF II's front panel does.
; Two keys and IN store a byte at 0x0100, 0x0101, ...; the display
; counts them. IN with no key since the last IN ends the entry, and
; the bytes play back on the display, one a second.

STACK   = 0x7FFF
BUF     = 0x0100

        .org 0
        LDI HIGH(STACK)
        PHI R2
        LDI LOW(STACK)
        PLO R2
        SEX R2
        LDI HIGH(BUF)
        PHI R8
        LDI LOW(BUF)
        PLO R8                  ; R8 = where the next byte goes
        LDI HIGH(KEYB)
        PHI RF
        LDI LOW(KEYB)
        PLO RF
        INP 4
        STR RF                  ; the starting byte is not a key
        LDI 0
        PLO R7                  ; R7.0 = bytes stored
        PLO R9                  ; R9.0 = 0 until a key since the last IN
        STR R2
        OUT 4
        DEC R2
EN1:    INP 4                   ; watch for keys while IN is up
        PLO RE
        LDN RF
        STR R2
        GLO RE
        STR RF
        XOR
        BZ EN2
        PLO R9                  ; a change: D is not 0
EN2:    BN4 EN1
        LDI 0                   ; 770 instruction times: let the
        PLO RE                  ; contacts settle, as chapter 4
EN4:    DEC RE
        GLO RE
        BNZ EN4
        GLO R9                  ; IN is down
        BZ PLAY                 ; and no key since the last IN: done
        INP 4                   ; the two keys, read whole
        STR R8
        INC R8
        INC R7
        GLO R7
        STR R2
        OUT 4
        DEC R2
        LDI 0
        PLO R9
EN3:    B4 EN3                  ; wait for IN to come up
        LDI 0                   ; 770 instruction times: let the
        PLO RE                  ; contacts settle again
EN5:    DEC RE
        GLO RE
        BNZ EN5
        BR EN1

PLAY:   LDI HIGH(BUF)
        PHI R8
        LDI LOW(BUF)
        PLO R8
PL1:    GLO R7                  ; R7.0 counts down the bytes left
        BZ PL9
        LDA R8
        STR R2
        OUT 4
        DEC R2
        LDI 100                 ; a second: 100 hundredths
        PLO RF
PL2:    LDI 0                   ; 256 turns of 3
        PLO RE
PL3:    DEC RE
        GLO RE
        BNZ PL3
        LDI 115                 ; 115 more
        PLO RE
PL4:    DEC RE
        GLO RE
        BNZ PL4
        DEC RF
        GLO RF
        BNZ PL2
        DEC R7
        BR PL1
PL9:    IDL

KEYB:   .db 0
