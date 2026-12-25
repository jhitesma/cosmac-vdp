; ex6-down.asm (chapter 1, exercise 6): the walk from 80 down to 01 in
; exactly 16 bytes. Nothing stops it; the 1802 goes on to whatever byte
; is at 0x0010, which is 00 (IDL) in the emulator and after a DMA load
; with the usual fill of 00.

        .org 0
        .db 0x64, 0x80          ; 1000 0000
        .db 0x64, 0x40          ; 0100 0000
        .db 0x64, 0x20          ; 0010 0000
        .db 0x64, 0x10          ; 0001 0000
        .db 0x64, 0x08          ; 0000 1000
        .db 0x64, 0x04          ; 0000 0100
        .db 0x64, 0x02          ; 0000 0010
        .db 0x64, 0x01          ; 0000 0001
