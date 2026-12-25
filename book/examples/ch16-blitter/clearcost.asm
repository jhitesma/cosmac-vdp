; clearcost.asm (chapter 16): the same 80 x 60 tile map, 9,600 bytes,
; cleared two ways. First STREAM writes it with bricks from a row
; built in RAM, which you can watch come down the screen; press IN
; and one blitter fill makes it floor again; IN once more, bricks.

MAP     = 0x04000               ; layer 1's map: 80 x 60 entries, 160 bytes a row
LIBRARY = 0x09000               ; the metacells: 8 bytes each
TILES   = 0x10000               ; the tile patterns: 32 bytes each
FLOOR   = 0                     ; the metacell types
WALL    = 1
GEM     = 2
CURSOR  = 3
ROW     = 0x7000                ; 160 bytes: one map row of bricks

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

MAIN:   SEP R4
        .db HIGH(INIT), LOW(INIT)
        LDI HIGH(ROW)           ; the row: 80 entries of tile 1
        PHI RA
        LDI LOW(ROW)
        PLO RA
CC1:    LDI 0x01
        STR RA
        INC RA
        LDI 0x00
        STR RA
        INC RA
        GLO RA
        XRI LOW(ROW + 160)
        BNZ CC1
CC2:    SEP R4
        .db HIGH(WAITVB), LOW(WAITVB)
SCLEAR: LDI LOW(MAP)            ; the clear by STREAM
        PLO RC
        LDI HIGH(MAP)
        PHI RC
        LDI MAP >> 16
        SEP R4
        .db HIGH(SETADDR), LOW(SETADDR)
        LDI 60                  ; sixty rows; ADDR0 runs on
        PLO R7
CC3:    LDI HIGH(ROW)
        PHI RA
        LDI LOW(ROW)
        PLO RA
        LDI 160 / 8
        PLO RB
        SEP R4
        .db HIGH(STREAM), LOW(STREAM)
        DEC R7
        GLO R7
        BNZ CC3
SDONE:  SEP R4
        .db HIGH(WAITIN), LOW(WAITIN)
        SEP R4
        .db HIGH(WAITVB), LOW(WAITVB)
FCLEAR: LDI HIGH(FILL)          ; the clear by the blitter
        PHI RA
        LDI LOW(FILL)
        PLO RA
        SEP R4
        .db HIGH(WREGS), LOW(WREGS)
FDONE:  SEP R4
        .db HIGH(WAITIN), LOW(WAITIN)
        BR CC2

; WAITIN: wait for IN to be pressed and let go.
WAITIN: BN4 WAITIN
WI1:    B4 WI1
        SEP R5

; INIT: the tiles at TILES, the metacell library at LIBRARY, layer 1 a
; 4 bpp tile map at MAP, the map filled with floor by the blitter,
; which is left set up for metacells. Uses RA, RB, RC.
INIT:   LDI LOW(TILES)
        PLO RC
        LDI HIGH(TILES)
        PHI RC
        LDI TILES >> 16
        SEP R4
        .db HIGH(SETADDR), LOW(SETADDR)
        LDI HIGH(TILED)
        PHI RA
        LDI LOW(TILED)
        PLO RA
        LDI 0
        PHI RB
        LDI 4 * 32 / 8          ; four tiles
        PLO RB
        SEP R4
        .db HIGH(STREAM), LOW(STREAM)
        LDI LOW(LIBRARY)
        PLO RC
        LDI HIGH(LIBRARY)
        PHI RC
        LDI LIBRARY >> 16
        SEP R4
        .db HIGH(SETADDR), LOW(SETADDR)
        LDI HIGH(METAD)
        PHI RA
        LDI LOW(METAD)
        PLO RA
        LDI 4 * 8 / 8           ; four metacells (RB.1 is
        PLO RB                  ; 0 after STREAM)
        SEP R4
        .db HIGH(STREAM), LOW(STREAM)
        LDI HIGH(INITREGS)
        PHI RA
        LDI LOW(INITREGS)
        PLO RA
        SEP R4
        .db HIGH(WREGS), LOW(WREGS)
        SEP R4                  ; the fill must end before BLT_W
        .db HIGH(BWAIT), LOW(BWAIT)
        INC RA                  ; and BLT_H change: METAREGS
        SEP R4
        .db HIGH(WREGS), LOW(WREGS)
        SEP R5

        .page                   ; the shared routines, in one page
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

; The fill: the destination, W and H, then BLT_VALUE and BLT_OP. The
; strides are as INIT left them.
FILL:   .db BLT_DST, 7, LOW(MAP), HIGH(MAP), MAP >> 16, 160, 0, 60, 0
        .db BLT_VALUE, 2, FLOOR, 0
        .db 0xFF

; The four tiles, 4 bpp: each hex digit is a pixel, a palette index
; in bank 0 (the 16 basic colors). Tile 0 is the floor, so a map of
; zeros is a floor.
TILED:  .db 0x00, 0x00, 0x00, 0x00 ; 0 floor: black, a grey dot
        .db 0x00, 0x00, 0x00, 0x00
        .db 0x00, 0x00, 0x00, 0x00
        .db 0x00, 0x08, 0x00, 0x00
        .db 0x00, 0x00, 0x00, 0x00
        .db 0x00, 0x00, 0x00, 0x00
        .db 0x00, 0x00, 0x00, 0x00
        .db 0x00, 0x00, 0x00, 0x00
        .db 0x88, 0x88, 0x88, 0x88 ; 1 brick: red, grey mortar
        .db 0x11, 0x18, 0x11, 0x11
        .db 0x11, 0x18, 0x11, 0x11
        .db 0x11, 0x18, 0x11, 0x11
        .db 0x88, 0x88, 0x88, 0x88
        .db 0x11, 0x11, 0x11, 0x18
        .db 0x11, 0x11, 0x11, 0x18
        .db 0x11, 0x11, 0x11, 0x18
        .db 0x00, 0x00, 0x00, 0x06 ; 2 a quarter of a gem
        .db 0x00, 0x00, 0x00, 0x6F
        .db 0x00, 0x00, 0x06, 0xFE
        .db 0x00, 0x00, 0x6F, 0xEE
        .db 0x00, 0x06, 0xFE, 0xEE
        .db 0x00, 0x6F, 0xEE, 0xEE
        .db 0x06, 0xFE, 0xEE, 0xEE
        .db 0x6F, 0xEE, 0xEE, 0xEE
        .db 0xBB, 0xBB, 0xB0, 0x00 ; 3 a corner of the cursor
        .db 0xBB, 0xBB, 0xB0, 0x00
        .db 0xBB, 0x00, 0x00, 0x00
        .db 0xBB, 0x00, 0x00, 0x00
        .db 0xBB, 0x00, 0x00, 0x00
        .db 0x00, 0x00, 0x00, 0x00
        .db 0x00, 0x00, 0x00, 0x00
        .db 0x00, 0x00, 0x00, 0x00

; The metacell library: four map entries a cell (top left, top right,
; bottom left, bottom right), little-endian. 0x0400 flips a tile
; left to right, 0x0800 top to bottom.
METAD:  .db 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 ; floor
        .db 0x01, 0x00, 0x01, 0x00, 0x01, 0x00, 0x01, 0x00 ; wall
        .db 0x02, 0x00, 0x02, 0x04, 0x02, 0x08, 0x02, 0x0C ; gem
        .db 0x03, 0x00, 0x03, 0x04, 0x03, 0x08, 0x03, 0x0C ; cursor

; DRAWC's blit: select BLT_SRC, the source, the destination, select
; BLT_OP, 1 (copy). DRAWC fills in the bytes that change.
BLK:    .db BLT_SRC, 0, HIGH(LIBRARY), LIBRARY >> 16, 0, 0, MAP >> 16, BLT_OP, 1

INITREGS:

        .db BACKDROP, 1, 0      ; black
        .db L1, 16, 0x0B, 0     ; layer 1: tiles, 4 bpp, x1
        .db LOW(MAP), HIGH(MAP), MAP >> 16 ; BASE
        .db LOW(TILES >> 8), HIGH(TILES >> 8) ; PATTERN
        .db 160, 0, 0, 0, 0, 0, 0, 60, 0 ; STRIDE, scroll, offset, ROWS
        .db BLT_DST, 13, LOW(MAP), HIGH(MAP), MAP >> 16 ; fill the map:
        .db 160, 0, 60, 0, 4, 0, 160, 0 ; W, H, the two strides
        .db FLOOR, 0            ; BLT_VALUE; BLT_OP 0, go
        .db 0xFF
METAREGS:

        .db BLT_W, 4, 4, 0, 2, 0 ; a metacell: 4 bytes, 2 rows
        .db 0xFF
