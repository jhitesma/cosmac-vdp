; tiletext.asm (chapter 15): text on layer 1 drawn with tiles made
; from the card's own 8 x 16 font. The 1802 reads glyphs 32-95 out of
; VRAM, turns each into two 4 bpp tiles (character c is tile 2c over
; tile 2c + 1), and writes four lines over floor.asm's floor.

TILES   = 0x10000
NTILES  = 5                     ; tile 0 blank, 1-4 the floor
L0MAP   = 0x08000
L1MAP   = 0x04000               ; layer 1's map, 80 x 60 entries
FONT16  = 0x3F000               ; the 8 x 16 font, 16 bytes a glyph
FIRST   = 32                    ; the glyphs taken: 32-95, the space
COUNT   = 64                    ; to the underscore
BUF     = 0x7000                ; 1 KB of RAM above the program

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
        LDI HIGH(FONT16 + 16 * FIRST) ; VDATA0 reads the font
        PHI RC
        LDI LOW(FONT16 + 16 * FIRST)
        PLO RC
        LDI (FONT16 + 16 * FIRST) >> 16
        SEP R4
        .db HIGH(SETADDR), LOW(SETADDR)
GLYPHS: LDI HIGH(BUF)           ; INP 2 puts each byte at M(R(X)),
        PHI R9                  ; so X walks the buffer
        LDI LOW(BUF)
        PLO R9
        LDI HIGH(16 * COUNT)
        PHI RB
        LDI LOW(16 * COUNT)
        PLO RB
        SEX R9
TT1:    INP 2
        INC R9
        DEC RB
        GLO RB
        BNZ TT1
        GHI RB
        BNZ TT1
        SEX R2
        LDI HIGH(TILES + 64 * FIRST) ; tile 2c is 64 c bytes on
        PHI RC
        LDI LOW(TILES + 64 * FIRST)
        PLO RC
        LDI (TILES + 64 * FIRST) >> 16
        SEP R4
        .db HIGH(SETADDR), LOW(SETADDR)
WIDEN:  LDI HIGH(BUF)
        PHI R9
        LDI LOW(BUF)
        PLO R9
        LDI HIGH(16 * COUNT)
        PHI RB
        LDI LOW(16 * COUNT)
        PLO RB
        LDI HIGH(EXPAND)
        PHI RA
TT2:    LDA R9                  ; a row of a glyph, 8 pixels
        PLO R8
        SHR                     ; the high nibble, times 2
        SHR
        SHR
        ANI 0x1E
        PLO RA
        SEX RA                  ; X at the table for 4 OUTs
        OUT 2
        OUT 2
        GLO R8                  ; the low nibble, times 2
        SHL
        ANI 0x1E
        PLO RA
        OUT 2
        OUT 2
        SEX R2
        DEC RB
        GLO RB
        BNZ TT2
        GHI RB
        BNZ TT2
        SEP R4
        .db HIGH(CLEARL1), LOW(CLEARL1)
        LDI HIGH(LINES)
        PHI R8
        LDI LOW(LINES)
        PLO R8
        SEP R4
        .db HIGH(TEXTS), LOW(TEXTS)
        LDI HIGH(L1ON)          ; and layer 1 on
        PHI RA
        LDI LOW(L1ON)
        PLO RA
        SEP R4
        .db HIGH(WREGS), LOW(WREGS)
DONE:   IDL

        .page                   ; so TEXTS's short branches reach
; TEXTS: lines of 8 x 16 text on layer 1, from a table at R8:
; [map address high, low, bank x 16, characters, 0]..., 0xFF.
; Character c is tile 2c, with tile 2c + 1 a map row below.
; Uses RA, RB, RC, RF; leaves R8 past the 0xFF.
TEXTS:  LDA R8
        XRI 0xFF
        BZ TX9
        XRI 0xFF
        PHI RC
        LDA R8
        PLO RC
        LDA R8                  ; the high byte of every entry
        PHI RB
        GLO R8                  ; RA keeps the start, for the
        PLO RA                  ; bottom halves
        GHI R8
        PHI RA
        LDI 0
        SEP R4
        .db HIGH(SETADDR), LOW(SETADDR)
TX1:    LDA R8                  ; top halves: tile 2c
        BZ TX2
        SHL
        STR R2
        OUT 2
        DEC R2
        GHI RB
        STR R2
        OUT 2
        DEC R2
        BR TX1
TX2:    GLO RC                  ; a map row, 160 bytes, down
        ADI 160
        PLO RC
        GHI RC
        ADCI 0
        PHI RC
        LDI 0
        SEP R4
        .db HIGH(SETADDR), LOW(SETADDR)
TX3:    LDA RA                  ; bottom halves: tile 2c + 1
        BZ TEXTS
        SHL
        ORI 1
        STR R2
        OUT 2
        DEC R2
        GHI RB
        STR R2
        OUT 2
        DEC R2
        BR TX3
TX9:    SEP R5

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

; Text: the map address of the line's top left (row r, column c is
; L1MAP + 160 r + 2 c), the bank times 16, the characters, 0
LINES:  .db HIGH(L1MAP + 160 * 8 + 2 * 29), LOW(L1MAP + 160 * 8 + 2 * 29), 0x00
        .db "TILES, MAPS AND LAYERS", 0
        .db HIGH(L1MAP + 160 * 24 + 2 * 24), LOW(L1MAP + 160 * 24 + 2 * 24), 0xD0
        .db "EVERY LETTER IS TWO 8 X 8 TILES", 0
        .db HIGH(L1MAP + 160 * 28 + 2 * 26), LOW(L1MAP + 160 * 28 + 2 * 26), 0xB0
        .db "CUT FROM THE CARD'S OWN FONT", 0
        .db HIGH(L1MAP + 160 * 48 + 2 * 28), LOW(L1MAP + 160 * 48 + 2 * 28), 0xF0
        .db "GLYPHS 32 TO 95: 128 TILES", 0
        .db 0xFF

        .page
; A nibble of font (4 pixels, 1 bpp) as two bytes of 4 bpp: a set bit
; becomes pixel value 15, which is entry 16 b + 15 in bank b
EXPAND: .db 0x00, 0x00, 0x00, 0x0F, 0x00, 0xF0, 0x00, 0xFF ; nibbles 0-3
        .db 0x0F, 0x00, 0x0F, 0x0F, 0x0F, 0xF0, 0x0F, 0xFF ; nibbles 4-7
        .db 0xF0, 0x00, 0xF0, 0x0F, 0xF0, 0xF0, 0xF0, 0xFF ; nibbles 8-B
        .db 0xFF, 0x00, 0xFF, 0x0F, 0xFF, 0xF0, 0xFF, 0xFF ; nibbles C-F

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
