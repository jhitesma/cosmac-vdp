; iris.asm (chapter 16): the field of cells.asm behind an iris. The
; window opens from a point at the center over 24 frames; press IN
; and it closes over 24 more, IN again and it opens. Each frame sends
; WINDOW's eight bytes and layer 1's scroll, so the picture stays
; still on the screen while the window grows round it.

MAP     = 0x04000               ; layer 1's map: 80 x 60 entries, 160 bytes a row
LIBRARY = 0x09000               ; the metacells: 8 bytes each
TILES   = 0x10000               ; the tile patterns: 32 bytes each
FLOOR   = 0                     ; the metacell types
WALL    = 1
GEM     = 2
CURSOR  = 3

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

MAIN:   LDI HIGH(SHUT)          ; the window shut before the
        PHI RA                  ; layer is on
        LDI LOW(SHUT)
        PLO RA
        SEP R4
        .db HIGH(WREGS), LOW(WREGS)
        SEP R4
        .db HIGH(INIT), LOW(INIT)
        LDI HIGH(NAVY)          ; a navy backdrop in place of
        PHI RA                  ; INIT's black, so that the
        LDI LOW(NAVY)           ; window's edge shows
        PLO RA
        SEP R4
        .db HIGH(WREGS), LOW(WREGS)
        SEP R4
        .db HIGH(BORDER), LOW(BORDER)
        LDI HIGH(GEMS)          ; gems where the table says
        PHI R8
        LDI LOW(GEMS)
        PLO R8
CE1:    LDA R8                  ; a row, or 0xFF at the end
        PHI R7
        XRI 0xFF
        BZ CE2
        LDA R8                  ; the column
        PLO R7
        LDI GEM
        SEP R4
        .db HIGH(DRAWC), LOW(DRAWC)
        BR CE1
CE2:    LDI 0                   ; open
        SEP R4
        .db HIGH(IRIS), LOW(IRIS)
        SEP R4
        .db HIGH(WAITIN), LOW(WAITIN)
        LDI 1                   ; close
        SEP R4
        .db HIGH(IRIS), LOW(IRIS)
        SEP R4
        .db HIGH(WAITIN), LOW(WAITIN)
        BR CE2

; IRIS: open the window (D = 0) or close it (D = 1), one of the 24
; sizes at IRISTAB a frame, forwards or backwards. Uses R8, RA, RB.
IRIS:   PLO R8                  ; which way
        LDI HIGH(IRISTAB)
        PHI RB
        LDI LOW(IRISTAB)
        PLO RB
        GLO R8
        BZ IS1
        LDI HIGH(IRISTAB + 4 * 23) ; closing: from the last size
        PHI RB
        LDI LOW(IRISTAB + 4 * 23)
        PLO RB
IS1:    LDI 24
        PHI R8
IS2:    SEP R4                  ; WREC from the size at RB
        .db HIGH(WINREC), LOW(WINREC)
        SEP R4
        .db HIGH(WAITVB), LOW(WAITVB)
        LDI HIGH(WREC)          ; a whole frame before the next
        PHI RA                  ; blank: all twelve bytes go
        LDI LOW(WREC)           ; on screen together
        PLO RA
        SEP R4
        .db HIGH(WREGS), LOW(WREGS)
        GLO R8
        BZ IS3
        GLO RB                  ; closing: back two sizes, as WINREC
        SMI 8                   ; moved on one
        PLO RB
        GHI RB
        SMBI 0
        PHI RB
IS3:    GHI R8
        SMI 1
        PHI R8
        BNZ IS2
        SEP R5

; WINREC: from the size at RB (W, then H, 16 bits each; RB moves past
; it) fill in WREC: a window W x H centered on the screen, X = 320 -
; W / 2 and Y = 240 - H / 2, and layer 1 scrolled by X and Y, so that
; the picture does not move with the window's corner. Uses RC, RE.
WINREC: LDI HIGH(WREC + 2)
        PHI RC
        LDI LOW(WREC + 2)
        PLO RC                  ; RC at X
        INC RB
        LDN RB                  ; W / 2, the high byte first
        SHR
        PHI RE
        DEC RB
        LDN RB
        SHRC                    ; bit 0 of the high byte comes in
        SDI LOW(320)            ; X = 320 - W / 2
        STR RC
        INC RC
        GHI RE
        SDBI HIGH(320)
        STR RC
        INC RC                  ; RC at Y
        INC RB
        INC RB
        INC RB
        LDN RB                  ; H / 2
        SHR
        PHI RE
        DEC RB
        LDN RB
        SHRC
        SDI LOW(240)            ; Y = 240 - H / 2
        STR RC
        INC RC
        GHI RE
        SDBI HIGH(240)
        STR RC
        INC RC                  ; RC at W
        DEC RB
        DEC RB                  ; RB at W again: W and H as they are
        LDA RB
        STR RC
        INC RC
        LDA RB
        STR RC
        INC RC
        LDA RB
        STR RC
        INC RC
        LDA RB
        STR RC
        INC RC                  ; past the register and the count,
        INC RC                  ; to SCROLL_X
        INC RC
        LDI HIGH(WREC + 2)      ; SCROLL_X and SCROLL_Y = X and Y
        PHI RE
        LDI LOW(WREC + 2)
        PLO RE
        LDA RE
        STR RC
        INC RC
        LDA RE
        STR RC
        INC RC
        LDA RE
        STR RC
        INC RC
        LDA RE
        STR RC
        SEP R5

; WAITIN: wait for IN to be pressed and let go.
WAITIN: BN4 WAITIN
WI1:    B4 WI1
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

; BORDER: wall cells round the edge of the 40 x 30 field. Uses R7.
BORDER: LDI 0                   ; rows 0 and 29, every column
        PLO R7
BO1:    LDI 0
        PHI R7
        LDI WALL
        SEP R4
        .db HIGH(DRAWC), LOW(DRAWC)
        LDI 29
        PHI R7
        LDI WALL
        SEP R4
        .db HIGH(DRAWC), LOW(DRAWC)
        INC R7
        GLO R7
        XRI 40
        BNZ BO1
        LDI 1                   ; columns 0 and 39, rows 1-28
        PHI R7
BO2:    LDI 0
        PLO R7
        LDI WALL
        SEP R4
        .db HIGH(DRAWC), LOW(DRAWC)
        LDI 39
        PLO R7
        LDI WALL
        SEP R4
        .db HIGH(DRAWC), LOW(DRAWC)
        GHI R7
        ADI 1
        PHI R7
        XRI 29
        BNZ BO2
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

GEMS:   .db 5, 8, 5, 31, 12, 19, 20, 6, 22, 30, 24, 15, 0xFF

SHUT:   .db WINDOW, 8, LOW(320), HIGH(320), LOW(240), HIGH(240), 0, 0, 0, 0
        .db 0xFF
NAVY:   .db BACKDROP, 1, 17
        .db 0xFF

; What IRIS sends each frame; WINREC fills in the zeros.
WREC:   .db WINDOW, 8, 0, 0, 0, 0, 0, 0, 0, 0 ; X, Y, W, H
        .db L1 + SCROLL_X, 4, 0, 0, 0, 0 ; SCROLL_X, SCROLL_Y
        .db 0xFF

; The window's W and H for each of the 24 frames, from shut to the
; whole screen, by the Python lines in chapter 16.
IRISTAB:

        .db 0, 0, 0, 0
        .db 54, 0, 40, 0
        .db 106, 0, 80, 0
        .db 156, 0, 118, 0
        .db 204, 0, 152, 0
        .db 248, 0, 186, 0
        .db 34, 1, 218, 0
        .db 74, 1, 248, 0
        .db 112, 1, 20, 1
        .db 146, 1, 46, 1
        .db 180, 1, 70, 1
        .db 210, 1, 94, 1
        .db 238, 1, 114, 1
        .db 8, 2, 134, 1
        .db 30, 2, 150, 1
        .db 50, 2, 166, 1
        .db 68, 2, 180, 1
        .db 84, 2, 192, 1
        .db 98, 2, 202, 1
        .db 108, 2, 210, 1
        .db 118, 2, 216, 1
        .db 124, 2, 220, 1
        .db 126, 2, 224, 1
        .db 128, 2, 224, 1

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
