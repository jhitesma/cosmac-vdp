; Hardware test: the keypad byte (INP 4) shown live on the Elf's hex display.
; The AVI ELF II's MM74C922 drives D0-D3 with the last key; its DA clocks the
; 74C173 that drives D4-D7. Which key does the 74C173 take: the one before
; (our games' model: press 9 then 6 and the display shows 96) or the new one
; again (66)? Press 9, then 6, then 6 again, and note what the display shows
; while each key is held and after it is let go. VAULTS (2026-12-24) found
; a second 6 unseen, so the answer decides model/test/elfgame.js's keypad.

        .org 0
        LDI  HIGH(buf)
        PHI  R2
        LDI  LOW(buf)
        PLO  R2
        SEX  R2
loop:   INP  4                  ; the keypad byte into buf
        OUT  4                  ; and to the hex display (R2 + 1)
        DEC  R2
        BR   loop
buf:    .db  0
