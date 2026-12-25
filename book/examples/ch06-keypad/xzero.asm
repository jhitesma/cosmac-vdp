; xzero.asm (chapter 6): INP with X = 0 writes into the program.
; Set the keypad byte to 7B (press 7, then B) and run: Q lights.
; With the byte at 00, the CPU stops at once.

        .org 0
        INP 4                   ; X = P = 0: the byte lands at 0x0001
        .db 0xC4                ; a NOP, until INP replaces it
        IDL
