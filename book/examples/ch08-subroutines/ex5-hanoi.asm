; ex5-hanoi.asm (chapter 8, exercise 5): the Tower of Hanoi, recursively.
; Four disks go from peg 1 to peg 3. Each move shows on the display
; for half a second as two digits, from peg and to peg (13 is a disk
; from 1 to 3); at the end the display shows the count of moves, 0F.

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

MAIN:   LDI 0                   ; R9 counts the moves
        PHI R9
        PLO R9
        PHI R7
        LDI 4                   ; R7.0 = disks
        PLO R7
        LDI 1                   ; R8.1 = from, R8.0 = to
        PHI R8
        LDI 3
        PLO R8
        SEP R4
        .db HIGH(HANOI), LOW(HANOI)
        GLO R9
        STR R2
        OUT 4
        DEC R2
        IDL

; HANOI: move R7.0 disks from peg R8.1 to peg R8.0 (pegs 1-3), showing
; each move. R7 and R8 come back unchanged; R9 counts. Uses RE, RF.
HANOI:  GLO R7
        BZ HN9                  ; no disks: nothing to move
        DEC R7                  ; n - 1 disks for each half
        GHI R8
        STXD
        GLO R8
        STXD
        GHI R8                  ; the spare peg is 6 - from - to
        STR R2
        GLO R8
        ADD
        SDI 6
        PLO R8                  ; first n - 1 disks, from to spare
        SEP R4
        .db HIGH(HANOI), LOW(HANOI)
        IRX
        LDXA
        PLO R8
        LDX
        PHI R8
        GHI R8                  ; the move: from in the high digit
        SHL
        SHL
        SHL
        SHL
        STR R2
        GLO R8
        OR
        STR R2
        OUT 4
        DEC R2
        INC R9
        LDI 50
        SEP R4
        .db HIGH(DELAY), LOW(DELAY)
        GHI R8
        STXD
        GLO R8
        STXD
        GHI R8
        STR R2
        GLO R8
        ADD
        SDI 6
        PHI R8                  ; then n - 1 disks, spare to to
        SEP R4
        .db HIGH(HANOI), LOW(HANOI)
        IRX
        LDXA
        PLO R8
        LDX
        PHI R8
        INC R7
HN9:    SEP R5

; DELAY: wait D hundredths of a second (D = 0 waits 256). Each one is
; 1,120 instruction times, 10.01 ms at 1.79 MHz. Uses RE, RF.
DELAY:  PLO RF
DL1:    LDI 0                   ; 256 turns of 3
        PLO RE
DL2:    DEC RE
        GLO RE
        BNZ DL2
        LDI 115                 ; 115 more
        PLO RE
DL3:    DEC RE
        GLO RE
        BNZ DL3
        DEC RF
        GLO RF
        BNZ DL1
        SEP R5
