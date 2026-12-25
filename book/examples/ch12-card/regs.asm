; regs.asm (chapter 12): the card set up from a WREGS table.
; LOOK resets the card, then sets the backdrop, a smaller window, the
; text layer's stride and its palette offset; IN switches between
; LOOK and PLAIN, which only resets. The text in VRAM never changes.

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

WX      = 40                    ; the window: 560 x 384 at (40, 48)
WY      = 48
WW      = 560
WH      = 384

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

MAIN:   LDI HIGH(2 * 160 + 2 * 2)
        PHI RC
        LDI LOW(2 * 160 + 2 * 2)
        PLO RC
        LDI HIGH(MSG)
        PHI R8
        LDI LOW(MSG)
        PLO R8
        LDI 0x47                ; the power-on attribute
        PLO R9
        SEP R4
        .db HIGH(WRITE), LOW(WRITE)
RG1:    LDI HIGH(LOOK)
        PHI RA
        LDI LOW(LOOK)
        PLO RA
RG2:    SEP R4
        .db HIGH(WREGS), LOW(WREGS)
RG3:    SEP R4
        .db HIGH(INWAIT), LOW(INWAIT)
        LDI HIGH(PLAIN)
        PHI RA
        LDI LOW(PLAIN)
        PLO RA
        SEP R4
        .db HIGH(WREGS), LOW(WREGS)
        SEP R4
        .db HIGH(INWAIT), LOW(INWAIT)
        BR RG1

; INWAIT: wait for IN to be pressed and let go.
INWAIT: BN4 INWAIT
IW1:    B4 IW1
        SEP R5

; WRITE: the zero-ended string at R8 into the text map from VRAM
; address RC (bits 16-23 are 0), each character with the attribute in
; R9.0. R8 is left past the 0. Uses RF.
WRITE:  LDI 0
        SEP R4
        .db HIGH(SETADDR), LOW(SETADDR)
WT1:    LDA R8
        BZ WT9                  ; the 0 that ends the string
        STR R2
        OUT 2                   ; the character code
        DEC R2
        GLO R9
        STR R2
        OUT 2                   ; its attribute
        DEC R2
        BR WT1
WT9:    SEP R5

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

LOOK:   .db CTRL, 1, 0x80       ; reset: every register to its default
        .db BACKDROP, 1, 0x58   ; a dark red border
        .db WINDOW, 8, LOW(WX), HIGH(WX), LOW(WY), HIGH(WY)
        .db LOW(WW), HIGH(WW), LOW(WH), HIGH(WH)
        .db L1 + STRIDE, 2
        .db 160, 0              ; the map is still 160 bytes a row
        .db L1 + PAL_OFFSET, 1
        .db 8                   ; color n is drawn as color 8 + n
        .db 0xFF
PLAIN:  .db CTRL, 1, 0x80
        .db 0xFF
MSG:    .db "IN SWITCHES BETWEEN THE TABLE LOOK AND A PLAIN RESET", 0
