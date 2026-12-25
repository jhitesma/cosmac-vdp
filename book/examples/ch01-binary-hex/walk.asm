; walk.asm (chapter 1): one bit walks left across the hex display.
; Eight OUT 4s show 01 02 04 08 10 20 40 80; then BR holds the 1802
; at 0x0010 for ever. At full speed only 80 is seen.

        .org 0
        .db 0x64, 0x01          ; 0000 0001
        .db 0x64, 0x02          ; 0000 0010
        .db 0x64, 0x04          ; 0000 0100
        .db 0x64, 0x08          ; 0000 1000
        .db 0x64, 0x10          ; 0001 0000
        .db 0x64, 0x20          ; 0010 0000
        .db 0x64, 0x40          ; 0100 0000
        .db 0x64, 0x80          ; 1000 0000
        .db 0x30, 0x10          ; BR to 0x0010, its own address
