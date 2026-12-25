; ex6-font1.asm (chapter 15, exercise 6): text with no tiles made at
; all. Layer 1 is a 1 bpp tile layer whose PATTERN is the font itself,
; so the top half of glyph c is tile 2c and the bottom half 2c + 1,
; for all 256 codes, lower case and code page 437 shapes included.

L1MAP   = 0x04000               ; layer 1's map, 80 x 60 entries
FONT16  = 0x3F000               ; the 8 x 16 font, 16 bytes a glyph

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
        SEP R4
        .db HIGH(CLEARL1), LOW(CLEARL1)
        LDI HIGH(LINES)
        PHI R8
        LDI LOW(LINES)
        PLO R8
        SEP R4
        .db HIGH(TEXTS1), LOW(TEXTS1)
        LDI HIGH(L1ON)
        PHI RA
        LDI LOW(L1ON)
        PLO RA
        SEP R4
        .db HIGH(WREGS), LOW(WREGS)
DONE:   IDL

; TEXTS1: TEXTS for a 1 bpp layer over the font. Tile 2c needs 9 bits
; for c of 128 and up: SHL leaves bit 8 in DF, and ADCI 0 adds it to
; the entry's high byte. Uses RA, RB, RC, RF.
TEXTS1: LDA R8
        XRI 0xFF
        BZ T19
        XRI 0xFF
        PHI RC
        LDA R8
        PLO RC
        LDA R8
        PHI RB
        GLO R8
        PLO RA
        GHI R8
        PHI RA
        LDI 0
        SEP R4
        .db HIGH(SETADDR), LOW(SETADDR)
T11:    LDA R8                  ; top halves: tile 2c
        BZ T12
        SHL
        STR R2
        OUT 2
        DEC R2
        GHI RB
        ADCI 0                  ; bit 8 of 2c
        STR R2
        OUT 2
        DEC R2
        BR T11
T12:    GLO RC
        ADI 160
        PLO RC
        GHI RC
        ADCI 0
        PHI RC
        LDI 0
        SEP R4
        .db HIGH(SETADDR), LOW(SETADDR)
T13:    LDA RA                  ; bottom halves: tile 2c + 1
        BZ TEXTS1
        SHL
        ORI 1                   ; ORI leaves DF alone
        STR R2
        OUT 2
        DEC R2
        GHI RB
        ADCI 0
        STR R2
        OUT 2
        DEC R2
        BR T13
T19:    SEP R5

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

; At 1 bpp the bank adds 2 x bank: bank 7 makes pixel 1 entry 15
; (white), bank 5 entry 11 (yellow)
LINES:  .db HIGH(L1MAP + 160 * 20 + 2 * 18), LOW(L1MAP + 160 * 20 + 2 * 18), 0x70
        .db "Lower case too: tile 2c is the top of glyph c.", 0
        .db HIGH(L1MAP + 160 * 24 + 2 * 18), LOW(L1MAP + 160 * 24 + 2 * 18), 0x50
        .db 0xB0, 0xB1, 0xB2, 0xDB, 0x20, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x20, 0xC9, 0xCD, 0xCB, 0xCD, 0xBB, 0
        .db 0xFF

SETUP:  .db CTRL, 1, 0x80       ; reset: blue backdrop, layer 0 off
        .db L1 + TYPE, 1, 0     ; and layer 1 off while its map clears
        .db 0xFF
L1ON:   .db L1, 16
        .db 0x23, 0x00          ; TYPE tile, 1 bpp, 0 transparent; x1
        .db LOW(L1MAP), HIGH(L1MAP), L1MAP >> 16
        .db LOW(FONT16 >> 8), HIGH(FONT16 >> 8) ; PATTERN: the font
        .db 160, 0
        .db 0, 0, 0, 0
        .db 0
        .db 60, 0
        .db 0xFF
