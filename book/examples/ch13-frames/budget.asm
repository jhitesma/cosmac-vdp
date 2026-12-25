; budget.asm (chapter 13): how much work fits in one frame? Each frame
; does one more unit of work (100 instruction times) than the frame
; before, then asks the card whether the next vertical blank has come.
; The display counts the units that fit and stops at the last of them.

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

UNITN   = 31                    ; 2 + 3 x 31 + 2 pads + 3 = 100 instruction times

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
        PLO R8                  ; the units to try this frame
BU1:    B2 BU1                  ; wait out a blank we are in
BU2:    BN2 BU2                 ; then wait for the next to start
        LDI IRQ_STATUS          ; clear the blank's latched bit
        STR R2
        OUT 3
        DEC R2
        LDI 1
        STR R2
        OUT 2
        DEC R2
        GLO R8
        PLO R9                  ; units left
BU3:    LDI UNITN               ; one unit of work
        PLO RA
BU4:    DEC RA
        GLO RA
        BNZ BU4
        SEX R2                  ; two pads that change nothing
        SEX R2
        DEC R9
        GLO R9
        BNZ BU3
        LDI IRQ_STATUS          ; has the next blank begun?
        STR R2
        OUT 3
        DEC R2
        INP 2
        ANI 1
        BNZ BU9
        GLO R8                  ; no: R8 units fit, so show it
        STR R2
        OUT 4
        DEC R2
        INC R8                  ; and try one more
        BR BU1
BU9:    IDL                     ; the display keeps the last that fit
