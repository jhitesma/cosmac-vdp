; ex4-speed.asm (chapter 17, exercise 4): TRAIL with a speed-up every
; round: 8 frames a move in the first, one fewer in each round after,
; never fewer than 3. Otherwise TRAIL as it was.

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
FIRST   = 8                     ; frames a move in round 1
FASTEST = 3                     ; and at the most
PSTART  = GRID + 10 * 64 + 5    ; you: row 10, column 5, heading right
CSTART  = GRID + 20 * 64 + 34   ; the 1802: row 20, column 34, left

; variables (offsets in page 0x78)
V_FRAME = 0                     ; frame counter
V_KEYB  = 1                     ; INP 4 as last seen
V_INPRV = 2                     ; IN as last seen
V_QN    = 3                     ; turns waiting (0-2)
V_Q0    = 4
V_Q1    = 5
V_TIMER = 6                     ; frames to the next move
V_DIR   = 7                     ; your cycle: direction,
V_HEADH = 8                     ; head (grid pointer),
V_HEADL = 9
V_NEXTH = 10                    ; the cell it moves into,
V_NEXTL = 11
V_TRAIL = 12                    ; its trail's type
V_CDIR  = 13                    ; the 1802's cycle, the same six bytes
V_CHEADH = 14
V_CHEADL = 15
V_CNEXTH = 16
V_CNEXTL = 17
V_CTRAIL = 18
V_DIRTY = 19                    ; fields to redraw: 1 your score,
V_MSG   = 20                    ; 2 the 1802's, 4 the message (its address)
V_USED  = 21                    ; 1 once the field has been played on
V_SPEED = 22                    ; frames a move this round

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
        LDI V_SPEED             ; NEWRND takes one off before round 1
        PLO RD
        LDI FIRST + 1
        STR RD
        LDI HIGH(NEXTP)         ; R0: a step on the grid, R1: draw a cell
        PHI R0
        LDI LOW(NEXTP)
        PLO R0
        LDI HIGH(DRAWP)
        PHI R1
        LDI LOW(DRAWP)
        PLO R1
        LDI HIGH(INITREGS)      ; layers, palette, tiles, library
        PHI RA
        LDI LOW(INITREGS)
        PLO RA
        SEP R4
        .db HIGH(WREGS), LOW(WREGS)
        SEP R4
        .db HIGH(CLEAR), LOW(CLEAR)
        LDI HIGH(T_BAR)         ; the bar: names and scores
        PHI R8
        LDI LOW(T_BAR)
        PLO R8
        SEP R4
        .db HIGH(TEXTS), LOW(TEXTS)
        SEP R4
        .db HIGH(SHOWSC), LOW(SHOWSC)
        SEP R4
        .db HIGH(NEWRND), LOW(NEWRND)
        LDI LOW(M_START)
        LBR OV4

        .page
WAIT:   SEP R4                  ; between rounds: until IN
        .db HIGH(WAITVB), LOW(WAITVB)
        LDI V_DIRTY
        PLO RD
        LDN RD
        BZ WT1
        SEP R4
        .db HIGH(STATUS1), LOW(STATUS1)
WT1:    SEP R4
        .db HIGH(INEDGE), LOW(INEDGE)
        BZ WAIT
        LDI V_USED              ; a fresh field, unless this one is
        PLO RD
        LDN RD
        BZ WT2
        SEP R4
        .db HIGH(NEWRND), LOW(NEWRND)
WT2:    LDI V_USED
        PLO RD
        LDI 1
        STR RD
        LDI V_FRAME             ; the frame IN came on, into the seed
        PLO RD
        LDN RD
        STR R2
        LDI HIGH(SEED)
        PHI RA
        LDI LOW(SEED) + 1
        PLO RA
        LDN RA
        XOR
        ORI 1                   ; never a seed of 0
        STR RA
        LDI LOW(M_NONE)         ; take the message away
        SEP R4
        .db HIGH(SETMSG), LOW(SETMSG)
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
PL1:    LDI V_DIRTY             ; a field to redraw: one a frame
        PLO RD
        LDN RD
        BZ PL2
        SEP R4
        .db HIGH(STATUS1), LOW(STATUS1)
PL2:    LDI V_TIMER
        PLO RD
        LDN RD
        SMI 1
        STR RD
        BNZ PLAY
        LDI V_SPEED
        PLO RD
        LDN RD
        PLO RE
        LDI V_TIMER
        PLO RD
        GLO RE
        STR RD
        SEP R4
        .db HIGH(MOVE), LOW(MOVE)
        BZ PLAY

OVER:   PLO RC                  ; who crashed: 1 you, 2 the 1802, 3 both
        XRI 3
        BZ OV3
        GLO RC
        XRI 1
        BZ OV2
        LDI HIGH(S_YOU)         ; the 1802 crashed: your round
        PHI RA
        LDI LOW(S_YOU) + 4
        PLO RA
        SEP R4
        .db HIGH(INCD), LOW(INCD)
        LDI 1
        SEP R4
        .db HIGH(DIRTY), LOW(DIRTY)
        LDI LOW(M_YOU)
        BR OV4
OV2:    LDI HIGH(S_CPU)         ; you crashed: the 1802's round
        PHI RA
        LDI LOW(S_CPU) + 4
        PLO RA
        SEP R4
        .db HIGH(INCD), LOW(INCD)
        LDI 2
        SEP R4
        .db HIGH(DIRTY), LOW(DIRTY)
        LDI LOW(M_CPU)
        BR OV4
OV3:    LDI LOW(M_DRAW)         ; both: nobody's
OV4:    SEP R4
        .db HIGH(SETMSG), LOW(SETMSG)
        SEP R4
        .db HIGH(SHOWSC), LOW(SHOWSC)
        SEP R4                  ; IN held now is not a press
        .db HIGH(INEDGE), LOW(INEDGE)
        LBR WAIT

        .page
; MOVE: one move of both cycles. D = who crashed: 0 nobody, 1 you,
; 2 the 1802, 3 both. Uses R8, R9, RA-RC.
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
MV1:    LDI V_HEADH             ; your next cell
        PLO RD
        LDA RD
        PHI R9
        LDN RD
        PLO R9
        LDI V_DIR
        PLO RD
        LDN RD
        SEP R0
        LDI V_NEXTH
        PLO RD
        GHI R9
        STR RD
        INC RD
        GLO R9
        STR RD
        SEP R4                  ; the 1802's
        .db HIGH(THINK), LOW(THINK)
        LDI 0                   ; RC.0 = who crashes
        PLO RC
        LDI V_NEXTH
        PLO RD
        LDA RD
        PHI R9
        LDN RD
        PLO R9
        LDN R9
        BZ MV2
        LDI 1
        PLO RC
MV2:    LDI V_CNEXTH
        PLO RD
        LDA RD
        PHI R9
        LDN RD
        PLO R9
        LDN R9
        BZ MV3
        GLO RC
        ORI 2
        PLO RC
MV3:    LDI V_DIR               ; your cycle
        PLO RB
        GLO RC
        ANI 1
        BNZ MV4
        SEP R4
        .db HIGH(ADV), LOW(ADV)
        BR MV5
MV4:    SEP R4
        .db HIGH(SMASH), LOW(SMASH)
MV5:    LDI V_CDIR              ; the 1802's
        PLO RB
        GLO RC
        ANI 2
        BNZ MV6
        SEP R4
        .db HIGH(ADV), LOW(ADV)
        BR MV7
MV6:    SEP R4
        .db HIGH(SMASH), LOW(SMASH)
MV7:    GLO RC
        SEP R5

; THINK: the 1802 looks one cell ahead. If that is not floor it turns
; left or right, to whichever is floor (RAND picks when both are).
; Sets V_CDIR and V_CNEXT. Uses R8, R9, RB, RC.
THINK:  LDI V_CDIR
        PLO RD
        LDN RD
        PLO RC                  ; its direction
        SEP R4
        .db HIGH(CHEAD9), LOW(CHEAD9)
        GLO RC
        SEP R0
        LDN R9
        BZ TK7                  ; floor ahead: on it goes
        SEP R4
        .db HIGH(CHEAD9), LOW(CHEAD9)
        GLO RC
        ADI 3                   ; to its left
        SEP R0
        LDN R9
        PLO R8
        SEP R4
        .db HIGH(CHEAD9), LOW(CHEAD9)
        GLO RC
        ADI 1                   ; to its right
        SEP R0
        LDN R9
        PHI R8
        GLO R8
        BNZ TK5                 ; left is not floor: right
        GHI R8
        BNZ TK4                 ; right is not floor: left
        SEP R4
        .db HIGH(RAND), LOW(RAND)
        SHR
        BDF TK5                 ; both are: a coin
TK4:    GLO RC
        ADI 3
        BR TK6
TK5:    GLO RC
        ADI 1
TK6:    ANI 3
        PLO RC
        LDI V_CDIR
        PLO RD
        GLO RC
        STR RD
        SEP R4
        .db HIGH(CHEAD9), LOW(CHEAD9)
        GLO RC
        SEP R0
TK7:    LDI V_CNEXTH
        PLO RD
        GHI R9
        STR RD
        INC RD
        GLO R9
        STR RD
        SEP R5

; CHEAD9: R9 = the 1802's head
CHEAD9: LDI V_CHEADH
        PLO RD
        LDA RD
        PHI R9
        LDN RD
        PLO R9
        SEP R5

; ADV: the cycle whose six bytes start at offset RB.0 moves into its
; next cell: its head becomes trail, the next cell its head. Uses R9.
ADV:    GLO RB
        ADI 1
        PLO RD
        LDA RD
        PHI R9
        LDN RD
        PLO R9                  ; the head
        GLO RB
        ADI 5
        PLO RD
        LDN RD                  ; becomes trail
        STR R9
        SEP R1
        GLO RB
        ADI 3
        PLO RD
        LDA RD
        PHI R9
        LDN RD
        PLO R9                  ; the next cell
        GLO RB
        ADI 5
        PLO RD
        LDN RD
        ADI 2                   ; becomes the head: trail type + 2
        STR R9
        SEP R1
        GLO RB
        ADI 1
        PLO RD
        GHI R9
        STR RD
        INC RD
        GLO R9
        STR RD
        SEP R5

; SMASH: the cycle at RB.0 has crashed: its head becomes a crash.
; Uses R9.
SMASH:  GLO RB
        ADI 1
        PLO RD
        LDA RD
        PHI R9
        LDN RD
        PLO R9
        LDI CRASH
        STR R9
        SEP R1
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

        .page
; NEWRND: a new round: the field and both cycles in the grid and on
; the screen, the variables from ROUND0. Uses R7-R9, RA, RC.
NEWRND: SEP R4
        .db HIGH(FIELD), LOW(FIELD)
        LDI HIGH(ROUND0)        ; V_QN to V_CTRAIL
        PHI RA
        LDI LOW(ROUND0)
        PLO RA
        LDI V_QN
        PLO RD
NR1:    LDA RA
        STR RD
        INC RD
        GLO RD
        XRI V_CTRAIL + 1
        BNZ NR1
        LDI HIGH(PSTART)
        PHI R9
        LDI LOW(PSTART)
        PLO R9
        LDI PHEAD
        STR R9
        LDI HIGH(CSTART)
        PHI R9
        LDI LOW(CSTART)
        PLO R9
        LDI CHEAD
        STR R9
        SEP R4
        .db HIGH(CLEARM), LOW(CLEARM)
        SEP R4
        .db HIGH(DRAWALL), LOW(DRAWALL)
        LDI V_SPEED             ; a frame faster than the last round,
        PLO RD
        LDN RD
        SMI FASTEST + 1
        BNF NR2                 ; down to FASTEST
        LDN RD
        SMI 1
        STR RD
NR2:    LDN RD
        PLO RE
        LDI V_TIMER
        PLO RD
        GLO RE
        STR RD
        SEP R5

; CLEARM: fill layer 0's map with floor and set the blitter for
; metacells again (CLEAR without the text). Uses RA, RF.
CLEARM: SEP R4
        .db HIGH(BWAIT), LOW(BWAIT)
        LDI HIGH(MAPCLR)
        PHI RA
        LDI LOW(MAPCLR)
        PLO RA
        SEP R4
        .db HIGH(WREGS), LOW(WREGS)
        SEP R4
        .db HIGH(BWAIT), LOW(BWAIT)
        INC RA                  ; on past the 0xFF to CELLREGS
        SEP R4
        .db HIGH(WREGS), LOW(WREGS)
        SEP R5

; DRAWALL: draw every cell of the grid that is not floor (the map is
; all floor). Uses R9, RC, and what DRAWP uses.
DRAWALL:
        LDI HIGH(GRID)
        PHI R9
        LDI LOW(GRID)
        PLO R9
        LDI 30
        PLO RC                  ; rows to go
DA1:    LDN R9
        BZ DA2
        SEP R1
DA2:    INC R9
        GLO R9
        ANI 0x3F
        XRI 40
        BNZ DA1
        GLO R9                  ; past the 24 unused bytes of the row
        ADI 24
        PLO R9
        GHI R9
        ADCI 0
        PHI R9
        DEC RC
        GLO RC
        BNZ DA1
        SEP R5

; STATUS1: draw one field that has changed (V_DIRTY bit 0 your score,
; bit 1 the 1802's, bit 2 the message), and clear its bit.
; Uses R8, RC, RE, RF.
STATUS1:
        LDI V_DIRTY
        PLO RD
        LDN RD
        BZ SU9
        SHR
        BNF SU2
        LDN RD
        ANI 0xFE
        STR RD
        LDI HIGH(S_YOU)
        PHI R8
        LDI LOW(S_YOU)
        PLO R8
        BR SU5
SU2:    SHR
        BNF SU3
        LDN RD
        ANI 0xFD
        STR RD
        LDI HIGH(S_CPU)
        PHI R8
        LDI LOW(S_CPU)
        PLO R8
        BR SU5
SU3:    LDN RD
        ANI 0xFB
        STR RD
        LDI V_MSG
        PLO RD
        LDN RD
        PLO R8
        LDI HIGH(M_NONE)        ; every message is in M_NONE's page
        PHI R8
SU5:    SEP R4
        .db HIGH(TEXT), LOW(TEXT)
SU9:    SEP R5

; DIRTY: mark the fields in D to be redrawn
DIRTY:  STR R2
        LDI V_DIRTY
        PLO RD
        LDN RD
        OR
        STR RD
        SEP R5

; SETMSG: the message is the one at M_NONE's page, D; redraw it
SETMSG: PLO RE
        LDI V_MSG
        PLO RD
        GLO RE
        STR RD
        LDI 4
        SEP R4
        .db HIGH(DIRTY), LOW(DIRTY)
        SEP R5

; SHOWSC: the hex display shows the last digits of the scores
SHOWSC: LDI HIGH(S_YOU)
        PHI RA
        LDI LOW(S_YOU) + 4
        PLO RA
        LDN RA
        SHL
        SHL
        SHL
        SHL
        STR R2
        LDI HIGH(S_CPU)
        PHI RA
        LDI LOW(S_CPU) + 4
        PLO RA
        LDN RA
        ANI 0x0F
        OR
        STR R2
        OUT 4
        DEC R2
        SEP R5

        .page
; TEXT: write the record at R8 = [row, column, attribute, characters,
; 0] on the text layer; R8 is left past the 0. Uses RC, RE, RF.
TEXT:   LDA R8
        PLO RE                  ; the row
        LDI 0
        PHI RC
        PLO RC
TX1:    GLO RE                  ; RC = row x 160
        BZ TX2
        GLO RC
        ADI 160
        PLO RC
        GHI RC
        ADCI 0
        PHI RC
        DEC RE
        BR TX1
TX2:    LDA R8                  ; + column x 2
        SHL
        STR R2
        GLO RC
        ADD
        PLO RC
        GHI RC
        ADCI 0
        PHI RC
        LDA R8
        PLO RE                  ; the attribute
        LDI 0                   ; the text map is at 0x00000
        SEP R4
        .db HIGH(SETADDR), LOW(SETADDR)
TX3:    LDA R8
        BZ TX4
        STR R2
        OUT 2
        DEC R2
        GLO RE
        STR R2
        OUT 2
        DEC R2
        BR TX3
TX4:    SEP R5

; TEXTS: TEXT for each record at R8, up to a 0xFF
TEXTS:  LDN R8
        XRI 0xFF
        BZ TS9
        SEP R4
        .db HIGH(TEXT), LOW(TEXT)
        BR TEXTS
TS9:    SEP R5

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

        .page
; DRAWP: draw grid cell R9 as the grid has it: DRAWG and DRAWC made
; one routine, entered by the fast call SEP R1 and left by SEP R3 (it
; makes no calls). Uses R7, RE, RF.
        SEP R3
DRAWP:  GLO R9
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
        PLO RE                  ; the type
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
DP1:    INP 3                   ; a write while BUSY would be lost
        ANI BUSY
        BNZ DP1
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
        BR DRAWP-1

; ---- From snake.asm, unchanged
; R9 = the cell next to R9 in direction D.  SEP R0, back by SEP R3; uses RB.
        SEP R3
NEXTP:  ANI 3
        ADI LOW(DTAB)
        PLO RB
        LDI HIGH(DTAB)
        PHI RB
        SEX RB
        GLO R9
        ADD
        PLO R9
        INC RB
        INC RB
        INC RB
        INC RB
        GHI R9
        ADC
        PHI R9
        SEX R2
        BR NEXTP-1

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
; INCD: add one to the ASCII digit at RA, carrying left while there are
; digits ('9' + 1 is '0' and one more to the left). RA moves left with
; each carry. (SNAKE's INCD, unchanged.)
INCD:   LDN RA
        ADI 1
        STR RA
        XRI 0x3A
        BNZ ID9
        LDI 0x30
        STR RA
        DEC RA
        LDN RA
        SMI 0x30
        BNF ID9
        SMI 10
        BDF ID9
        BR INCD
ID9:    SEP R5

        .page
DTAB:   .db 0xC0, 0x01, 0x40, 0xFF      ; grid step, low: up right down left
        .db 0xFF, 0x00, 0x00, 0xFF      ;            high
KEYTAB: .db 0xFF, 2, 0xFF, 0xFF, 3, 0xFF, 1, 0xFF   ; key -> direction
        .db 0xFF, 0, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF
ROUND0: .db 0, 0, 0, 0          ; no turns waiting; the timer
        .db 1, HIGH(PSTART), LOW(PSTART), 0, 0, PTRAIL
        .db 3, HIGH(CSTART), LOW(CSTART), 0, 0, CTRAIL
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

        .page
T_BAR:  .db 0, 2, 0x0F, "YOU", 0
        .db 0, 37, 0x0F, "TRAIL", 0
        .db 0, 70, 0x0F, "1802", 0
S_YOU:  .db 0, 6, 0x0E, "00", 0 ; rounds won, in ASCII digits
S_CPU:  .db 0, 75, 0x0B, "00", 0
        .db 0xFF
M_NONE: .db 14, 28, 0x0F, "                        ", 0  ; all transparent
M_START:
        .db 14, 28, 0x4F, "    PRESS IN TO RIDE    ", 0
M_YOU:  .db 14, 28, 0x4E, "   YOU WIN - PRESS IN   ", 0
M_CPU:  .db 14, 28, 0x4B, "THE 1802 WINS - PRESS IN", 0
M_DRAW: .db 14, 28, 0x4F, "   A DRAW - PRESS IN    ", 0
