; =====================================================================
;  FRACTAL  for a stock 32K AVI ELF II at 1.79 MHz with the COSMAC VDP
;  card on ports 2/3: the Mandelbrot set, Julia sets and the Sierpinski
;  gasket, drawn as they are worked out, coarse to fine; zoom in on any
;  part, and the colours cycle once a picture is done.  Load it into RAM
;  (DMA load or cosmac-loader).
; ---------------------------------------------------------------------
;  Keys: two keys, then IN.  INP 4 holds the last two keys pressed, so
;  whatever they were, the pair is read as it stands when IN goes down;
;  the bottom line says what IN will do.
;   column 0-F, then row 0-E   zoom in x4 on that cell of a 16 x 15 grid
;                              (the Sierpinski gasket too)
;   0 F  the Mandelbrot set
;   1 F  a Julia set: then a cell and IN, the set of the point there (of
;        the Mandelbrot set or Julia set shown); or 1 F and IN again, the
;        set of c = -0.8 + 0.156i
;   2 F  the Sierpinski gasket 3 F  zoom out x4      4 F  draw again
;   5 F  every pixel   6 F  2 x 2 blocks   7 F  4 x 4 blocks: how far
;        the passes go (a finer one carries on from a finished picture)
;   8 F  the card's clock up   9 F  down (1.8 to 6.4 MHz, SPEC 4.7)
;   A F  iterations: 32, 64, 128, 250 (draws again)
;   B F  colour cycling on / off   C F  the next colours   D F  speed
;   E F  the status lines off / on   F F  help on / off
;  IN may be pressed again: 3 F, IN, IN zooms out twice.
; ---------------------------------------------------------------------
;  How it uses the card
;  - Layer 0: an 8 bpp bitmap, 320 x 240 at x2.  The passes go 16 x 16,
;    8 x 8, 4 x 4, 2 x 2, 1 x 1: each works out the points the passes
;    before have not and fills its block with the blitter, so the whole
;    picture shows at once and sharpens.
;  - Colours: 0 is inside the set; an escape after n iterations is
;    1 + n mod 64.  Entries 1-64 are a colour cycle (four, C F), which
;    turns by rewriting them (PAL_DATA, 192 bytes a frame).
;  - Layer 1: the card's own text, 80 x 30, colour 0 clear: the grid's
;    labels and the zoom's corners while choosing, two status lines.
;  - The card's clock (CLKOUT, 0x0F) reaches the 1802 only where the Elf
;    runs from it; the status line shows the clock the card measures
;    (HOSTCLK, 0x70), whoever makes it.
;  - Time: IRQ_STATUS bit 0 (vertical blank, latched) counted while
;    drawing.
;  Q stays off: on the ELF II it reaches the card's Q terminal.
; ---------------------------------------------------------------------
;  Arithmetic: 24-bit two's complement, 4 integer bits and 20 fraction
;  bits (-8 to 8, steps of 1/1048576).  A square takes the magnitude's
;  three bytes m2 m1 m0 and adds the partial products m_i m_j, each from
;  the quarter squares table (ab = T(a + b) - T(a - b), T(n) = n n / 4),
;  all but m0 m0, and keeps bits 20-43.  One iteration is three squares:
;  x x, y y and (x + y)(x + y), whose difference makes 2 x y.  z escapes
;  when x or y leaves [-2, 2) or x x + y y reaches 4.  The Mandelbrot set
;  skips its main cardioid and the disc left of it, and a point whose z
;  comes back exactly to where it was at iteration 2^k is in a cycle,
;  so inside (Brent's way; the colour is the one iterating on would give,
;  but points near the edge take hundreds of iterations to settle).
;  model/test/fractal.test.js has the same arithmetic and checks every
;  point drawn.
; ---------------------------------------------------------------------
;  Memory (CPU)                   VRAM
;   0000  program and data         00000  the picture (320 x 240, 8 bpp)
;   6000  each column's x (3 b.)   30000  layer 1 text map
;   6400  each row's y (3 bytes)
;   7800  variables   7900  status lines   7FF0 stack (down)
; ---------------------------------------------------------------------
;  Registers: R2 stack (X), R3 PC, R4 CALL, R5 RETURN, R6 link (SCRT;
;  RF.1 is theirs), RD.1 the variables' page; R1 starts the blit in BLK
;  (SEP R1); RC the square (SEP RC), RB its products (SEP RB), R0 its
;  adds (SEP R0): the three are never used for anything else.
; =====================================================================

VARS    = 0x7800
SBUF    = 0x7900            ; status line 1 (80 + 0), line 2 at SBUF2
SBUF2   = 0x7960
STACK   = 0x7FF0
CXT     = 0x6000
CYT     = 0x6400

V_KEYB  = 0                 ; INP 4 as last seen
V_INH   = 1                 ; IN was down at the last look (INEDGE)
V_TYPE  = 2                 ; 0 Mandelbrot, 1 Julia, 2 Sierpinski
V_RES   = 3                 ; the last pass's block: 1, 2 or 4
V_STEP  = 4                 ; this pass's block: 16, 8, 4, 2, 1
V_FIRST = 5                 ; 1 in the first pass
V_X     = 6                 ; the point: x (2 bytes, high first)
V_Y     = 8                 ;            y
V_N     = 9                 ; iterations
V_MAXIT = 10
V_COL   = 11                ; the point's colour
V_CURC  = 12                ; the cell the keys name: column, row
V_CURR  = 13
V_CLK   = 14                ; clock step 0-5
V_CYC   = 15                ; 1 cycling
V_PAL   = 16                ; colour cycle 0-3
V_PH    = 17                ; its phase 0-63
V_SPD   = 18                ; its steps a frame: 1, 2, 4
V_FR    = 19                ; frames of this second
V_SEC   = 20
V_MIN   = 21
V_DONE  = 22                ; 1: the picture is finished
V_RNGH  = 23
V_RNGL  = 24
V_HELP  = 25                ; 1: help shown
V_GO    = 26                ; set by a key: 1 start again, 2 carry on
V_HIDE  = 27                ; 1: the status lines off
V_DX    = 28                ; x's step in this row
V_TMP   = 29
V_T2    = 30
V_ZOOM  = 31                ; zoom level (for the status line)
V_ZX    = 32                ; 24-bit values: high, middle, low
V_ZY    = 35
V_CX    = 38
V_CY    = 41
V_X2    = 44
V_Y2    = 47
V_S     = 50
V_T     = 53
V_X0    = 56                ; the view: the left column's x
V_Y0    = 59                ;           the top row's y
V_D     = 62                ;           a pixel's width
V_JX    = 65                ; the Julia set's c
V_JY    = 68
V_M     = 71                ; a square's magnitude
V_ACC   = 74                ; its sum, bits 8-47, low byte first (5)
V_U     = 79
V_W     = 82
V_WX    = 85                ; Sierpinski: the point (1/16384 pixel)
V_WY    = 88
V_SX0   = 91                ;   the view's corner
V_SY0   = 94
V_SK    = 97                ;   zoom 0-6
V_PTS   = 98                ;   points so far (2 bytes)
V_V     = 100               ;   the corner chosen
V_VP    = 101               ;   the corner before (V_V + 1)
V_INL   = 102               ; IN pressed (went down) since POLL last acted
V_JPICK = 103               ; 1 F given: the next cell is a Julia set's c
V_PZ    = 104               ; z saved at iteration 2^k (6 bytes)

        .org 0x0000
        DIS
        .db 0x00
        LDI HIGH(MAIN)
        PHI R3
        LDI LOW(MAIN)
        PLO R3
        SEP R3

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

MAIN:   LDI HIGH(STACK)
        PHI R2
        LDI LOW(STACK)
        PLO R2
        SEX R2
        LDI HIGH(CALL)
        PHI R4
        LDI LOW(CALL)
        PLO R4
        LDI HIGH(RET)
        PHI R5
        LDI LOW(RET)
        PLO R5
        LDI HIGH(BLTGO)
        PHI R1
        LDI LOW(BLTGO)
        PLO R1
        LDI HIGH(SQR)
        PHI RC
        LDI LOW(SQR)
        PLO RC
        LDI HIGH(QP)
        PHI RB
        LDI LOW(QP)
        PLO RB
        LDI HIGH(ADDP)
        PHI R0
        LDI LOW(ADDP)
        PLO R0
        REQ
        LDI 0x79                ; clear 7800-79FF
        PHI RA
        LDI 0xFF
        PLO RA
        SEX RA
CLR:    LDI 0
        STXD
        GHI RA
        XRI 0x77
        BNZ CLR
        SEX R2
        LDI HIGH(VARS)
        PHI RD
        LDI V_RNGH
        PLO RD
        LDI 0x5A
        STR RD
        INC RD
        LDI 0x3C
        STR RD
        LDI V_MAXIT
        PLO RD
        LDI 64
        STR RD
        LDI V_RES
        PLO RD
        LDI 1
        STR RD
        LDI V_CYC
        PLO RD
        LDI 1
        STR RD
        LDI V_SPD
        PLO RD
        LDI 1
        STR RD
        LDI V_CURR
        PLO RD
        LDI 0xFF
        STR RD
        LDI V_KEYB              ; the keys as they are now are no key
        PLO RD
        SEX RD
        INP 4
        SEX R2
        LDI HIGH(JDEF)          ; the Julia set's c until a point is marked
        PHI RA
        LDI LOW(JDEF)
        PLO RA
        LDI V_JX
        PLO RD
        LDI 6
        PLO RE
JD1:    LDA RA
        STR RD
        INC RD
        DEC RE
        GLO RE
        BNZ JD1
        SEP R4
        .db HIGH(CARDINIT), LOW(CARDINIT)
        SEP R4
        .db HIGH(CLKFIND), LOW(CLKFIND)
        SEP R4
        .db HIGH(VIEWDEF), LOW(VIEWDEF)
        LBR NEWPIC

; ---------------------------------------------------------------------
;  The card
; ---------------------------------------------------------------------
; Register lists: RA -> [register, count, bytes...]..., FF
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

; Select a register: D
SEL:    STR R2
        OUT 3
        DEC R2
        SEP R5

; Write D to the data port
PUT:    STR R2
        OUT 2
        DEC R2
        SEP R5

; Stream R8 -> R7.0 x 8 bytes to the data port
STREAM: SEX R8
ST1:    OUT 2
        OUT 2
        OUT 2
        OUT 2
        OUT 2
        OUT 2
        OUT 2
        OUT 2
        DEC R7
        GLO R7
        BNZ ST1
        SEX R2
        SEP R5

; ADDR0 = R9.1 (high) : R9.0 (middle) : D (low), then VDATA0 selected
ADDR0:  PLO RF
        LDI 0x10
        STR R2
        OUT 3
        DEC R2
        GLO RF
        STR R2
        OUT 2
        DEC R2
        GLO R9
        STR R2
        OUT 2
        DEC R2
        GHI R9
        STR R2
        OUT 2
        DEC R2
        LDI 0x15
        STR R2
        OUT 3
        DEC R2
        SEP R5

; Wait for the start of the next vertical blank
WAITVB: INP 3
        SHL
        BDF WAITVB
WV2:    INP 3
        SHL
        BNF WV2
        SEP R5

; Start the blit in BLK.  SEP R1, back by SEP R3; uses RF.
        SEP R3
BLTGO:  INP 3                   ; the blitter ignores writes while busy
        ANI 0x40
        BNZ BLTGO
        LDI HIGH(BLK)
        PHI RF
        LDI LOW(BLK)
        PLO RF
        SEX RF
        OUT 3
        OUT 2
        OUT 2
        OUT 2
        OUT 2
        OUT 2
        OUT 2
        OUT 2
        OUT 2
        OUT 2
        OUT 2
        OUT 2
        OUT 2
        OUT 2
        OUT 2
        OUT 2
        OUT 2
        SEX R2
        BR BLTGO-1

; BLK's 16 fields from RA
BLKSET: LDI HIGH(BLK)
        PHI RF
        LDI LOW(BLK) + 1
        PLO RF
        LDI 16
        PLO RE
BS1:    LDA RA
        STR RF
        INC RF
        DEC RE
        GLO RE
        BNZ BS1
        SEP R5

CARDINIT:
        LDI HIGH(INITREGS)
        PHI RA
        LDI LOW(INITREGS)
        PLO RA
        SEP R4
        .db HIGH(WREGS), LOW(WREGS)
        LDI 0x20                ; palette 0: black, the inside
        SEP R4
        .db HIGH(SEL), LOW(SEL)
        LDI 0
        SEP R4
        .db HIGH(PUT), LOW(PUT)
        LDI 0
        SEP R4
        .db HIGH(PUT), LOW(PUT)
        LDI 0
        SEP R4
        .db HIGH(PUT), LOW(PUT)
        LDI 0
        SEP R4
        .db HIGH(PUT), LOW(PUT)
        SEP R4                  ; 1-64 the colour cycle
        .db HIGH(PALSET), LOW(PALSET)
        LDI 0x20                ; 224-239 the text
        SEP R4
        .db HIGH(SEL), LOW(SEL)
        LDI 224
        SEP R4
        .db HIGH(PUT), LOW(PUT)
        LDI HIGH(TEXTPAL)
        PHI R8
        LDI LOW(TEXTPAL)
        PLO R8
        LDI 6
        PLO R7
        SEP R4
        .db HIGH(STREAM), LOW(STREAM)
        LDI HIGH(T_ALL)         ; the text map cleared
        PHI RA
        LDI LOW(T_ALL)
        PLO RA
        SEP R4
        .db HIGH(BLKSET), LOW(BLKSET)
        SEP R1
        SEP R5

; Palette 1-64: the colour cycle V_PAL from phase V_PH
PALSET: LDI 0x20
        SEP R4
        .db HIGH(SEL), LOW(SEL)
        LDI 1
        SEP R4
        .db HIGH(PUT), LOW(PUT)         ; PAL_INDEX 1, PAL_DATA selected next
        LDI V_PH                ; R8 = CYC + 384 V_PAL + 3 V_PH
        PLO RD
        LDN RD
        STR R2
        SHL
        ADD
        PLO R8                  ; 3 ph (< 192)
        LDI V_PAL
        PLO RD
        LDN RD
        PLO R7                  ; pal
        SHR                     ; 384 pal = 256 pal + 128 pal: 128 pal = (pal >> 1) * 256 + (pal & 1) * 128
        STR R2
        GLO R7
        ADD                     ; pages: pal + (pal >> 1)
        ADI HIGH(CYC_FIRE)
        PHI R8
        GLO R7
        ANI 1
        BZ PS2
        GLO R8                  ; + 128
        ADI 128
        PLO R8
        GHI R8
        ADCI 0
        PHI R8
PS2:    LDI 24
        PLO R7
        SEP R4
        .db HIGH(STREAM), LOW(STREAM)
        SEP R5

; The picture cleared to 0
PCLEAR: LDI HIGH(B_PIC)
        PHI RA
        LDI LOW(B_PIC)
        PLO RA
        SEP R4
        .db HIGH(BLKSET), LOW(BLKSET)
        SEP R1
        SEP R5

; Text rows 0-27 cleared (the grid's marks, the help)
TCLEAR: LDI HIGH(T_TOP)
        PHI RA
        LDI LOW(T_TOP)
        PLO RA
        SEP R4
        .db HIGH(BLKSET), LOW(BLKSET)
        SEP R1
        SEP R5

; ADDR0 at text row R7.0, column R7.1
TADDR:  GLO R7
        SHL
        ADI LOW(TROW)
        PLO RA
        LDI HIGH(TROW)
        ADCI 0
        PHI RA
        GHI R7
        SHL
        STR R2
        LDA RA
        ADD
        PLO RE
        LDN RA
        ADCI 0
        PLO R9
        LDI 3
        PHI R9
        GLO RE
        SEP R4
        .db HIGH(ADDR0), LOW(ADDR0)
        SEP R5

; Text: R8 -> characters, 0, at row R7.0, column R7.1, attribute RE.1
PUTS:   SEP R4
        .db HIGH(TADDR), LOW(TADDR)
PU1:    LDA R8
        BZ PU9
        STR R2
        OUT 2
        DEC R2
        GHI RE
        STR R2
        OUT 2
        DEC R2
        BR PU1
PU9:    SEP R5

; One character D at row R7.0, column R7.1, attribute RE.1
PUTC:   STXD
        SEP R4
        .db HIGH(TADDR), LOW(TADDR)
        INC R2
        OUT 2
        DEC R2
        GHI RE
        STR R2
        OUT 2
        DEC R2
        SEP R5

; Texts: R8 -> [row, column, attribute, characters, 0]..., FF
TEXTS:  LDA R8
        XRI 0xFF
        LBZ TT9
        XRI 0xFF
        PLO R7
        LDA R8
        PHI R7
        LDA R8
        PHI RE
        SEP R4
        .db HIGH(PUTS), LOW(PUTS)
        LBR TEXTS
TT9:    SEP R5

; D = a random byte (xorshift16, as LANDER's)
RAND:   LDI V_RNGH
        PLO RD
        LDA RD
        PHI R9
        LDN RD
        PLO R9
        GHI R9
        SHR
        GLO R9
        SHRC
        STR R2
        GHI R9
        XOR
        PHI R9
        GLO R9
        SHR
        LDI 0
        SHRC
        STR R2
        GLO R9
        XOR
        PLO R9
        GHI R9
        SHR
        STR R2
        GLO R9
        XOR
        PLO R9
        STR R2
        GHI R9
        XOR
        PHI R9
        LDI V_RNGH
        PLO RD
        GHI R9
        STR RD
        INC RD
        GLO R9
        STR RD
        SEP R5

; The clock step nearest below CLKOUT now
CLKFIND:
        LDI 0x0F
        SEP R4
        .db HIGH(SEL), LOW(SEL)
        INP 2
        PLO RE
        LDI HIGH(CLKTAB)
        PHI RA
        LDI LOW(CLKTAB) + 1
        PLO RA
        LDI 0
        PLO R7
CF1:    GLO R7                  ; R7 = the last step at or below
        XRI 5
        BZ CF9
        LDA RA
        STR R2
        GLO RE
        SM
        BNF CF9                 ; CLKOUT < this step
        INC R7
        BR CF1
CF9:    LDI V_CLK
        PLO RD
        GLO R7
        STR RD
        SEP R5

; CLKOUT = the step V_CLK
CLKSET: LDI 0x0F
        SEP R4
        .db HIGH(SEL), LOW(SEL)
        LDI V_CLK
        PLO RD
        LDN RD
        ADI LOW(CLKTAB)
        PLO RA
        LDI HIGH(CLKTAB)
        PHI RA
        LDN RA
        SEP R4
        .db HIGH(PUT), LOW(PUT)
        SEP R5

; Count a frame (while drawing): V_FR, V_SEC, V_MIN
TICK:   LDI V_FR
        PLO RD
        LDN RD
        ADI 1
        STR RD
        XRI 60
        BNZ TK9
        STR RD
        INC RD
        LDN RD
        ADI 1
        STR RD
        XRI 60
        BNZ TK9
        STR RD
        INC RD
        LDN RD
        ADI 1
        BZ TK9                  ; (stays at 255)
        STR RD
TK9:    SEP R5

; Has a vertical blank gone by?  Then count it (IRQ_STATUS bit 0).  And
; a press of IN is kept for POLL (INEDGE, inline): a point can take many
; frames, and IN be pressed and let go meanwhile
FPOLL:  LDI V_INH
        PLO RD
        B4 FPD
        LDI 0
        STR RD
        BR FP0
FPD:    LDN RD
        BNZ FP0
        LDI 1
        STR RD
        LDI V_INL
        PLO RD
        LDI 1
        STR RD
FP0:    LDI 0x0A
        STR R2
        OUT 3
        DEC R2
        INP 2
        ANI 1
        BZ FP9
        LDI 0x0A
        STR R2
        OUT 3
        DEC R2
        LDI 1
        STR R2
        OUT 2
        DEC R2
        SEP R4
        .db HIGH(TICK), LOW(TICK)
FP9:    SEP R5

        .page
; ---------------------------------------------------------------------
;  Squares: RB the product, R0 the add, RC the square
; ---------------------------------------------------------------------
; R9 = RE.0 x RE.1 (bytes): T(a + b) - T(|a - b|).  SEP RB; back by SEP RC
        SEP RC
QP:     GHI RE
        STR R2                  ; b
        GLO RE
        SM                      ; a - b
        BDF QP1
        SDI 0
QP1:    PLO RF                  ; |a - b|
        GLO RE
        ADD                     ; a + b
        PLO RE
        LDI HIGH(QL)
        ADCI 0
        PHI RE                  ; RE -> QL[a + b]
        LDN RE
        PLO R9
        GHI RE
        ADI 2
        PHI RE
        LDN RE
        PHI R9                  ; R9 = T(a + b)
        LDI HIGH(QL) + 2
        PHI RF
        LDN RF
        STXD                    ; T(|a - b|) high
        LDI HIGH(QL)
        PHI RF
        LDN RF
        STR R2                  ; and low, below it
        GLO R9
        SM
        PLO R9
        INC R2
        GHI R9
        SMB
        PHI R9
        BR QP-1

; The sum at RA (low byte first) += R9, the carry carried on.  SEP R0; back by SEP RC
        SEP RC
ADDP:   SEX RA
        GLO R9
        ADD
        STR RA
        INC RA
        GHI R9
        ADC
        STR RA
AP1:    BNF AP9
        INC RA
        LDI 0
        ADC
        STR RA
        BR AP1
AP9:    SEX R2
        BR ADDP-1

; [R7] = [R8] squared (24 bits each, high byte first, in the variables'
; page).  SEP RC; back by SEP R3.  Uses RA, RE, RF, R9.
        SEP R3
SQR:    SEX R2
        LDI HIGH(VARS)
        PHI RA
        LDI V_M
        PLO RA
        LDN R8
        SHL
        BDF SQN
        LDA R8                  ; positive: copied
        STR RA
        INC RA
        LDA R8
        STR RA
        INC RA
        LDN R8
        STR RA
        BR SQM
SQN:    INC R8                  ; negative: 0 - it
        INC R8
        LDI V_M + 2
        PLO RA
        LDN R8
        SDI 0
        STR RA
        DEC R8
        DEC RA
        LDN R8
        SDBI 0
        STR RA
        DEC R8
        DEC RA
        LDN R8
        SDBI 0
        STR RA
SQM:    LDI V_ACC               ; the sum = 0
        PLO RA
        LDI 0
        STR RA
        INC RA
        STR RA
        INC RA
        STR RA
        INC RA
        STR RA
        INC RA
        STR RA
        LDI V_M + 2             ; 2 m0 m1 at byte 1
        PLO RA
        LDN RA
        PLO RE
        DEC RA
        LDN RA
        PHI RE
        SEP RB
        LDI V_ACC
        PLO RA
        SEP R0
        LDI V_ACC
        PLO RA
        SEP R0
        LDI V_M + 1             ; m1 m1 at byte 2
        PLO RA
        LDN RA
        PLO RE
        PHI RE
        SEP RB
        LDI V_ACC + 1
        PLO RA
        SEP R0
        LDI V_M + 2             ; 2 m0 m2 at byte 2
        PLO RA
        LDN RA
        PLO RE
        LDI V_M
        PLO RA
        LDN RA
        PHI RE
        SEP RB
        LDI V_ACC + 1
        PLO RA
        SEP R0
        LDI V_ACC + 1
        PLO RA
        SEP R0
        LDI V_M + 1             ; 2 m1 m2 at byte 3
        PLO RA
        LDN RA
        PLO RE
        DEC RA
        LDN RA
        PHI RE
        SEP RB
        LDI V_ACC + 2
        PLO RA
        SEP R0
        LDI V_ACC + 2
        PLO RA
        SEP R0
        LDI V_M                 ; m2 m2 at byte 4
        PLO RA
        LDN RA
        PLO RE
        PHI RE
        SEP RB
        LDI V_ACC + 3
        PLO RA
        SEP R0
        INC R7                  ; [R7] = bits 20-43: bytes 2-5 shifted 4
        INC R7
        LDI V_ACC + 1
        PLO RA
        LDA RA                  ; low: byte 2 >> 4 | byte 3 << 4
        SHR
        SHR
        SHR
        SHR
        STR R2
        LDN RA
        SHL
        SHL
        SHL
        SHL
        OR
        STR R7
        DEC R7
        LDA RA                  ; middle: byte 3 >> 4 | byte 4 << 4
        SHR
        SHR
        SHR
        SHR
        STR R2
        LDN RA
        SHL
        SHL
        SHL
        SHL
        OR
        STR R7
        DEC R7
        LDA RA                  ; high: byte 4 >> 4 | byte 5 << 4
        SHR
        SHR
        SHR
        SHR
        STR R2
        LDN RA
        SHL
        SHL
        SHL
        SHL
        OR
        STR R7
        BR SQR-1

        .page
; ---------------------------------------------------------------------
;  The point (V_X, V_Y): its colour in V_COL
; ---------------------------------------------------------------------
; RA -> CXT + 3 V_X, R9 -> CYT + 3 V_Y
PTABS:  LDI V_X                 ; 3x = x + 2x
        PLO RD
        LDA RD
        PHI RA
        LDN RD
        PLO RA
        SHL
        PLO R9
        GHI RA
        SHLC
        PHI R9
        GLO R9
        STR R2
        GLO RA
        ADD
        PLO RA
        GHI R9
        STR R2
        GHI RA
        ADC
        ADI HIGH(CXT)
        PHI RA
        LDI V_Y
        PLO RD
        LDN RD
        PLO R9
        SHL
        PLO RF
        LDI 0
        SHLC
        PHI RF
        GLO R9
        STR R2
        GLO RF
        ADD
        PLO R9
        GHI RF
        ADCI HIGH(CYT)
        PHI R9
        SEP R5

; Copy 3 bytes RA -> variable D
COPY3:  PLO RD
        LDA RA
        STR RD
        INC RD
        LDA RA
        STR RD
        INC RD
        LDA RA
        STR RD
        SEP R5

PIXEL:  SEP R4
        .db HIGH(PTABS), LOW(PTABS)
        LDI V_TYPE
        PLO RD
        LDN RD
        BNZ PXJ
        LDI V_CX                ; the Mandelbrot set: c = z = the point
        SEP R4
        .db HIGH(COPY3), LOW(COPY3)
        GHI R9
        PHI RA
        GLO R9
        PLO RA
        LDI V_CY
        SEP R4
        .db HIGH(COPY3), LOW(COPY3)
        SEP R4
        .db HIGH(INSIDE), LOW(INSIDE)
        PLO RE
        SEP R4
        .db HIGH(FPOLL), LOW(FPOLL)
        GLO RE
        BZ PX1
        LDI V_MAXIT             ; in the cardioid or the disc: inside
        PLO RD
        LDN RD
        PLO RE
        LDI V_N
        PLO RD
        GLO RE
        STR RD
        BR PXC
PX1:    LDI V_CX
        PLO R7
        LDI V_ZX
        PHI R7
        SEP R4
        .db HIGH(VCOPY), LOW(VCOPY)
        LDI V_CY
        PLO R7
        LDI V_ZY
        PHI R7
        SEP R4
        .db HIGH(VCOPY), LOW(VCOPY)
        BR PXI
PXJ:    LDI V_ZX                ; a Julia set: z = the point, c = V_JX, V_JY
        SEP R4
        .db HIGH(COPY3), LOW(COPY3)
        GHI R9
        PHI RA
        GLO R9
        PLO RA
        LDI V_ZY
        SEP R4
        .db HIGH(COPY3), LOW(COPY3)
        LDI HIGH(VARS)
        PHI RA
        LDI V_JX
        PLO RA
        LDI V_CX
        SEP R4
        .db HIGH(COPY3), LOW(COPY3)
        LDI V_CY
        SEP R4
        .db HIGH(COPY3), LOW(COPY3)
PXI:    SEP R4
        .db HIGH(ITER), LOW(ITER)
PXC:    LDI V_MAXIT             ; the colour: 0 inside, else 1 + n mod 64
        PLO RD
        LDN RD
        STR R2
        LDI V_N
        PLO RD
        LDN RD
        XOR
        BZ PX9
        LDN RD
        ANI 63
        ADI 1
PX9:    PLO RE
        LDI V_COL
        PLO RD
        GLO RE
        STR RD
        SEP R5

; The main cardioid or the disc left of it?  D = 1 if so.  c in V_CX, V_CY.
; The cardioid: q = (x - 1/4)^2 + y^2, in it if q (q + x - 1/4) <= y^2 / 4,
; as (2q + x - 1/4)^2 - (x - 1/4)^2 <= y^2; the disc: (x + 1)^2 + y^2 <= 1/16.
; Only where they can be: x in [-0.75, 0.375), |y| < 0.6875 (the high
; bytes -12 to 5 and -11 to 10), and x in [-1.25, -0.75), |y| < 0.25.
INSIDE: LDI HIGH(VARS)
        PHI R7
        PHI R8
        LDI V_CY                ; y's high byte + 11 in 0-21?
        PLO RD
        LDN RD
        ADI 11
        PLO RE
        SMI 22
        LBDF IN0
        LDI V_CX                ; x's high byte + 20 in 0-25?
        PLO RD
        LDN RD
        ADI 20
        PLO RF
        SMI 26
        LBDF IN0
        GLO RF
        SMI 8
        LBDF INC                ; 8-25: the cardioid's box
        GLO RE                  ; the disc's box: y's high byte -4 to 3
        SMI 7
        LBNF IN0
        SMI 8
        LBDF IN0
        LDI V_CY                ; Y2 = y^2
        PLO R8
        LDI V_Y2
        PLO R7
        SEP RC
        LDI V_CX                ; U = x + 1
        PLO RD
        LDA RD
        ADI 0x10
        PLO RE
        LDA RD
        PLO RF
        LDI V_U
        PLO RD
        GLO RE
        STR RD
        INC RD
        GLO RF
        STR RD
        INC RD
        LDI V_CX + 2
        PLO RA
        LDI HIGH(VARS)
        PHI RA
        LDN RA
        STR RD
        LDI V_U                 ; W = U^2
        PLO R8
        LDI V_W
        PLO R7
        SEP RC
        LDI V_W + 2             ; W + Y2 - 1/16 (0x010000) < 0 or = 0?
        PLO RA
        LDI V_Y2 + 2
        PLO R8
        SEX R8
        LDN RA
        ADD
        PLO RE
        DEC RA
        DEC R8
        LDN RA
        ADC
        PLO RF
        DEC RA
        DEC R8
        LDN RA
        ADC
        SEX R2
        PHI RF                  ; RF:RE.0 = W + Y2, at most 1/16 (0x010000): inside
        GHI RF
        BZ IN1
        XRI 1
        BNZ IN0
        GLO RF
        BNZ IN0
        GLO RE
        BZ IN1
        BR IN0
INC:    GLO RE                  ; the cardioid
        SMI 22
        LBDF IN0
        LDI V_CY                ; Y2 = y^2
        PLO R8
        LDI V_Y2
        PLO R7
        SEP RC
        LDI V_CX                ; U = x - 1/4
        PLO RD
        LDA RD
        SMI 0x04
        PLO RE
        LDA RD
        PLO RF
        LDN RD
        PLO R9
        LDI V_U
        PLO RD
        GLO RE
        STR RD
        INC RD
        GLO RF
        STR RD
        INC RD
        GLO R9
        STR RD
        LDI V_U                 ; W = U^2
        PLO R8
        LDI V_W
        PLO R7
        SEP RC
        LDI V_W + 2             ; S = 2 (W + Y2) + U
        PLO RA
        LDI V_Y2 + 2
        PLO R8
        LDI V_S + 2
        PLO R7
        SEX R8
        LDN RA
        ADD
        STR R7
        DEC RA
        DEC R8
        DEC R7
        LDN RA
        ADC
        STR R7
        DEC RA
        DEC R8
        DEC R7
        LDN RA
        ADC
        STR R7                  ; S = W + Y2 (= q)
        INC R7
        INC R7
        SEX R7
        LDN R7
        ADD
        STR R7
        DEC R7
        LDN R7
        ADC
        STR R7
        DEC R7
        LDN R7
        ADC
        STR R7                  ; S = 2q
        LDI V_U + 2
        PLO R8
        INC R7
        INC R7
        SEX R8
        LDN R7
        ADD
        STR R7
        DEC R7
        DEC R8
        LDN R7
        ADC
        STR R7
        DEC R7
        DEC R8
        LDN R7
        ADC
        STR R7                  ; S = 2q + U
        SEX R2
        LDI V_S                 ; T = S^2
        PLO R8
        LDI V_T
        PLO R7
        SEP RC
        LDI V_T + 2             ; T - W - Y2 <= 0: inside
        PLO RA
        LDI V_W + 2
        PLO R8
        SEX R8
        LDN RA
        SM
        STR RA
        DEC RA
        DEC R8
        LDN RA
        SMB
        STR RA
        DEC RA
        DEC R8
        LDN RA
        SMB
        STR RA
        LDI V_T + 2
        PLO RA
        LDI V_Y2 + 2
        PLO R8
        LDN RA
        SM
        PLO RE
        DEC RA
        DEC R8
        LDN RA
        SMB
        PLO RF
        DEC RA
        DEC R8
        LDN RA
        SMB
        SEX R2
        PHI RF
        ANI 0x80
        BNZ IN1                 ; negative
        GHI RF
        STR R2
        GLO RF
        OR
        STR R2
        GLO RE
        OR
        BZ IN1                  ; zero
IN0:    LDI 0
        SEP R5
IN1:    LDI 1
        SEP R5

        .page
; ---------------------------------------------------------------------
;  Iterate z = z^2 + c from V_ZX, V_ZY with c in V_CX, V_CY: V_N
; ---------------------------------------------------------------------
ITER:   LDI HIGH(VARS)
        PHI R7
        PHI R8
        PHI RA
        LDI V_N
        PLO RD
        LDI 0
        STR RD
        SEP R4
        .db HIGH(ZSAVE), LOW(ZSAVE)
IT1:    LDI V_ZX                ; x in [-2, 2)?  (its high byte + 0x20 < 0x40)
        PLO RD
        LDN RD
        ADI 0x20
        SMI 0x40
        LBDF ITX
        LDI V_ZY
        PLO RD
        LDN RD
        ADI 0x20
        SMI 0x40
        LBDF ITX
        LDI V_ZX                ; X2 = x^2
        PLO R8
        LDI V_X2
        PLO R7
        SEP RC
        LDI V_ZY                ; Y2 = y^2
        PLO R8
        LDI V_Y2
        PLO R7
        SEP RC
        LDI V_X2 + 2            ; U = X2 + Y2, 4 or more: out
        PLO RA
        LDI V_Y2 + 2
        PLO R8
        LDI V_U + 2
        PLO R7
        SEX R8
        LDN RA
        ADD
        STR R7
        DEC RA
        DEC R8
        DEC R7
        LDN RA
        ADC
        STR R7
        DEC RA
        DEC R8
        DEC R7
        LDN RA
        ADC
        STR R7
        SEX R2
        SMI 0x40
        LBDF ITX
        LDI V_MAXIT             ; n + 1, the most: inside
        PLO RD
        LDN RD
        STR R2
        LDI V_N
        PLO RD
        LDN RD
        ADI 1
        STR RD
        XOR
        LBZ ITX
        LDI V_ZX + 2            ; T = x + y
        PLO RA
        LDI V_ZY + 2
        PLO R8
        LDI V_T + 2
        PLO R7
        SEX R8
        LDN RA
        ADD
        STR R7
        DEC RA
        DEC R8
        DEC R7
        LDN RA
        ADC
        STR R7
        DEC RA
        DEC R8
        DEC R7
        LDN RA
        ADC
        STR R7
        SEX R2
        LDI V_T                 ; S = T^2
        PLO R8
        LDI V_S
        PLO R7
        SEP RC
        LDI V_S + 2             ; y = S - U + cy
        PLO RA
        LDI V_U + 2
        PLO R8
        LDI V_ZY + 2
        PLO R7
        SEX R8
        LDN RA
        SM
        STR R7
        DEC RA
        DEC R8
        DEC R7
        LDN RA
        SMB
        STR R7
        DEC RA
        DEC R8
        DEC R7
        LDN RA
        SMB
        STR R7
        LDI V_CY + 2
        PLO R8
        INC R7
        INC R7
        SEX R8
        LDN R7
        ADD
        STR R7
        DEC R7
        DEC R8
        LDN R7
        ADC
        STR R7
        DEC R7
        DEC R8
        LDN R7
        ADC
        STR R7
        LDI V_X2 + 2            ; x = X2 - Y2 + cx
        PLO RA
        LDI V_Y2 + 2
        PLO R8
        LDI V_ZX + 2
        PLO R7
        LDN RA
        SM
        STR R7
        DEC RA
        DEC R8
        DEC R7
        LDN RA
        SMB
        STR R7
        DEC RA
        DEC R8
        DEC R7
        LDN RA
        SMB
        STR R7
        LDI V_CX + 2
        PLO R8
        INC R7
        INC R7
        LDN R7
        ADD
        STR R7
        DEC R7
        DEC R8
        LDN R7
        ADC
        STR R7
        DEC R7
        DEC R8
        LDN R7
        ADC
        STR R7
        LDI V_ZX                ; z as it was at iteration 2^k: a cycle, inside
        PLO RA                  ; (a repeat never escapes: the colour is the same
        LDI V_PZ                ; as iterating on to the most)
        PLO R8
        LDA RA
        XOR
        LBNZ ITP
        INC R8
        LDA RA
        XOR
        LBNZ ITP
        INC R8
        LDA RA
        XOR
        LBNZ ITP
        INC R8
        LDA RA
        XOR
        LBNZ ITP
        INC R8
        LDA RA
        XOR
        LBNZ ITP
        INC R8
        LDA RA
        XOR
        LBNZ ITP
ITCYC:  SEX R2
        LDI V_MAXIT
        PLO RD
        LDN RD
        PLO RE
        LDI V_N
        PLO RD
        GLO RE
        STR RD
        LBR ITX
ITP:    SEX R2                  ; n a power of two: z saved
        LDI V_N
        PLO RD
        LDN RD
        SMI 1
        STR R2
        LDN RD
        AND
        LBNZ ITQ
        SEP R4
        .db HIGH(ZSAVE), LOW(ZSAVE)
ITQ:    SEP R4
        .db HIGH(FPOLL), LOW(FPOLL)
        LBR IT1
ITX:    SEX R2
        SEP R5

; V_PZ = z (6 bytes)
ZSAVE:  LDI V_ZX
        PLO RA
        LDI V_PZ
        PLO RD
        LDI 6
        PLO RE
ZS1:    LDA RA
        STR RD
        INC RD
        DEC RE
        GLO RE
        BNZ ZS1
        SEP R5

        .page
; ---------------------------------------------------------------------
;  The view
; ---------------------------------------------------------------------
; 24-bit variable D: shift left 1 (RD on its low byte after)
SHL3:   ADI 2
        PLO RD
        LDN RD
        SHL
        STR RD
        DEC RD
        LDN RD
        SHLC
        STR RD
        DEC RD
        LDN RD
        SHLC
        STR RD
        SEP R5

; Copy variable R7.0 -> variable R7.1 (3 bytes)
VCOPY:  GLO R7
        PLO RA
        LDI HIGH(VARS)
        PHI RA
        GHI R7
        PLO RD
        LDA RA
        STR RD
        INC RD
        LDA RA
        STR RD
        INC RD
        LDN RA
        STR RD
        SEP R5

; Variable R7.1 += variable R7.0 (3 bytes); with R8.0 = 1, -= instead
VADD:   GLO R7
        ADI 2
        PLO RA
        LDI HIGH(VARS)
        PHI RA
        GHI R7
        ADI 2
        PLO RD
        SEX RA
        GLO R8
        BNZ VA5
        LDN RD
        ADD
        STR RD
        DEC RA
        DEC RD
        LDN RD
        ADC
        STR RD
        DEC RA
        DEC RD
        LDN RD
        ADC
        STR RD
        SEX R2
        SEP R5
VA5:    LDN RD
        SM
        STR RD
        DEC RA
        DEC RD
        LDN RD
        SMB
        STR RD
        DEC RA
        DEC RD
        LDN RD
        SMB
        STR RD
        SEX R2
        SEP R5

; The view from its centre (V_CX, V_CY) and V_D: x0 = cx - 160 d, y0 = cy + 120 d
; (160 d = 128 d + 32 d, 120 d = 128 d - 8 d); then the tables
VIEWAT: LDI V_D                 ; U = d << 3
        PLO R7
        LDI V_U
        PHI R7
        SEP R4
        .db HIGH(VCOPY), LOW(VCOPY)
        LDI V_U
        SEP R4
        .db HIGH(SHL3), LOW(SHL3)
        LDI V_U
        SEP R4
        .db HIGH(SHL3), LOW(SHL3)
        LDI V_U
        SEP R4
        .db HIGH(SHL3), LOW(SHL3)
        LDI V_U                 ; W = U << 2 = 32 d
        PLO R7
        LDI V_W
        PHI R7
        SEP R4
        .db HIGH(VCOPY), LOW(VCOPY)
        LDI V_W
        SEP R4
        .db HIGH(SHL3), LOW(SHL3)
        LDI V_W
        SEP R4
        .db HIGH(SHL3), LOW(SHL3)
        LDI V_W                 ; S = W << 2 = 128 d
        PLO R7
        LDI V_S
        PHI R7
        SEP R4
        .db HIGH(VCOPY), LOW(VCOPY)
        LDI V_S
        SEP R4
        .db HIGH(SHL3), LOW(SHL3)
        LDI V_S
        SEP R4
        .db HIGH(SHL3), LOW(SHL3)
        LDI V_CX                ; x0 = cx - S - W
        PLO R7
        LDI V_X0
        PHI R7
        SEP R4
        .db HIGH(VCOPY), LOW(VCOPY)
        LDI 1
        PLO R8
        LDI V_S
        PLO R7
        LDI V_X0
        PHI R7
        SEP R4
        .db HIGH(VADD), LOW(VADD)
        LDI V_W
        PLO R7
        SEP R4
        .db HIGH(VADD), LOW(VADD)
        LDI V_CY                ; y0 = cy + S - U
        PLO R7
        LDI V_Y0
        PHI R7
        SEP R4
        .db HIGH(VCOPY), LOW(VCOPY)
        LDI 0
        PLO R8
        LDI V_S
        PLO R7
        LDI V_Y0
        PHI R7
        SEP R4
        .db HIGH(VADD), LOW(VADD)
        LDI 1
        PLO R8
        LDI V_U
        PLO R7
        SEP R4
        .db HIGH(VADD), LOW(VADD)
        ; and fall into the tables

; CXT[i] = x0 + i d (320), CYT[j] = y0 - j d (240)
TABLES: LDI HIGH(CXT)
        PHI RA
        LDI LOW(CXT)
        PLO RA
        LDI V_X0
        PLO RD
        LDI LOW(320)
        PLO RE
        LDI HIGH(320)
        PHI RE
        LDI 0
        PLO R8
        SEP R4
        .db HIGH(TABFILL), LOW(TABFILL)
        LDI HIGH(CYT)
        PHI RA
        LDI LOW(CYT)
        PLO RA
        LDI V_Y0
        PLO RD
        LDI 240
        PLO RE
        LDI 0
        PHI RE
        LDI 1
        PLO R8
        SEP R4
        .db HIGH(TABFILL), LOW(TABFILL)
        SEP R5

; RE entries at RA from variable RD.0 on, stepping by V_D (R8.0 = 1: down)
TABFILL:
        LDA RD                  ; R7.1:R7.0:R9.0 = the value
        PHI R7
        LDA RD
        PLO R7
        LDN RD
        PLO R9
TF1:    GHI R7
        STR RA
        INC RA
        GLO R7
        STR RA
        INC RA
        GLO R9
        STR RA
        INC RA
        LDI V_D + 2
        PLO RD
        SEX RD
        GLO R8
        BNZ TF5
        GLO R9
        ADD
        PLO R9
        DEC RD
        GLO R7
        ADC
        PLO R7
        DEC RD
        GHI R7
        ADC
        PHI R7
        BR TF6
TF5:    GLO R9
        SM
        PLO R9
        DEC RD
        GLO R7
        SMB
        PLO R7
        DEC RD
        GHI R7
        SMB
        PHI R7
TF6:    SEX R2
        DEC RE
        GLO RE
        LBNZ TF1
        GHI RE
        LBNZ TF1
        SEP R5

; The first view of the set shown: centre and d from VIEWTAB
VIEWDEF:
        LDI V_ZOOM
        PLO RD
        LDI 0
        STR RD
        LDI V_TYPE
        PLO RD
        LDN RD
        XRI 2
        LBZ SVIEWDEF
        LDN RD                  ; 9 type
        SHL
        SHL
        SHL
        STR R2
        LDN RD
        ADD
        ADI LOW(VIEWTAB)
        PLO RA
        LDI HIGH(VIEWTAB)
        PHI RA
        LDI V_CX
        SEP R4
        .db HIGH(COPY3), LOW(COPY3)
        LDI V_CY
        SEP R4
        .db HIGH(COPY3), LOW(COPY3)
        LDI V_D
        SEP R4
        .db HIGH(COPY3), LOW(COPY3)
        LBR VIEWAT

; The marked cell's centre into V_CX, V_CY (from the tables): column
; 20 c + 10, row 16 r + 8
CELLC:  SEP R4
        .db HIGH(CELLXY), LOW(CELLXY)
        LBR CELLT

; V_X, V_Y = the marked cell's centre in pixels
CELLXY: LDI V_CURC
        PLO RD
        LDN RD
        SHL
        SHL
        STR R2                  ; 4c
        SHL
        SHL
        ADD                     ; 20c (a carry from 256 up)
        PLO RE
        LDI 0
        SHLC
        PHI RE
        GLO RE
        ADI 10
        PLO RE
        GHI RE
        ADCI 0
        PHI RE
        LDI V_X
        PLO RD
        GHI RE
        STR RD
        INC RD
        GLO RE
        STR RD
        LDI V_CURR
        PLO RD
        LDN RD
        SHL
        SHL
        SHL
        SHL
        ADI 8
        PLO RE
        LDI V_Y
        PLO RD
        GLO RE
        STR RD
        SEP R5

; V_CX, V_CY = the point at pixel (V_X, V_Y), from the tables
CELLT:  SEP R4
        .db HIGH(PTABS), LOW(PTABS)
        LDI V_CX
        SEP R4
        .db HIGH(COPY3), LOW(COPY3)
        GHI R9
        PHI RA
        GLO R9
        PLO RA
        LDI V_CY
        SEP R4
        .db HIGH(COPY3), LOW(COPY3)
        SEP R5

; Zoom in x4 on the marked cell; D = 0 if too deep already (d < 8)
ZOOMIN: LDI V_D
        PLO RD
        LDA RD
        STR R2
        LDA RD
        OR
        STR R2
        LDN RD
        ANI 0xF8
        OR
        BZ ZI9
        SEP R4
        .db HIGH(CELLC), LOW(CELLC)
        LDI 2
        PLO RE
ZI1:    LDI V_D                 ; d >> 2 (positive)
        PLO RD
        LDN RD
        SHR
        STR RD
        INC RD
        LDN RD
        SHRC
        STR RD
        INC RD
        LDN RD
        SHRC
        STR RD
        DEC RE
        GLO RE
        BNZ ZI1
        LDI V_ZOOM
        PLO RD
        LDN RD
        ADI 1
        STR RD
        SEP R4
        .db HIGH(VIEWAT), LOW(VIEWAT)
        LDI 1
ZI9:    SEP R5

; Zoom out x4 about the centre; D = 0 if the view is the first already
ZOOMOUT:
        LDI V_ZOOM
        PLO RD
        LDN RD
        BZ ZO9
        SMI 1
        STR RD
        LDI CXT / 256 + 1       ; the centre: column 160, row 120
        PHI RA
        LDI LOW(CXT + 480)
        PLO RA
        LDI V_CX
        SEP R4
        .db HIGH(COPY3), LOW(COPY3)
        LDI HIGH(CYT + 360)
        PHI RA
        LDI LOW(CYT + 360)
        PLO RA
        LDI V_CY
        SEP R4
        .db HIGH(COPY3), LOW(COPY3)
        LDI V_D
        SEP R4
        .db HIGH(SHL3), LOW(SHL3)
        LDI V_D
        SEP R4
        .db HIGH(SHL3), LOW(SHL3)
        SEP R4
        .db HIGH(VIEWAT), LOW(VIEWAT)
        LDI 1
ZO9:    SEP R5

        .page
; ---------------------------------------------------------------------
;  Drawing
; ---------------------------------------------------------------------
; Fill the pass's block at (V_X, V_Y) with V_COL
FILL:   LDI V_Y                 ; R8 -> ROW320 + 3y
        PLO RD
        LDN RD
        PLO R8
        SHL
        PLO R9
        LDI 0
        SHLC
        PHI R9
        GLO R8
        STR R2
        GLO R9
        ADD
        PLO R8
        GHI R9
        ADCI 0
        PHI R8
        GLO R8
        ADI LOW(ROW320)
        PLO R8
        GHI R8
        ADCI HIGH(ROW320)
        PHI R8
        LDI HIGH(BLK)
        PHI RA
        LDI LOW(BLK) + 4
        PLO RA
        LDI V_X + 1
        PLO RD
        SEX RD
        LDA R8
        ADD
        STR RA
        INC RA
        DEC RD
        LDA R8
        ADC
        STR RA
        INC RA
        LDN R8
        ADCI 0
        STR RA
        INC RA
        SEX R2
        LDI V_STEP
        PLO RD
        LDN RD
        STR RA                  ; W
        INC RA
        LDI 0
        STR RA
        INC RA
        LDN RD
        STR RA                  ; H
        INC RA
        LDI 0
        STR RA
        INC RA
        INC RA
        INC RA
        LDI LOW(320)            ; DSTRIDE
        STR RA
        INC RA
        LDI HIGH(320)
        STR RA
        INC RA
        LDI V_COL
        PLO RD
        LDN RD
        STR RA                  ; VALUE
        INC RA
        LDI 0
        STR RA                  ; OP: fill
        SEP R1
        SEP R5

; A new picture: the set and view as they stand
NEWPIC: LDI HIGH(STACK)
        PHI R2
        LDI LOW(STACK)
        PLO R2
        SEX R2
        LDI HIGH(VARS)
        PHI RD
        LDI V_GO
        PLO RD
        LDI 0
        STR RD
        LDI V_DONE
        PLO RD
        LDI 0
        STR RD
        LDI V_FR
        PLO RD
        LDI 0
        STR RD
        INC RD
        STR RD
        INC RD
        STR RD
        LDI V_HELP
        PLO RD
        LDI 0
        STR RD
        SEP R4
        .db HIGH(PCLEAR), LOW(PCLEAR)
        SEP R4
        .db HIGH(TCLEAR), LOW(TCLEAR)
        SEP R4
        .db HIGH(STATUS2), LOW(STATUS2)
        LDI V_TYPE
        PLO RD
        LDN RD
        XRI 2
        LBZ SIERP
        LDI V_STEP
        PLO RD
        LDI 16
        STR RD
        INC RD
        LDI 1
        STR RD                  ; V_FIRST
PASS:   LDI V_Y
        PLO RD
        LDI 0
        STR RD
ROW:    SEP R4
        .db HIGH(STATUS), LOW(STATUS)
        LDI V_STEP              ; this row's first x and step: all of them in
        PLO RD                  ; the first pass and in the rows between the
        LDN RD                  ; last pass's, else the odd ones
        STR R2
        PLO RE
        LDI V_Y
        PLO RD
        LDN RD
        AND
        BNZ RW1
        LDI V_FIRST
        PLO RD
        LDN RD
        BNZ RW1
        GLO RE                  ; x = s, dx = 2s
        SHL
        PHI RE
        GLO RE
        BR RW2
RW1:    GLO RE                  ; x = 0, dx = s
        PHI RE
        LDI 0
RW2:    PLO RF
        LDI V_DX
        PLO RD
        GHI RE
        STR RD
        LDI V_X
        PLO RD
        LDI 0
        STR RD
        INC RD
        GLO RF
        STR RD
COL:    SEP R4
        .db HIGH(PIXEL), LOW(PIXEL)
        SEP R4
        .db HIGH(FILL), LOW(FILL)
        SEP R4
        .db HIGH(FPOLL), LOW(FPOLL)
        SEP R4
        .db HIGH(POLL), LOW(POLL)
        LDI V_GO
        PLO RD
        LDN RD
        XRI 1
        LBZ NEWPIC
        LDI V_DX                ; x += dx, to 320
        PLO RD
        LDN RD
        STR R2
        LDI V_X + 1
        PLO RD
        LDN RD
        ADD
        STR RD
        DEC RD
        LDN RD
        ADCI 0
        STR RD
        BZ COL                  ; (high byte 0: under 256)
        INC RD
        LDN RD
        SMI 64
        BNF COL
        LDI V_STEP              ; y += s, to 240
        PLO RD
        LDN RD
        STR R2
        LDI V_Y
        PLO RD
        LDN RD
        ADD
        STR RD
        SMI 240
        LBNF ROW
        LDI V_RES               ; the last pass?
        PLO RD
        LDN RD
        STR R2
        LDI V_STEP
        PLO RD
        LDN RD
        SM
        BZ DONE
        BNF DONE
NEXTP:  LDI V_STEP
        PLO RD
        LDN RD
        SHR
        STR RD
        INC RD
        LDI 0
        STR RD
        LBR PASS
DONE:   LDI V_DONE
        PLO RD
        LDI 1
        STR RD
        SEP R4
        .db HIGH(STATUS), LOW(STATUS)
IDLE:   SEP R4
        .db HIGH(WAITVB), LOW(WAITVB)
        SEP R4
        .db HIGH(CYCSTEP), LOW(CYCSTEP)
        SEP R4
        .db HIGH(POLL), LOW(POLL)
        LDI V_GO
        PLO RD
        LDN RD
        BZ IDLE
        XRI 1
        LBZ NEWPIC
        LDI 0                   ; 2: carry on to a finer last pass
        STR RD
        LDI V_TYPE
        PLO RD
        LDN RD
        XRI 2
        BZ IDLE
        LDI V_RES
        PLO RD
        LDN RD
        STR R2
        LDI V_STEP
        PLO RD
        LDN RD
        SM
        BZ IDLE
        BNF IDLE
        LDI V_DONE
        PLO RD
        LDI 0
        STR RD
        LBR NEXTP

; The colour cycle a step on, if on
CYCSTEP:
        LDI V_CYC
        PLO RD
        LDN RD
        BZ CS9
        LDI V_SPD
        PLO RD
        LDN RD
        STR R2
        LDI V_PH
        PLO RD
        LDN RD
        ADD
        ANI 63
        STR RD
        SEP R4
        .db HIGH(PALSET), LOW(PALSET)
CS9:    SEP R5

        .page
; ---------------------------------------------------------------------
;  The Sierpinski gasket: the chaos game.  A point moves halfway to a
;  corner chosen at random, and is drawn if in the view.  Points in
;  1/16384 pixel of the first view; zoom k shows 320 >> 2k of them across
;  from (V_SX0, V_SY0), each pixel 1 << (14 - 2k).
; ---------------------------------------------------------------------
SVIEWDEF:
        LDI V_SX0
        PLO RD
        LDI 0
        STR RD
        INC RD
        STR RD
        INC RD
        STR RD
        INC RD
        STR RD
        INC RD
        STR RD
        INC RD
        STR RD
        INC RD
        STR RD                  ; V_SK
        SEP R5

SIERP:  LDI HIGH(CORNERS)       ; start at the top corner
        PHI RA
        LDI LOW(CORNERS)
        PLO RA
        LDI V_WX
        SEP R4
        .db HIGH(COPY3), LOW(COPY3)
        LDI V_WY
        SEP R4
        .db HIGH(COPY3), LOW(COPY3)
        LDI V_PTS
        PLO RD
        LDI 0
        STR RD
        INC RD
        STR RD
        SEP R4
        .db HIGH(STATUS), LOW(STATUS)
SL1:    SEP R4
        .db HIGH(INEDGE), LOW(INEDGE)
SL0:    SEP R4
        .db HIGH(RAND), LOW(RAND)
        ANI 3
        XRI 3
        BZ SL1
        XRI 3
        PLO RE                  ; the corner: 0-2
        LDI V_V
        PLO RD
        LDN RD
        INC RD
        STR RD                  ; V_VP = the one before
        DEC RD
        GLO RE
        STR RD
        GLO RE                  ; RA -> CORNERS + 6 v
        SHL
        STR R2
        SHL
        ADD
        ADI LOW(CORNERS)
        PLO RA
        LDI HIGH(CORNERS)
        PHI RA
        LDI V_WX                ; W = (W + corner) / 2
        SEP R4
        .db HIGH(SHALF), LOW(SHALF)
        LDI V_WY
        SEP R4
        .db HIGH(SHALF), LOW(SHALF)
        LDI V_PTS               ; the first 16 points are not drawn
        PLO RD
        INC RD
        LDN RD
        ADI 1
        STR RD
        DEC RD
        LDN RD
        ADCI 0
        STR RD
        BNZ SL2
        INC RD
        LDN RD
        SMI 16
        BNF SL4
SL2:    SEP R4
        .db HIGH(SPLOT), LOW(SPLOT)
SL4:    LDI V_PTS + 1           ; every 32 points: the keys, the frames
        PLO RD
        LDN RD
        ANI 31
        BNZ SL1
        SEP R4
        .db HIGH(POLL), LOW(POLL)
        LDI V_GO
        PLO RD
        LDN RD
        XRI 1
        LBZ NEWPIC
        LDI 0
        STR RD
        LDI 0x0A                ; a frame gone by: count it, cycle the colours
        SEP R4
        .db HIGH(SEL), LOW(SEL)
        INP 2
        ANI 1
        BZ SL5
        LDI 0x0A
        SEP R4
        .db HIGH(SEL), LOW(SEL)
        LDI 1
        SEP R4
        .db HIGH(PUT), LOW(PUT)
        SEP R4
        .db HIGH(TICK), LOW(TICK)
        SEP R4
        .db HIGH(CYCSTEP), LOW(CYCSTEP)
SL5:    LDI V_PTS + 1           ; the status line every 256 points
        PLO RD
        LDN RD
        LBNZ SL1
        SEP R4
        .db HIGH(STATUS), LOW(STATUS)
        LBR SL1

; Variable D (24 bits) = (it + [RA..RA+2]) / 2; RA += 3
SHALF:  ADI 2
        PLO RD
        INC RA
        INC RA
        SEX RA
        LDN RD
        ADD
        STR RD
        DEC RD
        DEC RA
        LDN RD
        ADC
        STR RD
        DEC RD
        DEC RA
        LDN RD
        ADC
        SHRC                    ; (the carry back in)
        STR RD
        INC RD
        LDN RD
        SHRC
        STR RD
        INC RD
        LDN RD
        SHRC
        STR RD
        INC RA
        INC RA
        INC RA
        SEX R2
        SEP R5

; Draw the point W if it is in the view, colour 1 + 21 v
SPLOT:  LDI V_WX                ; U = WX - SX0, W = WY - SY0
        PLO R7
        LDI V_U
        PHI R7
        SEP R4
        .db HIGH(VCOPY), LOW(VCOPY)
        LDI 1
        PLO R8
        LDI V_SX0
        PLO R7
        LDI V_U
        PHI R7
        SEP R4
        .db HIGH(VADD), LOW(VADD)
        LDI V_WY
        PLO R7
        LDI V_W
        PHI R7
        SEP R4
        .db HIGH(VCOPY), LOW(VCOPY)
        LDI 1
        PLO R8
        LDI V_SY0
        PLO R7
        LDI V_W
        PHI R7
        SEP R4
        .db HIGH(VADD), LOW(VADD)
        LDI V_U                 ; negative: out
        PLO RD
        LDN RD
        ANI 0x80
        LBNZ SP9
        LDI V_W
        PLO RD
        LDN RD
        ANI 0x80
        LBNZ SP9
        LDI V_SK                ; >> 14 - 2k
        PLO RD
        LDN RD
        SHL
        SDI 14
        PLO RE
SP1:    GLO RE
        BZ SP3
        LDI V_U
        PLO RD
        LDN RD
        SHR
        STR RD
        INC RD
        LDN RD
        SHRC
        STR RD
        INC RD
        LDN RD
        SHRC
        STR RD
        LDI V_W
        PLO RD
        LDN RD
        SHR
        STR RD
        INC RD
        LDN RD
        SHRC
        STR RD
        INC RD
        LDN RD
        SHRC
        STR RD
        DEC RE
        BR SP1
SP3:    LDI V_U                 ; x < 320 (high byte 0, middle 0 or 1 with low < 64)
        PLO RD
        LDA RD
        LBNZ SP9
        LDA RD
        BZ SP4
        XRI 1
        LBNZ SP9
        LDN RD
        SMI 64
        LBDF SP9
SP4:    LDI V_W                 ; y < 240
        PLO RD
        LDA RD
        LBNZ SP9
        LDA RD
        LBNZ SP9
        LDN RD
        SMI 240
        LBDF SP9
        LDN RD                  ; R8 -> ROW320 + 3y
        PLO R8
        SHL
        PLO R9
        LDI 0
        SHLC
        PHI R9
        GLO R8
        STR R2
        GLO R9
        ADD
        PLO R8
        GHI R9
        ADCI 0
        PHI R8
        GLO R8
        ADI LOW(ROW320)
        PLO R8
        GHI R8
        ADCI HIGH(ROW320)
        PHI R8
        LDI V_U + 2             ; ADDR0 = the row + x
        PLO RD
        SEX RD
        LDA R8
        ADD
        PLO RE
        DEC RD
        LDA R8
        ADC
        PLO R9
        LDN R8
        ADCI 0
        PHI R9
        SEX R2
        GLO RE
        SEP R4
        .db HIGH(ADDR0), LOW(ADDR0)
        LDI V_VP                ; the colour: 1 + 7 (3 vp + v), by the last two corners
        PLO RD
        LDN RD
        STR R2
        SHL
        ADD
        DEC RD
        STR R2
        LDN RD
        ADD                     ; k = 3 vp + v
        STR R2
        SHL
        SHL
        SHL
        SM                      ; 7k
        ADI 1
        SEP R4
        .db HIGH(PUT), LOW(PUT)
SP9:    SEP R5

; Zoom in x4 on the marked cell: the cell's centre in points, the new
; corner 160 and 120 pixels of the new view before it
SZOOMIN:
        LDI V_SK
        PLO RD
        LDN RD
        XRI 6
        BZ SZ9                  ; D = 0: as deep as it goes
        SEP R4
        .db HIGH(CELLXY), LOW(CELLXY)
        SEP R4
        .db HIGH(SCENTRE), LOW(SCENTRE)
        LDI V_SK
        PLO RD
        LDN RD
        ADI 1
        STR RD
        SEP R4
        .db HIGH(SCORNER), LOW(SCORNER)
        LDI 1
SZ9:    SEP R5

; Zoom out x4 about the centre (column 160, row 120)
SZOOMOUT:
        LDI V_SK
        PLO RD
        LDN RD
        BZ SZ9
        LDI V_X                 ; the centre: 160, 120
        PLO RD
        LDI 0
        STR RD
        INC RD
        LDI 160
        STR RD
        LDI V_Y
        PLO RD
        LDI 120
        STR RD
        SEP R4
        .db HIGH(SCENTRE), LOW(SCENTRE)
        LDI V_SK
        PLO RD
        LDN RD
        SMI 1
        STR RD
        SEP R4
        .db HIGH(SCORNER), LOW(SCORNER)
        LDI 1
        SEP R5

; The point at pixel (V_X, V_Y) of the gasket's view: SX0 + V_X << (14 - 2k)
; into V_U, and V_W the same for y
SCENTRE:
        LDI V_X
        PLO RD
        LDA RD
        PHI RE
        LDN RD
        PLO RE
        LDI V_U
        PLO RD
        LDI 0
        STR RD
        INC RD
        GHI RE
        STR RD
        INC RD
        GLO RE
        STR RD
        LDI V_Y
        PLO RD
        LDN RD
        PLO RE
        LDI V_W
        PLO RD
        LDI 0
        STR RD
        INC RD
        STR RD
        INC RD
        GLO RE
        STR RD
        LDI V_SK
        PLO RD
        LDN RD
        SHL
        SDI 14
        PLO RE
SC1:    GLO RE
        BZ SC2
        LDI V_U
        SEP R4
        .db HIGH(SHL3), LOW(SHL3)
        LDI V_W
        SEP R4
        .db HIGH(SHL3), LOW(SHL3)
        DEC RE
        BR SC1
SC2:    LDI 0
        PLO R8
        LDI V_SX0
        PLO R7
        LDI V_U
        PHI R7
        SEP R4
        .db HIGH(VADD), LOW(VADD)
        LDI V_SY0
        PLO R7
        LDI V_W
        PHI R7
        SEP R4
        .db HIGH(VADD), LOW(VADD)
        SEP R5

; The corner from the centre (V_U, V_W) at zoom V_SK: SX0 = U - 160 << sh,
; SY0 = W - 120 << sh
SCORNER:
        LDI V_U
        PLO R7
        LDI V_SX0
        PHI R7
        SEP R4
        .db HIGH(VCOPY), LOW(VCOPY)
        LDI V_W
        PLO R7
        LDI V_SY0
        PHI R7
        SEP R4
        .db HIGH(VCOPY), LOW(VCOPY)
        LDI V_U                 ; U = 160, W = 120, shifted
        PLO RD
        LDI 0
        STR RD
        INC RD
        STR RD
        INC RD
        LDI 160
        STR RD
        LDI V_W
        PLO RD
        LDI 0
        STR RD
        INC RD
        STR RD
        INC RD
        LDI 120
        STR RD
        LDI V_SK
        PLO RD
        LDN RD
        SHL
        SDI 14
        PLO RE
SO1:    GLO RE
        BZ SO2
        LDI V_U
        SEP R4
        .db HIGH(SHL3), LOW(SHL3)
        LDI V_W
        SEP R4
        .db HIGH(SHL3), LOW(SHL3)
        DEC RE
        BR SO1
SO2:    LDI 1
        PLO R8
        LDI V_U
        PLO R7
        LDI V_SX0
        PHI R7
        SEP R4
        .db HIGH(VADD), LOW(VADD)
        LDI V_W
        PLO R7
        LDI V_SY0
        PHI R7
        SEP R4
        .db HIGH(VADD), LOW(VADD)
        SEP R5

        .page
; ---------------------------------------------------------------------
;  Keys
; ---------------------------------------------------------------------
; A new pair of keys shows what IN would do; IN does it
POLL:   SEX R2                  ; (again after ONKEY, which takes frames: IN
        INP 4                   ; acts on the keys as they are then)
        PLO RE
        LDI V_KEYB
        PLO RD
        LDN RD
        STR R2
        GLO RE
        XOR
        BZ PO2
        GLO RE
        STR RD
        SEP R4
        .db HIGH(ONKEY), LOW(ONKEY)
        BR POLL
PO2:    SEP R4                  ; IN pressed, here or since (FPOLL)?
        .db HIGH(INEDGE), LOW(INEDGE)
        LDI V_INL
        PLO RD
        LDN RD
        BZ PO9
        LDI 0
        STR RD
        SEP R4
        .db HIGH(ACTION), LOW(ACTION)
PO9:    SEP R5

; IN gone down since it was last seen up?  Then V_INL = 1
INEDGE: LDI V_INH
        PLO RD
        B4 IE1
        LDI 0
        STR RD
        SEP R5
IE1:    LDN RD
        BNZ IE9
        LDI 1
        STR RD
        LDI V_INL
        PLO RD
        LDI 1
        STR RD
IE9:    SEP R5

; The keys changed: the cell marked and the grid shown, or the command
; named on the second line
ONKEY:  LDI V_HELP              ; (help goes with the next key)
        PLO RD
        LDN RD
        BZ OK0
        LDI 0
        STR RD
        SEP R4
        .db HIGH(TCLEAR), LOW(TCLEAR)
OK0:    LDI V_KEYB
        PLO RD
        LDN RD
        ANI 0x0F
        XRI 0x0F
        BZ OK5
        LDN RD                  ; a cell: column, row
        SHR
        SHR
        SHR
        SHR
        PLO RE
        LDN RD
        ANI 0x0F
        PHI RE
        LDI V_CURC
        PLO RD
        GLO RE
        STR RD
        INC RD
        GHI RE
        STR RD
        SEP R4
        .db HIGH(GRID), LOW(GRID)
        LBR STATUS2
OK5:    SEP R4
        .db HIGH(TCLEAR), LOW(TCLEAR)
        LBR STATUS2

; The grid: column labels on row 0, row labels down column 0, the
; marked ones bright; corners where the zoom would go
GRID:   SEP R4
        .db HIGH(TCLEAR), LOW(TCLEAR)
        LDI V_HIDE
        PLO RD
        LDN RD
        LBNZ GR9
        LDI 0                   ; R7.0 row, R7.1 column, R8.0 the label
        PLO R8
GR1:    LDI 0
        PLO R7
        GLO R8                  ; column 5c + 2
        SHL
        SHL
        STR R2
        GLO R8
        ADD
        ADI 2
        PHI R7
        SEP R4
        .db HIGH(GLABEL), LOW(GLABEL)
        INC R8
        GLO R8
        XRI 16
        BNZ GR1
        LDI 0
        PLO R8
GR2:    GLO R8                  ; row 2r + 1, column 0
        SHL
        ADI 1
        PLO R7
        LDI 0
        PHI R7
        SEP R4
        .db HIGH(GLABEL), LOW(GLABEL)
        INC R8
        GLO R8
        XRI 14
        BNZ GR2
        LDI V_CURC              ; the corners: columns 5c - 8 and 5c + 12, rows 2r - 3, 2r + 4
        PLO RD
        LDN RD
        SHL
        SHL
        STR R2
        LDN RD
        ADD
        PLO R8                  ; 5c
        LDI V_CURR
        PLO RD
        LDN RD
        SHL
        PHI R8                  ; 2r
        GLO R8
        SMI 8
        PLO RE
        GHI R8
        SMI 3
        SEP R4
        .db HIGH(CORNER), LOW(CORNER)
        GLO R8
        ADI 12
        PLO RE
        GHI R8
        SMI 3
        SEP R4
        .db HIGH(CORNER), LOW(CORNER)
        GLO R8
        SMI 8
        PLO RE
        GHI R8
        ADI 4
        SEP R4
        .db HIGH(CORNER), LOW(CORNER)
        GLO R8
        ADI 12
        PLO RE
        GHI R8
        ADI 4
        SEP R4
        .db HIGH(CORNER), LOW(CORNER)
GR9:    SEP R5

; A label: the hex digit R8.0 at R7, bright if it is the marked column
; (on row 0) or row (in column 0)
GLABEL: GLO R8
        ADI LOW(HEXD)
        PLO RA
        LDI HIGH(HEXD)
        ADCI 0
        PHI RA
        LDI 0x06                ; grey
        PHI RE
        GLO R7
        BNZ GL2
        LDI V_CURC
        BR GL3
GL2:    LDI V_CURR
GL3:    PLO RD
        LDN RD
        STR R2
        GLO R8
        XOR
        BNZ GL4
        LDI 0x78                ; yellow on dark
        PHI RE
GL4:    LDN RA
        SEP R4
        .db HIGH(PUTC), LOW(PUTC)
        SEP R5

; A '+' at column RE.0, row D, if on the screen (columns 0-79, rows 0-27)
CORNER: PLO R7
        SMI 28
        BDF CO9
        GLO RE
        SMI 80
        BDF CO9
        GLO RE
        PHI R7
        LDI 0x08
        PHI RE
        LDI 0x2B
        SEP R4
        .db HIGH(PUTC), LOW(PUTC)
CO9:    SEP R5

; IN: do what the keys say
ACTION: LDI V_KEYB
        PLO RD
        LDN RD
        ANI 0x0F
        XRI 0x0F
        BZ AC5
        LDI V_JPICK             ; a cell: after 1 F, a Julia set's c
        PLO RD
        LDN RD
        BZ AC1
        LDI 0
        STR RD
        SEP R4
        .db HIGH(CELLC), LOW(CELLC)
        LDI HIGH(VARS)
        PHI RA
        LDI V_CX
        PLO RA
        LBR CJ3
AC1:    LDI V_TYPE              ; else zoom in on it
        PLO RD
        LDN RD
        XRI 2
        BZ AC2
        SEP R4
        .db HIGH(ZOOMIN), LOW(ZOOMIN)
        BR AC3
AC2:    SEP R4
        .db HIGH(SZOOMIN), LOW(SZOOMIN)
AC3:    BZ AC4
        LDI V_GO
        PLO RD
        LDI 1
        STR RD
AC4:    SEP R5
AC5:    LDN RD                  ; a command: the first key
        SHR
        SHR
        SHR
        SHR
        XRI 1                   ; (any but 1 F ends a Julia pick)
        BZ AC6
        LDI V_JPICK
        PLO RD
        LDI 0
        STR RD
AC6:    LDI V_KEYB
        PLO RD
        LDN RD
        SHR
        SHR
        SHR
        SHR
        SHL
        ADI LOW(CMDTAB)
        PLO RA
        LDI HIGH(CMDTAB)
        PHI RA
        LDI HIGH(JMPV)          ; jump there (its SEP R5 returns from ACTION)
        PHI RF
        LDI LOW(JMPV) + 1
        PLO RF
        LDA RA
        STR RF
        INC RF
        LDN RA
        STR RF
        LBR JMPV
JMPV:   LBR 0

C_MAND: LDI 0
C_SET:  PLO RE
        LDI V_TYPE
        PLO RD
        GLO RE
        STR RD
        SEP R4
        .db HIGH(VIEWDEF), LOW(VIEWDEF)
GO1:    LDI V_GO
        PLO RD
        LDI 1
        STR RD
        SEP R5
C_JUL:  LDI V_TYPE              ; the first 1 F: a cell next (not on the gasket)
        PLO RD
        LDN RD
        XRI 2
        BZ CJ2
        LDI V_JPICK
        PLO RD
        LDN RD
        BNZ CJ1
        LDI 1
        STR RD
        LBR STATUS2
CJ1:    LDI 0                   ; 1 F again: the classic c
        STR RD
CJ2:    LDI HIGH(JDEF)
        PHI RA
        LDI LOW(JDEF)
        PLO RA
CJ3:    LDI V_JX                ; c from RA
        SEP R4
        .db HIGH(COPY3), LOW(COPY3)
        LDI V_JY
        SEP R4
        .db HIGH(COPY3), LOW(COPY3)
        LDI 1
        LBR C_SET
C_SIER: LDI 2
        BR C_SET
C_OUT:  LDI V_TYPE
        PLO RD
        LDN RD
        XRI 2
        BZ CO2
        SEP R4
        .db HIGH(ZOOMOUT), LOW(ZOOMOUT)
        BR CO3
CO2:    SEP R4
        .db HIGH(SZOOMOUT), LOW(SZOOMOUT)
CO3:    BNZ GO1
        SEP R5
C_AGAIN: BR GO1
C_RES1: LDI 1
        BR CR
C_RES2: LDI 2
        BR CR
C_RES4: LDI 4
CR:     PLO RE
        LDI V_RES
        PLO RD
        GLO RE
        STR RD
        LDI V_GO                ; 2: carry on if finer (the pass loop and
        PLO RD                  ; IDLE look at V_RES)
        LDI 2
        STR RD
        LBR STATUS
C_UP:   LDI V_CLK
        PLO RD
        LDN RD
        XRI 5
        LBZ CU9
        LDN RD
        ADI 1
        STR RD
        LBR CU8
C_DOWN: LDI V_CLK
        PLO RD
        LDN RD
        BZ CU9
        SMI 1
        STR RD
CU8:    SEP R4
        .db HIGH(CLKSET), LOW(CLKSET)
CU9:    LBR STATUS
C_ITER: LDI V_MAXIT             ; 32, 64, 128, 250, 32
        PLO RD
        LDN RD
        XRI 250
        BZ CI2
        LDN RD
        SHL
        XRI 0                   ; (128 doubled is 0: 250 instead)
        BNZ CI3
        LDI 250
        BR CI3
CI2:    LDI 32
CI3:    STR RD
        LBR GO1
C_CYC:  LDI V_CYC
        PLO RD
        LDN RD
        XRI 1
        STR RD
        LBR STATUS
C_PAL:  LDI V_PAL
        PLO RD
        LDN RD
        ADI 1
        ANI 3
        STR RD
        SEP R4
        .db HIGH(PALSET), LOW(PALSET)
        LBR STATUS
C_SPD:  LDI V_SPD               ; 1, 2, 4, 1
        PLO RD
        LDN RD
        SHL
        XRI 8
        BNZ CS2
        LDI 1
        BR CS3
CS2:    XRI 8
CS3:    STR RD
        LBR STATUS
C_HIDE: LDI V_HIDE
        PLO RD
        LDN RD
        XRI 1
        STR RD
        SEP R4
        .db HIGH(TCLEAR), LOW(TCLEAR)
        LBR STATUS
C_HELP: LDI V_HELP
        PLO RD
        LDN RD
        XRI 1
        STR RD
        BZ CH2
        LDI HIGH(HELPT)
        PHI R8
        LDI LOW(HELPT)
        PLO R8
        SEP R4
        .db HIGH(TEXTS), LOW(TEXTS)
        SEP R5
CH2:    LBR TCLEAR

CMDTAB: .db HIGH(C_MAND), LOW(C_MAND), HIGH(C_JUL), LOW(C_JUL)
        .db HIGH(C_SIER), LOW(C_SIER), HIGH(C_OUT), LOW(C_OUT)
        .db HIGH(C_AGAIN), LOW(C_AGAIN), HIGH(C_RES1), LOW(C_RES1)
        .db HIGH(C_RES2), LOW(C_RES2), HIGH(C_RES4), LOW(C_RES4)
        .db HIGH(C_UP), LOW(C_UP), HIGH(C_DOWN), LOW(C_DOWN)
        .db HIGH(C_ITER), LOW(C_ITER), HIGH(C_CYC), LOW(C_CYC)
        .db HIGH(C_PAL), LOW(C_PAL), HIGH(C_SPD), LOW(C_SPD)
        .db HIGH(C_HIDE), LOW(C_HIDE), HIGH(C_HELP), LOW(C_HELP)

        .page
; ---------------------------------------------------------------------
;  The status lines (text rows 28 and 29, light on dark)
; ---------------------------------------------------------------------
; Copy R8 -> RA until 0 (the 0 not copied)
COPYS:  LDA R8
        BZ CP9
        STR RA
        INC RA
        BR COPYS
CP9:    SEP R5

; Spaces from RA to column D of the line at SBUF / SBUF2 (by RA's low byte)
PADTO:  STR R2
        GLO RA                  ; (SBUF at 00, SBUF2 at 60: columns are RA - start)
        SMI 0x60
        BDF PD1
        ADI 0x60
PD1:    SD                      ; D = column - here
        BZ PD9
        BNF PD9
        PLO RE
PD2:    LDI 0x20
        STR RA
        INC RA
        DEC RE
        GLO RE
        BNZ PD2
PD9:    SEP R5

; D as decimal at RA, R7.0 digits (1-3): DECIM with leading spaces,
; DECIMZ with leading zeros
DECIM:  PLO RE
        LDI 0
        BR DC0
DECIMZ: PLO RE
        LDI 1
DC0:    PHI R7
        LDI 0
        PHI RE                  ; tens
        PHI R9                  ; hundreds
D1:     GLO RE
        SMI 100
        BNF D2
        PLO RE
        GHI R9
        ADI 1
        PHI R9
        BR D1
D2:     GLO RE
        SMI 10
        BNF D3
        PLO RE
        GHI RE
        ADI 1
        PHI RE
        BR D2
D3:     GHI R7                  ; R9.0: digits are shown (not spaces) from here
        PLO R9
        GLO R7
        XRI 3
        BNZ D4
        GHI R9
        SEP R4
        .db HIGH(DIGIT), LOW(DIGIT)
D4:     GLO R7
        SMI 2
        BNF D5
        GHI RE
        SEP R4
        .db HIGH(DIGIT), LOW(DIGIT)
D5:     LDI 1
        PLO R9
        GLO RE
        SEP R4
        .db HIGH(DIGIT), LOW(DIGIT)
        SEP R5

; R7 (16 bits) as 5 decimal digits at RA, leading spaces
DEC16:  LDI 0
        PLO R9
        LDI HIGH(PW16)
        PHI R8
        LDI LOW(PW16)
        PLO R8
DX1:    LDI 0
        PLO RE
DX2:    GLO R7                  ; R7 - the power, while it does not borrow
        SEX R8
        INC R8
        SM
        PLO RF
        DEC R8
        GHI R7
        SMB
        SEX R2
        BNF DX3
        PHI R7
        GLO RF
        PLO R7
        INC RE
        BR DX2
DX3:    GLO RE
        SEP R4
        .db HIGH(DIGIT), LOW(DIGIT)
        INC R8
        INC R8
        GLO R8
        XRI LOW(PW16) + 8
        BNZ DX1
        LDI 1
        PLO R9
        GLO R7
        SEP R4
        .db HIGH(DIGIT), LOW(DIGIT)
        SEP R5

; The digit D at RA, or a space while R9.0 is 0 and D is 0
DIGIT:  PLO RF
        BZ DG1
        LDI 1
        PLO R9
DG1:    GLO R9
        BZ DG2
        GLO RF
        ADI 0x30
        BR DG3
DG2:    LDI 0x20
DG3:    STR RA
        INC RA
        SEP R5

; Line 1: the set, zoom, pass and row, time, clock, iterations, resolution
STATUS: LDI V_HIDE
        PLO RD
        LDN RD
        LBNZ STHID
        LDI HIGH(SBUF)
        PHI RA
        LDI LOW(SBUF)
        PLO RA
        LDI V_TYPE              ; the set's name (11 characters)
        PLO RD
        LDN RD
        SHL
        STR R2
        SHL
        SHL
        ADD
        STR R2
        LDN RD
        ADD                     ; 11 type
        ADI LOW(NAMES)
        PLO R8
        LDI HIGH(NAMES)
        ADCI 0
        PHI R8
        SEP R4
        .db HIGH(COPYS), LOW(COPYS)
        LDI V_TYPE
        PLO RD
        LDN RD
        XRI 2
        LBZ STS
        LDI HIGH(S_ZOOM)        ; " zoom 4^n"
        PHI R8
        LDI LOW(S_ZOOM)
        PLO R8
        SEP R4
        .db HIGH(COPYS), LOW(COPYS)
        LDI V_ZOOM
        PLO RD
        LDN RD
        PLO RE
        LDI 2
        PLO R7
        GLO RE
        SEP R4
        .db HIGH(DECIM), LOW(DECIM)
        LDI V_DONE
        PLO RD
        LDN RD
        BZ ST2
        LDI HIGH(S_DONE)
        PHI R8
        LDI LOW(S_DONE)
        PLO R8
        SEP R4
        .db HIGH(COPYS), LOW(COPYS)
        LBR ST3
ST2:    LDI HIGH(S_PASS)        ; "  16x16 row 123"
        PHI R8
        LDI LOW(S_PASS)
        PLO R8
        SEP R4
        .db HIGH(COPYS), LOW(COPYS)
        LDI V_STEP
        PLO RD
        LDN RD
        SEP R4
        .db HIGH(STEPN), LOW(STEPN)
        LDI 0x78
        STR RA
        INC RA
        LDI V_STEP
        PLO RD
        LDN RD
        SEP R4
        .db HIGH(STEPN), LOW(STEPN)
        LDI HIGH(S_ROW)
        PHI R8
        LDI LOW(S_ROW)
        PLO R8
        SEP R4
        .db HIGH(COPYS), LOW(COPYS)
        LDI V_Y
        PLO RD
        LDN RD
        PLO RE
        LDI 3
        PLO R7
        GLO RE
        SEP R4
        .db HIGH(DECIM), LOW(DECIM)
ST3:    LDI 34
        SEP R4
        .db HIGH(PADTO), LOW(PADTO)
        LBR STT
STS:    LDI HIGH(S_ZOOM)        ; the gasket: zoom, points
        PHI R8
        LDI LOW(S_ZOOM)
        PLO R8
        SEP R4
        .db HIGH(COPYS), LOW(COPYS)
        LDI V_SK
        PLO RD
        LDN RD
        PLO RE
        LDI 2
        PLO R7
        GLO RE
        SEP R4
        .db HIGH(DECIM), LOW(DECIM)
        LDI HIGH(S_PTS)
        PHI R8
        LDI LOW(S_PTS)
        PLO R8
        SEP R4
        .db HIGH(COPYS), LOW(COPYS)
        LDI V_PTS               ; the points so far
        PLO RD
        LDA RD
        PHI R7
        LDN RD
        PLO R7
        SEP R4
        .db HIGH(DEC16), LOW(DEC16)
        LDI 34
        SEP R4
        .db HIGH(PADTO), LOW(PADTO)
STT:    LDI V_MIN               ; "m:ss"
        PLO RD
        LDN RD
        PLO RE
        LDI 3
        PLO R7
        GLO RE
        SEP R4
        .db HIGH(DECIM), LOW(DECIM)
        LDI 0x3A
        STR RA
        INC RA
        LDI V_SEC
        PLO RD
        LDN RD
        PLO RE
        LDI 2
        PLO R7
        GLO RE
        SEP R4
        .db HIGH(DECIMZ), LOW(DECIMZ)
        LDI 42
        SEP R4
        .db HIGH(PADTO), LOW(PADTO)
        SEP R4
        .db HIGH(HOSTMHZ), LOW(HOSTMHZ)
        LDI HIGH(S_MHZ)
        PHI R8
        LDI LOW(S_MHZ)
        PLO R8
        SEP R4
        .db HIGH(COPYS), LOW(COPYS)
        LDI V_TYPE
        PLO RD
        LDN RD
        XRI 2
        LBZ ST7
        LDI V_MAXIT
        PLO RD
        LDN RD
        PLO RE
        LDI 3
        PLO R7
        GLO RE
        SEP R4
        .db HIGH(DECIM), LOW(DECIM)
        LDI HIGH(S_IT)
        PHI R8
        LDI LOW(S_IT)
        PLO R8
        SEP R4
        .db HIGH(COPYS), LOW(COPYS)
        LDI V_RES               ; the last pass
        PLO RD
        LDN RD
        SMI 1
        SHL
        SHL
        STR R2
        SHL
        ADD                     ; 12 (res - 1): 0, 12, 36
        ADI LOW(RESNAMES)
        PLO R8
        LDI HIGH(RESNAMES)
        ADCI 0
        PHI R8
        SEP R4
        .db HIGH(COPYS), LOW(COPYS)
ST7:    LDI V_CYC
        PLO RD
        LDN RD
        BZ ST8
        LDI HIGH(S_CYC)
        PHI R8
        LDI LOW(S_CYC)
        PLO R8
        SEP R4
        .db HIGH(COPYS), LOW(COPYS)
ST8:    LDI 80
        SEP R4
        .db HIGH(PADTO), LOW(PADTO)
        LDI 0
        STR RA
        LDI HIGH(SBUF)
        PHI R8
        LDI LOW(SBUF)
        PLO R8
        LDI 28
        PLO R7
        LDI 0
        PHI R7
        LDI 0x79                ; light on dark
        PHI RE
        LBR PUTS
STHID:  SEP R5

; The block size D as digits: 1, 2, 4, 8, 16
STEPN:  XRI 16
        BNZ SN2
        LDI 0x31
        STR RA
        INC RA
        LDI 0x36
        BR SN3
SN2:    XRI 16
        ADI 0x30
SN3:    STR RA
        INC RA
        SEP R5

; The clock the card measures (HOSTCLK, 10 kHz units) as "d.dd" at RA
HOSTMHZ:
        LDI 0x70
        SEP R4
        .db HIGH(SEL), LOW(SEL)
        SEX RD
        LDI V_TMP
        PLO RD
        INP 2                   ; low byte (latches the high byte)
        INC RD
        INP 2
        SEX R2
        LDI 0x30
        PLO R9
HM1:    LDI V_TMP               ; hundreds = MHz
        PLO RD
        LDN RD
        SMI 100
        STR RD
        INC RD
        LDN RD
        SMBI 0
        STR RD
        BNF HM2
        INC R9
        BR HM1
HM2:    DEC RD
        LDN RD
        ADI 100
        PLO RE
        GLO R9
        STR RA
        INC RA
        LDI 0x2E
        STR RA
        INC RA
        LDI 2
        PLO R7
        GLO RE
        LBR DECIMZ

; Line 2: the keys and what IN would do
STATUS2:
        LDI V_HIDE
        PLO RD
        LDN RD
        LBNZ STHID
        LDI HIGH(SBUF2)
        PHI RA
        LDI LOW(SBUF2)
        PLO RA
        LDI HIGH(S_KEYS)        ; "keys 3 5  IN: "
        PHI R8
        LDI LOW(S_KEYS)
        PLO R8
        SEP R4
        .db HIGH(COPYS), LOW(COPYS)
        LDI V_KEYB
        PLO RD
        LDN RD
        SHR
        SHR
        SHR
        SHR
        SEP R4
        .db HIGH(HEXC), LOW(HEXC)
        LDI 0x20
        STR RA
        INC RA
        LDN RD
        ANI 0x0F
        SEP R4
        .db HIGH(HEXC), LOW(HEXC)
        LDI HIGH(S_IN)
        PHI R8
        LDI LOW(S_IN)
        PLO R8
        SEP R4
        .db HIGH(COPYS), LOW(COPYS)
        LDN RD                  ; a cell: "zoom in here"; F: command c's name
        ANI 0x0F
        XRI 0x0F
        BZ S22
        LDI V_JPICK
        PLO RD
        LDN RD
        BZ S21
        LDI HIGH(S_JCELL)
        PHI R8
        LDI LOW(S_JCELL)
        PLO R8
        BR S23
S21:    LDI HIGH(S_ZIN)
        PHI R8
        LDI LOW(S_ZIN)
        PLO R8
        BR S23
S22:    LDI V_JPICK             ; 1 F under a pick: the classic c
        PLO RD
        LDN RD
        BZ S22B
        LDI V_KEYB
        PLO RD
        LDN RD
        XRI 0x1F
        BNZ S22B
        LDI HIGH(S_JDEF)
        PHI R8
        LDI LOW(S_JDEF)
        PLO R8
        BR S23
S22B:   LDI V_KEYB
        PLO RD
        LDN RD
        ANI 0xF0                ; 16 c: the names are 16 bytes each
        ADI LOW(CMDN)
        PLO R8
        LDI HIGH(CMDN)
        ADCI 0
        PHI R8
S23:    SEP R4
        .db HIGH(COPYS), LOW(COPYS)
        LDI 46
        SEP R4
        .db HIGH(PADTO), LOW(PADTO)
        LDI HIGH(S_HINT)
        PHI R8
        LDI LOW(S_HINT)
        PLO R8
        SEP R4
        .db HIGH(COPYS), LOW(COPYS)
        LDI 80
        SEP R4
        .db HIGH(PADTO), LOW(PADTO)
        LDI 0
        STR RA
        LDI HIGH(SBUF2)
        PHI R8
        LDI LOW(SBUF2)
        PLO R8
        LDI 29
        PLO R7
        LDI 0
        PHI R7
        LDI 0x79
        PHI RE
        LBR PUTS

; The hex digit D at RA
HEXC:   ADI LOW(HEXD)
        PLO R8
        LDI HIGH(HEXD)
        ADCI 0
        PHI R8
        LDN R8
        STR RA
        INC RA
        SEP R5

        .page
; ---------------------------------------------------------------------
;  Data
; ---------------------------------------------------------------------
INITREGS:
        .db 0x08, 1, 0x80               ; CTRL: reset
        .db 0x0E, 1, 0                  ; BACKDROP black
        .db 0x30, 16, 0x0D, 0x11, 0x00, 0x00, 0x00, 0x00, 0x00, LOW(320), HIGH(320), 0, 0, 0, 0, 0, 240, 0
        .db 0x40, 16, 0x32, 0x00, 0x00, 0x00, 0x03, 0xF0, 0x03, 160, 0, 0, 0, 0, 0, 0xE0, 30, 0
        .db 0xFF
BLK:    .db 0x60, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
B_PIC:  .db 0, 0, 0,  0, 0, 0,  LOW(320), HIGH(320), 240, 0,  0, 0,  LOW(320), HIGH(320), 0, 0
T_ALL:  .db 0, 0, 0,  0x00, 0x00, 0x03,  160, 0, 30, 0,  0, 0,  160, 0, 0, 0
T_TOP:  .db 0, 0, 0,  0x00, 0x00, 0x03,  160, 0, 28, 0,  0, 0,  160, 0, 0, 0
; the first views: centre x, y and a pixel's width (3.5 / 320)
VIEWTAB: .db 0xF4, 0x00, 0x00,  0x00, 0x00, 0x00,  0x00, 0x2C, 0xCD
        .db 0x00, 0x00, 0x00,  0x00, 0x00, 0x00,  0x00, 0x2C, 0xCD
; the Julia set's c until a point is marked: -0.8 + 0.156i
JDEF:   .db 0xF3, 0x33, 0x33,  0x02, 0x7E, 0xFA
; the gasket's corners, in 1/16384 pixel: (160, 4), (4, 236), (316, 236)
CORNERS: .db 0x28, 0x00, 0x00,  0x01, 0x00, 0x00
        .db 0x01, 0x00, 0x00,  0x3B, 0x00, 0x00
        .db 0x4F, 0x00, 0x00,  0x3B, 0x00, 0x00
; CLKOUT in 100 kHz units (SPEC 4.7)
CLKTAB: .db 18, 25, 32, 40, 50, 64
HEXD:   .db "0123456789ABCDEF"
NAMES:  .db "MANDELBROT", 0, "JULIA SET ", 0, "SIERPINSKI", 0
S_ZOOM: .db "  zoom ", 0
S_DONE: .db "  done", 0
S_PASS: .db "  ", 0
S_ROW:  .db " row ", 0
S_PTS:  .db "  points", 0
PW16:   .db 0x27, 0x10, 0x03, 0xE8, 0x00, 0x64, 0x00, 0x0A
S_MHZ:  .db " MHz   ", 0
S_IT:   .db " iter.  ", 0
RESNAMES: .db "to 1x1", 0, 0, 0, 0, 0, 0, "to 2x2", 0, 0, 0, 0, 0, 0
        .db "      ", 0, 0, 0, 0, 0, 0, "to 4x4", 0, 0, 0, 0, 0, 0
S_CYC:  .db "  cycling", 0
S_KEYS: .db "keys ", 0
S_IN:   .db "  IN: ", 0
S_ZIN:  .db "zoom in on that cell", 0
S_JCELL: .db "the Julia set there", 0
S_JDEF: .db "Julia, c = -0.8+0.156i", 0
S_HINT: .db "two keys, then IN.  F F: help", 0
        .page
CMDN:   .db "the Mandelbrot", 0, 0
        .db "Julia: a cell ", 0, 0
        .db "the Sierpinski", 0, 0
        .db "zoom out      ", 0, 0
        .db "draw again    ", 0, 0
        .db "every pixel   ", 0, 0
        .db "2x2 blocks    ", 0, 0
        .db "4x4 blocks    ", 0, 0
        .db "clock faster  ", 0, 0
        .db "clock slower  ", 0, 0
        .db "iterations    ", 0, 0
        .db "cycling on/off", 0, 0
        .db "next colours  ", 0, 0
        .db "cycle speed   ", 0, 0
        .db "status lines  ", 0, 0
        .db "help on/off   ", 0, 0
HELPT:  .db 3, 18, 0x79, " FRACTAL: two keys, then IN                    ", 0
        .db 4, 18, 0x79, "                                               ", 0
        .db 5, 18, 0x79, " column 0-F, row 0-E   zoom in x4 there        ", 0
        .db 6, 18, 0x79, " 0 F  the Mandelbrot set                       ", 0
        .db 7, 18, 0x79, " 1 F  a Julia set: then a cell and IN (its c), ", 0
        .db 8, 18, 0x79, "      or 1 F and IN again (c = -0.8 + 0.156i)  ", 0
        .db 9, 18, 0x79, " 2 F  the Sierpinski gasket                    ", 0
        .db 10, 18, 0x79, " 3 F  zoom out x4     4 F  draw again          ", 0
        .db 11, 18, 0x79, " 5 F  every pixel  6 F  2x2  7 F  4x4 blocks   ", 0
        .db 12, 18, 0x79, " 8 F  the clock up    9 F  down                ", 0
        .db 13, 18, 0x79, " A F  iterations 32, 64, 128, 250              ", 0
        .db 14, 18, 0x79, " B F  colour cycling  C F  colours  D F  speed ", 0
        .db 15, 18, 0x79, " E F  status lines    F F  this help           ", 0
        .db 16, 18, 0x79, "                                               ", 0
        .db 17, 18, 0x79, " IN again repeats: 3 F, IN, IN zooms out x16   ", 0
        .db 0xFF

; ==== generated by tools/fractal.py: do not edit below this line ====
; Everything below comes from tools/fractal.py.

        .page
; quarter squares n*n/4, n = 0-511: low bytes (two pages)
QL:     .db 0x00, 0x00, 0x01, 0x02, 0x04, 0x06, 0x09, 0x0C, 0x10, 0x14, 0x19, 0x1E, 0x24, 0x2A, 0x31, 0x38
        .db 0x40, 0x48, 0x51, 0x5A, 0x64, 0x6E, 0x79, 0x84, 0x90, 0x9C, 0xA9, 0xB6, 0xC4, 0xD2, 0xE1, 0xF0
        .db 0x00, 0x10, 0x21, 0x32, 0x44, 0x56, 0x69, 0x7C, 0x90, 0xA4, 0xB9, 0xCE, 0xE4, 0xFA, 0x11, 0x28
        .db 0x40, 0x58, 0x71, 0x8A, 0xA4, 0xBE, 0xD9, 0xF4, 0x10, 0x2C, 0x49, 0x66, 0x84, 0xA2, 0xC1, 0xE0
        .db 0x00, 0x20, 0x41, 0x62, 0x84, 0xA6, 0xC9, 0xEC, 0x10, 0x34, 0x59, 0x7E, 0xA4, 0xCA, 0xF1, 0x18
        .db 0x40, 0x68, 0x91, 0xBA, 0xE4, 0x0E, 0x39, 0x64, 0x90, 0xBC, 0xE9, 0x16, 0x44, 0x72, 0xA1, 0xD0
        .db 0x00, 0x30, 0x61, 0x92, 0xC4, 0xF6, 0x29, 0x5C, 0x90, 0xC4, 0xF9, 0x2E, 0x64, 0x9A, 0xD1, 0x08
        .db 0x40, 0x78, 0xB1, 0xEA, 0x24, 0x5E, 0x99, 0xD4, 0x10, 0x4C, 0x89, 0xC6, 0x04, 0x42, 0x81, 0xC0
        .db 0x00, 0x40, 0x81, 0xC2, 0x04, 0x46, 0x89, 0xCC, 0x10, 0x54, 0x99, 0xDE, 0x24, 0x6A, 0xB1, 0xF8
        .db 0x40, 0x88, 0xD1, 0x1A, 0x64, 0xAE, 0xF9, 0x44, 0x90, 0xDC, 0x29, 0x76, 0xC4, 0x12, 0x61, 0xB0
        .db 0x00, 0x50, 0xA1, 0xF2, 0x44, 0x96, 0xE9, 0x3C, 0x90, 0xE4, 0x39, 0x8E, 0xE4, 0x3A, 0x91, 0xE8
        .db 0x40, 0x98, 0xF1, 0x4A, 0xA4, 0xFE, 0x59, 0xB4, 0x10, 0x6C, 0xC9, 0x26, 0x84, 0xE2, 0x41, 0xA0
        .db 0x00, 0x60, 0xC1, 0x22, 0x84, 0xE6, 0x49, 0xAC, 0x10, 0x74, 0xD9, 0x3E, 0xA4, 0x0A, 0x71, 0xD8
        .db 0x40, 0xA8, 0x11, 0x7A, 0xE4, 0x4E, 0xB9, 0x24, 0x90, 0xFC, 0x69, 0xD6, 0x44, 0xB2, 0x21, 0x90
        .db 0x00, 0x70, 0xE1, 0x52, 0xC4, 0x36, 0xA9, 0x1C, 0x90, 0x04, 0x79, 0xEE, 0x64, 0xDA, 0x51, 0xC8
        .db 0x40, 0xB8, 0x31, 0xAA, 0x24, 0x9E, 0x19, 0x94, 0x10, 0x8C, 0x09, 0x86, 0x04, 0x82, 0x01, 0x80
        .db 0x00, 0x80, 0x01, 0x82, 0x04, 0x86, 0x09, 0x8C, 0x10, 0x94, 0x19, 0x9E, 0x24, 0xAA, 0x31, 0xB8
        .db 0x40, 0xC8, 0x51, 0xDA, 0x64, 0xEE, 0x79, 0x04, 0x90, 0x1C, 0xA9, 0x36, 0xC4, 0x52, 0xE1, 0x70
        .db 0x00, 0x90, 0x21, 0xB2, 0x44, 0xD6, 0x69, 0xFC, 0x90, 0x24, 0xB9, 0x4E, 0xE4, 0x7A, 0x11, 0xA8
        .db 0x40, 0xD8, 0x71, 0x0A, 0xA4, 0x3E, 0xD9, 0x74, 0x10, 0xAC, 0x49, 0xE6, 0x84, 0x22, 0xC1, 0x60
        .db 0x00, 0xA0, 0x41, 0xE2, 0x84, 0x26, 0xC9, 0x6C, 0x10, 0xB4, 0x59, 0xFE, 0xA4, 0x4A, 0xF1, 0x98
        .db 0x40, 0xE8, 0x91, 0x3A, 0xE4, 0x8E, 0x39, 0xE4, 0x90, 0x3C, 0xE9, 0x96, 0x44, 0xF2, 0xA1, 0x50
        .db 0x00, 0xB0, 0x61, 0x12, 0xC4, 0x76, 0x29, 0xDC, 0x90, 0x44, 0xF9, 0xAE, 0x64, 0x1A, 0xD1, 0x88
        .db 0x40, 0xF8, 0xB1, 0x6A, 0x24, 0xDE, 0x99, 0x54, 0x10, 0xCC, 0x89, 0x46, 0x04, 0xC2, 0x81, 0x40
        .db 0x00, 0xC0, 0x81, 0x42, 0x04, 0xC6, 0x89, 0x4C, 0x10, 0xD4, 0x99, 0x5E, 0x24, 0xEA, 0xB1, 0x78
        .db 0x40, 0x08, 0xD1, 0x9A, 0x64, 0x2E, 0xF9, 0xC4, 0x90, 0x5C, 0x29, 0xF6, 0xC4, 0x92, 0x61, 0x30
        .db 0x00, 0xD0, 0xA1, 0x72, 0x44, 0x16, 0xE9, 0xBC, 0x90, 0x64, 0x39, 0x0E, 0xE4, 0xBA, 0x91, 0x68
        .db 0x40, 0x18, 0xF1, 0xCA, 0xA4, 0x7E, 0x59, 0x34, 0x10, 0xEC, 0xC9, 0xA6, 0x84, 0x62, 0x41, 0x20
        .db 0x00, 0xE0, 0xC1, 0xA2, 0x84, 0x66, 0x49, 0x2C, 0x10, 0xF4, 0xD9, 0xBE, 0xA4, 0x8A, 0x71, 0x58
        .db 0x40, 0x28, 0x11, 0xFA, 0xE4, 0xCE, 0xB9, 0xA4, 0x90, 0x7C, 0x69, 0x56, 0x44, 0x32, 0x21, 0x10
        .db 0x00, 0xF0, 0xE1, 0xD2, 0xC4, 0xB6, 0xA9, 0x9C, 0x90, 0x84, 0x79, 0x6E, 0x64, 0x5A, 0x51, 0x48
        .db 0x40, 0x38, 0x31, 0x2A, 0x24, 0x1E, 0x19, 0x14, 0x10, 0x0C, 0x09, 0x06, 0x04, 0x02, 0x01, 0x00
; and high bytes (two pages, 512 on from QL)
QH:     .db 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
        .db 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
        .db 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x02, 0x02
        .db 0x02, 0x02, 0x02, 0x02, 0x02, 0x02, 0x02, 0x02, 0x03, 0x03, 0x03, 0x03, 0x03, 0x03, 0x03, 0x03
        .db 0x04, 0x04, 0x04, 0x04, 0x04, 0x04, 0x04, 0x04, 0x05, 0x05, 0x05, 0x05, 0x05, 0x05, 0x05, 0x06
        .db 0x06, 0x06, 0x06, 0x06, 0x06, 0x07, 0x07, 0x07, 0x07, 0x07, 0x07, 0x08, 0x08, 0x08, 0x08, 0x08
        .db 0x09, 0x09, 0x09, 0x09, 0x09, 0x09, 0x0A, 0x0A, 0x0A, 0x0A, 0x0A, 0x0B, 0x0B, 0x0B, 0x0B, 0x0C
        .db 0x0C, 0x0C, 0x0C, 0x0C, 0x0D, 0x0D, 0x0D, 0x0D, 0x0E, 0x0E, 0x0E, 0x0E, 0x0F, 0x0F, 0x0F, 0x0F
        .db 0x10, 0x10, 0x10, 0x10, 0x11, 0x11, 0x11, 0x11, 0x12, 0x12, 0x12, 0x12, 0x13, 0x13, 0x13, 0x13
        .db 0x14, 0x14, 0x14, 0x15, 0x15, 0x15, 0x15, 0x16, 0x16, 0x16, 0x17, 0x17, 0x17, 0x18, 0x18, 0x18
        .db 0x19, 0x19, 0x19, 0x19, 0x1A, 0x1A, 0x1A, 0x1B, 0x1B, 0x1B, 0x1C, 0x1C, 0x1C, 0x1D, 0x1D, 0x1D
        .db 0x1E, 0x1E, 0x1E, 0x1F, 0x1F, 0x1F, 0x20, 0x20, 0x21, 0x21, 0x21, 0x22, 0x22, 0x22, 0x23, 0x23
        .db 0x24, 0x24, 0x24, 0x25, 0x25, 0x25, 0x26, 0x26, 0x27, 0x27, 0x27, 0x28, 0x28, 0x29, 0x29, 0x29
        .db 0x2A, 0x2A, 0x2B, 0x2B, 0x2B, 0x2C, 0x2C, 0x2D, 0x2D, 0x2D, 0x2E, 0x2E, 0x2F, 0x2F, 0x30, 0x30
        .db 0x31, 0x31, 0x31, 0x32, 0x32, 0x33, 0x33, 0x34, 0x34, 0x35, 0x35, 0x35, 0x36, 0x36, 0x37, 0x37
        .db 0x38, 0x38, 0x39, 0x39, 0x3A, 0x3A, 0x3B, 0x3B, 0x3C, 0x3C, 0x3D, 0x3D, 0x3E, 0x3E, 0x3F, 0x3F
        .db 0x40, 0x40, 0x41, 0x41, 0x42, 0x42, 0x43, 0x43, 0x44, 0x44, 0x45, 0x45, 0x46, 0x46, 0x47, 0x47
        .db 0x48, 0x48, 0x49, 0x49, 0x4A, 0x4A, 0x4B, 0x4C, 0x4C, 0x4D, 0x4D, 0x4E, 0x4E, 0x4F, 0x4F, 0x50
        .db 0x51, 0x51, 0x52, 0x52, 0x53, 0x53, 0x54, 0x54, 0x55, 0x56, 0x56, 0x57, 0x57, 0x58, 0x59, 0x59
        .db 0x5A, 0x5A, 0x5B, 0x5C, 0x5C, 0x5D, 0x5D, 0x5E, 0x5F, 0x5F, 0x60, 0x60, 0x61, 0x62, 0x62, 0x63
        .db 0x64, 0x64, 0x65, 0x65, 0x66, 0x67, 0x67, 0x68, 0x69, 0x69, 0x6A, 0x6A, 0x6B, 0x6C, 0x6C, 0x6D
        .db 0x6E, 0x6E, 0x6F, 0x70, 0x70, 0x71, 0x72, 0x72, 0x73, 0x74, 0x74, 0x75, 0x76, 0x76, 0x77, 0x78
        .db 0x79, 0x79, 0x7A, 0x7B, 0x7B, 0x7C, 0x7D, 0x7D, 0x7E, 0x7F, 0x7F, 0x80, 0x81, 0x82, 0x82, 0x83
        .db 0x84, 0x84, 0x85, 0x86, 0x87, 0x87, 0x88, 0x89, 0x8A, 0x8A, 0x8B, 0x8C, 0x8D, 0x8D, 0x8E, 0x8F
        .db 0x90, 0x90, 0x91, 0x92, 0x93, 0x93, 0x94, 0x95, 0x96, 0x96, 0x97, 0x98, 0x99, 0x99, 0x9A, 0x9B
        .db 0x9C, 0x9D, 0x9D, 0x9E, 0x9F, 0xA0, 0xA0, 0xA1, 0xA2, 0xA3, 0xA4, 0xA4, 0xA5, 0xA6, 0xA7, 0xA8
        .db 0xA9, 0xA9, 0xAA, 0xAB, 0xAC, 0xAD, 0xAD, 0xAE, 0xAF, 0xB0, 0xB1, 0xB2, 0xB2, 0xB3, 0xB4, 0xB5
        .db 0xB6, 0xB7, 0xB7, 0xB8, 0xB9, 0xBA, 0xBB, 0xBC, 0xBD, 0xBD, 0xBE, 0xBF, 0xC0, 0xC1, 0xC2, 0xC3
        .db 0xC4, 0xC4, 0xC5, 0xC6, 0xC7, 0xC8, 0xC9, 0xCA, 0xCB, 0xCB, 0xCC, 0xCD, 0xCE, 0xCF, 0xD0, 0xD1
        .db 0xD2, 0xD3, 0xD4, 0xD4, 0xD5, 0xD6, 0xD7, 0xD8, 0xD9, 0xDA, 0xDB, 0xDC, 0xDD, 0xDE, 0xDF, 0xE0
        .db 0xE1, 0xE1, 0xE2, 0xE3, 0xE4, 0xE5, 0xE6, 0xE7, 0xE8, 0xE9, 0xEA, 0xEB, 0xEC, 0xED, 0xEE, 0xEF
        .db 0xF0, 0xF1, 0xF2, 0xF3, 0xF4, 0xF5, 0xF6, 0xF7, 0xF8, 0xF9, 0xFA, 0xFB, 0xFC, 0xFD, 0xFE, 0xFF
; 320 x row: low, middle, high
ROW320: .db 0x00, 0x00, 0x00, 0x40, 0x01, 0x00, 0x80, 0x02, 0x00, 0xC0, 0x03, 0x00, 0x00, 0x05, 0x00, 0x40
        .db 0x06, 0x00, 0x80, 0x07, 0x00, 0xC0, 0x08, 0x00, 0x00, 0x0A, 0x00, 0x40, 0x0B, 0x00, 0x80, 0x0C
        .db 0x00, 0xC0, 0x0D, 0x00, 0x00, 0x0F, 0x00, 0x40, 0x10, 0x00, 0x80, 0x11, 0x00, 0xC0, 0x12, 0x00
        .db 0x00, 0x14, 0x00, 0x40, 0x15, 0x00, 0x80, 0x16, 0x00, 0xC0, 0x17, 0x00, 0x00, 0x19, 0x00, 0x40
        .db 0x1A, 0x00, 0x80, 0x1B, 0x00, 0xC0, 0x1C, 0x00, 0x00, 0x1E, 0x00, 0x40, 0x1F, 0x00, 0x80, 0x20
        .db 0x00, 0xC0, 0x21, 0x00, 0x00, 0x23, 0x00, 0x40, 0x24, 0x00, 0x80, 0x25, 0x00, 0xC0, 0x26, 0x00
        .db 0x00, 0x28, 0x00, 0x40, 0x29, 0x00, 0x80, 0x2A, 0x00, 0xC0, 0x2B, 0x00, 0x00, 0x2D, 0x00, 0x40
        .db 0x2E, 0x00, 0x80, 0x2F, 0x00, 0xC0, 0x30, 0x00, 0x00, 0x32, 0x00, 0x40, 0x33, 0x00, 0x80, 0x34
        .db 0x00, 0xC0, 0x35, 0x00, 0x00, 0x37, 0x00, 0x40, 0x38, 0x00, 0x80, 0x39, 0x00, 0xC0, 0x3A, 0x00
        .db 0x00, 0x3C, 0x00, 0x40, 0x3D, 0x00, 0x80, 0x3E, 0x00, 0xC0, 0x3F, 0x00, 0x00, 0x41, 0x00, 0x40
        .db 0x42, 0x00, 0x80, 0x43, 0x00, 0xC0, 0x44, 0x00, 0x00, 0x46, 0x00, 0x40, 0x47, 0x00, 0x80, 0x48
        .db 0x00, 0xC0, 0x49, 0x00, 0x00, 0x4B, 0x00, 0x40, 0x4C, 0x00, 0x80, 0x4D, 0x00, 0xC0, 0x4E, 0x00
        .db 0x00, 0x50, 0x00, 0x40, 0x51, 0x00, 0x80, 0x52, 0x00, 0xC0, 0x53, 0x00, 0x00, 0x55, 0x00, 0x40
        .db 0x56, 0x00, 0x80, 0x57, 0x00, 0xC0, 0x58, 0x00, 0x00, 0x5A, 0x00, 0x40, 0x5B, 0x00, 0x80, 0x5C
        .db 0x00, 0xC0, 0x5D, 0x00, 0x00, 0x5F, 0x00, 0x40, 0x60, 0x00, 0x80, 0x61, 0x00, 0xC0, 0x62, 0x00
        .db 0x00, 0x64, 0x00, 0x40, 0x65, 0x00, 0x80, 0x66, 0x00, 0xC0, 0x67, 0x00, 0x00, 0x69, 0x00, 0x40
        .db 0x6A, 0x00, 0x80, 0x6B, 0x00, 0xC0, 0x6C, 0x00, 0x00, 0x6E, 0x00, 0x40, 0x6F, 0x00, 0x80, 0x70
        .db 0x00, 0xC0, 0x71, 0x00, 0x00, 0x73, 0x00, 0x40, 0x74, 0x00, 0x80, 0x75, 0x00, 0xC0, 0x76, 0x00
        .db 0x00, 0x78, 0x00, 0x40, 0x79, 0x00, 0x80, 0x7A, 0x00, 0xC0, 0x7B, 0x00, 0x00, 0x7D, 0x00, 0x40
        .db 0x7E, 0x00, 0x80, 0x7F, 0x00, 0xC0, 0x80, 0x00, 0x00, 0x82, 0x00, 0x40, 0x83, 0x00, 0x80, 0x84
        .db 0x00, 0xC0, 0x85, 0x00, 0x00, 0x87, 0x00, 0x40, 0x88, 0x00, 0x80, 0x89, 0x00, 0xC0, 0x8A, 0x00
        .db 0x00, 0x8C, 0x00, 0x40, 0x8D, 0x00, 0x80, 0x8E, 0x00, 0xC0, 0x8F, 0x00, 0x00, 0x91, 0x00, 0x40
        .db 0x92, 0x00, 0x80, 0x93, 0x00, 0xC0, 0x94, 0x00, 0x00, 0x96, 0x00, 0x40, 0x97, 0x00, 0x80, 0x98
        .db 0x00, 0xC0, 0x99, 0x00, 0x00, 0x9B, 0x00, 0x40, 0x9C, 0x00, 0x80, 0x9D, 0x00, 0xC0, 0x9E, 0x00
        .db 0x00, 0xA0, 0x00, 0x40, 0xA1, 0x00, 0x80, 0xA2, 0x00, 0xC0, 0xA3, 0x00, 0x00, 0xA5, 0x00, 0x40
        .db 0xA6, 0x00, 0x80, 0xA7, 0x00, 0xC0, 0xA8, 0x00, 0x00, 0xAA, 0x00, 0x40, 0xAB, 0x00, 0x80, 0xAC
        .db 0x00, 0xC0, 0xAD, 0x00, 0x00, 0xAF, 0x00, 0x40, 0xB0, 0x00, 0x80, 0xB1, 0x00, 0xC0, 0xB2, 0x00
        .db 0x00, 0xB4, 0x00, 0x40, 0xB5, 0x00, 0x80, 0xB6, 0x00, 0xC0, 0xB7, 0x00, 0x00, 0xB9, 0x00, 0x40
        .db 0xBA, 0x00, 0x80, 0xBB, 0x00, 0xC0, 0xBC, 0x00, 0x00, 0xBE, 0x00, 0x40, 0xBF, 0x00, 0x80, 0xC0
        .db 0x00, 0xC0, 0xC1, 0x00, 0x00, 0xC3, 0x00, 0x40, 0xC4, 0x00, 0x80, 0xC5, 0x00, 0xC0, 0xC6, 0x00
        .db 0x00, 0xC8, 0x00, 0x40, 0xC9, 0x00, 0x80, 0xCA, 0x00, 0xC0, 0xCB, 0x00, 0x00, 0xCD, 0x00, 0x40
        .db 0xCE, 0x00, 0x80, 0xCF, 0x00, 0xC0, 0xD0, 0x00, 0x00, 0xD2, 0x00, 0x40, 0xD3, 0x00, 0x80, 0xD4
        .db 0x00, 0xC0, 0xD5, 0x00, 0x00, 0xD7, 0x00, 0x40, 0xD8, 0x00, 0x80, 0xD9, 0x00, 0xC0, 0xDA, 0x00
        .db 0x00, 0xDC, 0x00, 0x40, 0xDD, 0x00, 0x80, 0xDE, 0x00, 0xC0, 0xDF, 0x00, 0x00, 0xE1, 0x00, 0x40
        .db 0xE2, 0x00, 0x80, 0xE3, 0x00, 0xC0, 0xE4, 0x00, 0x00, 0xE6, 0x00, 0x40, 0xE7, 0x00, 0x80, 0xE8
        .db 0x00, 0xC0, 0xE9, 0x00, 0x00, 0xEB, 0x00, 0x40, 0xEC, 0x00, 0x80, 0xED, 0x00, 0xC0, 0xEE, 0x00
        .db 0x00, 0xF0, 0x00, 0x40, 0xF1, 0x00, 0x80, 0xF2, 0x00, 0xC0, 0xF3, 0x00, 0x00, 0xF5, 0x00, 0x40
        .db 0xF6, 0x00, 0x80, 0xF7, 0x00, 0xC0, 0xF8, 0x00, 0x00, 0xFA, 0x00, 0x40, 0xFB, 0x00, 0x80, 0xFC
        .db 0x00, 0xC0, 0xFD, 0x00, 0x00, 0xFF, 0x00, 0x40, 0x00, 0x01, 0x80, 0x01, 0x01, 0xC0, 0x02, 0x01
        .db 0x00, 0x04, 0x01, 0x40, 0x05, 0x01, 0x80, 0x06, 0x01, 0xC0, 0x07, 0x01, 0x00, 0x09, 0x01, 0x40
        .db 0x0A, 0x01, 0x80, 0x0B, 0x01, 0xC0, 0x0C, 0x01, 0x00, 0x0E, 0x01, 0x40, 0x0F, 0x01, 0x80, 0x10
        .db 0x01, 0xC0, 0x11, 0x01, 0x00, 0x13, 0x01, 0x40, 0x14, 0x01, 0x80, 0x15, 0x01, 0xC0, 0x16, 0x01
        .db 0x00, 0x18, 0x01, 0x40, 0x19, 0x01, 0x80, 0x1A, 0x01, 0xC0, 0x1B, 0x01, 0x00, 0x1D, 0x01, 0x40
        .db 0x1E, 0x01, 0x80, 0x1F, 0x01, 0xC0, 0x20, 0x01, 0x00, 0x22, 0x01, 0x40, 0x23, 0x01, 0x80, 0x24
        .db 0x01, 0xC0, 0x25, 0x01, 0x00, 0x27, 0x01, 0x40, 0x28, 0x01, 0x80, 0x29, 0x01, 0xC0, 0x2A, 0x01
; text row r at 30000 + 160 r: low, middle
TROW:   .db 0x00, 0x00, 0xA0, 0x00, 0x40, 0x01, 0xE0, 0x01, 0x80, 0x02, 0x20, 0x03, 0xC0, 0x03, 0x60, 0x04
        .db 0x00, 0x05, 0xA0, 0x05, 0x40, 0x06, 0xE0, 0x06, 0x80, 0x07, 0x20, 0x08, 0xC0, 0x08, 0x60, 0x09
        .db 0x00, 0x0A, 0xA0, 0x0A, 0x40, 0x0B, 0xE0, 0x0B, 0x80, 0x0C, 0x20, 0x0D, 0xC0, 0x0D, 0x60, 0x0E
        .db 0x00, 0x0F, 0xA0, 0x0F, 0x40, 0x10, 0xE0, 0x10, 0x80, 0x11, 0x20, 0x12
; palette 224-239: the text layer
TEXTPAL:.db 0x00, 0x00, 0x00, 0xFF, 0xFF, 0xFF, 0xFF, 0xD0, 0x60, 0x70, 0xD0, 0xFF, 0xFF, 0x60, 0x60, 0x80
        .db 0xFF, 0x90, 0x90, 0x98, 0xB0, 0x10, 0x14, 0x20, 0xFF, 0xE8, 0x80, 0xC8, 0xD0, 0xE8, 0x00, 0x00
        .db 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
        .page
; colour cycle "fire": 64 colours, twice over
CYC_FIRE:.db 0x20, 0x00, 0x00, 0x2E, 0x02, 0x00, 0x3C, 0x04, 0x00, 0x4A, 0x05, 0x00, 0x58, 0x07, 0x00, 0x66
        .db 0x09, 0x00, 0x74, 0x0A, 0x00, 0x82, 0x0C, 0x00, 0x90, 0x0E, 0x00, 0x9E, 0x10, 0x00, 0xA9, 0x18
        .db 0x00, 0xB3, 0x20, 0x00, 0xBE, 0x29, 0x00, 0xC8, 0x32, 0x00, 0xD2, 0x3A, 0x00, 0xDD, 0x43, 0x00
        .db 0xE7, 0x4C, 0x00, 0xF2, 0x55, 0x00, 0xFC, 0x5E, 0x00, 0xFF, 0x69, 0x05, 0xFF, 0x75, 0x0C, 0xFF
        .db 0x81, 0x13, 0xFF, 0x8E, 0x1A, 0xFF, 0x9A, 0x21, 0xFF, 0xA6, 0x28, 0xFF, 0xB2, 0x2F, 0xFF, 0xBE
        .db 0x36, 0xFF, 0xCB, 0x3D, 0xFF, 0xD3, 0x48, 0xFF, 0xD8, 0x56, 0xFF, 0xDD, 0x64, 0xFF, 0xE2, 0x72
        .db 0xFF, 0xE8, 0x80, 0xFF, 0xED, 0x8E, 0xFF, 0xF2, 0x9C, 0xFF, 0xF7, 0xAA, 0xFF, 0xFC, 0xB8, 0xFF
        .db 0xFA, 0xB8, 0xFF, 0xEE, 0xA7, 0xFF, 0xE2, 0x96, 0xFF, 0xD5, 0x84, 0xFF, 0xC9, 0x72, 0xFF, 0xBD
        .db 0x61, 0xFF, 0xB1, 0x50, 0xFF, 0xA5, 0x3E, 0xFF, 0x99, 0x2C, 0xFC, 0x8C, 0x1F, 0xF2, 0x80, 0x1C
        .db 0xE7, 0x74, 0x18, 0xDD, 0x68, 0x14, 0xD2, 0x5C, 0x11, 0xC8, 0x4F, 0x0E, 0xBE, 0x43, 0x0A, 0xB3
        .db 0x37, 0x06, 0xA9, 0x2A, 0x03, 0x9E, 0x20, 0x00, 0x90, 0x1C, 0x00, 0x82, 0x18, 0x00, 0x74, 0x15
        .db 0x00, 0x66, 0x12, 0x00, 0x58, 0x0E, 0x00, 0x4A, 0x0A, 0x00, 0x3C, 0x07, 0x00, 0x2E, 0x04, 0x00
        .db 0x20, 0x00, 0x00, 0x2E, 0x02, 0x00, 0x3C, 0x04, 0x00, 0x4A, 0x05, 0x00, 0x58, 0x07, 0x00, 0x66
        .db 0x09, 0x00, 0x74, 0x0A, 0x00, 0x82, 0x0C, 0x00, 0x90, 0x0E, 0x00, 0x9E, 0x10, 0x00, 0xA9, 0x18
        .db 0x00, 0xB3, 0x20, 0x00, 0xBE, 0x29, 0x00, 0xC8, 0x32, 0x00, 0xD2, 0x3A, 0x00, 0xDD, 0x43, 0x00
        .db 0xE7, 0x4C, 0x00, 0xF2, 0x55, 0x00, 0xFC, 0x5E, 0x00, 0xFF, 0x69, 0x05, 0xFF, 0x75, 0x0C, 0xFF
        .db 0x81, 0x13, 0xFF, 0x8E, 0x1A, 0xFF, 0x9A, 0x21, 0xFF, 0xA6, 0x28, 0xFF, 0xB2, 0x2F, 0xFF, 0xBE
        .db 0x36, 0xFF, 0xCB, 0x3D, 0xFF, 0xD3, 0x48, 0xFF, 0xD8, 0x56, 0xFF, 0xDD, 0x64, 0xFF, 0xE2, 0x72
        .db 0xFF, 0xE8, 0x80, 0xFF, 0xED, 0x8E, 0xFF, 0xF2, 0x9C, 0xFF, 0xF7, 0xAA, 0xFF, 0xFC, 0xB8, 0xFF
        .db 0xFA, 0xB8, 0xFF, 0xEE, 0xA7, 0xFF, 0xE2, 0x96, 0xFF, 0xD5, 0x84, 0xFF, 0xC9, 0x72, 0xFF, 0xBD
        .db 0x61, 0xFF, 0xB1, 0x50, 0xFF, 0xA5, 0x3E, 0xFF, 0x99, 0x2C, 0xFC, 0x8C, 0x1F, 0xF2, 0x80, 0x1C
        .db 0xE7, 0x74, 0x18, 0xDD, 0x68, 0x14, 0xD2, 0x5C, 0x11, 0xC8, 0x4F, 0x0E, 0xBE, 0x43, 0x0A, 0xB3
        .db 0x37, 0x06, 0xA9, 0x2A, 0x03, 0x9E, 0x20, 0x00, 0x90, 0x1C, 0x00, 0x82, 0x18, 0x00, 0x74, 0x15
        .db 0x00, 0x66, 0x12, 0x00, 0x58, 0x0E, 0x00, 0x4A, 0x0A, 0x00, 0x3C, 0x07, 0x00, 0x2E, 0x04, 0x00
; colour cycle "ocean": 64 colours, twice over
CYC_OCEAN:.db 0x00, 0x08, 0x30, 0x00, 0x0D, 0x3A, 0x00, 0x12, 0x45, 0x00, 0x18, 0x50, 0x00, 0x1D, 0x5A, 0x00
        .db 0x22, 0x64, 0x00, 0x28, 0x6F, 0x00, 0x2D, 0x7A, 0x00, 0x32, 0x84, 0x00, 0x37, 0x8E, 0x00, 0x3C
        .db 0x99, 0x00, 0x43, 0xA2, 0x00, 0x4C, 0xA6, 0x00, 0x55, 0xAA, 0x00, 0x5E, 0xAF, 0x00, 0x67, 0xB4
        .db 0x00, 0x70, 0xB8, 0x00, 0x79, 0xBC, 0x00, 0x82, 0xC1, 0x00, 0x8B, 0xC6, 0x00, 0x94, 0xCA, 0x00
        .db 0x9D, 0xCE, 0x0A, 0xA5, 0xD3, 0x19, 0xAC, 0xD7, 0x28, 0xB4, 0xDC, 0x37, 0xBC, 0xE0, 0x46, 0xC3
        .db 0xE5, 0x55, 0xCA, 0xE9, 0x64, 0xD2, 0xED, 0x73, 0xDA, 0xF2, 0x82, 0xE1, 0xF6, 0x91, 0xE8, 0xFB
        .db 0xA0, 0xF0, 0xFF, 0x94, 0xEC, 0xF6, 0x88, 0xE7, 0xED, 0x7C, 0xE2, 0xE4, 0x70, 0xDE, 0xDB, 0x64
        .db 0xDA, 0xD2, 0x58, 0xD5, 0xCA, 0x4C, 0xD0, 0xC1, 0x40, 0xCC, 0xB8, 0x34, 0xC8, 0xAF, 0x28, 0xC3
        .db 0xA6, 0x1F, 0xBD, 0x9E, 0x1C, 0xB4, 0x9A, 0x19, 0xAB, 0x96, 0x16, 0xA2, 0x91, 0x13, 0x99, 0x8C
        .db 0x10, 0x90, 0x88, 0x0D, 0x87, 0x84, 0x0A, 0x7E, 0x7F, 0x07, 0x75, 0x7A, 0x04, 0x6C, 0x76, 0x01
        .db 0x63, 0x72, 0x00, 0x5A, 0x6C, 0x00, 0x52, 0x66, 0x00, 0x4A, 0x60, 0x00, 0x42, 0x5A, 0x00, 0x3A
        .db 0x54, 0x00, 0x31, 0x4E, 0x00, 0x29, 0x48, 0x00, 0x21, 0x42, 0x00, 0x18, 0x3C, 0x00, 0x10, 0x36
        .db 0x00, 0x08, 0x30, 0x00, 0x0D, 0x3A, 0x00, 0x12, 0x45, 0x00, 0x18, 0x50, 0x00, 0x1D, 0x5A, 0x00
        .db 0x22, 0x64, 0x00, 0x28, 0x6F, 0x00, 0x2D, 0x7A, 0x00, 0x32, 0x84, 0x00, 0x37, 0x8E, 0x00, 0x3C
        .db 0x99, 0x00, 0x43, 0xA2, 0x00, 0x4C, 0xA6, 0x00, 0x55, 0xAA, 0x00, 0x5E, 0xAF, 0x00, 0x67, 0xB4
        .db 0x00, 0x70, 0xB8, 0x00, 0x79, 0xBC, 0x00, 0x82, 0xC1, 0x00, 0x8B, 0xC6, 0x00, 0x94, 0xCA, 0x00
        .db 0x9D, 0xCE, 0x0A, 0xA5, 0xD3, 0x19, 0xAC, 0xD7, 0x28, 0xB4, 0xDC, 0x37, 0xBC, 0xE0, 0x46, 0xC3
        .db 0xE5, 0x55, 0xCA, 0xE9, 0x64, 0xD2, 0xED, 0x73, 0xDA, 0xF2, 0x82, 0xE1, 0xF6, 0x91, 0xE8, 0xFB
        .db 0xA0, 0xF0, 0xFF, 0x94, 0xEC, 0xF6, 0x88, 0xE7, 0xED, 0x7C, 0xE2, 0xE4, 0x70, 0xDE, 0xDB, 0x64
        .db 0xDA, 0xD2, 0x58, 0xD5, 0xCA, 0x4C, 0xD0, 0xC1, 0x40, 0xCC, 0xB8, 0x34, 0xC8, 0xAF, 0x28, 0xC3
        .db 0xA6, 0x1F, 0xBD, 0x9E, 0x1C, 0xB4, 0x9A, 0x19, 0xAB, 0x96, 0x16, 0xA2, 0x91, 0x13, 0x99, 0x8C
        .db 0x10, 0x90, 0x88, 0x0D, 0x87, 0x84, 0x0A, 0x7E, 0x7F, 0x07, 0x75, 0x7A, 0x04, 0x6C, 0x76, 0x01
        .db 0x63, 0x72, 0x00, 0x5A, 0x6C, 0x00, 0x52, 0x66, 0x00, 0x4A, 0x60, 0x00, 0x42, 0x5A, 0x00, 0x3A
        .db 0x54, 0x00, 0x31, 0x4E, 0x00, 0x29, 0x48, 0x00, 0x21, 0x42, 0x00, 0x18, 0x3C, 0x00, 0x10, 0x36
; colour cycle "rainbow": 64 colours, twice over
CYC_RAINBOW:.db 0xFF, 0x26, 0x26, 0xFF, 0x3B, 0x26, 0xFF, 0x4F, 0x26, 0xFF, 0x63, 0x26, 0xFF, 0x78, 0x26, 0xFF
        .db 0x8C, 0x26, 0xFF, 0xA0, 0x26, 0xFF, 0xB4, 0x26, 0xFF, 0xC9, 0x26, 0xFF, 0xDD, 0x26, 0xFF, 0xF1
        .db 0x26, 0xF8, 0xFF, 0x26, 0xE4, 0xFF, 0x26, 0xD0, 0xFF, 0x26, 0xBB, 0xFF, 0x26, 0xA7, 0xFF, 0x26
        .db 0x93, 0xFF, 0x26, 0x7E, 0xFF, 0x26, 0x6A, 0xFF, 0x26, 0x56, 0xFF, 0x26, 0x41, 0xFF, 0x26, 0x2D
        .db 0xFF, 0x26, 0x26, 0xFF, 0x34, 0x26, 0xFF, 0x48, 0x26, 0xFF, 0x5C, 0x26, 0xFF, 0x71, 0x26, 0xFF
        .db 0x85, 0x26, 0xFF, 0x99, 0x26, 0xFF, 0xAE, 0x26, 0xFF, 0xC2, 0x26, 0xFF, 0xD6, 0x26, 0xFF, 0xEB
        .db 0x26, 0xFF, 0xFF, 0x26, 0xEB, 0xFF, 0x26, 0xD6, 0xFF, 0x26, 0xC2, 0xFF, 0x26, 0xAE, 0xFF, 0x26
        .db 0x99, 0xFF, 0x26, 0x85, 0xFF, 0x26, 0x71, 0xFF, 0x26, 0x5C, 0xFF, 0x26, 0x48, 0xFF, 0x26, 0x34
        .db 0xFF, 0x2D, 0x26, 0xFF, 0x41, 0x26, 0xFF, 0x56, 0x26, 0xFF, 0x6A, 0x26, 0xFF, 0x7E, 0x26, 0xFF
        .db 0x93, 0x26, 0xFF, 0xA7, 0x26, 0xFF, 0xBB, 0x26, 0xFF, 0xD0, 0x26, 0xFF, 0xE4, 0x26, 0xFF, 0xF8
        .db 0x26, 0xFF, 0xFF, 0x26, 0xF1, 0xFF, 0x26, 0xDD, 0xFF, 0x26, 0xC9, 0xFF, 0x26, 0xB4, 0xFF, 0x26
        .db 0xA0, 0xFF, 0x26, 0x8C, 0xFF, 0x26, 0x78, 0xFF, 0x26, 0x63, 0xFF, 0x26, 0x4F, 0xFF, 0x26, 0x3B
        .db 0xFF, 0x26, 0x26, 0xFF, 0x3B, 0x26, 0xFF, 0x4F, 0x26, 0xFF, 0x63, 0x26, 0xFF, 0x78, 0x26, 0xFF
        .db 0x8C, 0x26, 0xFF, 0xA0, 0x26, 0xFF, 0xB4, 0x26, 0xFF, 0xC9, 0x26, 0xFF, 0xDD, 0x26, 0xFF, 0xF1
        .db 0x26, 0xF8, 0xFF, 0x26, 0xE4, 0xFF, 0x26, 0xD0, 0xFF, 0x26, 0xBB, 0xFF, 0x26, 0xA7, 0xFF, 0x26
        .db 0x93, 0xFF, 0x26, 0x7E, 0xFF, 0x26, 0x6A, 0xFF, 0x26, 0x56, 0xFF, 0x26, 0x41, 0xFF, 0x26, 0x2D
        .db 0xFF, 0x26, 0x26, 0xFF, 0x34, 0x26, 0xFF, 0x48, 0x26, 0xFF, 0x5C, 0x26, 0xFF, 0x71, 0x26, 0xFF
        .db 0x85, 0x26, 0xFF, 0x99, 0x26, 0xFF, 0xAE, 0x26, 0xFF, 0xC2, 0x26, 0xFF, 0xD6, 0x26, 0xFF, 0xEB
        .db 0x26, 0xFF, 0xFF, 0x26, 0xEB, 0xFF, 0x26, 0xD6, 0xFF, 0x26, 0xC2, 0xFF, 0x26, 0xAE, 0xFF, 0x26
        .db 0x99, 0xFF, 0x26, 0x85, 0xFF, 0x26, 0x71, 0xFF, 0x26, 0x5C, 0xFF, 0x26, 0x48, 0xFF, 0x26, 0x34
        .db 0xFF, 0x2D, 0x26, 0xFF, 0x41, 0x26, 0xFF, 0x56, 0x26, 0xFF, 0x6A, 0x26, 0xFF, 0x7E, 0x26, 0xFF
        .db 0x93, 0x26, 0xFF, 0xA7, 0x26, 0xFF, 0xBB, 0x26, 0xFF, 0xD0, 0x26, 0xFF, 0xE4, 0x26, 0xFF, 0xF8
        .db 0x26, 0xFF, 0xFF, 0x26, 0xF1, 0xFF, 0x26, 0xDD, 0xFF, 0x26, 0xC9, 0xFF, 0x26, 0xB4, 0xFF, 0x26
        .db 0xA0, 0xFF, 0x26, 0x8C, 0xFF, 0x26, 0x78, 0xFF, 0x26, 0x63, 0xFF, 0x26, 0x4F, 0xFF, 0x26, 0x3B
; colour cycle "electric": 64 colours, twice over
CYC_ELECTRIC:.db 0x10, 0x00, 0x20, 0x18, 0x00, 0x2F, 0x1F, 0x00, 0x3E, 0x26, 0x00, 0x4D, 0x2E, 0x00, 0x5C, 0x36
        .db 0x00, 0x6B, 0x3D, 0x00, 0x7A, 0x44, 0x00, 0x89, 0x4C, 0x00, 0x98, 0x54, 0x00, 0xA7, 0x5B, 0x00
        .db 0xB6, 0x65, 0x02, 0xC2, 0x74, 0x08, 0xC8, 0x83, 0x0E, 0xCE, 0x92, 0x14, 0xD4, 0xA1, 0x1A, 0xDA
        .db 0xB0, 0x20, 0xE0, 0xBE, 0x26, 0xE5, 0xCD, 0x2C, 0xEB, 0xDC, 0x32, 0xF1, 0xEB, 0x38, 0xF7, 0xFA
        .db 0x3E, 0xFD, 0xFF, 0x4C, 0xFF, 0xFF, 0x5E, 0xFF, 0xFF, 0x70, 0xFF, 0xFF, 0x82, 0xFF, 0xFF, 0x94
        .db 0xFF, 0xFF, 0xA5, 0xFF, 0xFF, 0xB7, 0xFF, 0xFF, 0xC9, 0xFF, 0xFF, 0xDB, 0xFF, 0xFF, 0xED, 0xFF
        .db 0xFF, 0xFF, 0xFF, 0xED, 0xF9, 0xFF, 0xDB, 0xF3, 0xFF, 0xC9, 0xED, 0xFF, 0xB7, 0xE7, 0xFF, 0xA5
        .db 0xE1, 0xFF, 0x94, 0xDC, 0xFF, 0x82, 0xD6, 0xFF, 0x70, 0xD0, 0xFF, 0x5E, 0xCA, 0xFF, 0x4C, 0xC4
        .db 0xFF, 0x3F, 0xBB, 0xFC, 0x3C, 0xAC, 0xF3, 0x39, 0x9D, 0xEA, 0x36, 0x8E, 0xE1, 0x33, 0x7F, 0xD8
        .db 0x30, 0x70, 0xD0, 0x2D, 0x61, 0xC7, 0x2A, 0x52, 0xBE, 0x27, 0x43, 0xB5, 0x24, 0x34, 0xAC, 0x21
        .db 0x25, 0xA3, 0x1F, 0x1E, 0x98, 0x1E, 0x1B, 0x8C, 0x1C, 0x18, 0x80, 0x1A, 0x15, 0x74, 0x19, 0x12
        .db 0x68, 0x18, 0x0F, 0x5C, 0x16, 0x0C, 0x50, 0x14, 0x09, 0x44, 0x13, 0x06, 0x38, 0x12, 0x03, 0x2C
        .db 0x10, 0x00, 0x20, 0x18, 0x00, 0x2F, 0x1F, 0x00, 0x3E, 0x26, 0x00, 0x4D, 0x2E, 0x00, 0x5C, 0x36
        .db 0x00, 0x6B, 0x3D, 0x00, 0x7A, 0x44, 0x00, 0x89, 0x4C, 0x00, 0x98, 0x54, 0x00, 0xA7, 0x5B, 0x00
        .db 0xB6, 0x65, 0x02, 0xC2, 0x74, 0x08, 0xC8, 0x83, 0x0E, 0xCE, 0x92, 0x14, 0xD4, 0xA1, 0x1A, 0xDA
        .db 0xB0, 0x20, 0xE0, 0xBE, 0x26, 0xE5, 0xCD, 0x2C, 0xEB, 0xDC, 0x32, 0xF1, 0xEB, 0x38, 0xF7, 0xFA
        .db 0x3E, 0xFD, 0xFF, 0x4C, 0xFF, 0xFF, 0x5E, 0xFF, 0xFF, 0x70, 0xFF, 0xFF, 0x82, 0xFF, 0xFF, 0x94
        .db 0xFF, 0xFF, 0xA5, 0xFF, 0xFF, 0xB7, 0xFF, 0xFF, 0xC9, 0xFF, 0xFF, 0xDB, 0xFF, 0xFF, 0xED, 0xFF
        .db 0xFF, 0xFF, 0xFF, 0xED, 0xF9, 0xFF, 0xDB, 0xF3, 0xFF, 0xC9, 0xED, 0xFF, 0xB7, 0xE7, 0xFF, 0xA5
        .db 0xE1, 0xFF, 0x94, 0xDC, 0xFF, 0x82, 0xD6, 0xFF, 0x70, 0xD0, 0xFF, 0x5E, 0xCA, 0xFF, 0x4C, 0xC4
        .db 0xFF, 0x3F, 0xBB, 0xFC, 0x3C, 0xAC, 0xF3, 0x39, 0x9D, 0xEA, 0x36, 0x8E, 0xE1, 0x33, 0x7F, 0xD8
        .db 0x30, 0x70, 0xD0, 0x2D, 0x61, 0xC7, 0x2A, 0x52, 0xBE, 0x27, 0x43, 0xB5, 0x24, 0x34, 0xAC, 0x21
        .db 0x25, 0xA3, 0x1F, 0x1E, 0x98, 0x1E, 0x1B, 0x8C, 0x1C, 0x18, 0x80, 0x1A, 0x15, 0x74, 0x19, 0x12
        .db 0x68, 0x18, 0x0F, 0x5C, 0x16, 0x0C, 0x50, 0x14, 0x09, 0x44, 0x13, 0x06, 0x38, 0x12, 0x03, 0x2C
DATAEND:
