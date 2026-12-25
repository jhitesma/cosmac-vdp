; ex7-fix2.asm (chapter 2, exercise 7): the loop moved wholly into
; page 1. No short branch can reach page 1 from page 0, so the
; startup sits at the end of page 0 and runs on into the loop.
; The display shows 77.

STACK   = 0x7FFF

        .org 0
        BR START                        ; reset starts at 0x0000
        .org 0x0100 - 7                 ; the prologue is seven bytes
START:  LDI HIGH(STACK)
        PHI R2
        LDI LOW(STACK)
        PLO R2
        SEX R2                          ; the last byte of page 0
LOOP:   LDI 0x77                        ; 0x0100
        STR R2
        OUT 4
        DEC R2
        BR LOOP                         ; all of it in page 1
