; typer.asm (chapter 12): a keypad typewriter on the text screen.
; Each key writes its hex digit at the cursor, which moves on; IN
; starts a new line. Row 29 is followed by row 1, and each line is
; cleared as the cursor reaches it. Row 0 keeps the card's banner.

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

INK     = 0x4F                  ; white on blue
PAPER   = 0x47                  ; the power-on attribute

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

MAIN:   LDI 1
        PHI R7                  ; R7.1: the cursor's row
        LDI 0
        PLO R7                  ; R7.0: its column
        LDI 0x5F                ; '_'
        SEP R4
        .db HIGH(PUTAT), LOW(PUTAT)
TY1:    SEP R4
        .db HIGH(KEYED), LOW(KEYED)
        BZ TY3                  ; no new key
        SMI 1                   ; the key, 0-15
        SEP R4
        .db HIGH(HEXCH), LOW(HEXCH)
        SEP R4
        .db HIGH(PUTAT), LOW(PUTAT)
        INC R7                  ; the next column
        GLO R7
        XRI 80
        BNZ TY2
        SEP R4                  ; past column 79: a new line
        .db HIGH(NEWLN), LOW(NEWLN)
TY2:    LDI 0x5F                ; '_'
        SEP R4
        .db HIGH(PUTAT), LOW(PUTAT)
        BR TY1
TY3:    BN4 TY1
        LDI 0x20                ; IN: rub out the cursor
        SEP R4
        .db HIGH(PUTAT), LOW(PUTAT)
        SEP R4
        .db HIGH(NEWLN), LOW(NEWLN)
        LDI 0x5F                ; '_'
        SEP R4
        .db HIGH(PUTAT), LOW(PUTAT)
TY4:    B4 TY4                  ; wait for IN to be let go
        BR TY1

; PUTAT: character D at the cursor (row R7.1, column R7.0), in INK.
; Uses R8, RC, RF, M(R2).
PUTAT:  PLO R8
        SEP R4
        .db HIGH(CELL), LOW(CELL)
        LDI 0
        SEP R4
        .db HIGH(SETADDR), LOW(SETADDR)
        GLO R8
        STR R2
        OUT 2
        DEC R2
        LDI INK
        STR R2
        OUT 2
        DEC R2
        SEP R5

; NEWLN: the cursor to column 0 of the next row (29 is followed by 1),
; and that row cleared to spaces. Uses RB, RC, RF, M(R2).
NEWLN:  GHI R7
        ADI 1
        PHI R7
        XRI 30
        BNZ NL1
        LDI 1
        PHI R7
NL1:    LDI 0
        PLO R7
        SEP R4
        .db HIGH(CELL), LOW(CELL)
        LDI 0
        SEP R4
        .db HIGH(SETADDR), LOW(SETADDR)
        LDI 80
        PLO RB
NL2:    LDI 0x20                ; ' '
        STR R2
        OUT 2
        DEC R2
        LDI PAPER
        STR R2
        OUT 2
        DEC R2
        DEC RB
        GLO RB
        BNZ NL2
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
