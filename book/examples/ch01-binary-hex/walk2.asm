; walk2.asm (chapter 1): walk.asm written with mnemonics.
; The same 18 bytes; the assembler looks up 64 and 30 for us.

        .org 0
        OUT 4
        .db 0x01                ; 0000 0001
        OUT 4
        .db 0x02                ; 0000 0010
        OUT 4
        .db 0x04                ; 0000 0100
        OUT 4
        .db 0x08                ; 0000 1000
        OUT 4
        .db 0x10                ; 0001 0000
        OUT 4
        .db 0x20                ; 0010 0000
        OUT 4
        .db 0x40                ; 0100 0000
        OUT 4
        .db 0x80                ; 1000 0000
        BR 0x10                 ; its own address
