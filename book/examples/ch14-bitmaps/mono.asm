; mono.asm (chapter 14): a 320 x 240 bitmap at 1 bpp, x2, drawn by
; PLOT1, which sets one bit of a byte by reading the byte back from
; VRAM. The picture is the "chaos game": from a corner, jump halfway
; to a corner picked at random, plot, and repeat, 12,000 times.

BITMAP  = 0x10000               ; VRAM address of the bitmap
POINTS  = 12000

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
        LDI HIGH(POINTS)
        PHI R9
        LDI LOW(POINTS)
        PLO R9
        LDI 0                   ; start on the top corner, (160, 8)
        PHI R7
        LDI 160
        PLO R7
        LDI 8
        PLO R8
MO1:    SEP R4
        .db HIGH(PLOT1), LOW(PLOT1)
MO2:    SEP R4                  ; a corner: 0, 1 or 2
        .db HIGH(RAND), LOW(RAND)
        ANI 3
        PLO RA
        XRI 3
        BZ MO2
        GLO RA                  ; RA = CORNERS + 3 x corner
        SHL
        STR R2
        GLO RA
        ADD
        ADI LOW(CORNERS)
        PLO RA
        LDI HIGH(CORNERS)
        PHI RA
        LDA RA                  ; x = (x + corner x) / 2, in 16 bits
        STR R2
        GLO R7
        ADD
        PLO R7
        LDA RA
        STR R2
        GHI R7
        ADC
        SHR
        PHI R7
        GLO R7
        SHRC
        PLO R7
        LDN RA                  ; y = (y + corner y) / 2: ADD leaves
        STR R2                  ; bit 8 of the sum in DF and SHRC
        GLO R8                  ; brings it back in
        ADD
        SHRC
        PLO R8
        DEC R9
        GHI R9
        BNZ MO1
        GLO R9
        BNZ MO1
DONE:   IDL

; PLOT1: set pixel (R7, R8.0) of the 320 x 240 x 1 bpp bitmap at
; BITMAP; R7 = x (0-319), R8.0 = y (0-239). The byte is BITMAP + 40 y
; + x / 8 and the bit is 0x80 >> (x & 7). It reads the byte, ORs the
; bit in and writes it back, so STEP0 must be 0. Uses RE, RF.
PLOT1:  GLO R8                  ; RF = 32 y
        SHR
        SHR
        SHR
        PHI RF
        GLO R8
        SHL
        SHL
        SHL
        SHL
        SHL
        PLO RF
        GLO R8                  ; RE.1 = 8 y >> 8
        SHR
        SHR
        SHR
        SHR
        SHR
        PHI RE
        GLO R8                  ; RF += 8 y
        SHL
        SHL
        SHL
        STR R2
        GLO RF
        ADD
        PLO RF
        GHI RE
        STR R2
        GHI RF
        ADC
        PHI RF
        GHI R7                  ; RF += x >> 3 (x has 9 bits)
        SHR
        GLO R7
        SHRC
        SHR
        SHR
        STR R2
        GLO RF
        ADD
        PLO RF
        GHI RF
        ADCI 0
        PHI RF
        GLO R7                  ; RE.0 = the bit, from MASKS
        ANI 7
        ADI LOW(MASKS)
        PLO RE
        LDI HIGH(MASKS)
        PHI RE
        LDN RE
        PLO RE
        LDI VDATA0              ; packet, last byte first
        STXD
        LDI BITMAP >> 16
        STXD
        GHI RF
        STXD
        GLO RF
        STXD
        LDI ADDR0
        STXD
        IRX
        OUT 3
        OUT 2
        OUT 2
        OUT 2
        OUT 3
        DEC R2
        INP 2                   ; the byte, also at M(R2)
        GLO RE
        OR
        STR R2
        OUT 2                   ; back to the same address
        DEC R2
        SEP R5

; RAND: D = a random byte (xorshift16: x ^= x << 7, x ^= x >> 9,
; x ^= x << 8), the state in the two bytes at SEED. Uses RE, RF.
RAND:   LDI HIGH(SEED)
        PHI RF
        LDI LOW(SEED)
        PLO RF
        LDA RF
        PHI RE
        LDN RF
        PLO RE
        GHI RE                  ; high ^= (high << 7 | low >> 1)
        SHR
        GLO RE
        SHRC
        STR R2
        GHI RE
        XOR
        PHI RE
        GLO RE                  ; low ^= low << 7
        SHR
        LDI 0
        SHRC
        STR R2
        GLO RE
        XOR
        PLO RE
        GHI RE                  ; low ^= high >> 1
        SHR
        STR R2
        GLO RE
        XOR
        PLO RE
        STR R2                  ; high ^= low
        GHI RE
        XOR
        PHI RE
        DEC RF                  ; store the state, high byte first
        STR RF
        INC RF
        GLO RE
        STR RF
        SEP R5
SEED:   .db 0xAC, 0xE1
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

; L0: a 1 bpp bitmap (TYPE 0x01) at x2 (SCALE 0x11), 40 bytes a row,
; 240 rows; L1 off; STEP0 = 0; palette entry 1 a green.
SETUP:  .db L0, 16
        .db 0x01, 0x11, LOW(BITMAP), HIGH(BITMAP), BITMAP >> 16
        .db 0, 0, 40, 0, 0, 0, 0, 0, 0, 240, 0
        .db L1 + TYPE, 1, 0
        .db STEP0, 2, 0, 0
        .db PAL_INDEX, 4, 1, 0x40, 0xFF, 0x60
        .db 0xFF

CORNERS:
        .db LOW(160), HIGH(160), 8
        .db LOW(16), HIGH(16), 231
        .db LOW(303), HIGH(303), 231
MASKS:  .db 0x80, 0x40, 0x20, 0x10, 0x08, 0x04, 0x02, 0x01
