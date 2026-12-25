; id.asm (chapter 12): read the card's first eight registers.
; ID ("CVDP"), VERSION, VRAM_SIZE, CAPS and PORT land in IDBUF, and
; the hex display shows VERSION: 02 for version 0.2.

ID      = 0x00                  ; four bytes: "CVDP"
VERSION = 0x04                  ; major x 16 + minor
VRAM_SIZE = 0x05                ; in 64 KB units
CAPS    = 0x06                  ; what this card can do
PORT    = 0x07                  ; its data port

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

MAIN:   LDI ID
        STR R2
        OUT 3                   ; select register 0x00
        DEC R2
        LDI HIGH(IDBUF)
        PHI RA
        LDI LOW(IDBUF)
        PLO RA
        LDI 8
        PLO RB
        SEX RA                  ; INP stores at M(R(X)): here IDBUF
ID1:    INP 2                   ; the selected register; the card moves on
        INC RA
        DEC RB
        GLO RB
        BNZ ID1
        SEX R2
        LDI HIGH(IDBUF + VERSION)
        PHI RA
        LDI LOW(IDBUF + VERSION)
        PLO RA
        SEX RA
        OUT 4                   ; VERSION to the hex display
        SEX R2
        IDL

IDBUF:  .db 0, 0, 0, 0, 0, 0, 0, 0
