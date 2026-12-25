; handasm.asm (chapter 2): the program of the hand-assembly section,
; written with mnemonics. handdb.asm is the same 15 bytes typed in
; from the opcode table. The display shows 2A and Q lights.

STACK   = 0x7FFF

        .org 0
        LDI HIGH(STACK)
        PHI R2
        LDI LOW(STACK)
        PLO R2                          ; R2 = 0x7FFF, the top of RAM
        SEX R2                          ; OUT will read through R2
        LDI 0x2A
        STR R2                          ; OUT sends memory, not D
        OUT 4
        DEC R2                          ; OUT moved R2 on; put it back
        SEQ
DONE:   BR DONE
