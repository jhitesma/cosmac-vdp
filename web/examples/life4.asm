; =====================================================================
;  LIFE-4  colour Life, the AVI ELF II build: a program for a stock
;  32K ELF II at 1.79 MHz with the COSMAC VDP card on ports 2/3, loaded
;  into RAM (DMA load or cosmac-loader).  From LIFE-4's ROM
;  (jhitesma/cosmac-color-life variants/cosmac-vdp/rom/life.asm, MIT),
;  changed only where the ELF II differs (see "ELF II build" below).
;  COSMAC VDP: 640 x 480 DVI, two layers, 256-colour palette, blitter
;  Field: 320 x 232 cells (2 x 2 pixels), 160 x 116 (4 x 4) or, in the
;  ELF II build, 80 x 58 (8 x 8), key 5.
;  Torus.  Generation counter and status in a 16-pixel bar at the top.
; =====================================================================
;  The modern tricks
;  - Life is computed 8 cells per byte with AND/OR/XOR (bit-sliced
;    adders), not cell by cell.  A byte whose 3 x 3 neighbourhood of
;    bytes is empty is skipped after a quick test.
;  - Ages live in the palette.  Each live pixel holds the slot of the
;    generation the cell was born in (2-239); each generation the 1802
;    rewrites only the 16 newest palette slots, so a surviving cell is
;    never written again.  A slow sweep re-stamps cells aged 16+ with
;    slot 1 (white) before their slot comes round again (238 gens).
;    Colour on/off, the fine ramp and the background are palette
;    rewrites: they show at once, mid-generation.
;  - Only births and deaths go to VRAM, one pixel at a time.
;  - Double buffering: the 1802 draws generation g+1 into the hidden
;    page, flips it with COMMIT at vertical blank, then the card's
;    blitter copies it to the other page.  No tearing, no flicker.
;  ELF II build (the ROM's other differences):
;  - Everything in the ELF II's 32 KB of RAM, 0000-7FFF (the ROM had
;    ROM at 0000 and RAM at 8000): the data below moved down by 6000,
;    the variables to 7800.
;  - The keypad the ELF II way: type a digit (INP 4), then IN (EF4), as
;    LIFE-5.  The ROM read a 74C922 on INP 1 with key held on EF3.
;  - The clock: key 6 steps the card's CLKOUT (SPEC 4.7, VDP register
;    0x0F) through 1.8, 2.5, 3.2 and 4.0 MHz, which reaches the 1802 only
;    on an ELF II clocked by the card (Q-13: A16 pulled); the ROM's steps
;    went to 12 MHz on a CDP1802ACE board made for it.  The status bar
;    shows the clock the card measures (HOSTCLK, 0x70), whoever makes it.
;  - Q stays off: on the ELF II, Q reaches the card's Q terminal (SPEC
;    3.5), which would print its blinks into VRAM 0 (page A).  The hex
;    display (OUT 4) shows the counter's last two digits instead.
;  - A third field, 80 x 58 at 8 x 8 pixels (key 5 cycles), about 1 s a
;    generation at 1.79 MHz (320 x 232 about 12.5 s on the Elf, 160 x 116 4.4 s).
;  - The random seed: the ROM hashed power-on RAM; a loaded program's
;    gaps are 00, so the first soup is the same each time (key 1: new).
; ---------------------------------------------------------------------
;  Memory map (CPU)
;   0000-1FFF  the program (about 3.5 KB)
;   2000/4700  live-cell bitmaps A/B: RS bytes a row (1 ghost byte each
;              side), H+2 rows (ghost rows 0 and H+1): a torus
;   7000-72FF  3-sums of three neighbouring cells, for 3 rows (h0 h1)
;   7300-74FF  2-sums of the left and right neighbours, 2 rows (m0 m1)
;   7600       slot -> 1 if its cells are 16+ (re-stamp them)
;   7700       VDP command blocks     7800  variables
;  Bits: bit 7 of a byte is the leftmost of its 8 cells.
;  VRAM (the card's 256 KB)
;   00000 / 20000  pages A and B: 8 bpp bitmap, 320 x 240 or 160 x 120,
;                  the top 8 (or 4) rows are the status bar
;   38000          text map of layer 1 (80 x 30, 8 x 16 glyphs)
;  Palette: 0 dead (background), 1 old (16+), 2-239 birth slots,
;           240-243 status bar: bar, white, amber, grey
;  I/O
;   INP 4  keypad (last digit)        EF4  IN (key held)
;   OUT/INP 2  VDP data port          OUT 3 VDP select, INP 3 VDP status
;   OUT 4  hex display: the counter's last two digits (vertical blank
;          is STATUS.COMMIT, polled: no EF line, so /FLAG can stay off)
; ---------------------------------------------------------------------
;  Registers during COMPUTE
;   R0 temp          R1 RENDER PC      R2 -> scratch (X)  R3 PC
;   R4 POLL PC       R5 -> variables   R6 lo prev byte, hi temp
;   R7 c0/c1, d/new  R8 row y (alive)  R9 lo byte count, hi temp
;   RA 3-sums y-1    RB 2-sums y       RC 3-sums y+1 (write)
;   RD 2-sums y+1 (write)              RE row y+1    RF next row y
;  Outside COMPUTE, R0 is the PC of small subroutines (CALL0).
; =====================================================================

BUFA    = 0x2000
BUFB    = 0x4700
HCP     = 0x70          ; 3-sum cache pages 70, 71, 72
MCP     = 0x73          ; 2-sum cache pages 73, 74
OLDT    = 0x7600
BLKP    = 0x7700        ; 10 lo mid hi 15 : pointer 0 to a pixel, select VDATA0
BLKQ    = 0x77E8        ; 10 lo 15 : the low byte only
ZT      = 0x77F0        ; 00 stamp : a pixel's new value, by its new bit
BLKS    = 0x7708        ; 18 lo mid hi 1D 01 15 : re-stamp (pointer 1), reselect VDATA0
BLKT    = 0x7710        ; 18 lo 80 03 1D : text at 0x0380lo (pointer 1, step 2)
BLKC    = 0x7718        ; 20 idx : palette index
BLTB    = 0x7720        ; 60 src(3) dst(3) w(2) h(2) ss(2) ds(2) val op
BLKF    = 0x7738        ; 31 scale 00 00 page : layer 0 scale and base
SCR     = 0x77F8        ; scratch S0 (S1 = SCR-1)
VARS    = 0x7800

V_HELD  = 0             ; key still held
V_ABORT = 1             ; 1 = stop and make a new soup
V_SVC   = 2             ; services for POLL to do (bits below)
V_SHOW  = 3             ; 1 = status bar text shown (key 0)
V_MONO  = 4             ; 1 = colour off (key 3)
V_FINE  = 5             ; 1 = fine age ramp (key 4)
V_BG    = 6             ; background step 0-3 (key 2)
V_GEN   = 7             ; counter, 4 ASCII digits 7..10
V_RNG   = 11            ; xorshift16, 11 hi 12 lo
V_STAMP = 13            ; slot of this generation's births, 2-239
V_CLK   = 14            ; clock step 0-3 (key 6)
V_TGT   = 15            ; VRAM page being drawn: 0x00 or 0x02
V_CUR   = 16            ; high byte of the current bitmap
V_NXT   = 17
V_MODE  = 18            ; 0 = 320 x 232, 1 = 160 x 116, 2 = 80 x 58 (key 5)
V_WB    = 20            ; mode table copy, 16 bytes:
V_H     = 21            ;  rows
V_RS    = 22            ;  RAM bytes a row (WB + 2)
V_VSL   = 23            ;  VRAM bytes a row (lo, hi)
V_VSH   = 24
V_RB0L  = 25            ;  VRAM offset of field row 1 (bar rows x VS)
V_RB0H  = 26
V_SWN   = 27            ;  rows swept a generation
V_SWCL  = 28            ;  pixels swept a generation (lo, hi)
V_SWCH  = 29
V_SCALE = 30            ;  layer 0 SCALE
V_ROWS  = 31            ;  bitmap rows (240 / 120 / 60)
V_BARR  = 32            ;  bar rows (8 / 4 / 2)
V_RBL   = 36            ; VRAM address of the row being drawn
V_RBM   = 37
V_RBH   = 38
V_ROW   = 39            ; rows left
V_HR    = 40            ; cache pages: 3-sums y-1, y, y+1; 2-sums y, y+1
V_HM    = 41
V_HW    = 42
V_MR    = 43
V_MW    = 44
V_TMP   = 45
V_T2    = 46
V_SWOL  = 47            ; sweep offset into the field (24 bits)
V_SWOM  = 48
V_SWOH  = 49
V_SWROW = 50            ; sweep: field rows done this round
V_CLKT  = 51            ; the clock as text, 4 bytes 51..54 ("3.20")

SV_PAL  = 1             ; rewrite the 16 newest palette slots
SV_BG   = 2             ; palette 0 = background
SV_L1   = 4             ; status text on / off
SV_CLK  = 8             ; show the clock (HOSTCLK)
SV_GRID = 16            ; show the grid size
SV_GEN  = 32            ; show the counter

        .org 0x0000
RESET:  LDI HIGH(START)
        PHI R3
        LDI LOW(START)
        PLO R3
        SEP R3

; =====================================================================
;  RENDER  (SEP R1, returns with SEP R3)
;  Writes the changed cells of one byte to the page being drawn.
;  R7.lo = changed bits d, R7.hi = the new byte, R9.lo = byte count
;  (WB .. 1; byte index b - 1 = WB - count), V_RB = VRAM row address.
;  A born cell gets the stamp, a dead one 0 (both from ZT).  The first
;  change sends the whole address, a later one in the same byte only its
;  low byte, and one right after a change just the value: pointer 0 has
;  stepped there already.  Uses R0, R5, R6.hi, R9.hi, R7; keeps R6.lo
;  and R9.lo.
; =====================================================================
        .page
RENDX:  SEX R2
        SEP R3
RENDER: LDI LOW(VARS+V_WB)
        PLO R5
        SEX R5
        GLO R9
        SD                      ; b - 1 = WB - count
        SHL
        SHL
        SHL                     ; x 8: low byte, DF = bit 8
        PHI R6
        LDI 0
        SHLC
        PHI R9                  ; bit 8
        LDI LOW(VARS+V_RBL)
        PLO R5
        LDI HIGH(BLKP)
        PHI R0
        LDI LOW(BLKP+1)
        PLO R0
        GHI R6
        ADD
        STR R0                  ; lo
        PHI R6                  ; group lo: a multiple of 8, so + 0..7 never carries
        INC R0
        INC R5
        GHI R9
        ADC
        STR R0                  ; mid
        INC R0
        INC R5
        LDI 0
        ADC
        STR R0                  ; hi
        SEX R0
; One block per pixel and state: RF (nothing addressed yet: all three
; address bytes), RA (mid and hi set: the low byte only), RC (pointer 0
; is already at this pixel: just the value).  Stops at the last change.
RF0:    GLO R7
        SHL
        PLO R7
        LBNF RFU0
        LDI LOW(BLKP+1)
        PLO R0
        GHI R6
        STR R0
        DEC R0
        OUT 3                   ; ADDR0 = the pixel
        OUT 2
        OUT 2
        OUT 2
        OUT 3                   ; VDATA0
        GHI R7
        SHL
        PHI R7
        LDI LOW(ZT)
        ADCI 0                  ; 0 (death) or the stamp (birth)
        PLO R0
        OUT 2
        GLO R7
        LBZ RENDX
        LBR RC1
RFU0:   LBZ RENDX
        GHI R7
        SHL
        PHI R7
        LBR RF1
RF1:    GLO R7
        SHL
        PLO R7
        LBNF RFU1
        LDI LOW(BLKP+1)
        PLO R0
        GHI R6
        ORI 1
        STR R0
        DEC R0
        OUT 3                   ; ADDR0 = the pixel
        OUT 2
        OUT 2
        OUT 2
        OUT 3                   ; VDATA0
        GHI R7
        SHL
        PHI R7
        LDI LOW(ZT)
        ADCI 0                  ; 0 (death) or the stamp (birth)
        PLO R0
        OUT 2
        GLO R7
        LBZ RENDX
        LBR RC2
RFU1:   LBZ RENDX
        GHI R7
        SHL
        PHI R7
        LBR RF2
RA1:    GLO R7
        SHL
        PLO R7
        LBNF RAU1
        LDI LOW(BLKQ+1)
        PLO R0
        GHI R6
        ORI 1
        STR R0
        DEC R0
        OUT 3                   ; ADDR0 low byte only
        OUT 2
        OUT 3                   ; VDATA0
        GHI R7
        SHL
        PHI R7
        LDI LOW(ZT)
        ADCI 0                  ; 0 (death) or the stamp (birth)
        PLO R0
        OUT 2
        GLO R7
        LBZ RENDX
        LBR RC2
RAU1:   LBZ RENDX
        GHI R7
        SHL
        PHI R7
        LBR RA2
RC1:    GLO R7
        SHL
        PLO R7
        LBNF RCU1
        GHI R7
        SHL
        PHI R7
        LDI LOW(ZT)
        ADCI 0                  ; 0 (death) or the stamp (birth)
        PLO R0
        OUT 2
        GLO R7
        LBZ RENDX
        LBR RC2
RCU1:   LBZ RENDX
        GHI R7
        SHL
        PHI R7
        LBR RA2
RF2:    GLO R7
        SHL
        PLO R7
        LBNF RFU2
        LDI LOW(BLKP+1)
        PLO R0
        GHI R6
        ORI 2
        STR R0
        DEC R0
        OUT 3                   ; ADDR0 = the pixel
        OUT 2
        OUT 2
        OUT 2
        OUT 3                   ; VDATA0
        GHI R7
        SHL
        PHI R7
        LDI LOW(ZT)
        ADCI 0                  ; 0 (death) or the stamp (birth)
        PLO R0
        OUT 2
        GLO R7
        LBZ RENDX
        LBR RC3
RFU2:   LBZ RENDX
        GHI R7
        SHL
        PHI R7
        LBR RF3
RA2:    GLO R7
        SHL
        PLO R7
        LBNF RAU2
        LDI LOW(BLKQ+1)
        PLO R0
        GHI R6
        ORI 2
        STR R0
        DEC R0
        OUT 3                   ; ADDR0 low byte only
        OUT 2
        OUT 3                   ; VDATA0
        GHI R7
        SHL
        PHI R7
        LDI LOW(ZT)
        ADCI 0                  ; 0 (death) or the stamp (birth)
        PLO R0
        OUT 2
        GLO R7
        LBZ RENDX
        LBR RC3
RAU2:   LBZ RENDX
        GHI R7
        SHL
        PHI R7
        LBR RA3
RC2:    GLO R7
        SHL
        PLO R7
        LBNF RCU2
        GHI R7
        SHL
        PHI R7
        LDI LOW(ZT)
        ADCI 0                  ; 0 (death) or the stamp (birth)
        PLO R0
        OUT 2
        GLO R7
        LBZ RENDX
        LBR RC3
RCU2:   LBZ RENDX
        GHI R7
        SHL
        PHI R7
        LBR RA3
RF3:    GLO R7
        SHL
        PLO R7
        LBNF RFU3
        LDI LOW(BLKP+1)
        PLO R0
        GHI R6
        ORI 3
        STR R0
        DEC R0
        OUT 3                   ; ADDR0 = the pixel
        OUT 2
        OUT 2
        OUT 2
        OUT 3                   ; VDATA0
        GHI R7
        SHL
        PHI R7
        LDI LOW(ZT)
        ADCI 0                  ; 0 (death) or the stamp (birth)
        PLO R0
        OUT 2
        GLO R7
        LBZ RENDX
        LBR RC4
RFU3:   LBZ RENDX
        GHI R7
        SHL
        PHI R7
        LBR RF4
RA3:    GLO R7
        SHL
        PLO R7
        LBNF RAU3
        LDI LOW(BLKQ+1)
        PLO R0
        GHI R6
        ORI 3
        STR R0
        DEC R0
        OUT 3                   ; ADDR0 low byte only
        OUT 2
        OUT 3                   ; VDATA0
        GHI R7
        SHL
        PHI R7
        LDI LOW(ZT)
        ADCI 0                  ; 0 (death) or the stamp (birth)
        PLO R0
        OUT 2
        GLO R7
        LBZ RENDX
        LBR RC4
RAU3:   LBZ RENDX
        GHI R7
        SHL
        PHI R7
        LBR RA4
RC3:    GLO R7
        SHL
        PLO R7
        LBNF RCU3
        GHI R7
        SHL
        PHI R7
        LDI LOW(ZT)
        ADCI 0                  ; 0 (death) or the stamp (birth)
        PLO R0
        OUT 2
        GLO R7
        LBZ RENDX
        LBR RC4
RCU3:   LBZ RENDX
        GHI R7
        SHL
        PHI R7
        LBR RA4
RF4:    GLO R7
        SHL
        PLO R7
        LBNF RFU4
        LDI LOW(BLKP+1)
        PLO R0
        GHI R6
        ORI 4
        STR R0
        DEC R0
        OUT 3                   ; ADDR0 = the pixel
        OUT 2
        OUT 2
        OUT 2
        OUT 3                   ; VDATA0
        GHI R7
        SHL
        PHI R7
        LDI LOW(ZT)
        ADCI 0                  ; 0 (death) or the stamp (birth)
        PLO R0
        OUT 2
        GLO R7
        LBZ RENDX
        LBR RC5
RFU4:   LBZ RENDX
        GHI R7
        SHL
        PHI R7
        LBR RF5
RA4:    GLO R7
        SHL
        PLO R7
        LBNF RAU4
        LDI LOW(BLKQ+1)
        PLO R0
        GHI R6
        ORI 4
        STR R0
        DEC R0
        OUT 3                   ; ADDR0 low byte only
        OUT 2
        OUT 3                   ; VDATA0
        GHI R7
        SHL
        PHI R7
        LDI LOW(ZT)
        ADCI 0                  ; 0 (death) or the stamp (birth)
        PLO R0
        OUT 2
        GLO R7
        LBZ RENDX
        LBR RC5
RAU4:   LBZ RENDX
        GHI R7
        SHL
        PHI R7
        LBR RA5
RC4:    GLO R7
        SHL
        PLO R7
        LBNF RCU4
        GHI R7
        SHL
        PHI R7
        LDI LOW(ZT)
        ADCI 0                  ; 0 (death) or the stamp (birth)
        PLO R0
        OUT 2
        GLO R7
        LBZ RENDX
        LBR RC5
RCU4:   LBZ RENDX
        GHI R7
        SHL
        PHI R7
        LBR RA5
RF5:    GLO R7
        SHL
        PLO R7
        LBNF RFU5
        LDI LOW(BLKP+1)
        PLO R0
        GHI R6
        ORI 5
        STR R0
        DEC R0
        OUT 3                   ; ADDR0 = the pixel
        OUT 2
        OUT 2
        OUT 2
        OUT 3                   ; VDATA0
        GHI R7
        SHL
        PHI R7
        LDI LOW(ZT)
        ADCI 0                  ; 0 (death) or the stamp (birth)
        PLO R0
        OUT 2
        GLO R7
        LBZ RENDX
        LBR RC6
RFU5:   LBZ RENDX
        GHI R7
        SHL
        PHI R7
        LBR RF6
RA5:    GLO R7
        SHL
        PLO R7
        LBNF RAU5
        LDI LOW(BLKQ+1)
        PLO R0
        GHI R6
        ORI 5
        STR R0
        DEC R0
        OUT 3                   ; ADDR0 low byte only
        OUT 2
        OUT 3                   ; VDATA0
        GHI R7
        SHL
        PHI R7
        LDI LOW(ZT)
        ADCI 0                  ; 0 (death) or the stamp (birth)
        PLO R0
        OUT 2
        GLO R7
        LBZ RENDX
        LBR RC6
RAU5:   LBZ RENDX
        GHI R7
        SHL
        PHI R7
        LBR RA6
RC5:    GLO R7
        SHL
        PLO R7
        LBNF RCU5
        GHI R7
        SHL
        PHI R7
        LDI LOW(ZT)
        ADCI 0                  ; 0 (death) or the stamp (birth)
        PLO R0
        OUT 2
        GLO R7
        LBZ RENDX
        LBR RC6
RCU5:   LBZ RENDX
        GHI R7
        SHL
        PHI R7
        LBR RA6
RF6:    GLO R7
        SHL
        PLO R7
        LBNF RFU6
        LDI LOW(BLKP+1)
        PLO R0
        GHI R6
        ORI 6
        STR R0
        DEC R0
        OUT 3                   ; ADDR0 = the pixel
        OUT 2
        OUT 2
        OUT 2
        OUT 3                   ; VDATA0
        GHI R7
        SHL
        PHI R7
        LDI LOW(ZT)
        ADCI 0                  ; 0 (death) or the stamp (birth)
        PLO R0
        OUT 2
        GLO R7
        LBZ RENDX
        LBR RC7
RFU6:   LBZ RENDX
        GHI R7
        SHL
        PHI R7
        LBR RF7
RA6:    GLO R7
        SHL
        PLO R7
        LBNF RAU6
        LDI LOW(BLKQ+1)
        PLO R0
        GHI R6
        ORI 6
        STR R0
        DEC R0
        OUT 3                   ; ADDR0 low byte only
        OUT 2
        OUT 3                   ; VDATA0
        GHI R7
        SHL
        PHI R7
        LDI LOW(ZT)
        ADCI 0                  ; 0 (death) or the stamp (birth)
        PLO R0
        OUT 2
        GLO R7
        LBZ RENDX
        LBR RC7
RAU6:   LBZ RENDX
        GHI R7
        SHL
        PHI R7
        LBR RA7
RC6:    GLO R7
        SHL
        PLO R7
        LBNF RCU6
        GHI R7
        SHL
        PHI R7
        LDI LOW(ZT)
        ADCI 0                  ; 0 (death) or the stamp (birth)
        PLO R0
        OUT 2
        GLO R7
        LBZ RENDX
        LBR RC7
RCU6:   LBZ RENDX
        GHI R7
        SHL
        PHI R7
        LBR RA7
RF7:    GLO R7
        SHL
        PLO R7
        LBNF RFU7
        LDI LOW(BLKP+1)
        PLO R0
        GHI R6
        ORI 7
        STR R0
        DEC R0
        OUT 3                   ; ADDR0 = the pixel
        OUT 2
        OUT 2
        OUT 2
        OUT 3                   ; VDATA0
        GHI R7
        SHL
        PHI R7
        LDI LOW(ZT)
        ADCI 0                  ; 0 (death) or the stamp (birth)
        PLO R0
        OUT 2
        LBR RENDX
RFU7:   LBR RENDX
RA7:    GLO R7
        SHL
        PLO R7
        LBNF RAU7
        LDI LOW(BLKQ+1)
        PLO R0
        GHI R6
        ORI 7
        STR R0
        DEC R0
        OUT 3                   ; ADDR0 low byte only
        OUT 2
        OUT 3                   ; VDATA0
        GHI R7
        SHL
        PHI R7
        LDI LOW(ZT)
        ADCI 0                  ; 0 (death) or the stamp (birth)
        PLO R0
        OUT 2
        LBR RENDX
RAU7:   LBR RENDX
RC7:    GLO R7
        SHL
        PLO R7
        LBNF RCU7
        GHI R7
        SHL
        PHI R7
        LDI LOW(ZT)
        ADCI 0                  ; 0 (death) or the stamp (birth)
        PLO R0
        OUT 2
        LBR RENDX
RCU7:   LBR RENDX

; =====================================================================
;  COMPUTE inner loop: one byte (8 cells) of output row y.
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
        SEP R1                  ; RENDER the changed cells
FNEXT:  DEC R9
        GLO R9
        BNZ FBYTE
        LBR ROWEND

; ---------------------------------------------------------------------
;  CROW (CALL0): the sums of one row only.  RE -> its byte 0,
;  RC, RD -> where its 3-sums and 2-sums go.  Leaves RE at byte WB+1.
; ---------------------------------------------------------------------
CROW:   LDI LOW(VARS+V_WB)
        PLO R5
        LDN R5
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

; ---------------------------------------------------------------------
;  VSEQ (CALL0): send register writes from a table at R7:
;  select, count, data... ; 0xFF ends it.
; ---------------------------------------------------------------------
VSEQ:   SEX R7
VSQL:   LDX
        XRI 0xFF
        BZ VSQX
        OUT 3
        LDXA
        BZ VSQL                 ; count 0: select only
        PLO R9
VSQD:   OUT 2
        DEC R9
        GLO R9
        BNZ VSQD
        BR VSQL
VSQX:   SEX R2
        SEP R3

; ---------------------------------------------------------------------
;  BLTGO (CALL0): send the blitter block (starts it), wait until done
;  BLTIDL (CALL0): wait until the blitter is idle
; ---------------------------------------------------------------------
BLTGO:  LDI HIGH(BLTB)
        PHI R7
        LDI LOW(BLTB)
        PLO R7
        SEX R7
        OUT 3
        LDI 16
        PLO R9
BLTL:   OUT 2
        DEC R9
        GLO R9
        BNZ BLTL
BLTIDL: SEX R2
BLTW:   INP 3
        ANI 0x40                ; STATUS.BUSY
        BNZ BLTW
        SEP R3

; ---------------------------------------------------------------------
;  BLTPG (CALL0): blitter block for a whole page: w = VS, h = ROWS,
;  strides VS, src and dst at offset 0 in the pages already set.
; ---------------------------------------------------------------------
BLTPG:  LDI HIGH(BLTB)
        PHI R7
        LDI LOW(BLTB+1)
        PLO R7
        LDI 0
        STR R7
        INC R7
        STR R7
        INC R7                  ; src hi stays
        INC R7
        STR R7
        INC R7
        STR R7
        INC R7                  ; dst hi stays
        INC R7
        LDI LOW(VARS+V_VSL)
        PLO R5
        LDA R5
        STR R7                  ; w
        INC R7
        LDN R5
        STR R7
        INC R7
        LDI LOW(VARS+V_ROWS)
        PLO R5
        LDN R5
        STR R7                  ; h
        INC R7
        LDI 0
        STR R7
        INC R7
        LDI LOW(VARS+V_VSL)
        PLO R5
        LDA R5
        STR R7                  ; ss
        INC R7
        LDN R5
        STR R7
        INC R7
        LDI LOW(VARS+V_VSL)
        PLO R5
        LDA R5
        STR R7                  ; ds
        INC R7
        LDN R5
        STR R7
        SEP R3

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
        LDI HIGH(RENDER)
        PHI R1
        LDI LOW(RENDER)
        PLO R1
        LDI HIGH(VARS)
        PHI R5
        SEX R2
; seed the random numbers from whatever RAM 7A00-7AFF holds (00 after a load)
        LDI 0x7A
        PHI RA
        LDI 0
        PLO RA
        PLO R7
        PHI R7
SEED:   GLO R7
        SHL
        PLO R7
        GHI R7
        SHLC
        PHI R7                  ; R7 = R7 * 2 (+ carry round)
        LDA RA
        STR R2
        GLO R7
        XOR
        PLO R7
        GLO RA
        BNZ SEED
        GLO R7
        BNZ SEEDOK
        GHI R7
        BNZ SEEDOK
        LDI 0xAC
        PLO R7
SEEDOK: LDI LOW(VARS)           ; variables all 0 ...
        PLO R5
        LDI 64
        PLO R9
VZ:     LDI 0
        STR R5
        INC R5
        DEC R9
        GLO R9
        BNZ VZ
        LDI LOW(VARS+V_RNG)
        PLO R5
        GHI R7
        STR R5
        INC R5
        GLO R7
        STR R5
        LDI LOW(VARS+V_SHOW)    ; ... but text shown
        PLO R5
        LDI 1
        STR R5
; command blocks to RAM
        LDI HIGH(INITBLK)
        PHI RA
        LDI LOW(INITBLK)
        PLO RA
        LDI HIGH(BLKP)
        PHI RB
        LDI LOW(BLKP)
        PLO RB
        LDI 64
        PLO R9
IB:     LDA RA
        STR RB
        INC RB
        DEC R9
        GLO R9
        BNZ IB
        LDI LOW(BLKQ)           ; BLKQ = 10 lo 15, ZT = 00 stamp
        PLO RB
        LDI 0x10
        STR RB
        INC RB
        INC RB
        LDI 0x15
        STR RB
        LDI LOW(ZT)
        PLO RB
        LDI 0
        STR RB
; the card: reset, layers, palette
        LDI HIGH(VINIT)
        PHI R7
        LDI LOW(VINIT)
        PLO R7
        LDI HIGH(VSEQ)
        PHI R0
        LDI LOW(VSEQ)
        PLO R0
        SEP R0
        LDI HIGH(PALINI)        ; palette: 0 .. 255 in one stream
        PHI R7
        LDI LOW(PALINI)
        PLO R7
        SEX R7
        OUT 3                   ; select PAL_INDEX
        OUT 2                   ; 0 (selection moves on to PAL_DATA)
        OUT 2                   ; entry 0: black for now
        OUT 2
        OUT 2
        LDI 239                 ; entries 1-239 white
        PLO R9
PW:     OUT 2
        OUT 2
        OUT 2
        DEC R7
        DEC R7
        DEC R7
        DEC R9
        GLO R9
        BNZ PW
        INC R7
        INC R7
        INC R7
        LDI 48                  ; entries 240-255: the status bar
        PLO R9
PU:     OUT 2
        DEC R9
        GLO R9
        BNZ PU
        SEX R2
; text map: clear (every cell transparent), then the status row
        LDI HIGH(TXCLR)
        PHI R7
        LDI LOW(TXCLR)
        PLO R7
        LDI HIGH(VSEQ)
        PHI R0
        LDI LOW(VSEQ)
        PLO R0
        SEP R0
        LDI HIGH(BLTIDL)
        PHI R0
        LDI LOW(BLTIDL)
        PLO R0
        SEP R0
        LDI HIGH(TXROW)
        PHI R7
        LDI LOW(TXROW)
        PLO R7
        LDI HIGH(VSEQ)
        PHI R0
        LDI LOW(VSEQ)
        PLO R0
        SEP R0
        LDI HIGH(STATUS)
        PHI R7
        LDI LOW(STATUS)
        PLO R7
        SEX R7
        LDI 160
        PLO R9
TXL:    OUT 2
        DEC R9
        GLO R9
        BNZ TXL
        SEX R2
        LDI LOW(VARS+V_SVC)     ; POLL sets the clock, background, text
        PLO R5
        LDI SV_BG+SV_L1+SV_CLK
        STR R5
        SEP R4
        LBR SOUP

; =====================================================================
;  SOUP: a new random field in the current mode, counter 0000
; =====================================================================
        .page
SOUP:   LDI LOW(VARS+V_MODE)    ; mode table -> variables
        PLO R5
        LDN R5
        SHL
        SHL
        SHL
        SHL
        ADI LOW(MODETAB)
        PLO RA
        LDI HIGH(MODETAB)
        ADCI 0
        PHI RA
        LDI LOW(VARS+V_WB)
        PLO R5
        LDI 16
        PLO R9
SM:     LDA RA
        STR R5
        INC R5
        DEC R9
        GLO R9
        BNZ SM
        LDI LOW(VARS+V_ABORT)
        PLO R5
        LDI 0
        STR R5
        LDI LOW(VARS+V_GEN)     ; counter "0000"
        PLO R5
        LDI 0x30
        STR R5
        INC R5
        STR R5
        INC R5
        STR R5
        INC R5
        STR R5
        LDI LOW(VARS+V_STAMP)
        PLO R5
        LDI 2
        STR R5
        LDI HIGH(ZT)
        PHI RA
        LDI LOW(ZT+1)
        PLO RA
        LDI 2
        STR RA
        LDI LOW(VARS+V_TGT)
        PLO R5
        LDI 0
        STR R5
        LDI LOW(VARS+V_CUR)
        PLO R5
        LDI HIGH(BUFA)
        STR R5
        INC R5
        LDI HIGH(BUFB)
        STR R5
        LDI LOW(VARS+V_SWOL)    ; sweep from the top
        PLO R5
        LDI 0
        STR R5
        INC R5
        STR R5
        INC R5
        STR R5
        INC R5
        STR R5
        LDI HIGH(OLDT)          ; no slot is old yet
        PHI RA
        LDI 0
        PLO RA
SO:     LDI 0
        STR RA
        INC RA
        GLO RA
        BNZ SO
; both pages: field 0 (dead), bar rows 240
        LDI LOW(VARS+V_TGT)
        PLO R5
        LDI 0
        STR R5
SPG:    LDI HIGH(BLTPG)
        PHI R0
        LDI LOW(BLTPG)
        PLO R0
        SEP R0
        LDI HIGH(BLTB)
        PHI R7
        LDI LOW(BLTB+6)
        PLO R7
        LDI LOW(VARS+V_TGT)
        PLO R5
        LDN R5
        STR R7                  ; dst page
        LDI LOW(BLTB+15)
        PLO R7
        LDI 0
        STR R7                  ; value 0
        INC R7
        STR R7                  ; op 0: fill
        LDI HIGH(BLTGO)
        PHI R0
        LDI LOW(BLTGO)
        PLO R0
        SEP R0
        LDI LOW(VARS+V_BARR)
        PLO R5
        LDN R5
        STR R2
        LDI HIGH(BLTB)
        PHI R7
        LDI LOW(BLTB+9)
        PLO R7
        LDN R2
        STR R7                  ; h = bar rows
        LDI LOW(BLTB+15)
        PLO R7
        LDI 240
        STR R7
        LDI HIGH(BLTGO)
        PHI R0
        LDI LOW(BLTGO)
        PLO R0
        SEP R0
        LDI LOW(VARS+V_TGT)
        PLO R5
        LDN R5
        XRI 2
        STR R5
        BNZ SPG                 ; page 2 next, then back to 0
; random cells, about 1 in 4 alive
        LDI LOW(VARS+V_RNG)
        PLO R5
        LDA R5
        PHI R7
        LDN R5
        PLO R7
        LDI LOW(VARS+V_H)
        PLO R5
        LDN R5
        PHI R9                  ; rows
        LDI HIGH(BUFA)
        PHI R8
        LDI LOW(VARS+V_RS)
        PLO R5
        LDN R5
        PLO R8                  ; row 1 byte 0 (BUFA is page aligned, RS < 256)
SRW:    INC R8                  ; byte 1
        LDI LOW(VARS+V_WB)
        PLO R5
        LDN R5
        PLO R9
SBY:    GLO R7                  ; xorshift16 (7, 9, 8)
        SHR
        STR R2                  ; lo >> 1
        GHI R7
        SHR
        LDI 0
        SHRC                    ; hi << 7
        OR
        STR R2
        GHI R7
        XOR
        PHI R7
        GLO R7
        SHR
        LDI 0
        SHRC                    ; lo << 7
        STR R2
        GLO R7
        XOR
        PLO R7
        GHI R7
        SHR
        STR R2
        GLO R7
        XOR
        PLO R7                  ; lo ^= hi >> 1
        STR R2
        GHI R7
        XOR
        PHI R7                  ; hi ^= lo
        STR R2
        GLO R7
        AND                     ; one byte: hi & lo
        STR R8
        INC R8
        DEC R9
        GLO R9
        BNZ SBY
        INC R8                  ; past the ghost byte
        GHI R9
        SMI 1
        PHI R9
        BNZ SRW
        LDI LOW(VARS+V_RNG)
        PLO R5
        GHI R7
        STR R5
        INC R5
        GLO R7
        STR R5
        LBR SDRAW

; draw every live cell of the soup into page 0 as a birth
        .page
SDRAW:  LDI LOW(VARS+V_RB0L)
        PLO R5
        LDA R5
        STR R2
        LDI LOW(VARS+V_RBL)
        PLO R5
        LDN R2
        STR R5
        LDI LOW(VARS+V_RB0H)
        PLO R5
        LDN R5
        STR R2
        LDI LOW(VARS+V_RBM)
        PLO R5
        LDN R2
        STR R5
        INC R5
        LDI 0                   ; page 0
        STR R5
        LDI LOW(VARS+V_H)
        PLO R5
        LDN R5
        STR R2
        LDI LOW(VARS+V_ROW)
        PLO R5
        LDN R2
        STR R5
        LDI HIGH(BUFA)
        PHI R8
        LDI LOW(VARS+V_RS)
        PLO R5
        LDN R5
        PLO R8
SDR:    INC R8
        LDI LOW(VARS+V_WB)
        PLO R5
        LDN R5
        PLO R9
SDB:    LDA R8
        BZ SDN
        PLO R7
        PHI R7
        SEP R1
SDN:    DEC R9
        GLO R9
        BNZ SDB
        INC R8
        LDI HIGH(ADDRB)
        PHI R0
        LDI LOW(ADDRB)
        PLO R0
        SEP R0
        LDI LOW(VARS+V_ROW)
        PLO R5
        LDN R5
        SMI 1
        STR R5
        BNZ SDR
        LBR SHOW

; ---------------------------------------------------------------------
;  ADDRB (CALL0): V_RB += VS, the VRAM address of the next row
; ---------------------------------------------------------------------
ADDRB:  LDI LOW(VARS+V_VSL)
        PLO R5
        LDA R5
        STR R2
        LDI LOW(VARS+V_RBL)
        PLO R5
        LDN R5
        ADD
        STR R5
        LDI LOW(VARS+V_VSH)
        PLO R5
        LDN R5
        STR R2
        LDI LOW(VARS+V_RBM)
        PLO R5
        LDN R5
        ADC
        STR R5
        INC R5
        LDN R5
        ADCI 0
        STR R5
        SEP R3

; =====================================================================
;  LOOP: one generation
; =====================================================================
        .page
LOOP:   LDI HIGH(BLTIDL)        ; the page copy must be done
        PHI R0
        LDI LOW(BLTIDL)
        PLO R0
        SEP R0
        LDI LOW(VARS+V_STAMP)   ; this generation's slot
        PLO R5
        LDN R5
        ADI 1
        XRI 240
        BNZ ST1
        LDI 2 ^ 240
ST1:    XRI 240
        STR R5
        PLO R7                  ; and in ZT, for RENDER
        LDI HIGH(ZT)
        PHI RA
        LDI LOW(ZT+1)
        PLO RA
        GLO R7
        STR RA
        PLO RA                  ; its old cells were all re-stamped:
        LDI HIGH(OLDT)          ; the slot is new again
        PHI RA
        LDI 0
        STR RA
        LDN R5                  ; the slot born 15 generations ago
        SMI 17                  ; turns 16 now: old from here on
        BDF ST2
        ADI 238
ST2:    ADI 2
        PLO RA
        LDI 1
        STR RA
; ghost cells: each row's byte 0 = its byte WB, byte WB+1 = byte 1
        LDI LOW(VARS+V_CUR)
        PLO R5
        LDN R5
        PHI RA
        LDI LOW(VARS+V_RS)
        PLO R5
        LDN R5
        PLO RA                  ; row 1 byte 0
        LDI LOW(VARS+V_H)
        PLO R5
        LDN R5
        PLO R9
        SEX R5
GH:     LDI LOW(VARS+V_WB)
        PLO R5
        GLO RA
        ADD
        PLO RB
        GHI RA
        ADCI 0
        PHI RB                  ; RB -> byte WB
        LDN RB
        STR RA
        INC RA
        INC RB
        LDN RA
        STR RB
        LDI LOW(VARS+V_RS)      ; RA -> next row byte 0
        PLO R5
        GLO RA
        ADD
        PLO RA
        GHI RA
        ADCI 0
        PHI RA
        DEC RA
        DEC R9
        GLO R9
        BNZ GH
; ghost rows: row 0 = row H, row H+1 = row 1  (RA -> row H+1 byte 0)
        LDI LOW(VARS+V_CUR)
        PLO R5
        LDN R5
        PHI RB
        LDI LOW(VARS+V_RS)
        PLO R5
        LDN R5
        PLO RB                  ; RB -> row 1
        PLO R9
GR1:    LDA RB
        STR RA
        INC RA
        DEC R9
        GLO R9
        BNZ GR1
        GLO RA                  ; RB = RA - 2 RS (row H), RA = row 0
        SMI 0                   ; DF = 1
        SEX R5
        SM
        PLO RB
        GHI RA
        SMBI 0
        PHI RB
        GLO RB
        SM
        PLO RB
        GHI RB
        SMBI 0
        PHI RB
        LDN R5
        PLO R9
        LDI LOW(VARS+V_CUR)
        PLO R5
        LDN R5
        PHI RA
        LDI 0
        PLO RA
GR0:    LDA RB
        STR RA
        INC RA
        DEC R9
        GLO R9
        BNZ GR0
        SEX R2
        LBR COMPUTE

; =====================================================================
;  COMPUTE: next generation into V_NXT, changes drawn into page V_TGT
; =====================================================================
        .page
COMPUTE: LDI LOW(VARS+V_HR)     ; cache pages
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
        LDI LOW(VARS+V_RS)      ; R8 -> cur row 1 byte 1, RF -> next row 1 byte 1
        PLO R5
        LDN R5
        ADI 1
        PLO R8
        PLO RF
        LDI LOW(VARS+V_CUR)
        PLO R5
        LDA R5
        PHI R8
        LDN R5
        PHI RF
        LDI LOW(VARS+V_H)
        PLO R5
        LDN R5
        STR R2
        LDI LOW(VARS+V_ROW)
        PLO R5
        LDN R2
        STR R5
        LDI LOW(VARS+V_RB0L)    ; VRAM address of row 1 in the target page
        PLO R5
        LDA R5
        STR R2
        LDI LOW(VARS+V_RBL)
        PLO R5
        LDN R2
        STR R5
        LDI LOW(VARS+V_RB0H)
        PLO R5
        LDN R5
        STR R2
        LDI LOW(VARS+V_RBM)
        PLO R5
        LDN R2
        STR R5
        LDI LOW(VARS+V_TGT)
        PLO R5
        LDN R5
        STR R2
        LDI LOW(VARS+V_RBH)
        PLO R5
        LDN R2
        STR R5
ROWLP:  LDI LOW(VARS+V_HR)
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
        LDI LOW(VARS+V_WB)
        PLO R5
        LDN R5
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
        LDI HIGH(ADDRB)
        PHI R0
        LDI LOW(ADDRB)
        PLO R0
        SEP R0
        SEP R4                  ; keypad
        LBNZ SOUP               ; key 1 or 5: start over
        LDI LOW(VARS+V_ROW)
        PLO R5
        LDN R5
        SMI 1
        STR R5
        LBNZ ROWLP
        LBR SWEEP

; =====================================================================
;  SWEEP: read SWN rows of the target page back; a cell whose slot is
;  16+ old gets slot 1 (white) through pointer 1
; =====================================================================
        .page
SWEEP:  LDI HIGH(BLKP)          ; start = page + RB0 + sweep offset
        PHI R0
        LDI LOW(BLKP+1)
        PLO R0
        LDI LOW(VARS+V_SWOL)
        PLO R5
        LDA R5
        STR R2
        LDI LOW(VARS+V_RB0L)
        PLO R5
        LDN R5
        ADD
        STR R0
        INC R0
        LDI LOW(VARS+V_SWOM)
        PLO R5
        LDA R5
        STR R2
        LDI LOW(VARS+V_RB0H)
        PLO R5
        LDN R5
        ADC
        STR R0
        INC R0
        LDI LOW(VARS+V_SWOH)
        PLO R5
        LDN R5
        STR R2
        LDI LOW(VARS+V_TGT)
        PLO R5
        LDN R5
        ADC
        STR R0
        LDI LOW(BLKP)
        PLO R0
        SEX R0
        OUT 3                   ; ADDR0 = start
        OUT 2
        OUT 2
        OUT 2
        OUT 3                   ; select VDATA0
        SEX R2
        LDI LOW(VARS+V_SWCL)
        PLO R5
        LDA R5
        PLO RB
        LDN R5
        PHI RB                  ; pixels
        LDI 0
        PLO RC
        PHI RC                  ; index
        LDI HIGH(OLDT)
        PHI RA
SWL:    INP 2                   ; the slot of the next pixel
        PLO RA
        LDN RA
        BNZ SWHIT
SWN:    INC RC
        DEC RB
        GLO RB
        BNZ SWL
        GHI RB
        BNZ SWL
        LBR SWEND
SWHIT:  LDI HIGH(BLKS)          ; its address = start + index
        PHI R0
        LDI LOW(BLKP+1)
        PLO R0
        LDA R0
        STR R2
        LDI LOW(BLKS+1)
        PLO R0
        GLO RC
        ADD
        STR R0
        INC R0
        LDI LOW(BLKP+2)
        PLO R7
        LDI HIGH(BLKP)
        PHI R7
        LDA R7
        STR R2
        GHI RC
        ADC
        STR R0
        INC R0
        LDN R7
        ADCI 0
        STR R0
        LDI LOW(BLKS)
        PLO R0
        SEX R0
        OUT 3                   ; ADDR1
        OUT 2
        OUT 2
        OUT 2
        OUT 3                   ; VDATA1
        OUT 2                   ; slot 1
        OUT 3                   ; VDATA0 again: pointer 0 reads on
        SEX R2
        BR SWN
SWEND:  LDI LOW(VARS+V_SWCL)    ; offset += pixels swept
        PLO R5
        LDA R5
        STR R2
        LDI LOW(VARS+V_SWOL)
        PLO R5
        LDN R5
        ADD
        STR R5
        LDI LOW(VARS+V_SWCH)
        PLO R5
        LDN R5
        STR R2
        LDI LOW(VARS+V_SWOM)
        PLO R5
        LDN R5
        ADC
        STR R5
        INC R5
        LDN R5
        ADCI 0
        STR R5
        LDI LOW(VARS+V_SWN)     ; rows done; whole field: from the top
        PLO R5
        LDN R5
        STR R2
        LDI LOW(VARS+V_SWROW)
        PLO R5
        LDN R5
        ADD
        STR R5
        STR R2
        LDI LOW(VARS+V_H)
        PLO R5
        LDN R5
        XOR
        BNZ CNT
        LDI LOW(VARS+V_SWOL)
        PLO R5
        LDI 0
        STR R5
        INC R5
        STR R5
        INC R5
        STR R5
        INC R5
        STR R5
; counter: four ASCII digits, 9999 -> 0000
CNT:    LDI LOW(VARS+V_GEN+3)
        PLO R5
CNL:    LDN R5
        ADI 1
        STR R5
        XRI 0x3A
        BNZ CND
        LDI 0x30
        STR R5
        DEC R5
        GLO R5
        XRI LOW(VARS+V_GEN-1)
        BNZ CNL
CND:    LDI LOW(VARS+V_CUR)     ; swap the bitmaps
        PLO R5
        LDA R5
        STR R2
        LDN R5
        DEC R5
        STR R5
        INC R5
        LDN R2
        STR R5
        LBR SHOW

; =====================================================================
;  SHOW: flip to the page just drawn at the next vertical blank, age
;  the palette, then copy the page to the other one with the blitter
; =====================================================================
        .page
SHOW:   LDI HIGH(BLKF)
        PHI R7
        LDI LOW(BLKF+1)
        PLO R7
        LDI LOW(VARS+V_SCALE)
        PLO R5
        LDN R5
        STR R7
        LDI LOW(BLKF+4)
        PLO R7
        LDI LOW(VARS+V_TGT)
        PLO R5
        LDN R5
        STR R7
        LDI LOW(BLKF)
        PLO R7
        SEX R7
        OUT 3                   ; L0 SCALE, BASE
        OUT 2
        OUT 2
        OUT 2
        OUT 2
        LDI HIGH(COMMIT)
        PHI R7
        LDI LOW(COMMIT)
        PLO R7
        OUT 3                   ; CTRL = display + commit
        OUT 2
        SEX R2
CMW:    INP 3
        ANI 0x08                ; STATUS.COMMIT: done at vertical blank
        BNZ CMW
        LDI LOW(VARS+V_SVC)     ; now: palette, counter
        PLO R5
        LDN R5
        ORI SV_PAL+SV_GEN+SV_CLK   ; the clock too: the measured speed follows
        STR R5
        SEP R4
        LBNZ SOUP
        LDI LOW(VARS+V_GEN+2)   ; the hex display: the counter's last two
        PLO R5                  ; digits (Q stays off: the card's Q terminal)
        LDA R5
        ANI 0x0F
        SHL
        SHL
        SHL
        SHL
        STR R2
        LDN R5
        ANI 0x0F
        OR
        STR R2
        OUT 4
        DEC R2
QDN:    LDI HIGH(BLTPG)         ; copy the shown page to the other one
        PHI R0
        LDI LOW(BLTPG)
        PLO R0
        SEP R0
        LDI LOW(VARS+V_TGT)
        PLO R5
        LDN R5
        STR R2
        LDI HIGH(BLTB)
        PHI R7
        LDI LOW(BLTB+3)
        PLO R7
        LDN R2
        STR R7                  ; src page
        LDI LOW(BLTB+6)
        PLO R7
        LDN R2
        XRI 2
        STR R7                  ; dst page
        STR R5                  ; and draw there next
        LDI LOW(BLTB+16)
        PLO R7
        LDI 1
        STR R7                  ; op 1: copy
        LDI HIGH(BLTB)
        PHI R7
        LDI LOW(BLTB)
        PLO R7
        SEX R7
        OUT 3
        LDI 16
        PLO R9
SBL:    OUT 2                   ; start it; LOOP waits for it
        DEC R9
        GLO R9
        BNZ SBL
        SEX R2
        LBR LOOP

; =====================================================================
;  POLL  (SEP R4, returns with SEP R3, D = V_ABORT)
;  The keypad, then the services asked for in V_SVC.  Called between
;  rows and after each flip.  Uses R0, R5, R6, R7, R9 and X.
; =====================================================================
        .page
POLLX:  SEX R2
        SEP R3
POLL:   SEX R5
        LDI LOW(VARS+V_HELD)
        PLO R5
        B4 KEYDN                ; IN held
        LDI 0
        STR R5                  ; no key: clear held
        LBR SERV
KEYDN:  LDN R5
        LBNZ SERV               ; the same press
        LDI 1
        STR R5
        LDI LOW(VARS+V_TMP)
        PLO R5
        INP 4                   ; the digit typed
        ANI 0x0F
        BZ K0
        XRI 1
        BZ K1
        XRI 3
        BZ K2
        XRI 1
        BZ K3
        XRI 7
        BZ K4
        XRI 1
        BZ K5
        XRI 3
        BZ K6
        LBR SERV                ; 7-F: reserved
K0:     LDI LOW(VARS+V_SHOW)    ; status text on/off
        PLO R5
        LDN R5
        XRI 1
        STR R5
        LDI SV_L1
        BR KSV
K1:     LDI LOW(VARS+V_ABORT)   ; new soup
        PLO R5
        LDI 1
        STR R5
        BR SERV
K2:     LDI LOW(VARS+V_BG)      ; background step
        PLO R5
        LDN R5
        ADI 1
        ANI 3
        STR R5
        LDI SV_BG
        BR KSV
K3:     LDI LOW(VARS+V_MONO)    ; colour on/off
        BR KT
K4:     LDI LOW(VARS+V_FINE)    ; fine age ramp on/off
KT:     PLO R5
        LDN R5
        XRI 1
        STR R5
        LDI SV_PAL
        BR KSV
K5:     LDI LOW(VARS+V_MODE)    ; next grid size (0, 1, 2), new soup
        PLO R5
        LDN R5
        ADI 1
        XRI 3
        BNZ K5A
        LDI 3
K5A:    XRI 3
        STR R5
        LDI LOW(VARS+V_ABORT)
        PLO R5
        LDI 1
        STR R5
        LDI SV_GRID
        BR KSV
K6:     LDI LOW(VARS+V_CLK)     ; next clock speed: CLKOUT now
        PLO R5
        LDN R5
        ADI 1
        ANI 3
        STR R5
        ADI LOW(CLKTAB)
        PLO R7
        LDI HIGH(C0F)
        PHI R7
        LDI LOW(C0F)
        PLO R0
        GHI R7
        PHI R0
        SEX R0
        OUT 3                   ; select CLKOUT
        SEX R7
        OUT 2                   ; the step's speed
        SEX R5
        LDI SV_CLK
KSV:    PLO R6
        LDI LOW(VARS+V_SVC)
        PLO R5
        GLO R6
        OR
        STR R5
SERV:   LDI LOW(VARS+V_SVC)
        PLO R5
        LDN R5
        ANI SV_PAL
        LBZ SV2
; -- the 16 newest slots: age 1 (this generation) down to age 16
        LDI HIGH(COLTAB)
        PHI R7
        LDI LOW(VARS+V_FINE)
        PLO R5
        LDN R5
        BZ PCOL
        LDI LOW(FINTAB)
        BR PSET
PCOL:   LDI LOW(COLTAB)
PSET:   PLO R7
        LDI LOW(VARS+V_MONO)
        PLO R5
        LDN R5
        BZ PMON
        LDI LOW(MONTAB)
        PLO R7
PMON:   LDI LOW(VARS+V_STAMP)
        PLO R5
        LDN R5
        PLO R6                  ; slot
        LDI 16
        PLO R9
        LDI HIGH(BLKC)
        PHI R0
PLP:    LDI LOW(BLKC+1)
        PLO R0
        GLO R6
        STR R0
        DEC R0
        SEX R0
        OUT 3                   ; PAL_INDEX = slot
        OUT 2
        SEX R7
        OUT 2                   ; R G B
        OUT 2
        OUT 2
        GLO R6                  ; previous slot, 2 -> 239
        SMI 1
        PLO R6
        SMI 2
        BDF POK
        GLO R6
        ADI 238
        PLO R6
POK:    DEC R9
        GLO R9
        BNZ PLP
        SEX R5
SV2:    LDI LOW(VARS+V_SVC)
        PLO R5
        LDN R5
        ANI SV_BG
        LBZ SV3
; -- palette 0: the background
        LDI HIGH(BLKC)
        PHI R0
        LDI LOW(BLKC+1)
        PLO R0
        LDI 0
        STR R0
        DEC R0
        SEX R0
        OUT 3
        OUT 2
        LDI LOW(VARS+V_BG)
        PLO R5
        LDN R5
        STR R2
        SHL
        SEX R2
        ADD                     ; x 3
        ADI LOW(BGTAB)
        PLO R7
        LDI HIGH(BGTAB)
        PHI R7
        SEX R7
        OUT 2
        OUT 2
        OUT 2
        SEX R5
SV3:    LDI LOW(VARS+V_SVC)
        PLO R5
        LDN R5
        ANI SV_L1
        LBZ SV4
; -- layer 1 (the status text) on or off, at the next vertical blank
        LDI HIGH(L1OFF)
        PHI R7
        LDI LOW(L1OFF)
        PLO R7
        LDI LOW(VARS+V_SHOW)
        PLO R5
        LDN R5
        BZ L1S
        LDI LOW(L1ON)
        PLO R7
L1S:    SEX R7
        OUT 3
        OUT 2
        OUT 3
        OUT 2
        SEX R5
SV4:    LBR SV4P
        .page
SV4P:   LDI LOW(VARS+V_SVC)
        PLO R5
        LDN R5
        ANI SV_CLK
        BZ SV5
; -- the clock the card measures (HOSTCLK, 10 kHz units) as "d.dd"
        LDI HIGH(C70)
        PHI R7
        LDI LOW(C70)
        PLO R7
        SEX R7
        OUT 3                   ; select HOSTCLK
        SEX R5
        LDI LOW(VARS+V_TMP)
        PLO R5
        INP 2                   ; low byte (latches the high byte)
        INC R5
        INP 2                   ; high byte, in V_T2
        LDI 0x2F                ; '0' - 1
        PLO R6
SVC1:   INC R6                  ; hundreds = MHz: subtract 100 until it borrows
        LDI LOW(VARS+V_TMP)
        PLO R5
        LDN R5
        SMI 100
        STR R5
        INC R5
        LDN R5
        SMBI 0
        STR R5
        BDF SVC1
        DEC R5
        LDN R5
        ADI 100                 ; the last 100 back: 0-99
        PLO R9
        LDI LOW(VARS+V_CLKT)
        PLO R5
        GLO R6
        STR R5                  ; "d"
        INC R5
        LDI 0x2E
        STR R5                  ; "."
        INC R5
        LDI 0x2F
        PLO R6
SVC2:   INC R6                  ; tens
        GLO R9
        SMI 10
        PLO R9
        BDF SVC2
        GLO R6
        STR R5                  ; "d"
        INC R5
        GLO R9
        ADI 0x3A                ; the last 10 back, and '0'
        STR R5                  ; "d"
        GHI R5
        PHI R7
        LDI LOW(VARS+V_CLKT)
        PLO R7
        LDI 0x52                ; column 41
        PLO R6
        LDI 4
        PLO R9
        LDI HIGH(TEXT)
        PHI R0
        LDI LOW(TEXT)
        PLO R0
        SEP R0
SV5:    LDI LOW(VARS+V_SVC)
        PLO R5
        LDN R5
        ANI SV_GRID
        BZ SV6
; -- the grid size
        LDI HIGH(GRIDSTR)
        PHI R7
        LDI LOW(VARS+V_MODE)
        PLO R5
        LDN R5                  ; 7 x mode (X = R5: the mode)
        SHL
        SHL
        SHL
        SM
        ADI LOW(GRIDSTR)
        PLO R7
        LDI 0x32                ; column 25
        PLO R6
        LDI 7
        PLO R9
        LDI HIGH(TEXT)
        PHI R0
        LDI LOW(TEXT)
        PLO R0
        SEP R0
SV6:    LDI LOW(VARS+V_SVC)
        PLO R5
        LDN R5
        ANI SV_GEN
        BZ SVX
; -- the counter
        LDI HIGH(VARS+V_GEN)
        PHI R7
        LDI LOW(VARS+V_GEN)
        PLO R7
        LDI 0x1A                ; column 13
        PLO R6
        LDI 4
        PLO R9
        LDI HIGH(TEXT)
        PHI R0
        LDI LOW(TEXT)
        PLO R0
        SEP R0
SVX:    LDI LOW(VARS+V_SVC)
        PLO R5
        LDI 0
        STR R5
        LDI LOW(VARS+V_ABORT)
        PLO R5
        LDN R5
        LBR POLLX

; ---------------------------------------------------------------------
;  TEXT (SEP R0 from POLL, returns with SEP R4): R9.lo characters from
;  R7 to the status row at byte R6.lo of the text map (pointer 1,
;  which steps 2: past the attribute bytes)
; ---------------------------------------------------------------------
TEXT:   LDI HIGH(BLKT)
        PHI R6
        GLO R6
        STR R2
        LDI LOW(BLKT)
        PLO R6
        INC R6
        LDN R2
        STR R6
        DEC R6
        SEX R6
        OUT 3                   ; ADDR1 = 0x0380cc
        OUT 2
        OUT 2
        OUT 2
        OUT 3                   ; select VDATA1
        SEX R7
TXT:    OUT 2
        DEC R9
        GLO R9
        BNZ TXT
        SEX R5
        SEP R4

; =====================================================================
;  Tables
; =====================================================================
        .page
; ages 1-16, R G B: the six bands (1 green, 2 yellow, 3-4 red,
; 5-8 violet, 9-15 aqua, 16+ white)
COLTAB: .db 0x00,0xD8,0x30, 0xF0,0xE8,0x00, 0xF0,0x10,0x10, 0xF0,0x10,0x10
        .db 0xB0,0x40,0xFF, 0xB0,0x40,0xFF, 0xB0,0x40,0xFF, 0xB0,0x40,0xFF
        .db 0x00,0xE0,0xE0, 0x00,0xE0,0xE0, 0x00,0xE0,0xE0, 0x00,0xE0,0xE0
        .db 0x00,0xE0,0xE0, 0x00,0xE0,0xE0, 0x00,0xE0,0xE0, 0xFF,0xFF,0xFF
; key 4: every age 1-15 its own colour, round the colour wheel
FINTAB: .db 0x00,0xFF,0x40, 0x80,0xFF,0x00, 0xE0,0xFF,0x00, 0xFF,0xC0,0x00
        .db 0xFF,0x80,0x00, 0xFF,0x40,0x00, 0xFF,0x00,0x40, 0xFF,0x00,0x90
        .db 0xE0,0x00,0xE0, 0x90,0x00,0xFF, 0x40,0x20,0xFF, 0x00,0x60,0xFF
        .db 0x00,0xA0,0xFF, 0x00,0xE0,0xE0, 0xA0,0xFF,0xF0, 0xFF,0xFF,0xFF
; key 3: colour off, every live cell white
MONTAB: .db 0xFF,0xFF,0xFF, 0xFF,0xFF,0xFF, 0xFF,0xFF,0xFF, 0xFF,0xFF,0xFF
        .db 0xFF,0xFF,0xFF, 0xFF,0xFF,0xFF, 0xFF,0xFF,0xFF, 0xFF,0xFF,0xFF
        .db 0xFF,0xFF,0xFF, 0xFF,0xFF,0xFF, 0xFF,0xFF,0xFF, 0xFF,0xFF,0xFF
        .db 0xFF,0xFF,0xFF, 0xFF,0xFF,0xFF, 0xFF,0xFF,0xFF, 0xFF,0xFF,0xFF
; key 2: blue, black, green, red, at half level so no cell vanishes
BGTAB:  .db 0x00,0x00,0x70, 0x00,0x00,0x00, 0x00,0x3C,0x00, 0x50,0x00,0x00
; key 6: CLKOUT in 100 kHz units (SPEC 4.7), after the register numbers
C0F:    .db 0x0F
C70:    .db 0x70
CLKTAB: .db 18, 25, 32, 40
GRIDSTR: .db "320x232", "160x116", "80x58  "
L1ON:   .db 0x40, 0x32, 0x08, 0x05     ; L1 TYPE text 8x16 transparent; CTRL commit
L1OFF:  .db 0x40, 0x00, 0x08, 0x05
COMMIT: .db 0x08, 0x05                 ; CTRL: display on, AUTO off, commit
; per mode: WB H RS VSL VSH RB0L RB0H SWN SWCL SWCH SCALE ROWS BARR, pad
MODETAB: .db 40, 232, 42, 0x40, 0x01, 0x00, 0x0A, 2, 0x80, 0x02, 0x11, 240, 8, 0, 0, 0
        .db 20, 116, 22, 0xA0, 0x00, 0x80, 0x02, 1, 0xA0, 0x00, 0x22, 120, 4, 0, 0, 0
        .db 10, 58, 12, 0x50, 0x00, 0xA0, 0x00, 1, 0x50, 0x00, 0x33, 60, 2, 0, 0, 0   ; ELF II build: x8

        .page
; command blocks, copied to D700 at power-on
INITBLK: .db 0x10, 0, 0, 0, 0x15, 0, 0, 0          ; BLKP
        .db 0x18, 0, 0, 0, 0x1D, 0x01, 0x15, 0     ; BLKS
        .db 0x18, 0, 0x80, 0x03, 0x1D, 0, 0, 0     ; BLKT
        .db 0x20, 0, 0, 0, 0, 0, 0, 0              ; BLKC
        .db 0x60, 0, 0, 0, 0, 0, 0, 0              ; BLTB
        .db 0, 0, 0, 0, 0, 0, 0, 0
        .db 0, 0, 0, 0, 0, 0, 0, 0
        .db 0x31, 0, 0, 0, 0, 0, 0, 0              ; BLKF
; the card at power-on: select, count, data ... 0xFF
VINIT:  .db 0x08, 1, 0x80                ; CTRL: reset
        .db 0x08, 1, 0x04                ; CTRL: display on, AUTO off
        .db 0x09, 1, 0x00                ; IRQ_ENABLE: none
        .db 0x0D, 1, 0x00                ; FLAG_SRC: vertical blank
        .db 0x0E, 1, 240                 ; BACKDROP
        .db 0x1B, 2, 0x02, 0x00          ; STEP1 = 2 (text: characters only)
        .db 0x30, 5, 0x0D, 0x11, 0, 0, 0 ; L0: bitmap 8 bpp, x2, page 0
        .db 0x40, 5, 0x32, 0x00, 0, 0x80, 3 ; L1: text 8x16, transparent, x1, 0x038000
        .db 0x4D, 1, 240                 ; L1 PAL_OFFSET: status colours 240-255
        .db 0x08, 1, 0x05                ; commit
        .db 0xFF
; blitter: clear the text map (0x038000, 30 rows of 160 bytes)
TXCLR:  .db 0x63, 3, 0x00, 0x80, 0x03
        .db 0x66, 4, 160, 0, 30, 0
        .db 0x6C, 2, 160, 0
        .db 0x6E, 2, 0, 0                ; value 0, op 0: fill
        .db 0xFF
; pointer 0 to the status row, step 1, then select VDATA0
TXROW:  .db 0x10, 3, 0x00, 0x80, 0x03
        .db 0x13, 2, 1, 0
        .db 0x15, 0
        .db 0xFF
; palette stream: select PAL_INDEX, 0, entry 0, then white x 239, then 240-255
PALINI: .db 0x20, 0x00, 0x00, 0x00, 0x00
        .db 0xFF, 0xFF, 0xFF
        .db 0x14,0x14,0x14, 0xFF,0xFF,0xFF, 0xFF,0xB0,0x00, 0x8A,0x8A,0x8A
        .db 0,0,0, 0,0,0, 0,0,0, 0,0,0, 0,0,0, 0,0,0
        .db 0,0,0, 0,0,0, 0,0,0, 0,0,0, 0,0,0, 0,0,0

        .page
; the status row: 80 cells of character, attribute (fg low nibble:
; 1 white, 2 amber, 3 grey; background 0 = transparent).  Columns:
; 1 LIFE-4, 9 GEN, 13 counter, 20 GRID, 25 size, 35 CLOCK, 41 MHz value,
; 54 AVI ELF II + COSMAC VDP
STATUS:
        .db 0x20,1, 0x4C,2, 0x49,2, 0x46,2, 0x45,2, 0x2D,2, 0x34,2, 0x20,1
        .db 0x20,1, 0x47,3, 0x45,3, 0x4E,3, 0x20,1, 0x30,1, 0x30,1, 0x30,1
        .db 0x30,1, 0x20,1, 0x20,1, 0x20,1, 0x47,3, 0x52,3, 0x49,3, 0x44,3
        .db 0x20,1, 0x33,1, 0x32,1, 0x30,1, 0x78,1, 0x32,1, 0x33,1, 0x32,1
        .db 0x20,1, 0x20,1, 0x20,1, 0x43,3, 0x4C,3, 0x4F,3, 0x43,3, 0x4B,3
        .db 0x20,1, 0x31,1, 0x2E,1, 0x37,1, 0x39,1, 0x20,1, 0x4D,1, 0x48,1
        .db 0x7A,1, 0x20,1, 0x20,1, 0x20,1, 0x41,3, 0x56,3, 0x49,3, 0x20,3
        .db 0x45,3, 0x4C,3, 0x46,3, 0x20,3, 0x49,3, 0x49,3, 0x20,3, 0x2B,3
        .db 0x20,3, 0x43,3, 0x4F,3, 0x53,3, 0x4D,3, 0x41,3, 0x43,3, 0x20,3
        .db 0x56,3, 0x44,3, 0x50,3, 0x20,1, 0x20,1, 0x20,1, 0x20,1, 0x20,1
