; ex7-tape.asm (chapter 7, exercise 7): a memory tape. Press keys; each
; shows as you press it and goes on the tape with the time since the
; one before, in hundredths of a second (2.55 s at most). IN ends the
; recording and plays the keys back on the display with the same
; timing. Each later press of IN plays the tape again.

STACK   = 0x7FFF
TAPE    = 0x0200                ; key, hundredths, key, hundredths, ... 0xFF

        .org 0
        LDI HIGH(STACK)
        PHI R2
        LDI LOW(STACK)
        PLO R2
        SEX R2

        LDI HIGH(TAPE)
        PHI R8
        LDI LOW(TAPE)
        PLO R8                  ; R8 = the next free place on the tape
        INP 4
        PLO RA                  ; RA.0 = the keypad byte last seen
        LDI 0
        PHI RB
        PLO RB                  ; RB = hundredths since the last key

; one pass of the recording loop is 1,120 instruction times
TP1:    INC RB
        LDI 0
        PLO RE
TP2:    DEC RE
        GLO RE
        BNZ TP2
        LDI 114
        PLO RE
TP3:    DEC RE
        GLO RE
        BNZ TP3
        B4 TP5                  ; IN: the end of the recording
        INP 4
        GLO RA
        XOR
        BZ TP1                  ; no key
        LDX
        PLO RA
        ANI 0x0F                ; the key
        STR R8
        INC R8
        STR R2
        OUT 4
        DEC R2
        GHI RB
        BZ TP4
        LDI 0xFF
        PLO RB                  ; over 2.55 s: keep 2.55 s
TP4:    GLO RB
        STR R8
        INC R8
        LDI 0
        PHI RB
        PLO RB
        BR TP1

TP5:    B4 TP5                  ; wait for IN's release
        LDI 0xFF
        STR R8                  ; the end of the tape

PLAY:   LDI HIGH(TAPE)
        PHI R9
        LDI LOW(TAPE)
        PLO R9
PB1:    LDA R9                  ; a key, or the end
        PLO RA
        XRI 0xFF
        BZ PB6
        LDA R9                  ; its time
        BZ PB5
        PLO RF
PB2:    LDI 0                   ; one hundredth, as in stack.asm
        PLO RE
PB3:    DEC RE
        GLO RE
        BNZ PB3
        LDI 115
        PLO RE
PB4:    DEC RE
        GLO RE
        BNZ PB4
        DEC RF
        GLO RF
        BNZ PB2
PB5:    GLO RA
        STR R2
        OUT 4
        DEC R2
        BR PB1

PB6:    BN4 PB6                 ; wait for IN
PB7:    B4 PB7                  ; and its release
        BR PLAY
