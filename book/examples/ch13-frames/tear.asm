; tear.asm (chapter 13): the text layer switches between 8 x 16 and
; 8 x 8 glyphs twice a second, by two register writes 10 ms apart. With
; AUTO on (the display shows 0A) some frames catch a switch half done
; and show garbage. Press IN for AUTO off and COMMIT (the display shows
; 0C): every frame is whole. IN again goes back.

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

MAIN:   LDI STEP0               ; STEP0 = 2: characters only
        STR R2
        OUT 3
        DEC R2
        LDI 2
        STR R2
        OUT 2
        DEC R2
        LDI HIGH(4 * 160)       ; a line of text on rows 4, 8, ... 28
        PHI RC
        LDI LOW(4 * 160)
        PLO RC
        LDI 7
        PLO R9
TE1:    LDI HIGH(LINE)
        PHI RA
        LDI LOW(LINE)
        PLO RA
        LDI 0
        PHI RB
        LDI 10                  ; 80 characters
        PLO RB
        LDI 0
        SEP R4
        .db HIGH(SETADDR), LOW(SETADDR)
        SEP R4
        .db HIGH(STREAM), LOW(STREAM)
        GLO RC                  ; four rows on
        ADI LOW(4 * 160)
        PLO RC
        GHI RC
        ADCI HIGH(4 * 160)
        PHI RC
        DEC R9
        GLO R9
        BNZ TE1
TE2:    LDI HIGH(MODE)          ; show the mode
        PHI R7
        LDI LOW(MODE)
        PLO R7
        LDN R7
        STR R2
        OUT 4
        DEC R2
        LDI 0x02                ; 8 x 8 glyphs
        PHI R8
        LDI 0xE8                ; their font at 0x3E800
        PLO R8
        SEP R4
        .db HIGH(FLIP), LOW(FLIP)
        SEP R4
        .db HIGH(PAUSE), LOW(PAUSE)
        LDI 0x12                ; 8 x 16 glyphs
        PHI R8
        LDI 0xF0                ; their font at 0x3F000
        PLO R8
        SEP R4
        .db HIGH(FLIP), LOW(FLIP)
        SEP R4
        .db HIGH(PAUSE), LOW(PAUSE)
        BR TE2

; FLIP: L1's TYPE = R8.1 and its PATTERN = 0x03 : R8.0, written 10 ms
; apart. In mode 0C (AUTO off) it then asks for a commit and waits until
; the card has made it. Uses R7.
FLIP:   LDI L1 + TYPE
        STR R2
        OUT 3
        DEC R2
        GHI R8
        STR R2
        OUT 2
        DEC R2
        LDI 1                   ; 10 ms of other work
        SEP R4
        .db HIGH(DELAY), LOW(DELAY)
        LDI L1 + PATTERN
        STR R2
        OUT 3
        DEC R2
        GLO R8
        STR R2
        OUT 2
        DEC R2
        LDI 0x03
        STR R2
        OUT 2
        DEC R2
        LDI HIGH(MODE)
        PHI R7
        LDI LOW(MODE)
        PLO R7
        LDN R7
        XRI 0x0C
        BNZ FL9                 ; AUTO: the card takes them as they come
        LDI CTRL
        STR R2
        OUT 3
        DEC R2
        LDI 0x05                ; COMMIT and DISPLAY, AUTO still off
        STR R2
        OUT 2
        DEC R2
FL1:    INP 3                   ; STATUS bit 3 stays 1 until the
        ANI 0x08                ; commit has been made
        BNZ FL1
FL9:    SEP R5

; PAUSE: half a second, 50 x 10 ms, watching IN, which switches the
; mode between 0A and 0C. Uses R7, R9.
PAUSE:  LDI 50
        PLO R9
PA1:    LDI 1
        SEP R4
        .db HIGH(DELAY), LOW(DELAY)
        BN4 PA4
        LDI HIGH(MODE)
        PHI R7
        LDI LOW(MODE)
        PLO R7
        LDN R7
        XRI 0x06                ; 0A and 0C trade places
        STR R7
        STR R2
        OUT 4
        DEC R2
        LDI CTRL
        STR R2
        OUT 3
        DEC R2
        LDI 0x06                ; AUTO and DISPLAY
        STR R2
        LDN R7
        XRI 0x0A
        BZ PA2
        LDI 0x04                ; DISPLAY only: AUTO off
        STR R2
PA2:    OUT 2
        DEC R2
PA3:    B4 PA3                  ; wait for IN to be let go
PA4:    DEC R9
        GLO R9
        BNZ PA1
        SEP R5

        .page
; DELAY: wait D hundredths of a second (D = 0 waits 256). Each one is
; 1,120 instruction times, 10.01 ms at 1.79 MHz. Uses RE, RF.
DELAY:  PLO RF
DL1:    LDI 0                   ; 256 turns of 3
        PLO RE
DL2:    DEC RE
        GLO RE
        BNZ DL2
        LDI 115                 ; 115 more
        PLO RE
DL3:    DEC RE
        GLO RE
        BNZ DL3
        DEC RF
        GLO RF
        BNZ DL1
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

MODE:   .db 0x0A
LINE:   .db "  TWO REGISTERS, TYPE AND PATTERN, DECIDE THE GLYPHS: THEY MUST CHANGE TOGETHER "
