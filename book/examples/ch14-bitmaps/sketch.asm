; sketch.asm (chapter 14): an etch-a-sketch on the 160 x 120 x 8 bpp
; bitmap. 9 4 6 1 set the pen moving up, left, right or down, one
; pixel a frame, drawing as it goes; 0 stops it; 5 picks the next of
; eight colors; IN clears the picture. Row 0 of a transparent text
; layer over the bitmap names the color and shows the pen's x and y.

BITMAP  = 0x10000               ; VRAM address of the bitmap
TEXT    = 0x08000               ; the text map, in VRAM that is all 0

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
        LDI 80                  ; R7 = the pen, x and y
        PLO R7
        LDI 60
        PHI R7
        LDI 0
        PLO R8                  ; R8 = its step, x and y
        PHI R8
        PLO R9                  ; R9.0 = the color, 0-7
        SEP R4
        .db HIGH(SHOW), LOW(SHOW)
SK1:    GLO R9                  ; draw the pen in its color
        SHL
        SHL
        SHL
        ADI LOW(COLORS)
        PLO RB
        LDI HIGH(COLORS)
        PHI RB
        LDN RB
        SEP R4
        .db HIGH(PLOT), LOW(PLOT)
SK2:    SEP R4
        .db HIGH(WAITVB), LOW(WAITVB)
        BN4 SK3                 ; IN: clear the picture
        SEP R4
        .db HIGH(CLS), LOW(CLS)
        BR SK1
SK3:    SEP R4
        .db HIGH(KEYED), LOW(KEYED)
        BZ SK5
        SMI 1                   ; the key
        PLO RA
        XRI 5
        BNZ SK4
        GLO R9                  ; 5: the next color
        ADI 1
        ANI 7
        PLO R9
        SEP R4
        .db HIGH(SHOW), LOW(SHOW)
        BR SK1
SK4:    GLO RA                  ; RB = DIRS + 2 x key
        SHL
        ADI LOW(DIRS)
        PLO RB
        LDI HIGH(DIRS)
        PHI RB
        LDN RB
        XRI 0x80                ; not a key that steers
        BZ SK5
        LDA RB
        PLO R8
        LDN RB
        PHI R8
SK5:    GLO R8                  ; standing still?
        BNZ SK6
        GHI R8
        BZ SK2
SK6:    GLO R8                  ; RA = the pen's next place
        STR R2
        GLO R7
        ADD
        PLO RA
        XRI 160                 ; off the right
        BZ SK7
        GLO RA
        XRI 0xFF                ; off the left
        BZ SK7
        GHI R8
        STR R2
        GHI R7
        ADD
        PHI RA
        XRI 120                 ; off the bottom
        BZ SK7
        GHI RA
        XRI 0xFF                ; off the top
        BZ SK7
        GLO RA                  ; move there
        PLO R7
        GHI RA
        PHI R7
        SEP R4
        .db HIGH(SHOW), LOW(SHOW)
        BR SK1
SK7:    LDI 0                   ; at an edge: stop
        PLO R8
        PHI R8
        BR SK2

; SHOW: row 0 of the text map: the color's name in that color, then
; X and Y in hex in grey, from column 1. Uses RB, RC.
SHOW:   LDI HIGH(TEXT + 2)
        PHI RC
        LDI LOW(TEXT + 2)
        PLO RC
        LDI TEXT >> 16
        SEP R4
        .db HIGH(SETADDR), LOW(SETADDR)
        GLO R9                  ; RB = COLORS + 8 x color
        SHL
        SHL
        SHL
        ADI LOW(COLORS)
        PLO RB
        LDI HIGH(COLORS)
        PHI RB
        LDA RB                  ; the attribute: the color on 0, which
        PLO RC                  ; is transparent
        LDI 7                   ; seven letters
        PHI RC
SH1:    LDA RB
        SEP R4
        .db HIGH(PUTCH), LOW(PUTCH)
        GHI RC
        SMI 1
        PHI RC
        BNZ SH1
        LDI 0x07                ; grey on transparent
        PLO RC
        LDI HIGH(XY)
        PHI RB
        LDI LOW(XY)
        PLO RB
        LDA RB                  ; " X "
        SEP R4
        .db HIGH(PUTCH), LOW(PUTCH)
        LDA RB
        SEP R4
        .db HIGH(PUTCH), LOW(PUTCH)
        LDA RB
        SEP R4
        .db HIGH(PUTCH), LOW(PUTCH)
        GLO R7
        SEP R4
        .db HIGH(PUTHX), LOW(PUTHX)
        LDA RB                  ; " Y "
        SEP R4
        .db HIGH(PUTCH), LOW(PUTCH)
        LDA RB
        SEP R4
        .db HIGH(PUTCH), LOW(PUTCH)
        LDA RB
        SEP R4
        .db HIGH(PUTCH), LOW(PUTCH)
        GHI R7
        SEP R4
        .db HIGH(PUTHX), LOW(PUTHX)
        SEP R5

; PUTHX: D as two hex digits, PUTXD: D (0-15) as one, PUTCH: D as a
; character, each with attribute RC.0, to the selected VDATA0.
PUTHX:  STXD                    ; keep the byte
        SHR
        SHR
        SHR
        SHR
        SEP R4
        .db HIGH(PUTXD), LOW(PUTXD)
        IRX
        LDX
        ANI 0x0F                ; on into PUTXD with the low digit
PUTXD:  SMI 10
        BDF PX1
        ADI 10 + 0x30           ; 0-9: '0'-'9'
        BR PUTCH
PX1:    ADI 0x41                ; 10-15: 'A'-'F'
PUTCH:  STR R2
        OUT 2
        DEC R2
        GLO RC
        STR R2
        OUT 2
        DEC R2
        SEP R5

; CLS: clear the bitmap, 19,200 bytes, eight to a turn of the loop:
; X points at a 0 that each OUT steps past and DEC RA steps back to.
; Uses RA, RB, RC.
CLS:    LDI HIGH(BITMAP)
        PHI RC
        LDI LOW(BITMAP)
        PLO RC
        LDI BITMAP >> 16
        SEP R4
        .db HIGH(SETADDR), LOW(SETADDR)
        LDI HIGH(ZERO)
        PHI RA
        LDI LOW(ZERO)
        PLO RA
        LDI HIGH(19200 // 8)
        PHI RB
        LDI LOW(19200 // 8)
        PLO RB
        SEX RA
CL1:    OUT 2
        DEC RA
        OUT 2
        DEC RA
        OUT 2
        DEC RA
        OUT 2
        DEC RA
        OUT 2
        DEC RA
        OUT 2
        DEC RA
        OUT 2
        DEC RA
        OUT 2
        DEC RA
        DEC RB
        GHI RB
        BNZ CL1
        GLO RB
        BNZ CL1
        SEX R2
        SEP R5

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

; L0 the bitmap; L1 text, 8 x 16 glyphs, transparent (TYPE 0x32), its
; map at TEXT.
SETUP:  .db L0, 16
        .db 0x0D, 0x22, LOW(BITMAP), HIGH(BITMAP), BITMAP >> 16
        .db 0, 0, 160, 0, 0, 0, 0, 0, 0, 120, 0
        .db L1, 5, 0x32, 0x00, LOW(TEXT), HIGH(TEXT), TEXT >> 16
        .db 0xFF

; For each key, the pen's x step and y step; 0x80: not a direction
DIRS:   .db 0, 0,  0, 1,  0x80, 0,  0x80, 0
        .db 0xFF, 0,  0x80, 0,  1, 0,  0x80, 0
        .db 0x80, 0,  0, 0xFF,  0x80, 0,  0x80, 0
        .db 0x80, 0,  0x80, 0,  0x80, 0,  0x80, 0

; The eight colors: palette index, then the name in 7 letters
COLORS: .db 15, "WHITE  "
        .db 9, "RED    "
        .db 10, "GREEN  "
        .db 11, "YELLOW "
        .db 12, "BLUE   "
        .db 13, "MAGENTA"
        .db 14, "CYAN   "
        .db 7, "GREY   "
XY:     .db " X  Y "
ZERO:   .db 0
