; Demo: the Elf front panel. Set the eight toggle switches, press IN: the byte
; goes to the hex display (OUT 4), onto the screen as a character (VDATA0
; stays selected, so each new byte is one OUT), and Q toggles.

DATA = 2
CTRL = 3

        .org 0
        LDI  HIGH(table)
        PHI  RF
        LDI  LOW(table)
        PLO  RF
        SEX  RF
next:   LDN  RF                 ; table: count, register, data; 0 ends
        BZ   ready
        PLO  RE
        INC  RF
        OUT  CTRL
more:   OUT  DATA
        DEC  RE
        GLO  RE
        BNZ  more
        BR   next
ready:  LDI  $0F
        PHI  R2
        LDI  $F0
        PLO  R2
        SEX  R2
        LDI  $15                ; select VDATA0 once: it stays selected
        STR  R2
        OUT  CTRL
        DEC  R2
press:  BN4  press              ; wait for IN (EF4)
        INP  4                  ; switches -> M(R2) and D
        OUT  4                  ; -> hex display; R2 advances
        DEC  R2
        OUT  DATA               ; -> screen at the cursor; R2 advances
        DEC  R2
        BQ   qoff               ; toggle Q
        SEQ
        BR   release
qoff:   REQ
release: B4  release
        BR   press

table:  ; clear the banner row, write the prompt, put the cursor on row 4
        .db 16, $60, 0,0,0, 0,0,0, 1,0, 80,0, 0,0, 2,0, $20, 0
        .db 5, $10, LOW(164), HIGH(164), 0, 2, 0
        .db m1e - m1, $15
m1:     .db "Set the switches and press IN. Each byte lands here:"
m1e:
        .db 5, $10, LOW(484), HIGH(484), 0, 2, 0
        .db 0
