; ex7-page.asm (chapter 1, exercise 7): a walk that crosses into page 1.
; Predict the display, then run it; Pause and Step show where it ends.

        .org 0
        BR 0xFA                 ; to 0x00FA
        .org 0xFA
        OUT 4
        .db 0x01
        OUT 4
        .db 0x02
        OUT 4
        .db 0x04
        OUT 4                   ; this OUT 4 is at 0x0100
        .db 0x08
        .db 0x30, 0x00          ; BR "to 0x0000"
