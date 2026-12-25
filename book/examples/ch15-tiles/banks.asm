; banks.asm (chapter 15): one ball tile, 300 times, at x4 on layer 0,
; in diagonal stripes of the 16 palette banks. Press key k and bank k
; takes the hue seven on from its last, of 16: every ball in that
; bank changes color, and no map entry or tile is rewritten.

TILES   = 0x10000
L0MAP   = 0x08000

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
        LDI HIGH(TILES)         ; the two tiles
        PHI RC
        LDI LOW(TILES)
        PLO RC
        LDI TILES >> 16
        SEP R4
        .db HIGH(SETADDR), LOW(SETADDR)
        LDI HIGH(BALLT)
        PHI RA
        LDI LOW(BALLT)
        PLO RA
        LDI 0
        PHI RB
        LDI 64 / 8
        PLO RB
        SEP R4
        .db HIGH(STREAM), LOW(STREAM)
        LDI HIGH(L0MAP)         ; the map: 15 rows of 20
        PHI RC
        LDI LOW(L0MAP)
        PLO RC
        LDI L0MAP >> 16
        SEP R4
        .db HIGH(SETADDR), LOW(SETADDR)
        LDI 0                   ; R8.0 = the row
        PLO R8
BK1:    GLO R8                  ; R9.0 = row + column
        PLO R9
        LDI 20
        PLO R7
BK2:    LDI 1                   ; tile 1
        STR R2
        OUT 2
        DEC R2
        GLO R9                  ; bank (row + column) mod 16
        ANI 15
        SHL
        SHL
        SHL
        SHL
        STR R2
        OUT 2
        DEC R2
        INC R9
        DEC R7
        GLO R7
        BNZ BK2
        INC R8
        GLO R8
        XRI 15
        BNZ BK1
        LDI 0                   ; every bank its first hue
        PLO R8
BK3:    GLO R8
        SEP R4
        .db HIGH(SETBANK), LOW(SETBANK)
        INC R8
        GLO R8
        XRI 16
        BNZ BK3
BK4:    SEP R4
        .db HIGH(KEYED), LOW(KEYED)
        BZ BK4
        SMI 1                   ; R8.0 = the key, 0-15
        PLO R8
        LDI HIGH(HUEOF)
        PHI RA
        GLO R8
        ADI LOW(HUEOF)
        PLO RA
        LDN RA                  ; seven hues on: 63 bytes,
        ADI 63                  ; less 144 if that passes the end
        SMI 144
        BDF BK5                 ; DF = 1: no borrow, it did
        ADI 144
BK5:    STR RA
        GLO R8
        SEP R4
        .db HIGH(SETBANK), LOW(SETBANK)
        BR BK4

; SETBANK: palette entries 1-3 of bank D (0-15), which are 16 D + 1 to
; 16 D + 3, from the 9 bytes at HUES + HUEOF[D]. Uses RA, RB.
SETBANK:
        PLO RB
        LDI HIGH(HUEOF)
        PHI RA
        GLO RB
        ADI LOW(HUEOF)
        PLO RA
        LDN RA                  ; this bank's offset into HUES
        ADI LOW(HUES)
        PLO RA                  ; RA -> its colors, in the same page
        LDI PAL_INDEX
        STR R2
        OUT 3
        DEC R2
        GLO RB                  ; the index, 16 D + 1
        SHL
        SHL
        SHL
        SHL
        ORI 1
        STR R2
        OUT 2                   ; the selection moves on to PAL_DATA
        DEC R2
        LDI 9
        PLO RB
        SEX RA
SB1:    OUT 2                   ; R, G, B, three times
        DEC RB
        GLO RB
        BNZ SB1
        SEX R2
        SEP R5

        .page                   ; WREGS would cross a page here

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

BALLT:  .db 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 ; tile 0: blank
        .db 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
        .db 0x00, 0x22, 0x22, 0x00 ; tile 1: a ball in colors 1-3,
        .db 0x02, 0x33, 0x22, 0x10 ; lit from the top left
        .db 0x23, 0x32, 0x22, 0x11
        .db 0x23, 0x22, 0x22, 0x11
        .db 0x22, 0x22, 0x21, 0x11
        .db 0x22, 0x22, 0x11, 0x11
        .db 0x01, 0x11, 0x11, 0x10
        .db 0x00, 0x11, 0x11, 0x00

SETUP:  .db CTRL, 1, 0x80       ; reset the card's registers
        .db BACKDROP, 1, 0      ; black, behind the balls
        .db L0, 16
        .db 0x2B, 0x22          ; TYPE tile, 4 bpp, 0 transparent; x4
        .db LOW(L0MAP), HIGH(L0MAP), L0MAP >> 16
        .db LOW(TILES >> 8), HIGH(TILES >> 8)
        .db 40, 0               ; STRIDE: 20 entries a row
        .db 0, 0, 0, 0
        .db 0                   ; PAL_OFFSET
        .db 15, 0               ; ROWS
        .db L1 + TYPE, 1, 0
        .db 0xFF

        .page
HUES:   .db 0x73, 0x11, 0x11, 0xBF, 0x26, 0x26, 0xFF, 0x8C, 0x8C ; hue 0: dark, middle, light
        .db 0x73, 0x36, 0x11, 0xBF, 0x60, 0x26, 0xFF, 0xB7, 0x8C ; hue 1: dark, middle, light
        .db 0x73, 0x5A, 0x11, 0xBF, 0x99, 0x26, 0xFF, 0xE2, 0x8C ; hue 2: dark, middle, light
        .db 0x67, 0x73, 0x11, 0xAC, 0xBF, 0x26, 0xF1, 0xFF, 0x8C ; hue 3: dark, middle, light
        .db 0x42, 0x73, 0x11, 0x73, 0xBF, 0x26, 0xC6, 0xFF, 0x8C ; hue 4: dark, middle, light
        .db 0x1D, 0x73, 0x11, 0x39, 0xBF, 0x26, 0x9B, 0xFF, 0x8C ; hue 5: dark, middle, light
        .db 0x11, 0x73, 0x2A, 0x26, 0xBF, 0x4C, 0x8C, 0xFF, 0xA9 ; hue 6: dark, middle, light
        .db 0x11, 0x73, 0x4E, 0x26, 0xBF, 0x86, 0x8C, 0xFF, 0xD4 ; hue 7: dark, middle, light
        .db 0x11, 0x73, 0x73, 0x26, 0xBF, 0xBF, 0x8C, 0xFF, 0xFF ; hue 8: dark, middle, light
        .db 0x11, 0x4E, 0x73, 0x26, 0x86, 0xBF, 0x8C, 0xD4, 0xFF ; hue 9: dark, middle, light
        .db 0x11, 0x2A, 0x73, 0x26, 0x4C, 0xBF, 0x8C, 0xA9, 0xFF ; hue 10: dark, middle, light
        .db 0x1D, 0x11, 0x73, 0x39, 0x26, 0xBF, 0x9B, 0x8C, 0xFF ; hue 11: dark, middle, light
        .db 0x42, 0x11, 0x73, 0x73, 0x26, 0xBF, 0xC6, 0x8C, 0xFF ; hue 12: dark, middle, light
        .db 0x67, 0x11, 0x73, 0xAC, 0x26, 0xBF, 0xF1, 0x8C, 0xFF ; hue 13: dark, middle, light
        .db 0x73, 0x11, 0x5A, 0xBF, 0x26, 0x99, 0xFF, 0x8C, 0xE2 ; hue 14: dark, middle, light
        .db 0x73, 0x11, 0x36, 0xBF, 0x26, 0x60, 0xFF, 0x8C, 0xB7 ; hue 15: dark, middle, light
HUEOF:  .db 0, 9, 18, 27, 36, 45, 54, 63, 72, 81, 90, 99, 108, 117, 126, 135 ; bank k's hue, 9 x hue
