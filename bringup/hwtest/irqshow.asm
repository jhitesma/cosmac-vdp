; Hardware test: conformance/irq.asm with its result on the Elf's hex display.
; The vertical-blank interrupt counts frames in R7 (/INT, JP1 on); the main
; program counts the same frames by polling /FLAG on EF2. After 4 frames the
; display shows both: interrupts in the high digit, polls in the low (44 = ok).

DATA = 2
CTRL = 3

        .org 0
        LDI  HIGH(isr)
        PHI  R1
        LDI  LOW(isr)
        PLO  R1                 ; R1 = interrupt routine
        LDI  $0F
        PHI  R2
        LDI  $F0
        PLO  R2                 ; R2 = stack at 0FF0, down
        LDI  0
        PLO  R7
        PLO  R8
        SEX  R2
        ; clear anything latched so far, then IRQ_ENABLE = vertical blank
        LDI  $0A
        STR  R2
        OUT  CTRL               ; select IRQ_STATUS (OUT advances R2)
        DEC  R2
        LDI  $07
        STR  R2
        OUT  DATA               ; write 1s to clear
        DEC  R2
        LDI  $09
        STR  R2
        OUT  CTRL               ; select IRQ_ENABLE
        DEC  R2
        LDI  $01
        STR  R2
        OUT  DATA
        DEC  R2
wait:   BN2  wait               ; until /FLAG: vertical blank
        INC  R8
blank:  B2   blank              ; until vertical blank ends
        GLO  R8
        XRI  4
        BNZ  wait
        LDI  $0E
        PHI  RF
        LDI  $00
        PLO  RF
        GLO  R7
        STR  RF
        INC  RF
        GLO  R8
        STR  RF
        ; IRQ_ENABLE = 0, then idle
        LDI  $09
        STR  R2
        OUT  CTRL
        DEC  R2
        LDI  0
        STR  R2
        OUT  DATA
        DEC  R2
        GLO  R7                 ; show both counts on the Elf's display:
        SHL                     ; interrupts in the high digit, /FLAG polls
        SHL                     ; in the low one (44 = both 4, as expected)
        SHL
        SHL
        STR  R2
        GLO  R8
        OR
        STR  R2
        OUT  4
        DEC  R2
stop:   IDL
        BR   stop

exit:   LDXA                    ; restore D
        RET                     ; restore X, P; IE = 1
isr:    DEC  R2
        SAV                     ; T (the interrupted X, P)
        DEC  R2
        STR  R2                 ; D
        DEC  R2
        LDI  $0A
        STR  R2
        OUT  CTRL               ; select IRQ_STATUS
        DEC  R2
        LDI  $01
        STR  R2
        OUT  DATA               ; clear the vertical-blank bit: /INT released
        INC  R7
        BR   exit
