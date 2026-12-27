; Demo: OUT 2, a demo for a 32K Elf II at 1.79 MHz. Everything on screen goes
; through two I/O ports. Runs about three minutes, then loops: boot console and
; precalc; the CDP1861 Pixie's starship (64 x 32, 1 bit) turns into a 16-colour
; one and goes to warp; a plasma with greetings on a bouncing scroller; copper bars
; over a 3-D checkerboard floor that moves at 60 fps; 64 vector balls rotating
; in 3-D, computed live; a zooming end screen over the plasma, dimmed.
;
; The tricks. The 1802 manages about 1,860 instructions a frame, so it never
; touches pixels once the show starts. It moves things with registers and
; animates them with the palette:
; - Each frame the effects edit a 43-byte copy of the card's registers in RAM,
;   which is sent in one burst and applied with COMMIT (AUTO off). Pictures
;   never tear, and a whole mode change costs the same as a scroll.
; - Bulk transfers jump into a block of 512 unrolled OUT 2 instructions at
;   STREND - n (a Duff's device), so streaming costs two machine cycles a byte.
; - The plasma is drawn twice, in palette entries 8-127 and 136-255. Each frame
;   rewrites the hidden copy's 120 colours, rotated, and flips BASE: palette
;   cycling with no tearing, with hardware scroll on top.
; - The scroller's map is a ring buffer: one character every fourth frame.
;   SCROLL_X moves it (two pixels a frame) and SCROLL_Y bounces it. Colours run through entries
;   1-7, which are rotated.
; - The copper bars sit in a one-pixel-wide bitmap that wraps across the screen
;   (240 bytes of VRAM). The blitter wipes it from a sky copy, and the 1802
;   writes eight 13-byte bars into the hidden one of two copies.
; - The floor is precomputed once, in perspective, as palette indices
;   (8 across x 16 deep). Rotating those 128 entries moves it towards you. The
;   new floor colours are written while the beam is still drawing the sky
;   (racing the beam), so the floor never tears.
; - The warp streaks are the starfield's horizontal SCALE going from x2 to x8.
; - The vector balls are real computation: each pass the 1802 rotates 64 points
;   in 3-D, projects them with perspective, sorts them into 16 depth lists and
;   has the blitter draw them far to near into a hidden buffer, about 8.5 times
;   a second. See "vector balls" below.
; - The hex display shows how busy the CPU is, in percent (each frame's idle time
;   is counted while waiting for vertical blank, at 1.79 MHz).
;
; Hardware: the card on ports 2 and 3. /FLAG is not used (vertical blank is
; read from STATUS), so /FLAG can stay off EF2 and EF3 for cosmac-loader. The
; program uses 0000-7EFF and leaves cosmac-loader's stage 2 (7F8F-7FFF) alone.
; Needs 256 KiB of VRAM (the card's minimum).
;
; Dedicated to Ed Keefe (1964-2022), who created the AVI ELF II and the AVI1861;
; Andrew Wasson and David S. Madole updated and finished them after him, with
; Josh Bensadon, Walter Miraglia, Costas Skordis and Rizal Acob. Greetings to
; Bob Armstrong (Spare Time Gizmos), whose STG1861 the AVI1861 grew from and
; who made the ELF2K; Joseph Weisbecker, who designed the COSMAC; Joyce
; Weisbecker, who wrote its first games; and Lee Hart (1802 Membership Card).
;
; The tables, the palettes and both ships (the PE Elf's Table II spaceship, and
; a 16-colour version made from it) come from tools/demotables.py.

DATA = 2
CTRL = 3
HEX  = 4

STACK = $7EF0                   ; M(R2): the one-byte scratch for OUT
VARS  = $7D00                   ; variables page, R8.1
IMG   = $7C00                   ; register image: $28, WINDOW..L1 (40 bytes), $08, CTRL
BUFHA = $7A00                   ; precalc row A: ADDR1 header (6 bytes), then the row
BUFHB = $7B00                   ; precalc row B

TVN = 20                        ; frames of a TV off / on (tools/demotables.py checks)
BALLSONLY = 0                   ; 1: after the boot, only the vector balls, over and over
                                ; (make demo: build/out2-balls.hex, for the bench, Q-27)
TL_START = timeline + BALLSONLY * (tl_balls - timeline)
W_  = IMG + 1                   ; WINDOW in the image
L0_ = IMG + 9                   ; layer 0
L1_ = IMG + 25                  ; layer 1
LTYPE = 0
LSCALE = 1
LBASE = 2
LSX = 9
LSY = 11
LPAL = 13

; variables (offsets in VARS)
V_HALF   = 0                    ; which copy is being prepared (plasma, bars)
V_PALLO  = 1                    ; plasma palette pointer, and countdown to wrap
V_PALHI  = 2
V_PALCNT = 3
V_PLASMA = 4                    ; effect switches
V_SCROLL = 5
V_RAIN   = 6
V_BARS   = 7
V_FLOOR  = 8
V_ZOOM   = 9
V_SHIP   = 10
V_TV     = 11                   ; window animation: frames left, pointer
V_TVLO   = 12
V_TVHI   = 13
V_SCRX   = 14                   ; scroller
V_TXLO   = 15
V_TXHI   = 16
V_COLOR  = 17
V_RAINO  = 18
V_Y      = 19                   ; precalc row
V_FLLO   = 20                   ; floor palette pointer, countdown
V_FLHI   = 21
V_FLCNT  = 22
V_SHXLO  = 23                   ; ship scroll x, speed
V_SHXHI  = 24
V_SHV    = 25
V_STXLO  = 26                   ; star scroll x, speed
V_STXHI  = 27
V_STV    = 28
V_ADLO   = 29                   ; precalc VRAM address
V_ADHI   = 30
V_RND    = 31                   ; random, 2 bytes
V_RNDH   = 32
V_TFLO   = 34                  ; typer RF and RE, kept over a precalc step
V_TFHI   = 35
V_TELO   = 36
V_TEHI   = 37
V_PBLO   = 38                  ; plasma palette table in use (bright, or dimmed for the end)
V_PBHI   = 39
V_ZTLO   = 40                  ; end screen: frames since it started
V_ZTHI   = 41
V_BALLS  = 42                   ; vector balls
V_ANGA   = 43                   ; rotation angles
V_ANGB   = 44
V_ZQ     = 45                   ; depth level being drawn
V_PX1    = 46                   ; partial sums: after the j loop (x, y, z) ...
V_PY1    = 47
V_PZ1    = 48
V_PX2    = 49                   ; ... and after the k loop
V_PY2    = 50
V_PZ2    = 51
V_TPL    = 52                   ; sprite template (low byte) for this depth
V_NF     = 53                   ; vector balls: frames seen this pass (vertical blank latch)
V_IDLO   = 54                   ; idle loops this pass
V_IDHI   = 55
V_ZY     = $70                  ; title zoom precalc: output row, row accumulator,
V_ZACC   = $71                  ; source row, last source row scaled, 8 + L, width,
V_ZSR    = $72                  ; height and tiles across of this size, tile address
V_ZLAST  = $73
V_ZDEN   = $74
V_ZW     = $75
V_ZH     = $76
V_ZTW    = $77
V_ZALO   = $78
V_ZAHI   = $79
V_FONTH  = $7A                  ; VRAM address bits 16-23 of the fonts

; RAM only the boot needs: free afterwards for tables made at run time
RT_PALDK = SHIP4                ; the plasma palette, dimmed (720 bytes)
RT_FLOOR = SHIP4 + $300         ; the floor's palette (768 bytes)
ZSRC     = SHIP1                ; title glyph rows, 16 x 8 bytes (boot)
ZROW     = SHIP1 + 128          ; one scaled title row (boot)

; vector balls work areas (the precalc row buffers, free after the boot)
BSX   = $7A00                   ; per ball: byte column, row, next in its depth list
BSY   = $7A40
BNEXT = $7AC0
BHEAD = $7B00                   ; first ball of each of 16 depth levels ($FF: none)
BMAT  = $7B10                   ; the rotation matrix, 9 entries, offset by 128
BTT   = $7B20                   ; products: column c, value t, axis r at c x 12 + t x 3 + r
V_TB     = $40                  ; typer: $10, ADDR0 (3), STEP0 (2), char, attr, cursor, attr
V_CB     = $50                  ; scroller: $10, ADDR0 (3), STEP0 (2), char, attr
V_BH     = $60                  ; bar: $10, ADDR0 (3), STEP0 (2)
V_SB     = $68                  ; star: $10, ADDR0 (3), STEP0 (2), value

; ======================================================================== start
        .org 0
        LDI  HIGH(main)
        PHI  R3
        LDI  LOW(main)
        PLO  R3
        SEP  R3                 ; run on R3
main:   LDI  HIGH(STACK)
        PHI  R2
        LDI  LOW(STACK)
        PLO  R2
        SEX  R2
        LDI  HIGH(regs)         ; one-level subroutines, each on its own register
        PHI  R4
        LDI  LOW(regs)
        PLO  R4
        LDI  HIGH(vsync)
        PHI  R5
        LDI  LOW(vsync)
        PLO  R5
        LDI  HIGH(copy)
        PHI  R0
        LDI  LOW(copy)
        PLO  R0
        LDI  HIGH(tbsend)
        PHI  RB
        LDI  LOW(tbsend)
        PLO  RB
        LDI  HIGH(VARS)
        PHI  R8
        LDI  0
        PLO  R8
clrv:   LDI  0                  ; zero the variables page
        STR  R8
        INC  R8
        GLO  R8
        BNZ  clrv
        LDI  HIGH(VARS)         ; (the loop ran R8 into the next page)
        PHI  R8
        LDI  HIGH(vinit)        ; buffers in the variables page
        PHI  RF
        LDI  LOW(vinit)
        PLO  RF
        GHI  R8
        PHI  RE
        LDI  V_TB
        PLO  RE
        LDI  48
        PLO  RD
        SEP  R0
        LDI  HIGH(initregs)     ; CTRL.RESET, FLAG_SRC
        PHI  RF
        LDI  LOW(initregs)
        PLO  RF
        SEP  R4
        LDI  HIGH(blit)         ; clear the text map whatever ran before:
        PHI  RC                 ; spaces, then attribute $47 in every cell,
        LDI  LOW(blit)          ; then the power-on banner on row 0 (each
        PLO  RC                 ; call leaves RF on the next table)
        LDI  HIGH(wtext)
        PHI  RA
        LDI  LOW(wtext)
        PLO  RA
        LDI  HIGH(BLT_CLRC)
        PHI  RF
        LDI  LOW(BLT_CLRC)
        PLO  RF
        SEP  RC
        SEP  RC
        LDI  0
        PHI  RE
        SEP  RA
        ; Fonts sit at the top of VRAM: read VRAM_SIZE and patch the text templates.
        LDI  5
        STR  R2
        OUT  CTRL
        DEC  R2
        INP  DATA               ; 64 KiB units
        SMI  1
        PLO  RE                 ; PATTERN high byte of both fonts
        LDI  V_FONTH
        PLO  R8
        GLO  RE
        STR  R8
        LDI  HIGH(fpatch)
        PHI  RF
        LDI  LOW(fpatch)
        PLO  RF
fpl:    LDA  RF                 ; list: address hi, lo, PATTERN lo; 0 ends
        BZ   fpd
        PHI  RD
        LDA  RF
        PLO  RD
        LDA  RF
        STR  RD
        INC  RD
        GLO  RE
        STR  RD
        BR   fpl
fpd:    LDI  HIGH(ran)          ; run before? The boot reuses the ships' art
        PHI  RF                 ; and patches code once, so a second run
        LDI  LOW(ran)           ; without a fresh load draws garbage (the
        PLO  RF                 ; "noise" over the ships): say so and stop
        LDN  RF
        PHI  RD
        LDI  1
        STR  RF
        LDI  HIGH(text1)
        PHI  RF
        LDI  LOW(text1)
        PLO  RF
        GHI  RD
        LBZ  fpgo
        LDI  HIGH(textrr)
        PHI  RF
        LDI  LOW(textrr)
        PLO  RF
fpgo:   LDI  HIGH(320)          ; typing starts on row 2
        PHI  RE
        PHI  RD
        LDI  LOW(320)
        PLO  RE
        PLO  RD
        LBR  type

ran:    .db 0                   ; 1 once the show has started (the load makes it 0)
initregs:
        .db 1, $08, $80         ; CTRL.RESET: the power-on registers and palette
        .db 1, $0D, 4           ; FLAG_SRC: never, so /FLAG stays off the EF lines
        .db 0
vinit:  .db $10, 0, 0, 0, 1, 0, $20, $47, $DB, $47, 0, 0, 0, 0, 0, 0     ; V_TB
        .db $10, $C0, $45, 0, 1, 0, $20, 1, 0, 0, 0, 0, 0, 0, 0, 0       ; V_CB
        .db $10, 0, 0, 0, 1, 0, 0, 0, $10, 0, 0, 2, 1, 0, 0, 0           ; V_BH, V_SB
fpatch: .db HIGH(LT_TEXT+5), LOW(LT_TEXT+5), $F0
        .db HIGH(LT_CAP+5), LOW(LT_CAP+5), $F0
        .db HIGH(LT_SCROLL+5), LOW(LT_SCROLL+5), $E8
        .db HIGH(LT_END+5), LOW(LT_END+5), $F0
        .db 0

; ======================================================================== helpers
        .page
; regs (R4): RF -> count, register, count bytes ...; 0 ends.
rx:     SEP  R3
regs:   SEX  RF
rl:     LDN  RF
        BZ   rdone
        PLO  RE
        INC  RF
        OUT  CTRL
rm:     OUT  DATA
        DEC  RE
        GLO  RE
        BNZ  rm
        BR   rl
rdone:  SEX  R2
        BR   rx

; copy (R0): RD.0 bytes from RF to RE.
cpx:    SEP  R3
copy:   LDA  RF
        STR  RE
        INC  RE
        DEC  RD
        GLO  RD
        BNZ  copy
        BR   cpx

; vsync (R5): wait for the next vertical blank; count the idle loops and show
; how busy the frame was on the hex display; T (R6) + 1. Uses RC.
vsx:    SEP  R3
vsync:  LDI  V_BALLS            ; the vector balls run flat out: no wait (COMMIT
        PLO  R8                 ; keeps their flips tear-free; they keep their
        LDN  R8                 ; own CPU meter)
        BZ   vs0
        LDI  V_TV
        PLO  R8
        LDN  R8
        BNZ  vs0
        INC  R6
        BR   vsx
vs0:    INP  CTRL               ; STATUS bit 7: vertical blank
        SHL
        BDF  vs0                ; let the current one finish
        LDI  0
        PLO  RC
        PHI  RC
vs2:    INP  CTRL               ; 8 machine cycles a loop
        INC  RC
        SHL
        BNF  vs2
        GHI  RC                 ; RC / 2 -> busy % (BCD)
        SHR
        GLO  RC
        SHRC
        PLO  RC
        LDI  HIGH(METER)
        PHI  RC
        LDN  RC
        STR  R2
        OUT  HEX
        DEC  R2
        INC  R6
        BR   vsx

; tbsend (RB, boot): send the typer buffer for the cell at RD.
tbx:    SEP  R3
tbsend: LDI  V_TB+1
        PLO  R8
        GLO  RD
        STR  R8
        INC  R8
        GHI  RD
        STR  R8
        LDI  V_TB
        PLO  R8
        SEX  R8
        OUT  CTRL
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        SEX  R2
        BR   tbx

; blit (call with RC = blit, SEP RC): wait until the blitter is free, then send
; the 17 bytes at RF ($60 and the 16 blitter registers; writing BLT_OP starts it).
; Returns through bx, so RC is left on blit and SEP RC can be repeated.
bx:     SEP  R3
blit:   INP  CTRL
        ANI  $40
        BNZ  blit
        SEX  RF
        OUT  CTRL
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        SEX  R2
        BR   bx

; wtext (call with RA = wtext, SEP RA): write strings into a text map whose base
; (bits 8-15) is RE.1. RF -> offset lo, offset hi, attribute, chars, 0; an offset
; hi of $FF ends. Uses RC, RD.
wrx:    SEP  R3
wtext:  LDA  RF
        PLO  RD
        LDA  RF
        PHI  RD
        XRI  $FF
        BZ   wrx
        LDA  RF
        PLO  RC
        LDI  $10                ; ADDR0 = base + offset, STEP0 = 1, then VDATA0
        STR  R2
        OUT  CTRL
        DEC  R2
        GLO  RD
        STR  R2
        OUT  DATA
        DEC  R2
        GHI  RD
        STR  R2
        GHI  RE
        ADD
        STR  R2
        OUT  DATA
        DEC  R2
        LDI  0
        STR  R2
        OUT  DATA
        DEC  R2
        LDI  1
        STR  R2
        OUT  DATA
        DEC  R2
        LDI  0
        STR  R2
        OUT  DATA
        DEC  R2
wch:    LDA  RF
        BZ   wtext
        STR  R2
        OUT  DATA
        DEC  R2
        GLO  RC
        STR  R2
        OUT  DATA
        DEC  R2
        BR   wch

; bar (RB, engine): RD = VRAM address bits 0-15 (bits 16-23 are 0), RE.0 = colour:
; send the 13-byte gradient of that colour there.
brx:    SEP  R3
bar:    GLO  RE
        SHL
        SHL
        SHL
        SHL
        PLO  RF
        LDI  HIGH(BARGRAD)
        PHI  RF
        LDI  V_BH+1
        PLO  R8
        GLO  RD
        STR  R8
        INC  R8
        GHI  RD
        STR  R8
        LDI  V_BH
        PLO  R8
        SEX  R8
        OUT  CTRL
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        SEX  RF
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        SEX  R2
        BR   brx

; poll (R1, vector balls): count a vertical blank if one has happened since
; the last poll. IRQ_STATUS bit 0 latches at each one (interrupts stay off),
; so polling more than once a frame counts every frame. Needs X = R2.
plx:    SEP  R3
poll:   LDI  $0A
        STR  R2
        OUT  CTRL
        DEC  R2
        INP  DATA
        ANI  1
        BZ   plx
        LDI  $0A
        STR  R2
        OUT  CTRL
        DEC  R2
        LDI  1                  ; write 1 to clear it
        STR  R2
        OUT  DATA
        DEC  R2
        LDI  V_NF
        PLO  R8
        LDN  R8
        ADI  1
        STR  R8
        BR   plx

; tramp (R9): continue on R3 at the address in RA.
tramp:  GHI  RA
        PHI  R3
        GLO  RA
        PLO  R3
        SEP  R3

; a second run without a fresh load (fpd)
textrr: .db "> RUN", 10, 10
        .db "OUT2 has run since it was loaded: its boot reuses", 10
        .db "its own memory, so it cannot start again.", 10, 10
        .db "Load it again to run it again.", 3

; ======================================================================== boot
        .page
; The typer: one character a frame, with a block cursor. Codes: 10 new line,
; 1 n pause n frames, 2 k run precalc step k, 3 stop for good, 0 end.
type:   LDA  RF
        LBZ  tdone
        SMI  1
        BZ   tpause
        SMI  1
        LBZ  tcalc
        SMI  1
        BZ   thalt
        SMI  7
        BZ   tnl
        DEC  RF
        LDA  RF
        STR  R2
        LDI  V_TB+6
        PLO  R8
        LDN  R2
        STR  R8
        LDI  V_TB+8
        PLO  R8
        LDI  $DB
        STR  R8
        SEP  RB
        INC  RD
        INC  RD
        SEP  R5
        BR   type
tnl:    LDI  V_TB+6             ; blank the cursor, move to the next row, cursor
        PLO  R8
        LDI  $20
        STR  R8
        INC  R8
        INC  R8
        STR  R8
        SEP  RB
        GLO  RE
        ADI  160
        PLO  RE
        PLO  RD
        GHI  RE
        ADCI 0
        PHI  RE
        PHI  RD
        LDI  V_TB+6
        PLO  R8
        LDI  $DB
        STR  R8
        SEP  RB
        SEP  R5
        BR   type
thalt:  BR   thalt              ; 3: stop here (a rerun: load OUT2 again)
tpause: LDA  RF
        PLO  R7
tpl:    SEP  R5
        DEC  R7
        GLO  R7
        BNZ  tpl
        BR   type

tcalc:  LDA  RF                 ; step number; keep the typer's RF and RE
        STR  R2
        LDI  V_TFLO
        PLO  R8
        GLO  RF
        STR  R8
        INC  R8
        GHI  RF
        STR  R8
        INC  R8
        GLO  RE
        STR  R8
        INC  R8
        GHI  RE
        STR  R8
        LDN  R2
        LBZ  c_stars
        SMI  1
        LBZ  c_ship
        SMI  1
        LBZ  c_plasma
        SMI  1
        LBZ  c_floor
        LBR  c_zoom
tret:   LDI  V_TFLO
        PLO  R8
        LDA  R8
        PLO  RF
        LDA  R8
        PHI  RF
        LDA  R8
        PLO  RE
        LDN  R8
        PHI  RE
        LBR  type

; prog: a progress block at the cursor (inline in each precalc, as RB's
; tbsend returns to R3):
;       LDI V_TB+6 / PLO R8 / LDI $DB / STR R8 / INC R8 / INC R8 / STR R8 / SEP RB
;       INC RD / INC RD

; ---- precalc 0: the starfield. 2 bpp, 256 x 256 at 028000: clear it, then
; 400 stars from a 16-bit LFSR, each a byte with one pixel of brightness 1-3.
c_stars:
        LDI  HIGH(BLT_STARS)
        PHI  RF
        LDI  LOW(BLT_STARS)
        PLO  RF
        LDI  HIGH(blit)
        PHI  RC
        LDI  LOW(blit)
        PLO  RC
        SEP  RC
        LDI  V_RND
        PLO  R8
        LDI  $E1
        STR  R8
        INC  R8
        STR  R8
        LDI  HIGH(400)
        PHI  RA
        LDI  LOW(400)
        PLO  RA
        LDI  HIGH(STARV)
        PHI  R7
cs2:    LDI  V_RND              ; two LFSR steps (taps B400)
        PLO  R8
        LDA  R8
        PLO  RC
        LDN  R8
        PHI  RC
        GHI  RC
        SHR
        PHI  RC
        GLO  RC
        SHRC
        PLO  RC
        BNF  cs3
        GHI  RC
        XRI  $B4
        PHI  RC
cs3:    GHI  RC
        SHR
        PHI  RC
        GLO  RC
        SHRC
        PLO  RC
        BNF  cs4
        GHI  RC
        XRI  $B4
        PHI  RC
cs4:    GHI  RC
        STR  R8
        DEC  R8
        GLO  RC
        STR  R8
        LDI  V_SB+1             ; address 028000 + (RC & 3FFF)
        PLO  R8
        GLO  RC
        STR  R8
        INC  R8
        GHI  RC
        ANI  $3F
        ORI  $80
        STR  R8
        GLO  RC                 ; value: one of 16 single-pixel bytes
        ANI  15
        ADI  LOW(STARV)
        PLO  R7
        LDN  R7
        STR  R2
        LDI  V_SB+6
        PLO  R8
        LDN  R2
        STR  R8
        LDI  V_SB
        PLO  R8
        SEX  R8
        OUT  CTRL
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        SEX  R2
        DEC  RA
        GLO  RA
        BNZ  cs2
        GHI  RA
        BNZ  cs2
        LBR  tret
STARV:  .db $C0, $30, $0C, $03, $80, $20, $08, $02, $40, $10, $04, $01, $C0, $0C, $80, $08

; ---- precalc 1: the ship. Stream both versions to staging VRAM, clear the
; canvases, and blit the ships into place.
c_ship: LDI  HIGH(BLT_CANV)
        PHI  RF
        LDI  LOW(BLT_CANV)
        PLO  RF
        LDI  HIGH(blit)
        PHI  RC
        LDI  LOW(blit)
        PLO  RC
        SEP  RC
        LDI  HIGH(BLT_CHK)
        PHI  RF
        LDI  LOW(BLT_CHK)
        PLO  RF
        LDI  HIGH(blit)
        PHI  RC
        LDI  LOW(blit)
        PLO  RC
        SEP  RC
        LDI  HIGH(stg4)         ; ADDR0 = 02C000, then 4096 bytes
        PHI  RC
        LDI  LOW(stg4)
        PLO  RC
        SEX  RC
        OUT  CTRL
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        LDI  HIGH(SHIP4)
        PHI  RC
        LDI  LOW(SHIP4)
        PLO  RC
        LDI  8
        PLO  RA
csh1:   LDI  HIGH(STREND-512)
        PHI  R9
        LDI  LOW(STREND-512)
        PLO  R9
        SEP  R9
        DEC  RA
        GLO  RA
        BNZ  csh1
        LDI  HIGH(stg1)         ; ADDR0 = 02D000, then 256 bytes
        PHI  RC
        LDI  LOW(stg1)
        PLO  RC
        OUT  CTRL
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        LDI  HIGH(SHIP1)
        PHI  RC
        LDI  LOW(SHIP1)
        PLO  RC
        LDI  HIGH(STREND-256)
        PHI  R9
        LDI  LOW(STREND-256)
        PLO  R9
        SEP  R9
        SEX  R2
        LDI  HIGH(BLT_SHIP4)
        PHI  RF
        LDI  LOW(BLT_SHIP4)
        PLO  RF
        LDI  HIGH(blit)
        PHI  RC
        LDI  LOW(blit)
        PLO  RC
        SEP  RC
        LDI  HIGH(BLT_SHIP1)
        PHI  RF
        LDI  LOW(BLT_SHIP1)
        PLO  RF
        LDI  HIGH(blit)
        PHI  RC
        LDI  LOW(blit)
        PLO  RC
        SEP  RC
        LBR  tret
stg4:   .db $10, $00, $C0, $02, 1, 0
stg1:   .db $10, $00, $D0, $02, 1, 0

; ---- precalc 2: the plasma, 128 x 128, twice (values 8-127 at 010000 and
; 136-255 at 014000). Value = PA[x] + PCT[x + y] + PB[y] + 8; PB[y] + 8 is
; patched into the inner loop's ADI instructions once per row.
        .page
c_plasma:
        LDI  HIGH(BUFHA)        ; the row headers: $18, ADDR1 (3), STEP1 = 1
        PHI  RA
        LDI  HIGH(BUFHB)
        PHI  RC
        LDI  0
        PLO  RA
        PLO  RC
        LDI  $18
        STR  RA
        STR  RC
        LDI  3
        PLO  RA
        PLO  RC
        LDI  1
        STR  RA
        STR  RC
        INC  RA
        INC  RC
        STR  RA
        STR  RC
        INC  RA
        INC  RC
        LDI  0
        STR  RA
        STR  RC
        LDI  V_Y
        PLO  R8
        LDI  0
        STR  R8
crow:   LDI  V_Y
        PLO  R8
        LDN  R8
        PLO  RC
        LDI  HIGH(PB)
        PHI  RC
        LDN  RC
        ADI  8
        STR  R2
        LDI  HIGH(pa1)
        PHI  RA
        LDI  LOW(pa1+1)
        PLO  RA
        LDN  R2
        STR  RA
        LDI  LOW(pa2+1)
        PLO  RA
        LDN  R2
        STR  RA
        LDN  R8                 ; ADDR1: lo = (y & 1) << 7, mid = y >> 1 (+ $40 for B)
        SHR
        STR  R2
        LDI  0
        SHRC
        PLO  RC
        LDI  HIGH(BUFHA)
        PHI  RA
        LDI  1
        PLO  RA
        GLO  RC
        STR  RA
        INC  RA
        LDN  R2
        STR  RA
        LDI  HIGH(BUFHB)
        PHI  RA
        LDI  1
        PLO  RA
        GLO  RC
        STR  RA
        INC  RA
        LDN  R2
        ADI  $40
        STR  RA
        LDI  HIGH(PA)
        PHI  RA
        LDI  0
        PLO  RA
        LDI  HIGH(PCT)
        PHI  RC
        LDN  R8
        PLO  RC
        LDI  HIGH(BUFHA)
        PHI  R6
        LDI  HIGH(BUFHB)
        PHI  R7
        LDI  6
        PLO  R6
        PLO  R7
        SEX  RC
cpx2:   LDA  RA                 ; two pixels a loop, 11 instructions each
        ADD
        IRX
pa1:    ADI  0
        STR  R6
        INC  R6
        ADI  128
        STR  R7
        INC  R7
        LDA  RA
        ADD
        IRX
pa2:    ADI  0
        STR  R6
        INC  R6
        ADI  128
        STR  R7
        INC  R7
        GLO  RA
        XRI  128
        BNZ  cpx2
        LDI  HIGH(BUFHA)        ; send both rows: header + 128 bytes each
        PHI  RC
        LDI  0
        PLO  RC
        OUT  CTRL
        LDI  HIGH(STREND-133)
        PHI  R9
        LDI  LOW(STREND-133)
        PLO  R9
        SEP  R9
        LDI  HIGH(BUFHB)
        PHI  RC
        LDI  0
        PLO  RC
        OUT  CTRL
        LDI  HIGH(STREND-133)
        PHI  R9
        LDI  LOW(STREND-133)
        PLO  R9
        SEP  R9
        SEX  R2
        LDN  R8                 ; R8 still at V_Y: progress every 8 rows
        ANI  7
        XRI  7
        BNZ  cnext
        LDI  V_TB+6
        PLO  R8
        LDI  $DB
        STR  R8
        INC  R8
        INC  R8
        STR  R8
        SEP  RB
        INC  RD
        INC  RD
cnext:  LDI  V_Y
        PLO  R8
        LDN  R8
        ADI  1
        STR  R8
        XRI  128
        LBNZ crow
        LBR  tret

; ---- precalc 3: the floor, 160 x 120 at 8 bpp (0A000), top half 0
; (transparent), bottom 60 rows in perspective: per pixel u += step,
; value = row colour | (u.hi & 7). Step and row colour are patched per row.
        .page
c_floor:
        LDI  HIGH(BLT_FLOOR)
        PHI  RF
        LDI  LOW(BLT_FLOOR)
        PLO  RF
        LDI  HIGH(blit)
        PHI  RC
        LDI  LOW(blit)
        PLO  RC
        SEP  RC
        LDI  HIGH(BUFHA)        ; header: $18, ADDR1, STEP1
        PHI  RA
        LDI  0
        PLO  RA
        LDI  $18
        STR  RA
        LDI  3
        PLO  RA
        LDI  0
        STR  RA
        INC  RA
        LDI  1
        STR  RA
        INC  RA
        LDI  0
        STR  RA
        LDI  V_ADLO             ; VRAM address of row 60: 0A000 + 9600
        PLO  R8
        LDI  LOW($A000+9600)
        STR  R8
        INC  R8
        LDI  HIGH($A000+9600)
        STR  R8
        LDI  HIGH(FROWS)
        PHI  R7
        LDI  LOW(FROWS)
        PLO  R7
        LDI  0
        PLO  RE                 ; RE.0: row count (RE.1 is the typer's: keep it)
frow:   LDI  HIGH(fs1)          ; patch the step (lo, hi) and the row colour
        PHI  RC
        LDA  R7
        STR  R2
        LDI  LOW(fs1+1)
        PLO  RC
        LDN  R2
        STR  RC
        LDI  LOW(fs3+1)
        PLO  RC
        LDN  R2
        STR  RC
        LDA  R7
        STR  R2
        LDI  LOW(fs2+1)
        PLO  RC
        LDN  R2
        STR  RC
        LDI  LOW(fs4+1)
        PLO  RC
        LDN  R2
        STR  RC
        LDA  R7                 ; u starts at u0
        PLO  RA
        LDA  R7
        PHI  RA
        LDA  R7
        STR  R2
        LDI  LOW(fr1+1)
        PLO  RC
        LDN  R2
        STR  RC
        LDI  LOW(fr2+1)
        PLO  RC
        LDN  R2
        STR  RC
        INC  R7                 ; skip the haze flag
        LDI  V_ADLO             ; header address
        PLO  R8
        LDI  HIGH(BUFHA)
        PHI  R6
        LDI  1
        PLO  R6
        LDA  R8
        STR  R6
        INC  R6
        LDN  R8
        STR  R6
        INC  R6
        LDI  0
        STR  R6
        LDI  6
        PLO  R6
fpx:    GLO  RA                 ; two pixels a loop, 10 instructions each
fs1:    ADI  0
        PLO  RA
        GHI  RA
fs2:    ADCI 0
        PHI  RA
        ANI  7
fr1:    ORI  0
        STR  R6
        INC  R6
        GLO  RA
fs3:    ADI  0
        PLO  RA
        GHI  RA
fs4:    ADCI 0
        PHI  RA
        ANI  7
fr2:    ORI  0
        STR  R6
        INC  R6
        GLO  R6
        XRI  166
        BNZ  fpx
        LDI  HIGH(BUFHA)
        PHI  RC
        LDI  0
        PLO  RC
        SEX  RC
        OUT  CTRL
        LDI  HIGH(STREND-165)
        PHI  R9
        LDI  LOW(STREND-165)
        PLO  R9
        SEP  R9
        SEX  R2
        LDI  V_ADLO             ; next row address
        PLO  R8
        LDN  R8
        ADI  160
        STR  R8
        INC  R8
        LDN  R8
        ADCI 0
        STR  R8
        GLO  RE                 ; progress every 4 rows
        ANI  3
        XRI  3
        BNZ  fnext
        LDI  V_TB+6
        PLO  R8
        LDI  $DB
        STR  R8
        INC  R8
        INC  R8
        STR  R8
        SEP  RB
        INC  RD
        INC  RD
fnext:  INC  RE
        GLO  RE
        XRI  60
        LBNZ frow
        LBR  tret


; ---- precalc 4: the title zoom. Read "THE  END" back from the card's 8 x 16
; font (VDATA0 reads), then scale it to 8 sizes, (8 + L) / 8, nearest
; neighbour, as 1 bpp tiles at 039000: each output row goes out with STEP0 = 8,
; so its bytes land 8 apart, one in each tile across.
        .page
c_zoom: LDI  HIGH(ZTITLE)
        PHI  RA
        LDI  LOW(ZTITLE)
        PLO  RA
        LDI  HIGH(ZSRC)
        PHI  RF
        LDI  LOW(ZSRC)
        PLO  RF
cz1:    LDI  $10                ; ADDR0 = font + code x 16, STEP0 = 1
        STR  R2
        OUT  CTRL
        DEC  R2
        LDN  RA
        SHL
        SHL
        SHL
        SHL
        STR  R2
        OUT  DATA
        DEC  R2
        LDN  RA
        SHR
        SHR
        SHR
        SHR
        ORI  $F0
        STR  R2
        OUT  DATA
        DEC  R2
        LDI  V_FONTH
        PLO  R8
        LDN  R8
        STR  R2
        OUT  DATA
        DEC  R2
        LDI  1
        STR  R2
        OUT  DATA
        DEC  R2
        LDI  0
        STR  R2
        OUT  DATA
        DEC  R2
        GHI  RF                 ; 16 glyph rows, 8 bytes apart
        PHI  RC
        GLO  RF
        PLO  RC
        LDI  16
        PLO  RE
cz2:    INP  DATA
        STR  RC
        GLO  RC
        ADI  8
        PLO  RC
        DEC  RE
        GLO  RE
        BNZ  cz2
        INC  RA
        INC  RF
        GLO  RF
        XRI  LOW(ZSRC+8)
        BNZ  cz1
        LDI  HIGH(BLT_ZT)       ; clear the tile patterns
        PHI  RF
        LDI  LOW(BLT_ZT)
        PLO  RF
        LDI  HIGH(blit)
        PHI  RC
        LDI  LOW(blit)
        PLO  RC
        SEP  RC
        LDI  HIGH(ZSCALE)       ; R7 -> this size: 8 + L, W, H, TW, tile address
        PHI  R7
        LDI  LOW(ZSCALE)
        PLO  R7
czl:    LDI  HIGH(czd)
        PHI  RF
        LDI  LOW(czd+1)
        PLO  RF
        LDA  R7
        STR  RF                 ; 8 + L into the scaler
        STR  R2
        LDI  V_ZDEN
        PLO  R8
        LDN  R2
        STR  R8
        INC  R8                 ; V_ZW
        LDA  R7
        STR  R8
        INC  R8                 ; V_ZH
        LDA  R7
        STR  R8
        INC  R8                 ; V_ZTW
        LDA  R7
        STR  R8
        INC  R8                 ; V_ZALO, V_ZAHI
        LDA  R7
        STR  R8
        INC  R8
        LDA  R7
        STR  R8
        LDI  V_ZY               ; y, accumulator, source row = 0; none scaled yet
        PLO  R8
        LDI  0
        STR  R8
        INC  R8
        STR  R8
        INC  R8
        STR  R8
        INC  R8
        LDI  $FF
        STR  R8
czy:    LDI  V_ZSR              ; scale the source row, unless it was the last one
        PLO  R8
        LDA  R8
        STR  R2
        LDN  R8
        XOR
        LBZ  czem
        LDN  R2
        STR  R8
        SHL
        SHL
        SHL
        ADI  LOW(ZSRC)
        PLO  RF
        LDI  HIGH(ZSRC)
        PHI  RF
        LDA  RF                 ; RC.1: source bits, R6.0: how many left
        PHI  RC
        LDI  8
        PLO  R6
        LDI  HIGH(ZROW)         ; R9: output bytes; RC.0: output bits building
        PHI  R9
        LDI  LOW(ZROW)
        PLO  R9
        LDI  0
        PLO  RE                 ; RE.0: accumulator
        LDI  8
        PLO  RA                 ; RA.0: output bits to a byte
        LDI  V_ZW
        PLO  R8
        LDN  R8
        PHI  RA                 ; RA.1: output pixels to go
czp:    GHI  RC                 ; this pixel = the current source bit
        SHL
        GLO  RC
        SHLC
        PLO  RC
        DEC  RA
        GLO  RA
        BNZ  cznb
        GLO  RC
        STR  R9
        INC  R9
        LDI  8
        PLO  RA
cznb:   GLO  RE                 ; source x advances by 8 / (8 + L) a pixel
        ADI  8
        PLO  RE
czd:    SMI  0                  ; (8 + L, patched)
        BNF  czna
        PLO  RE
        GHI  RC
        SHL
        PHI  RC
        DEC  R6
        GLO  R6
        BNZ  czna
        LDA  RF
        PHI  RC
        LDI  8
        PLO  R6
czna:   GHI  RA
        SMI  1
        PHI  RA
        BNZ  czp
czem:   LBR  czem2

        .page
czem2:  LDI  $10                ; ADDR0 = 03 : tile address | (y & 7), STEP0 = 8
        STR  R2
        OUT  CTRL
        DEC  R2
        LDI  V_ZY
        PLO  R8
        LDN  R8
        ANI  7
        STR  R2
        LDI  V_ZALO
        PLO  R8
        LDN  R8
        OR
        STR  R2
        OUT  DATA
        DEC  R2
        INC  R8
        LDN  R8
        STR  R2
        OUT  DATA
        DEC  R2
        LDI  3
        STR  R2
        OUT  DATA
        DEC  R2
        LDI  8
        STR  R2
        OUT  DATA
        DEC  R2
        LDI  0
        STR  R2
        OUT  DATA
        DEC  R2
        LDI  V_ZTW              ; then the row's TW bytes
        PLO  R8
        LDN  R8
        STR  R2
        LDI  LOW(STREND)
        SM
        PLO  R9
        LDI  HIGH(STREND)
        SMBI 0
        PHI  R9
        LDI  HIGH(ZROW)
        PHI  RC
        LDI  LOW(ZROW)
        PLO  RC
        SEX  RC
        SEP  R9
        SEX  R2
        LDI  V_ZDEN             ; source row advances by 8 / (8 + L) a row
        PLO  R8
        LDN  R8
        STR  R2
        LDI  V_ZACC
        PLO  R8
        LDN  R8
        ADI  8
        STR  R8
        SM
        BNF  czn1
        STR  R8
        INC  R8                 ; V_ZSR
        LDN  R8
        ADI  1
        STR  R8
czn1:   LDI  V_ZY               ; next row; every 8, the next row of tiles
        PLO  R8
        LDN  R8
        ADI  1
        STR  R8
        ANI  7
        BNZ  czn2
        LDI  V_ZTW
        PLO  R8
        LDN  R8
        SHL
        SHL
        SHL
        STR  R2
        LDI  V_ZALO
        PLO  R8
        LDN  R8
        ADD
        STR  R8
        INC  R8
        LDN  R8
        ADCI 0
        STR  R8
czn2:   LDI  V_ZY
        PLO  R8
        LDN  R8
        STR  R2
        LDI  V_ZH
        PLO  R8
        LDN  R8
        XOR
        LBNZ czy
        LDI  V_TB+6             ; a progress block per size
        PLO  R8
        LDI  $DB
        STR  R8
        INC  R8
        INC  R8
        STR  R8
        SEP  RB
        INC  RD
        INC  RD
        GLO  R7
        XRI  LOW(ZSCALE+48)
        LBNZ czl
        LBR  tret

; ======================================================================== engine
        .page
tdone:  LDI  HIGH(engregs)
        PHI  RF
        LDI  LOW(engregs)
        PLO  RF
        SEP  R4
        LDI  HIGH(IMG)          ; the image: window, L0 off, L1 the boot text
        PHI  RE
        LDI  0
        PLO  RE
        LDI  $28
        STR  RE
        INC  RE
        LDI  HIGH(WINFULL)
        PHI  RF
        LDI  LOW(WINFULL)
        PLO  RF
        LDI  8
        PLO  RD
        SEP  R0
        LDI  16
        PLO  RD
        LDI  HIGH(LT_OFF)
        PHI  RF
        LDI  LOW(LT_OFF)
        PLO  RF
        SEP  R0
        LDI  16
        PLO  RD
        LDI  HIGH(LT_TEXT)
        PHI  RF
        LDI  LOW(LT_TEXT)
        PLO  RF
        SEP  R0
        LDI  $08                ; then CTRL = COMMIT | DISPLAY
        STR  RE
        INC  RE
        LDI  $05
        STR  RE
        LDI  HIGH(bar)
        PHI  RB
        LDI  LOW(bar)
        PLO  RB
        LDI  HIGH(poll)         ; (R1: no interrupts are ever enabled)
        PHI  R1
        LDI  LOW(poll)
        PLO  R1
        LDI  $FF                ; T = -1: the first frame is 0
        PHI  R6
        PLO  R6
        LDI  HIGH(TL_START)
        PHI  R7
        LDI  LOW(TL_START)
        PLO  R7
        LBR  frame
engregs:
        .db 1, $0E, 0           ; BACKDROP 0 (black)
        .db 1, $08, $04         ; CTRL: display on, AUTO off: COMMIT from now on
        .db 0

        .page
frame:  SEP  R5                 ; ---- wait for vertical blank; T + 1
        ; ---- scroller colours (entries 1-7), at once, inside the blank
        LDI  V_RAIN
        PLO  R8
        LDN  R8
        BZ   f_rn
        LDI  $20
        STR  R2
        OUT  CTRL
        DEC  R2
        LDI  1
        STR  R2
        OUT  DATA
        DEC  R2
        LDI  V_RAINO
        PLO  R8
        LDN  R8
        STR  R2
        SHL
        ADD
        ADI  LOW(RAINBOW)
        PLO  RF
        LDI  HIGH(RAINBOW)
        PHI  RF
        SEX  RF
        LDI  HIGH(STREND-21)
        PHI  R9
        LDI  LOW(STREND-21)
        PLO  R9
        SEP  R9
        SEX  R2
        GLO  R6
        ANI  3
        BNZ  f_rn
        LDN  R8
        ADI  1
        STR  R8
        XRI  7
        BNZ  f_rn
        STR  R8
f_rn:   ; ---- flip the double-buffered copy (plasma or bars) before the image goes
        LDI  V_PLASMA
        PLO  R8
        LDN  R8
        STR  R2
        LDI  V_BARS
        PLO  R8
        LDN  R8
        OR
        BZ   f_img
        LDI  V_HALF
        PLO  R8
        LDN  R8
        XRI  1
        STR  R8
        PLO  RC
        LDI  HIGH(IMG)
        PHI  RF
        LDI  LOW(L0_+LBASE+1)
        PLO  RF
        LDI  V_PLASMA
        PLO  R8
        LDN  R8
        BZ   f_hb
        GLO  RC                 ; plasma: BASE 010000 or 014000
        BZ   f_h0
        LDI  $40
f_h0:   STR  RF
        BR   f_img
f_hb:   GLO  RC                 ; bars: the column at 008000 or 008100
        ORI  $80
        STR  RF
f_img:  ; ---- the register image, then COMMIT
        LDI  HIGH(IMG)
        PHI  RF
        LDI  0
        PLO  RF
        SEX  RF
        OUT  CTRL
        LDI  HIGH(STREND-40)
        PHI  R9
        LDI  LOW(STREND-40)
        PLO  R9
        SEP  R9
        OUT  CTRL
        OUT  DATA
        SEX  R2
        ; ---- floor colours, racing the beam: done before it reaches the horizon
        LDI  V_FLOOR
        PLO  R8
        LDN  R8
        LBZ  f_plas
        LDI  $20
        STR  R2
        OUT  CTRL
        DEC  R2
        LDI  128
        STR  R2
        OUT  DATA
        DEC  R2
        LDI  V_FLLO
        PLO  R8
        LDA  R8
        PLO  RF
        LDN  R8
        PHI  RF
        SEX  RF
        LDI  HIGH(STREND-384)
        PHI  R9
        LDI  LOW(STREND-384)
        PLO  R9
        SEP  R9
        SEX  R2
        LDI  V_FLLO             ; + 24 bytes (one depth step), wrap after 16
        PLO  R8
        LDN  R8
        ADI  24
        STR  R8
        INC  R8
        LDN  R8
        ADCI 0
        STR  R8
        INC  R8
        LDN  R8
        SMI  1
        STR  R8
        BNZ  f_plas
        LDI  16
        STR  R8
        DEC  R8
        LDI  HIGH(RT_FLOOR)
        STR  R8
        DEC  R8
        LDI  LOW(RT_FLOOR)
        STR  R8
f_plas: ; ---- plasma: the hidden copy's 120 colours, rotated; scroll
        LDI  V_PLASMA
        PLO  R8
        LDN  R8
        LBZ  f_bars
        LDI  $20
        STR  R2
        OUT  CTRL
        DEC  R2
        LDI  V_HALF
        PLO  R8
        LDN  R8
        BZ   f_p0
        LDI  128
f_p0:   ADI  8
        STR  R2
        OUT  DATA
        DEC  R2
        LDI  V_PALLO
        PLO  R8
        LDA  R8
        PLO  RF
        LDN  R8
        PHI  RF
        SEX  RF
        LDI  HIGH(STREND-360)
        PHI  R9
        LDI  LOW(STREND-360)
        PLO  R9
        SEP  R9
        SEX  R2
        LDI  V_PALLO
        PLO  R8
        LDN  R8
        ADI  3
        STR  R8
        INC  R8
        LDN  R8
        ADCI 0
        STR  R8
        INC  R8
        LDN  R8
        SMI  1
        STR  R8
        BNZ  f_pk
        LDI  120
        STR  R8
        DEC  R8
        GHI  R8                 ; back to the start of the table in use
        PHI  RF
        LDI  V_PBHI
        PLO  RF
        LDN  RF
        STR  R8
        DEC  R8
        DEC  RF
        LDN  RF
        STR  R8
f_pk:   LDI  HIGH(SINS)         ; Lissajous: x at T, y at 2T + 64
        PHI  RF
        GLO  R6
        PLO  RF
        LDN  RF
        STR  R2
        LDI  HIGH(IMG)
        PHI  RC
        LDI  LOW(L0_+LSX)
        PLO  RC
        LDN  R2
        STR  RC
        GLO  R6
        SHL
        ADI  64
        PLO  RF
        LDN  RF
        STR  R2
        LDI  LOW(L0_+LSY)
        PLO  RC
        LDN  R2
        STR  RC
f_bars: LBR  f_bars2

        .page
f_bars2: ; ---- copper bars: wipe the hidden column from the sky, then 8 bars
        LDI  V_BARS
        PLO  R8
        LDN  R8
        LBZ  f_scr
        LDI  V_HALF
        PLO  R8
        LDN  R8
        ORI  $80
        STR  R2
        LDI  HIGH(BLT_SKY)
        PHI  RF
        LDI  LOW(BLT_SKY+5)
        PLO  RF
        LDN  R2
        STR  RF
        LDI  LOW(BLT_SKY)
        PLO  RF
        LDI  HIGH(blit)
        PHI  RC
        LDI  LOW(blit)
        PLO  RC
        SEP  RC
        LDI  128                ; two passes: bars going away (cos < 0), then near
        PHI  RA
        LDI  0
        PLO  RA
f_hk:   GLO  R6                 ; phase = 2T + 32k
        SHL
        STR  R2
        GLO  RA
        SHL
        SHL
        SHL
        SHL
        SHL
        ADD
        PLO  RF
        ADI  64
        ANI  128
        STR  R2
        GHI  RA
        XOR
        BNZ  f_hs
        LDI  HIGH(HBY)
        PHI  RF
        LDN  RF
        PLO  RD
        LDI  V_HALF
        PLO  R8
        LDN  R8
        ORI  $80
        PHI  RD
        GLO  RA
        PLO  RE
        SEP  RB
f_hs:   INC  RA
        GLO  RA
        XRI  8
        BNZ  f_hk
        GHI  RA
        BZ   f_scr
        LDI  0
        PHI  RA
        PLO  RA
        BR   f_hk
f_scr:  ; ---- the scroller
        LDI  V_SCROLL
        PLO  R8
        LDN  R8
        LBZ  f_zoom
        LDI  V_SCRX             ; two layer pixels (8 on screen) a frame
        PLO  R8
        LDN  R8
        ADI  2
        STR  R8
        STR  R2
        LDI  HIGH(IMG)
        PHI  RF
        LDI  LOW(L1_+LSX)
        PLO  RF
        LDN  R2
        STR  RF
        LDN  R2                 ; Q blinks with the characters
        ANI  4
        BZ   f_q0
        SEQ
        BR   f_q1
f_q0:   REQ
f_q1:   LDI  HIGH(BOUNCE)       ; bounce: SCROLL_Y = (|sin| + 88) & 127
        PHI  RC
        GLO  R6
        SHL
        PLO  RC
        LDN  RC
        ADI  88
        ANI  127
        STR  R2
        LDI  LOW(L1_+LSY)
        PLO  RF
        LDN  R2
        STR  RF
        LDI  V_SCRX             ; every 4th frame, a character just off the right
        PLO  R8
        LDN  R8
        ANI  7
        LBNZ f_zoom
        LDN  R8
        SHR
        SHR
        SHR
        ADI  20
        ANI  31
        SHL
        ADI  $C0
        STR  R2
        LDI  V_CB+1
        PLO  R8
        LDN  R2
        STR  R8
        LDI  V_TXLO
        PLO  R8
        LDA  R8
        PLO  RF
        LDN  R8
        PHI  RF
        LDA  RF
        BNZ  f_ch
        LDI  HIGH(scrolltext)
        PHI  RF
        LDI  LOW(scrolltext)
        PLO  RF
        LDA  RF
f_ch:   STR  R2
        LDI  V_TXLO
        PLO  R8
        GLO  RF
        STR  R8
        INC  R8
        GHI  RF
        STR  R8
        LDI  V_CB+6
        PLO  R8
        LDN  R2
        STR  R8
        LDI  V_COLOR
        PLO  R8
        LDN  R8
        ADI  1
        STR  R8
        XRI  8
        BNZ  f_c1
        LDI  1
        STR  R8
f_c1:   LDN  R8
        STR  R2
        LDI  V_CB+7
        PLO  R8
        LDN  R2
        STR  R8
        LDI  V_CB
        PLO  R8
        SEX  R8
        OUT  CTRL
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        SEX  R2
f_zoom: LBR  f_zoom2

        .page
f_zoom2: ; ---- end screen: the title zoom plan, ZPLAN[(frames >> 2) & 127]: a
        ; step (size and scale) of the title, or $FF for the credits page
        LDI  V_ZOOM
        PLO  R8
        LDN  R8
        LBZ  f_ship
        LDI  V_ZTLO             ; frames + 1
        PLO  R8
        LDN  R8
        ADI  1
        STR  R8
        INC  R8
        LDN  R8
        ADCI 0
        STR  R8
        ANI  1                  ; slot: bit 8 and bits 2-7
        SHL
        SHL
        SHL
        SHL
        SHL
        SHL
        STR  R2
        DEC  R8
        LDN  R8
        SHR
        SHR
        OR
        PLO  RF
        LDI  HIGH(ZPLAN)
        PHI  RF
        LDN  RF
        PLO  RA
        LDI  HIGH(L1_)
        PHI  RE
        LDI  LOW(L1_)
        PLO  RE
        LDI  16
        PLO  RD
        GLO  RA
        XRI  $FF
        BNZ  fz_t
        LDI  HIGH(LT_END)       ; the credits page
        PHI  RF
        LDI  LOW(LT_END)
        PLO  RF
        SEP  R0
        LBR  f_ship
fz_t:   LDI  HIGH(LT_TITLE)     ; the title: its template, then this step's SCALE,
        PHI  RF                 ; BASE (the map of its size) and centring scroll
        LDI  LOW(LT_TITLE)
        PLO  RF
        SEP  R0
        GLO  RA
        SHL
        SHL
        SHL
        PLO  RF
        LDI  HIGH(ZSTEP)
        PHI  RF
        LDI  LOW(L1_+LSCALE)
        PLO  RE
        LDI  4
        PLO  RD
        SEP  R0
        LDI  LOW(L1_+LSX)
        PLO  RE
        LDI  4
        PLO  RD
        SEP  R0
f_ship: ; ---- the ship: bob, fly left by V_SHV; stars scroll by V_STV
        LDI  V_SHIP
        PLO  R8
        LDN  R8
        LBZ  f_tv
        LDI  HIGH(IMG)
        PHI  RF
        LDI  V_SHV              ; ship x += speed (it flies left)
        PLO  R8
        LDN  R8
        STR  R2
        LDI  V_SHXLO
        PLO  R8
        LDN  R8
        ADD
        STR  R8
        PLO  RD
        INC  R8
        LDN  R8
        ADCI 0
        STR  R8
        PHI  RD
        LDI  LOW(L1_+LSX)
        PLO  RF
        GLO  RD
        STR  RF
        INC  RF
        GHI  RD
        STR  RF
        LDI  HIGH(BOB)
        PHI  RC
        GLO  R6
        SHL
        PLO  RC
        LDN  RC
        STR  R2
        LDI  LOW(L1_+LSY)
        PLO  RF
        LDN  R2
        STR  RF
        LDI  V_STV              ; stars x -= speed (they stream to the right)
        PLO  R8
        LDN  R8
        STR  R2
        LDI  V_STXLO
        PLO  R8
        LDN  R8
        SM
        STR  R8
        PLO  RD
        INC  R8
        LDN  R8
        SMBI 0
        STR  R8
        PHI  RD
        LDI  LOW(L0_+LSX)
        PLO  RF
        GLO  RD
        STR  RF
        INC  RF
        GHI  RD
        STR  RF
f_tv:   LBR  f_balls
f_tv2:  ; ---- window animation (TV off / on)
        LDI  V_TV
        PLO  R8
        LDN  R8
        BZ   f_ev
        SMI  1
        STR  R8
        LDI  V_TVLO
        PLO  R8
        LDA  R8
        PLO  RF
        LDN  R8
        PHI  RF
        LDI  HIGH(IMG)
        PHI  RE
        LDI  LOW(W_)
        PLO  RE
        LDI  8
        PLO  RD
        SEP  R0
        LDI  V_TVLO
        PLO  R8
        GLO  RF
        STR  R8
        INC  R8
        GHI  RF
        STR  R8
f_ev:   ; ---- timeline: entries of time (2), handler (2), data (2)
        LDA  R7
        STR  R2
        GLO  R6
        XOR
        BNZ  f_ne
        LDN  R7
        STR  R2
        GHI  R6
        XOR
        BNZ  f_ne
        INC  R7
        LDA  R7
        PHI  RA
        LDA  R7
        PLO  RA
        LDA  R7
        PHI  RF
        LDA  R7
        PLO  RF
        LDI  HIGH(tramp)
        PHI  R9
        LDI  LOW(tramp)
        PLO  R9
        SEP  R9                 ; continues at the handler, on R3
f_ne:   DEC  R7
        LBR  frame


; ======================================================================== vector balls
; A 4 x 4 x 4 lattice of 64 balls rotating on two axes, with perspective, all
; computed by the 1802 every pass. It takes several frames a pass: the CPU meter
; reads 99, and the display flips only when a picture is complete.
;  1. The rotation matrix from the angle sum identities (sa sb = (cos(a - b) -
;     cos(a + b)) / 2 and so on): table lookups and averages, no multiplies.
;  2. Each entry times -30, -10, 10, 30 (MUL10, MUL30 tables), laid out so the
;     inner loop reads x, y, z of one lattice value with three LDAs.
;  3. Three nested loops with partial sums: 3 lookups and 3 adds a ball.
;  4. Perspective from tables (PROJX, PROJY: 16 depth levels), and each ball is
;     linked into the list of its depth level.
;  5. Far levels first, each ball is a blitter copy that skips the sprite's 0
;     bytes, into the hidden one of two 320 x 240 4 bpp buffers, cleared by one
;     blitter fill; then the display flips with the next COMMIT.
        .page
f_balls:
        LDI  V_BALLS
        PLO  R8
        LDN  R8
        LBZ  f_tv2
        LDI  V_TV               ; not while the window opens or shuts
        PLO  R8
        LDN  R8
        LBNZ f_tv2
        LDI  HIGH(IMG)          ; the stars drift
        PHI  RF
        LDI  LOW(L0_+LSX)
        PLO  RF
        LDN  RF
        ADI  1
        STR  RF
        ; ---- angles
        LDI  V_ANGA
        PLO  R8
        LDN  R8
        ADI  3
        STR  R8
        INC  R8
        LDN  R8
        ADI  2
        STR  R8
        ; ---- the matrix, offset by 128: row-major into BMAT
        LDI  HIGH(SINO)
        PHI  RF
        LDI  HIGH(BMAT)
        PHI  RE
        LDI  LOW(BMAT)
        PLO  RE
        LDI  V_ANGA
        PLO  R8
        LDN  R8                 ; m00 = cos a
        ADI  64
        PLO  RF
        LDN  RF
        STR  RE
        INC  RE
        LDI  128                ; m01 = 0
        STR  RE
        INC  RE
        LDN  R8                 ; m02 = sin a
        PLO  RF
        LDN  RF
        STR  RE
        INC  RE
        LDI  V_ANGB
        PLO  R8
        LDN  R8
        STR  R2                 ; M(R2) = b
        LDI  V_ANGA
        PLO  R8
        LDN  R8
        ADD                     ; a + b
        PLO  RF
        LDN  RF
        PLO  RA                 ; RA.0 = sin(a + b)
        GLO  RF
        ADI  64
        PLO  RF
        LDN  RF
        PHI  RA                 ; RA.1 = cos(a + b)
        LDN  R8
        SM                      ; a - b
        PLO  RF
        LDN  RF
        PLO  RD                 ; RD.0 = sin(a - b)
        GLO  RF
        ADI  64
        PLO  RF
        LDN  RF
        PHI  RD                 ; RD.1 = cos(a - b)
        GHI  RA                 ; m10 = sin a sin b = (cos(a - b) - cos(a + b)) / 2
        XRI  $FF
        STR  R2
        GHI  RD
        ADD
        SHRC
        STR  RE
        INC  RE
        LDI  V_ANGB             ; m11 = cos b
        PLO  R8
        LDN  R8
        ADI  64
        PLO  RF
        LDN  RF
        STR  RE
        INC  RE
        GLO  RD                 ; m12 = -cos a sin b = -(sin(a + b) - sin(a - b)) / 2
        XRI  $FF
        STR  R2
        GLO  RA
        ADD
        SHRC
        XRI  $FF
        STR  RE
        INC  RE
        GLO  RD                 ; m20 = -sin a cos b = -(sin(a + b) + sin(a - b)) / 2
        STR  R2
        GLO  RA
        ADD
        SHRC
        XRI  $FF
        STR  RE
        INC  RE
        LDN  R8                 ; m21 = sin b
        PLO  RF
        LDN  RF
        STR  RE
        INC  RE
        GHI  RD                 ; m22 = cos a cos b = (cos(a - b) + cos(a + b)) / 2
        STR  R2
        GHI  RA
        ADD
        SHRC
        STR  RE
        LBR  fb_pr
        .page
fb_pr:
        ; ---- products: entry e (r, c) times -30, -10, 10, 30 at BTT + 12c + r, step 3
        LDI  LOW(BMAT)
        PLO  RE
        LDI  HIGH(BSTART)
        PHI  R9
        LDI  LOW(BSTART)
        PLO  R9
        LDI  HIGH(BTT)
        PHI  RF
fb_tt:  LDA  R9
        PLO  RF
        LDA  RE
        PLO  RD
        LDI  HIGH(MUL30)
        PHI  RD
        LDN  RD
        PHI  RA                 ; 30 m
        LDI  HIGH(MUL10)
        PHI  RD
        LDN  RD
        PLO  RA                 ; 10 m
        GHI  RA
        SDI  0
        STR  RF
        INC  RF
        INC  RF
        INC  RF
        GLO  RA
        SDI  0
        STR  RF
        INC  RF
        INC  RF
        INC  RF
        GLO  RA
        STR  RF
        INC  RF
        INC  RF
        INC  RF
        GHI  RA
        STR  RF
        GLO  RE
        XRI  LOW(BMAT+9)
        BNZ  fb_tt
        LBR  fb_lat

        .page
fb_lat: ; ---- the lattice: k (RF), j (RD), i (RE); RA.0 = ball 16k + 4j + i
        LDI  HIGH(BHEAD)
        PHI  RE
        LDI  LOW(BHEAD)
        PLO  RE
fb_hc:  LDI  $FF
        STR  RE
        INC  RE
        GLO  RE
        XRI  LOW(BHEAD+16)
        BNZ  fb_hc
        LDI  HIGH(BTT)
        PHI  RF
        PHI  RD
        PHI  RE
        LDI  LOW(BTT+24)
        PLO  RF
        LDI  0
        PLO  RA
fb_k:   LDI  V_PX2              ; column 2 (z of the lattice) for this k
        PLO  R8
        LDA  RF
        STR  R8
        INC  R8
        LDA  RF
        STR  R8
        INC  R8
        LDA  RF
        STR  R8
        LDI  LOW(BTT+12)
        PLO  RD
fb_j:   SEP  R1                 ; (count frames)
        LDI  V_PX2              ; + column 1 for this j
        PLO  R8
        SEX  R8
        LDI  HIGH(VARS)
        PHI  R9
        LDI  V_PX1
        PLO  R9
        LDA  RD
        ADD
        STR  R9
        INC  R9
        IRX
        LDA  RD
        ADD
        STR  R9
        INC  R9
        IRX
        LDA  RD
        ADD
        STR  R9
        LDI  LOW(BTT)
        PLO  RE
fb_i:   LDI  V_PX1              ; + column 0 for this i: X, Y, Z
        PLO  R8
        LDA  RE
        ADD
        PLO  RC                 ; X
        IRX
        LDA  RE
        ADD
        PHI  RC                 ; Y
        IRX
        LDA  RE
        ADD                     ; Z
        SEX  R2
        ADI  64                 ; depth level zq = (Z + 64) / 8
        SHR
        SHR
        SHR
        ANI  15                 ; (a guard: it is 1-14)
        STR  R2
        ADI  HIGH(PROJX)        ; byte column
        PHI  R9
        GLO  RC
        PLO  R9
        LDN  R9
        PLO  RC
        LDN  R2                 ; row
        ADI  HIGH(PROJY)
        PHI  R9
        GHI  RC
        PLO  R9
        LDN  R9
        PHI  RC
        LDI  HIGH(BSX)          ; store column and row
        PHI  R9
        GLO  RA
        PLO  R9
        GLO  RC
        STR  R9
        GLO  RA
        ADI  LOW(BSY)
        PLO  R9
        GHI  RC
        STR  R9
        LDN  R2                 ; link into the list of its level
        ADI  LOW(BHEAD)
        PLO  RC
        LDI  HIGH(BHEAD)
        PHI  RC
        LDN  RC
        STR  R2
        GLO  RA
        STR  RC
        GLO  RA
        ADI  LOW(BNEXT)
        PLO  R9
        LDN  R2
        STR  R9
        SEX  R8
        INC  RA
        GLO  RA
        ANI  3
        BNZ  fb_i
        SEX  R2
        GLO  RA
        ANI  15
        BNZ  fb_j
        GLO  RA
        XRI  64
        BNZ  fb_k
        LBR  fb_draw

        .page
fb_draw: ; ---- the hidden buffer: A = 018000 (V_HALF 0 shows A), B = 02E000
        LDI  0                  ; the last flip must have happened before the other
        PLO  RE                 ; buffer is cleared (STATUS.COMMIT); by now it
        PHI  RE                 ; nearly always has. Waiting is counted as idle.
fb_cw:  SEP  R1
        INP  CTRL
        ANI  $08
        BZ   fb_cd
        INC  RE
        BR   fb_cw
fb_cd:  LDI  V_IDLO
        PLO  R8
        GLO  RE
        STR  R8
        INC  R8
        GHI  RE
        STR  R8
        LDI  V_HALF
        PLO  R8
        LDN  R8
        BZ   fb_bb
        LDI  $80                ; draw into A
        PHI  RA
        LDI  $01
        BR   fb_s
fb_bb:  LDI  $E0                ; draw into B
        PHI  RA
        LDI  $02
fb_s:   PLO  RA                 ; RA: mid, hi of the target
        LDI  HIGH(BLT_BCLR)
        PHI  RF
        LDI  LOW(BLT_BCLR+5)
        PLO  RF
        GHI  RA
        STR  RF
        INC  RF
        GLO  RA
        STR  RF
        LDI  HIGH(bmid)         ; patch the drawing loop's ADCIs
        PHI  RF
        LDI  LOW(bmid+1)
        PLO  RF
        GHI  RA
        STR  RF
        LDI  LOW(bhi+1)
        PLO  RF
        GLO  RA
        STR  RF
        LDI  HIGH(BLT_BCLR)     ; clear it (the blitter works while the 1802 goes on)
        PHI  RF
        LDI  LOW(BLT_BCLR)
        PLO  RF
        LDI  HIGH(blit)
        PHI  RC
        LDI  LOW(blit)
        PLO  RC
        SEP  RC
        LBR  fb_dr
        .page
fb_dr:  ; ---- draw: depth levels 15 (far) to 0, each list in turn
        LDI  V_ZQ
        PLO  R8
        LDI  15
        STR  R8
fb_z:   LDI  V_ZQ
        PLO  R8
        LDN  R8
        PLO  R9                 ; this level's template
        LDI  HIGH(BALLSIZE)
        PHI  R9
        GLO  R9
        ADI  LOW(BALLSIZE)
        PLO  R9
        LDN  R9
        ADI  LOW(BALLTPL)
        STR  R2
        LDI  V_TPL
        PLO  R8
        LDN  R2
        STR  R8
        LDI  V_ZQ               ; first ball
        PLO  R8
        LDN  R8
        ADI  LOW(BHEAD)
        PLO  R9
        LDI  HIGH(BHEAD)
        PHI  R9
        LDN  R9
        PLO  RA
fb_b1:  SEP  R1                 ; (count frames)
        GLO  RA
        XRI  $FF
        BZ   fb_zn
        LDI  HIGH(BALLTPL)      ; RF: the template, RD: its DST bytes
        PHI  RF
        PHI  RD
        LDI  V_TPL
        PLO  R8
        LDN  R8
        PLO  RF
        ADI  4
        PLO  RD
        LDI  HIGH(BSX)
        PHI  R9
        GLO  RA
        ADI  LOW(BSY)
        PLO  R9
        LDN  R9                 ; row
        PLO  RE
        LDI  HIGH(R160LO)
        PHI  RE
        LDN  RE
        STR  R2
        GLO  RA
        PLO  R9
        LDN  R9                 ; column
        ADD                     ; + row x 160, low byte
        STR  RD
        INC  RD
        LDI  HIGH(R160HI)
        PHI  RE
        LDN  RE
bmid:   ADCI 0                  ; + the buffer's address bits 8-15 (patched)
        STR  RD
        INC  RD
bhi:    LDI  0                  ; bits 16-23 (patched), + carry
        ADCI 0
        STR  RD
        LDI  HIGH(blit)
        PHI  RC
        LDI  LOW(blit)
        PLO  RC
        SEP  RC
        LDI  HIGH(BNEXT)        ; next ball at this level
        PHI  R9
        GLO  RA
        ADI  LOW(BNEXT)
        PLO  R9
        LDN  R9
        PLO  RA
        BR   fb_b1
fb_zn:  LDI  V_ZQ
        PLO  R8
        LDN  R8
        SMI  1
        STR  R8
        BDF  fb_z
        ; ---- done: show it from the next COMMIT
        LDI  V_HALF
        PLO  R8
        LDN  R8
        XRI  1
        STR  R8
        LDI  HIGH(IMG)
        PHI  RF
        LDI  LOW(L1_+LBASE+1)
        PLO  RF
        LDI  HIGH(bmid)
        PHI  RE
        LDI  LOW(bmid+1)
        PLO  RE
        LDN  RE
        STR  RF
        INC  RF
        LDI  LOW(bhi+1)
        PLO  RE
        LDN  RE
        STR  RF
        LBR  fb_met

; ---- this pass's CPU load to the hex display: busy = 100 - idle / frames.
; An idle loop is 28 machine cycles; METER takes 16-cycle units of one frame,
; so the index is idle x 7/4 / frames.
        .page
fb_met: LDI  V_NF
        PLO  R8
        LDN  R8
        BNZ  fm1
        LDI  1
fm1:    PHI  RA                 ; RA.1 = frames (at least 1)
        LDI  0
        STR  R8                 ; next pass counts afresh
        LDI  V_IDLO             ; RE = idle loops
        PLO  R8
        LDA  R8
        PLO  RE
        LDN  R8
        PHI  RE
        GHI  RE                 ; RD = RE / 2
        SHR
        PHI  RD
        GLO  RE
        SHRC
        PLO  RD
        GHI  RD                 ; RC = RE / 4
        SHR
        PHI  RC
        GLO  RD
        SHRC
        PLO  RC
        GLO  RD                 ; RE = RE + RE / 2 + RE / 4
        STR  R2
        GLO  RE
        ADD
        PLO  RE
        GHI  RD
        STR  R2
        GHI  RE
        ADC
        PHI  RE
        GLO  RC
        STR  R2
        GLO  RE
        ADD
        PLO  RE
        GHI  RC
        STR  R2
        GHI  RE
        ADC
        PHI  RE
        LDI  0                  ; RA.0 = RE / frames (stops at 255)
        PLO  RA
        GHI  RA
        STR  R2
fm2:    GLO  RE
        SM
        PLO  RD
        GHI  RE
        SMBI 0
        BNF  fm3                ; RE < frames: done
        PHI  RE
        GLO  RD
        PLO  RE
        INC  RA
        GLO  RA
        XRI  255
        BNZ  fm2
fm3:    GLO  RA
        PLO  RC
        LDI  HIGH(METER)
        PHI  RC
        LDN  RC
        STR  R2
        OUT  HEX
        DEC  R2
        LBR  f_tv2
BSTART: .db LOW(BTT)+0, LOW(BTT)+12, LOW(BTT)+24, LOW(BTT)+1, LOW(BTT)+13, LOW(BTT)+25
        .db LOW(BTT)+2, LOW(BTT)+14, LOW(BTT)+26      ; BTT start of each matrix entry

; ======================================================================== events
; Each runs on R3 with RF -> its data and ends with LBR frame.

; poke: RF -> address hi, lo, value ...; hi 0 ends.
ev_poke:
        LDA  RF
        LBZ  frame
        PHI  RD
        LDA  RF
        PLO  RD
        LDA  RF
        STR  RD
        BR   ev_poke

; layers: RF -> L0 template, L1 template (2 bytes each, 0 = keep).
        .page
layers: LDA  RF                 ; (runs on RA: copies inline, as R0's copy returns to R3)
        PHI  RC
        LDA  RF
        PLO  RC
        GHI  RC
        BZ   lay1
        LDI  HIGH(L0_)
        PHI  RD
        LDI  LOW(L0_)
        PLO  RD
        LDI  16
        PLO  RE
lc0:    LDA  RC
        STR  RD
        INC  RD
        DEC  RE
        GLO  RE
        BNZ  lc0
lay1:   LDA  RF
        PHI  RC
        LDA  RF
        PLO  RC
        GHI  RC
        BZ   lay2
        LDI  HIGH(L1_)
        PHI  RD
        LDI  LOW(L1_)
        PLO  RD
        LDI  16
        PLO  RE
lc1:    LDA  RC
        STR  RD
        INC  RD
        DEC  RE
        GLO  RE
        BNZ  lc1
lay2:   SEP  R3                 ; (called as SEP RA, RA = layers)

ev_tvoff:
        LDI  HIGH(TVOFF)
        PHI  RD
        LDI  LOW(TVOFF)
        PLO  RD
        LBR  tvgo
ev_tvon:
        LDI  HIGH(TVON)
        PHI  RD
        LDI  LOW(TVON)
        PLO  RD
tvgo:   LDI  V_TVLO
        PLO  R8
        GLO  RD
        STR  R8
        INC  R8
        GHI  RD
        STR  R8
        LDI  V_TV
        PLO  R8
        LDI  TVN
        STR  R8
        LBR  frame

; ---- the Pixie screen: captions on L0, the 64 x 32 1 bpp ship at x8 on L1
ev_pixie:
        LDI  V_PLASMA           ; effects off
        PLO  R8
        LDI  0
        STR  R8
        INC  R8
        STR  R8
        INC  R8
        STR  R8
        INC  R8
        STR  R8
        INC  R8
        STR  R8
        INC  R8
        STR  R8
        INC  R8
        STR  R8
        REQ
        LDI  $20                ; entries 0-15 as at power-on (a loop finds
        STR  R2                 ; the plasma's there), ship and stars 16-35
        OUT  CTRL
        DEC  R2
        LDI  0
        STR  R2
        OUT  DATA
        DEC  R2
        LDI  HIGH(SHIPPAL)
        PHI  RF
        LDI  LOW(SHIPPAL)
        PLO  RF
        SEX  RF
        LDI  HIGH(STREND-108)
        PHI  R9
        LDI  LOW(STREND-108)
        PLO  R9
        SEP  R9
        SEX  R2
        LDI  HIGH(BLT_CAP)
        PHI  RF
        LDI  LOW(BLT_CAP)
        PLO  RF
        LDI  HIGH(blit)
        PHI  RC
        LDI  LOW(blit)
        PLO  RC
        SEP  RC
        LDI  HIGH(BLT_CANV)     ; the canvas (the vector balls drew there), then
        PHI  RF                 ; the colour ship again (staging keeps it)
        LDI  LOW(BLT_CANV)
        PLO  RF
        LDI  HIGH(blit)
        PHI  RC
        LDI  LOW(blit)
        PLO  RC
        SEP  RC
        LDI  HIGH(BLT_SHIP4)
        PHI  RF
        LDI  LOW(BLT_SHIP4)
        PLO  RF
        LDI  HIGH(blit)
        PHI  RC
        LDI  LOW(blit)
        PLO  RC
        SEP  RC
        LDI  HIGH(cap1)
        PHI  RF
        LDI  LOW(cap1)
        PLO  RF
        LDI  $28
        PHI  RE
        LDI  HIGH(wtext)
        PHI  RA
        LDI  LOW(wtext)
        PLO  RA
        SEP  RA
        LDI  HIGH(lay_pixie)
        PHI  RF
        LDI  LOW(lay_pixie)
        PLO  RF
        LDI  HIGH(layers)
        PHI  RA
        LDI  LOW(layers)
        PLO  RA
        SEP  RA
        LDI  HIGH(WINFULL)      ; window full, black backdrop
        PHI  RF
        LDI  LOW(WINFULL)
        PLO  RF
        LDI  HIGH(W_)
        PHI  RE
        LDI  LOW(W_)
        PLO  RE
        LDI  8
        PLO  RD
        SEP  R0
        LDI  HIGH(bdblack)
        PHI  RF
        LDI  LOW(bdblack)
        PLO  RF
        SEP  R4
        LBR  ev_tvon
bdblack: .db 1, $0E, 0, 0
lay_pixie: .db HIGH(LT_CAP), LOW(LT_CAP), HIGH(LT_CHUNK), LOW(LT_CHUNK)

; ---- now: the same ship at 4 bpp, x4, same size and place
        .page
ev_hires:
        LDI  HIGH(cap2)
        PHI  RF
        LDI  LOW(cap2)
        PLO  RF
        LDI  $28
        PHI  RE
        LDI  HIGH(wtext)
        PHI  RA
        LDI  LOW(wtext)
        PLO  RA
        SEP  RA
        LDI  HIGH(lay_hires)
        PHI  RF
        LDI  LOW(lay_hires)
        PLO  RF
        LDI  HIGH(layers)
        PHI  RA
        LDI  LOW(layers)
        PLO  RA
        SEP  RA
        LBR  frame
lay_hires: .db 0, 0, HIGH(LT_SHIP), LOW(LT_SHIP)

; ---- into space: stars on L0, the ship at x2, centred
ev_space:
        LDI  HIGH(BLT_TITLE)    ; leave "COSMAC" and "ELF" behind
        PHI  RF
        LDI  LOW(BLT_TITLE)
        PLO  RF
        LDI  HIGH(blit)
        PHI  RC
        LDI  LOW(blit)
        PLO  RC
        SEP  RC
        LDI  HIGH(BLT_ELF)
        PHI  RF
        LDI  LOW(BLT_ELF)
        PLO  RF
        LDI  HIGH(blit)
        PHI  RC
        LDI  LOW(blit)
        PLO  RC
        SEP  RC
        LDI  HIGH(lay_space)
        PHI  RF
        LDI  LOW(lay_space)
        PLO  RF
        LDI  HIGH(layers)
        PHI  RA
        LDI  LOW(layers)
        PLO  RA
        SEP  RA
        LDI  V_SHXLO
        PLO  R8
        LDI  LOW(512)
        STR  R8
        INC  R8
        LDI  HIGH(512)
        STR  R8
        INC  R8
        LDI  0                  ; ship speed
        STR  R8
        INC  R8
        STR  R8                 ; star x
        INC  R8
        STR  R8
        INC  R8
        LDI  1                  ; star speed
        STR  R8
        LDI  V_SHIP
        PLO  R8
        LDI  1
        STR  R8
        LBR  frame
lay_space: .db HIGH(LT_STARS), LOW(LT_STARS), HIGH(LT_SHIPX2), LOW(LT_SHIPX2)

; ---- the plasma and the scroller
ev_plasma:
        LDI  HIGH(WINFULL)
        PHI  RF
        LDI  LOW(WINFULL)
        PLO  RF
        LDI  HIGH(W_)
        PHI  RE
        LDI  LOW(W_)
        PLO  RE
        LDI  8
        PLO  RD
        SEP  R0
        LDI  HIGH(bdblack)
        PHI  RF
        LDI  LOW(bdblack)
        PLO  RF
        SEP  R4
        LDI  V_SHIP
        PLO  R8
        LDI  0
        STR  R8
        LDI  HIGH(BLT_SCR)
        PHI  RF
        LDI  LOW(BLT_SCR)
        PLO  RF
        LDI  HIGH(blit)
        PHI  RC
        LDI  LOW(blit)
        PLO  RC
        SEP  RC
        LDI  HIGH(lay_plasma)
        PHI  RF
        LDI  LOW(lay_plasma)
        PLO  RF
        LDI  HIGH(layers)
        PHI  RA
        LDI  LOW(layers)
        PLO  RA
        SEP  RA
        LDI  V_SCRX
        PLO  R8
        LDI  0
        STR  R8
        INC  R8
        LDI  LOW(scrolltext)
        STR  R8
        INC  R8
        LDI  HIGH(scrolltext)
        STR  R8
        INC  R8
        LDI  0
        STR  R8                 ; colour
        LDI  V_SCROLL
        PLO  R8
        LDI  1
        STR  R8
        INC  R8
        STR  R8                 ; V_RAIN
plason: LDI  V_PBLO
        PLO  R8
        LDI  LOW(PALPL)
        STR  R8
        INC  R8
        LDI  HIGH(PALPL)
        STR  R8
        LDI  V_PALLO
        PLO  R8
        LDI  LOW(PALPL)
        STR  R8
        INC  R8
        LDI  HIGH(PALPL)
        STR  R8
        INC  R8
        LDI  120
        STR  R8
        INC  R8
        LDI  1
        STR  R8                 ; V_PLASMA
        LBR  frame
lay_plasma: .db HIGH(LT_PLASMA), LOW(LT_PLASMA), HIGH(LT_SCROLL), LOW(LT_SCROLL)

; ---- copper bars over the 3-D floor
        .page
ev_floor:
        LDI  HIGH(RT_FLOOR)     ; the floor palette, made here: 32 depth rows of
        PHI  RE                 ; 8 (two frames' worth), checker = bit 2 ^ bit 6
        LDI  LOW(RT_FLOOR)
        PLO  RE
        LDI  0
        PLO  RA
efp:    GLO  RA
        SHR
        SHR
        STR  R2
        GLO  RA
        SHR
        SHR
        SHR
        SHR
        SHR
        SHR
        XOR
        ANI  1
        BZ   efp0
        LDI  3
efp0:   ADI  LOW(FPCOL)
        PLO  RF
        LDI  HIGH(FPCOL)
        PHI  RF
        LDA  RF
        STR  RE
        INC  RE
        LDA  RF
        STR  RE
        INC  RE
        LDN  RF
        STR  RE
        INC  RE
        INC  RA
        GLO  RA
        BNZ  efp
        LDI  V_PLASMA
        PLO  R8
        LDI  0
        STR  R8
        INC  R8
        STR  R8                 ; V_SCROLL
        REQ
        LDI  $20                ; sky, bars and haze: entries 8-124
        STR  R2
        OUT  CTRL
        DEC  R2
        LDI  8
        STR  R2
        OUT  DATA
        DEC  R2
        LDI  HIGH(COPPAL)
        PHI  RF
        LDI  LOW(COPPAL)
        PLO  RF
        SEX  RF
        LDI  HIGH(STREND-351)
        PHI  R9
        LDI  LOW(STREND-351)
        PLO  R9
        SEP  R9
        LDI  HIGH(SKYHDR)       ; the sky column to 008200
        PHI  RF
        LDI  LOW(SKYHDR)
        PLO  RF
        OUT  CTRL
        LDI  HIGH(STREND-245)
        PHI  R9
        LDI  LOW(STREND-245)
        PLO  R9
        SEP  R9
        SEX  R2
        LDI  HIGH(lay_floor)
        PHI  RF
        LDI  LOW(lay_floor)
        PLO  RF
        LDI  HIGH(layers)
        PHI  RA
        LDI  LOW(layers)
        PLO  RA
        SEP  RA
        LDI  V_FLLO
        PLO  R8
        LDI  LOW(RT_FLOOR)
        STR  R8
        INC  R8
        LDI  HIGH(RT_FLOOR)
        STR  R8
        INC  R8
        LDI  16
        STR  R8
        LDI  V_BARS
        PLO  R8
        LDI  1
        STR  R8
        INC  R8
        STR  R8                 ; V_FLOOR
        LBR  ev_tvon
lay_floor: .db HIGH(LT_COL), LOW(LT_COL), HIGH(LT_FLOOR), LOW(LT_FLOOR)


; ---- vector balls over the starfield
        .page
ev_balls:
        LDI  V_BARS
        PLO  R8
        LDI  0
        STR  R8
        INC  R8
        STR  R8                 ; V_FLOOR
        LDI  $20                ; star colours, entries 32-35
        STR  R2
        OUT  CTRL
        DEC  R2
        LDI  32
        STR  R2
        OUT  DATA
        DEC  R2
        LDI  HIGH(SHIPPAL+96)
        PHI  RF
        LDI  LOW(SHIPPAL+96)
        PLO  RF
        SEX  RF
        LDI  HIGH(STREND-12)
        PHI  R9
        LDI  LOW(STREND-12)
        PLO  R9
        SEP  R9
        SEX  R2
        LDI  $20                ; ball shades, entries 41-4F
        STR  R2
        OUT  CTRL
        DEC  R2
        LDI  $41
        STR  R2
        OUT  DATA
        DEC  R2
        LDI  HIGH(BALLPAL)
        PHI  RF
        LDI  LOW(BALLPAL)
        PLO  RF
        SEX  RF
        LDI  HIGH(STREND-45)
        PHI  R9
        LDI  LOW(STREND-45)
        PLO  R9
        SEP  R9
        LDI  HIGH(BALLHDR)      ; the four ball sprites to 038000
        PHI  RF
        LDI  LOW(BALLHDR)
        PLO  RF
        OUT  CTRL
        LDI  HIGH(STREND-5-BALLSPR_N)
        PHI  R9
        LDI  LOW(STREND-5-BALLSPR_N)
        PLO  R9
        SEP  R9
        SEX  R2
        LDI  HIGH(BLT_BA)       ; clear both buffers
        PHI  RF
        LDI  LOW(BLT_BA)
        PLO  RF
        LDI  HIGH(blit)
        PHI  RC
        LDI  LOW(blit)
        PLO  RC
        SEP  RC
        LDI  HIGH(BLT_BB)
        PHI  RF
        LDI  LOW(BLT_BB)
        PLO  RF
        LDI  HIGH(blit)
        PHI  RC
        LDI  LOW(blit)
        PLO  RC
        SEP  RC
        LDI  HIGH(lay_balls)
        PHI  RF
        LDI  LOW(lay_balls)
        PLO  RF
        LDI  HIGH(layers)
        PHI  RA
        LDI  LOW(layers)
        PLO  RA
        SEP  RA
        LDI  V_HALF             ; A shows; the first pass draws into B
        PLO  R8
        LDI  0
        STR  R8
        LDI  V_BALLS
        PLO  R8
        LDI  1
        STR  R8
        LBR  ev_tvon
lay_balls: .db HIGH(LT_STARS), LOW(LT_STARS), HIGH(LT_BALLS), LOW(LT_BALLS)

; ---- the end: plasma behind a zooming text screen
ev_end: LDI  V_BALLS
        PLO  R8
        LDI  0
        STR  R8
        LDI  HIGH(ZMAPS)        ; the title's 8 tile maps: clear each ...
        PHI  RD
        LDI  LOW(ZMAPS)
        PLO  RD
ezc:    LDI  HIGH(BLT_ZM)
        PHI  RF
        LDI  LOW(BLT_ZM+4)
        PLO  RF
        LDA  RD
        STR  RF
        INC  RF
        LDA  RD
        STR  RF
        INC  RF
        LDA  RD
        STR  RF
        LDI  LOW(BLT_ZM)
        PLO  RF
        LDI  HIGH(blit)
        PHI  RC
        LDI  LOW(blit)
        PLO  RC
        SEP  RC
        GLO  RD
        XRI  LOW(ZMAPS+24)
        BNZ  ezc
        LDI  HIGH(ZMAP)         ; ... then its rows of title tiles: count, ADDR0,
        PHI  RF                 ; first tile
        LDI  LOW(ZMAP)
        PLO  RF
ezr:    LDA  RF
        LBZ  ezd
        PLO  RE
        LDI  $10
        STR  R2
        OUT  CTRL
        DEC  R2
        SEX  RF
        OUT  DATA
        OUT  DATA
        OUT  DATA
        SEX  R2
        LDI  1
        STR  R2
        OUT  DATA
        DEC  R2
        LDI  0
        STR  R2
        OUT  DATA
        DEC  R2
        LDA  RF
        PLO  RC
        LDA  RF
        PHI  RC
ezt:    GLO  RC
        STR  R2
        OUT  DATA
        DEC  R2
        GHI  RC
        STR  R2
        OUT  DATA
        DEC  R2
        INC  RC
        DEC  RE
        GLO  RE
        BNZ  ezt
        BR   ezr
ezd:
        LDI  HIGH(BLT_END)
        PHI  RF
        LDI  LOW(BLT_END)
        PLO  RF
        LDI  HIGH(blit)
        PHI  RC
        LDI  LOW(blit)
        PLO  RC
        SEP  RC
        LDI  HIGH(credits)
        PHI  RF
        LDI  LOW(credits)
        PLO  RF
        LDI  $60
        PHI  RE
        LDI  HIGH(wtext)
        PHI  RA
        LDI  LOW(wtext)
        PLO  RA
        SEP  RA
        LDI  HIGH(lay_end)
        PHI  RF
        LDI  LOW(lay_end)
        PLO  RF
        LDI  HIGH(layers)
        PHI  RA
        LDI  LOW(layers)
        PLO  RA
        SEP  RA
        LDI  V_ZOOM
        PLO  R8
        LDI  1
        STR  R8
        LDI  V_RAIN             ; fixed text colours in entries 1-7
        PLO  R8
        LDI  0
        STR  R8
        LDI  V_ZTLO
        PLO  R8
        LDI  0
        STR  R8
        INC  R8
        STR  R8
        LDI  $20
        STR  R2
        OUT  CTRL
        DEC  R2
        LDI  1
        STR  R2
        OUT  DATA
        DEC  R2
        LDI  HIGH(ENDPAL)
        PHI  RF
        LDI  LOW(ENDPAL)
        PLO  RF
        SEX  RF
        LDI  HIGH(STREND-21)
        PHI  R9
        LDI  LOW(STREND-21)
        PLO  R9
        SEP  R9
        SEX  R2
        LBR  endon
lay_end: .db HIGH(LT_PLASMA), LOW(LT_PLASMA), HIGH(LT_END), LOW(LT_END)
endon:  LDI  HIGH(PALPL)         ; the plasma again, dimmed so the text reads: made
        PHI  RF                 ; here, x 5/16, into RAM the boot no longer needs
        LDI  LOW(PALPL)
        PLO  RF
        LDI  HIGH(RT_PALDK)
        PHI  RE
        LDI  LOW(RT_PALDK)
        PLO  RE
        LDI  HIGH(720)
        PHI  RD
        LDI  LOW(720)
        PLO  RD
edk:    LDA  RF
        SHR
        SHR
        STR  R2
        SHR
        SHR
        ADD
        STR  RE
        INC  RE
        DEC  RD
        GLO  RD
        BNZ  edk
        GHI  RD
        BNZ  edk
        LDI  V_PBLO
        PLO  R8
        LDI  LOW(RT_PALDK)
        STR  R8
        INC  R8
        LDI  HIGH(RT_PALDK)
        STR  R8
        LDI  V_PALLO
        PLO  R8
        LDI  LOW(RT_PALDK)
        STR  R8
        INC  R8
        LDI  HIGH(RT_PALDK)
        STR  R8
        INC  R8
        LDI  120
        STR  R8
        INC  R8
        LDI  1
        STR  R8                 ; V_PLASMA
        LBR  ev_tvon

; ---- warp flash: white backdrop, window shut
ev_flash:
        GHI  RF                 ; keep the poke list
        PHI  RD
        GLO  RF
        PLO  RD
        LDI  HIGH(bdwhite)
        PHI  RF
        LDI  LOW(bdwhite)
        PLO  RF
        SEP  R4
        GHI  RD
        PHI  RF
        GLO  RD
        PLO  RF
        LBR  ev_poke
bdwhite: .db 1, $0E, 27, 0      ; entry 16 + 11: white

; ---- back to the Pixie screen
ev_loop:
        LDI  V_ZOOM
        PLO  R8
        LDI  0
        STR  R8
        LDI  HIGH(T_PIXIE)
        PHI  R6
        LDI  LOW(T_PIXIE)
        PLO  R6
        LDI  HIGH(tl_pixie+6)
        PHI  R7
        LDI  LOW(tl_pixie+6)
        PLO  R7
        LBR  ev_pixie

; BALLSONLY: the balls again, without the rest of the show
ev_bloop:
        LDI  HIGH(TVN)
        PHI  R6
        LDI  LOW(TVN)
        PLO  R6
        LDI  HIGH(tl_balls+12)
        PHI  R7
        LDI  LOW(tl_balls+12)
        PLO  R7
        LBR  ev_balls

; ======================================================================== data
        .page
; Layer templates: TYPE, SCALE, BASE (3), PATTERN (2), STRIDE (2), SCROLL_X (2),
; SCROLL_Y (2), PAL_OFFSET, ROWS (2). Text PATTERNs are patched at start.
LT_OFF:    .db 0,   0,   0,0,0,     0,0,     0,0,    0,0,     0,0,   0,  0,0
LT_TEXT:   .db $12, 0,   0,0,0,     0,0,     160,0,  0,0,     0,0,   0,  30,0
LT_CAP:    .db $12, 0,   0,$28,0,   0,0,     160,0,  0,0,     0,0,   16, 30,0
LT_CHUNK:  .db $21, $33, 0,$40,0,   0,0,     10,0,   0,0,     0,0,   14, 60,0
LT_SHIP:   .db $29, $22, 0,$80,1,   0,0,     0,1,    80,0,    60,0,  16, 240,0
LT_SHIPX2: .db $29, $11, 0,$80,1,   0,0,     0,1,    0,2,     0,0,   16, 240,0
LT_STARS:  .db $05, $11, 0,$80,2,   0,0,     64,0,   0,0,     0,0,   32, 0,1
LT_PLASMA: .db $0D, $22, 0,0,1,     0,0,     128,0,  0,0,     0,0,   0,  128,0
LT_SCROLL: .db $22, $22, 0,$44,0,   0,0,     64,0,   0,0,     0,0,   0,  16,0
LT_COL:    .db $0D, $10, 0,$80,0,   0,0,     1,0,    0,0,     0,0,   0,  240,0
LT_FLOOR:  .db $2D, $22, 0,$A0,0,   0,0,     160,0,  0,0,     0,0,   0,  120,0
LT_END:    .db $32, 0,   0,$60,0,   0,0,     160,0,  0,0,     0,0,   0,  30,0
LT_TITLE:  .db $23, 0,   0,0,0,     $90,$03, 160,0,  0,0,     0,0,   1,  60,0
LT_BALLS:  .db $29, $11, 0,$80,1,   0,0,     160,0,  0,0,     0,0,   $40, 240,0
WINFULL:   .db 0,0, 0,0, LOW(640),HIGH(640), LOW(480),HIGH(480)

        .page
; Blits: $60, SRC (3), DST (3), W (2), H (2), SSTRIDE (2), DSTRIDE (2), VALUE, OP
BLT_CAP:   .db $60, 0,0,0,       0,$28,0,     LOW(4800),HIGH(4800), 1,0, 0,0, 0,0, 0, 0
BLT_CHK:   .db $60, 0,0,0,       0,$40,0,     LOW(600),HIGH(600),   1,0, 0,0, 0,0, 0, 0
BLT_SCR:   .db $60, 0,0,0,       0,$44,0,     0,4,                  1,0, 0,0, 0,0, 0, 0
BLT_END:   .db $60, 0,0,0,       0,$60,0,     LOW(4800),HIGH(4800), 1,0, 0,0, 0,0, 0, 0
BLT_FLOOR: .db $60, 0,0,0,       0,$A0,0,     LOW(19200),HIGH(19200), 1,0, 0,0, 0,0, 0, 0
BLT_CANV:  .db $60, 0,0,0,       0,$80,1,     0,$F0,                1,0, 0,0, 0,0, 0, 0
BLT_STARS: .db $60, 0,0,0,       0,$80,2,     0,$40,                1,0, 0,0, 0,0, 0, 0
BLT_SHIP4: .db $60, 0,$C0,2,     $30,$D8,1,   64,0,                 64,0, 64,0, 0,1, 0, 1
BLT_SHIP1: .db $60, 0,$D0,2,     $8D,$40,0,   8,0,                  32,0, 8,0, 10,0, 0, 1
BLT_TITLE: .db $60, 0,0,0,       $30,$E8,1,   64,0,                 16,0, 0,0, 0,1, 0, 0
BLT_ELF:   .db $60, 0,0,0,       $60,$06,2,   16,0,                 14,0, 0,0, 0,1, 0, 0
        .page                   ; (patched templates must not cross a page)
BLT_BA:    .db $60, 0,0,0,       0,$80,1,     LOW(38400),HIGH(38400), 1,0, 0,0, 0,0, 0, 0
BLT_BB:    .db $60, 0,0,0,       0,$E0,2,     LOW(38400),HIGH(38400), 1,0, 0,0, 0,0, 0, 0
BLT_BCLR:  .db $60, 0,0,0,       0,$80,1,     LOW(38400),HIGH(38400), 1,0, 0,0, 0,0, 0, 0
BLT_ZT:    .db $60, 0,0,0,       0,$90,3,     0,$10,                1,0, 0,0, 0,0, 0, 0
BLT_ZM:    .db $60, 0,0,0,       0,0,0,       LOW(9600),HIGH(9600), 1,0, 0,0, 0,0, 0, 0
FPCOL:     .db 40, 12, 70, 255, 110, 40      ; the floor's two checker colours
BLT_SKY:   .db $60, 0,$82,0,     0,$80,0,     240,0,                1,0, 0,0, 0,0, 0, 1

; ---- the timeline: time (2), handler (2), data (2)
TV1      = TVN
T_PIXIE  = TV1
T_HIRES  = T_PIXIE + 240
T_SPACE  = T_HIRES + 200
T_W1     = T_SPACE + 180
T_W2     = T_W1 + 30
T_W3     = T_W2 + 30
T_W4     = T_W3 + 30
T_FLASH  = T_W4 + 16
T_PLASMA = T_FLASH + 6
T_OFF1   = T_PLASMA + 4 * (scrolltext_end - scrolltext) + 200
T_FLOOR  = T_OFF1 + TVN
T_OFF2   = T_FLOOR + 1200
T_BALLS  = T_OFF2 + TVN
T_OFF2B  = T_BALLS + 200       ; passes, not frames: about 8.5 a second
T_END    = T_OFF2B + TVN
T_OFF3   = T_END + 1536
T_LOOP   = T_OFF3 + TVN
timeline:
        .db LOW(0), HIGH(0), HIGH(ev_tvoff), LOW(ev_tvoff), 0, 0
tl_pixie:
        .db LOW(T_PIXIE), HIGH(T_PIXIE), HIGH(ev_pixie), LOW(ev_pixie), 0, 0
        .db LOW(T_HIRES), HIGH(T_HIRES), HIGH(ev_hires), LOW(ev_hires), 0, 0
        .db LOW(T_SPACE), HIGH(T_SPACE), HIGH(ev_space), LOW(ev_space), 0, 0
        .db LOW(T_W1), HIGH(T_W1), HIGH(ev_poke), LOW(ev_poke), HIGH(pk_w1), LOW(pk_w1)
        .db LOW(T_W2), HIGH(T_W2), HIGH(ev_poke), LOW(ev_poke), HIGH(pk_w2), LOW(pk_w2)
        .db LOW(T_W3), HIGH(T_W3), HIGH(ev_poke), LOW(ev_poke), HIGH(pk_w3), LOW(pk_w3)
        .db LOW(T_W4), HIGH(T_W4), HIGH(ev_poke), LOW(ev_poke), HIGH(pk_w4), LOW(pk_w4)
        .db LOW(T_FLASH), HIGH(T_FLASH), HIGH(ev_flash), LOW(ev_flash), HIGH(pk_flash), LOW(pk_flash)
        .db LOW(T_PLASMA), HIGH(T_PLASMA), HIGH(ev_plasma), LOW(ev_plasma), 0, 0
        .db LOW(T_OFF1), HIGH(T_OFF1), HIGH(ev_tvoff), LOW(ev_tvoff), 0, 0
        .db LOW(T_FLOOR), HIGH(T_FLOOR), HIGH(ev_floor), LOW(ev_floor), 0, 0
        .db LOW(T_OFF2), HIGH(T_OFF2), HIGH(ev_tvoff), LOW(ev_tvoff), 0, 0
        .db LOW(T_BALLS), HIGH(T_BALLS), HIGH(ev_balls), LOW(ev_balls), 0, 0
        .db LOW(T_OFF2B), HIGH(T_OFF2B), HIGH(ev_tvoff), LOW(ev_tvoff), 0, 0
        .db LOW(T_END), HIGH(T_END), HIGH(ev_end), LOW(ev_end), 0, 0
        .db LOW(T_OFF3), HIGH(T_OFF3), HIGH(ev_tvoff), LOW(ev_tvoff), 0, 0
        .db LOW(T_LOOP), HIGH(T_LOOP), HIGH(ev_loop), LOW(ev_loop), 0, 0
tl_balls:                       ; BALLSONLY's timeline
        .db LOW(0), HIGH(0), HIGH(ev_tvoff), LOW(ev_tvoff), 0, 0
        .db LOW(TVN), HIGH(TVN), HIGH(ev_balls), LOW(ev_balls), 0, 0
        .db LOW(TVN+200), HIGH(TVN+200), HIGH(ev_tvoff), LOW(ev_tvoff), 0, 0
        .db LOW(2*TVN+200), HIGH(2*TVN+200), HIGH(ev_bloop), LOW(ev_bloop), 0, 0

; Warp: star speed and the starfield's horizontal SCALE (x2 .. x8), ship speed.
pk_w1:  .db HIGH(VARS), V_STV, 3, HIGH(L0_), LOW(L0_+LSCALE), $12, 0
pk_w2:  .db HIGH(VARS), V_STV, 8, HIGH(L0_), LOW(L0_+LSCALE), $13, HIGH(VARS), V_SHV, 1, 0
pk_w3:  .db HIGH(VARS), V_STV, 20, HIGH(L0_), LOW(L0_+LSCALE), $13, HIGH(VARS), V_SHV, 3, 0
pk_w4:  .db HIGH(VARS), V_STV, 40, HIGH(VARS), V_SHV, 7, 0
pk_flash: .db HIGH(VARS), V_SHIP, 0, HIGH(W_), LOW(W_+4), 0, HIGH(W_), LOW(W_+5), 0, 0

        .page
; ---- texts
text1:  .db "COSMAC ELF II . RCA CDP1802 at 1.79 MHz . 32K RAM", 10
        .db "COSMAC VDP . 640 x 480 DVI . 256K VRAM . ports 2 and 3", 10, 10, 1, 40
        .db "> LOAD OUT2", 10, 1, 30
        .db "  starfield  ", 2, 0, "ok", 10
        .db "  starship   ", 2, 1, "ok", 10
        .db "  plasma     [", 2, 2, "] ok", 10
        .db "  3-D floor  [", 2, 3, "] ok", 10
        .db "  title zoom [", 2, 4, "] ok", 10, 10, 1, 30
        .db "> RUN", 1, 60, 0
cap1:
        .db 232, 1, $07, "1976", 0
        .db 244, 1, $0B, "RCA CDP1861 'PIXIE'", 0
        .db 168, 15, $0B, "64 x 32 pixels, one bit each: 256 bytes, fetched by DMA", 0
        .db 72, 16, $06, "while the 1802 spends most of every frame feeding it", 0
        .db 0, $FF
cap2:
        .db 232, 1, $07, "2026", 0
        .db 244, 1, $0B, "COSMAC VDP         ", 0
        .db 168, 15, $0B, "128 x 64 at 4 bits, 16 colours, drawn by the card         ", 0
        .db 72, 16, $06, "and the 1802 is free to do something else           ", 0
        .db 0, $FF
credits:
        .db 8, 9, $02, "THE  END", 0
        .db 196, 7, $01, "OUT 2 . 2026", 0
        .db 62, 10, $03, "COSMAC VDP . ELF II", 0
        .db 52, 5, $05, "1802 machine code at 1.79 MHz", 0
        .db 206, 5, $05, "every byte through OUT 2 and OUT 3", 0
        .db 112, 11, $04, "in memory of ED KEEFE, 1964-2022,", 0
        .db 6, 12, $04, "who created the AVI ELF II and the AVI1861,", 0
        .db 154, 12, $01, "finished after him by Andrew Wasson and David S. Madole", 0
        .db 46, 13, $01, "with Josh Bensadon, Walter Miraglia, Costas Skordis and Rizal Acob", 0
        .db 136, 1, $02, "greetings", 0
        .db 2, 2, $01, "Joseph Weisbecker . Joyce Weisbecker . Lee Hart", 0
        .db 138, 2, $01, "Bob Armstrong: the STG1861, which the AVI1861 grew from, and the ELF2K", 0
        .db 68, 3, $01, "the Emma 02 team . viznut for the unscii font", 0
        .db 208, 15, $05, "and everyone still keying in hex", 0
        .db 106, 16, $05, "no sound card was harmed: Q is blinking", 0
        .db 0, $FF
scrolltext:
        .db "        OUT 2 ... A DEMO FOR THE COSMAC ELF II AND THE COSMA"
        .db "C VDP ...   AN RCA 1802 AT 1.79 MHZ RUNS ABOUT 1,860 INSTRUC"
        .db "TIONS A FRAME, SO IT NEVER TOUCHES A PIXEL: IT PLAYS THE CAR"
        .db "D'S REGISTERS AND PALETTE LIKE AN ORGAN ...   THIS ONE IS FO"
        .db "R ED KEEFE (1964-2022), WHO CREATED THE AVI ELF II AND THE A"
        .db "VI1861 ...  ANDREW WASSON AND DAVID S. MADOLE TOOK THEM UP A"
        .db "FTER HIM, AND UPDATED AND FINISHED THEM, WITH JOSH BENSADON,"
        .db " WALTER MIRAGLIA, COSTAS SKORDIS AND RIZAL ACOB ...  THANK Y"
        .db "OU ALL.   AND TO BOB ARMSTRONG OF SPARE TIME GIZMOS, WHOSE S"
        .db "TG1861 THE AVI1861 GREW FROM, AND WHO GAVE US THE ELF2K ... "
        .db "  GREETINGS TO JOSEPH WEISBECKER, WHO GAVE US THE COSMAC ..."
        .db "  JOYCE WEISBECKER, WHO WROTE ITS FIRST GAMES AND SHOWED WHA"
        .db "T IT COULD DO ...  LEE HART AND THE 1802 MEMBERSHIP CARD ..."
        .db "  WATCH THE HEX DISPLAY: THAT IS HOW BUSY THE 1802 IS ...   "
        .db "       "
scrolltext_end:
        .db 0
; the boot's clear (main): two blits and the banner, in this order
BLT_CLRC: .db $60, 0,0,0, 0,0,0, $C0,$12, 1,0, 0,0, 0,0, $20, 0   ; 4800 bytes of $20
BLT_CLRA: .db $60, 0,0,0, 1,0,0, 1,0, $60,$09, 0,0, 2,0, $47, 0    ; 2400 attributes, stride 2
banner: .db 0, 0, $47, "COSMAC VDP v0.3  256K", 0, 0, $FF

; ==== generated by tools/demotables.py: do not edit below this line ====
; Elf II frame: 3732.4 machine cycles at 1789773 Hz.
        .org $2500
        .page
PA:
        .db $14,$15,$17,$19,$1B,$1D,$1E,$20,$21,$23,$24,$25,$26,$26,$27,$27
        .db $27,$27,$27,$26,$26,$25,$24,$23,$21,$20,$1E,$1D,$1B,$19,$17,$15
        .db $14,$12,$10,$0E,$0C,$0A,$09,$07,$06,$04,$03,$02,$01,$01,$00,$00
        .db $00,$00,$00,$01,$01,$02,$03,$04,$06,$07,$09,$0A,$0C,$0E,$10,$12
        .db $13,$15,$17,$19,$1B,$1D,$1E,$20,$21,$23,$24,$25,$26,$26,$27,$27
        .db $27,$27,$27,$26,$26,$25,$24,$23,$21,$20,$1E,$1D,$1B,$19,$17,$15
        .db $14,$12,$10,$0E,$0C,$0A,$09,$07,$06,$04,$03,$02,$01,$01,$00,$00
        .db $00,$00,$00,$01,$01,$02,$03,$04,$06,$07,$09,$0A,$0C,$0E,$10,$12
        .db $13,$15,$17,$19,$1B,$1D,$1E,$20,$21,$23,$24,$25,$26,$26,$27,$27
        .db $27,$27,$27,$26,$26,$25,$24,$23,$21,$20,$1E,$1D,$1B,$19,$17,$15
        .db $14,$12,$10,$0E,$0C,$0A,$09,$07,$06,$04,$03,$02,$01,$01,$00,$00
        .db $00,$00,$00,$01,$01,$02,$03,$04,$06,$07,$09,$0A,$0C,$0E,$10,$12
        .db $13,$15,$17,$19,$1B,$1D,$1E,$20,$21,$23,$24,$25,$26,$26,$27,$27
        .db $27,$27,$27,$26,$26,$25,$24,$23,$21,$20,$1E,$1D,$1B,$19,$17,$15
        .db $14,$12,$10,$0E,$0C,$0A,$09,$07,$06,$04,$03,$02,$01,$01,$00,$00
        .db $00,$00,$00,$01,$01,$02,$03,$04,$06,$07,$09,$0A,$0C,$0E,$10,$12
        .page
PB:
        .db $14,$14,$15,$16,$17,$18,$19,$1A,$1B,$1C,$1D,$1E,$1E,$1F,$20,$21
        .db $21,$22,$23,$23,$24,$24,$25,$25,$26,$26,$26,$26,$27,$27,$27,$27
        .db $27,$27,$27,$27,$27,$26,$26,$26,$26,$25,$25,$24,$24,$23,$23,$22
        .db $21,$21,$20,$1F,$1E,$1E,$1D,$1C,$1B,$1A,$19,$18,$17,$16,$15,$14
        .db $14,$13,$12,$11,$10,$0F,$0E,$0D,$0C,$0B,$0A,$09,$09,$08,$07,$06
        .db $06,$05,$04,$04,$03,$03,$02,$02,$01,$01,$01,$01,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$01,$01,$01,$01,$02,$02,$03,$03,$04,$04,$05
        .db $06,$06,$07,$08,$09,$09,$0A,$0B,$0C,$0D,$0E,$0F,$10,$11,$12,$13
        .db $13,$14,$15,$16,$17,$18,$19,$1A,$1B,$1C,$1D,$1E,$1E,$1F,$20,$21
        .db $21,$22,$23,$23,$24,$24,$25,$25,$26,$26,$26,$26,$27,$27,$27,$27
        .db $27,$27,$27,$27,$27,$26,$26,$26,$26,$25,$25,$24,$24,$23,$23,$22
        .db $21,$21,$20,$1F,$1E,$1E,$1D,$1C,$1B,$1A,$19,$18,$17,$16,$15,$14
        .db $14,$13,$12,$11,$10,$0F,$0E,$0D,$0C,$0B,$0A,$09,$09,$08,$07,$06
        .db $06,$05,$04,$04,$03,$03,$02,$02,$01,$01,$01,$01,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$01,$01,$01,$01,$02,$02,$03,$03,$04,$04,$05
        .db $06,$06,$07,$08,$09,$09,$0A,$0B,$0C,$0D,$0E,$0F,$10,$11,$12,$13
        .page
PCT:
        .db $1F,$20,$20,$21,$22,$22,$23,$24,$24,$25,$25,$25,$26,$26,$26,$27
        .db $27,$27,$27,$27,$27,$27,$27,$27,$26,$26,$26,$26,$25,$25,$24,$24
        .db $23,$23,$22,$21,$21,$20,$1F,$1E,$1E,$1D,$1C,$1B,$1A,$19,$18,$17
        .db $17,$16,$15,$14,$13,$12,$11,$10,$0F,$0E,$0D,$0C,$0B,$0A,$0A,$09
        .db $08,$07,$07,$06,$05,$05,$04,$03,$03,$02,$02,$02,$01,$01,$01,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$01,$01,$01,$01,$02,$02,$03,$03
        .db $04,$04,$05,$06,$06,$07,$08,$09,$09,$0A,$0B,$0C,$0D,$0E,$0F,$10
        .db $10,$11,$12,$13,$14,$15,$16,$17,$18,$19,$1A,$1B,$1C,$1D,$1D,$1E
        .db $1F,$20,$20,$21,$22,$22,$23,$24,$24,$25,$25,$25,$26,$26,$26,$27
        .db $27,$27,$27,$27,$27,$27,$27,$27,$26,$26,$26,$26,$25,$25,$24,$24
        .db $23,$23,$22,$21,$21,$20,$1F,$1E,$1E,$1D,$1C,$1B,$1A,$19,$18,$17
        .db $17,$16,$15,$14,$13,$12,$11,$10,$0F,$0E,$0D,$0C,$0B,$0A,$0A,$09
        .db $08,$07,$07,$06,$05,$05,$04,$03,$03,$02,$02,$02,$01,$01,$01,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$01,$01,$01,$01,$02,$02,$03,$03
        .db $04,$04,$05,$06,$06,$07,$08,$09,$09,$0A,$0B,$0C,$0D,$0E,$0F,$10
        .db $10,$11,$12,$13,$14,$15,$16,$17,$18,$19,$1A,$1B,$1C,$1D,$1D,$1E
        .page
SINS:
        .db $40,$41,$43,$44,$46,$47,$49,$4A,$4C,$4D,$4F,$50,$52,$53,$55,$56
        .db $58,$59,$5B,$5C,$5D,$5F,$60,$61,$63,$64,$65,$67,$68,$69,$6A,$6B
        .db $6C,$6D,$6F,$70,$71,$72,$73,$73,$74,$75,$76,$77,$78,$78,$79,$7A
        .db $7A,$7B,$7B,$7C,$7C,$7D,$7D,$7D,$7E,$7E,$7E,$7F,$7F,$7F,$7F,$7F
        .db $7F,$7F,$7F,$7F,$7F,$7F,$7E,$7E,$7E,$7D,$7D,$7D,$7C,$7C,$7B,$7B
        .db $7A,$7A,$79,$78,$78,$77,$76,$75,$74,$73,$73,$72,$71,$70,$6F,$6D
        .db $6C,$6B,$6A,$69,$68,$67,$65,$64,$63,$61,$60,$5F,$5D,$5C,$5B,$59
        .db $58,$56,$55,$53,$52,$50,$4F,$4D,$4C,$4A,$49,$47,$46,$44,$43,$41
        .db $40,$3E,$3C,$3B,$39,$38,$36,$35,$33,$32,$30,$2F,$2D,$2C,$2A,$29
        .db $27,$26,$24,$23,$22,$20,$1F,$1E,$1C,$1B,$1A,$18,$17,$16,$15,$14
        .db $13,$12,$10,$0F,$0E,$0D,$0C,$0C,$0B,$0A,$09,$08,$07,$07,$06,$05
        .db $05,$04,$04,$03,$03,$02,$02,$02,$01,$01,$01,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$01,$01,$01,$02,$02,$02,$03,$03,$04,$04
        .db $05,$05,$06,$07,$07,$08,$09,$0A,$0B,$0C,$0C,$0D,$0E,$0F,$10,$12
        .db $13,$14,$15,$16,$17,$18,$1A,$1B,$1C,$1E,$1F,$20,$22,$23,$24,$26
        .db $27,$29,$2A,$2C,$2D,$2F,$30,$32,$33,$35,$36,$38,$39,$3B,$3C,$3E
        .page
BOUNCE:
        .db $00,$02,$04,$06,$07,$09,$0B,$0D,$0F,$11,$12,$14,$16,$18,$1A,$1B
        .db $1D,$1F,$20,$22,$24,$25,$27,$29,$2A,$2C,$2D,$2F,$30,$32,$33,$34
        .db $36,$37,$38,$3A,$3B,$3C,$3D,$3E,$3F,$40,$41,$42,$43,$44,$45,$45
        .db $46,$47,$48,$48,$49,$49,$4A,$4A,$4B,$4B,$4B,$4B,$4C,$4C,$4C,$4C
        .db $4C,$4C,$4C,$4C,$4C,$4B,$4B,$4B,$4B,$4A,$4A,$49,$49,$48,$48,$47
        .db $46,$45,$45,$44,$43,$42,$41,$40,$3F,$3E,$3D,$3C,$3B,$3A,$38,$37
        .db $36,$34,$33,$32,$30,$2F,$2D,$2C,$2A,$29,$27,$25,$24,$22,$20,$1F
        .db $1D,$1B,$1A,$18,$16,$14,$12,$11,$0F,$0D,$0B,$09,$07,$06,$04,$02
        .db $00,$02,$04,$06,$07,$09,$0B,$0D,$0F,$11,$12,$14,$16,$18,$1A,$1B
        .db $1D,$1F,$20,$22,$24,$25,$27,$29,$2A,$2C,$2D,$2F,$30,$32,$33,$34
        .db $36,$37,$38,$3A,$3B,$3C,$3D,$3E,$3F,$40,$41,$42,$43,$44,$45,$45
        .db $46,$47,$48,$48,$49,$49,$4A,$4A,$4B,$4B,$4B,$4B,$4C,$4C,$4C,$4C
        .db $4C,$4C,$4C,$4C,$4C,$4B,$4B,$4B,$4B,$4A,$4A,$49,$49,$48,$48,$47
        .db $46,$45,$45,$44,$43,$42,$41,$40,$3F,$3E,$3D,$3C,$3B,$3A,$38,$37
        .db $36,$34,$33,$32,$30,$2F,$2D,$2C,$2A,$29,$27,$25,$24,$22,$20,$1F
        .db $1D,$1B,$1A,$18,$16,$14,$12,$11,$0F,$0D,$0B,$09,$07,$06,$04,$02
        .page
HBY:
        .db $36,$37,$38,$39,$3B,$3C,$3D,$3F,$40,$41,$42,$44,$45,$46,$48,$49
        .db $4A,$4B,$4C,$4E,$4F,$50,$51,$52,$53,$54,$55,$56,$57,$58,$59,$5A
        .db $5B,$5C,$5D,$5E,$5F,$60,$60,$61,$62,$63,$63,$64,$65,$65,$66,$66
        .db $67,$67,$68,$68,$69,$69,$69,$6A,$6A,$6A,$6A,$6B,$6B,$6B,$6B,$6B
        .db $6B,$6B,$6B,$6B,$6B,$6B,$6A,$6A,$6A,$6A,$69,$69,$69,$68,$68,$67
        .db $67,$66,$66,$65,$65,$64,$63,$63,$62,$61,$60,$60,$5F,$5E,$5D,$5C
        .db $5B,$5A,$59,$58,$57,$56,$55,$54,$53,$52,$51,$50,$4F,$4E,$4C,$4B
        .db $4A,$49,$48,$46,$45,$44,$42,$41,$40,$3F,$3D,$3C,$3B,$39,$38,$37
        .db $36,$34,$33,$32,$30,$2F,$2E,$2C,$2B,$2A,$29,$27,$26,$25,$23,$22
        .db $21,$20,$1F,$1D,$1C,$1B,$1A,$19,$18,$17,$16,$15,$14,$13,$12,$11
        .db $10,$0F,$0E,$0D,$0C,$0B,$0B,$0A,$09,$08,$08,$07,$06,$06,$05,$05
        .db $04,$04,$03,$03,$02,$02,$02,$01,$01,$01,$01,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$01,$01,$01,$01,$02,$02,$02,$03,$03,$04
        .db $04,$05,$05,$06,$06,$07,$08,$08,$09,$0A,$0B,$0B,$0C,$0D,$0E,$0F
        .db $10,$11,$12,$13,$14,$15,$16,$17,$18,$19,$1A,$1B,$1C,$1D,$1F,$20
        .db $21,$22,$23,$25,$26,$27,$29,$2A,$2B,$2C,$2E,$2F,$30,$32,$33,$34
        .page
BOB:
        .db $02,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03
        .db $03,$04,$04,$04,$04,$04,$04,$04,$04,$04,$04,$04,$04,$04,$04,$04
        .db $04,$04,$04,$04,$04,$04,$05,$05,$05,$05,$05,$05,$05,$05,$05,$05
        .db $05,$05,$05,$05,$05,$05,$05,$05,$05,$05,$05,$05,$05,$05,$05,$05
        .db $05,$05,$05,$05,$05,$05,$05,$05,$05,$05,$05,$05,$05,$05,$05,$05
        .db $05,$05,$05,$05,$05,$05,$05,$05,$05,$05,$05,$04,$04,$04,$04,$04
        .db $04,$04,$04,$04,$04,$04,$04,$04,$04,$04,$04,$04,$04,$04,$04,$04
        .db $03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03
        .db $03,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02
        .db $02,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
        .db $01,$01,$01,$01,$01,$01,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$01,$01,$01,$01,$01
        .db $01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01,$01
        .db $02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02
        .page
METER:
        .db $99,$99,$99,$99,$98,$98,$97,$97,$97,$96,$96,$95,$95,$94,$94,$94
        .db $93,$93,$92,$92,$91,$91,$91,$90,$90,$89,$89,$88,$88,$88,$87,$87
        .db $86,$86,$85,$85,$85,$84,$84,$83,$83,$82,$82,$82,$81,$81,$80,$80
        .db $79,$79,$79,$78,$78,$77,$77,$76,$76,$76,$75,$75,$74,$74,$73,$73
        .db $73,$72,$72,$71,$71,$70,$70,$70,$69,$69,$68,$68,$67,$67,$67,$66
        .db $66,$65,$65,$64,$64,$64,$63,$63,$62,$62,$61,$61,$61,$60,$60,$59
        .db $59,$58,$58,$58,$57,$57,$56,$56,$55,$55,$55,$54,$54,$53,$53,$52
        .db $52,$52,$51,$51,$50,$50,$49,$49,$49,$48,$48,$47,$47,$46,$46,$46
        .db $45,$45,$44,$44,$43,$43,$43,$42,$42,$41,$41,$40,$40,$40,$39,$39
        .db $38,$38,$37,$37,$37,$36,$36,$35,$35,$34,$34,$34,$33,$33,$32,$32
        .db $31,$31,$31,$30,$30,$29,$29,$28,$28,$28,$27,$27,$26,$26,$25,$25
        .db $25,$24,$24,$23,$23,$22,$22,$22,$21,$21,$20,$20,$19,$19,$19,$18
        .db $18,$17,$17,$16,$16,$16,$15,$15,$14,$14,$13,$13,$13,$12,$12,$11
        .db $11,$10,$10,$10,$09,$09,$08,$08,$07,$07,$07,$06,$06,$05,$05,$04
        .db $04,$04,$03,$03,$02,$02,$01,$01,$01,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .page
BARGRAD:
        .db $44,$45,$46,$47,$48,$49,$4A,$49,$48,$47,$46,$45,$44,$00,$00,$00
        .db $4B,$4C,$4D,$4E,$4F,$50,$51,$50,$4F,$4E,$4D,$4C,$4B,$00,$00,$00
        .db $52,$53,$54,$55,$56,$57,$58,$57,$56,$55,$54,$53,$52,$00,$00,$00
        .db $59,$5A,$5B,$5C,$5D,$5E,$5F,$5E,$5D,$5C,$5B,$5A,$59,$00,$00,$00
        .db $60,$61,$62,$63,$64,$65,$66,$65,$64,$63,$62,$61,$60,$00,$00,$00
        .db $67,$68,$69,$6A,$6B,$6C,$6D,$6C,$6B,$6A,$69,$68,$67,$00,$00,$00
        .db $6E,$6F,$70,$71,$72,$73,$74,$73,$72,$71,$70,$6F,$6E,$00,$00,$00
        .db $75,$76,$77,$78,$79,$7A,$7B,$7A,$79,$78,$77,$76,$75,$00,$00,$00
        .page
; The stream block: enter at STREND - n with X at the data to send n bytes to DATA.
strm:
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
STREND: SEP  R3
        .page
RAINBOW:
        .db $FF,$26,$26,$FF,$E0,$26,$64,$FF,$26,$26,$FF,$A2,$26,$A2,$FF,$64,$26,$FF,$FF,$26,$E0
        .db $FF,$26,$26,$FF,$E0,$26,$64,$FF,$26,$26,$FF,$A2,$26,$A2,$FF,$64,$26,$FF,$FF,$26,$E0
        .page
TVOFF:
        .db $00,$00,$27,$00,$80,$02,$93,$01
        .db $00,$00,$4A,$00,$80,$02,$4D,$01
        .db $00,$00,$69,$00,$80,$02,$0E,$01
        .db $00,$00,$86,$00,$80,$02,$D5,$00
        .db $00,$00,$9F,$00,$80,$02,$A3,$00
        .db $00,$00,$B4,$00,$80,$02,$78,$00
        .db $00,$00,$C7,$00,$80,$02,$53,$00
        .db $00,$00,$D6,$00,$80,$02,$35,$00
        .db $00,$00,$E1,$00,$80,$02,$1E,$00
        .db $00,$00,$EA,$00,$80,$02,$0D,$00
        .db $00,$00,$EF,$00,$80,$02,$03,$00
        .db $00,$00,$EF,$00,$80,$02,$02,$00
        .db $28,$00,$EF,$00,$30,$02,$02,$00
        .db $50,$00,$EF,$00,$E0,$01,$02,$00
        .db $78,$00,$EF,$00,$90,$01,$02,$00
        .db $A0,$00,$EF,$00,$40,$01,$02,$00
        .db $C8,$00,$EF,$00,$F0,$00,$02,$00
        .db $F0,$00,$EF,$00,$A0,$00,$02,$00
        .db $18,$01,$EF,$00,$50,$00,$02,$00
        .db $40,$01,$F0,$00,$00,$00,$00,$00
TVON:
        .db $18,$01,$EF,$00,$50,$00,$02,$00
        .db $F0,$00,$EF,$00,$A0,$00,$02,$00
        .db $C8,$00,$EF,$00,$F0,$00,$02,$00
        .db $A0,$00,$EF,$00,$40,$01,$02,$00
        .db $78,$00,$EF,$00,$90,$01,$02,$00
        .db $50,$00,$EF,$00,$E0,$01,$02,$00
        .db $28,$00,$EF,$00,$30,$02,$02,$00
        .db $00,$00,$EF,$00,$80,$02,$02,$00
        .db $00,$00,$EF,$00,$80,$02,$03,$00
        .db $00,$00,$EA,$00,$80,$02,$0D,$00
        .db $00,$00,$E1,$00,$80,$02,$1E,$00
        .db $00,$00,$D6,$00,$80,$02,$35,$00
        .db $00,$00,$C7,$00,$80,$02,$53,$00
        .db $00,$00,$B4,$00,$80,$02,$78,$00
        .db $00,$00,$9F,$00,$80,$02,$A3,$00
        .db $00,$00,$86,$00,$80,$02,$D5,$00
        .db $00,$00,$69,$00,$80,$02,$0E,$01
        .db $00,$00,$4A,$00,$80,$02,$4D,$01
        .db $00,$00,$27,$00,$80,$02,$93,$01
        .db $00,$00,$00,$00,$80,$02,$E0,$01
        .page
; Floor rows: step lo, step hi, u0 lo, u0 hi, row colour, haze flag
FROWS:
        .db $00,$00,$00,$00,$7C,$01
        .db $00,$00,$00,$00,$7C,$01
        .db $00,$00,$00,$00,$7C,$01
        .db $00,$00,$00,$00,$7C,$01
        .db $00,$00,$00,$00,$7C,$01
        .db $00,$00,$00,$00,$7C,$01
        .db $76,$01,$00,$CB,$B8,$00
        .db $4D,$01,$00,$D8,$90,$00
        .db $2C,$01,$66,$E2,$F8,$00
        .db $10,$01,$E9,$EA,$E0,$00
        .db $FA,$00,$00,$F2,$D0,$00
        .db $E6,$00,$00,$F8,$C0,$00
        .db $D6,$00,$25,$FD,$B0,$00
        .db $C8,$00,$9A,$01,$A0,$00
        .db $BB,$00,$80,$05,$98,$00
        .db $B0,$00,$F1,$08,$90,$00
        .db $A6,$00,$00,$0C,$88,$00
        .db $9E,$00,$BD,$0E,$80,$00
        .db $96,$00,$33,$11,$F8,$00
        .db $8F,$00,$6E,$13,$F0,$00
        .db $88,$00,$74,$15,$F0,$00
        .db $82,$00,$4E,$17,$E8,$00
        .db $7D,$00,$00,$19,$E8,$00
        .db $78,$00,$8F,$1A,$E0,$00
        .db $73,$00,$00,$1C,$E0,$00
        .db $6F,$00,$55,$1D,$D8,$00
        .db $6B,$00,$92,$1E,$D8,$00
        .db $67,$00,$B9,$1F,$D0,$00
        .db $64,$00,$CD,$20,$D0,$00
        .db $61,$00,$CE,$21,$D0,$00
        .db $5E,$00,$C0,$22,$C8,$00
        .db $5B,$00,$A3,$23,$C8,$00
        .db $58,$00,$78,$24,$C8,$00
        .db $56,$00,$42,$25,$C0,$00
        .db $53,$00,$00,$26,$C0,$00
        .db $51,$00,$B4,$26,$C0,$00
        .db $4F,$00,$5E,$27,$C0,$00
        .db $4D,$00,$00,$28,$C0,$00
        .db $4B,$00,$9A,$28,$B8,$00
        .db $49,$00,$2C,$29,$B8,$00
        .db $47,$00,$B7,$29,$B8,$00
        .db $46,$00,$3C,$2A,$B8,$00
        .db $44,$00,$BA,$2A,$B8,$00
        .db $43,$00,$33,$2B,$B0,$00
        .db $41,$00,$A7,$2B,$B0,$00
        .db $40,$00,$16,$2C,$B0,$00
        .db $3E,$00,$80,$2C,$B0,$00
        .db $3D,$00,$E6,$2C,$B0,$00
        .db $3C,$00,$48,$2D,$B0,$00
        .db $3B,$00,$A6,$2D,$B0,$00
        .db $3A,$00,$00,$2E,$B0,$00
        .db $39,$00,$57,$2E,$A8,$00
        .db $37,$00,$AB,$2E,$A8,$00
        .db $36,$00,$FB,$2E,$A8,$00
        .db $35,$00,$49,$2F,$A8,$00
        .db $35,$00,$94,$2F,$A8,$00
        .db $34,$00,$DD,$2F,$A8,$00
        .db $33,$00,$23,$30,$A8,$00
        .db $32,$00,$66,$30,$A8,$00
        .db $31,$00,$A8,$30,$A8,$00
        .page
PALPL:
        .db $FF,$B6,$69,$FF,$B1,$63,$FE,$AC,$5E,$FD,$A7,$58,$FC,$A1,$53,$FB,$9C,$4E,$F9,$96,$49,$F7,$90,$44
        .db $F4,$8B,$3F,$F1,$85,$3B,$EE,$7F,$37,$EA,$79,$33,$E7,$73,$2F,$E3,$6D,$2C,$DE,$67,$29,$DA,$61,$26
        .db $D5,$5B,$23,$D0,$55,$21,$CA,$4F,$1F,$C5,$4A,$1D,$BF,$44,$1C,$B9,$3F,$1B,$B3,$39,$1A,$AD,$34,$1A
        .db $A7,$2F,$1A,$A0,$2B,$1A,$9A,$26,$1A,$93,$22,$1B,$8D,$1D,$1C,$86,$1A,$1D,$80,$16,$1F,$79,$13,$21
        .db $72,$0F,$23,$6C,$0D,$26,$65,$0A,$29,$5F,$08,$2C,$58,$06,$2F,$52,$04,$33,$4C,$03,$37,$46,$01,$3B
        .db $40,$01,$3F,$3A,$00,$44,$35,$00,$49,$2F,$00,$4E,$2A,$01,$53,$25,$01,$58,$21,$03,$5E,$1C,$04,$63
        .db $18,$06,$69,$15,$08,$6F,$11,$0A,$74,$0E,$0D,$7A,$0B,$0F,$80,$08,$13,$86,$06,$16,$8C,$04,$1A,$92
        .db $03,$1D,$98,$02,$22,$9E,$01,$26,$A4,$00,$2B,$AA,$00,$2F,$B0,$00,$34,$B5,$01,$39,$BB,$02,$3F,$C0
        .db $03,$44,$C6,$04,$4A,$CB,$06,$4F,$D0,$08,$55,$D4,$0B,$5B,$D9,$0E,$61,$DD,$11,$67,$E2,$15,$6D,$E5
        .db $18,$73,$E9,$1C,$79,$EC,$21,$7F,$F0,$25,$85,$F2,$2A,$8B,$F5,$2F,$90,$F7,$35,$96,$F9,$3A,$9C,$FB
        .db $40,$A1,$FC,$46,$A7,$FE,$4C,$AC,$FE,$52,$B1,$FF,$58,$B6,$FF,$5F,$BB,$FF,$65,$C0,$FE,$6C,$C4,$FE
        .db $72,$C8,$FC,$79,$CC,$FB,$7F,$D0,$F9,$86,$D3,$F7,$8D,$D6,$F5,$93,$D9,$F2,$9A,$DC,$F0,$A0,$DE,$EC
        .db $A7,$E0,$E9,$AD,$E2,$E5,$B3,$E3,$E2,$B9,$E4,$DD,$BF,$E5,$D9,$C5,$E5,$D4,$CA,$E6,$D0,$D0,$E5,$CB
        .db $D5,$E5,$C6,$DA,$E4,$C0,$DE,$E3,$BB,$E3,$E2,$B5,$E7,$E0,$B0,$EA,$DE,$AA,$EE,$DC,$A4,$F1,$D9,$9E
        .db $F4,$D6,$98,$F7,$D3,$92,$F9,$D0,$8C,$FB,$CC,$86,$FC,$C8,$80,$FD,$C4,$7A,$FE,$C0,$74,$FF,$BB,$6F
        .db $FF,$B6,$69,$FF,$B1,$63,$FE,$AC,$5E,$FD,$A7,$58,$FC,$A1,$53,$FB,$9C,$4E,$F9,$96,$49,$F7,$90,$44
        .db $F4,$8B,$3F,$F1,$85,$3B,$EE,$7F,$37,$EA,$79,$33,$E7,$73,$2F,$E3,$6D,$2C,$DE,$67,$29,$DA,$61,$26
        .db $D5,$5B,$23,$D0,$55,$21,$CA,$4F,$1F,$C5,$4A,$1D,$BF,$44,$1C,$B9,$3F,$1B,$B3,$39,$1A,$AD,$34,$1A
        .db $A7,$2F,$1A,$A0,$2B,$1A,$9A,$26,$1A,$93,$22,$1B,$8D,$1D,$1C,$86,$1A,$1D,$80,$16,$1F,$79,$13,$21
        .db $72,$0F,$23,$6C,$0D,$26,$65,$0A,$29,$5F,$08,$2C,$58,$06,$2F,$52,$04,$33,$4C,$03,$37,$46,$01,$3B
        .db $40,$01,$3F,$3A,$00,$44,$35,$00,$49,$2F,$00,$4E,$2A,$01,$53,$25,$01,$58,$21,$03,$5E,$1C,$04,$63
        .db $18,$06,$69,$15,$08,$6F,$11,$0A,$74,$0E,$0D,$7A,$0B,$0F,$80,$08,$13,$86,$06,$16,$8C,$04,$1A,$92
        .db $03,$1D,$98,$02,$22,$9E,$01,$26,$A4,$00,$2B,$AA,$00,$2F,$B0,$00,$34,$B5,$01,$39,$BB,$02,$3F,$C0
        .db $03,$44,$C6,$04,$4A,$CB,$06,$4F,$D0,$08,$55,$D4,$0B,$5B,$D9,$0E,$61,$DD,$11,$67,$E2,$15,$6D,$E5
        .db $18,$73,$E9,$1C,$79,$EC,$21,$7F,$F0,$25,$85,$F2,$2A,$8B,$F5,$2F,$90,$F7,$35,$96,$F9,$3A,$9C,$FB
        .db $40,$A1,$FC,$46,$A7,$FE,$4C,$AC,$FE,$52,$B1,$FF,$58,$B6,$FF,$5F,$BB,$FF,$65,$C0,$FE,$6C,$C4,$FE
        .db $72,$C8,$FC,$79,$CC,$FB,$7F,$D0,$F9,$86,$D3,$F7,$8D,$D6,$F5,$93,$D9,$F2,$9A,$DC,$F0,$A0,$DE,$EC
        .db $A7,$E0,$E9,$AD,$E2,$E5,$B3,$E3,$E2,$B9,$E4,$DD,$BF,$E5,$D9,$C5,$E5,$D4,$CA,$E6,$D0,$D0,$E5,$CB
        .db $D5,$E5,$C6,$DA,$E4,$C0,$DE,$E3,$BB,$E3,$E2,$B5,$E7,$E0,$B0,$EA,$DE,$AA,$EE,$DC,$A4,$F1,$D9,$9E
        .db $F4,$D6,$98,$F7,$D3,$92,$F9,$D0,$8C,$FB,$CC,$86,$FC,$C8,$80,$FD,$C4,$7A,$FE,$C0,$74,$FF,$BB,$6F
ENDPAL:
        .db $FF,$FF,$FF,$FF,$D2,$5A,$8C,$E6,$FF,$FF,$AA,$D2,$BE,$FF,$96,$FF,$FF,$FF,$FF,$FF,$FF
        .page
COPPAL:
        .db $02,$00,$12,$03,$00,$14,$04,$01,$16,$05,$01,$18,$06,$01,$1A,$07,$01,$1D,$08,$02,$1F,$09,$02,$21
        .db $0A,$02,$23,$0B,$02,$25,$0B,$03,$27,$0C,$03,$29,$0D,$03,$2B,$0E,$04,$2D,$0F,$04,$2F,$10,$04,$32
        .db $11,$04,$34,$12,$05,$36,$13,$05,$38,$14,$05,$3A,$15,$05,$3C,$16,$06,$3E,$17,$06,$40,$18,$06,$42
        .db $19,$07,$44,$1A,$07,$47,$1B,$07,$49,$1C,$07,$4B,$1D,$08,$4D,$1E,$08,$4F,$21,$09,$51,$28,$0B,$53
        .db $2F,$0D,$56,$36,$0E,$58,$3D,$10,$5A,$43,$12,$5C,$4A,$14,$5F,$51,$16,$61,$58,$17,$63,$5E,$19,$65
        .db $65,$1B,$68,$6C,$1D,$6A,$73,$1F,$6C,$7A,$20,$6F,$80,$22,$71,$87,$24,$73,$8E,$26,$75,$95,$28,$78
        .db $9F,$31,$73,$AB,$3C,$6E,$B7,$48,$68,$C3,$53,$63,$CF,$5E,$5D,$DB,$6A,$57,$E7,$75,$52,$F3,$80,$4C
        .db $FE,$8B,$46,$FF,$9F,$56,$FF,$B4,$67,$FF,$C8,$78,$2E,$0E,$09,$58,$1A,$12,$7C,$24,$19,$9E,$2E,$20
        .db $BF,$38,$26,$E3,$58,$46,$FF,$9C,$8F,$2E,$29,$09,$58,$4E,$12,$7C,$6F,$19,$9E,$8D,$20,$BF,$AB,$26
        .db $E3,$CE,$46,$FF,$F0,$8F,$17,$2E,$09,$2C,$58,$12,$3F,$7C,$19,$50,$9E,$20,$61,$BF,$26,$82,$E3,$46
        .db $BA,$FF,$8F,$09,$2E,$17,$12,$58,$2B,$19,$7C,$3D,$20,$9E,$4E,$26,$BF,$5E,$46,$E3,$80,$8F,$FF,$B8
        .db $09,$2A,$2E,$12,$4F,$58,$19,$70,$7C,$20,$8F,$9E,$26,$AD,$BF,$46,$D1,$E3,$8F,$F2,$FF,$09,$0E,$2E
        .db $12,$1B,$58,$19,$26,$7C,$20,$30,$9E,$26,$3A,$BF,$46,$5B,$E3,$8F,$9E,$FF,$20,$09,$2E,$3D,$12,$58
        .db $56,$19,$7C,$6E,$20,$9E,$85,$26,$BF,$A7,$46,$E3,$D4,$8F,$FF,$2E,$09,$20,$58,$12,$3E,$7C,$19,$57
        .db $9E,$20,$6F,$BF,$26,$87,$E3,$46,$A9,$FF,$8F,$D6,$78,$32,$6E
        .page
SHIPPAL:
        .db $00,$00,$00,$CD,$00,$00,$00,$CD,$00,$CD,$CD,$00,$00,$00,$EE,$CD,$00,$CD,$00,$CD,$CD,$E5,$E5,$E5
        .db $7F,$7F,$7F,$FF,$00,$00,$00,$FF,$00,$FF,$FF,$00,$5C,$5C,$FF,$FF,$00,$FF,$00,$FF,$FF,$FF,$FF,$FF
        .db $00,$00,$00,$F0,$F2,$F8,$C4,$C8,$D2,$96,$9C,$AA,$68,$6E,$7E,$96,$E6,$FF,$28,$8C,$FF,$FF,$E2,$82
        .db $E6,$A0,$28,$FF,$78,$50,$C8,$24,$1E,$FF,$FF,$FF,$1A,$24,$42,$2C,$3C,$64,$42,$56,$84,$00,$00,$00
        .db $00,$00,$00,$5A,$5A,$82,$AA,$AA,$D2,$FF,$FF,$FF
SKYHDR:
        .db $10,$00,$82,$00,$01,$00
SKYCOL:
        .db $08,$08,$09,$09,$0A,$0A,$0B,$0B,$0C,$0C,$0D,$0D,$0E,$0E,$0F,$0F
        .db $10,$10,$11,$11,$12,$12,$13,$13,$14,$14,$15,$15,$16,$16,$17,$17
        .db $18,$18,$19,$19,$1A,$1A,$1B,$1B,$1C,$1C,$1D,$1D,$1E,$1E,$1F,$1F
        .db $20,$20,$21,$21,$22,$22,$23,$23,$24,$24,$25,$25,$26,$26,$27,$27
        .db $28,$28,$29,$29,$2A,$2A,$2B,$2B,$2C,$2C,$2D,$2D,$2E,$2E,$2F,$2F
        .db $30,$30,$31,$31,$32,$32,$33,$33,$34,$34,$35,$35,$36,$36,$37,$37
        .db $38,$38,$39,$39,$3A,$3A,$3B,$3B,$3C,$3C,$3D,$3D,$3E,$3E,$3F,$3F
        .db $40,$40,$41,$41,$42,$42,$43,$43,$43,$43,$43,$43,$43,$43,$43,$43
        .db $43,$43,$43,$43,$43,$43,$43,$43,$43,$43,$43,$43,$43,$43,$43,$43
        .db $43,$43,$43,$43,$43,$43,$43,$43,$43,$43,$43,$43,$43,$43,$43,$43
        .db $43,$43,$43,$43,$43,$43,$43,$43,$43,$43,$43,$43,$43,$43,$43,$43
        .db $43,$43,$43,$43,$43,$43,$43,$43,$43,$43,$43,$43,$43,$43,$43,$43
        .db $43,$43,$43,$43,$43,$43,$43,$43,$43,$43,$43,$43,$43,$43,$43,$43
        .db $43,$43,$43,$43,$43,$43,$43,$43,$43,$43,$43,$43,$43,$43,$43,$43
        .db $43,$43,$43,$43,$43,$43,$43,$43,$43,$43,$43,$43,$43,$43,$43,$43
        .page
SHIP1:
        .db $40,$10,$82,$80,$85,$20,$84,$82
        .db $0F,$90,$12,$36,$05,$01,$13,$50
        .db $54,$23,$E0,$01,$70,$01,$0C,$D0
        .db $A6,$00,$0A,$90,$04,$23,$67,$61
        .db $C5,$8C,$00,$80,$90,$00,$09,$0A
        .db $28,$A0,$29,$CF,$86,$09,$D4,$20
        .db $22,$CA,$77,$05,$40,$A1,$04,$29
        .db $00,$03,$CA,$21,$00,$B5,$80,$AF
        .db $00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00
        .db $7B,$DE,$DB,$DE,$00,$00,$00,$00
        .db $4A,$50,$DA,$52,$00,$00,$00,$00
        .db $42,$5E,$AB,$D0,$00,$00,$00,$00
        .db $4A,$42,$8A,$52,$00,$00,$00,$00
        .db $7B,$DE,$8A,$5E,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$07,$E0
        .db $00,$00,$00,$00,$FF,$FF,$FF,$FF
        .db $00,$06,$00,$01,$00,$00,$00,$01
        .db $00,$7F,$E0,$01,$00,$00,$00,$02
        .db $7F,$C0,$3F,$E0,$FC,$FF,$FF,$FE
        .db $40,$0F,$00,$10,$04,$80,$00,$00
        .db $7F,$C0,$3F,$E0,$04,$80,$00,$00
        .db $00,$3F,$D0,$40,$04,$80,$00,$00
        .db $00,$0F,$08,$20,$04,$80,$7A,$1E
        .db $00,$00,$07,$90,$04,$80,$42,$10
        .db $00,$00,$18,$7F,$FC,$F0,$72,$1C
        .db $00,$00,$30,$00,$00,$10,$42,$10
        .db $00,$00,$73,$FC,$00,$10,$7B,$D0
        .db $00,$00,$30,$00,$3F,$F0,$00,$00
        .db $00,$00,$18,$0F,$C0,$00,$00,$00
        .db $00,$00,$07,$F0,$00,$00,$00,$00
        .page
SHIP4:
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$07,$77,$77,$70,$00,$07,$77,$77,$70,$00,$07,$77,$77,$77,$00
        .db $07,$70,$00,$07,$70,$00,$07,$77,$77,$70,$00,$07,$77,$77,$70,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$77,$77,$77,$77,$00,$77,$77,$77,$77,$00,$77,$77,$77,$77,$00
        .db $77,$77,$00,$77,$77,$00,$77,$77,$77,$77,$00,$77,$77,$77,$77,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$77,$70,$07,$77,$00,$77,$70,$07,$77,$00,$77,$00,$00,$00,$00
        .db $77,$77,$00,$77,$77,$00,$77,$00,$00,$77,$00,$77,$70,$07,$77,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$77,$00,$00,$77,$00,$77,$00,$00,$77,$00,$77,$00,$00,$00,$00
        .db $77,$70,$00,$07,$77,$00,$77,$00,$00,$77,$00,$77,$00,$00,$77,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$77,$00,$00,$00,$00,$77,$00,$00,$77,$00,$77,$77,$77,$70,$00
        .db $77,$00,$77,$00,$77,$00,$77,$77,$77,$77,$00,$77,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$88,$00,$00,$00,$00,$88,$00,$00,$88,$00,$08,$88,$88,$88,$00
        .db $88,$00,$88,$00,$88,$00,$88,$88,$88,$88,$00,$88,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$88,$00,$00,$88,$00,$88,$00,$00,$88,$00,$00,$00,$00,$88,$00
        .db $88,$00,$00,$00,$88,$00,$88,$80,$08,$88,$00,$88,$00,$00,$88,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$88,$80,$08,$88,$00,$88,$80,$08,$88,$00,$00,$00,$00,$88,$00
        .db $88,$00,$00,$00,$88,$00,$88,$00,$00,$88,$00,$88,$80,$08,$88,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$88,$88,$88,$88,$00,$88,$88,$88,$88,$00,$88,$88,$88,$88,$00
        .db $88,$00,$00,$00,$88,$00,$88,$00,$00,$88,$00,$88,$88,$88,$88,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$08,$88,$88,$80,$00,$08,$88,$88,$80,$00,$88,$88,$88,$80,$00
        .db $88,$00,$00,$00,$88,$00,$88,$00,$00,$88,$00,$08,$88,$88,$80,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$01,$11,$11,$11,$11,$10,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$01,$11,$11,$11,$11,$11,$11,$10,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $99,$99,$99,$99,$99,$99,$11,$11,$11,$11,$11,$11,$11,$11,$11,$11
        .db $11,$11,$11,$11,$11,$11,$11,$11,$11,$11,$11,$11,$11,$11,$11,$10
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$09
        .db $99,$99,$99,$99,$99,$99,$11,$11,$11,$11,$11,$11,$11,$11,$11,$11
        .db $11,$11,$11,$11,$11,$11,$11,$11,$11,$11,$11,$11,$11,$11,$11,$11
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$01,$10,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$99
        .db $9E,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE
        .db $EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$11
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$01,$11,$11,$10
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$AA
        .db $EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE
        .db $EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$11
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$01,$11,$11,$11,$11,$11,$11
        .db $11,$11,$10,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$AA
        .db $EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE
        .db $EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$11,$10
        .db $00,$00,$00,$00,$00,$00,$00,$00,$01,$11,$11,$11,$11,$11,$11,$11
        .db $11,$11,$11,$10,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$AA
        .db $AE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE
        .db $EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$E1,$11,$00
        .db $00,$01,$11,$11,$11,$11,$11,$11,$11,$11,$1E,$EE,$EE,$EE,$EE,$EE
        .db $EE,$E1,$11,$11,$11,$11,$11,$11,$11,$11,$11,$00,$00,$00,$00,$0A
        .db $AA,$AA,$AA,$AA,$AA,$AE,$EE,$EE,$E1,$11,$11,$11,$11,$11,$11,$11
        .db $11,$11,$11,$11,$11,$11,$11,$11,$11,$11,$11,$11,$11,$11,$11,$00
        .db $00,$11,$11,$11,$11,$11,$11,$11,$11,$1E,$EE,$EE,$EE,$EE,$EE,$EE
        .db $EE,$EE,$E1,$11,$11,$11,$11,$11,$11,$11,$11,$10,$00,$00,$00,$00
        .db $AA,$AA,$AA,$AA,$AA,$AA,$EE,$EE,$11,$11,$11,$11,$11,$11,$11,$11
        .db $11,$11,$11,$11,$11,$11,$11,$11,$11,$11,$11,$11,$11,$11,$10,$00
        .db $00,$22,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$22,$22,$22,$22
        .db $EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$EE,$22,$00,$00,$00,$00
        .db $00,$00,$00,$00,$0A,$AA,$EE,$EE,$22,$20,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$22,$DD,$DD,$DD,$DD,$DD,$DD,$DD,$DD,$DD,$DD,$22,$22,$22,$22
        .db $DD,$DD,$DD,$DD,$DD,$DD,$DD,$DD,$DD,$DD,$DD,$22,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$AA,$DD,$DD,$22,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$22,$22,$22,$22,$22,$22,$22,$22,$22,$DD,$DD,$DD,$DD,$DD,$DD
        .db $DD,$DD,$22,$22,$22,$22,$22,$22,$22,$22,$22,$20,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$22,$DD,$DD,$22,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$02,$22,$22,$22,$22,$22,$22,$22,$22,$2D,$DD,$DD,$DD,$DD,$DD
        .db $DD,$D2,$22,$22,$22,$22,$22,$22,$22,$22,$22,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$22,$DD,$DD,$22,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$02,$22,$22,$22,$22,$22,$22
        .db $22,$22,$00,$22,$DD,$DD,$DD,$DD,$D2,$22,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$22,$DD,$DD,$22,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$22,$22,$22,$22,$22,$22
        .db $22,$22,$00,$22,$DD,$DD,$DD,$DD,$DD,$22,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$22,$DD,$DD,$22,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$02,$22,$22,$22,$22
        .db $20,$00,$00,$02,$22,$DD,$DD,$DD,$DD,$D2,$22,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$22,$DD,$DD,$22,$00,$00,$00,$00,$00,$00,$00
        .db $00,$09,$99,$99,$99,$00,$99,$00,$00,$00,$00,$09,$99,$99,$99,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$02,$22,$22,$20
        .db $00,$00,$00,$00,$22,$2D,$DD,$DD,$DD,$DD,$22,$20,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$22,$DD,$DD,$22,$00,$00,$00,$00,$00,$00,$00
        .db $00,$99,$99,$99,$99,$00,$99,$00,$00,$00,$00,$99,$99,$99,$99,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$55,$22,$22,$22,$DD,$DD,$22,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$22,$DD,$DD,$22,$00,$00,$00,$00,$00,$00,$00
        .db $00,$99,$00,$00,$00,$00,$99,$00,$00,$00,$00,$99,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$55,$33,$33,$33,$3D,$DD,$33,$30,$00,$00,$00
        .db $00,$00,$00,$00,$03,$33,$DD,$DD,$33,$30,$00,$00,$00,$00,$00,$00
        .db $00,$99,$00,$00,$00,$00,$99,$00,$00,$00,$00,$99,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$05,$55,$5D,$DD,$DD,$D3,$33,$33,$33,$33,$33,$33,$33
        .db $33,$33,$33,$33,$33,$33,$DD,$DD,$33,$33,$33,$30,$00,$00,$00,$00
        .db $00,$99,$99,$99,$00,$00,$99,$00,$00,$00,$00,$99,$99,$99,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$05,$55,$55,$DD,$DD,$DD,$DD,$33,$33,$33,$33,$33,$33,$33
        .db $33,$33,$33,$33,$33,$3D,$DD,$DD,$D3,$33,$33,$33,$00,$00,$00,$00
        .db $00,$AA,$AA,$AA,$00,$00,$AA,$00,$00,$00,$00,$AA,$AA,$AA,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$05,$55,$5C,$CC,$CC,$CC,$CC,$CC,$CC,$CC,$CC,$CC,$CC,$CC
        .db $CC,$CC,$CC,$CC,$CC,$CC,$CC,$CC,$CC,$CC,$C3,$33,$00,$00,$00,$00
        .db $00,$AA,$00,$00,$00,$00,$AA,$00,$00,$00,$00,$AA,$A0,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$06,$66,$66,$CC,$CC,$CC,$CC,$CC,$CC,$CC,$CC,$CC,$CC,$CC,$CC
        .db $CC,$CC,$CC,$CC,$CC,$CC,$CC,$CC,$CC,$CC,$CC,$33,$00,$00,$00,$00
        .db $00,$AA,$00,$00,$00,$00,$AA,$A0,$00,$00,$00,$AA,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$66,$66,$66,$CC,$CC,$33,$33,$33,$33,$33,$33,$33,$33,$CC,$CC
        .db $CC,$CC,$CC,$CC,$CC,$CC,$CC,$CC,$CC,$CC,$CC,$33,$00,$00,$00,$00
        .db $00,$AA,$AA,$AA,$AA,$00,$AA,$AA,$AA,$AA,$00,$AA,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$66,$66,$66,$CC,$CC,$33,$33,$33,$33,$33,$33,$33,$33,$CC,$CC
        .db $CC,$CC,$CC,$CC,$CC,$CC,$CC,$CC,$CC,$CC,$C3,$33,$00,$00,$00,$00
        .db $00,$0A,$AA,$AA,$AA,$00,$0A,$AA,$AA,$AA,$00,$AA,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$06,$66,$66,$CC,$CC,$CC,$CC,$CC,$CC,$CC,$CC,$CC,$CC,$CC,$CC
        .db $CC,$CC,$33,$33,$33,$33,$33,$33,$33,$33,$33,$33,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$06,$66,$6C,$CC,$CC,$CC,$CC,$CC,$CC,$CC,$CC,$CC,$CC,$CC
        .db $CC,$C4,$44,$44,$44,$44,$44,$44,$44,$44,$44,$40,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$04,$44,$44,$CC,$CC,$CC,$CC,$CC,$CC,$CC,$44,$44,$44,$44
        .db $44,$44,$40,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$04,$44,$4C,$CC,$CC,$CC,$CC,$CC,$C4,$44,$44,$44,$44
        .db $44,$44,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$04,$44,$44,$44,$44,$44,$44,$44,$40,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$44,$44,$44,$44,$44,$44,$44,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .page
PROJX:
        .db $4B,$4C,$4D,$4F,$50,$51,$52,$54,$55,$56,$57,$59,$5A,$5B,$5C,$5E
        .db $5F,$60,$61,$62,$64,$65,$66,$67,$69,$6A,$6B,$6C,$6E,$6F,$70,$71
        .db $73,$74,$75,$76,$78,$79,$7A,$7B,$7C,$7E,$7F,$80,$81,$83,$84,$85
        .db $86,$88,$89,$8A,$8B,$8D,$8E,$8F,$90,$91,$93,$94,$95,$95,$95,$95
        .db $95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95
        .db $95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95
        .db $95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95
        .db $95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$01,$02,$03,$05,$06,$07,$08,$09,$0B,$0C,$0D,$0E
        .db $10,$11,$12,$13,$15,$16,$17,$18,$1A,$1B,$1C,$1D,$1E,$20,$21,$22
        .db $23,$25,$26,$27,$28,$2A,$2B,$2C,$2D,$2F,$30,$31,$32,$34,$35,$36
        .db $37,$38,$3A,$3B,$3C,$3D,$3F,$40,$41,$42,$44,$45,$46,$47,$49,$4A
        .db $4B,$4C,$4D,$4E,$50,$51,$52,$53,$54,$55,$57,$58,$59,$5A,$5B,$5C
        .db $5D,$5F,$60,$61,$62,$63,$64,$66,$67,$68,$69,$6A,$6B,$6C,$6E,$6F
        .db $70,$71,$72,$73,$74,$76,$77,$78,$79,$7A,$7B,$7D,$7E,$7F,$80,$81
        .db $82,$83,$85,$86,$87,$88,$89,$8A,$8C,$8D,$8E,$8F,$90,$91,$92,$94
        .db $95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95
        .db $95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95
        .db $95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95
        .db $95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $01,$02,$04,$05,$06,$07,$08,$09,$0A,$0C,$0D,$0E,$0F,$10,$11,$13
        .db $14,$15,$16,$17,$18,$19,$1B,$1C,$1D,$1E,$1F,$20,$22,$23,$24,$25
        .db $26,$27,$28,$2A,$2B,$2C,$2D,$2E,$2F,$30,$32,$33,$34,$35,$36,$37
        .db $39,$3A,$3B,$3C,$3D,$3E,$3F,$41,$42,$43,$44,$45,$46,$48,$49,$4A
        .db $4B,$4C,$4D,$4E,$4F,$50,$51,$53,$54,$55,$56,$57,$58,$59,$5A,$5B
        .db $5C,$5D,$5E,$60,$61,$62,$63,$64,$65,$66,$67,$68,$69,$6A,$6B,$6C
        .db $6E,$6F,$70,$71,$72,$73,$74,$75,$76,$77,$78,$79,$7A,$7C,$7D,$7E
        .db $7F,$80,$81,$82,$83,$84,$85,$86,$87,$89,$8A,$8B,$8C,$8D,$8E,$8F
        .db $90,$91,$92,$93,$94,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95
        .db $95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95
        .db $95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95
        .db $95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$01,$02,$03,$04,$05
        .db $06,$07,$08,$09,$0A,$0B,$0C,$0D,$0F,$10,$11,$12,$13,$14,$15,$16
        .db $17,$18,$19,$1A,$1C,$1D,$1E,$1F,$20,$21,$22,$23,$24,$25,$26,$27
        .db $28,$2A,$2B,$2C,$2D,$2E,$2F,$30,$31,$32,$33,$34,$35,$36,$38,$39
        .db $3A,$3B,$3C,$3D,$3E,$3F,$40,$41,$42,$43,$45,$46,$47,$48,$49,$4A
        .db $4B,$4C,$4D,$4E,$4F,$50,$51,$52,$53,$54,$55,$56,$57,$58,$59,$5A
        .db $5B,$5C,$5D,$5E,$5F,$60,$61,$62,$63,$64,$65,$66,$67,$68,$69,$6A
        .db $6B,$6C,$6E,$6F,$70,$71,$72,$73,$74,$75,$76,$77,$78,$79,$7A,$7B
        .db $7C,$7D,$7E,$7F,$80,$81,$82,$83,$84,$85,$86,$87,$88,$89,$8A,$8B
        .db $8C,$8D,$8E,$8F,$90,$91,$92,$93,$94,$95,$95,$95,$95,$95,$95,$95
        .db $95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95
        .db $95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95
        .db $95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95,$95
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$01,$02,$03,$04,$05,$06,$07,$08,$09
        .db $0A,$0B,$0C,$0D,$0E,$0F,$10,$11,$12,$13,$14,$15,$16,$17,$18,$19
        .db $1A,$1B,$1C,$1D,$1E,$1F,$20,$21,$22,$23,$24,$25,$26,$27,$28,$2A
        .db $2B,$2C,$2D,$2E,$2F,$30,$31,$32,$33,$34,$35,$36,$37,$38,$39,$3A
        .db $3B,$3C,$3D,$3E,$3F,$40,$41,$42,$43,$44,$45,$46,$47,$48,$49,$4A
        .db $4C,$4D,$4E,$4F,$50,$51,$52,$53,$54,$55,$56,$57,$57,$58,$59,$5A
        .db $5B,$5C,$5D,$5E,$5F,$60,$61,$62,$63,$64,$65,$66,$67,$68,$69,$6A
        .db $6B,$6C,$6D,$6E,$6E,$6F,$70,$71,$72,$73,$74,$75,$76,$77,$78,$79
        .db $7A,$7B,$7C,$7D,$7E,$7F,$80,$81,$82,$83,$84,$85,$85,$86,$87,$88
        .db $89,$8A,$8B,$8C,$8D,$8E,$8F,$90,$91,$92,$93,$94,$95,$96,$97,$97
        .db $97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97
        .db $97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97
        .db $97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$01,$02,$03,$04,$05,$06,$07,$08,$09,$0A,$0B,$0C,$0D,$0E
        .db $0F,$10,$11,$12,$13,$13,$14,$15,$16,$17,$18,$19,$1A,$1B,$1C,$1D
        .db $1E,$1F,$20,$21,$22,$23,$24,$25,$26,$27,$28,$29,$2A,$2A,$2B,$2C
        .db $2D,$2E,$2F,$30,$31,$32,$33,$34,$35,$36,$37,$38,$39,$3A,$3B,$3C
        .db $3D,$3E,$3F,$40,$41,$41,$42,$43,$44,$45,$46,$47,$48,$49,$4A,$4B
        .db $4C,$4D,$4E,$4F,$50,$51,$51,$52,$53,$54,$55,$56,$57,$58,$59,$5A
        .db $5B,$5B,$5C,$5D,$5E,$5F,$60,$61,$62,$63,$64,$64,$65,$66,$67,$68
        .db $69,$6A,$6B,$6C,$6D,$6E,$6E,$6F,$70,$71,$72,$73,$74,$75,$76,$77
        .db $78,$78,$79,$7A,$7B,$7C,$7D,$7E,$7F,$80,$81,$81,$82,$83,$84,$85
        .db $86,$87,$88,$89,$8A,$8B,$8B,$8C,$8D,$8E,$8F,$90,$91,$92,$93,$94
        .db $95,$95,$96,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97
        .db $97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97
        .db $97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$01,$02,$03
        .db $03,$04,$05,$06,$07,$08,$09,$0A,$0B,$0C,$0D,$0D,$0E,$0F,$10,$11
        .db $12,$13,$14,$15,$16,$17,$17,$18,$19,$1A,$1B,$1C,$1D,$1E,$1F,$20
        .db $20,$21,$22,$23,$24,$25,$26,$27,$28,$29,$2A,$2A,$2B,$2C,$2D,$2E
        .db $2F,$30,$31,$32,$33,$34,$34,$35,$36,$37,$38,$39,$3A,$3B,$3C,$3D
        .db $3D,$3E,$3F,$40,$41,$42,$43,$44,$45,$46,$47,$47,$48,$49,$4A,$4B
        .db $4C,$4D,$4E,$4F,$4F,$50,$51,$52,$53,$54,$55,$55,$56,$57,$58,$59
        .db $5A,$5B,$5B,$5C,$5D,$5E,$5F,$60,$61,$62,$62,$63,$64,$65,$66,$67
        .db $68,$68,$69,$6A,$6B,$6C,$6D,$6E,$6E,$6F,$70,$71,$72,$73,$74,$74
        .db $75,$76,$77,$78,$79,$7A,$7A,$7B,$7C,$7D,$7E,$7F,$80,$81,$81,$82
        .db $83,$84,$85,$86,$87,$87,$88,$89,$8A,$8B,$8C,$8D,$8D,$8E,$8F,$90
        .db $91,$92,$93,$93,$94,$95,$96,$97,$97,$97,$97,$97,$97,$97,$97,$97
        .db $97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97
        .db $97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$01,$02,$03,$04,$05,$05,$06
        .db $07,$08,$09,$0A,$0B,$0B,$0C,$0D,$0E,$0F,$10,$11,$11,$12,$13,$14
        .db $15,$16,$17,$17,$18,$19,$1A,$1B,$1C,$1D,$1E,$1E,$1F,$20,$21,$22
        .db $23,$24,$24,$25,$26,$27,$28,$29,$2A,$2A,$2B,$2C,$2D,$2E,$2F,$30
        .db $30,$31,$32,$33,$34,$35,$36,$36,$37,$38,$39,$3A,$3B,$3C,$3D,$3D
        .db $3E,$3F,$40,$41,$42,$43,$43,$44,$45,$46,$47,$48,$49,$49,$4A,$4B
        .db $4C,$4D,$4E,$4E,$4F,$50,$51,$52,$53,$53,$54,$55,$56,$57,$57,$58
        .db $59,$5A,$5B,$5C,$5C,$5D,$5E,$5F,$60,$60,$61,$62,$63,$64,$65,$65
        .db $66,$67,$68,$69,$69,$6A,$6B,$6C,$6D,$6E,$6E,$6F,$70,$71,$72,$73
        .db $73,$74,$75,$76,$77,$77,$78,$79,$7A,$7B,$7C,$7C,$7D,$7E,$7F,$80
        .db $80,$81,$82,$83,$84,$85,$85,$86,$87,$88,$89,$89,$8A,$8B,$8C,$8D
        .db $8E,$8E,$8F,$90,$91,$92,$92,$93,$94,$95,$96,$97,$97,$97,$97,$97
        .db $97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97
        .db $97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97,$97
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$01,$01,$02,$03,$04,$05,$06,$06,$07,$08,$09,$0A
        .db $0A,$0B,$0C,$0D,$0E,$0F,$0F,$10,$11,$12,$13,$13,$14,$15,$16,$17
        .db $18,$18,$19,$1A,$1B,$1C,$1C,$1D,$1E,$1F,$20,$21,$21,$22,$23,$24
        .db $25,$25,$26,$27,$28,$29,$2A,$2A,$2B,$2C,$2D,$2E,$2F,$2F,$30,$31
        .db $32,$33,$33,$34,$35,$36,$37,$38,$38,$39,$3A,$3B,$3C,$3C,$3D,$3E
        .db $3F,$40,$41,$41,$42,$43,$44,$45,$45,$46,$47,$48,$49,$4A,$4A,$4B
        .db $4D,$4E,$4F,$4F,$50,$51,$52,$52,$53,$54,$55,$56,$56,$57,$58,$59
        .db $5A,$5A,$5B,$5C,$5D,$5D,$5E,$5F,$60,$61,$61,$62,$63,$64,$64,$65
        .db $66,$67,$68,$68,$69,$6A,$6B,$6B,$6C,$6D,$6E,$6F,$6F,$70,$71,$72
        .db $73,$73,$74,$75,$76,$76,$77,$78,$79,$7A,$7A,$7B,$7C,$7D,$7D,$7E
        .db $7F,$80,$81,$81,$82,$83,$84,$84,$85,$86,$87,$88,$88,$89,$8A,$8B
        .db $8C,$8C,$8D,$8E,$8F,$8F,$90,$91,$92,$93,$93,$94,$95,$96,$96,$97
        .db $98,$98,$98,$98,$98,$98,$98,$98,$98,$98,$98,$98,$98,$98,$98,$98
        .db $98,$98,$98,$98,$98,$98,$98,$98,$98,$98,$98,$98,$98,$98,$98,$98
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$01
        .db $02,$03,$04,$04,$05,$06,$07,$07,$08,$09,$0A,$0B,$0B,$0C,$0D,$0E
        .db $0E,$0F,$10,$11,$12,$12,$13,$14,$15,$16,$16,$17,$18,$19,$19,$1A
        .db $1B,$1C,$1D,$1D,$1E,$1F,$20,$20,$21,$22,$23,$24,$24,$25,$26,$27
        .db $27,$28,$29,$2A,$2B,$2B,$2C,$2D,$2E,$2F,$2F,$30,$31,$32,$32,$33
        .db $34,$35,$36,$36,$37,$38,$39,$39,$3A,$3B,$3C,$3D,$3D,$3E,$3F,$40
        .db $40,$41,$42,$43,$44,$44,$45,$46,$47,$48,$48,$49,$4A,$4B,$4B,$4C
        .db $4D,$4E,$4E,$4F,$50,$51,$51,$52,$53,$54,$54,$55,$56,$57,$57,$58
        .db $59,$5A,$5A,$5B,$5C,$5D,$5D,$5E,$5F,$60,$60,$61,$62,$63,$63,$64
        .db $65,$66,$66,$67,$68,$69,$69,$6A,$6B,$6C,$6C,$6D,$6E,$6F,$6F,$70
        .db $71,$72,$72,$73,$74,$75,$75,$76,$77,$78,$78,$79,$7A,$7B,$7B,$7C
        .db $7D,$7E,$7E,$7F,$80,$81,$81,$82,$83,$84,$84,$85,$86,$87,$87,$88
        .db $89,$8A,$8A,$8B,$8C,$8D,$8D,$8E,$8F,$90,$90,$91,$92,$92,$93,$94
        .db $95,$95,$96,$97,$98,$98,$98,$98,$98,$98,$98,$98,$98,$98,$98,$98
        .db $98,$98,$98,$98,$98,$98,$98,$98,$98,$98,$98,$98,$98,$98,$98,$98
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$01,$02,$02,$03,$04,$05
        .db $05,$06,$07,$08,$08,$09,$0A,$0A,$0B,$0C,$0D,$0D,$0E,$0F,$10,$10
        .db $11,$12,$13,$13,$14,$15,$16,$16,$17,$18,$19,$19,$1A,$1B,$1C,$1C
        .db $1D,$1E,$1F,$1F,$20,$21,$22,$22,$23,$24,$25,$25,$26,$27,$28,$28
        .db $29,$2A,$2B,$2B,$2C,$2D,$2E,$2E,$2F,$30,$31,$31,$32,$33,$34,$34
        .db $35,$36,$37,$37,$38,$39,$3A,$3A,$3B,$3C,$3D,$3D,$3E,$3F,$40,$40
        .db $41,$42,$43,$43,$44,$45,$46,$46,$47,$48,$49,$49,$4A,$4B,$4C,$4C
        .db $4D,$4E,$4E,$4F,$50,$51,$51,$52,$53,$53,$54,$55,$56,$56,$57,$58
        .db $58,$59,$5A,$5B,$5B,$5C,$5D,$5D,$5E,$5F,$60,$60,$61,$62,$62,$63
        .db $64,$65,$65,$66,$67,$67,$68,$69,$6A,$6A,$6B,$6C,$6C,$6D,$6E,$6F
        .db $6F,$70,$71,$72,$72,$73,$74,$74,$75,$76,$77,$77,$78,$79,$79,$7A
        .db $7B,$7C,$7C,$7D,$7E,$7E,$7F,$80,$81,$81,$82,$83,$83,$84,$85,$86
        .db $86,$87,$88,$88,$89,$8A,$8B,$8B,$8C,$8D,$8D,$8E,$8F,$90,$90,$91
        .db $92,$92,$93,$94,$95,$95,$96,$97,$97,$98,$98,$98,$98,$98,$98,$98
        .db $98,$98,$98,$98,$98,$98,$98,$98,$98,$98,$98,$98,$98,$98,$98,$98
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$01,$02,$03,$03,$04,$05,$05,$06,$07,$08
        .db $08,$09,$0A,$0A,$0B,$0C,$0D,$0D,$0E,$0F,$0F,$10,$11,$12,$12,$13
        .db $14,$14,$15,$16,$17,$17,$18,$19,$19,$1A,$1B,$1C,$1C,$1D,$1E,$1E
        .db $1F,$20,$21,$21,$22,$23,$23,$24,$25,$26,$26,$27,$28,$28,$29,$2A
        .db $2B,$2B,$2C,$2D,$2E,$2E,$2F,$30,$30,$31,$32,$33,$33,$34,$35,$35
        .db $36,$37,$38,$38,$39,$3A,$3A,$3B,$3C,$3D,$3D,$3E,$3F,$3F,$40,$41
        .db $42,$42,$43,$44,$44,$45,$46,$47,$47,$48,$49,$49,$4A,$4B,$4C,$4C
        .db $4D,$4E,$4E,$4F,$50,$50,$51,$52,$52,$53,$54,$55,$55,$56,$57,$57
        .db $58,$59,$59,$5A,$5B,$5B,$5C,$5D,$5D,$5E,$5F,$60,$60,$61,$62,$62
        .db $63,$64,$64,$65,$66,$66,$67,$68,$68,$69,$6A,$6B,$6B,$6C,$6D,$6D
        .db $6E,$6F,$6F,$70,$71,$71,$72,$73,$73,$74,$75,$76,$76,$77,$78,$78
        .db $79,$7A,$7A,$7B,$7C,$7C,$7D,$7E,$7E,$7F,$80,$81,$81,$82,$83,$83
        .db $84,$85,$85,$86,$87,$87,$88,$89,$89,$8A,$8B,$8C,$8C,$8D,$8E,$8E
        .db $8F,$90,$90,$91,$92,$92,$93,$94,$94,$95,$96,$96,$97,$98,$98,$98
        .db $98,$98,$98,$98,$98,$98,$98,$98,$98,$98,$98,$98,$98,$98,$98,$98
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$01,$01,$02,$03,$04,$04,$05,$06,$06,$07,$08,$08,$09,$0A,$0A
        .db $0B,$0C,$0C,$0D,$0E,$0E,$0F,$10,$11,$11,$12,$13,$13,$14,$15,$15
        .db $16,$17,$17,$18,$19,$19,$1A,$1B,$1C,$1C,$1D,$1E,$1E,$1F,$20,$20
        .db $21,$22,$22,$23,$24,$24,$25,$26,$27,$27,$28,$29,$29,$2A,$2B,$2B
        .db $2C,$2D,$2D,$2E,$2F,$2F,$30,$31,$32,$32,$33,$34,$34,$35,$36,$36
        .db $37,$38,$38,$39,$3A,$3A,$3B,$3C,$3D,$3D,$3E,$3F,$3F,$40,$41,$41
        .db $42,$43,$43,$44,$45,$45,$46,$47,$48,$48,$49,$4A,$4A,$4B,$4C,$4C
        .db $4E,$4F,$4F,$50,$51,$51,$52,$53,$53,$54,$55,$55,$56,$57,$57,$58
        .db $59,$59,$5A,$5B,$5B,$5C,$5D,$5D,$5E,$5F,$5F,$60,$60,$61,$62,$62
        .db $63,$64,$64,$65,$66,$66,$67,$68,$68,$69,$6A,$6A,$6B,$6C,$6C,$6D
        .db $6E,$6E,$6F,$70,$70,$71,$72,$72,$73,$74,$74,$75,$76,$76,$77,$78
        .db $78,$79,$7A,$7A,$7B,$7C,$7C,$7D,$7E,$7E,$7F,$80,$80,$81,$81,$82
        .db $83,$83,$84,$85,$85,$86,$87,$87,$88,$89,$89,$8A,$8B,$8B,$8C,$8D
        .db $8D,$8E,$8F,$8F,$90,$91,$91,$92,$93,$93,$94,$95,$95,$96,$97,$97
        .db $98,$99,$99,$9A,$9A,$9A,$9A,$9A,$9A,$9A,$9A,$9A,$9A,$9A,$9A,$9A
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$01,$01,$02,$03,$03
        .db $04,$05,$05,$06,$07,$07,$08,$09,$09,$0A,$0B,$0B,$0C,$0D,$0D,$0E
        .db $0F,$0F,$10,$11,$11,$12,$13,$13,$14,$15,$15,$16,$17,$17,$18,$19
        .db $19,$1A,$1B,$1B,$1C,$1C,$1D,$1E,$1E,$1F,$20,$20,$21,$22,$22,$23
        .db $24,$24,$25,$26,$26,$27,$28,$28,$29,$2A,$2A,$2B,$2C,$2C,$2D,$2E
        .db $2E,$2F,$30,$30,$31,$32,$32,$33,$34,$34,$35,$36,$36,$37,$38,$38
        .db $39,$3A,$3A,$3B,$3C,$3C,$3D,$3D,$3E,$3F,$3F,$40,$41,$41,$42,$43
        .db $43,$44,$45,$45,$46,$47,$47,$48,$49,$49,$4A,$4B,$4B,$4C,$4D,$4D
        .db $4E,$4F,$4F,$50,$51,$51,$52,$52,$53,$54,$54,$55,$56,$56,$57,$58
        .db $58,$59,$59,$5A,$5B,$5B,$5C,$5D,$5D,$5E,$5F,$5F,$60,$60,$61,$62
        .db $62,$63,$64,$64,$65,$66,$66,$67,$67,$68,$69,$69,$6A,$6B,$6B,$6C
        .db $6D,$6D,$6E,$6E,$6F,$70,$70,$71,$72,$72,$73,$73,$74,$75,$75,$76
        .db $77,$77,$78,$79,$79,$7A,$7A,$7B,$7C,$7C,$7D,$7E,$7E,$7F,$80,$80
        .db $81,$81,$82,$83,$83,$84,$85,$85,$86,$87,$87,$88,$88,$89,$8A,$8A
        .db $8B,$8C,$8C,$8D,$8E,$8E,$8F,$8F,$90,$91,$91,$92,$93,$93,$94,$95
        .db $95,$96,$96,$97,$98,$98,$99,$9A,$9A,$9A,$9A,$9A,$9A,$9A,$9A,$9A
        .db $00,$00,$00,$00,$00,$00,$00,$01,$02,$02,$03,$04,$04,$05,$06,$06
        .db $07,$07,$08,$09,$09,$0A,$0B,$0B,$0C,$0D,$0D,$0E,$0E,$0F,$10,$10
        .db $11,$12,$12,$13,$14,$14,$15,$15,$16,$17,$17,$18,$19,$19,$1A,$1B
        .db $1B,$1C,$1C,$1D,$1E,$1E,$1F,$20,$20,$21,$22,$22,$23,$23,$24,$25
        .db $25,$26,$27,$27,$28,$29,$29,$2A,$2A,$2B,$2C,$2C,$2D,$2E,$2E,$2F
        .db $2F,$30,$31,$31,$32,$33,$33,$34,$35,$35,$36,$36,$37,$38,$38,$39
        .db $3A,$3A,$3B,$3C,$3C,$3D,$3D,$3E,$3F,$3F,$40,$41,$41,$42,$43,$43
        .db $44,$44,$45,$46,$46,$47,$48,$48,$49,$4A,$4A,$4B,$4B,$4C,$4D,$4D
        .db $4E,$4F,$4F,$50,$50,$51,$52,$52,$53,$54,$54,$55,$55,$56,$57,$57
        .db $58,$58,$59,$5A,$5A,$5B,$5B,$5C,$5D,$5D,$5E,$5F,$5F,$60,$60,$61
        .db $62,$62,$63,$63,$64,$65,$65,$66,$67,$67,$68,$68,$69,$6A,$6A,$6B
        .db $6B,$6C,$6D,$6D,$6E,$6E,$6F,$70,$70,$71,$72,$72,$73,$73,$74,$75
        .db $75,$76,$76,$77,$78,$78,$79,$79,$7A,$7B,$7B,$7C,$7D,$7D,$7E,$7E
        .db $7F,$80,$80,$81,$81,$82,$83,$83,$84,$85,$85,$86,$86,$87,$88,$88
        .db $89,$89,$8A,$8B,$8B,$8C,$8C,$8D,$8E,$8E,$8F,$90,$90,$91,$91,$92
        .db $93,$93,$94,$94,$95,$96,$96,$97,$98,$98,$99,$99,$9A,$9A,$9A,$9A
        .db $00,$00,$01,$01,$02,$03,$03,$04,$04,$05,$06,$06,$07,$08,$08,$09
        .db $09,$0A,$0B,$0B,$0C,$0C,$0D,$0E,$0E,$0F,$10,$10,$11,$11,$12,$13
        .db $13,$14,$14,$15,$16,$16,$17,$17,$18,$19,$19,$1A,$1B,$1B,$1C,$1C
        .db $1D,$1E,$1E,$1F,$1F,$20,$21,$21,$22,$23,$23,$24,$24,$25,$26,$26
        .db $27,$27,$28,$29,$29,$2A,$2A,$2B,$2C,$2C,$2D,$2E,$2E,$2F,$2F,$30
        .db $31,$31,$32,$32,$33,$34,$34,$35,$35,$36,$37,$37,$38,$39,$39,$3A
        .db $3A,$3B,$3C,$3C,$3D,$3D,$3E,$3F,$3F,$40,$41,$41,$42,$42,$43,$44
        .db $44,$45,$45,$46,$47,$47,$48,$48,$49,$4A,$4A,$4B,$4C,$4C,$4D,$4D
        .db $4E,$4F,$4F,$50,$50,$51,$52,$52,$53,$53,$54,$55,$55,$56,$56,$57
        .db $57,$58,$59,$59,$5A,$5A,$5B,$5C,$5C,$5D,$5D,$5E,$5F,$5F,$60,$60
        .db $61,$62,$62,$63,$63,$64,$64,$65,$66,$66,$67,$67,$68,$69,$69,$6A
        .db $6A,$6B,$6C,$6C,$6D,$6D,$6E,$6F,$6F,$70,$70,$71,$71,$72,$73,$73
        .db $74,$74,$75,$76,$76,$77,$77,$78,$79,$79,$7A,$7A,$7B,$7C,$7C,$7D
        .db $7D,$7E,$7E,$7F,$80,$80,$81,$81,$82,$83,$83,$84,$84,$85,$86,$86
        .db $87,$87,$88,$89,$89,$8A,$8A,$8B,$8B,$8C,$8D,$8D,$8E,$8E,$8F,$90
        .db $90,$91,$91,$92,$93,$93,$94,$94,$95,$96,$96,$97,$97,$98,$99,$99
        .db $02,$03,$03,$04,$05,$05,$06,$06,$07,$08,$08,$09,$09,$0A,$0B,$0B
        .db $0C,$0C,$0D,$0E,$0E,$0F,$0F,$10,$11,$11,$12,$12,$13,$13,$14,$15
        .db $15,$16,$16,$17,$18,$18,$19,$19,$1A,$1B,$1B,$1C,$1C,$1D,$1E,$1E
        .db $1F,$1F,$20,$20,$21,$22,$22,$23,$23,$24,$25,$25,$26,$26,$27,$28
        .db $28,$29,$29,$2A,$2B,$2B,$2C,$2C,$2D,$2D,$2E,$2F,$2F,$30,$30,$31
        .db $32,$32,$33,$33,$34,$35,$35,$36,$36,$37,$38,$38,$39,$39,$3A,$3A
        .db $3B,$3C,$3C,$3D,$3D,$3E,$3F,$3F,$40,$40,$41,$42,$42,$43,$43,$44
        .db $45,$45,$46,$46,$47,$47,$48,$49,$49,$4A,$4A,$4B,$4C,$4C,$4D,$4D
        .page
PROJY:
        .db $6E,$70,$73,$75,$78,$7A,$7D,$7F,$82,$84,$87,$89,$8C,$8E,$91,$93
        .db $96,$98,$9B,$9D,$9F,$A2,$A4,$A7,$A9,$AC,$AE,$B1,$B3,$B6,$B8,$BB
        .db $BD,$C0,$C2,$C5,$C7,$C9,$CC,$CE,$D1,$D3,$D6,$D8,$DB,$DB,$DB,$DB
        .db $DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB
        .db $DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB
        .db $DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB
        .db $DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB
        .db $DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$01,$04,$06,$09,$0B,$0E,$10,$13,$15,$17,$1A,$1C
        .db $1F,$21,$24,$26,$29,$2B,$2E,$30,$33,$35,$38,$3A,$3D,$3F,$41,$44
        .db $46,$49,$4B,$4E,$50,$53,$55,$58,$5A,$5D,$5F,$62,$64,$67,$69,$6C
        .db $6E,$70,$73,$75,$77,$7A,$7C,$7E,$80,$83,$85,$87,$8A,$8C,$8E,$91
        .db $93,$95,$97,$9A,$9C,$9E,$A1,$A3,$A5,$A8,$AA,$AC,$AF,$B1,$B3,$B5
        .db $B8,$BA,$BC,$BF,$C1,$C3,$C6,$C8,$CA,$CD,$CF,$D1,$D3,$D6,$D8,$DA
        .db $DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB
        .db $DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB
        .db $DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB
        .db $DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB
        .db $DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$02,$04,$06,$09,$0B,$0D,$0F,$12,$14,$16,$19,$1B,$1D,$20,$22
        .db $24,$27,$29,$2B,$2D,$30,$32,$34,$37,$39,$3B,$3E,$40,$42,$45,$47
        .db $49,$4B,$4E,$50,$52,$55,$57,$59,$5C,$5E,$60,$62,$65,$67,$69,$6C
        .db $6E,$70,$72,$74,$77,$79,$7B,$7D,$7F,$81,$84,$86,$88,$8A,$8C,$8E
        .db $91,$93,$95,$97,$99,$9B,$9D,$A0,$A2,$A4,$A6,$A8,$AA,$AD,$AF,$B1
        .db $B3,$B5,$B7,$BA,$BC,$BE,$C0,$C2,$C4,$C7,$C9,$CB,$CD,$CF,$D1,$D3
        .db $D6,$D8,$DA,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB
        .db $DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB
        .db $DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB
        .db $DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB
        .db $DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$02,$04
        .db $06,$09,$0B,$0D,$0F,$11,$13,$15,$18,$1A,$1C,$1E,$20,$22,$25,$27
        .db $29,$2B,$2D,$2F,$32,$34,$36,$38,$3A,$3C,$3F,$41,$43,$45,$47,$49
        .db $4B,$4E,$50,$52,$54,$56,$58,$5B,$5D,$5F,$61,$63,$65,$68,$6A,$6C
        .db $6E,$70,$72,$74,$76,$78,$7A,$7C,$7E,$80,$82,$84,$86,$88,$8A,$8C
        .db $8E,$91,$93,$95,$97,$99,$9B,$9D,$9F,$A1,$A3,$A5,$A7,$A9,$AB,$AD
        .db $AF,$B1,$B3,$B5,$B7,$B9,$BB,$BD,$BF,$C1,$C3,$C5,$C7,$C9,$CB,$CD
        .db $CF,$D1,$D3,$D6,$D8,$DA,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB
        .db $DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB
        .db $DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB
        .db $DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB
        .db $DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB,$DB
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$02,$04,$06,$09,$0B
        .db $0D,$0F,$11,$13,$15,$17,$19,$1B,$1D,$1F,$21,$23,$25,$27,$29,$2B
        .db $2D,$2F,$31,$33,$35,$37,$39,$3B,$3D,$3F,$41,$43,$45,$47,$49,$4B
        .db $4E,$50,$52,$54,$56,$58,$5A,$5C,$5E,$60,$62,$64,$66,$68,$6A,$6C
        .db $70,$72,$74,$76,$78,$7A,$7B,$7D,$7F,$81,$83,$85,$87,$89,$8B,$8D
        .db $8F,$91,$92,$94,$96,$98,$9A,$9C,$9E,$A0,$A2,$A4,$A6,$A8,$A9,$AB
        .db $AD,$AF,$B1,$B3,$B5,$B7,$B9,$BB,$BD,$BF,$C0,$C2,$C4,$C6,$C8,$CA
        .db $CC,$CE,$D0,$D2,$D4,$D6,$D7,$D9,$DB,$DD,$DF,$DF,$DF,$DF,$DF,$DF
        .db $DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF
        .db $DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF
        .db $DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF
        .db $DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$01,$03,$05,$07,$09,$0A,$0C,$0E,$10,$12
        .db $14,$16,$18,$1A,$1C,$1E,$20,$21,$23,$25,$27,$29,$2B,$2D,$2F,$31
        .db $33,$35,$37,$38,$3A,$3C,$3E,$40,$42,$44,$46,$48,$4A,$4C,$4E,$4F
        .db $51,$53,$55,$57,$59,$5B,$5D,$5F,$61,$63,$65,$66,$68,$6A,$6C,$6E
        .db $70,$72,$74,$75,$77,$79,$7B,$7D,$7F,$80,$82,$84,$86,$88,$89,$8B
        .db $8D,$8F,$91,$92,$94,$96,$98,$9A,$9C,$9D,$9F,$A1,$A3,$A5,$A6,$A8
        .db $AA,$AC,$AE,$AF,$B1,$B3,$B5,$B7,$B9,$BA,$BC,$BE,$C0,$C2,$C3,$C5
        .db $C7,$C9,$CB,$CC,$CE,$D0,$D2,$D4,$D6,$D7,$D9,$DB,$DD,$DF,$DF,$DF
        .db $DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF
        .db $DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF
        .db $DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF
        .db $DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$01,$03,$05,$07,$09,$0A,$0C,$0E,$10,$12,$14,$15,$17
        .db $19,$1B,$1D,$1E,$20,$22,$24,$26,$27,$29,$2B,$2D,$2F,$31,$32,$34
        .db $36,$38,$3A,$3B,$3D,$3F,$41,$43,$44,$46,$48,$4A,$4C,$4E,$4F,$51
        .db $53,$55,$57,$58,$5A,$5C,$5E,$60,$61,$63,$65,$67,$69,$6B,$6C,$6E
        .db $70,$72,$73,$75,$77,$79,$7A,$7C,$7E,$7F,$81,$83,$85,$86,$88,$8A
        .db $8C,$8D,$8F,$91,$92,$94,$96,$98,$99,$9B,$9D,$9E,$A0,$A2,$A4,$A5
        .db $A7,$A9,$AB,$AC,$AE,$B0,$B1,$B3,$B5,$B7,$B8,$BA,$BC,$BD,$BF,$C1
        .db $C3,$C4,$C6,$C8,$CA,$CB,$CD,$CF,$D0,$D2,$D4,$D6,$D7,$D9,$DB,$DC
        .db $DE,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF
        .db $DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF
        .db $DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF
        .db $DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $02,$04,$05,$07,$09,$0A,$0C,$0E,$10,$11,$13,$15,$16,$18,$1A,$1C
        .db $1D,$1F,$21,$23,$24,$26,$28,$29,$2B,$2D,$2F,$30,$32,$34,$35,$37
        .db $39,$3B,$3C,$3E,$40,$42,$43,$45,$47,$48,$4A,$4C,$4E,$4F,$51,$53
        .db $54,$56,$58,$5A,$5B,$5D,$5F,$61,$62,$64,$66,$67,$69,$6B,$6D,$6E
        .db $70,$72,$73,$75,$77,$78,$7A,$7B,$7D,$7F,$80,$82,$84,$85,$87,$89
        .db $8A,$8C,$8D,$8F,$91,$92,$94,$96,$97,$99,$9B,$9C,$9E,$A0,$A1,$A3
        .db $A4,$A6,$A8,$A9,$AB,$AD,$AE,$B0,$B2,$B3,$B5,$B6,$B8,$BA,$BB,$BD
        .db $BF,$C0,$C2,$C4,$C5,$C7,$C8,$CA,$CC,$CD,$CF,$D1,$D2,$D4,$D6,$D7
        .db $D9,$DB,$DC,$DE,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF
        .db $DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF
        .db $DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF
        .db $DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF,$DF
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$01,$02,$04,$05
        .db $07,$09,$0A,$0C,$0E,$0F,$11,$13,$14,$16,$18,$19,$1B,$1C,$1E,$20
        .db $21,$23,$25,$26,$28,$2A,$2B,$2D,$2E,$30,$32,$33,$35,$37,$38,$3A
        .db $3C,$3D,$3F,$40,$42,$44,$45,$47,$49,$4A,$4C,$4E,$4F,$51,$53,$54
        .db $56,$57,$59,$5B,$5C,$5E,$60,$61,$63,$65,$66,$68,$69,$6B,$6D,$6E
        .db $71,$73,$74,$76,$77,$79,$7A,$7C,$7E,$7F,$81,$82,$84,$85,$87,$88
        .db $8A,$8C,$8D,$8F,$90,$92,$93,$95,$97,$98,$9A,$9B,$9D,$9E,$A0,$A1
        .db $A3,$A5,$A6,$A8,$A9,$AB,$AC,$AE,$B0,$B1,$B3,$B4,$B6,$B7,$B9,$BA
        .db $BC,$BE,$BF,$C1,$C2,$C4,$C5,$C7,$C9,$CA,$CC,$CD,$CF,$D0,$D2,$D3
        .db $D5,$D7,$D8,$DA,$DB,$DD,$DE,$E0,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1
        .db $E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1
        .db $E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1
        .db $E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$02,$04,$05,$07,$08,$0A,$0B
        .db $0D,$0F,$10,$12,$13,$15,$16,$18,$19,$1B,$1D,$1E,$20,$21,$23,$24
        .db $26,$28,$29,$2B,$2C,$2E,$2F,$31,$32,$34,$36,$37,$39,$3A,$3C,$3D
        .db $3F,$41,$42,$44,$45,$47,$48,$4A,$4B,$4D,$4F,$50,$52,$53,$55,$56
        .db $58,$5A,$5B,$5D,$5E,$60,$61,$63,$64,$66,$68,$69,$6B,$6C,$6E,$6F
        .db $71,$72,$74,$75,$77,$78,$7A,$7B,$7D,$7E,$80,$81,$83,$84,$86,$87
        .db $89,$8A,$8C,$8D,$8F,$90,$92,$93,$95,$96,$98,$99,$9B,$9C,$9E,$9F
        .db $A1,$A2,$A4,$A5,$A7,$A8,$AA,$AB,$AD,$AE,$B0,$B1,$B3,$B4,$B6,$B7
        .db $B9,$BA,$BC,$BD,$BF,$C0,$C2,$C3,$C5,$C6,$C8,$C9,$CB,$CC,$CE,$CF
        .db $D1,$D2,$D4,$D5,$D7,$D8,$DA,$DB,$DD,$DE,$E0,$E1,$E1,$E1,$E1,$E1
        .db $E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1
        .db $E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1
        .db $E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$01,$02,$04,$05,$07,$08,$0A,$0B,$0D,$0E,$10
        .db $11,$13,$14,$16,$17,$19,$1A,$1C,$1D,$1F,$20,$22,$23,$25,$26,$28
        .db $29,$2B,$2C,$2E,$2F,$31,$32,$34,$35,$37,$38,$3A,$3B,$3D,$3E,$40
        .db $41,$43,$44,$46,$47,$49,$4A,$4C,$4D,$4F,$50,$52,$53,$55,$56,$58
        .db $59,$5B,$5C,$5E,$5F,$61,$62,$64,$65,$67,$68,$6A,$6B,$6D,$6E,$70
        .db $71,$72,$74,$75,$77,$78,$7A,$7B,$7C,$7E,$7F,$81,$82,$84,$85,$86
        .db $88,$89,$8B,$8C,$8E,$8F,$90,$92,$93,$95,$96,$98,$99,$9B,$9C,$9D
        .db $9F,$A0,$A2,$A3,$A5,$A6,$A7,$A9,$AA,$AC,$AD,$AF,$B0,$B1,$B3,$B4
        .db $B6,$B7,$B9,$BA,$BB,$BD,$BE,$C0,$C1,$C3,$C4,$C5,$C7,$C8,$CA,$CB
        .db $CD,$CE,$CF,$D1,$D2,$D4,$D5,$D7,$D8,$DA,$DB,$DC,$DE,$DF,$E1,$E1
        .db $E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1
        .db $E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1
        .db $E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$01,$03,$04,$06,$07,$08,$0A,$0B,$0D,$0E,$10,$11,$13,$14
        .db $15,$17,$18,$1A,$1B,$1D,$1E,$1F,$21,$22,$24,$25,$27,$28,$29,$2B
        .db $2C,$2E,$2F,$31,$32,$33,$35,$36,$38,$39,$3B,$3C,$3D,$3F,$40,$42
        .db $43,$45,$46,$47,$49,$4A,$4C,$4D,$4F,$50,$52,$53,$54,$56,$57,$59
        .db $5A,$5C,$5D,$5E,$60,$61,$63,$64,$66,$67,$68,$6A,$6B,$6D,$6E,$70
        .db $71,$72,$74,$75,$76,$78,$79,$7B,$7C,$7D,$7F,$80,$81,$83,$84,$86
        .db $87,$88,$8A,$8B,$8C,$8E,$8F,$91,$92,$93,$95,$96,$97,$99,$9A,$9C
        .db $9D,$9E,$A0,$A1,$A2,$A4,$A5,$A7,$A8,$A9,$AB,$AC,$AD,$AF,$B0,$B2
        .db $B3,$B4,$B6,$B7,$B8,$BA,$BB,$BD,$BE,$BF,$C1,$C2,$C3,$C5,$C6,$C8
        .db $C9,$CA,$CC,$CD,$CE,$D0,$D1,$D3,$D4,$D5,$D7,$D8,$D9,$DB,$DC,$DE
        .db $DF,$E0,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1
        .db $E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1
        .db $E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1,$E1
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$02
        .db $03,$04,$06,$07,$09,$0A,$0B,$0D,$0E,$0F,$11,$12,$14,$15,$16,$18
        .db $19,$1A,$1C,$1D,$1F,$20,$21,$23,$24,$25,$27,$28,$2A,$2B,$2C,$2E
        .db $2F,$30,$32,$33,$35,$36,$37,$39,$3A,$3B,$3D,$3E,$40,$41,$42,$44
        .db $45,$46,$48,$49,$4B,$4C,$4D,$4F,$50,$51,$53,$54,$56,$57,$58,$5A
        .db $5B,$5C,$5E,$5F,$61,$62,$63,$65,$66,$67,$69,$6A,$6C,$6D,$6E,$70
        .db $73,$74,$76,$77,$78,$7A,$7B,$7C,$7E,$7F,$80,$82,$83,$84,$85,$87
        .db $88,$89,$8B,$8C,$8D,$8F,$90,$91,$93,$94,$95,$97,$98,$99,$9B,$9C
        .db $9D,$9F,$A0,$A1,$A3,$A4,$A5,$A6,$A8,$A9,$AA,$AC,$AD,$AE,$B0,$B1
        .db $B2,$B4,$B5,$B6,$B8,$B9,$BA,$BC,$BD,$BE,$C0,$C1,$C2,$C4,$C5,$C6
        .db $C8,$C9,$CA,$CB,$CD,$CE,$CF,$D1,$D2,$D3,$D5,$D6,$D7,$D9,$DA,$DB
        .db $DD,$DE,$DF,$E1,$E2,$E3,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5
        .db $E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5
        .db $E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$01,$03,$04,$05,$07,$08
        .db $09,$0B,$0C,$0D,$0F,$10,$11,$13,$14,$15,$17,$18,$19,$1B,$1C,$1D
        .db $1E,$20,$21,$22,$24,$25,$26,$28,$29,$2A,$2C,$2D,$2E,$30,$31,$32
        .db $34,$35,$36,$38,$39,$3A,$3C,$3D,$3E,$40,$41,$42,$43,$45,$46,$47
        .db $49,$4A,$4B,$4D,$4E,$4F,$51,$52,$53,$55,$56,$57,$59,$5A,$5B,$5D
        .db $5E,$5F,$61,$62,$63,$64,$66,$67,$68,$6A,$6B,$6C,$6E,$6F,$70,$72
        .db $73,$74,$76,$77,$78,$79,$7B,$7C,$7D,$7E,$80,$81,$82,$84,$85,$86
        .db $87,$89,$8A,$8B,$8C,$8E,$8F,$90,$92,$93,$94,$95,$97,$98,$99,$9A
        .db $9C,$9D,$9E,$9F,$A1,$A2,$A3,$A5,$A6,$A7,$A8,$AA,$AB,$AC,$AD,$AF
        .db $B0,$B1,$B3,$B4,$B5,$B6,$B8,$B9,$BA,$BB,$BD,$BE,$BF,$C1,$C2,$C3
        .db $C4,$C6,$C7,$C8,$C9,$CB,$CC,$CD,$CF,$D0,$D1,$D2,$D4,$D5,$D6,$D7
        .db $D9,$DA,$DB,$DC,$DE,$DF,$E0,$E2,$E3,$E4,$E5,$E5,$E5,$E5,$E5,$E5
        .db $E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5
        .db $E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$01,$02,$03,$04,$06,$07,$08,$0A,$0B,$0C
        .db $0D,$0F,$10,$11,$12,$14,$15,$16,$17,$19,$1A,$1B,$1D,$1E,$1F,$20
        .db $22,$23,$24,$25,$27,$28,$29,$2B,$2C,$2D,$2E,$30,$31,$32,$33,$35
        .db $36,$37,$39,$3A,$3B,$3C,$3E,$3F,$40,$41,$43,$44,$45,$47,$48,$49
        .db $4A,$4C,$4D,$4E,$4F,$51,$52,$53,$54,$56,$57,$58,$5A,$5B,$5C,$5D
        .db $5F,$60,$61,$62,$64,$65,$66,$68,$69,$6A,$6B,$6D,$6E,$6F,$70,$72
        .db $73,$74,$75,$77,$78,$79,$7A,$7C,$7D,$7E,$7F,$80,$82,$83,$84,$85
        .db $87,$88,$89,$8A,$8C,$8D,$8E,$8F,$90,$92,$93,$94,$95,$97,$98,$99
        .db $9A,$9B,$9D,$9E,$9F,$A0,$A2,$A3,$A4,$A5,$A6,$A8,$A9,$AA,$AB,$AD
        .db $AE,$AF,$B0,$B1,$B3,$B4,$B5,$B6,$B8,$B9,$BA,$BB,$BD,$BE,$BF,$C0
        .db $C1,$C3,$C4,$C5,$C6,$C8,$C9,$CA,$CB,$CC,$CE,$CF,$D0,$D1,$D3,$D4
        .db $D5,$D6,$D7,$D9,$DA,$DB,$DC,$DE,$DF,$E0,$E1,$E2,$E4,$E5,$E5,$E5
        .db $E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5
        .db $E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$01,$02,$04,$05,$06,$07,$08,$0A,$0B,$0C,$0D,$0F,$10
        .db $11,$12,$13,$15,$16,$17,$18,$1A,$1B,$1C,$1D,$1E,$20,$21,$22,$23
        .db $25,$26,$27,$28,$29,$2B,$2C,$2D,$2E,$30,$31,$32,$33,$35,$36,$37
        .db $38,$39,$3B,$3C,$3D,$3E,$40,$41,$42,$43,$44,$46,$47,$48,$49,$4B
        .db $4C,$4D,$4E,$4F,$51,$52,$53,$54,$56,$57,$58,$59,$5A,$5C,$5D,$5E
        .db $5F,$61,$62,$63,$64,$66,$67,$68,$69,$6A,$6C,$6D,$6E,$6F,$71,$72
        .db $73,$74,$75,$77,$78,$79,$7A,$7B,$7C,$7E,$7F,$80,$81,$82,$84,$85
        .db $86,$87,$88,$89,$8B,$8C,$8D,$8E,$8F,$91,$92,$93,$94,$95,$96,$98
        .db $99,$9A,$9B,$9C,$9E,$9F,$A0,$A1,$A2,$A3,$A5,$A6,$A7,$A8,$A9,$AB
        .db $AC,$AD,$AE,$AF,$B0,$B2,$B3,$B4,$B5,$B6,$B8,$B9,$BA,$BB,$BC,$BE
        .db $BF,$C0,$C1,$C2,$C3,$C5,$C6,$C7,$C8,$C9,$CB,$CC,$CD,$CE,$CF,$D0
        .db $D2,$D3,$D4,$D5,$D6,$D8,$D9,$DA,$DB,$DC,$DD,$DF,$E0,$E1,$E2,$E3
        .db $E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5
        .db $E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5,$E5
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .db $01,$03,$04,$05,$06,$07,$09,$0A,$0B,$0C,$0D,$0E,$10,$11,$12,$13
        .db $14,$16,$17,$18,$19,$1A,$1B,$1D,$1E,$1F,$20,$21,$23,$24,$25,$26
        .db $27,$28,$2A,$2B,$2C,$2D,$2E,$30,$31,$32,$33,$34,$36,$37,$38,$39
        .db $3A,$3B,$3D,$3E,$3F,$40,$41,$43,$44,$45,$46,$47,$48,$4A,$4B,$4C
        .db $4D,$4E,$50,$51,$52,$53,$54,$55,$57,$58,$59,$5A,$5B,$5D,$5E,$5F
        .db $60,$61,$62,$64,$65,$66,$67,$68,$6A,$6B,$6C,$6D,$6E,$6F,$71,$72
        .page
R160LO:
        .db $00,$A0,$40,$E0,$80,$20,$C0,$60,$00,$A0,$40,$E0,$80,$20,$C0,$60
        .db $00,$A0,$40,$E0,$80,$20,$C0,$60,$00,$A0,$40,$E0,$80,$20,$C0,$60
        .db $00,$A0,$40,$E0,$80,$20,$C0,$60,$00,$A0,$40,$E0,$80,$20,$C0,$60
        .db $00,$A0,$40,$E0,$80,$20,$C0,$60,$00,$A0,$40,$E0,$80,$20,$C0,$60
        .db $00,$A0,$40,$E0,$80,$20,$C0,$60,$00,$A0,$40,$E0,$80,$20,$C0,$60
        .db $00,$A0,$40,$E0,$80,$20,$C0,$60,$00,$A0,$40,$E0,$80,$20,$C0,$60
        .db $00,$A0,$40,$E0,$80,$20,$C0,$60,$00,$A0,$40,$E0,$80,$20,$C0,$60
        .db $00,$A0,$40,$E0,$80,$20,$C0,$60,$00,$A0,$40,$E0,$80,$20,$C0,$60
        .db $00,$A0,$40,$E0,$80,$20,$C0,$60,$00,$A0,$40,$E0,$80,$20,$C0,$60
        .db $00,$A0,$40,$E0,$80,$20,$C0,$60,$00,$A0,$40,$E0,$80,$20,$C0,$60
        .db $00,$A0,$40,$E0,$80,$20,$C0,$60,$00,$A0,$40,$E0,$80,$20,$C0,$60
        .db $00,$A0,$40,$E0,$80,$20,$C0,$60,$00,$A0,$40,$E0,$80,$20,$C0,$60
        .db $00,$A0,$40,$E0,$80,$20,$C0,$60,$00,$A0,$40,$E0,$80,$20,$C0,$60
        .db $00,$A0,$40,$E0,$80,$20,$C0,$60,$00,$A0,$40,$E0,$80,$20,$C0,$60
        .db $00,$A0,$40,$E0,$80,$20,$C0,$60,$00,$A0,$40,$E0,$80,$20,$C0,$60
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .page
R160HI:
        .db $00,$00,$01,$01,$02,$03,$03,$04,$05,$05,$06,$06,$07,$08,$08,$09
        .db $0A,$0A,$0B,$0B,$0C,$0D,$0D,$0E,$0F,$0F,$10,$10,$11,$12,$12,$13
        .db $14,$14,$15,$15,$16,$17,$17,$18,$19,$19,$1A,$1A,$1B,$1C,$1C,$1D
        .db $1E,$1E,$1F,$1F,$20,$21,$21,$22,$23,$23,$24,$24,$25,$26,$26,$27
        .db $28,$28,$29,$29,$2A,$2B,$2B,$2C,$2D,$2D,$2E,$2E,$2F,$30,$30,$31
        .db $32,$32,$33,$33,$34,$35,$35,$36,$37,$37,$38,$38,$39,$3A,$3A,$3B
        .db $3C,$3C,$3D,$3D,$3E,$3F,$3F,$40,$41,$41,$42,$42,$43,$44,$44,$45
        .db $46,$46,$47,$47,$48,$49,$49,$4A,$4B,$4B,$4C,$4C,$4D,$4E,$4E,$4F
        .db $50,$50,$51,$51,$52,$53,$53,$54,$55,$55,$56,$56,$57,$58,$58,$59
        .db $5A,$5A,$5B,$5B,$5C,$5D,$5D,$5E,$5F,$5F,$60,$60,$61,$62,$62,$63
        .db $64,$64,$65,$65,$66,$67,$67,$68,$69,$69,$6A,$6A,$6B,$6C,$6C,$6D
        .db $6E,$6E,$6F,$6F,$70,$71,$71,$72,$73,$73,$74,$74,$75,$76,$76,$77
        .db $78,$78,$79,$79,$7A,$7B,$7B,$7C,$7D,$7D,$7E,$7E,$7F,$80,$80,$81
        .db $82,$82,$83,$83,$84,$85,$85,$86,$87,$87,$88,$88,$89,$8A,$8A,$8B
        .db $8C,$8C,$8D,$8D,$8E,$8F,$8F,$90,$91,$91,$92,$92,$93,$94,$94,$95
        .db $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
        .page
SINO:
        .db $80,$83,$86,$89,$8C,$90,$93,$96,$99,$9C,$9F,$A2,$A5,$A8,$AB,$AE
        .db $B1,$B3,$B6,$B9,$BC,$BF,$C1,$C4,$C7,$C9,$CC,$CE,$D1,$D3,$D5,$D8
        .db $DA,$DC,$DE,$E0,$E2,$E4,$E6,$E8,$EA,$EB,$ED,$EF,$F0,$F1,$F3,$F4
        .db $F5,$F6,$F8,$F9,$FA,$FA,$FB,$FC,$FD,$FD,$FE,$FE,$FE,$FF,$FF,$FF
        .db $FF,$FF,$FF,$FF,$FE,$FE,$FE,$FD,$FD,$FC,$FB,$FA,$FA,$F9,$F8,$F6
        .db $F5,$F4,$F3,$F1,$F0,$EF,$ED,$EB,$EA,$E8,$E6,$E4,$E2,$E0,$DE,$DC
        .db $DA,$D8,$D5,$D3,$D1,$CE,$CC,$C9,$C7,$C4,$C1,$BF,$BC,$B9,$B6,$B3
        .db $B1,$AE,$AB,$A8,$A5,$A2,$9F,$9C,$99,$96,$93,$90,$8C,$89,$86,$83
        .db $80,$7D,$7A,$77,$74,$70,$6D,$6A,$67,$64,$61,$5E,$5B,$58,$55,$52
        .db $4F,$4D,$4A,$47,$44,$41,$3F,$3C,$39,$37,$34,$32,$2F,$2D,$2B,$28
        .db $26,$24,$22,$20,$1E,$1C,$1A,$18,$16,$15,$13,$11,$10,$0F,$0D,$0C
        .db $0B,$0A,$08,$07,$06,$06,$05,$04,$03,$03,$02,$02,$02,$01,$01,$01
        .db $01,$01,$01,$01,$02,$02,$02,$03,$03,$04,$05,$06,$06,$07,$08,$0A
        .db $0B,$0C,$0D,$0F,$10,$11,$13,$15,$16,$18,$1A,$1C,$1E,$20,$22,$24
        .db $26,$28,$2B,$2D,$2F,$32,$34,$37,$39,$3C,$3F,$41,$44,$47,$4A,$4D
        .db $4F,$52,$55,$58,$5B,$5E,$61,$64,$67,$6A,$6D,$70,$74,$77,$7A,$7D
        .page
MUL10:
        .db $F6,$F6,$F6,$F6,$F6,$F6,$F6,$F6,$F7,$F7,$F7,$F7,$F7,$F7,$F7,$F7
        .db $F7,$F7,$F7,$F7,$F7,$F8,$F8,$F8,$F8,$F8,$F8,$F8,$F8,$F8,$F8,$F8
        .db $F8,$F9,$F9,$F9,$F9,$F9,$F9,$F9,$F9,$F9,$F9,$F9,$F9,$F9,$FA,$FA
        .db $FA,$FA,$FA,$FA,$FA,$FA,$FA,$FA,$FA,$FA,$FA,$FB,$FB,$FB,$FB,$FB
        .db $FB,$FB,$FB,$FB,$FB,$FB,$FB,$FC,$FC,$FC,$FC,$FC,$FC,$FC,$FC,$FC
        .db $FC,$FC,$FC,$FC,$FD,$FD,$FD,$FD,$FD,$FD,$FD,$FD,$FD,$FD,$FD,$FD
        .db $FD,$FE,$FE,$FE,$FE,$FE,$FE,$FE,$FE,$FE,$FE,$FE,$FE,$FF,$FF,$FF
        .db $FF,$FF,$FF,$FF,$FF,$FF,$FF,$FF,$FF,$FF,$00,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$00,$00,$00,$01,$01,$01,$01,$01,$01,$01,$01,$01
        .db $01,$01,$01,$01,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02,$02
        .db $03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$03,$04,$04,$04
        .db $04,$04,$04,$04,$04,$04,$04,$04,$04,$04,$05,$05,$05,$05,$05,$05
        .db $05,$05,$05,$05,$05,$05,$06,$06,$06,$06,$06,$06,$06,$06,$06,$06
        .db $06,$06,$06,$07,$07,$07,$07,$07,$07,$07,$07,$07,$07,$07,$07,$07
        .db $08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$09,$09,$09,$09
        .db $09,$09,$09,$09,$09,$09,$09,$09,$09,$0A,$0A,$0A,$0A,$0A,$0A,$0A
        .page
MUL30:
        .db $E2,$E2,$E2,$E2,$E3,$E3,$E3,$E3,$E4,$E4,$E4,$E4,$E5,$E5,$E5,$E5
        .db $E6,$E6,$E6,$E6,$E6,$E7,$E7,$E7,$E7,$E8,$E8,$E8,$E8,$E9,$E9,$E9
        .db $E9,$EA,$EA,$EA,$EA,$EB,$EB,$EB,$EB,$EB,$EC,$EC,$EC,$EC,$ED,$ED
        .db $ED,$ED,$EE,$EE,$EE,$EE,$EF,$EF,$EF,$EF,$EF,$F0,$F0,$F0,$F0,$F1
        .db $F1,$F1,$F1,$F2,$F2,$F2,$F2,$F3,$F3,$F3,$F3,$F3,$F4,$F4,$F4,$F4
        .db $F5,$F5,$F5,$F5,$F6,$F6,$F6,$F6,$F7,$F7,$F7,$F7,$F7,$F8,$F8,$F8
        .db $F8,$F9,$F9,$F9,$F9,$FA,$FA,$FA,$FA,$FB,$FB,$FB,$FB,$FC,$FC,$FC
        .db $FC,$FC,$FD,$FD,$FD,$FD,$FE,$FE,$FE,$FE,$FF,$FF,$FF,$FF,$00,$00
        .db $00,$00,$00,$01,$01,$01,$01,$02,$02,$02,$02,$03,$03,$03,$03,$04
        .db $04,$04,$04,$04,$05,$05,$05,$05,$06,$06,$06,$06,$07,$07,$07,$07
        .db $08,$08,$08,$08,$09,$09,$09,$09,$09,$0A,$0A,$0A,$0A,$0B,$0B,$0B
        .db $0B,$0C,$0C,$0C,$0C,$0D,$0D,$0D,$0D,$0D,$0E,$0E,$0E,$0E,$0F,$0F
        .db $0F,$0F,$10,$10,$10,$10,$11,$11,$11,$11,$11,$12,$12,$12,$12,$13
        .db $13,$13,$13,$14,$14,$14,$14,$15,$15,$15,$15,$15,$16,$16,$16,$16
        .db $17,$17,$17,$17,$18,$18,$18,$18,$19,$19,$19,$19,$1A,$1A,$1A,$1A
        .db $1A,$1B,$1B,$1B,$1B,$1C,$1C,$1C,$1C,$1D,$1D,$1D,$1D,$1E,$1E,$1E
        .page
BALLTPL:
        .db $60,$00,$80,$03,$00,$00,$00,$0A,$00,$14,$00,$0A,$00,$A0,$00,$00,$02
        .db $60,$C8,$80,$03,$00,$00,$00,$08,$00,$10,$00,$08,$00,$A0,$00,$00,$02
        .db $60,$48,$81,$03,$00,$00,$00,$07,$00,$0E,$00,$07,$00,$A0,$00,$00,$02
        .db $60,$AA,$81,$03,$00,$00,$00,$05,$00,$0A,$00,$05,$00,$A0,$00,$00,$02
BALLSIZE:
        .db $00,$00,$00,$00,$11,$11,$11,$11,$22,$22,$22,$22,$33,$33,$33,$33
BALLPAL:
        .db $08,$10,$3C,$0D,$1D,$54,$12,$2B,$6C,$17,$38,$83,$1C,$45,$9B
        .db $21,$53,$B3,$26,$60,$CB,$38,$74,$D8,$4E,$8C,$E2,$65,$A3,$EB
        .db $7B,$BB,$F4,$92,$D2,$FD,$B4,$E2,$FF,$DA,$F1,$FF,$FF,$FF,$FF
BALLSPR_N = 476
BALLHDR:
        .db $10,$00,$80,$03,$01,$00
BALLSPR:
        .db $00,$00,$00,$0A,$AA,$99,$80,$00,$00,$00,$00,$00,$0C,$EE,$DC,$BA
        .db $98,$70,$00,$00,$00,$0A,$EF,$FF,$FD,$CB,$A9,$86,$40,$00,$00,$AF
        .db $FF,$FF,$FE,$CB,$A9,$87,$63,$00,$00,$DF,$FF,$FF,$FE,$CB,$A9,$87
        .db $64,$00,$0B,$FF,$FF,$FF,$FD,$CB,$A9,$87,$65,$30,$0C,$FF,$FF,$FF
        .db $EC,$BA,$99,$87,$65,$30,$9C,$EF,$FF,$FE,$DB,$BA,$98,$77,$64,$32
        .db $9B,$CD,$EE,$DC,$BB,$A9,$98,$76,$54,$32,$9A,$BC,$CC,$CB,$AA,$99
        .db $87,$76,$54,$22,$89,$AB,$BB,$AA,$A9,$98,$77,$65,$43,$22,$79,$9A
        .db $AA,$99,$98,$87,$76,$55,$43,$22,$68,$89,$99,$98,$88,$77,$66,$54
        .db $32,$22,$07,$78,$88,$88,$77,$76,$55,$43,$22,$20,$05,$67,$77,$77
        .db $76,$65,$54,$32,$22,$20,$00,$56,$66,$66,$65,$54,$43,$22,$22,$00
        .db $00,$34,$55,$55,$54,$43,$32,$22,$22,$00,$00,$02,$34,$44,$33,$32
        .db $22,$22,$20,$00,$00,$00,$02,$22,$22,$22,$22,$20,$00,$00,$00,$00
        .db $00,$02,$22,$22,$20,$00,$00,$00,$00,$00,$09,$99,$87,$60,$00,$00
        .db $00,$09,$CD,$CB,$A9,$76,$40,$00,$00,$AD,$DD,$DC,$A9,$87,$64,$00
        .db $09,$DD,$DD,$DC,$A9,$87,$65,$20,$0B,$DD,$DD,$DC,$A9,$87,$65,$30
        .db $8B,$DD,$DD,$CB,$98,$87,$65,$32,$8A,$CD,$CC,$BA,$98,$76,$54,$32
        .db $89,$AB,$AA,$99,$87,$76,$54,$32,$78,$99,$99,$88,$77,$65,$43,$22
        .db $67,$88,$88,$87,$76,$55,$43,$22,$57,$77,$77,$76,$65,$54,$32,$22
        .db $05,$66,$66,$65,$54,$43,$22,$20,$03,$55,$55,$54,$43,$32,$22,$20
        .db $00,$34,$44,$43,$32,$22,$22,$00,$00,$02,$22,$22,$22,$22,$20,$00
        .db $00,$00,$02,$22,$22,$20,$00,$00,$00,$00,$78,$87,$65,$00,$00,$00
        .db $0A,$BB,$A8,$76,$50,$00,$00,$BB,$BB,$B9,$76,$54,$00,$09,$BB,$BB
        .db $A9,$76,$64,$30,$7A,$BB,$BB,$98,$76,$54,$32,$79,$BB,$A9,$87,$76
        .db $54,$32,$78,$99,$98,$77,$65,$54,$22,$67,$88,$77,$76,$65,$43,$22
        .db $56,$77,$76,$65,$54,$32,$22,$45,$66,$65,$55,$43,$32,$22,$04,$55
        .db $55,$44,$32,$22,$20,$00,$34,$43,$33,$22,$22,$00,$00,$02,$22,$22
        .db $22,$20,$00,$00,$00,$22,$22,$22,$00,$00,$00,$07,$76,$50,$00,$06
        .db $99,$97,$64,$20,$09,$99,$97,$65,$30,$69,$99,$86,$54,$31,$67,$87
        .db $66,$54,$31,$56,$66,$55,$43,$21,$45,$55,$54,$32,$11,$04,$44,$43
        .db $21,$10,$02,$33,$22,$11,$10,$00,$01,$11,$10,$00
        .page
ZSTEP:
        .db $00,$00,$80,$01,$00,$00,$00,$00
        .db $00,$00,$A6,$01,$7C,$02,$D9,$01
        .db $00,$00,$CC,$01,$00,$00,$DA,$01
        .db $00,$00,$F2,$01,$7C,$02,$DB,$01
        .db $00,$00,$E0,$02,$00,$00,$DC,$01
        .db $00,$00,$06,$03,$7C,$02,$DD,$01
        .db $00,$00,$2C,$03,$00,$00,$DE,$01
        .db $00,$00,$52,$03,$7C,$02,$DF,$01
        .db $11,$00,$80,$01,$A0,$00,$74,$00
        .db $11,$00,$A6,$01,$9C,$00,$6D,$00
        .db $11,$00,$CC,$01,$A0,$00,$6E,$00
        .db $11,$00,$F2,$01,$9C,$00,$6F,$00
        .db $11,$00,$E0,$02,$A0,$00,$70,$00
        .db $11,$00,$06,$03,$9C,$00,$71,$00
        .db $11,$00,$2C,$03,$A0,$00,$72,$00
        .db $11,$00,$52,$03,$9C,$00,$73,$00
        .db $22,$00,$80,$01,$F0,$00,$AE,$00
        .db $22,$00,$A6,$01,$EC,$00,$A7,$00
        .db $22,$00,$CC,$01,$F0,$00,$A8,$00
        .db $22,$00,$F2,$01,$EC,$00,$A9,$00
        .db $22,$00,$E0,$02,$F0,$00,$AA,$00
        .db $22,$00,$06,$03,$EC,$00,$AB,$00
        .db $22,$00,$2C,$03,$F0,$00,$AC,$00
        .db $22,$00,$52,$03,$EC,$00,$AD,$00
        .db $33,$00,$80,$01,$18,$01,$CB,$00
        .db $33,$00,$A6,$01,$14,$01,$C4,$00
        .db $33,$00,$CC,$01,$18,$01,$C5,$00
        .db $33,$00,$F2,$01,$14,$01,$C6,$00
        .page
ZPLAN:
        .db $1B,$1A,$19,$18,$17,$16,$15,$14,$13,$12,$11,$10,$0F,$0E,$0D,$0C
        .db $0B,$0A,$09,$08,$07,$06,$05,$04,$03,$02,$01,$00,$00,$00,$00,$00
        .db $00,$00,$00,$00,$FF,$FF,$FF,$FF,$FF,$FF,$FF,$FF,$FF,$FF,$FF,$FF
        .db $FF,$FF,$FF,$FF,$FF,$FF,$FF,$FF,$FF,$FF,$FF,$FF,$FF,$FF,$FF,$FF
        .db $FF,$FF,$FF,$FF,$FF,$FF,$FF,$FF,$FF,$FF,$FF,$FF,$FF,$FF,$FF,$FF
        .db $FF,$FF,$FF,$FF,$FF,$FF,$FF,$FF,$FF,$FF,$FF,$FF,$00,$00,$00,$00
        .db $00,$01,$02,$03,$04,$05,$06,$07,$08,$09,$0A,$0B,$0C,$0D,$0E,$0F
        .db $10,$11,$12,$13,$14,$15,$16,$17,$18,$19,$1A,$1B,$1B,$1B,$1B,$1B
ZMAP:
        .db $08,$C8,$91,$01,$01,$00
        .db $08,$68,$92,$01,$09,$00
        .db $09,$26,$B7,$01,$11,$00
        .db $09,$C6,$B7,$01,$1A,$00
        .db $09,$66,$B8,$01,$23,$00
        .db $0A,$26,$DD,$01,$2C,$00
        .db $0A,$C6,$DD,$01,$36,$00
        .db $0A,$66,$DE,$01,$40,$00
        .db $0B,$24,$03,$02,$4A,$00
        .db $0B,$C4,$03,$02,$55,$00
        .db $0B,$64,$04,$02,$60,$00
        .db $0C,$24,$F1,$02,$6B,$00
        .db $0C,$C4,$F1,$02,$77,$00
        .db $0C,$64,$F2,$02,$83,$00
        .db $0D,$22,$17,$03,$8F,$00
        .db $0D,$C2,$17,$03,$9C,$00
        .db $0D,$62,$18,$03,$A9,$00
        .db $0D,$02,$19,$03,$B6,$00
        .db $0E,$22,$3D,$03,$C3,$00
        .db $0E,$C2,$3D,$03,$D1,$00
        .db $0E,$62,$3E,$03,$DF,$00
        .db $0E,$02,$3F,$03,$ED,$00
        .db $0F,$20,$63,$03,$FB,$00
        .db $0F,$C0,$63,$03,$0A,$01
        .db $0F,$60,$64,$03,$19,$01
        .db $0F,$00,$65,$03,$28,$01
        .db $00
ZSCALE:
        .db $08,$40,$10,$08,$08,$90
        .db $09,$48,$12,$09,$88,$90
        .db $0A,$50,$14,$0A,$60,$91
        .db $0B,$58,$16,$0B,$50,$92
        .db $0C,$60,$18,$0C,$58,$93
        .db $0D,$68,$1A,$0D,$78,$94
        .db $0E,$70,$1C,$0E,$18,$96
        .db $0F,$78,$1E,$0F,$D8,$97
ZTITLE:
        .db $54,$48,$45,$20,$20,$45,$4E,$44
ZMAPS:
        .db $00,$80,$01
        .db $00,$A6,$01
        .db $00,$CC,$01
        .db $00,$F2,$01
        .db $00,$E0,$02
        .db $00,$06,$03
        .db $00,$2C,$03
        .db $00,$52,$03
TABLES_END:
