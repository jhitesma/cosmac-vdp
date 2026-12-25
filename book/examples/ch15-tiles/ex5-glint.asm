; ex5-glint.asm (chapter 15, exercise 5): floor.asm's floor, with the
; inside of every stone glinting. Every 16 frames tile 4's 32 bytes
; are rewritten from one of two patterns; the map never changes, and
; every stone on the screen changes at once.

TILES   = 0x10000               ; tile patterns, 32 bytes each
NTILES  = 5                     ; tile 0 blank, 1-4 the floor
L0MAP   = 0x08000               ; layer 0's map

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

MAIN:   LDI HIGH(SETUP)         ; the registers first: the reset
        PHI RA                  ; also restores the palette
        LDI LOW(SETUP)
        PLO RA
        SEP R4
        .db HIGH(WREGS), LOW(WREGS)
        LDI HIGH(TILES)         ; the tiles into VRAM
        PHI RC
        LDI LOW(TILES)
        PLO RC
        LDI TILES >> 16
        SEP R4
        .db HIGH(SETADDR), LOW(SETADDR)
        LDI HIGH(FLOORT)
        PHI RA
        LDI LOW(FLOORT)
        PLO RA
        LDI 0
        PHI RB
        LDI NTILES * 32 / 8     ; 32 bytes a tile
        PLO RB
        SEP R4
        .db HIGH(STREAM), LOW(STREAM)
        LDI HIGH(L0MAP)         ; the map
        PHI RC
        LDI LOW(L0MAP)
        PLO RC
        LDI L0MAP >> 16
        SEP R4
        .db HIGH(SETADDR), LOW(SETADDR)
        LDI HIGH(FLOORM)
        PHI RA
        LDI LOW(FLOORM)
        PLO RA
        LDI 0
        PHI RB
        LDI 128 / 8
        PLO RB
        SEP R4
        .db HIGH(STREAM), LOW(STREAM)
        LDI 0                   ; R7.0 counts frames
        PLO R7
GL1:    SEP R4
        .db HIGH(WAITVB), LOW(WAITVB)
        INC R7
        GLO R7
        ANI 15
        BNZ GL1
        LDI HIGH(TILES + 4 * 32) ; tile 4
        PHI RC
        LDI LOW(TILES + 4 * 32)
        PLO RC
        LDI (TILES + 4 * 32) >> 16
        SEP R4
        .db HIGH(SETADDR), LOW(SETADDR)
        LDI HIGH(FLOORT + 4 * 32) ; bit 4 of the count picks
        PHI RA                  ; the pattern
        LDI LOW(FLOORT + 4 * 32)
        PLO RA
        GLO R7
        ANI 16
        BZ GL2
        LDI HIGH(GLINT)
        PHI RA
        LDI LOW(GLINT)
        PLO RA
GL2:    LDI 0
        PHI RB
        LDI 32 / 8
        PLO RB
        SEP R4
        .db HIGH(STREAM), LOW(STREAM)
        BR GL1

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

; Tile patterns, 4 bpp: a row is 4 bytes and each hex digit is a pixel
FLOORT: .db 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 ; tile 0: blank
        .db 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
        .db 0x00, 0x00, 0x00, 0x00 ; tile 1: a stone's corner
        .db 0x0A, 0xAA, 0xAA, 0xAA
        .db 0x0A, 0x66, 0x66, 0x66
        .db 0x0A, 0x65, 0x55, 0x55
        .db 0x0A, 0x65, 0x44, 0x44
        .db 0x0A, 0x65, 0x44, 0x44
        .db 0x0A, 0x65, 0x44, 0x44
        .db 0x0A, 0x65, 0x44, 0x44
        .db 0x00, 0x00, 0x00, 0x00 ; tile 2: its top edge
        .db 0xAA, 0xAA, 0xAA, 0xAA
        .db 0x66, 0x66, 0x66, 0x66
        .db 0x55, 0x55, 0x55, 0x55
        .db 0x44, 0x44, 0x44, 0x44
        .db 0x44, 0x44, 0x44, 0x44
        .db 0x44, 0x44, 0x44, 0x44
        .db 0x44, 0x44, 0x44, 0x44
        .db 0x0A, 0x65, 0x44, 0x44 ; tile 3: its left edge
        .db 0x0A, 0x65, 0x44, 0x44
        .db 0x0A, 0x65, 0x44, 0x44
        .db 0x0A, 0x65, 0x44, 0x44
        .db 0x0A, 0x65, 0x44, 0x44
        .db 0x0A, 0x65, 0x44, 0x44
        .db 0x0A, 0x65, 0x44, 0x44
        .db 0x0A, 0x65, 0x44, 0x44
        .db 0x44, 0x44, 0x44, 0x44 ; tile 4: inside
        .db 0x44, 0x34, 0x44, 0x44
        .db 0x44, 0x44, 0x44, 0x54
        .db 0x45, 0x44, 0x44, 0x44
        .db 0x44, 0x44, 0x34, 0x44
        .db 0x44, 0x44, 0x44, 0x44
        .db 0x34, 0x44, 0x45, 0x44
        .db 0x44, 0x44, 0x44, 0x43
GLINT:  .db 0x44, 0x44, 0x44, 0x44 ; tile 4 again, its specks moved
        .db 0x44, 0x44, 0x4C, 0x44 ; and two of them lit
        .db 0x45, 0x44, 0x44, 0x44
        .db 0x44, 0x44, 0x44, 0x34
        .db 0x44, 0x34, 0x44, 0x44
        .db 0x44, 0x44, 0x44, 0x45
        .db 0x44, 0x4C, 0x44, 0x44
        .db 0x43, 0x44, 0x44, 0x44
; The map, 8 x 8 entries of 2 bytes, low byte first: the tile, then
; 0x04 for a horizontal flip, 0x08 vertical, 0x0C both. Rows 4-7 are
; rows 0-3 moved two columns, so the stones are laid like bricks.
FLOORM: .db 0x01, 0x00, 0x02, 0x00, 0x02, 0x00, 0x01, 0x04, 0x01, 0x00, 0x02, 0x00, 0x02, 0x00, 0x01, 0x04
        .db 0x03, 0x00, 0x04, 0x00, 0x04, 0x00, 0x03, 0x04, 0x03, 0x00, 0x04, 0x00, 0x04, 0x00, 0x03, 0x04
        .db 0x03, 0x00, 0x04, 0x00, 0x04, 0x00, 0x03, 0x04, 0x03, 0x00, 0x04, 0x00, 0x04, 0x00, 0x03, 0x04
        .db 0x01, 0x08, 0x02, 0x08, 0x02, 0x08, 0x01, 0x0C, 0x01, 0x08, 0x02, 0x08, 0x02, 0x08, 0x01, 0x0C
        .db 0x02, 0x00, 0x01, 0x04, 0x01, 0x00, 0x02, 0x00, 0x02, 0x00, 0x01, 0x04, 0x01, 0x00, 0x02, 0x00
        .db 0x04, 0x00, 0x03, 0x04, 0x03, 0x00, 0x04, 0x00, 0x04, 0x00, 0x03, 0x04, 0x03, 0x00, 0x04, 0x00
        .db 0x04, 0x00, 0x03, 0x04, 0x03, 0x00, 0x04, 0x00, 0x04, 0x00, 0x03, 0x04, 0x03, 0x00, 0x04, 0x00
        .db 0x02, 0x08, 0x01, 0x0C, 0x01, 0x08, 0x02, 0x08, 0x02, 0x08, 0x01, 0x0C, 0x01, 0x08, 0x02, 0x08

SETUP:  .db CTRL, 1, 0x80       ; reset the card's registers
        .db L0, 16              ; layer 0, all 16 registers:
        .db 0x0B, 0x00          ; TYPE tile, 4 bpp; SCALE x1
        .db LOW(L0MAP), HIGH(L0MAP), L0MAP >> 16 ; BASE: the map
        .db LOW(TILES >> 8), HIGH(TILES >> 8) ; PATTERN: address bits 8-23
        .db 16, 0               ; STRIDE: 8 entries a row
        .db 0, 0, 0, 0          ; SCROLL_X, SCROLL_Y
        .db 232                 ; PAL_OFFSET: the grey ramp
        .db 8, 0                ; ROWS: 8, then the map repeats
        .db L1 + TYPE, 1, 0     ; layer 1, the text screen, off
        .db 0xFF
