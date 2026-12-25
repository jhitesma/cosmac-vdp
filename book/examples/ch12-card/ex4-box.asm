; ex4-box.asm (chapter 12, exercise 4): a box of code page 437 line
; characters, rows 5 to 20 and columns 16 to 63. Only character codes
; are written; every cell keeps its power-on attribute.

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

TL      = 5 * 160 + 16 * 2      ; the top left corner
BL      = 20 * 160 + 16 * 2     ; the bottom left corner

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

MAIN:   LDI HIGH(TL)
        PHI RC
        LDI LOW(TL)
        PLO RC
        LDI HIGH(2)
        PHI R9
        LDI LOW(2)
        PLO R9
        SEP R4
        .db HIGH(AIM), LOW(AIM)
        LDI 1
        PLO RB
        LDI 0xDA                ; top left corner
        SEP R4
        .db HIGH(RUN), LOW(RUN)
        LDI 46
        PLO RB
        LDI 0xC4                ; horizontal line
        SEP R4
        .db HIGH(RUN), LOW(RUN)
        LDI 1
        PLO RB
        LDI 0xBF                ; top right corner
        SEP R4
        .db HIGH(RUN), LOW(RUN)
        LDI HIGH(BL)
        PHI RC
        LDI LOW(BL)
        PLO RC
        LDI HIGH(2)
        PHI R9
        LDI LOW(2)
        PLO R9
        SEP R4
        .db HIGH(AIM), LOW(AIM)
        LDI 1
        PLO RB
        LDI 0xC0                ; bottom left corner
        SEP R4
        .db HIGH(RUN), LOW(RUN)
        LDI 46
        PLO RB
        LDI 0xC4
        SEP R4
        .db HIGH(RUN), LOW(RUN)
        LDI 1
        PLO RB
        LDI 0xD9                ; bottom right corner
        SEP R4
        .db HIGH(RUN), LOW(RUN)
        LDI HIGH(TL + 160)
        PHI RC
        LDI LOW(TL + 160)
        PLO RC
        LDI HIGH(160)
        PHI R9
        LDI LOW(160)
        PLO R9
        SEP R4
        .db HIGH(AIM), LOW(AIM)
        LDI 14
        PLO RB
        LDI 0xB3                ; vertical line
        SEP R4
        .db HIGH(RUN), LOW(RUN)
        LDI HIGH(TL + 160 + 47 * 2)
        PHI RC
        LDI LOW(TL + 160 + 47 * 2)
        PLO RC
        LDI HIGH(160)
        PHI R9
        LDI LOW(160)
        PLO R9
        SEP R4
        .db HIGH(AIM), LOW(AIM)
        LDI 14
        PLO RB
        LDI 0xB3
        SEP R4
        .db HIGH(RUN), LOW(RUN)
        IDL

; AIM: ADDR0 = RC (bits 16-23 are 0) and STEP0 = R9. The selection
; runs on from ADDR0 through STEP0 and stops at VDATA0. Uses M(R2).
AIM:    LDI ADDR0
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
        LDI 0
        STR R2
        OUT 2
        DEC R2
        GLO R9
        STR R2
        OUT 2                   ; STEP0, low byte
        DEC R2
        GHI R9
        STR R2
        OUT 2                   ; and high; VDATA0 is next
        DEC R2
        SEP R5

; RUN: send the byte D to the selected register RB.0 times.
RUN:    STR R2                  ; one copy on the stack serves every OUT
RN1:    OUT 2
        DEC R2
        DEC RB
        GLO RB
        BNZ RN1
        SEP R5

        .page                   ; keep the loops below inside one page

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
