; ride.asm (chapter 17): one light cycle on the field, steered with
; 9 4 6 1 (up, left, right, down). It moves a cell every 6 frames and
; leaves a trail; the display counts the cells it has ridden, in hex.
; A crash stops it; IN starts a new ride.

GRID    = 0x7000                ; 30 rows of 64 bytes, a byte a cell
VARS    = 0x7800                ; the variables' page: RD.1 = 0x78
MAP     = 0x04000               ; layer 0's map in VRAM, 80 x 60 entries
LIBRARY = 0x09000               ; the metacell library, 8 bytes a type
TILES   = 0x10000               ; tile patterns, 2 bpp, 16 bytes each
FLOOR   = 0                     ; cell types: the grid's bytes and the
WALL    = 1                     ; library's entries
PTRAIL  = 2
CTRAIL  = 3
PHEAD   = 4
CHEAD   = 5
CRASH   = 6
BAR     = 7
SPEED   = 6                     ; frames a move
START   = GRID + 15 * 64 + 5    ; row 15, column 5, heading right

; variables (offsets in page 0x78)
V_FRAME = 0                     ; frame counter
V_KEYB  = 1                     ; INP 4 as last seen
V_INPRV = 2                     ; IN as last seen
V_QN    = 3                     ; turns waiting (0-2)
V_Q0    = 4
V_Q1    = 5
V_DIR   = 6                     ; direction now: 0 up 1 right 2 down 3 left
V_HEADH = 7                     ; the head (grid pointer)
V_HEADL = 8
V_TIMER = 9                     ; frames to the next move
V_LEN   = 10                    ; cells ridden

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

MAIN:   LDI HIGH(VARS)          ; clear the variables
        PHI RA
        LDI 0
        PLO RA
CL1:    LDI 0
        STR RA
        INC RA
        GLO RA
        BNZ CL1
        LDI HIGH(VARS)          ; RD.1 = the variables' page, for good
        PHI RD
        LDI HIGH(INITREGS)      ; layers, palette, tiles, library
        PHI RA
        LDI LOW(INITREGS)
        PLO RA
        SEP R4
        .db HIGH(WREGS), LOW(WREGS)
NEW:    SEP R4                  ; a new ride
        .db HIGH(CLEAR), LOW(CLEAR)
        SEP R4
        .db HIGH(FIELD), LOW(FIELD)
        LDI HIGH(START)
        PHI R9
        LDI LOW(START)
        PLO R9
        LDI PHEAD
        STR R9
        SEP R4
        .db HIGH(DRAWALL), LOW(DRAWALL)
        LDI V_QN                ; QN, Q0, Q1, DIR, HEAD, TIMER, LEN
        PLO RD
        LDI 0
        STR RD
        INC RD
        INC RD
        INC RD
        LDI 1
        STR RD
        INC RD
        LDI HIGH(START)
        STR RD
        INC RD
        LDI LOW(START)
        STR RD
        INC RD
        LDI SPEED
        STR RD
        INC RD
        LDI 0
        STR RD
        STR R2
        OUT 4                   ; the display: 00
        DEC R2
        SEP R4                  ; the key byte now is not a key
        .db HIGH(KEYED), LOW(KEYED)

PLAY:   SEP R4
        .db HIGH(WAITVB), LOW(WAITVB)
        SEP R4
        .db HIGH(KEYED), LOW(KEYED)
        BZ PL1
        SMI 1
        SEP R4
        .db HIGH(TURN), LOW(TURN)
PL1:    LDI V_TIMER
        PLO RD
        LDN RD
        SMI 1
        STR RD
        BNZ PLAY
        LDI SPEED
        STR RD
        SEP R4
        .db HIGH(MOVE), LOW(MOVE)
        BZ PLAY
OVER:   SEP R4                  ; crashed: wait for IN
        .db HIGH(INEDGE), LOW(INEDGE)
OV1:    SEP R4
        .db HIGH(WAITVB), LOW(WAITVB)
        SEP R4
        .db HIGH(INEDGE), LOW(INEDGE)
        BZ OV1
        LBR NEW

; MOVE: one move. D = 0, or 1 if the cycle crashed. Uses R7-R9, RA-RC.
MOVE:   LDI V_QN                ; a queued turn
        PLO RD
        LDN RD
        BZ MV1
        SMI 1
        STR RD
        LDI V_Q0
        PLO RD
        LDA RD
        PLO RE
        LDN RD                  ; Q1 moves up
        DEC RD
        STR RD
        LDI V_DIR
        PLO RD
        GLO RE
        STR RD
MV1:    LDI V_HEADH             ; R9 = the cell ahead
        PLO RD
        LDA RD
        PHI R9
        LDN RD
        PLO R9
        LDI V_DIR
        PLO RD
        LDN RD
        SEP R4
        .db HIGH(STEP), LOW(STEP)
        LDN R9
        LBNZ MV3                ; not floor: a crash
        LDI PHEAD               ; the new head
        STR R9
        SEP R4
        .db HIGH(DRAWG), LOW(DRAWG)
        GHI R9
        PHI RC
        GLO R9
        PLO RC
        LDI V_HEADH             ; the old head becomes trail
        PLO RD
        LDA RD
        PHI R9
        LDN RD
        PLO R9
        LDI PTRAIL
        STR R9
        SEP R4
        .db HIGH(DRAWG), LOW(DRAWG)
        LDI V_HEADH
        PLO RD
        GHI RC
        STR RD
        INC RD
        GLO RC
        STR RD
        LDI V_LEN               ; one more cell, on the display
        PLO RD
        LDN RD
        ADI 1
        STR RD
        STR R2
        OUT 4
        DEC R2
        LDI 0
        SEP R5
MV3:    LDI V_HEADH             ; the head is where it crashed
        PLO RD
        LDA RD
        PHI R9
        LDN RD
        PLO R9
        LDI CRASH
        STR R9
        SEP R4
        .db HIGH(DRAWG), LOW(DRAWG)
        LDI 1
        SEP R5

; TURN: a key typed in play, D = the key. 9 4 6 1 join the queue of
; turns waiting, two at most; a turn back onto the trail is dropped.
; (SNAKE's TURN, without its pause.) Uses RA, RE, RF.
TURN:   ADI LOW(KEYTAB)
        PLO RA
        LDI HIGH(KEYTAB)
        PHI RA
        LDN RA
        PLO RE
        XRI 0xFF
        BZ TU9
        LDI V_QN                ; the last direction: queued, or now
        PLO RD
        LDN RD
        PLO RF
        BZ TU2
        ADI V_Q0 - 1
        PLO RD
        BR TU3
TU2:    LDI V_DIR
        PLO RD
TU3:    LDN RD
        STR R2
        GLO RE
        XOR
        BZ TU9                  ; the same: nothing to do
        XRI 2
        BZ TU9                  ; back on itself: no
        GLO RF
        XRI 2
        BZ TU9                  ; queue full
        GLO RF
        ADI V_Q0
        PLO RD
        GLO RE
        STR RD
        LDI V_QN
        PLO RD
        LDN RD
        ADI 1
        STR RD
TU9:    SEP R5

; STEP: R9 = the cell next to R9 in direction D, by the table DTAB of
; steps -64, +1, +64, -1 (up, right, down, left). Uses RB.
STEP:   ANI 3
        ADI LOW(DTAB)
        PLO RB
        LDI HIGH(DTAB)
        PHI RB
        SEX RB
        GLO R9
        ADD
        PLO R9
        INC RB                  ; the high bytes, four on
        INC RB
        INC RB
        INC RB
        GHI R9
        ADC
        PHI R9
        SEX R2
        SEP R5

; DRAWG: draw grid cell R9 as the grid has it. Uses R7, RE, RF.
DRAWG:  GLO R9
        ANI 0x3F
        PLO R7                  ; the column: the low six bits
        GHI R9
        SMI HIGH(GRID)
        SHL
        SHL
        STR R2                  ; four rows to a page of the grid
        GLO R9
        SHR
        SHR
        SHR
        SHR
        SHR
        SHR
        OR
        PHI R7                  ; the row
        LDN R9
        SEP R4
        .db HIGH(DRAWC), LOW(DRAWC)
        SEP R5

        .page
; CLEAR: fill the text map and layer 0's map with 0, which is
; transparent text and floor; then set the blitter for metacells.
CLEAR:  SEP R4
        .db HIGH(BWAIT), LOW(BWAIT)
        LDI HIGH(TXTCLR)
        PHI RA
        LDI LOW(TXTCLR)
        PLO RA
        SEP R4
        .db HIGH(WREGS), LOW(WREGS)
        SEP R4
        .db HIGH(BWAIT), LOW(BWAIT)
        INC RA                  ; on past the 0xFF to MAPCLR
        SEP R4
        .db HIGH(WREGS), LOW(WREGS)
        SEP R4
        .db HIGH(BWAIT), LOW(BWAIT)
        INC RA                  ; and to CELLREGS
        SEP R4
        .db HIGH(WREGS), LOW(WREGS)
        SEP R5

; FIELD: the grid of a new round: row 0 the bar, a wall round rows
; 1-29, floor inside, 0 in the unused columns 40-63. Uses R7, RA.
FIELD:  LDI HIGH(GRID)
        PHI RA
        LDI LOW(GRID)
        PLO RA
        LDI 0
        PHI R7                  ; R7.1 = the row
FD1:    LDI 0
        PLO R7                  ; R7.0 = the column
FD2:    GLO R7
        SMI 40
        BDF FD5                 ; columns 40-63 are not on the screen
        GHI R7
        BZ FD6                  ; row 0
        XRI 1
        BZ FD7                  ; row 1
        GHI R7
        XRI 29
        BZ FD7                  ; row 29
        GLO R7
        BZ FD7                  ; column 0
        XRI 39
        BZ FD7                  ; column 39
FD5:    LDI FLOOR
        BR FD8
FD6:    LDI BAR
        BR FD8
FD7:    LDI WALL
FD8:    STR RA
        INC RA
        INC R7
        GLO R7
        XRI 64
        BNZ FD2
        GHI R7
        ADI 1
        PHI R7
        XRI 30
        BNZ FD1
        SEP R5

; DRAWALL: draw every cell of the grid that is not floor (CLEAR has
; made the map all floor). Uses R7, RA, RE, RF.
DRAWALL:
        LDI HIGH(GRID)
        PHI RA
        LDI LOW(GRID)
        PLO RA
        LDI 0
        PHI R7
DA1:    LDI 0
        PLO R7
DA2:    LDN RA
        BZ DA3
        SEP R4
        .db HIGH(DRAWC), LOW(DRAWC)
DA3:    INC RA
        INC R7
        GLO R7
        XRI 40
        BNZ DA2
        GLO RA                  ; past the 24 unused bytes of the row
        ADI 24
        PLO RA
        GHI RA
        ADCI 0
        PHI RA
        GHI R7
        ADI 1
        PHI R7
        XRI 30
        BNZ DA1
        SEP R5

        .page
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

; ---- From snake.asm, unchanged: the variables' page versions
; Wait for the start of the next vertical blank; count frames
WAITVB: INP 3
        SHL
        BDF WAITVB
WV2:    INP 3
        SHL
        BNF WV2
        LDI V_FRAME
        PLO RD
        LDN RD
        ADI 1
        STR RD
        SEP R5

; Wait while the blitter runs
BWAIT:  INP 3
        ANI 0x40
        BNZ BWAIT
        SEP R5

; Did the keypad byte change?  D = the key + 1 if so, else 0
KEYED:  INP 4
        PLO RE
        LDI V_KEYB
        PLO RD
        LDN RD
        STR R2
        GLO RE
        STR RD
        XOR
        BZ KD9
        GLO RE
        ANI 0x0F
        ADI 1
KD9:    SEP R5

; Was IN pressed since last time?  D = 1 if so
INEDGE: LDI 0
        B4 IE1
        BR IE2
IE1:    LDI 1
IE2:    PLO RE
        LDI V_INPRV
        PLO RD
        LDN RD
        XRI 1
        STR R2
        GLO RE
        STR RD
        AND
        SEP R5

        .page
DTAB:   .db 0xC0, 0x01, 0x40, 0xFF      ; grid step, low: up right down left
        .db 0xFF, 0x00, 0x00, 0xFF      ;            high
KEYTAB: .db 0xFF, 2, 0xFF, 0xFF, 3, 0xFF, 1, 0xFF   ; key -> direction
        .db 0xFF, 0, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF
BLK:    .db BLT_SRC, 0, HIGH(LIBRARY), LIBRARY >> 16, 0, 0, MAP >> 16, BLT_OP, 1

INITREGS:
        .db CTRL, 1, 0x80       ; reset the registers and palette
        .db L0 + TYPE, 16       ; layer 0: the field
        .db 0x07, 0x00          ; tiles at 2 bpp, scale x1
        .db LOW(MAP), HIGH(MAP), MAP >> 16
        .db LOW(TILES >> 8), HIGH(TILES >> 8)
        .db 160, 0              ; STRIDE: 80 entries a map row
        .db 0, 0, 0, 0          ; no scrolling
        .db 0x40                ; PAL_OFFSET: bank b at 0x40 + 4 b
        .db 60, 0               ; ROWS
        .db L1 + TYPE, 1, 0x32  ; layer 1: text, 0 transparent
        .db PAL_INDEX, 1, 0x40
        .db PAL_DATA, 96        ; banks 0-7, four colors each
        .db 0x06, 0x0A, 0x16, 0x26, 0x3A, 0x60, 0, 0, 0, 0, 0, 0
        .db 0x06, 0x0A, 0x16, 0x30, 0x34, 0x40, 0x60, 0x68, 0x7C, 0xA8, 0xB0, 0xC4
        .db 0x06, 0x0A, 0x16, 0x00, 0x38, 0x48, 0x00, 0x90, 0xB0, 0x70, 0xE8, 0xFF
        .db 0x06, 0x0A, 0x16, 0x48, 0x1C, 0x00, 0xC0, 0x58, 0x00, 0xFF, 0xB8, 0x50
        .db 0x06, 0x0A, 0x16, 0x00, 0x90, 0xB0, 0x90, 0xF0, 0xFF, 0xFF, 0xFF, 0xFF
        .db 0x06, 0x0A, 0x16, 0xC0, 0x58, 0x00, 0xFF, 0xC8, 0x60, 0xFF, 0xFF, 0xFF
        .db 0x06, 0x0A, 0x16, 0x60, 0x00, 0x00, 0xE0, 0x20, 0x20, 0xFF, 0xE0, 0x40
        .db 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
        .db ADDR0, 3, LOW(TILES), HIGH(TILES), TILES >> 16
        .db VDATA0, 32          ; tile 0, the floor: one dot
        .db 0b01000000, 0b00000000
        .db 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
        .db 0b00010101, 0b01010101      ; tile 1, a quarter of a block
        .db 0b01111111, 0b11111111
        .db 0b01111010, 0b10101010
        .db 0b01111010, 0b10101010
        .db 0b01111010, 0b10101010
        .db 0b01111010, 0b10101010
        .db 0b01111010, 0b10101010
        .db 0b01111010, 0b10101010
        .db ADDR0, 3, LOW(LIBRARY), HIGH(LIBRARY), LIBRARY >> 16
        .db VDATA0, 64          ; the library: four map entries a type
        .db 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00  ; floor
        .db 0x01, 0x10, 0x01, 0x14, 0x01, 0x18, 0x01, 0x1C  ; wall
        .db 0x01, 0x20, 0x01, 0x24, 0x01, 0x28, 0x01, 0x2C  ; your trail
        .db 0x01, 0x30, 0x01, 0x34, 0x01, 0x38, 0x01, 0x3C  ; the 1802's
        .db 0x01, 0x40, 0x01, 0x44, 0x01, 0x48, 0x01, 0x4C  ; your head
        .db 0x01, 0x50, 0x01, 0x54, 0x01, 0x58, 0x01, 0x5C  ; the 1802's
        .db 0x01, 0x60, 0x01, 0x64, 0x01, 0x68, 0x01, 0x6C  ; a crash
        .db 0x00, 0x70, 0x00, 0x70, 0x00, 0x70, 0x00, 0x70  ; the bar
        .db BLT_SSTRIDE, 4, 4, 0, 160, 0        ; library rows 4 bytes apart
        .db 0xFF
TXTCLR: .db BLT_DST, 7, 0, 0, 0, 160, 0, 30, 0  ; the text map, 160 x 30
        .db BLT_VALUE, 2, 0, 0  ; 0, and BLT_OP 0: fill
        .db 0xFF
MAPCLR: .db BLT_DST, 7, LOW(MAP), HIGH(MAP), MAP >> 16, 160, 0, 60, 0
        .db BLT_VALUE, 2, 0, 0
        .db 0xFF
CELLREGS:
        .db BLT_W, 4, 4, 0, 2, 0                ; a metacell: 4 bytes x 2 rows
        .db 0xFF
