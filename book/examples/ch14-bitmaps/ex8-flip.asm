; ex8-flip.asm (chapter 14, exercise 8): double buffering. A 16 x 16
; square bounces round the 160 x 120 x 8 bpp picture. Each step is
; drawn into the bitmap that is not on screen, then L0's BASE is
; flipped with AUTO off and COMMIT, so only finished pictures show.

PAGEA   = 0x10000               ; the two bitmaps; they differ only in
PAGEB   = 0x20000               ; BASE bits 16-23
COLOR   = 226                   ; 16 + 36 x 5 + 6 x 5: ffff00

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
        LDI 20                  ; R7 = the square's corner, x and y
        PLO R7
        LDI 10
        PHI R7
        LDI 1                   ; R8 = its steps, x and y
        PLO R8
        PHI R8
        LDI PAGEB >> 16         ; R9.0 = the page to draw in, 1 or 2
        PLO R9
FL1:    GLO R9                  ; RD = OLD + 2 x (page - 1)
        SMI 1
        SHL
        ADI LOW(OLD)
        PLO RD
        LDI HIGH(OLD)
        PHI RD
        LDA RD                  ; rub out what this page last showed
        PLO RA
        LDN RD
        PHI RA
        LDI 0
        SEP R4
        .db HIGH(SQUARE), LOW(SQUARE)
        GLO R8                  ; x one step; turn round at 0 and 144
        STR R2
        GLO R7
        ADD
        PLO R7
        BZ FL2
        XRI 144
        BNZ FL3
FL2:    GLO R8
        SDI 0
        PLO R8
FL3:    GHI R8                  ; y the same, at 0 and 104
        STR R2
        GHI R7
        ADD
        PHI R7
        BZ FL4
        XRI 104
        BNZ FL5
FL4:    GHI R8
        SDI 0
        PHI R8
FL5:    GLO R7                  ; draw it at its new place
        PLO RA
        GHI R7
        PHI RA
        LDI COLOR
        SEP R4
        .db HIGH(SQUARE), LOW(SQUARE)
        GHI R7                  ; and remember the place
        STR RD
        DEC RD
        GLO R7
        STR RD
        LDI L0 + BASE + 2       ; show this page from the next blank
        STR R2
        OUT 3
        DEC R2
        GLO R9
        STR R2
        OUT 2
        DEC R2
        LDI CTRL
        STR R2
        OUT 3
        DEC R2
        LDI 0x05                ; COMMIT, DISPLAY on, AUTO off
        STR R2
        OUT 2
        DEC R2
FL6:    INP 3                   ; wait until the flip has happened:
        ANI 0x08                ; the other page is still on screen
        BNZ FL6                 ; until STATUS.COMMIT clears
        GLO R9                  ; draw in the other page next
        XRI 3
        PLO R9
        BR FL1

        .page                   ; SQUARE's loop must not cross a page
; SQUARE: a 16 x 16 square in color D, top left at (RA.0, RA.1), in
; the bitmap whose address bits 16-23 are R9.0. Uses RB, RC, and RF
; (here and in SETADDR).
SQUARE: PHI RB                  ; the color
        GLO RA                  ; RC = 128 y + x
        STR R2
        GHI RA
        SHR
        PHI RC
        LDI 0
        SHRC
        ADD
        PLO RC
        GHI RC
        ADCI 0
        PHI RC
        GHI RA                  ; RF = 32 y
        SHR
        SHR
        SHR
        PHI RF
        GHI RA
        SHL
        SHL
        SHL
        SHL
        SHL
        STR R2                  ; RC += RF
        GLO RC
        ADD
        PLO RC
        GHI RF
        STR R2
        GHI RC
        ADC
        PHI RC
        LDI 16                  ; rows
        PLO RB
SQ1:    GLO R9
        SEP R4
        .db HIGH(SETADDR), LOW(SETADDR)
        GHI RB
        STR R2
        OUT 2
        DEC R2
        OUT 2
        DEC R2
        OUT 2
        DEC R2
        OUT 2
        DEC R2
        OUT 2
        DEC R2
        OUT 2
        DEC R2
        OUT 2
        DEC R2
        OUT 2
        DEC R2
        OUT 2
        DEC R2
        OUT 2
        DEC R2
        OUT 2
        DEC R2
        OUT 2
        DEC R2
        OUT 2
        DEC R2
        OUT 2
        DEC R2
        OUT 2
        DEC R2
        OUT 2
        DEC R2
        GLO RC                  ; the next row, 160 bytes on
        ADI 160
        PLO RC
        GHI RC
        ADCI 0
        PHI RC
        DEC RB
        GLO RB
        BNZ SQ1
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
; SETADDR: ADDR0 = D (bits 16-23) : RC (bits 0-15), then select VDATA0,
; so each OUT 2 that follows writes the next byte of VRAM. Uses RF.
SETADDR:
        PLO RF
        LDI ADDR0
        STR R2
        OUT 3
        DEC R2
        GLO RC
        STR R2
        OUT 2
        DEC R2
        GHI RC
        STR R2
        OUT 2
        DEC R2
        GLO RF
        STR R2
        OUT 2
        DEC R2
        LDI VDATA0
        STR R2
        OUT 3
        DEC R2
        SEP R5

; STREAM: send RB x 8 bytes from RA to the selected register (VDATA0,
; or PAL_DATA). RA is left past them, RB at 0.
STREAM: SEX RA
ST1:    OUT 2
        OUT 2
        OUT 2
        OUT 2
        OUT 2
        OUT 2
        OUT 2
        OUT 2
        DEC RB
        GHI RB
        BNZ ST1
        GLO RB
        BNZ ST1
        SEX R2
        SEP R5

; L0 the bitmap, at PAGEA; L1 off; AUTO off and a COMMIT, so the
; layer registers apply together at the first blank.
SETUP:  .db L0, 16
        .db 0x0D, 0x22, LOW(PAGEA), HIGH(PAGEA), PAGEA >> 16
        .db 0, 0, 160, 0, 0, 0, 0, 0, 0, 120, 0
        .db L1 + TYPE, 1, 0
        .db CTRL, 1, 0x05
        .db 0xFF

; Where each page last had the square drawn, x and y: page A, page B
OLD:    .db 20, 10, 20, 10
