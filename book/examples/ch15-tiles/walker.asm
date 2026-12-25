; walker.asm (chapter 15): a figure of 2 x 2 tiles on layer 1, an
; 80 x 60 map with color 0 transparent, over floor.asm's floor on
; layer 0. 9 4 6 1 move it a tile; 5 takes the last step again, since
; a third press of one key is invisible. 4 and 6 also turn it to face
; left or right, by flipping its tiles.

TILES   = 0x10000
NTILES  = 9                     ; 0 blank, 1-4 floor, 5-8 figure
L0MAP   = 0x08000
L1MAP   = 0x04000               ; layer 1's map, 80 x 60 entries
START_R = 28                    ; where the figure's top left tile
START_C = 38                    ; starts, row and column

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
        LDI START_R             ; R7.1 = row, R7.0 = column
        PHI R7
        LDI START_C
        PLO R7
        LDI HIGH(L1MAP + 160 * START_R + 2 * START_C) ; R8 = the
        PHI R8                  ; map address of its entry
        LDI LOW(L1MAP + 160 * START_R + 2 * START_C)
        PLO R8
        LDI 0                   ; R9.0 = 0: facing right
        PLO R9
        LDI 7                   ; R9.1 = the last step's key + 1
        PHI R9
WK1:    SEP R4
        .db HIGH(DRAW), LOW(DRAW)
WK2:    SEP R4
        .db HIGH(KEYED), LOW(KEYED)
        BZ WK2
        XRI 6                   ; 5 (+ 1): the last step again
        BZ WK3
        XRI 6
        PHI R9
WK3:    SEP R4
        .db HIGH(ERASE), LOW(ERASE)
        GHI R9
        XRI 10                  ; 9: up a row
        BNZ WK4
        GHI R7
        BZ WK1
        SMI 1
        PHI R7
        GLO R8
        SMI 160
        PLO R8
        GHI R8
        SMBI 0
        PHI R8
        BR WK1
WK4:    GHI R9
        XRI 2                   ; 1: down a row
        BNZ WK5
        GHI R7
        XRI 58
        BZ WK1
        GHI R7
        ADI 1
        PHI R7
        GLO R8
        ADI 160
        PLO R8
        GHI R8
        ADCI 0
        PHI R8
        BR WK1
WK5:    GHI R9
        XRI 5                   ; 4: face left, a column left
        BNZ WK6
        LDI 1
        PLO R9
        GLO R7                  ; at column 0 it only turns
        BZ WK1
        DEC R7
        DEC R8
        DEC R8
        BR WK1
WK6:    GHI R9
        XRI 7                   ; 6: face right, a column right
        BNZ WK1
        PLO R9                  ; D is 0 here
        GLO R7
        XRI 78
        BZ WK1
        INC R7
        INC R8
        INC R8
        BR WK1

; DRAW: the figure at map address R8, facing R9.0 (0 right, 1 left).
; ERASE: blank tiles there. Both use RA, RC, RF.
DRAW:   LDI HIGH(FACER)
        PHI RA
        LDI LOW(FACER)
        PLO RA
        GLO R9
        BZ FIGURE
        LDI HIGH(FACEL)
        PHI RA
        LDI LOW(FACEL)
        PLO RA
        BR FIGURE
ERASE:  LDI HIGH(BLANK)
        PHI RA
        LDI LOW(BLANK)
        PLO RA
; FIGURE: 2 x 2 map entries from RA (8 bytes) at R8 and a row below
FIGURE: GLO R8
        PLO RC
        GHI R8
        PHI RC
        LDI 0
        SEP R4
        .db HIGH(SETADDR), LOW(SETADDR)
        SEX RA                  ; the top two entries
        OUT 2
        OUT 2
        OUT 2
        OUT 2
        SEX R2
        GLO RC                  ; 160 bytes on: the next map row
        ADI 160
        PLO RC
        GHI RC
        ADCI 0
        PHI RC
        LDI 0
        SEP R4
        .db HIGH(SETADDR), LOW(SETADDR)
        SEX RA                  ; the bottom two
        OUT 2
        OUT 2
        OUT 2
        OUT 2
        SEX R2
        SEP R5

; INIT: the registers (layer 1 off), tiles, floor map, the figure's
; palette bank, layer 1's map cleared, and then layer 1 on
INIT:   LDI HIGH(SETUP)         ; the registers first: the reset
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
        LDI PAL_INDEX           ; bank 1: the figure's colors
        STR R2
        OUT 3
        DEC R2
        LDI 16
        STR R2
        OUT 2                   ; on to PAL_DATA
        DEC R2
        LDI HIGH(FIGPAL)
        PHI RA
        LDI LOW(FIGPAL)
        PLO RA
        LDI 0
        PHI RB
        LDI 48 / 8
        PLO RB
        SEP R4
        .db HIGH(STREAM), LOW(STREAM)
        SEP R4
        .db HIGH(CLEARL1), LOW(CLEARL1)
        LDI HIGH(L1ON)
        PHI RA
        LDI LOW(L1ON)
        PLO RA
        SEP R4
        .db HIGH(WREGS), LOW(WREGS)
        SEP R5

; CLEARL1: layer 1's map, 80 x 60 entries at L1MAP, all 0 (tile 0,
; blank, bank 0): 9,600 bytes by OUT 2. Uses RB, RC, RF.
CLEARL1:
        LDI HIGH(L1MAP)
        PHI RC
        LDI LOW(L1MAP)
        PLO RC
        LDI L1MAP >> 16
        SEP R4
        .db HIGH(SETADDR), LOW(SETADDR)
        LDI HIGH(2400)          ; 2,400 turns of four bytes
        PHI RB
        LDI LOW(2400)
        PLO RB
        LDI 0
        STR R2
CL1:    OUT 2
        DEC R2
        OUT 2
        DEC R2
        OUT 2
        DEC R2
        OUT 2
        DEC R2
        DEC RB
        GLO RB
        BNZ CL1
        GHI RB
        BNZ CL1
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
; tiles 5-8: the figure facing right, as tiles.py prints them
        .db 0x00, 0x00, 0x00, 0x11 ; tile 5
        .db 0x00, 0x00, 0x01, 0x22
        .db 0x00, 0x00, 0x01, 0x88
        .db 0x00, 0x01, 0x11, 0x11
        .db 0x00, 0x00, 0x01, 0x33
        .db 0x00, 0x00, 0x01, 0x33
        .db 0x00, 0x00, 0x00, 0x13
        .db 0x00, 0x00, 0x01, 0x15
        .db 0x11, 0x10, 0x00, 0x00 ; tile 6
        .db 0x22, 0x21, 0x00, 0x00
        .db 0x88, 0x81, 0x00, 0x00
        .db 0x11, 0x11, 0x11, 0x00
        .db 0x33, 0x11, 0x30, 0x00
        .db 0x33, 0x33, 0x10, 0x00
        .db 0x33, 0x10, 0x00, 0x00
        .db 0x55, 0x51, 0x10, 0x00
        .db 0x00, 0x00, 0x15, 0x55 ; tile 7
        .db 0x00, 0x01, 0x35, 0x15
        .db 0x00, 0x01, 0x31, 0x55
        .db 0x00, 0x00, 0x11, 0x66
        .db 0x00, 0x00, 0x01, 0x66
        .db 0x00, 0x00, 0x01, 0x66
        .db 0x00, 0x00, 0x17, 0x77
        .db 0x00, 0x00, 0x11, 0x11
        .db 0x55, 0x55, 0x51, 0x00 ; tile 8
        .db 0x55, 0x51, 0x53, 0x10
        .db 0x55, 0x55, 0x13, 0x10
        .db 0x66, 0x66, 0x11, 0x00
        .db 0x61, 0x66, 0x10, 0x00
        .db 0x10, 0x16, 0x61, 0x00
        .db 0x71, 0x01, 0x77, 0x71
        .db 0x10, 0x01, 0x11, 0x11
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

; The figure as map entries: top left, top right, bottom left, bottom
; right, in bank 1 (0x10). Facing left, each tile is flipped (0x04)
; and the two columns are swapped.
FACER:  .db 0x05, 0x10, 0x06, 0x10, 0x07, 0x10, 0x08, 0x10
FACEL:  .db 0x06, 0x14, 0x05, 0x14, 0x08, 0x14, 0x07, 0x14
BLANK:  .db 0, 0, 0, 0, 0, 0, 0, 0

; Bank 1, entries 16-31, R G B: 0 is transparent and never shows,
; then outline, hat, skin, (unused), shirt, trousers, boots, hat band
FIGPAL: .db 0x00, 0x00, 0x00, 0x14, 0x10, 0x18, 0x8A, 0x5A, 0x2B, 0xF0, 0xC0, 0x90
        .db 0x00, 0x00, 0x00, 0xC0, 0x30, 0x30, 0x30, 0x50, 0xB0, 0x50, 0x30, 0x18
        .db 0xF0, 0xD0, 0x40, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
        .db 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00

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
L1ON:   .db L1, 16              ; layer 1, over the floor:
        .db 0x2B, 0x00          ; TYPE tile, 4 bpp, 0 transparent; x1
        .db LOW(L1MAP), HIGH(L1MAP), L1MAP >> 16
        .db LOW(TILES >> 8), HIGH(TILES >> 8) ; the same tiles
        .db 160, 0              ; STRIDE: 80 entries a row
        .db 0, 0, 0, 0
        .db 0                   ; PAL_OFFSET
        .db 60, 0               ; ROWS
        .db 0xFF
