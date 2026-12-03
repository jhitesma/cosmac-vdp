; Demo: a ball that costs four OUTs a frame. L1 is a transparent 1 bpp bitmap
; at x8 (80 x 60) holding one 8 x 8 ball at (0, 0); the 1802 moves it by
; writing L1's SCROLL_X and SCROLL_Y once per vertical blank (/FLAG on EF2),
; over the text layer. Nothing is redrawn.

DATA = 2
CTRL = 3

        .org 0
        LDI  HIGH(table)
        PHI  RF
        LDI  LOW(table)
        PLO  RF
        SEX  RF
next:   LDN  RF
        BZ   go
        PLO  RE
        INC  RF
        OUT  CTRL
more:   OUT  DATA
        DEC  RE
        GLO  RE
        BNZ  more
        BR   next
go:     LDI  $0F
        PHI  R2
        LDI  $F0
        PLO  R2
        SEX  R2
        LDI  5
        PLO  RA                 ; x
        LDI  1
        PLO  RB                 ; dx
        LDI  9
        PLO  RC                 ; y
        LDI  1
        PLO  RD                 ; dy
frame:  BN2  frame              ; wait for vertical blank
        GLO  RB                 ; x += dx; bounce at 0 and 72
        STR  R2
        GLO  RA
        ADD
        PLO  RA
        BZ   flipx
        XRI  72
        BNZ  doney
flipx:  GLO  RB
        SDI  0
        PLO  RB
doney:  GLO  RD                 ; y += dy; bounce at 0 and 52
        STR  R2
        GLO  RC
        ADD
        PLO  RC
        BZ   flipy
        XRI  52
        BNZ  show
flipy:  GLO  RD
        SDI  0
        PLO  RD
show:   LDI  $49                ; L1 SCROLL_X, SCROLL_Y = 80 - x, 60 - y
        STR  R2
        OUT  CTRL
        DEC  R2
        LDI  80
        STR  R2
        GLO  RA
        SD                      ; M - D: 80 - x
        STR  R2
        OUT  DATA
        DEC  R2
        LDI  0
        STR  R2
        OUT  DATA
        DEC  R2
        LDI  60
        STR  R2
        GLO  RC
        SD                      ; M - D: 60 - y
        STR  R2
        OUT  DATA
        DEC  R2
        LDI  0
        STR  R2
        OUT  DATA
        DEC  R2
wait:   B2   wait               ; until vertical blank ends
        BR   frame

table:  ; text on L0 (copy L1's power-on text setup), the ball on L1
        .db 16, $30, $12, 0, 0,0,0, $F0,$03, 0,0, 0,0, 0,0, 0, 0,0
        .db 16, $60, 0,0,0, 0,0,0, 1,0, 80,0, 0,0, 2,0, $20, 0
        .db 5, $10, LOW(164), HIGH(164), 0, 2, 0
        .db m1e - m1, $15
m1:     .db "A ball on a transparent layer, moved by its scroll registers."
m1e:
        .db 5, $10, LOW(324), HIGH(324), 0, 2, 0
        .db m2e - m2, $15
m2:     .db "Four OUTs a frame; nothing is redrawn."
m2e:
        ; L1: 1 bpp bitmap, transparent, x8 x8, BASE 010000, PAL_OFFSET 10 (1 -> 11)
        .db 14, $40, $21, $33, 0,0,1, 0,0, 0,0, 0,0, 0,0, 10
        .db 5, $10, 0,0,1, 10,0                    ; ADDR0 = 010000, STEP0 = 10 (one row)
        .db 8, $15, $3C,$7E,$FF,$FF,$FF,$FF,$7E,$3C
        .db 0
