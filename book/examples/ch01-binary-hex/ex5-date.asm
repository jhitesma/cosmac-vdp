; ex5-date.asm (chapter 1, exercise 5): a date on the hex display.
; Shows 12, then 25 (December 25), then stops at IDL.

        .org 0
        .db 0x64, 0x12          ; the month, written in hex digits
        .db 0x64, 0x25          ; the day: 0x25, not 25 (0x19)
        .db 0x00                ; IDL
