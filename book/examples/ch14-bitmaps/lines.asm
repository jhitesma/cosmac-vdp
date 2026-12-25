; lines.asm (chapter 14): a LINE subroutine (Bresenham's algorithm in
; unsigned bytes) drawing a star of sixteen lines from the middle of
; the 160 x 120 x 8 bpp bitmap to points on its edge, each line in its
; own color from the cube.

BITMAP  = 0x10000               ; VRAM address of the bitmap

; ---- The COSMAC VDP: data port 2, control port 3 (OUT 3 selects a
; register, INP 3 reads STATUS). Register numbers from SPEC.md 4.2.
CTRL       = 0x08
IRQ_ENABLE = 0x09
IRQ_STATUS = 0x0A
IRQ_LINE   = 0x0B
FLAG_SRC   = 0x0D
BACKDROP   = 0x0E
ADDR0      = 0x10
STEP0      = 0x13
VDATA0     = 0x15
ADDR1      = 0x18
STEP1      = 0x1B
VDATA1     = 0x1D
PAL_INDEX  = 0x20
PAL_DATA   = 0x21
WINDOW     = 0x28
L0         = 0x30               ; layer 0, plus one of the offsets below
L1         = 0x40               ; layer 1
TYPE       = 0x0
SCALE      = 0x1
BASE       = 0x2
PATTERN    = 0x5
STRIDE     = 0x7
SCROLL_X   = 0x9
SCROLL_Y   = 0xB
PAL_OFFSET = 0xD
ROWS       = 0xE
BLT_SRC    = 0x60
BLT_DST    = 0x63
BLT_W      = 0x66
BLT_H      = 0x68
BLT_SSTRIDE = 0x6A
BLT_DSTRIDE = 0x6C
BLT_VALUE  = 0x6E
BLT_OP     = 0x6F
VBLANK     = 0x80               ; STATUS bits
BUSY       = 0x40
; ---- Startup: R2 the stack, R3 the PC, R4 CALL, R5 RETURN (SCRT)
STACK   = 0x7FFF

        .org 0
        DIS                     ; X = P = 0, interrupts off
        .db 0x00
        LDI HIGH(STACK)
        PHI R2
        LDI LOW(STACK)
        PLO R2
        LDI HIGH(CALL)
        PHI R4
        LDI LOW(CALL)
        PLO R4
        LDI HIGH(RET)
        PHI R5
        LDI LOW(RET)
        PLO R5
        LDI HIGH(MAIN)
        PHI R3
        LDI LOW(MAIN)
        PLO R3
        SEX R2
        SEP R3                  ; on to MAIN, with R3 as the PC

; ---- SCRT: call with SEP R4 / .db HIGH(sub), LOW(sub); return with SEP R5
        SEP R3
CALL:   PHI RF
        SEX R2
        GHI R6
        STXD
        GLO R6
        STXD
        GHI R3
        PHI R6
        GLO R3
        PLO R6
        LDA R6
        PHI R3
        LDA R6
        PLO R3
        GHI RF
        BR CALL-1
        SEP R3
RET:    PHI RF
        SEX R2
        GHI R6
        PHI R3
        GLO R6
        PLO R3
        INC R2
        LDA R2
        PLO R6
        LDN R2
        PHI R6
        GHI RF
        BR RET-1

MAIN:   LDI HIGH(SETUP)
        PHI RA
        LDI LOW(SETUP)
        PLO RA
        SEP R4
        .db HIGH(WREGS), LOW(WREGS)
        LDI HIGH(STAR)
        PHI RD
        LDI LOW(STAR)
        PLO RD
LI1:    LDA RD                  ; x of the far end, or 0xFF
        PLO R8
        XRI 0xFF
        BZ DONE
        LDA RD
        PHI R8                  ; its y
        LDI 80                  ; from the middle
        PLO R7
        LDI 60
        PHI R7
        LDA RD                  ; the color
LI2:    SEP R4
        .db HIGH(LINE), LOW(LINE)
LI3:    BR LI1
DONE:   IDL

; LINE: a line from (R7.0, R7.1) to (R8.0, R8.1) in color D, both ends
; drawn. RA holds the distances, RB the steps (1 or 0xFF), RC.0 the
; error and RC.1 the pixels left; R7 ends at (R8.0, R8.1). Uses R9-RC,
; and RE, RF in PLOT.
LINE:   PLO R9                  ; the color
        GLO R8                  ; RA.0 = |x1 - x0|, RB.0 = x step
        STR R2
        GLO R7
        SD                      ; x1 - x0, DF = 0 if negative
        BDF LN1
        SDI 0
        PLO RA
        LDI 0xFF
        BR LN2
LN1:    PLO RA
        LDI 1
LN2:    PLO RB
        GHI R8                  ; RA.1 = |y1 - y0|, RB.1 = y step
        STR R2
        GHI R7
        SD
        BDF LN3
        SDI 0
        PHI RA
        LDI 0xFF
        BR LN4
LN3:    PHI RA
        LDI 1
LN4:    PHI RB
        GHI RA
        STR R2
        GLO RA
        SM                      ; dx - dy, DF = 0 if dy is larger
        BNF LN6
        GLO RA                  ; x the long way: dx + 1 pixels
        PHI RC
        SHR
        PLO RC                  ; error starts at dx / 2
LN5:    GLO R9
        SEP R4
        .db HIGH(PLOT), LOW(PLOT)
        GHI RC
        BZ LN9
        SMI 1
        PHI RC
        GLO RB                  ; x one step
        STR R2
        GLO R7
        ADD
        PLO R7
        GHI RA                  ; error - dy
        STR R2
        GLO RC
        SM
        PLO RC
        BDF LN5                 ; no borrow: y stays
        GLO RA                  ; error + dx
        STR R2
        GLO RC
        ADD
        PLO RC
        GHI RB                  ; and y one step
        STR R2
        GHI R7
        ADD
        PHI R7
        BR LN5
LN6:    GHI RA                  ; y the long way: dy + 1 pixels
        PHI RC
        SHR
        PLO RC                  ; error starts at dy / 2
LN7:    GLO R9
        SEP R4
        .db HIGH(PLOT), LOW(PLOT)
        GHI RC
        BZ LN9
        SMI 1
        PHI RC
        GHI RB                  ; y one step
        STR R2
        GHI R7
        ADD
        PHI R7
        GLO RA                  ; error - dx
        STR R2
        GLO RC
        SM
        PLO RC
        BDF LN7                 ; no borrow: x stays
        GHI RA                  ; error + dy
        STR R2
        GLO RC
        ADD
        PLO RC
        GLO RB                  ; and x one step
        STR R2
        GLO R7
        ADD
        PLO R7
        BR LN7
LN9:    SEP R5

; PLOT: pixel (R7.0, R7.1) of the 160 x 120 x 8 bpp bitmap at BITMAP
; to color D. The address is BITMAP + 160 y + x, and 160 y = 128 y +
; 32 y. The six bytes for the card are pushed on the stack and sent
; from there. No clipping: x must be 0-159, y 0-119. Uses RE, RF.
PLOT:   STXD                    ; packet, last byte first: the color,
        LDI VDATA0
        STXD                    ; select VDATA0,
        LDI BITMAP >> 16
        STXD                    ; ADDR0 bits 16-23,
        GLO R7                  ; RE = 128 y + x
        STR R2
        GHI R7
        SHR
        PHI RE                  ; y >> 1
        LDI 0
        SHRC                    ; y's low bit to bit 7
        ADD
        PLO RE
        GHI RE
        ADCI 0
        PHI RE
        GHI R7                  ; RF = 32 y (y < 128)
        SHR
        SHR
        SHR
        PHI RF
        GHI R7
        SHL
        SHL
        SHL
        SHL
        SHL
        STR R2                  ; RE += RF
        GLO RE
        ADD
        PLO RE
        GHI RF
        STR R2
        GHI RE
        ADC
        STXD                    ; bits 8-15,
        GLO RE
        STXD                    ; bits 0-7,
        LDI ADDR0
        STXD                    ; and select ADDR0
        IRX
        OUT 3
        OUT 2
        OUT 2
        OUT 2
        OUT 3
        OUT 2
        DEC R2                  ; R2 back where it was
        SEP R5

; WREGS: write the card's registers from a table at RA:
; [register, count, count bytes]..., 0xFF. A count of 0 sends 256.
; RA is left at the 0xFF. Uses RF. (SNAKE's WREGS, unchanged.)
WREGS:  SEX RA
WR1:    LDN RA
        XRI 0xFF
        BZ WR9
        OUT 3
        LDA RA
        PLO RF
WR2:    OUT 2
        DEC RF
        GLO RF
        BNZ WR2
        BR WR1
WR9:    SEX R2
        SEP R5

SETUP:  .db L0, 16
        .db 0x0D, 0x22, LOW(BITMAP), HIGH(BITMAP), BITMAP >> 16
        .db 0, 0, 160, 0, 0, 0, 0, 0, 0, 120, 0
        .db L1 + TYPE, 1, 0
        .db 0xFF

; The far ends: x, y, color; 0xFF ends the table
STAR:   .db 0, 0, 196,  40, 0, 202,  80, 0, 208,  120, 0, 214
        .db 159, 0, 226,  159, 30, 190,  159, 60, 154,  159, 90, 118
        .db 159, 119, 82,  120, 119, 46,  80, 119, 47,  40, 119, 51
        .db 0, 119, 33,  0, 90, 63,  0, 60, 129,  0, 30, 165
        .db 0xFF
