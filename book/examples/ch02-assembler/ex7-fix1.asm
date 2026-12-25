; ex7-fix1.asm (chapter 2, exercise 7): the loop moved back two bytes,
; so its last byte, BR's address byte, is at 0x00FF in page 0 with
; LOOP. The display shows 77.

STACK   = 0x7FFF

        .org 0
        LDI HIGH(STACK)
        PHI R2
        LDI LOW(STACK)
        PLO R2
        SEX R2
        BR LOOP
        .org 0x00F9                     ; was 0x00FB
LOOP:   LDI 0x77
        STR R2
        OUT 4
        DEC R2
        BR LOOP                         ; BR at 0x00FE, its address at 0x00FF
