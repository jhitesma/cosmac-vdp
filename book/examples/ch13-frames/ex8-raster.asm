; ex8-raster.asm (chapter 13, exercise 8): a red bar across the text
; screen, lines 200 to 279. A line-match interrupt changes palette entry
; 4, the blue behind the text, at the bar's top and puts it back at the
; bottom; each time it moves IRQ_LINE to the other edge.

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

TOP     = 200                   ; the bar's first line
BOTTOM  = 280                   ; the first line below it
EARLY   = 9                     ; lines from the match to the palette writes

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

MAIN:   LDI HIGH(INT)
        PHI R1
        LDI LOW(INT)
        PLO R1
        LDI IRQ_STATUS          ; clear stale bits
        STR R2
        OUT 3
        DEC R2
        LDI 0x07
        STR R2
        OUT 2                   ; IRQ_LINE is selected next
        DEC R2
        LDI LOW(TOP - EARLY)
        STR R2
        OUT 2
        DEC R2
        LDI HIGH(TOP - EARLY)
        STR R2
        OUT 2
        DEC R2
        LDI IRQ_ENABLE
        STR R2
        OUT 3
        DEC R2
        LDI 0x02                ; the line match only
        STR R2
        OUT 2
        DEC R2
        SEX R3
        RET                     ; X = 2, P = 3, IE = 1
        .db 0x23
MA1:    IDL                     ; nothing else to do
        BR MA1

; ---- The interrupt routine (the shape of irqclock.asm's), on R1
IR9:    IRX
        LDXA
        SHL
        LDXA
        RET
INT:    DEC R2
        SAV
        DEC R2
        STXD
        SHRC
        STXD
        LDI HIGH(PHASE)         ; RD = this edge's entry
        PHI RD
        LDI LOW(PHASE)
        PLO RD
        LDN RD
        XRI 5                   ; 0 and 5 trade places
        STR RD
        XRI 5                   ; and D is this edge's offset
        ADI LOW(BARTAB)
        PLO RD
        LDI HIGH(BARTAB)
        PHI RD
        LDI PAL_INDEX
        STR R2
        OUT 3
        DEC R2
        LDI 4
        STR R2
        OUT 2                   ; PAL_DATA is selected next
        DEC R2
        SEX R2                  ; a pad: it puts all three writes
        SEX RD                  ; inside one line
        OUT 2                   ; R, G, B: on the screen at once
        OUT 2
        OUT 2
        SEX R2
        LDI IRQ_STATUS          ; acknowledge the match
        STR R2
        OUT 3
        DEC R2
        LDI 0x02
        STR R2
        OUT 2                   ; IRQ_LINE is selected next
        DEC R2
        SEX RD
        OUT 2                   ; the other edge's line
        OUT 2
        SEX R2
        BR IR9

BARTAB: .db 0xCD, 0x00, 0x00, LOW(BOTTOM - EARLY), HIGH(BOTTOM - EARLY)
        .db 0x00, 0x00, 0xEE, LOW(TOP - EARLY), HIGH(TOP - EARLY)
PHASE:  .db 0                   ; the next edge: 0 the top, 5 the bottom
