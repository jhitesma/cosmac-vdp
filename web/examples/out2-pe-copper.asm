; Demo: OUT 2 copper bars for the PE Elf, in the 143 bytes below cosmac-loader's
; stage 2. Seven copper bars chase each other along a sine wave. The wave is
; computed live: one oscillator integrated with Minsky's circle algorithm
; (HAKMEM item 149: x += y / 8, then y -= x / 8, which stays on its circle).
;
; Tricks:
; - The bars are a one-pixel-wide 8 bpp column (STRIDE 1) on L1 that wraps
;   across the whole screen: a bar is 31 OUTs.
; - One oscillator for all seven bars: it steps 7 times between bars, so they
;   sit about 50 degrees apart, and nothing is saved between frames. One lap is
;   about 50 steps, but integer Minsky orbits close exactly, so most starts
;   either stand still or jump a whole step a frame. The start used here closes
;   only after many laps, so 7 x 7 steps a frame is a slow, steady drift. (It
;   was found by simulating the integer arithmetic over all starts.)
; - The palette is made at start, all 256 entries: shade = bits 0-2 (x 32),
;   and bits 3-5 pick red, green and blue. Shade 0 is black whatever the
;   colour, so one profile (black, 1..7..1, black), ORed with the bar's 8k,
;   draws any bar. Its 9 black rows at each end erase where it was a frame ago.
; - The column sits in the boot text map at VRAM 0100. Its bytes (0x20 and
;   0x47) are shade 0 in that palette: black, so nothing needs clearing.
; - The scratch byte M(R2) is address 0000, the first instruction, which has
;   already run. M(R2) holds the bar's colour: "OR, DEC R2, STR R2, OUT" makes and sends a
;   row, and the OUT steps R2 back onto the colour.
; - Register writes are inline (X = P: OUT sends the byte after it).
; - Vertical blank comes from STATUS (INP 3), not from /FLAG.
;
; While loading with cosmac-loader, keep the card's /FLAG off EF2 and EF3
; (its jumper out): it pulses with vertical blank.

DATA = 2
CTRL = 3

        .org 0
        LDI  0                  ; X = P = R0 at reset: inline register writes
        PHI  R2                 ; M(R2) scratch at 0000: this LDI, never run again
        PLO  R2                 ; (DEC R2 reaches FFFF: 00FF on a 256-byte Elf)
        PLO  RE
        PLO  RA
        LDI  $88                ; the oscillator, offset by 128: a start whose orbit
        PLO  RC                 ; closes only after many laps, so the chain drifts
        LDI  $CE                ; slowly (at most 9 rows a frame; tools: see below)
        PHI  RC
        OUT  CTRL               ; L1: 8 bpp bitmap, x16 x2, BASE 000100
        .db  $40
        OUT  DATA
        .db  $0D
        OUT  DATA
        .db  $14
        OUT  DATA
        .db  0
        OUT  DATA
        .db  1
        OUT  CTRL               ; L1 STRIDE 1
        .db  $47
        OUT  DATA
        .db  1
        OUT  CTRL               ; PAL_DATA (PAL_INDEX is 0 after reset)
        .db  $21
        SEX  R2

pl:     GLO  RA                 ; entry i: channels from bits 3-5
        SHR
        SHR
        SHR
        PHI  RE
        LDI  3
        PLO  RD
chan:   GHI  RE
        SHR
        PHI  RE
        GLO  RE                 ; RE.0: the shade, (i & 7) x 32
        BDF  lit
        LDI  0
lit:    STR  R2
        OUT  DATA
        DEC  R2
        DEC  RD
        GLO  RD
        BNZ  chan
        GLO  RE
        ADI  32
        PLO  RE
        INC  RA
        GLO  RA
        BNZ  pl

frame:  INP  CTRL               ; wait for vertical blank
        SHL
        BNF  frame
        LDI  56                 ; bars k = 7 .. 1, RA.0 = 8k
bar:    PLO  RA
        LDI  7
        PLO  RD
osc:    GHI  RC                 ; x += y / 8 (signed: the 128 offset is 16 after / 8)
        SHR
        SHR
        SHR
        SMI  16
        STR  R2
        GLO  RC
        ADD
        PLO  RC
        SHR                     ; y -= x / 8
        SHR
        SHR
        SMI  16
        STR  R2
        GHI  RC
        SM
        PHI  RC
        DEC  RD
        GLO  RD
        BNZ  osc
        SEX  R0                 ; ADDR0 = 000100 + x (lo computed, mid inline; hi stays 0)
        OUT  CTRL
        .db  $10
        SEX  R2
        GLO  RC
        SMI  40                 ; (centres the swing: x is 56-207)
        STR  R2
        OUT  DATA
        DEC  R2
        SEX  R0
        OUT  DATA
        .db  1
        OUT  CTRL               ; then VDATA0 (STEP0 is 1 after reset)
        .db  $15
        SEX  R2
        GLO  RA                 ; M(R2) = 8k
        STR  R2
        LDI  31
        PLO  RD
rows:   GLO  RD                 ; shade 7 - |r - 16|, or 0: 9 black rows each end
        SMI  16
        BDF  pos
        SDI  0
pos:    SDI  7
        BDF  shade
        LDI  0
shade:  OR
        DEC  R2
        STR  R2
        OUT  DATA
        DEC  RD
        GLO  RD
        BNZ  rows
        GLO  RA
        SMI  8
        BNZ  bar
        BR   frame
end:
