; ex5-squares2.asm (chapter 7, exercise 5): squares.asm with its
; table placed across a page boundary on purpose, and a lookup that
; carries into the high byte so it works anywhere. F still shows E1.

STACK   = 0x7FFF

        .org 0
        LDI HIGH(STACK)
        PHI R2
        LDI LOW(STACK)
        PLO R2
        SEX R2

SQ1:    INP 4
        ANI 0x0F
        ADI LOW(SQUARES)        ; DF = 1 if the entry is in the next page
        PLO R7
        LDI HIGH(SQUARES)       ; LDI leaves DF alone
        ADCI 0
        PHI R7                  ; R7 = SQUARES + key, all 16 bits
        LDN R7
        STR R2
        OUT 4
        DEC R2
        BR SQ1

        .org 0x00F8             ; eight entries in page 0, eight in page 1
SQUARES:
        .db 0*0, 1*1, 2*2, 3*3, 4*4, 5*5, 6*6, 7*7
        .db 8*8, 9*9, 10*10, 11*11, 12*12, 13*13, 14*14, 15*15
