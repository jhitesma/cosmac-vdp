; Directed program for the Emma 02 comparison: the usual 1802 interrupt pattern
; (SAV, STXD-style saves, LDXA, RET), IDL woken by INT, MARK, I/O on several ports,
; EF branches, and a short branch whose address byte is the last byte of a page.
; compare.mjs pulses INT and drives EF and the INP bus from its stimulus.

        .org 0
start:  LDI  HIGH(isr)
        PHI  R1
        LDI  LOW(isr)
        PLO  R1                 ; R1 = interrupt service entry
        LDI  $07
        PHI  R2
        LDI  $F0
        PLO  R2                 ; R2 = stack, 07F0 down
        LDI  HIGH(main)
        PHI  R3
        LDI  LOW(main)
        PLO  R3
        SEP  R3                 ; run main with P = 3, leaving R0 behind

main:   SEX  R2
        LDI  0
        PLO  R7                 ; R7.0 counts interrupts
        PHI  R7
loop:   IDL                     ; wait for INT (IE = 1 after reset)
        GLO  R7
        STR  R2
        OUT  4                  ; show the count; OUT advances R2
        DEC  R2
        INP  5                  ; D and M(R2) <- bus
        ADI  $33
        SHRC
        B1   flag1
        BN2  loop
        SEQ
        LBR  edge               ; through the page-edge branch
flag1:  REQ
        MARK                    ; T <- X,P; M(R2) <- T; X <- P; R2 - 1
        INC  R2
        SEX  R2
        BR   loop

exit:   LDXA                    ; restore D
        RET                     ; restore X,P from the stack; IE <- 1
isr:    DEC  R2
        SAV                     ; T (the interrupted X,P) to the stack
        DEC  R2
        STR  R2                 ; save D
        INC  R7
        GLO  R7
        ANI  3
        BNZ  exit
        GHI  R7
        ADI  1
        PHI  R7
        BR   exit

        .org $01F0
back:   LBR  loop
        .org $01FE
edge:   BR   back               ; opcode at 01FE, address byte at 01FF: stays in page 01
