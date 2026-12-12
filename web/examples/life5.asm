; Demo: LIFE-5, colour Life in ReGIS on Q at 4800 baud, for a 32K Elf II
; =====================================================================
;  LIFE-5  colour Life in ReGIS on Q  --  for a 32K Elf II at 1.79 MHz
;  The card's Q terminal (SPEC §3.5) draws it: no card on the bus, only
;  Q (the TXS0108E breakout carries it).  4800 baud, 8N1, inverted.
;  Field: 64 x 32 cells, torus, each cell 10 x 15 pixels.
; =====================================================================
;  How
;  - Life is LIFE-4's engine (jhitesma/cosmac-color-life): 8 cells a
;    byte with bit-sliced adders, empty neighbourhoods skipped.  Its
;    RENDER, instead of writing VRAM, queues each changed byte.
;  - Only births and deaths go out: a move and a 2-byte macrograph call
;    (@A draws a cell, @B erases one).  ReGIS addresses cells, not
;    pixels: S(A[0,0][63,31]), so a move is a pixel-vector digit (one
;    cell, any of 8 directions), [+dx] or [x,y], whichever is shortest.
;    Every macrograph ends by opening a P command, so the next move
;    goes straight out.
;  - Ages live in the colour map, as LIFE-4 keeps them in the palette:
;    a cell is drawn in index 1-8 by the generation it was born in
;    (mod 8), and one 2-byte call a generation (@E..@L) rotates the map:
;    1 green, 2 yellow, 3-4 red, 5-8 violet.  At 9 a cell is repainted
;    once into index 9 (aqua), at 16 into 10 (white): each cell's birth
;    slot is kept in RAM (BIRTH) and scanned for them.
;  - The counter is text on the card's text layer over the picture
;    (leave ReGIS, CR, four digits, back in); the Elf's hex display
;    shows its last two digits.
;  Keypad (as LIFE-0, the rules of cosmac-color-life): a digit on the
;  switches (INP 4), then IN (EF4):
;   0 counter on/off   1 new soup   2 background: blue, black, green,
;   red   3 colour on/off (off: every live cell white)   4-F reserved
;  Memory (RAM from 0000): code and tables 0000-1FFF, bitmaps 2000 and
;  2200 (10 bytes a row with ghost bytes, 34 rows), sum caches 2400-28FF,
;  queue 2900-2BFF, variables 2F00, birth slots 3000-37FF.  Leaves
;  cosmac-loader's stage 2 (7F8F-7FFF) alone.
;  Registers
;   compute (LIFE-4's): R0 temp, R1 RENDER PC, R2 -> scratch (X), R3 PC,
;   R4 POLL PC, R5 -> VARS, R6-RF the engine
;   send: R0 subroutine PC (MOVE, PUTS), R1 their pointer, R6 queue,
;   R7 entry, R9 bit count, RA BIRTH scan, RB putc0 PC (returns to R0),
;   RC putc3 PC (returns to R3), RD RE RF putc's
; =====================================================================

N       = 3             ; putc: 14 + 3N instructions a bit, 4863 baud at 1.79 MHz
WB      = 8             ; bytes of cells a row
H       = 32            ; rows
RS      = 10            ; RAM bytes a row (WB + 2 ghost bytes)

BUFA    = 0x2000
BUFB    = 0x2200
HCP     = 0x24          ; 3-sum caches 2400, 2500, 2600
MCP     = 0x27          ; 2-sum caches 2700, 2800
QUEUE   = 0x2900        ; changed bytes: row*8+byte, changed bits, new byte
VARS    = 0x2F00
SCR     = 0x2FF8        ; scratch S0 (S1 = SCR-1)
BIRTH   = 0x3000        ; 64 x 32 cells: 0 dead, 1-254 birth slot, 255 old (16+)

V_HELD  = 0             ; key still held
V_ABORT = 1             ; 1 = stop and make a new soup
V_SVC   = 2             ; services to send (bits below)
V_SHOW  = 3             ; 1 = counter shown
V_MONO  = 4             ; 1 = colour off
V_BG    = 5             ; background 0-3
V_RNG   = 10            ; xorshift16, 10 hi 11 lo
V_SLOT  = 12            ; birth slot of this generation, 1-254
V_PHASE = 13            ; generation mod 8: births go in index PHASE+1
V_CUR   = 14            ; high byte of the current bitmap
V_NXT   = 15
V_ROW   = 16            ; rows left (compute)
V_HR    = 17            ; cache pages: 3-sums y-1, y, y+1; 2-sums y, y+1
V_HM    = 18
V_HW    = 19
V_MR    = 20
V_MW    = 21
V_YB    = 22            ; row * 8 (compute: the queue's position byte)
V_QP    = 23            ; queue end, 23 hi 24 lo
V_CX    = 25            ; ReGIS position, cells
V_CY    = 26
V_X     = 27            ; MOVE's target
V_Y     = 28
V_S9    = 29            ; slot turning 9 this generation
V_S916  = 30            ; that ^ the slot turning 16
V_S16   = 31
V_DX    = 32
V_DY    = 33
V_X0    = 34            ; send: x of the entry's first cell
V_BORN  = 35
CNTS    = 0x40          ; the counter as sent: ESC \ CR d d d d ESC P p P, 0
V_GEN   = CNTS + 3      ; its 4 ASCII digits

SV_CNT  = 1             ; counter shown or hidden
SV_BG   = 2             ; background
SV_COL  = 4             ; colour on or off

        .org 0
RESET:  LDI HIGH(START)
        PHI R3
        LDI LOW(START)
        PLO R3
        SEP R3

; =====================================================================
;  RENDER (SEP R1, returns with SEP R3): queue one changed byte.
;  R7.lo = changed bits, R7.hi = the new byte, R9.lo = bytes left in the
;  row (WB .. 1).  Uses R0 and R5; keeps everything else.
; =====================================================================
RENDX:  SEX R2
        SEP R3
RENDER: LDI LOW(VARS+V_QP)
        PLO R5
        LDA R5
        PHI R0
        LDN R5
        PLO R0                  ; R0 = queue end
        LDI LOW(VARS+V_YB)
        PLO R5
        SEX R5
        GLO R9
        SDI WB                  ; byte = WB - left
        ADD                     ; + row * 8
        STR R0
        INC R0
        GLO R7
        STR R0
        INC R0
        GHI R7
        STR R0
        INC R0
        LDI LOW(VARS+V_QP)
        PLO R5
        GHI R0
        STR R5
        INC R5
        GLO R0
        STR R5
        BR RENDX

; =====================================================================
;  putc3 (SEP RC, back to R3) and putc0 (SEP RB, back to R0): send D on
;  Q, 8N1, Q on = start and 0 bits.  As regisscene.asm: all two-cycle
;  instructions, every bit 14 + 3N of them.  Uses RD.lo, RE, RF.
; =====================================================================
        .page
pret3:  SEP R3
putc3:  PLO RE
        LDI 8
        PLO RF
        SEQ                     ; start bit
        GLO RF                  ; 7 pads: start bit = 14 + 3N too
        GLO RF
        GLO RF
        GLO RF
        GLO RF
        GLO RF
        GLO RF
bit3:   LDI N
        PLO RD
w31:    DEC RD
        GLO RD
        BNZ w31
        GLO RE
        SHR                     ; DF = next bit, LSB first
        PLO RE
        BDF one3
        SEQ                     ; 0: Q on
        BR nbit3
one3:   REQ                     ; 1: Q off
        BR nbit3
nbit3:  GLO RF                  ; 3 pads
        GLO RF
        GLO RF
        DEC RF
        GLO RF
        BNZ bit3
        LDI N
        PLO RD
w32:    DEC RD
        GLO RD
        BNZ w32
        GLO RF                  ; 4 pads: last data bit = 14 + 3N too
        GLO RF
        GLO RF
        GLO RF
        REQ                     ; stop bit
        LDI N
        PLO RD
w33:    DEC RD                  ; hold it at least one bit
        GLO RD
        BNZ w33
        BR pret3

pret0:  SEP R0
putc0:  PLO RE
        LDI 8
        PLO RF
        SEQ
        GLO RF
        GLO RF
        GLO RF
        GLO RF
        GLO RF
        GLO RF
        GLO RF
bit0:   LDI N
        PLO RD
w01:    DEC RD
        GLO RD
        BNZ w01
        GLO RE
        SHR
        PLO RE
        BDF one0
        SEQ
        BR nbit0
one0:   REQ
        BR nbit0
nbit0:  GLO RF
        GLO RF
        GLO RF
        DEC RF
        GLO RF
        BNZ bit0
        LDI N
        PLO RD
w02:    DEC RD
        GLO RD
        BNZ w02
        GLO RF
        GLO RF
        GLO RF
        GLO RF
        REQ
        LDI N
        PLO RD
w03:    DEC RD
        GLO RD
        BNZ w03
        BR pret0

; =====================================================================
;  PUTS (CALL0: R0 = PUTS, SEP R0; back with SEP R3): the 0-ended
;  string at R1.  Uses R1, putc0's.
; =====================================================================
PUTSX:  SEP R3
PUTS:   LDA R1
        BZ PUTSX
        SEP RB
        BR PUTS

; =====================================================================
;  POLL (SEP R4, back with SEP R3; D = V_ABORT): the keypad.  As LIFE-0:
;  EF4 (IN) held, INP 4 the key.  Sets flags only: SERVICE sends.
;  Uses R5 and D.
; =====================================================================
POLLX:  SEP R3
POLL:   LDI LOW(VARS+V_HELD)
        PLO R5
        B4 KEYDN
        LDI 0                   ; no key: clear held
        STR R5
        BR RETP
KEYDN:  LDN R5
        BNZ RETP                ; still the same press
        LDI 1
        STR R5
        SEX R2
        INP 4                   ; key -> scratch, D
        ANI 0x0F
        BZ K0
        XRI 1
        BZ K1
        XRI 3
        BZ K2
        XRI 1
        BZ K3
        BR RETP                 ; 4-F: reserved
K0:     LDI LOW(VARS+V_SHOW)
        PLO R5
        LDN R5
        XRI 1
        STR R5
        LDI SV_CNT
        BR KSV
K1:     LDI LOW(VARS+V_ABORT)
        PLO R5
        LDI 1
        STR R5
        BR RETP
K2:     LDI LOW(VARS+V_BG)
        PLO R5
        LDN R5
        ADI 1
        ANI 3
        STR R5
        LDI SV_BG
        BR KSV
K3:     LDI LOW(VARS+V_MONO)
        PLO R5
        LDN R5
        XRI 1
        STR R5
        LDI SV_COL
KSV:    STR R2
        LDI LOW(VARS+V_SVC)
        PLO R5
        SEX R5
        LDN R2
        OR
        STR R5
        SEX R2
RETP:   LDI LOW(VARS+V_ABORT)
        PLO R5
        LDN R5
        BR POLLX

; =====================================================================
;  MOVE (CALL0; back with SEP R3): the ReGIS position from (CX, CY) to
;  (X, Y), in the fewest bytes: pixel-vector digits if both steps are
;  at most 3, [+dx] in the same row, else [x,y].  We are in a P command.
;  Uses R1, R5, putc0's.
; =====================================================================
        .page
MOVEX:  SEP R3
MOVE:   SEX R5
        LDI LOW(VARS+V_X)
        PLO R5
        LDN R5
        STR R2
        LDI LOW(VARS+V_CX)
        PLO R5
        LDN R2
        SM                      ; dx = X - CX
        PLO R1
        LDI LOW(VARS+V_DX)
        PLO R5
        GLO R1
        STR R5
        LDI LOW(VARS+V_Y)
        PLO R5
        LDN R5
        STR R2
        LDI LOW(VARS+V_CY)
        PLO R5
        LDN R2
        SM                      ; dy = Y - CY
        PHI R1
        LDI LOW(VARS+V_DY)
        PLO R5
        GHI R1
        STR R5
        ADI 3                   ; |dy| <= 3?
        SMI 7
        BDF MFAR
        GLO R1
        ADI 3
        SMI 7
        BDF MFAR
; pixel vectors: one digit a step, diagonal while both move
MPV:    LDI LOW(VARS+V_DX)
        PLO R5
        LDA R5
        BNZ MPV1
        LDN R5                  ; dx = 0: dy too?
        BZ MDONE
MPV1:   LDI 1                   ; index = (sy + 1) * 3 + (sx + 1)
        PLO R1
        DEC R5
        LDN R5                  ; dx
        BZ MPVY
        SHL
        BDF MPVXN
        INC R1                  ; sx = +1
        LDN R5
        SMI 1
        STR R5
        BR MPVY
MPVXN:  DEC R1                  ; sx = -1
        LDN R5
        ADI 1
        STR R5
MPVY:   INC R5
        LDN R5                  ; dy
        BZ MPVT
        SHL
        BDF MPVYN
        INC R1                  ; sy = +1: down
        INC R1
        INC R1
        LDN R5
        SMI 1
        STR R5
        BR MPVT
MPVYN:  DEC R1                  ; sy = -1: up
        DEC R1
        DEC R1
        LDN R5
        ADI 1
        STR R5
MPVT:   GLO R1
        ADI LOW(PVTAB+3)
        PLO R1
        LDI HIGH(PVTAB)
        PHI R1
        LDN R1
        SEP RB
        BR MPV
MFAR:   LDI 91                  ; [
        SEP RB
        LDI LOW(VARS+V_DY)
        PLO R5
        LDN R5
        BNZ MABS
        LDI 1                   ; [+dx] or [-dx]: one number, then ]
        PHI R1
        LDI LOW(VARS+V_DX)
        PLO R5
        LDN R5
        SHL
        LDI 43                  ; +
        BNF MREL
        LDN R5
        SDI 0
        STR R5                  ; |dx|
        LDI 45                  ; -
MREL:   SEP RB
        LDN R5
        BR MDEC
MABS:   LDI 0                   ; [x,y]: x, then , y ]
        PHI R1
        LDI LOW(VARS+V_X)
        PLO R5
        LDN R5
; the decimal of D (0-63) from DECTAB (tens, 0 = none; ones); then, by
; R1.hi: 0 = ", y" next, 1 = "]"
MDEC:   SHL
        ADI LOW(DECTAB)
        PLO R1
        GHI R1
        PLO R5                  ; R5.lo: the flag (R5 is reloaded below)
        LDI HIGH(DECTAB)
        PHI R1
        LDA R1
        BZ MDEC1
        SEP RB
MDEC1:  LDN R1
        SEP RB
        GLO R5
        BNZ MCLOSE
        LDI 1
        PHI R1
        LDI 44                  ; ,
        SEP RB
        LDI LOW(VARS+V_Y)
        PLO R5
        LDN R5
        BR MDEC
MCLOSE: LDI 93                  ; ]
        SEP RB
MDONE:  LDI LOW(VARS+V_X)       ; CX, CY = X, Y
        PLO R5
        LDA R5
        STR R2
        LDN R5
        PLO R1
        LDI LOW(VARS+V_CX)
        PLO R5
        LDN R2
        STR R5
        INC R5
        GLO R1
        STR R5
        SEX R2
        BR MOVEX
; =====================================================================
;  Power-on
; =====================================================================
        .page
START:  LDI HIGH(SCR)
        PHI R2
        LDI LOW(SCR)
        PLO R2
        LDI HIGH(POLL)
        PHI R4
        LDI LOW(POLL)
        PLO R4
        LDI HIGH(VARS)
        PHI R5
        LDI HIGH(putc0)
        PHI RB
        LDI LOW(putc0)
        PLO RB
        LDI HIGH(putc3)
        PHI RC
        LDI LOW(putc3)
        PLO RC
        REQ                     ; Q off: the line idle
; seed the random generator from whatever the RAM powered up holding
        LDI HIGH(BIRTH)
        PHI RF
        LDI 0
        PLO RF
        PLO RD
        PHI RD
        SEX RF
SEED:   GLO RD
        ADD
        PLO RD
        GHI RD
        SHL
        XOR
        PHI RD
        IRX
        GLO RF
        BNZ SEED
        SEX R2
        GLO RD
        BNZ SEEDOK
        GHI RD
        BNZ SEEDOK
        LDI 0x5A
        PLO RD
SEEDOK: LDI 0                   ; variables all 0 ...
        PLO R5
VZ:     LDI 0
        STR R5
        INC R5
        GLO R5
        XRI 0x40
        BNZ VZ
        LDI HIGH(CNTINI)        ; ... the counter's string ...
        PHI R1
        LDI LOW(CNTINI)
        PLO R1
CI:     LDA R1
        STR R5
        INC R5
        GLO R5
        XRI CNTS + 12
        BNZ CI
        LDI LOW(VARS+V_SHOW)    ; ... counter shown, the bitmaps, the seed
        PLO R5
        LDI 1
        STR R5
        LDI LOW(VARS+V_CUR)
        PLO R5
        LDI HIGH(BUFA)
        STR R5
        INC R5
        LDI HIGH(BUFB)
        STR R5
        LDI LOW(VARS+V_RNG)
        PLO R5
        GHI RD
        STR R5
        INC R5
        GLO RD
        STR R5
        LDI HIGH(SETUP)         ; the card: ReGIS, cell addressing, macrographs
        PHI R1
        LDI LOW(SETUP)
        PLO R1
        LDI HIGH(PUTS)
        PHI R0
        LDI LOW(PUTS)
        PLO R0
        SEP R0
        LBR SOUP

; =====================================================================
;  SOUP: a new random field, counter 0000.  It goes out as generation 0
;  from an empty field: NXT random (a cell alive one time in four), each
;  non-zero byte queued, every slot in BIRTH dead.
; =====================================================================
        .page
SOUP:   LDI HIGH(putc0)         ; (from a key in COMPUTE: the engine used RB, RC)
        PHI RB
        LDI LOW(putc0)
        PLO RB
        LDI HIGH(putc3)
        PHI RC
        LDI LOW(putc3)
        PLO RC
        LDI HIGH(VARS)
        PHI R5
        LDI LOW(VARS+V_ABORT)
        PLO R5
        LDI 0
        STR R5
        LDI LOW(VARS+V_SLOT)
        PLO R5
        LDI 1
        STR R5
        INC R5
        LDI 0
        STR R5                  ; phase 0
        LDI LOW(VARS+V_GEN)
        PLO R5
        LDI 48
        STR R5
        INC R5
        STR R5
        INC R5
        STR R5
        INC R5
        STR R5
        LDI HIGH(BIRTH)         ; every cell dead
        PHI RA
        LDI 0
        PLO RA
SB0:    LDI 0
        STR RA
        INC RA
        GLO RA
        BNZ SB0
        SEP R4                  ; keypad now and then
        GHI RA
        XRI HIGH(BIRTH) + 8
        BNZ SB0
        LDI HIGH(SOUPS)         ; picture erased, position 0,0
        PHI R1
        LDI LOW(SOUPS)
        PLO R1
        LDI HIGH(PUTS)
        PHI R0
        LDI LOW(PUTS)
        PLO R0
        SEP R0
        LDI LOW(VARS+V_CX)
        PLO R5
        LDI 0
        STR R5
        INC R5
        STR R5
        LDI LOW(VARS+V_RNG)     ; xorshift16 in RD
        PLO R5
        LDA R5
        PHI RD
        LDN R5
        PLO RD
        LDI LOW(VARS+V_NXT)     ; RF -> NXT row 1 byte 1
        PLO R5
        LDN R5
        PHI RF
        LDI RS + 1
        PLO RF
        LDI HIGH(QUEUE)         ; R6: queue end
        PHI R6
        LDI 0
        PLO R6
        PLO R8                  ; R8.lo: position, row * 8 + byte
SBY:    SEX R2
        GHI RD                  ; xorshift16 (7, 9, 8), twice
        SHR
        GLO RD
        SHRC
        STR R2
        GHI RD
        XOR
        PHI RD
        GLO RD
        SHR
        LDI 0
        SHRC
        STR R2
        GLO RD
        XOR
        PLO RD
        GHI RD
        SHR
        STR R2
        GLO RD
        XOR
        PLO RD
        STR R2
        GHI RD
        XOR
        PHI RD
        PLO R7                  ; first random byte
        GHI RD
        SHR
        GLO RD
        SHRC
        STR R2
        GHI RD
        XOR
        PHI RD
        GLO RD
        SHR
        LDI 0
        SHRC
        STR R2
        GLO RD
        XOR
        PLO RD
        GHI RD
        SHR
        STR R2
        GLO RD
        XOR
        PLO RD
        STR R2
        GHI RD
        XOR
        PHI RD
        STR R2
        GLO R7
        AND                     ; alive one time in four
        STR RF
        INC RF
        BZ SBN
        STR R2                  ; queue it: position, changed = new = the byte
        GLO R8
        STR R6
        INC R6
        LDN R2
        STR R6
        INC R6
        STR R6
        INC R6
SBN:    INC R8
        GLO R8
        ANI 7
        BNZ SBY
        INC RF                  ; past the ghost bytes
        INC RF
        GLO R8
        BNZ SBY
        LDI LOW(VARS+V_RNG)
        PLO R5
        GHI RD
        STR R5
        INC R5
        GLO RD
        STR R5
        LDI LOW(VARS+V_QP)
        PLO R5
        GHI R6
        STR R5
        INC R5
        GLO R6
        STR R5
        LBR SENDGEN

; =====================================================================
;  LOOP: one generation
; =====================================================================
        .page
LOOP:   LDI LOW(VARS+V_SLOT)    ; slot 1-254, phase 0-7
        PLO R5
        LDN R5
        ADI 1
        XRI 255
        BNZ LS1
        LDI 1 ^ 255
LS1:    XRI 255
        STR R5
        INC R5
        LDN R5
        ADI 1
        ANI 7
        STR R5
        LDI LOW(VARS+V_GEN+3)   ; the counter, 0000-9999
        PLO R5
CNL:    LDN R5
        ADI 1
        STR R5
        XRI 58
        BNZ CND
        LDI 48
        STR R5
        DEC R5
        GLO R5
        XRI LOW(VARS+V_GEN-1)
        BNZ CNL
CND:
; ghost cells: each row's byte 0 = its byte 8, byte 9 = its byte 1
        LDI LOW(VARS+V_CUR)
        PLO R5
        LDN R5
        PHI RA
        LDI RS
        PLO RA                  ; row 1 byte 0
        LDI H
        PLO R9
GH:     GLO RA
        ADI WB
        PLO RB
        GHI RA
        ADCI 0
        PHI RB                  ; RB -> byte 8
        LDN RB
        STR RA
        INC RA
        INC RB
        LDN RA
        STR RB
        GLO RA                  ; RA -> next row byte 0
        ADI RS - 1
        PLO RA
        GHI RA
        ADCI 0
        PHI RA
        DEC R9
        GLO R9
        BNZ GH
; ghost rows: row 33 = row 1, row 0 = row 32 (RA -> row 33 byte 0)
        LDN R5
        PHI RB
        LDI RS
        PLO RB
        PLO R9
GR1:    LDA RB
        STR RA
        INC RA
        DEC R9
        GLO R9
        BNZ GR1
        LDN R5
        PHI RA
        ADI HIGH(RS * H)
        PHI RB
        LDI LOW(RS * H)
        PLO RB
        LDI 0
        PLO RA
        LDI RS
        PLO R9
GR0:    LDA RB
        STR RA
        INC RA
        DEC R9
        GLO R9
        BNZ GR0
        LBR COMPUTE

; =====================================================================
;  COMPUTE: the next generation into V_NXT; each changed byte queued
;  (LIFE-4's, for one field size)
; =====================================================================
        .page
COMPUTE: LDI HIGH(RENDER)
        PHI R1
        LDI LOW(RENDER)
        PLO R1
        LDI LOW(VARS+V_QP)      ; queue empty
        PLO R5
        LDI HIGH(QUEUE)
        STR R5
        INC R5
        LDI LOW(QUEUE)
        STR R5
        LDI LOW(VARS+V_HR)      ; cache pages
        PLO R5
        LDI HCP
        STR R5
        INC R5
        LDI HCP+1
        STR R5
        INC R5
        LDI HCP+2
        STR R5
        INC R5
        LDI MCP
        STR R5
        INC R5
        LDI MCP+1
        STR R5
        LDI LOW(VARS+V_CUR)     ; sums of rows 0 and 1
        PLO R5
        LDN R5
        PHI RE
        LDI 0
        PLO RE
        PLO RC
        PLO RD
        LDI HCP
        PHI RC
        LDI MCP+1
        PHI RD
        LDI HIGH(CROW)
        PHI R0
        LDI LOW(CROW)
        PLO R0
        SEP R0
        INC RE
        LDI 0
        PLO RC
        PLO RD
        LDI HCP+1
        PHI RC
        LDI MCP
        PHI RD
        LDI HIGH(CROW)
        PHI R0
        LDI LOW(CROW)
        PLO R0
        SEP R0
        INC RE                  ; RE -> row 2 byte 0
        LDI RS + 1              ; R8 -> cur row 1 byte 1, RF -> next row 1 byte 1
        PLO R8
        PLO RF
        LDI LOW(VARS+V_CUR)
        PLO R5
        LDA R5
        PHI R8
        LDN R5
        PHI RF
        LDI LOW(VARS+V_ROW)
        PLO R5
        LDI H
        STR R5
ROWLP:  LDI LOW(VARS+V_ROW)     ; row * 8, for the queue
        PLO R5
        LDN R5
        SDI H
        SHL
        SHL
        SHL
        STR R2
        LDI LOW(VARS+V_YB)
        PLO R5
        LDN R2
        STR R5
        LDI LOW(VARS+V_HR)
        PLO R5
        LDA R5
        PHI RA
        INC R5
        LDA R5
        PHI RC
        LDA R5
        PHI RB
        LDN R5
        PHI RD
        LDI 0
        PLO RA
        PLO RB
        PLO RC
        PLO RD
        LDA RE                  ; row y+1 byte 0
        PLO R6
        LDI WB
        PLO R9
        SEX R2
        LBR FBYTE
ROWEND: INC RE
        INC R8
        INC R8
        INC RF
        INC RF
        LDI LOW(VARS+V_HR)      ; rotate the caches
        PLO R5
        LDN R5
        STR R2                  ; old HR
        INC R5
        LDA R5
        DEC R5
        DEC R5
        STR R5                  ; HR = HM
        INC R5
        INC R5
        LDN R5
        DEC R5
        STR R5                  ; HM = HW
        INC R5
        LDN R2
        STR R5                  ; HW = old HR
        INC R5
        LDA R5
        STR R2
        LDN R5
        DEC R5
        STR R5                  ; MR = MW
        INC R5
        LDN R2
        STR R5                  ; MW = old MR
        SEP R4                  ; keypad
        LBNZ SOUP               ; key 1: start over
        LDI LOW(VARS+V_ROW)
        PLO R5
        LDN R5
        SMI 1
        STR R5
        LBNZ ROWLP
        LBR SENDGEN

; =====================================================================
;  COMPUTE inner loop, LIFE-4's: one byte (8 cells) of output row y.
;  First the sums for row y+1 (its byte, with the neighbour bits of
;  the bytes either side):  L = cells' left neighbours, R = right,
;    m0 = L ^ R,  m1 = L & R           (2-sum, used when y+1 is "y")
;    h0 = m0 ^ C, h1 = m1 | (C & m0)   (3-sum, used as row above/below)
;  Then the count n of the 8 neighbours = 3-sum(y-1) + 2-sum(y)
;  + 3-sum(y+1):  s0 = a0^m0^c0, k0 = carry;  column 1 holds a1 m1 c1 k0.
;  With x = a1^m1, y = c1^k0, p = a1&m1, q = c1&k0, exactly one of the
;  four is set (n = 2 or 3) when (x ^ y) & ~(p | q):
;    next = (s0 | alive) & (x ^ y) & ~(p | q)   (n = 3, or n = 2 and alive)
;  A byte whose three rows of sums are all 0 stays empty: skipped.
; =====================================================================
        .page
FBYTE:  GLO R6
        SHR                     ; DF = previous byte's bit 0
        LDA RE                  ; C = this byte of row y+1
        PLO R6
        BNZ FNZ
        BDF FNZ                 ; D = 0 = C
        LDN RE
        ANI 0x80                ; next byte's bit 7
        BZ FZ
        GLO R6                  ; D = C = 0, DF = 0
FNZ:    SHRC                    ; L
        STR R2                  ; S0 = L
        LDN RE
        SHL                     ; DF = next byte's bit 7
        GLO R6
        SHLC                    ; R
        PLO R7
        XOR                     ; m0 = R ^ L
        STR RD
        INC RD
        PHI R7
        GLO R7
        AND                     ; m1 = R & L
        STR RD
        INC RD
        STR R2                  ; S0 = m1
        GHI R7
        DEC R2
        STR R2                  ; S1 = m0
        GLO R6
        XOR                     ; h0 = C ^ m0
        STR RC
        INC RC
        PLO R7                  ; c0
        GLO R6
        AND                     ; C & m0
        INC R2
        OR                      ; h1 = m1 | (C & m0)
        STR RC
        INC RC
        PHI R7                  ; c1
        BR FULL
FZ:     STR RC                  ; row y+1 empty here: all sums 0
        INC RC
        STR RC
        INC RC
        STR RD
        INC RD
        STR RD
        INC RD
        PLO R7
        PHI R7
        SEX RA                  ; anything in rows y-1 and y?
        OR
        INC RA
        OR
        DEC RA
        SEX RB
        OR
        INC RB
        OR
        DEC RB
        SEX R8
        OR
        SEX R2
        BNZ FULL
        INC RA                  ; empty: next = 0, no change
        INC RA
        INC RB
        INC RB
        INC R8
        STR RF
        INC RF
        BR FNEXT
FULL:   LDA RA                  ; a0
        STR R2
        LDA RB                  ; m0
        PLO R0
        XOR                     ; t = a0 ^ m0
        PHI R0
        GLO R0
        AND                     ; u = a0 & m0
        PLO R0
        GHI R0
        STR R2                  ; S0 = t
        GLO R7
        XOR                     ; s0 = t ^ c0
        PHI R6
        GLO R7
        AND                     ; t & c0
        STR R2
        GLO R0
        OR                      ; k0 = u | (t & c0)
        STR R2
        GHI R7
        AND                     ; q = c1 & k0
        PHI R9
        GHI R7
        XOR                     ; y = c1 ^ k0
        STR R2                  ; S0 = y
        DEC R2
        LDA RA                  ; a1
        STR R2                  ; S1 = a1
        LDA RB                  ; m1
        PLO R0
        XOR                     ; x = a1 ^ m1
        PHI R0
        GLO R0
        AND                     ; p = a1 & m1
        STR R2
        GHI R9
        OR                      ; p | q
        XRI 0xFF
        STR R2                  ; S1 = ~(p | q)
        INC R2
        GHI R0
        XOR                     ; n1 = x ^ y
        DEC R2
        AND
        STR R2                  ; S1 = n1 & ~hi = (x ^ y) & ~(p | q)
        GHI R6
        SEX R8
        OR                      ; s0 | alive
        SEX R2
        AND                     ; next
        INC R2
        STR RF
        INC RF
        PHI R7                  ; new byte
        SEX R8
        XOR                     ; d = next ^ alive
        SEX R2
        INC R8
        BZ FNEXT
        PLO R7
        SEP R1                  ; queue the changed cells
FNEXT:  DEC R9
        GLO R9
        BNZ FBYTE
        LBR ROWEND

; ---------------------------------------------------------------------
;  CROW (CALL0): the sums of one row only.  RE -> its byte 0,
;  RC, RD -> where its 3-sums and 2-sums go.  Leaves RE at byte WB+1.
; ---------------------------------------------------------------------
CROW:   LDI WB
        PLO R9
        LDA RE
        PLO R6
        SEX R2
CRB:    GLO R6
        SHR
        LDA RE
        PLO R6
        SHRC                    ; L
        STR R2
        LDN RE
        SHL
        GLO R6
        SHLC                    ; R
        PLO R7
        XOR                     ; m0
        STR RD
        INC RD
        PHI R7
        GLO R7
        AND                     ; m1
        STR RD
        INC RD
        STR R2
        GHI R7
        DEC R2
        STR R2
        GLO R6
        XOR                     ; h0
        STR RC
        INC RC
        GLO R6
        AND
        INC R2
        OR                      ; h1
        STR RC
        INC RC
        DEC R9
        GLO R9
        BNZ CRB
        SEP R3

; =====================================================================
;  SENDGEN: the generation goes out.  1. cells turning 9 and 16 are
;  repainted (aqua, white); 2. the colour map moves on a generation and
;  births get their index (@E..@L, or @M..@T with colour off);
;  3. births and deaths from the queue; 4. the counter.
; =====================================================================
        .page
SENDGEN: LDI HIGH(putc0)        ; the engine used RB and RC
        PHI RB
        LDI LOW(putc0)
        PLO RB
        LDI HIGH(putc3)
        PHI RC
        LDI LOW(putc3)
        PLO RC
        LDI LOW(VARS+V_SLOT)    ; the slots born 8 and 15 generations ago
        PLO R5
        LDN R5
        SMI 8
        BZ SG1
        BDF SG2
SG1:    ADI 254
SG2:    STR R2
        LDN R5
        SMI 15
        BZ SG3
        BDF SG4
SG3:    ADI 254
SG4:    PHI R7
        LDI LOW(VARS+V_S16)
        PLO R5
        GHI R7
        STR R5                  ; S16
        SEX R2
        XOR
        DEC R5
        STR R5                  ; S9 ^ S16
        DEC R5
        LDN R2
        STR R5                  ; S9
        LDI HIGH(BIRTH)
        PHI RA
        LDI 0
        PLO RA
        SEX R5                  ; X -> S9, S9 ^ S16
SCAN:   LDA RA
        XOR
        BZ HIT9
        INC R5
        XOR
        DEC R5
        BZ HIT16
SCN:    GLO RA
        BNZ SCAN
        SEX R2                  ; a page done: keypad
        SEP R4
        LBNZ SOUP
        LDI LOW(VARS+V_S9)
        PLO R5
        SEX R5
        GHI RA
        XRI HIGH(BIRTH) + 8
        BNZ SCAN
        SEX R2
        LBR ROTATE
HIT16:  DEC RA                  ; old from now on: never 9 or 16 again
        LDI 255
        STR RA
        INC RA
        LDI 68                  ; D
        BR HIT
HIT9:   LDI 67                  ; C
HIT:    PHI R7
        SEX R2
        DEC RA                  ; the cell: x = index & 63, y = index >> 6
        GLO RA
        ANI 63
        STR R2
        LDI LOW(VARS+V_X)
        PLO R5
        LDN R2
        STR R5
        INC R5
        GLO RA
        SHR
        SHR
        SHR
        SHR
        SHR
        SHR
        STR R2
        GHI RA
        SMI HIGH(BIRTH)
        SHL
        SHL
        OR
        STR R5
        INC RA
        LDI HIGH(MOVE)
        PHI R0
        LDI LOW(MOVE)
        PLO R0
        SEP R0
        LDI 64                  ; @C or @D
        SEP RC
        GHI R7
        SEP RC
        LDI LOW(VARS+V_S9)
        PLO R5
        SEX R5
        BR SCN

ROTATE: LDI LOW(VARS+V_MONO)    ; @E+phase, or @M+phase with colour off
        PLO R5
        LDN R5
        BZ RO1
        LDI 77 - 69
RO1:    ADI 69
        STR R2
        LDI LOW(VARS+V_PHASE)
        PLO R5
        LDN R5
        SEX R2
        ADD
        PHI R7
        LDI 64
        SEP RC
        GHI R7
        SEP RC
        LBR SENDQ

; ---------------------------------------------------------------------
;  SENDQ: births and deaths from the queue, keys between entries
; ---------------------------------------------------------------------
        .page
SENDQ:  LDI HIGH(QUEUE)
        PHI R6
        LDI LOW(QUEUE)
        PLO R6
QLP:    SEX R2
        SEP R4                  ; keypad, and what it asks for
        LBNZ SOUP
        LDI LOW(VARS+V_SVC)
        PLO R5
        LDN R5
        LBNZ SERVICE
QCMP:   LDI LOW(VARS+V_QP)      ; the end?
        PLO R5
        SEX R5
        GHI R6
        XOR
        BNZ QENT
        INC R5
        GLO R6
        XOR
        LBZ COUNT
QENT:   SEX R2
        LDA R6                  ; position: y = p >> 3, x0 = (p & 7) * 8
        PLO R8
        ANI 7
        SHL
        SHL
        SHL
        STR R2
        LDI LOW(VARS+V_X0)
        PLO R5
        LDN R2
        STR R5
        GLO R8
        SHR
        SHR
        SHR
        STR R2
        LDI LOW(VARS+V_Y)
        PLO R5
        LDN R2
        STR R5
        LDA R6
        PLO R7                  ; changed bits
        LDA R6
        PHI R7                  ; new byte
        LDI 0
        PLO R9                  ; bit k, 0 = leftmost
QBIT:   GLO R7
        SHL
        PLO R7
        BNF QSKIP
        GHI R7
        SHL
        PHI R7
        LDI 0
        SHLC
        PHI R9                  ; R9.hi: 1 born, 0 died
        LDI LOW(VARS+V_X0)      ; X = x0 + k
        PLO R5
        GLO R9
        SEX R5
        ADD
        STR R2
        LDI LOW(VARS+V_X)
        PLO R5
        LDN R2
        STR R5
        INC R5                  ; BIRTH + y * 64 + x
        LDN R5
        SHR
        SHR
        ADI HIGH(BIRTH)
        PHI R1
        LDN R5
        ANI 3
        SHR
        SHRC
        SHRC                    ; (y & 3) << 6
        SEX R2
        OR
        PLO R1
        GHI R9
        BZ QDIE
        LDI LOW(VARS+V_SLOT)
        PLO R5
        LDN R5
QDIE:   STR R1                  ; the slot, or 0
        LDI HIGH(MOVE)
        PHI R0
        LDI LOW(MOVE)
        PLO R0
        SEP R0
        LDI 64                  ; @A draws, @B erases
        SEP RC
        GHI R9
        XRI 1
        ADI 65
        SEP RC
        BR QNEXT
QSKIP:  GHI R7
        SHL
        PHI R7
QNEXT:  GLO R7
        BZ QLP                  ; no more changes in this byte
        INC R9
        BR QBIT

; SERVICE: what the keys asked for (we are between moves, in a P command)
SERVICE: ANI SV_BG
        BZ SV2
        LDI LOW(VARS+V_BG)      ; @V..@Y
        PLO R5
        LDN R5
        ADI 86
        PHI R7
        LDI 64
        SEP RC
        GHI R7
        SEP RC
SV2:    LDI LOW(VARS+V_SVC)
        PLO R5
        LDN R5
        ANI SV_COL
        BZ SV3
        LDI LOW(VARS+V_MONO)    ; colour off: @U (all white); on: @E+phase
        PLO R5
        LDN R5
        BZ SV2C
        LDI 85
        BR SV2S
SV2C:   LDI LOW(VARS+V_PHASE)
        PLO R5
        LDN R5
        ADI 69
SV2S:   PHI R7
        LDI 64
        SEP RC
        GHI R7
        SEP RC
SV3:    LDI LOW(VARS+V_SVC)
        PLO R5
        LDN R5
        ANI SV_CNT
        BZ SV4
        LDI LOW(VARS+V_SHOW)    ; hidden now: blank it (shown: it comes next)
        PLO R5
        LDN R5
        BNZ SV4
        LDI HIGH(HIDES)
        PHI R1
        LDI LOW(HIDES)
        PLO R1
        LDI HIGH(PUTS)
        PHI R0
        LDI LOW(PUTS)
        PLO R0
        SEP R0
SV4:    LDI LOW(VARS+V_SVC)
        PLO R5
        LDI 0
        STR R5
        LBR QCMP

; ---------------------------------------------------------------------
;  COUNT: the counter on the text layer, its last two digits on the
;  Elf's hex display; then the bitmaps swap
; ---------------------------------------------------------------------
COUNT:  SEX R2
        LDI LOW(VARS+V_SHOW)
        PLO R5
        LDN R5
        BZ CT1
        LDI HIGH(VARS+CNTS)
        PHI R1
        LDI LOW(VARS+CNTS)
        PLO R1
        LDI HIGH(PUTS)
        PHI R0
        LDI LOW(PUTS)
        PLO R0
        SEP R0
CT1:    LDI LOW(VARS+V_GEN+2)
        PLO R5
        LDA R5
        SHL
        SHL
        SHL
        SHL
        STR R2
        LDN R5
        ANI 15
        OR
        STR R2
        OUT 4
        DEC R2
        LDI LOW(VARS+V_CUR)     ; swap the bitmaps
        PLO R5
        LDA R5
        STR R2
        LDN R5
        DEC R5
        STR R5
        INC R5
        LDN R2
        STR R5
        LBR LOOP

; =====================================================================
;  Strings
; =====================================================================
CNTINI: .db 27, 92, 13, "0000", 27, "Pp", "P", 0
HIDES:  .db 27, 92, 13, "    ", 27, "Pp", "P", 0
SOUPS:  .db "S(E)P[0,0]", 0

; ==== generated by tools/life5.py: do not edit below this line ====
; setup: 1482 bytes, 25 macrographs (1317 bytes on the card)
        .page
; DECTAB: 0-63 in decimal, tens (0: none) and ones
DECTAB:
        .db 0, 48
        .db 0, 49
        .db 0, 50
        .db 0, 51
        .db 0, 52
        .db 0, 53
        .db 0, 54
        .db 0, 55
        .db 0, 56
        .db 0, 57
        .db 49, 48
        .db 49, 49
        .db 49, 50
        .db 49, 51
        .db 49, 52
        .db 49, 53
        .db 49, 54
        .db 49, 55
        .db 49, 56
        .db 49, 57
        .db 50, 48
        .db 50, 49
        .db 50, 50
        .db 50, 51
        .db 50, 52
        .db 50, 53
        .db 50, 54
        .db 50, 55
        .db 50, 56
        .db 50, 57
        .db 51, 48
        .db 51, 49
        .db 51, 50
        .db 51, 51
        .db 51, 52
        .db 51, 53
        .db 51, 54
        .db 51, 55
        .db 51, 56
        .db 51, 57
        .db 52, 48
        .db 52, 49
        .db 52, 50
        .db 52, 51
        .db 52, 52
        .db 52, 53
        .db 52, 54
        .db 52, 55
        .db 52, 56
        .db 52, 57
        .db 53, 48
        .db 53, 49
        .db 53, 50
        .db 53, 51
        .db 53, 52
        .db 53, 53
        .db 53, 54
        .db 53, 55
        .db 53, 56
        .db 53, 57
        .db 54, 48
        .db 54, 49
        .db 54, 50
        .db 54, 51
; PVTAB: the pixel-vector digit for a step (sx, sy), at (sy + 1) * 3 + sx + 1
PVTAB:  .db 51, 50, 49          ; up-left 3, up 2, up-right 1
        .db 52, 0, 48           ; left 4, -, right 0
        .db 53, 54, 55          ; down-left 5, down 6, down-right 7
SETUP:
        .db 27, "c", 13, 27, "P1pS(A[0,0][63,31])S(I0)W(M1)@:AF(V[+1][,+1][-1][,-1])P@"
        .db ";@:BW(E)F(V[+1][,+1][-1][,-1])W(V)P@;@:CW(I9)F(V[+1][,+1][-1"
        .db "][,-1])P@;@:DW(I10)F(V[+1][,+1][-1][,-1])P@;@:ES(M1(H253L42S"
        .db "100)8(H178L47S100)7(H120L50S88)6(H120L50S88)5(H35L63S100)4(H"
        .db "35L63S100)3(H35L63S100)2(H35L63S100)9(H300L44S100)10(W))@M@;"
        .db "@:FS(M2(H253L42S100)1(H178L47S100)8(H120L50S88)7(H120L50S88)"
        .db "6(H35L63S100)5(H35L63S100)4(H35L63S100)3(H35L63S100)9(H300L4"
        .db "4S100)10(W))@N@;@:GS(M3(H253L42S100)2(H178L47S100)1(H120L50S"
        .db "88)8(H120L50S88)7(H35L63S100)6(H35L63S100)5(H35L63S100)4(H35"
        .db "L63S100)9(H300L44S100)10(W))@O@;@:HS(M4(H253L42S100)3(H178L4"
        .db "7S100)2(H120L50S88)1(H120L50S88)8(H35L63S100)7(H35L63S100)6("
        .db "H35L63S100)5(H35L63S100)9(H300L44S100)10(W))@P@;@:IS(M5(H253"
        .db "L42S100)4(H178L47S100)3(H120L50S88)2(H120L50S88)1(H35L63S100"
        .db ")8(H35L63S100)7(H35L63S100)6(H35L63S100)9(H300L44S100)10(W))"
        .db "@Q@;@:JS(M6(H253L42S100)5(H178L47S100)4(H120L50S88)3(H120L50"
        .db "S88)2(H35L63S100)1(H35L63S100)8(H35L63S100)7(H35L63S100)9(H3"
        .db "00L44S100)10(W))@R@;@:KS(M7(H253L42S100)6(H178L47S100)5(H120"
        .db "L50S88)4(H120L50S88)3(H35L63S100)2(H35L63S100)1(H35L63S100)8"
        .db "(H35L63S100)9(H300L44S100)10(W))@S@;@:LS(M8(H253L42S100)7(H1"
        .db "78L47S100)6(H120L50S88)5(H120L50S88)4(H35L63S100)3(H35L63S10"
        .db "0)2(H35L63S100)1(H35L63S100)9(H300L44S100)10(W))@T@;@:MW(I1)"
        .db "P@;@:NW(I2)P@;@:OW(I3)P@;@:PW(I4)P@;@:QW(I5)P@;@:RW(I6)P@;@:"
        .db "SW(I7)P@;@:TW(I8)P@;@:US(M1(W)2(W)3(W)4(W)5(W)6(W)7(W)8(W)9("
        .db "W)10(W))P@;@:VS(M0(H0L22S100))P@;@:WS(M0(D))P@;@:XS(M0(H240L"
        .db "12S100))P@;@:YS(M0(H120L16S100))P@;@VS(E)P"
        .db 0
