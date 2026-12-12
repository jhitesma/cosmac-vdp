; Demo: Tektronix 4014 graphics on Q, for the card's Q terminal (no card
; on the bus needed; the TXS0108E breakout carries Q). The Elf draws a
; curve-stitched star, four quadrants of 21 straight lines, and two lines
; of text, then does it again every few seconds. The card shows it in
; phosphor green (firmware/src/tek.c, SPEC §3.5). The same bytes drive
; xterm -tn tek4014 through any serial adapter on Q.
;
; Serial: as qterm.asm, 8N1 inverted on Q, 1200 baud at 1.79 MHz.
; A line is 9 bytes (GS, then the 4014's HiY LoY HiX LoX for each end),
; 75 ms at 1200 baud: the star takes about 6 s.

N  = 27                         ; putc's bit time: 12 + 3N instructions
CX = 512                        ; the star's centre, Tek units (1024 x 780)
CY = 390
S  = 16                         ; step between lines
NL = 20                         ; steps per quadrant: arms 320 units long

        .org 0
        LDI  HIGH(putc)         ; R5: putc, entered by SEP R5, back by SEP R0
        PHI  R5
        LDI  LOW(putc)
        PLO  R5
        LDI  HIGH(scratch)      ; R2: X, a byte of scratch
        PHI  R2
        LDI  LOW(scratch)
        PLO  R2
        SEX  R2
again:  LDI  HIGH(title)        ; xterm's Tek mode, clear, the title
        PHI  R6
        LDI  LOW(title)
        PLO  R6
        BR   t1
t1s:    SEP  R5
t1:     LDA  R6
        BNZ  t1s
        LDI  HIGH(quads)        ; RB: the quadrant table
        PHI  RB
        LDI  LOW(quads)
        PLO  RB
        LDI  4
        PLO  R4                 ; quadrants left
quad:   LDI  HIGH(CX)           ; R8: A's x, from the centre out
        PHI  R8
        LDI  LOW(CX)
        PLO  R8
        LDA  RB                 ; RA: B's y, from the arm's end in
        PLO  RA
        LDA  RB
        PHI  RA                 ; RB now at this quadrant's DAX, DBY
        LDI  NL + 1
        PLO  RC                 ; lines left
lineq:  LDI  $1D                ; GS: the next address moves, the one after draws
        SEP  R5
        GHI  R8                 ; A = (R8, CY)
        PHI  R7
        GLO  R8
        PLO  R7
        LDI  HIGH(CY)
        PHI  R9
        LDI  LOW(CY)
        PLO  R9
        LDI  0
        PHI  RC
        BR   emit
ret_a:  LDI  HIGH(CX)           ; B = (CX, RA)
        PHI  R7
        LDI  LOW(CX)
        PLO  R7
        GHI  RA
        PHI  R9
        GLO  RA
        PLO  R9
        LDI  1
        PHI  RC
        BR   emit
ret_b:  SEX  RB                 ; R8 += DAX, RA += DBY (16-bit, from the table)
        GLO  R8
        ADD
        PLO  R8
        INC  RB
        GHI  R8
        ADC
        PHI  R8
        INC  RB
        GLO  RA
        ADD
        PLO  RA
        INC  RB
        GHI  RA
        ADC
        PHI  RA
        DEC  RB
        DEC  RB
        DEC  RB
        SEX  R2
        DEC  RC
        GLO  RC
        BNZ  lineq
        INC  RB                 ; the next quadrant's entry
        INC  RB
        INC  RB
        INC  RB
        DEC  R4
        GLO  R4
        BNZ  quad
        LDI  $1D                ; GS, move to the caption's place, US: text there
        SEP  R5
        LDI  HIGH(40)
        PHI  R7
        LDI  LOW(40)
        PLO  R7
        LDI  HIGH(24)
        PHI  R9
        LDI  LOW(24)
        PLO  R9
        LDI  2
        PHI  RC
        BR   emit
ret_c:  LDI  $1F                ; US: alpha mode, text at the beam
        SEP  R5
        LDI  HIGH(caption)
        PHI  R6
        LDI  LOW(caption)
        PLO  R6
        BR   t2
t2s:    SEP  R5
t2:     LDA  R6
        BNZ  t2s
        LDI  0                  ; about 2 s, then all again
        PHI  R4
        PLO  R4
pause:  DEC  R4
        GLO  R4
        BNZ  pause
        GHI  R4
        BNZ  pause
        BR   again

; emit: send the address (R7, R9) as HiY LoY HiX LoX, then go back to
; ret_a, ret_b or ret_c by RC.1 = 0, 1, 2.
emit:   GHI  R9                 ; HiY: y bits 9-5
        ANI  3
        SHL
        SHL
        SHL
        STR  R2
        GLO  R9
        SHR
        SHR
        SHR
        SHR
        SHR
        OR
        ORI  $20
        SEP  R5
        GLO  R9                 ; LoY: y bits 4-0
        ANI  $1F
        ORI  $60
        SEP  R5
        GHI  R7                 ; HiX
        ANI  3
        SHL
        SHL
        SHL
        STR  R2
        GLO  R7
        SHR
        SHR
        SHR
        SHR
        SHR
        OR
        ORI  $20
        SEP  R5
        GLO  R7                 ; LoX: x bits 4-0, which completes the address
        ANI  $1F
        ORI  $40
        SEP  R5
        GHI  RC
        BZ   ret_a
        SMI  1
        BZ   ret_b
        BR   ret_c

        .page
; putc: send D on Q (as in qterm.asm). Uses RD (delay), RE (shift), RF
; (bit count). All instructions here take 2 machine cycles.
pret:   SEP  R0
putc:   PLO  RE
        LDI  8
        PLO  RF
        SEQ                     ; start bit
        GLO  RF                 ; 5 pads: start bit = 12 + 3N too
        GLO  RF
        GLO  RF
        GLO  RF
        GLO  RF
bit:    LDI  N
        PLO  RD
wait1:  DEC  RD
        GLO  RD
        BNZ  wait1
        GLO  RE
        SHR                     ; DF = next bit, LSB first
        PLO  RE
        BDF  one
        SEQ                     ; 0: Q on
        BR   next
one:    REQ                     ; 1: Q off
        BR   next
next:   GLO  RF                 ; pad
        DEC  RF
        GLO  RF
        BNZ  bit
        LDI  N
        PLO  RD
wait2:  DEC  RD
        GLO  RD
        BNZ  wait2
        GLO  RF                 ; 4 pads: last data bit = 12 + 3N too
        GLO  RF
        GLO  RF
        GLO  RF
        REQ                     ; stop bit
        LDI  N
        PLO  RD
wait3:  DEC  RD                 ; hold it at least one bit
        GLO  RD
        BNZ  wait3
        BR   pret

; quadrants: B's starting y, then A's x step and B's y step (16-bit)
quads:  .db  LOW(CY + S * NL), HIGH(CY + S * NL), LOW(S), HIGH(S), LOW(-S), HIGH(-S)
        .db  LOW(CY + S * NL), HIGH(CY + S * NL), LOW(-S), HIGH(-S), LOW(-S), HIGH(-S)
        .db  LOW(CY - S * NL), HIGH(CY - S * NL), LOW(-S), HIGH(-S), LOW(S), HIGH(S)
        .db  LOW(CY - S * NL), HIGH(CY - S * NL), LOW(S), HIGH(S), LOW(S), HIGH(S)
title:  .db  27, "[?38h", 27, 12, "COSMAC ELF II", 13, 10, "TEKTRONIX 4014 GRAPHICS ON Q", 0
caption: .db "CURVE STITCHING AT 1200 BAUD", 0
scratch: .db 0
