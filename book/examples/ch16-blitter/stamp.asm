; stamp.asm (chapter 16): a ball bounces over a picture on a 160 x 120
; x 8 bpp bitmap, a pixel a frame each way. The picture is drawn once
; by fills into a clean copy in VRAM and copied to the screen; each
; frame one copy puts the clean square back where the ball was, and a
; copy that skips 0 (BLT_OP 2) stamps the ball at its new place.

SCREEN  = 0x10000               ; the bitmap the card shows
CLEAN   = 0x18000               ; the same picture, never a ball on it
SHAPE   = 0x20000               ; the ball, 16 x 16, 0 where it is not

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

MAIN:   LDI LOW(SHAPE)          ; the ball into VRAM
        PLO RC
        LDI HIGH(SHAPE)
        PHI RC
        LDI SHAPE >> 16
        SEP R4
        .db HIGH(SETADDR), LOW(SETADDR)
        LDI HIGH(BALL)
        PHI RA
        LDI LOW(BALL)
        PLO RA
        LDI 0
        PHI RB
        LDI 256 / 8
        PLO RB
        SEP R4
        .db HIGH(STREAM), LOW(STREAM)
        LDI HIGH(SETUP)         ; the layer, and the strides
        PHI RA
        LDI LOW(SETUP)
        PLO RA
        SEP R4
        .db HIGH(WREGS), LOW(WREGS)
        LDI HIGH(SCENE)         ; the picture, one fill at a time
        PHI RA
        LDI LOW(SCENE)
        PLO RA
SM1:    LDN RA                  ; 0xFF: no more fills
        XRI 0xFF
        BZ SM2
        SEP R4
        .db HIGH(BWAIT), LOW(BWAIT)
        SEP R4
        .db HIGH(WREGS), LOW(WREGS)
        INC RA
        BR SM1
SM2:    SEP R4
        .db HIGH(BWAIT), LOW(BWAIT)
        LDI HIGH(SHOW)          ; the clean copy onto the screen
        PHI RA
        LDI LOW(SHOW)
        PLO RA
        SEP R4
        .db HIGH(WREGS), LOW(WREGS)
        SEP R4
        .db HIGH(BWAIT), LOW(BWAIT)
        INC RA                  ; then 16 x 16 for the ball
        SEP R4
        .db HIGH(WREGS), LOW(WREGS)
        LDI 10                  ; R8: the ball's x and y
        PLO R8
        LDI 20
        PHI R8
        LDI 1                   ; R9: its steps, x and y
        PLO R9
        PHI R9
        SEP R4
        .db HIGH(STAMP), LOW(STAMP)
SM3:    SEP R4
        .db HIGH(WAITVB), LOW(WAITVB)
        SEP R4
        .db HIGH(RESTORE), LOW(RESTORE)
        GLO R9                  ; x moves; at 0 or 144 it turns
        STR R2
        GLO R8
        ADD
        PLO R8
        BZ SM4
        XRI 144
        BNZ SM5
SM4:    GLO R9
        SDI 0
        PLO R9
SM5:    GHI R9                  ; y moves; at 0 or 104 it turns
        STR R2
        GHI R8
        ADD
        PHI R8
        BZ SM6
        XRI 104
        BNZ SM7
SM6:    GHI R9
        SDI 0
        PHI R9
SM7:    SEP R4
        .db HIGH(STAMP), LOW(STAMP)
        BR SM3

; RESTORE: copy the 16 x 16 square at R8 from the clean picture back
; onto the screen. Uses RA, RC.
RESTORE:

        SEP R4
        .db HIGH(OFFSET), LOW(OFFSET)
        LDI HIGH(REST + 2)
        PHI RA
        LDI LOW(REST + 2)
        PLO RA
        GLO RC                  ; the source, CLEAN + the offset
        STR RA
        INC RA
        GHI RC
        ADI HIGH(CLEAN)
        STR RA
        INC RA
        INC RA
        GLO RC                  ; the destination, SCREEN + the offset
        STR RA
        INC RA
        GHI RC
        ADI HIGH(SCREEN)
        STR RA
        LDI HIGH(REST)
        PHI RA
        LDI LOW(REST)
        PLO RA
        SEP R4
        .db HIGH(BWAIT), LOW(BWAIT)
        SEP R4
        .db HIGH(WREGS), LOW(WREGS)
        SEP R5

; STAMP: copy the ball onto the screen at R8, skipping its 0 pixels.
; Uses RA, RC.
STAMP:  SEP R4
        .db HIGH(OFFSET), LOW(OFFSET)
        LDI HIGH(STAMPR + 5)
        PHI RA
        LDI LOW(STAMPR + 5)
        PLO RA
        GLO RC                  ; the destination, SCREEN + the offset
        STR RA
        INC RA
        GHI RC
        ADI HIGH(SCREEN)
        STR RA
        LDI HIGH(STAMPR)
        PHI RA
        LDI LOW(STAMPR)
        PLO RA
        SEP R4
        .db HIGH(BWAIT), LOW(BWAIT)
        SEP R4
        .db HIGH(WREGS), LOW(WREGS)
        SEP R5

; OFFSET: RC = 160 y + x for the place R8 (x in R8.0, y in R8.1),
; as 128 y + 32 y + x. Uses RE.
OFFSET: GHI R8                  ; 32 y: high byte y / 8
        SHR
        SHR
        SHR
        PLO RE
        GHI R8                  ; and low byte 32 y mod 256
        SHL
        SHL
        SHL
        SHL
        SHL
        STR R2
        GHI R8                  ; 128 y: high byte y / 2,
        SHR
        PHI RC
        LDI 0                   ; low byte 128 x (y mod 2)
        SHRC
        ADD                     ; + 32 y
        PLO RC
        GLO RE
        STR R2
        GHI RC
        ADC
        PHI RC
        GLO R8                  ; + x
        STR R2
        GLO RC
        ADD
        PLO RC
        GHI RC
        ADCI 0
        PHI RC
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

SETUP:  .db BACKDROP, 1, 0
        .db L1, 16, 0x0D, 0x22  ; bitmap, 8 bpp, x4 by x4
        .db LOW(SCREEN), HIGH(SCREEN), SCREEN >> 16
        .db 0, 0, 160, 0, 0, 0, 0, 0, 0, 120, 0 ; STRIDE 160, ROWS 120
        .db BLT_DSTRIDE, 2, 160, 0 ; every blit's destination
        .db 0xFF

; The fills that draw the clean picture, each a WREGS table.
SCENE:
        .db BLT_DST, 7, LOW(CLEAN + 0), HIGH(CLEAN + 0), CLEAN >> 16, 160, 0, 12, 0
        .db BLT_VALUE, 2, 17, 0, 0xFF ; sky: 160 x 12 at (0, 0)
        .db BLT_DST, 7, LOW(CLEAN + 1920), HIGH(CLEAN + 1920), CLEAN >> 16, 160, 0, 12, 0
        .db BLT_VALUE, 2, 18, 0, 0xFF ; sky: 160 x 12 at (0, 12)
        .db BLT_DST, 7, LOW(CLEAN + 3840), HIGH(CLEAN + 3840), CLEAN >> 16, 160, 0, 12, 0
        .db BLT_VALUE, 2, 19, 0, 0xFF ; sky: 160 x 12 at (0, 24)
        .db BLT_DST, 7, LOW(CLEAN + 5760), HIGH(CLEAN + 5760), CLEAN >> 16, 160, 0, 12, 0
        .db BLT_VALUE, 2, 20, 0, 0xFF ; sky: 160 x 12 at (0, 36)
        .db BLT_DST, 7, LOW(CLEAN + 7680), HIGH(CLEAN + 7680), CLEAN >> 16, 160, 0, 12, 0
        .db BLT_VALUE, 2, 21, 0, 0xFF ; sky: 160 x 12 at (0, 48)
        .db BLT_DST, 7, LOW(CLEAN + 9600), HIGH(CLEAN + 9600), CLEAN >> 16, 160, 0, 12, 0
        .db BLT_VALUE, 2, 27, 0, 0xFF ; sky: 160 x 12 at (0, 60)
        .db BLT_DST, 7, LOW(CLEAN + 11520), HIGH(CLEAN + 11520), CLEAN >> 16, 160, 0, 12, 0
        .db BLT_VALUE, 2, 33, 0, 0xFF ; sky: 160 x 12 at (0, 72)
        .db BLT_DST, 7, LOW(CLEAN + 13440), HIGH(CLEAN + 13440), CLEAN >> 16, 160, 0, 12, 0
        .db BLT_VALUE, 2, 39, 0, 0xFF ; sky: 160 x 12 at (0, 84)
        .db BLT_DST, 7, LOW(CLEAN + 15360), HIGH(CLEAN + 15360), CLEAN >> 16, 160, 0, 24, 0
        .db BLT_VALUE, 2, 28, 0, 0xFF ; ground: 160 x 24 at (0, 96)
        .db BLT_DST, 7, LOW(CLEAN + 8030), HIGH(CLEAN + 8030), CLEAN >> 16, 12, 0, 46, 0
        .db BLT_VALUE, 2, 244, 0, 0xFF ; a grey pillar: 12 x 46 at (30, 50)
        .db BLT_DST, 7, LOW(CLEAN + 4900), HIGH(CLEAN + 4900), CLEAN >> 16, 12, 0, 66, 0
        .db BLT_VALUE, 2, 244, 0, 0xFF ; another: 12 x 66 at (100, 30)
        .db BLT_DST, 7, LOW(CLEAN + 12860), HIGH(CLEAN + 12860), CLEAN >> 16, 20, 0, 16, 0
        .db BLT_VALUE, 2, 226, 0, 0xFF ; a yellow block: 20 x 16 at (60, 80)
        .db 0xFF

SHOW:   .db BLT_SRC, 12, LOW(CLEAN), HIGH(CLEAN), CLEAN >> 16
        .db LOW(SCREEN), HIGH(SCREEN), SCREEN >> 16
        .db 160, 0, 120, 0, 160, 0 ; W, H, BLT_SSTRIDE
        .db BLT_OP, 1, 1        ; copy
        .db 0xFF
        .db BLT_W, 4, 16, 0, 16, 0 ; the ball's size
        .db BLT_VALUE, 1, 0     ; and its clear color
        .db 0xFF

; The two blits of a frame. RESTORE and STAMP fill in the zeros.
REST:   .db BLT_SRC, 6, 0, 0, CLEAN >> 16, 0, 0, SCREEN >> 16
        .db BLT_SSTRIDE, 2, 160, 0, BLT_OP, 1, 1
        .db 0xFF
STAMPR: .db BLT_SRC, 6, LOW(SHAPE), HIGH(SHAPE), SHAPE >> 16, 0, 0, SCREEN >> 16
        .db BLT_SSTRIDE, 2, 16, 0, BLT_OP, 1, 2
        .db 0xFF

; The ball: 16 rows of 16 palette indices, red shades of the color
; cube lit from the top left.
BALL:
        .db 0, 0, 0, 0, 0, 0, 0, 203, 203, 0, 0, 0, 0, 0, 0, 0
        .db 0, 0, 0, 0, 210, 224, 210, 210, 210, 203, 203, 196, 0, 0, 0, 0
        .db 0, 0, 0, 224, 224, 224, 224, 210, 210, 203, 203, 196, 160, 0, 0, 0
        .db 0, 0, 224, 224, 224, 224, 224, 210, 210, 203, 203, 196, 160, 124, 0, 0
        .db 0, 210, 224, 224, 224, 224, 210, 210, 210, 203, 203, 196, 160, 124, 88, 0
        .db 0, 210, 224, 224, 224, 210, 210, 210, 203, 203, 196, 196, 160, 124, 88, 0
        .db 0, 210, 210, 210, 210, 210, 210, 210, 203, 203, 196, 196, 160, 124, 88, 0
        .db 203, 210, 210, 210, 210, 210, 203, 203, 203, 196, 196, 160, 124, 124, 88, 52
        .db 196, 203, 203, 210, 203, 203, 203, 203, 196, 196, 160, 160, 124, 88, 52, 52
        .db 0, 203, 203, 203, 203, 203, 196, 196, 196, 160, 160, 124, 88, 88, 52, 0
        .db 0, 196, 196, 196, 196, 196, 196, 196, 160, 160, 124, 124, 88, 52, 52, 0
        .db 0, 160, 160, 196, 196, 160, 160, 160, 124, 124, 88, 88, 52, 52, 52, 0
        .db 0, 0, 124, 160, 160, 160, 124, 124, 124, 88, 88, 52, 52, 52, 0, 0
        .db 0, 0, 0, 88, 124, 124, 88, 88, 88, 52, 52, 52, 52, 0, 0, 0
        .db 0, 0, 0, 0, 52, 52, 52, 52, 52, 52, 52, 52, 0, 0, 0, 0
        .db 0, 0, 0, 0, 0, 0, 0, 52, 52, 0, 0, 0, 0, 0, 0, 0
