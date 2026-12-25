; skips.asm (chapter 4): each press of IN turns Q over.
; The display shows 01 while Q is on and 00 while it is off. Two long
; skips do the work that would otherwise take four short branches.

STACK   = 0x7FFF

        .org 0
        LDI HIGH(STACK)
        PHI R2
        LDI LOW(STACK)
        PLO R2
        SEX R2
SKIPS:  LDI 0x00                ; Q is off: show 00
        LSNQ                    ; Q off: skip the next LDI
        LDI 0x01                ; Q is on: show 01
        STR R2
        OUT 4
        DEC R2
SK1:    BN4 SK1                 ; wait for a press
        LSQ                     ; Q on: skip SEQ and SKP
        SEQ
        SKP                     ; skip REQ
        REQ
        LDI 0                   ; 6.9 ms to settle
        PLO RE
SK2:    DEC RE
        GLO RE
        BNZ SK2
SK3:    B4 SK3                  ; wait for the release
        LDI 0                   ; and settle again
        PLO RE
SK4:    DEC RE
        GLO RE
        BNZ SK4
        BR SKIPS
