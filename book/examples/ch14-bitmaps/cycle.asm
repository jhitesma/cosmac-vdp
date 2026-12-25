; cycle.asm (chapter 14): diagonal stripes in 16 colors on a 4 bpp
; bitmap, 160 x 120 at x4, that move with no pixel rewritten: once a
; frame the program writes palette entries 240-255 again, each one
; taking the color of the entry after it.

BITMAP  = 0x10000               ; VRAM address of the bitmap
FIRST   = 240                   ; the 16 entries the stripes use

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
        LDI HIGH(BITMAP)
        PHI RC
        LDI LOW(BITMAP)
        PLO RC
        LDI BITMAP >> 16
        SEP R4
        .db HIGH(SETADDR), LOW(SETADDR)
        LDI 0                   ; R8.0 = y
        PLO R8
CY1:    GLO R8                  ; R9.0 = x + y, for x = 0
        PLO R9
        LDI 80                  ; bytes in a row, two pixels each
        PLO RA
CY2:    GLO R9                  ; left pixel: ((x + y) >> 2) & 15,
        SHL                     ; in the high nibble
        SHL
        ANI 0xF0
        STR R2
        INC R9
        GLO R9                  ; right pixel, low nibble
        SHR
        SHR
        ANI 0x0F
        OR
        STR R2
        OUT 2
        DEC R2
        INC R9
        DEC RA
        GLO RA
        BNZ CY2
        INC R8
        GLO R8
        XRI 120
        BNZ CY1
        LDI 0                   ; R8.0 = the phase, 0-15
        PLO R8
CY3:    GLO R8                  ; RA = HUES + 3 x phase
        SHL
        STR R2
        GLO R8
        ADD
        ADI LOW(HUES)
        PLO RA
        LDI HIGH(HUES)
        ADCI 0
        PHI RA
        LDI 0                   ; 6 x 8 = 48 bytes, 16 entries
        PHI RB
        LDI 6
        PLO RB
        SEP R4                  ; everything ready: wait for the blank
        .db HIGH(WAITVB), LOW(WAITVB)
CY4:    LDI PAL_INDEX           ; select PAL_INDEX
        STR R2
        OUT 3
        DEC R2
        LDI FIRST               ; entry 240; the selection moves on
        STR R2                  ; to PAL_DATA
        OUT 2
        DEC R2
        SEP R4
        .db HIGH(STREAM), LOW(STREAM)
CY5:    GLO R8
        ADI 1
        ANI 15
        PLO R8
        BR CY3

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
; WAITVB: wait for the start of the next vertical blank (STATUS bit 7).
; INP 3 also stores STATUS at M(R2).
WAITVB: INP 3
        SHL
        BDF WAITVB
WV2:    INP 3
        SHL
        BNF WV2
        SEP R5

; BWAIT: wait while the blitter is busy (STATUS bit 6)
BWAIT:  INP 3
        ANI BUSY
        BNZ BWAIT
        SEP R5

; L0: a 4 bpp bitmap (TYPE 0x09) at x4 (SCALE 0x22), 80 bytes a row,
; 120 rows, PAL_OFFSET 240, so pixel value v shows entry 240 + v.
SETUP:  .db L0, 16
        .db 0x09, 0x22, LOW(BITMAP), HIGH(BITMAP), BITMAP >> 16
        .db 0, 0, 80, 0, 0, 0, 0, 0, FIRST, 120, 0
        .db L1 + TYPE, 1, 0
        .db 0xFF

; Sixteen hues round the color wheel, R G B, twice over, so that any
; 16 entries in a row can be sent without wrapping
HUES:   .db 0xFF, 0x00, 0x00,  0xFF, 0x60, 0x00,  0xFF, 0xBF, 0x00,  0xDF, 0xFF, 0x00
        .db 0x80, 0xFF, 0x00,  0x20, 0xFF, 0x00,  0x00, 0xFF, 0x40,  0x00, 0xFF, 0x9F
        .db 0x00, 0xFF, 0xFF,  0x00, 0x9F, 0xFF,  0x00, 0x40, 0xFF,  0x20, 0x00, 0xFF
        .db 0x80, 0x00, 0xFF,  0xDF, 0x00, 0xFF,  0xFF, 0x00, 0xBF,  0xFF, 0x00, 0x60
        .db 0xFF, 0x00, 0x00,  0xFF, 0x60, 0x00,  0xFF, 0xBF, 0x00,  0xDF, 0xFF, 0x00
        .db 0x80, 0xFF, 0x00,  0x20, 0xFF, 0x00,  0x00, 0xFF, 0x40,  0x00, 0xFF, 0x9F
        .db 0x00, 0xFF, 0xFF,  0x00, 0x9F, 0xFF,  0x00, 0x40, 0xFF,  0x20, 0x00, 0xFF
        .db 0x80, 0x00, 0xFF,  0xDF, 0x00, 0xFF,  0xFF, 0x00, 0xBF,  0xFF, 0x00, 0x60
