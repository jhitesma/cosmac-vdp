; irqclock.asm (chapter 13): BYTE's sieve benchmark (8,191 flags, ten
; passes) is the main program, while an interrupt routine on R1 counts
; frames at each vertical blank and keeps the seconds on the screen.
; After its setup the main program never touches the card; the display
; shows the pass. When the sieve is done the clock stops, and R8 holds
; 0x076B: 1,899 primes.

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

FLAGS   = 0x4001                ; 8,191 flags, 0x4001-0x5FFF
SROW    = 4 * 160 + 2 * 12      ; row 4, column 12: the seconds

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
        LDI HIGH(2 * 160 + 2 * 4)
        PHI RC
        LDI LOW(2 * 160 + 2 * 4)
        PLO RC
        LDI HIGH(T_SIEVE)
        PHI RA
        LDI LOW(T_SIEVE)
        PLO RA
        SEP R4
        .db HIGH(TEXTAT), LOW(TEXTAT)
        LDI HIGH(SROW - 16)
        PHI RC
        LDI LOW(SROW - 16)
        PLO RC
        SEP R4                  ; RA is at T_SECS
        .db HIGH(TEXTAT), LOW(TEXTAT)
        LDI HIGH(INT)           ; R1: the interrupt routine's PC
        PHI R1
        LDI LOW(INT)
        PLO R1
        LDI IRQ_STATUS          ; clear stale bits
        STR R2
        OUT 3
        DEC R2
        LDI 0x07
        STR R2
        OUT 2                   ; the selection moves on to IRQ_LINE,
        DEC R2
        LDI IRQ_ENABLE          ; so select IRQ_ENABLE again
        STR R2
        OUT 3
        DEC R2
        LDI 0x01                ; the vertical blank only
        STR R2
        OUT 2
        DEC R2
        SEX R3                  ; RET takes the byte after it:
        RET                     ; X = 2, P = 3, IE = 1
        .db 0x23
        LDI 0                   ; RB counts the passes
        PLO RB
SV1:    LDI HIGH(FLAGS)         ; every flag 1
        PHI R7
        LDI LOW(FLAGS)
        PLO R7
SV2:    LDI 1
        STR R7
        INC R7
        GHI R7
        XRI 0x60
        BNZ SV2
        LDI HIGH(FLAGS)         ; then the scan
        PHI R7
        LDI LOW(FLAGS)
        PLO R7
        LDI 0
        PHI R8                  ; R8 counts the primes
        PLO R8
SV3:    LDA R7
        BZ SV6                  ; crossed out
        GLO R7                  ; R9 = 2 x R7 + 0x7FFF, which is
        SHL                     ; 2 x i + 3 for the flag i at R7 - 1
        PLO R9
        GHI R7
        SHLC
        PHI R9
        GLO R9
        ADI 0xFF
        PLO R9
        GHI R9
        ADCI 0x7F
        PHI R9
        GLO R9                  ; RA = R7 - 1 + R9: the flag of
        STR R2                  ; i + the prime
        GLO R7
        ADD
        PLO RA
        GHI R9
        STR R2
        GHI R7
        ADC
        PHI RA
        DEC RA
SV4:    GHI RA                  ; past 0x5FFF?
        SMI 0x60
        BDF SV5
        LDI 0
        STR RA                  ; cross it out
        GLO R9                  ; and step by the prime
        STR R2
        GLO RA
        ADD
        PLO RA
        GHI R9
        STR R2
        GHI RA
        ADC
        PHI RA
        BR SV4
SV5:    INC R8
SV6:    GHI R7
        XRI 0x60
        BNZ SV3
        INC RB                  ; a pass done: show it
        GLO RB
        STR R2
        OUT 4
        DEC R2
        XRI 10
        BNZ SV1
        LDI HIGH(DONE)          ; the routine stops the clock
        PHI R7
        LDI LOW(DONE)
        PLO R7
        LDI 1
        STR R7
SV9:    IDL                     ; and goes on answering the card
        BR SV9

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

        .page                   ; the routine fits one page

; ---- The interrupt routine, entered with X = 2, P = 1, IE = 0 and the
; main program's X and P in T. It saves D and DF on the stack and uses
; only RD besides, which the main program leaves alone. Its RET comes
; just before INT, so R1 is left pointing at INT for the next time.
IR9:    IRX                     ; put DF and D back, then return
        LDXA
        SHL                     ; DF from bit 7
        LDXA
        RET                     ; X and P from T's copy, IE = 1
INT:    DEC R2                  ; leave the byte at M(R2) alone
        SAV                     ; T: the main program's X and P
        DEC R2
        STXD                    ; D
        SHRC                    ; DF into bit 7
        STXD
        LDI IRQ_STATUS          ; acknowledge the blank, or /INT
        STR R2                  ; is still low at RET
        OUT 3
        DEC R2
        LDI 0x01
        STR R2
        OUT 2
        DEC R2
        LDI HIGH(DONE)
        PHI RD
        LDI LOW(DONE)
        PLO RD
        LDA RD                  ; the sieve finished?
        BNZ IR9
        LDN RD                  ; TICKS
        ADI 1
        STR RD
        XRI 60
        BNZ IR9
        STR RD                  ; D is 0: a new second
        LDI HIGH(SECS + 3)
        PHI RD
        LDI LOW(SECS + 3)
        PLO RD
IR1:    LDN RD                  ; INCD's carry, written out: the
        ADI 1                   ; routine runs on R1, and SCRT
        STR RD                  ; works only for code on R3
        XRI 0x3A
        BNZ IR2
        LDI 0x30
        STR RD
        DEC RD
        BR IR1
IR2:    LDI ADDR0               ; ADDR0 = SROW
        STR R2
        OUT 3
        DEC R2
        LDI LOW(SROW)
        STR R2
        OUT 2
        DEC R2
        LDI HIGH(SROW)
        STR R2
        OUT 2
        DEC R2
        LDI 0
        STR R2
        OUT 2
        DEC R2
        LDI VDATA0
        STR R2
        OUT 3
        DEC R2
        LDI HIGH(SECS + 1)
        PHI RD
        LDI LOW(SECS + 1)
        PLO RD
        SEX RD                  ; three digits; T has the main
        OUT 2                   ; program's X, so X can change
        OUT 2
        OUT 2
        SEX R2
        BR IR9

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

DONE:   .db 0                   ; set by the main program at the end
TICKS:  .db 0                   ; frames into this second, 0-59
SECS:   .db " 000"
T_SIEVE:
        .db "SIEVE: TEN PASSES OVER 8,191 FLAGS", 0
T_SECS: .db "SECONDS", 0
