; ex6-keeptime.asm (chapter 13, exercise 6): clock.asm made to keep the
; time of a card at 59.94 Hz. Five seconds in every 84 are 59 frames
; long, the rest 60, which makes 5,035 frames in 84 seconds: exactly
; the card's 25,175,000 / 420,000 frames a second.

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

TROW    = 2 * 160 + 2 * 10      ; row 2, column 10: the time
KROW    = 4 * 160 + 2 * 10      ; row 4, column 10: the key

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

MAIN:   LDI STEP0               ; STEP0 = 2: characters only
        STR R2
        OUT 3
        DEC R2
        LDI 2
        STR R2
        OUT 2
        DEC R2
        LDI HIGH(TROW - 12)     ; the two titles
        PHI RC
        LDI LOW(TROW - 12)
        PLO RC
        LDI HIGH(T_TIME)
        PHI RA
        LDI LOW(T_TIME)
        PLO RA
        SEP R4
        .db HIGH(TEXTAT), LOW(TEXTAT)
        LDI HIGH(KROW - 12)
        PHI RC
        LDI LOW(KROW - 12)
        PLO RC
        SEP R4                  ; T_KEY follows T_TIME: RA is there
        .db HIGH(TEXTAT), LOW(TEXTAT)
        SEP R4                  ; the first second's length
        .db HIGH(NEWSEC), LOW(NEWSEC)
CL1:    SEP R4
        .db HIGH(WAITVB), LOW(WAITVB)
        LDI HIGH(TICKS)         ; first keep the time
        PHI R7
        LDI LOW(TICKS)
        PLO R7
        LDN R7
        ADI 1
        STR R7
        INC R7                  ; LIMIT follows TICKS
        SEX R7
        XOR                     ; D = 0 when TICKS reaches LIMIT
        SEX R2
        DEC R7
        BNZ CL3
        STR R7                  ; D is 0: a new second
        SEP R4
        .db HIGH(NEWSEC), LOW(NEWSEC)
        LDI HIGH(TIME + 5)
        PHI RA
        LDI LOW(TIME + 5)
        PLO RA
        SEP R4
        .db HIGH(INCD), LOW(INCD)
        LDI HIGH(TIME + 4)      ; ten seconds' digit at 6?
        PHI RA
        LDI LOW(TIME + 4)
        PLO RA
        LDN RA
        XRI 0x36                ; '6'
        BNZ CL2
        LDI 0x30                ; '0', and a minute more
        STR RA
        DEC RA
        DEC RA
        SEP R4
        .db HIGH(INCD), LOW(INCD)
CL2:    LDI HIGH(DIRTY)         ; mark the time
        PHI R7
        LDI LOW(DIRTY)
        PLO R7
        LDN R7
        ORI 1
        STR R7
CL3:    SEP R4                  ; then look at the keypad
        .db HIGH(KEYED), LOW(KEYED)
        BZ CL6
        SMI 11                  ; D was the key + 1: now the key - 10
        BDF CL4
        ADI 10 + 0x30           ; 0-9: '0'-'9'
        BR CL5
CL4:    ADI 0x41                ; A-F: 'A'-'F'
CL5:    STR R2
        LDI HIGH(KEYC)
        PHI R7
        LDI LOW(KEYC)
        PLO R7
        LDN R2
        STR R7
        LDI HIGH(DIRTY)         ; mark the key
        PHI R7
        LDI LOW(DIRTY)
        PLO R7
        LDN R7
        ORI 2
        STR R7
CL6:    LDI HIGH(DIRTY)         ; last, draw one marked field
        PHI R7
        LDI LOW(DIRTY)
        PLO R7
        LDN R7
        SHR
        BNF CL7
        LDN R7                  ; the time, first if both
        ANI 2
        STR R7
        LDI HIGH(TROW)
        PHI RC
        LDI LOW(TROW)
        PLO RC
        LDI HIGH(TIME + 1)
        PHI RA
        LDI LOW(TIME + 1)
        PLO RA
        SEP R4
        .db HIGH(TEXTAT), LOW(TEXTAT)
        BR CL1
CL7:    SHR
        BNF CL1
        LDI 0                   ; the key
        STR R7
        LDI HIGH(KROW)
        PHI RC
        LDI LOW(KROW)
        PLO RC
        LDI HIGH(KEYC)
        PHI RA
        LDI LOW(KEYC)
        PLO RA
        SEP R4
        .db HIGH(TEXTAT), LOW(TEXTAT)
        BR CL1

        .page                   ; the routines below start a new page
; NEWSEC: choose the length of the second that starts now. ACC gains 5
; a second; each time it reaches 84 the second is 59 frames long, five
; times in every 84 seconds. Uses R7.
NEWSEC: LDI HIGH(ACC)
        PHI R7
        LDI LOW(ACC)
        PLO R7
        LDN R7
        ADI 5
        STR R7
        SMI 84
        BNF NS1                 ; below 84: 60 frames
        STR R7                  ; 84 or more: take 84 off
        LDI 59                  ; and make this one short
        BR NS2
NS1:    LDI 60
NS2:    DEC R7                  ; LIMIT is just before ACC
        STR R7
        SEP R5

; TEXTAT: write the zero-ended string at RA into the text map at RC,
; characters only (STEP0 is 2). RA is left past the 0. Uses RF.
TEXTAT: LDI 0
        SEP R4
        .db HIGH(SETADDR), LOW(SETADDR)
TA1:    LDA RA
        BZ TA9
        STR R2
        OUT 2
        DEC R2
        BR TA1
TA9:    SEP R5

; WAITVB: wait for the start of the next vertical blank (STATUS bit 7).
; INP 3 also stores STATUS at M(R2).
WAITVB: INP 3
        SHL
        BDF WAITVB
WV2:    INP 3
        SHL
        BNF WV2
        SEP R5

; BWAIT: wait while the blitter is busy (STATUS bit 6)
BWAIT:  INP 3
        ANI BUSY
        BNZ BWAIT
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

TICKS:  .db 0                   ; frames into this second
LIMIT:  .db 60                  ; frames in this second: 59 or 60
ACC:    .db 0                   ; fifths of a frame owed, 0-83
DIRTY:  .db 3                   ; bit 0 the time, bit 1 the key
TIME:   .db " 00:00", 0         ; the space stops INCD's carry
KEYC:   .db "-", 0
T_TIME: .db "TIME", 0
T_KEY:  .db "KEY", 0
