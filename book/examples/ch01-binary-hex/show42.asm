; show42.asm (chapter 1): the hex display shows 42, then the 1802 stops.
; Three bytes: 64 is OUT 4, 42 is the byte it sends, 00 is IDL.

        .org 0
        .db 0x64, 0x42, 0x00
