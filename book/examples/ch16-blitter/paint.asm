; paint.asm (chapter 16): paint a 40 x 30 field of cells. 9 4 6 1
; move the cursor a cell (5 moves the same way again); C D E F choose
; floor, wall, gem or the cursor's own shape; IN paints the cell. The
; cursor blinks with the cell under it. The field is kept twice: as
; the map the card shows, and as a grid in RAM, a byte a cell, 64 to
; a row. The display shows the chosen type and the type under the
; cursor, both read from the grid.

MAP     = 0x04000               ; layer 1's map: 80 x 60 entries, 160 bytes a row
LIBRARY = 0x09000               ; the metacells: 8 bytes each
TILES   = 0x10000               ; the tile patterns: 32 bytes each
FLOOR   = 0                     ; the metacell types
WALL    = 1
GEM     = 2
CURSOR  = 3
GRID    = 0x7000                ; cell (r, c) at GRID + 64 r + c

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

; R8: the cursor (row in R8.1, column in R8.0). R9.0: the type to
; paint. R9.1: the last key that moved the cursor. RB.0: frames
; since the cursor was drawn. RB.1: 1 while IN is held.
MAIN:   SEP R4
        .db HIGH(INIT), LOW(INIT)
        SEP R4
        .db HIGH(FIELD), LOW(FIELD)
        LDI 15
        PHI R8
        LDI 20
        PLO R8
        LDI WALL
        PLO R9
        LDI 0                   ; no move yet: key 0 does not move
        PHI R9
        PHI RB
        SEP R4
        .db HIGH(CURON), LOW(CURON)
PA1:    SEP R4
        .db HIGH(WAITVB), LOW(WAITVB)
        SEP R4
        .db HIGH(KEYED), LOW(KEYED)
        BZ PA5
        SMI 1                   ; the key, 0-15
        PLO RA
        SMI 12                  ; C-F choose the type
        BNF PA2
        PLO R9
        BR PA5
PA2:    GLO RA
        XRI 5
        BNZ PA3
        GHI R9                  ; 5: the last move again
        PLO RA
PA3:    GLO RA                  ; RC = MOVES + 2 x key
        SHL
        ADI LOW(MOVES)
        PLO RC
        LDI HIGH(MOVES)
        ADCI 0
        PHI RC
        LDA RC                  ; the row's step, 0x80 for no move
        XRI 0x80
        BZ PA5
        XRI 0x80
        STR R2
        GHI R8
        ADD
        PHI R7                  ; R7 = the new place
        SMI 30                  ; rows 0-29 (0xFF is past 29 too)
        BDF PA5
        LDN RC
        STR R2
        GLO R8
        ADD
        PLO R7
        SMI 40                  ; columns 0-39
        BDF PA5
        GLO RA                  ; a move: remember its key for 5
        PHI R9
        GHI R7                  ; RA = the new place
        PHI RA
        GLO R7
        PLO RA
        GHI R8                  ; the old cell back, as the grid has it
        PHI R7
        GLO R8
        PLO R7
        SEP R4
        .db HIGH(GCELL), LOW(GCELL)
        SEP R4
        .db HIGH(DRAWC), LOW(DRAWC)
        GHI RA                  ; and the cursor at the new place
        PHI R8
        GLO RA
        PLO R8
        SEP R4
        .db HIGH(CURON), LOW(CURON)
PA5:    B4 PA6                  ; IN: paint, once a press
        LDI 0
        PHI RB
        BR PA7
PA6:    GHI RB
        BNZ PA7
        LDI 1
        PHI RB
        GHI R8
        PHI R7
        GLO R8
        PLO R7
        GLO R9
        SEP R4
        .db HIGH(SETC), LOW(SETC)
        LDI 16                  ; the cell shows for 16 frames
        PLO RB
PA7:    INC RB                  ; the blink: 16 frames the cursor,
        GHI R8                  ; 16 the cell under it
        PHI R7
        GLO R8
        PLO R7
        GLO RB
        XRI 16
        BNZ PA8
        SEP R4
        .db HIGH(GCELL), LOW(GCELL)
        SEP R4
        .db HIGH(DRAWC), LOW(DRAWC)
        BR PA9
PA8:    GLO RB
        XRI 32
        BNZ PA9
        SEP R4
        .db HIGH(CURON), LOW(CURON)
PA9:    SEP R4                  ; the display: the type to paint,
        .db HIGH(GCELL), LOW(GCELL)
        STR R2                  ; then the type under the cursor
        GLO R9
        SHL
        SHL
        SHL
        SHL
        OR
        STR R2
        OUT 4
        DEC R2
        BR PA1

; CURON: the cursor at R8, and the blink's count back to 0. Uses R7.
CURON:  GHI R8
        PHI R7
        GLO R8
        PLO R7
        LDI CURSOR
        SEP R4
        .db HIGH(DRAWC), LOW(DRAWC)
        LDI 0
        PLO RB
        SEP R5

; SETC: make cell R7 type D, in the grid and on the screen. Every
; change to the field goes through here, so the two cannot disagree.
; Uses RC.
SETC:   STXD                    ; keep the type
        SEP R4
        .db HIGH(GCELL), LOW(GCELL)
        IRX
        LDX
        STR RC                  ; into the grid
        SEP R4                  ; and onto the map
        .db HIGH(DRAWC), LOW(DRAWC)
        SEP R5

; GCELL: RC = GRID + 64 x row + column for the cell R7 (row R7.1,
; column R7.0), and D = the byte there.
GCELL:  GHI R7                  ; high byte: HIGH(GRID) + row / 4
        SHR
        SHR
        ADI HIGH(GRID)
        PHI RC
        GHI R7                  ; low byte: 64 x (row mod 4) + column
        SHL
        SHL
        SHL
        SHL
        SHL
        SHL
        STR R2
        GLO R7
        OR
        PLO RC
        LDN RC
        SEP R5

; FIELD: every cell of the grid floor, as the map is after INIT, then
; a wall round the edge through SETC. Uses R7, RC.
FIELD:  LDI HIGH(GRID)          ; 32 rows of 64 bytes: 0x7000-0x77FF
        PHI RC
        LDI LOW(GRID)
        PLO RC
FI1:    LDI FLOOR
        STR RC
        INC RC
        GHI RC
        XRI HIGH(GRID + 32 * 64)
        BNZ FI1
        LDI 0                   ; rows 0 and 29, every column
        PLO R7
FI2:    LDI 0
        PHI R7
        LDI WALL
        SEP R4
        .db HIGH(SETC), LOW(SETC)
        LDI 29
        PHI R7
        LDI WALL
        SEP R4
        .db HIGH(SETC), LOW(SETC)
        INC R7
        GLO R7
        XRI 40
        BNZ FI2
        LDI 1                   ; columns 0 and 39, rows 1-28
        PHI R7
FI3:    LDI 0
        PLO R7
        LDI WALL
        SEP R4
        .db HIGH(SETC), LOW(SETC)
        LDI 39
        PLO R7
        LDI WALL
        SEP R4
        .db HIGH(SETC), LOW(SETC)
        GHI R7
        ADI 1
        PHI R7
        XRI 29
        BNZ FI3
        SEP R5

        .page                   ; so no short branch crosses one
; DRAWC: draw the metacell of type D (0-31) at cell row R7.1 (0-29),
; column R7.0 (0-39). One blit, LIBRARY + 8 x type to MAP + 320 x row
; + 4 x column, sent as the nine bytes at BLK. Uses RE, RF.
DRAWC:  PLO RE                  ; the type
        LDI HIGH(BLK + 1)
        PHI RF
        LDI LOW(BLK + 1)
        PLO RF
        GLO RE                  ; the source's low byte: 8 x type
        SHL
        SHL
        SHL
        STR RF
        INC RF
        INC RF
        INC RF                  ; RF at the destination's low byte
        GHI R7                  ; middle byte, before any carry:
        SHR                     ; HIGH(MAP) + row + row / 4
        SHR
        STR R2
        GHI R7
        ADD
        ADI HIGH(MAP)
        PLO RE
        GHI R7                  ; low byte: 64 x (row mod 4)
        SHL
        SHL
        SHL
        SHL
        SHL
        SHL
        STR R2
        GLO R7                  ; + 4 x column
        SHL
        SHL
        ADD                     ; DF = the carry into the middle byte
        STR RF
        INC RF
        GLO RE
        ADCI 0
        STR RF
DC1:    INP 3                   ; a write while BUSY would be lost
        ANI BUSY
        BNZ DC1
        LDI HIGH(BLK)
        PHI RF
        LDI LOW(BLK)
        PLO RF
        SEX RF
        OUT 3                   ; select BLT_SRC
        OUT 2
        OUT 2
        OUT 2
        OUT 2                   ; on into BLT_DST
        OUT 2
        OUT 2
        OUT 3                   ; select BLT_OP
        OUT 2                   ; 1, copy: this write starts it
        SEX R2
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

; KEYED: did the keypad byte change? D = the last key + 1 if it did,
; else 0. INP 4 also stores the byte at M(R2). Uses RE, RF.
KEYED:  INP 4
        PLO RE
        LDI HIGH(KEYB)
        PHI RF
        LDI LOW(KEYB)
        PLO RF
        LDN RF                  ; the byte last seen
        STR R2
        GLO RE
        STR RF                  ; remember the new one
        XOR
        BZ KD9
        GLO RE
        ANI 0x0F
        ADI 1
KD9:    SEP R5
KEYB:   .db 0

; The row and column steps for each key: 9 up, 4 left, 6 right, 1
; down; 0x80 for the keys that do not move the cursor.
MOVES:  .db 0x80, 0, 1, 0, 0x80, 0, 0x80, 0 ; 0 1 2 3
        .db 0, 0xFF, 0x80, 0, 0, 1, 0x80, 0 ; 4 5 6 7
        .db 0x80, 0, 0xFF, 0, 0x80, 0, 0x80, 0 ; 8 9 A B
        .db 0x80, 0, 0x80, 0, 0x80, 0, 0x80, 0 ; C D E F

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
