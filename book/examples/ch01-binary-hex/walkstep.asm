; walkstep.asm (chapter 1): walk2.asm with BR back to 0x0000, so the
; walk repeats for ever. Press Pause, then Step: each press runs one
; instruction, and each OUT 4 puts the next value on the display.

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
        BR 0x00                 ; back to the first OUT 4
