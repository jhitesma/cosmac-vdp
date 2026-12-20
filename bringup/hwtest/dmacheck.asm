; DMA-load check (SPEC §3.4, Q-19): load build/dmacheck.hex by DMA. It is
; this code plus a pattern in 0100-7FFF, byte = (address low) XOR (address
; high), added by dmacheck.py. The code checks every byte of the pattern and
; shows CC while it checks (about 5 s), then the number that differ on the hex display (00 = the whole load is
; right; stops at FF). Then it shows, a second each, over and over: the
; count, then for the first wrong byte its address high, its address low,
; the byte found and the byte expected. A load one address off shows 01 00
; for the address, then the byte before it.
; First it sends this code's page (0000-00FF) out on OUT 4, about 2 s,
; so the card's bus monitor (console m, tools/console-log.ps1) can be
; compared with the image, and the five values at once after the check.
SCRATCH = $00F0
        .org 0
        LDI  HIGH(SCRATCH)
        PHI  R2
        LDI  LOW(SCRATCH)
        PLO  R2
        SEX  R2
        LDI  $CC                ; CC while it checks (about 5 s)
        STR  R2
        OUT  4
        DEC  R2
        LDI  0                  ; page 0 (this code) out on OUT 4, a byte
        PHI  RA                 ; every ~7 ms, for the card's bus monitor
        PLO  RA                 ; (m) to compare with the image
        SEX  RA
dump:   OUT  4
        LDI  $01
        PHI  RB
dd:     DEC  RB
        GHI  RB
        BNZ  dd
        GLO  RA
        BNZ  dump
        SEX  R2
        LDI  $CC
        STR  R2
        OUT  4
        DEC  R2
        LDI  0
        PLO  R9                 ; R9.0 = bytes wrong (stops at FF)
        PHI  R8
        PLO  R8                 ; R8 = the first wrong byte's address
        PHI  R7                 ; R7.1 = expected there, R7.0 = found
        PLO  R7
        PLO  RA
        LDI  $01
        PHI  RA                 ; RA = 0100
check:  GLO  RA
        STR  R2
        GHI  RA
        XOR                     ; D = the byte expected
        PHI  R6
        LDN  RA
        PLO  R6                 ; R6 = expected, found
        STR  R2
        GHI  R6
        XOR
        BZ   next
        GLO  R9
        BNZ  count              ; not the first
        GHI  RA
        PHI  R8
        GLO  RA
        PLO  R8
        GLO  R6
        PLO  R7
        GHI  R6
        PHI  R7
count:  GLO  R9
        XRI  $FF
        BZ   next               ; already FF
        INC  R9
next:   INC  RA
        GHI  RA
        XRI  $80
        BNZ  check
        GLO  R9                 ; all five at once for the bus monitor
        STR  R2
        OUT  4
        DEC  R2
        GHI  R8
        STR  R2
        OUT  4
        DEC  R2
        GLO  R8
        STR  R2
        OUT  4
        DEC  R2
        GLO  R7
        STR  R2
        OUT  4
        DEC  R2
        GHI  R7
        STR  R2
        OUT  4
        DEC  R2
show:
        GLO  R9                 ; the count
        STR  R2
        OUT  4
        DEC  R2
        LDI  $90
        PHI  RB
d1:     DEC  RB                 ; about 1 s
        GHI  RB
        BNZ  d1
        GHI  R8                 ; the first wrong byte: address high
        STR  R2
        OUT  4
        DEC  R2
        LDI  $90
        PHI  RB
d2:     DEC  RB                 ; about 1 s
        GHI  RB
        BNZ  d2
        GLO  R8                 ; address low
        STR  R2
        OUT  4
        DEC  R2
        LDI  $90
        PHI  RB
d3:     DEC  RB                 ; about 1 s
        GHI  RB
        BNZ  d3
        GLO  R7                 ; found
        STR  R2
        OUT  4
        DEC  R2
        LDI  $90
        PHI  RB
d4:     DEC  RB                 ; about 1 s
        GHI  RB
        BNZ  d4
        GHI  R7                 ; expected
        STR  R2
        OUT  4
        DEC  R2
        LDI  $90
        PHI  RB
d5:     DEC  RB                 ; about 1 s
        GHI  RB
        BNZ  d5
        BR   show
