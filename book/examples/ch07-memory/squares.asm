; squares.asm (chapter 7): the display shows the square of the last
; key pressed, looked up in a table of sixteen bytes that starts a
; page. Key F shows E1 (15 x 15 = 225).

STACK   = 0x7FFF

        .org 0
        LDI HIGH(STACK)
        PHI R2
        LDI LOW(STACK)
        PLO R2
        SEX R2

        LDI HIGH(SQUARES)
        PHI R7                  ; R7.1 stays on the table's page
SQ1:    INP 4                   ; the keypad byte, also put at M(R2)
        ANI 0x0F                ; the last key, 0-F
        PLO R7                  ; R7 = SQUARES + key
        LDN R7
        STR R2
        OUT 4
        DEC R2
        BR SQ1

        .page
SQUARES:
        .db 0*0, 1*1, 2*2, 3*3, 4*4, 5*5, 6*6, 7*7
        .db 8*8, 9*9, 10*10, 11*11, 12*12, 13*13, 14*14, 15*15
