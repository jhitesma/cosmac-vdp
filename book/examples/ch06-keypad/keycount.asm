; keycount.asm (chapter 6): the display counts key presses, seen as
; changes of the keypad byte. Press 7 three times: it counts two,
; because the third press leaves the byte at 77.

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
        INP 4                   ; what the keypad holds at the start
        STR RF                  ; is not a press
        LDI 0
        PLO R7                  ; R7.0 = presses seen
        STR R2
        OUT 4
        DEC R2
KC1:    INP 4                   ; the byte now, also at M(R2)
        PLO RE
        LDN RF                  ; the byte last seen
        STR R2
        GLO RE
        STR RF                  ; remember the new one
        XOR                     ; 0 if nothing changed
        BZ KC1
        INC R7
        GLO R7
        STR R2
        OUT 4
        DEC R2
        BR KC1

KEYB:   .db 0
