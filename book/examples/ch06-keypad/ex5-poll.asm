; ex5-poll.asm (chapter 6, exercise 5): keycount.asm with a poll loop
; of 4 instruction times instead of 8. The byte INP leaves at M(R2) is
; the operand of XOR, and LDX fetches it again when it has changed.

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
        PLO RF                  ; RF = the byte last seen
        INP 4
        STR RF
        LDI 0
        PLO R7                  ; R7.0 = presses seen
        STR R2
        OUT 4
        DEC R2
KC1:    INP 4                   ; the byte now, also at M(R2)
        LDN RF                  ; the byte last seen
        XOR                     ; against the one at M(R2)
        BZ KC1
        LDX                     ; the new byte again
        STR RF
        INC R7
        GLO R7
        STR R2
        OUT 4
        DEC R2
        BR KC1

KEYB:   .db 0
