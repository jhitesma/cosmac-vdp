; plot.asm (chapter 14): a PLOT subroutine for the 160 x 120 x 8 bpp
; bitmap, drawing a white border round the picture and a yellow
; diagonal from the top-left corner, one pixel at a time.

BITMAP  = 0x10000               ; VRAM address of the bitmap
WHITE   = 15                    ; palette indices
YELLOW  = 11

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
        LDI 0                   ; top and bottom rows
        PLO R7
PL1:    LDI 0
        PHI R7
        LDI WHITE
        SEP R4
        .db HIGH(PLOT), LOW(PLOT)
        LDI 119
        PHI R7
        LDI WHITE
        SEP R4
        .db HIGH(PLOT), LOW(PLOT)
        INC R7
        GLO R7
        XRI 160
        BNZ PL1
        LDI 0                   ; left and right columns
        PHI R7
PL2:    LDI 0
        PLO R7
        LDI WHITE
        SEP R4
        .db HIGH(PLOT), LOW(PLOT)
        LDI 159
        PLO R7
        LDI WHITE
        SEP R4
        .db HIGH(PLOT), LOW(PLOT)
        GHI R7
        ADI 1
        PHI R7
        XRI 120
        BNZ PL2
        LDI 0                   ; the diagonal, x = y
        PLO R7
        PHI R7
PL3:    LDI YELLOW
        SEP R4
        .db HIGH(PLOT), LOW(PLOT)
PL4:    GLO R7
        ADI 1
        PLO R7
        PHI R7
        XRI 120
        BNZ PL3
DONE:   IDL

; PLOT: pixel (R7.0, R7.1) of the 160 x 120 x 8 bpp bitmap at BITMAP
; to color D. The address is BITMAP + 160 y + x, and 160 y = 128 y +
; 32 y. The six bytes for the card are pushed on the stack and sent
; from there. No clipping: x must be 0-159, y 0-119. Uses RE, RF.
PLOT:   STXD                    ; packet, last byte first: the color,
        LDI VDATA0
        STXD                    ; select VDATA0,
        LDI BITMAP >> 16
        STXD                    ; ADDR0 bits 16-23,
        GLO R7                  ; RE = 128 y + x
        STR R2
        GHI R7
        SHR
        PHI RE                  ; y >> 1
        LDI 0
        SHRC                    ; y's low bit to bit 7
        ADD
        PLO RE
        GHI RE
        ADCI 0
        PHI RE
        GHI R7                  ; RF = 32 y (y < 128)
        SHR
        SHR
        SHR
        PHI RF
        GHI R7
        SHL
        SHL
        SHL
        SHL
        SHL
        STR R2                  ; RE += RF
        GLO RE
        ADD
        PLO RE
        GHI RF
        STR R2
        GHI RE
        ADC
        STXD                    ; bits 8-15,
        GLO RE
        STXD                    ; bits 0-7,
        LDI ADDR0
        STXD                    ; and select ADDR0
        IRX
        OUT 3
        OUT 2
        OUT 2
        OUT 2
        OUT 3
        OUT 2
        DEC R2                  ; R2 back where it was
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

SETUP:  .db L0, 16
        .db 0x0D, 0x22, LOW(BITMAP), HIGH(BITMAP), BITMAP >> 16
        .db 0, 0, 160, 0, 0, 0, 0, 0, 0, 120, 0
        .db L1 + TYPE, 1, 0
        .db 0xFF
