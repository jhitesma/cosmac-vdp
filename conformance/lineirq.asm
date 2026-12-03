; Conformance: the line interrupt (SPEC.md §4.5). IRQ_LINE 100, only the line
; match enabled. The routine reads STATUS (LINE and IRQ set, not VBLANK) and
; IRQ_STATUS, then clears only bit 1: the vertical-blank bit, latched though not
; enabled, stays set from the second frame on. Three frames, then the count.
; frames: 5
; expect 0E00: 30 02 30 03 30 03    STATUS and IRQ_STATUS at each of 3 line interrupts
; expect 0E06: 03                   interrupts counted

DATA = 2
CTRL = 3

        .org 0
        LDI  HIGH(isr)
        PHI  R1
        LDI  LOW(isr)
        PLO  R1
        LDI  $0F
        PHI  R2
        LDI  $F0
        PLO  R2                 ; stack at 0FF0
        LDI  $0E
        PHI  RF
        LDI  $00
        PLO  RF                 ; RF -> results (the routine stores)
        LDI  0
        PLO  R7
        PLO  R8
        SEX  R2
        LDI  $0A                ; IRQ_STATUS = clear all (bit 1 latched at power-on:
        STR  R2                 ; IRQ_LINE was 0), IRQ_LINE = 100 (0A-0C in a row),
        OUT  CTRL               ; and only then IRQ_ENABLE, or the stale bit fires
        DEC  R2
        LDI  $07
        STR  R2
        OUT  DATA
        DEC  R2
        LDI  100
        STR  R2
        OUT  DATA
        DEC  R2
        LDI  0
        STR  R2
        OUT  DATA
        DEC  R2
        LDI  $09
        STR  R2
        OUT  CTRL
        DEC  R2
        LDI  $02                ; IRQ_ENABLE = line match
        STR  R2
        OUT  DATA
        DEC  R2
wait:   BN2  wait               ; count vertical blanks by /FLAG
        INC  R8
blank:  B2   blank
        GLO  R8
        XRI  3
        BNZ  wait
        LDI  $09                ; IRQ_ENABLE = 0
        STR  R2
        OUT  CTRL
        DEC  R2
        LDI  0
        STR  R2
        OUT  DATA
        DEC  R2
        GLO  R7
        STR  RF                 ; the count after the routine's results
stop:   IDL
        BR   stop

exit:   LDXA
        RET
isr:    DEC  R2
        SAV
        DEC  R2
        STR  R2                 ; save D
        DEC  R2                 ; scratch byte at M(R2)
        INP  CTRL               ; STATUS
        STR  RF
        INC  RF
        LDI  $0A
        STR  R2
        OUT  CTRL               ; select IRQ_STATUS
        DEC  R2
        INP  DATA               ; IRQ_STATUS
        STR  RF
        INC  RF
        LDI  $0A
        STR  R2
        OUT  CTRL
        DEC  R2
        LDI  $02
        STR  R2
        OUT  DATA               ; clear bit 1 only
        INC  R7
        BR   exit
