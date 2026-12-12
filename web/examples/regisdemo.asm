; Demo: ReGIS graphics on Q at 4800 baud, for the card's Q terminal (no card
; on the bus needed; the TXS0108E breakout carries Q). The Elf draws a VT340
; style picture: a title, concentric circles computed on the 1802 (radius in
; decimal, as ReGIS wants), a filled triangle, a curve, a row of flowers
; from one macrograph, then leaves ReGIS and prints text over the picture.
; Every few seconds it does it all again. firmware/src/regis.c, SPEC §3.5.
;
; Serial: 8N1, LSB first, inverted on Q (Q on = start and 0 bits). The card
; finds the speed by itself. One bit is 14 + 3N instructions of 16 clocks:
; at 1.79 MHz, N = 3 is 23 instructions, 205.6 us, 4863 baud (+1.3 %);
; N = 11 is 2380 baud (-0.8 %); N = 26 is 1216 baud (+1.3 %).

N  = 3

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
again:  LDI  HIGH(part1)        ; ESC P 1 p, the title
        PHI  R6
        LDI  LOW(part1)
        PLO  R6
        BR   s1
s1s:    SEP  R5
s1:     LDA  R6
        BNZ  s1s
        LDI  180                ; R7.0: the radius, 180 down to 20
        PLO  R7
        LDI  1                  ; R7.1: the colour, 1-6
        PHI  R7
circle: LDI  87                ; 'W': W(I c)P[600,280]C[+r]
        SEP  R5
        LDI  40
        SEP  R5
        LDI  73
        SEP  R5
        GHI  R7
        ADI  48
        SEP  R5
        LDI  HIGH(ring)
        PHI  R6
        LDI  LOW(ring)
        PLO  R6
        BR   s2
s2s:    SEP  R5
s2:     LDA  R6
        BNZ  s2s
        GLO  R7                 ; the radius in decimal: hundreds, if any
        PLO  R8
        LDI  0
        PHI  R8                 ; R8.1: 1 once a digit has been sent
        LDI  48
        PLO  R9
hund:   GLO  R8
        SMI  100
        BNF  hdone
        PLO  R8
        INC  R9
        BR   hund
hdone:  GLO  R9
        XRI  48
        BZ   tens0
        GLO  R9
        SEP  R5
        LDI  1
        PHI  R8
tens0:  LDI  48
        PLO  R9
tens:   GLO  R8
        SMI  10
        BNF  tdone
        PLO  R8
        INC  R9
        BR   tens
tdone:  GHI  R8                 ; a tens digit unless it is a leading zero
        BNZ  tsend
        GLO  R9
        XRI  48
        BZ   ones
tsend:  GLO  R9
        SEP  R5
ones:   GLO  R8
        ADI  48
        SEP  R5
        LDI  93
        SEP  R5
        GHI  R7                 ; next colour, 1-6
        ADI  1
        PHI  R7
        SMI  7
        BNZ  cnext
        LDI  1
        PHI  R7
cnext:  GLO  R7                 ; next radius
        SMI  20
        PLO  R7
        BNZ  circle
        LDI  HIGH(part2)        ; the rest of the picture, ESC \, then text
        PHI  R6
        LDI  LOW(part2)
        PLO  R6
        BR   s3
s3s:    SEP  R5
s3:     LDA  R6
        BNZ  s3s
        LDI  0                  ; about 4 s (two passes of 2 s), then again
        PHI  R4
        PLO  R4
        LDI  2
        PLO  RC
pause:  DEC  R4
        GLO  R4
        BNZ  pause
        GHI  R4
        BNZ  pause
        DEC  RC
        GLO  RC
        BNZ  pause
        BR   again

        .page
; putc: send D on Q. Uses RD (delay), RE (shift), RF (bit count). All
; instructions here take 2 machine cycles; every bit is 14 + 3N of them.
pret:   SEP  R0
putc:   PLO  RE
        LDI  8
        PLO  RF
        SEQ                     ; start bit
        GLO  RF                 ; 7 pads: start bit = 14 + 3N too
        GLO  RF
        GLO  RF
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
next:   GLO  RF                 ; 3 pads
        GLO  RF
        GLO  RF
        DEC  RF
        GLO  RF
        BNZ  bit
        LDI  N
        PLO  RD
wait2:  DEC  RD
        GLO  RD
        BNZ  wait2
        GLO  RF                 ; 4 pads: last data bit = 14 + 3N too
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

part1:  .db  27, "c", 13, 27, "P1p", "S(E)W(I7)P[0,0]V[799,0][799,479][0,479][0,0]"
        .db  "W(I6)P[30,24]T(S2)'COSMAC ELF II'"
        .db  "W(I7)P[30,70]T(S1)'ReGIS AT 4800 BAUD, DRAWN BY AN 1802'P[600,280]", 0
ring:   .db  ")P[600,280]C[+", 0
part2:  .db  "W(I2)P[60,330]F(V[+160,-150][+160,+150])"
        .db  "W(I5)P[40,250]C(S)[][+60,-50][+60,+50][+60,-50][+60,+50][](E)"
        .db  "@:F W(I(Y))F(C[+14])W(I3)C[+14]@;"
        .db  "P[70,420]@FP[+90]@FP[+90]@FP[+90]@FP[+90]@FP[+90]@FP[+90]@FP[+90]@F"
        .db  27, 92, "TEXT OVER THE PICTURE, AS ON A VT340", 13, 10, 0
scratch: .db 0
