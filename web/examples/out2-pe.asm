; Demo: OUT 2 for the PE Elf, 135 bytes. It fits below cosmac-loader's stage 2
; (008F-00FF), so a 256-byte Elf can load it. It draws an XOR texture live, a
; byte at a time, into a window of the Pixie's 2:1 shape (512 x 256, centred).
; Then it cycles all 256 colours through it at 60 frames a second while it
; drifts. That costs a handful of OUTs a frame.
;
; Size tricks:
; - The texture is 4 bpp, so the layer's PAL_OFFSET picks which 16 of the 256
;   palette entries it shows: adding 1 each frame is palette cycling for free.
;   The palette is made once at start: brightness t is a triangle wave of 16
;   entries (R = t, G = t / 2), and blue is the index, so the tint drifts.
; - No STRIDE or ROWS registers are written. A layer's natural size follows the
;   window as written (SPEC 2.2), so the 512 x 256 window at x2 gives 256 x 128
;   layer pixels, 128 bytes a row, wrapping there.
; - Width and height divide 256, so each scroll value only needs its low byte to
;   be right. The high byte gets the same value again ("OUT, DEC, OUT").
; - With X = P, OUT sends the byte that follows it in the program (and skips
;   it): two inline register writes cost four bytes.
; - One counter does it all: each frame it goes out five times, as SCROLL_X,
;   SCROLL_Y and PAL_OFFSET. The row number goes into the inner loop's XRI:
;   self-modifying code.
; - Vertical blank comes from STATUS (INP 3), not from /FLAG.
;
; While loading with cosmac-loader, keep the card's /FLAG off EF2 and EF3
; (its jumper out): it pulses with vertical blank.

DATA = 2
CTRL = 3

        .org 0
        LDI  0                  ; registers other than R0 are undefined at reset
        PHI  R2
        PHI  RF
        PHI  RD
        PHI  RA
        PLO  RA                 ; RA: y (high byte) and x (low); RA.0 also the colour
        LDI  $FF                ; M(R2) scratch at 00FF (stage 2's, free now)
        PLO  R2
        LDI  LOW(tab)
        PLO  RF
        SEX  RF
nxt:    LDA  RF                 ; table: count, register, count bytes; 0 ends
        BZ   pal
        PLO  RE
        OUT  CTRL
more:   OUT  DATA
        DEC  RE
        GLO  RE
        BNZ  more
        BR   nxt

pal:    SEX  R2                 ; PAL_DATA is selected: 256 x R, G, B
pl:     GLO  RA
        SHL
        SHL
        SHL
        SHL
        SHL                     ; t: a triangle wave, 16 entries a cycle
        BNF  pt
        XRI  $FF
pt:     STR  R2
        OUT  DATA               ; R = t
        DEC  R2
        SHR
        STR  R2
        OUT  DATA               ; G = t / 2
        DEC  R2
        GLO  RA
        STR  R2
        OUT  DATA               ; B = the index: the tint drifts as the window moves
        DEC  R2
        INC  RA
        GLO  RA
        BNZ  pl
        PHI  RA                 ; y = 0 again

        SEX  R0                 ; inline: ADDR0 = 010000, STEP0 = 1, then VDATA0
        OUT  CTRL
        .db  $10
        OUT  DATA
        .db  0
        OUT  DATA
        .db  0
        OUT  DATA
        .db  1
        OUT  DATA
        .db  1
        OUT  DATA
        .db  0
        SEX  R2
        LDI  LOW(yy+1)
        PLO  RD
row:    GHI  RA                 ; y into the XRI below
        STR  RD
px:     GLO  RA
yy:     XRI  0                  ; x XOR y: two 4 bpp pixels
        STR  R2
        OUT  DATA
        DEC  R2
        INC  RA                 ; x + 1, carrying into y
        GLO  RA
        BNZ  px
        GHI  RA
        SHL
        BNF  row                ; until y reaches 128

frame:  INP  CTRL               ; let any vertical blank end, wait for the next
        SHL
        BDF  frame
w2:     INP  CTRL
        SHL
        BNF  w2
        SEX  R0                 ; select L0 SCROLL_X (inline)
        OUT  CTRL
        .db  $39
        SEX  R2
        INC  RB                 ; one counter: x, y and PAL_OFFSET all follow it
        GLO  RB
        STR  R2
        OUT  DATA               ; SCROLL_X (twice: low and high byte)
        DEC  R2
        OUT  DATA
        DEC  R2
        OUT  DATA               ; SCROLL_Y
        DEC  R2
        OUT  DATA
        DEC  R2
        OUT  DATA               ; PAL_OFFSET
        DEC  R2
        BR   frame

tab:    .db 13, $28, 64,0, 112,0, 0,2, 0,1, $09, $11, 0,0,1    ; WINDOW; L0: 4 bpp bitmap, x2, 010000
        .db 1, $40, 0                                            ; L1 off (it is the boot text)
        .db 1, $20, 0                                            ; PAL_INDEX 0; then the loop
        .db 0
end:
