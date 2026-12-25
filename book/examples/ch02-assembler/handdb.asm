; handdb.asm (chapter 2): handasm.asm assembled by hand, one opcode
; table lookup at a time, and entered as bytes. The same 15 bytes:
; the display shows 2A and Q lights.

        .org 0
        .db 0xF8, 0x7F, 0xB2            ; 0000 LDI HIGH(STACK), PHI R2
        .db 0xF8, 0xFF, 0xA2            ; 0003 LDI LOW(STACK), PLO R2
        .db 0xE2                        ; 0006 SEX R2
        .db 0xF8, 0x2A                  ; 0007 LDI 0x2A
        .db 0x52, 0x64, 0x22            ; 0009 STR R2, OUT 4, DEC R2
        .db 0x7B                        ; 000C SEQ
        .db 0x30, 0x0D                  ; 000D BR to its own address
