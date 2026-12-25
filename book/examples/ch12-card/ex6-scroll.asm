; ex6-scroll.asm (chapter 12, exercise 6): scroll the text screen by
; copying VRAM. Rows 1-29 are labelled ROW 01 to ROW 1D; each press of
; IN moves rows 2-29 up a row and clears row 29. Row 0 stays put.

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

LINE    = 0x7000                ; one row read from the map
BLANK   = 0x7100                ; one row of spaces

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

MAIN:   LDI HIGH(BLANK)
        PHI RA
        LDI LOW(BLANK)
        PLO RA
        LDI 80
        PLO RB
MA1:    LDI 0x20                ; ' '
        STR RA
        INC RA
        LDI 0x47                ; the power-on attribute
        STR RA
        INC RA
        DEC RB
        GLO RB
        BNZ MA1
        LDI 1
        PHI R7                  ; R7.1: the row to label
MA2:    LDI 0
        PLO R7
        SEP R4
        .db HIGH(CELL), LOW(CELL)
        LDI 0
        SEP R4
        .db HIGH(SETADDR), LOW(SETADDR)
        LDI HIGH(ROWTXT)
        PHI RA
        LDI LOW(ROWTXT)
        PLO RA
        SEX RA
        OUT 2                   ; "ROW " with its attributes
        OUT 2
        OUT 2
        OUT 2
        OUT 2
        OUT 2
        OUT 2
        OUT 2
        SEX R2
        GHI R7
        SHR
        SHR
        SHR
        SHR
        SEP R4
        .db HIGH(HEXCH), LOW(HEXCH)
        STR R2
        OUT 2
        DEC R2
        LDI 0x47
        STR R2
        OUT 2
        DEC R2
        GHI R7
        ANI 0x0F
        SEP R4
        .db HIGH(HEXCH), LOW(HEXCH)
        STR R2
        OUT 2
        DEC R2
        GHI R7
        ADI 1
        PHI R7
        XRI 30
        BNZ MA2
MA3:    BN4 MA3                 ; wait for IN
        SEP R4
        .db HIGH(SCROLL), LOW(SCROLL)
MA4:    B4 MA4                  ; and for it to be let go
        BR MA3

; SCROLL: rows 2-29 of the text map copied up a row, row 29 cleared.
; ADDR0 reads, ADDR1 writes; each row goes through LINE in RAM.
; Uses R7, RA, RB, RF.
SCROLL: LDI HIGH(PTRS)
        PHI RA
        LDI LOW(PTRS)
        PLO RA
        SEP R4
        .db HIGH(WREGS), LOW(WREGS)
        LDI 28
        PLO R7
SR1:    LDI VDATA0
        STR R2
        OUT 3
        DEC R2
        LDI HIGH(LINE)
        PHI RA
        LDI LOW(LINE)
        PLO RA
        LDI 160 / 8
        PLO RB
        SEX RA
SR2:    INP 2                   ; a byte of the map into M(RA)
        INC RA
        INP 2
        INC RA
        INP 2
        INC RA
        INP 2
        INC RA
        INP 2
        INC RA
        INP 2
        INC RA
        INP 2
        INC RA
        INP 2
        INC RA
        DEC RB
        GLO RB
        BNZ SR2
        SEX R2
        LDI VDATA1
        STR R2
        OUT 3
        DEC R2
        LDI HIGH(LINE)
        PHI RA
        LDI LOW(LINE)
        PLO RA
        LDI 0
        PHI RB
        LDI 160 / 8
        PLO RB
        SEP R4
        .db HIGH(STREAM), LOW(STREAM)
        DEC R7
        GLO R7
        BNZ SR1
        LDI HIGH(BLANK)         ; VDATA1 is now at row 29
        PHI RA
        LDI LOW(BLANK)
        PLO RA
        LDI 160 / 8
        PLO RB
        SEP R4
        .db HIGH(STREAM), LOW(STREAM)
        SEP R5

; CELL: RC = the text map address of row R7.1, column R7.0:
; 160 x row + 2 x column. Uses M(R2).
CELL:   GHI R7
        SHL
        SHL
        STR R2
        GHI R7
        ADD                     ; row x 5, at most 145: still a byte
        STR R2
        SHR
        SHR
        SHR
        PHI RC                  ; row x 160 = row x 5 x 32: high byte
        LDN R2
        SHL
        SHL
        SHL
        SHL
        SHL
        PLO RC                  ; and low byte
        GLO R7
        SHL                     ; column x 2
        STR R2
        GLO RC
        ADD
        PLO RC
        GHI RC
        ADCI 0
        PHI RC
        SEP R5

; HEXCH: D = 0-15 becomes its hex digit in ASCII.
HEXCH:  SMI 10                  ; DF = 1 if D was 10 or more
        BDF HC1
        ADI 0x3A                ; D - 10 + 0x3A = '0' + D
        SEP R5
HC1:    ADI 0x41                ; 'A' + D - 10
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

PTRS:   .db ADDR0, 3, LOW(2 * 160), HIGH(2 * 160), 0
        .db ADDR1, 3, LOW(1 * 160), HIGH(1 * 160), 0
        .db 0xFF
ROWTXT: .db "R", 0x47, "O", 0x47, "W", 0x47, " ", 0x47
