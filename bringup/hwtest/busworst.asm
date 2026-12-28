; busworst: SPEC §3.2's fastest case, back-to-back accesses (Q-28). Every
; read comes as soon as the 1802 can issue it after the write it depends
; on, and is checked:
;   T1  select a register (OUT CTRL), read it (INP DATA) at once: two
;       registers with different values, alternately (512 pairs a round)
;   T2  set ADDR0 (low byte), select VDATA0, read at once: two VRAM bytes,
;       alternately (512 a round)
;   T3  stream VDATA0 with INP, INC (the fastest loop that keeps each
;       byte): 16 reads, 16 times a round
;   T4  16 INP DATA in a row, the last one checked, 16 times a round
;   T5  start a 32 KB fill (OUT BLT_OP), read STATUS at once: BUSY must
;       be set, or else the fill be done already (its last byte checked);
;       4 a round
; The Elf's display, every round (about 0.15 s): left digit the rounds,
; right the errors in that round (F = 15 or more). x0 = ok. The HDMI
; screen keeps each test's errors since the load (hex, 16 bits).
; Uses VRAM 020000-027FFF (the fill) and 030000-03000F; IRQ_LINE and
; STEP1 hold the T1 values. Load by DMA (tools/vdp-dmaload).
DATA = 2
CTRL = 3
SCR  = $0700                   ; R2: scratch for OUT and INP
TOT  = $0800                   ; T1..T5 errors, rounds: 6 x (hi, lo)
BUF  = $0900                   ; T3's reads
        .org 0
        LDI  HIGH(main)
        PHI  R3
        LDI  LOW(main)
        PLO  R3
        SEP  R3                 ; main runs with P = 3 (R0 is the DMA pointer)

main:   LDI  HIGH(wtab)
        PHI  R4
        LDI  LOW(wtab)
        PLO  R4                 ; R4: write a table to the card
        LDI  HIGH(hexw)
        PHI  R5
        LDI  LOW(hexw)
        PLO  R5                 ; R5: a total to the screen in hex
        LDI  HIGH(addt)
        PHI  R6
        LDI  LOW(addt)
        PLO  R6                 ; R6: add RC to a total
        LDI  HIGH(SCR)
        PHI  R2
        LDI  0
        PLO  R2
        SEX  R2
        PLO  R8                 ; R8.0 = rounds (the Elf's left digit)
        PLO  R9                 ; R9.0 = errors this round
        PLO  RC
        PHI  RC                 ; RC = this test's errors
        LDI  HIGH(TOT)
        PHI  RA
        LDI  0
        PLO  RA
        LDI  12
        PLO  RE
zero:   LDI  0
        STR  RA
        INC  RA
        DEC  RE
        GLO  RE
        BNZ  zero
        LDI  HIGH(setup)
        PHI  RF
        LDI  LOW(setup)
        PLO  RF
        SEP  R4                 ; reset the card, the test data
        LDI  HIGH(labels)
        PHI  RF
        LDI  LOW(labels)
        PLO  RF
        SEP  R4                 ; the labels

round:  LDI  HIGH(seed)
        PHI  RF
        LDI  LOW(seed)
        PLO  RF
        SEP  R4                 ; the test data again, every round: a card
                                ; reflashed under a running busworst loses it,
                                ; and every check then compares 00 with 00
        LDI  HIGH(TOT)
        PHI  RA
        LDI  0
        PLO  RA                 ; RA: T1's total (addt moves it on)

; T1: select, read
        PLO  R7                 ; 256 times
t1:     LDI  $0B                ; IRQ_LINE low: A5
        STR  R2
        OUT  CTRL
        INP  DATA
        XRI  $A5
        BZ   t1a
        INC  RC
t1a:    DEC  R2
        LDI  $1B                ; STEP1 low: 3C
        STR  R2
        OUT  CTRL
        INP  DATA
        XRI  $3C
        BZ   t1b
        INC  RC
t1b:    DEC  R2
        DEC  R7
        GLO  R7
        BNZ  t1
        SEP  R6

; T2: ADDR0 low byte, select VDATA0, read
        LDI  HIGH(adr3)
        PHI  RF
        LDI  LOW(adr3)
        PLO  RF
        SEP  R4                 ; ADDR0 = 030000
t2:     LDI  $10
        STR  R2
        OUT  CTRL
        DEC  R2
        LDI  $00
        STR  R2
        OUT  DATA
        DEC  R2
        LDI  $15
        STR  R2
        OUT  CTRL
        INP  DATA               ; VRAM 030000: 11
        XRI  $11
        BZ   t2a
        INC  RC
t2a:    DEC  R2
        LDI  $10
        STR  R2
        OUT  CTRL
        DEC  R2
        LDI  $01
        STR  R2
        OUT  DATA
        DEC  R2
        LDI  $15
        STR  R2
        OUT  CTRL
        INP  DATA               ; VRAM 030001: EE
        XRI  $EE
        BZ   t2b
        INC  RC
t2b:    DEC  R2
        DEC  R7
        GLO  R7
        BNZ  t2
        SEP  R6

; T3: stream with INP, INC
        LDI  16
        PLO  R7
t3:     LDI  HIGH(adr3)
        PHI  RF
        LDI  LOW(adr3)
        PLO  RF
        SEP  R4                 ; ADDR0 = 030000
        LDI  $15
        STR  R2
        OUT  CTRL
        DEC  R2
        LDI  HIGH(BUF)
        PHI  RF
        LDI  0
        PLO  RF
        SEX  RF
        INP  DATA
        INC  RF
        INP  DATA
        INC  RF
        INP  DATA
        INC  RF
        INP  DATA
        INC  RF
        INP  DATA
        INC  RF
        INP  DATA
        INC  RF
        INP  DATA
        INC  RF
        INP  DATA
        INC  RF
        INP  DATA
        INC  RF
        INP  DATA
        INC  RF
        INP  DATA
        INC  RF
        INP  DATA
        INC  RF
        INP  DATA
        INC  RF
        INP  DATA
        INC  RF
        INP  DATA
        INC  RF
        INP  DATA
        LDI  0
        PLO  RF                 ; compare BUF with pat
        LDI  HIGH(pat)
        PHI  RD
        LDI  LOW(pat)
        PLO  RD
        SEX  RD
t3c:    LDN  RF
        XOR
        BZ   t3d
        INC  RC
t3d:    INC  RD
        INC  RF
        GLO  RF
        XRI  16
        BNZ  t3c
        SEX  R2
        DEC  R7
        GLO  R7
        BNZ  t3
        SEP  R6

        LBR  t4go               ; (not into the gap .page leaves: it loads as 00, IDL)
        .page
; T4: 16 INP DATA in a row, the last one checked
t4go:   LDI  16
        PLO  R7
t4:     LDI  HIGH(adr3)
        PHI  RF
        LDI  LOW(adr3)
        PLO  RF
        SEP  R4                 ; ADDR0 = 030000
        LDI  $15
        STR  R2
        OUT  CTRL
        DEC  R2
        INP  DATA
        INP  DATA
        INP  DATA
        INP  DATA
        INP  DATA
        INP  DATA
        INP  DATA
        INP  DATA
        INP  DATA
        INP  DATA
        INP  DATA
        INP  DATA
        INP  DATA
        INP  DATA
        INP  DATA
        INP  DATA               ; VRAM 03000F: A5
        XRI  $A5
        BZ   t4a
        INC  RC
t4a:    DEC  R7
        GLO  R7
        BNZ  t4
        SEP  R6

; T5: STATUS right after BLT_OP: BUSY set, or the fill already done (the
; spec sets no speed, so a clear BUSY is right only if VRAM shows it)
        LDI  4
        PLO  R7
t5:     LDI  HIGH(bval)
        PHI  RF
        LDI  LOW(bval)
        PLO  RF
        LDN  RF
        XRI  $FF
        STR  RF                 ; this fill's value: 00, FF, 00, ...
        LDI  HIGH(blt)
        PHI  RF
        LDI  LOW(blt)
        PLO  RF
        SEX  RF
        OUT  CTRL               ; select BLT_SRC
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA
        OUT  DATA               ; BLT_OP: the fill starts
        INP  CTRL               ; (into the spare byte after blt)
        SEX  R2
        ANI  $40
        BNZ  t5w                ; busy: fine
        LDI  HIGH(adr4)
        PHI  RF
        LDI  LOW(adr4)
        PLO  RF
        SEP  R4                 ; ADDR0 = 027FFF, the fill's last byte
        LDI  $15
        STR  R2
        OUT  CTRL
        INP  DATA
        DEC  R2
        STR  R2
        LDI  HIGH(bval)
        PHI  RF
        LDI  LOW(bval)
        PLO  RF
        LDN  RF
        XOR
        BZ   t5w
        INC  RC                 ; not busy, and not filled
t5w:    INP  CTRL               ; wait for it to finish
        ANI  $40
        BNZ  t5w
        DEC  R7
        GLO  R7
        BNZ  t5
        SEP  R6

; the round's end: rounds + 1, the Elf's display, the screen
        LDI  LOW(TOT+11)
        PLO  RA
        LDN  RA
        ADI  1
        STR  RA
        DEC  RA
        LDN  RA
        ADCI 0
        STR  RA
        INC  R8
        GLO  R8
        SHL
        SHL
        SHL
        SHL
        STR  R2                 ; left digit: rounds
        GLO  R9
        SMI  16
        BNF  few
        LDI  15
        PLO  R9
few:    GLO  R9
        OR
        STR  R2
        OUT  4
        DEC  R2
        LDI  0
        PLO  R9
        LDI  LOW(TOT+10)
        PLO  RA
        LDI  HIGH(5 * 160 + 52)
        PHI  RB
        LDI  LOW(5 * 160 + 52)
        PLO  RB                 ; row 5, column 26
        SEP  R5
        LDI  LOW(TOT)
        PLO  RA
        LDI  5
        PLO  R7                 ; rows 6-10
rows:   GLO  RB
        ADI  160
        PLO  RB
        GHI  RB
        ADCI 0
        PHI  RB
        SEP  R5
        DEC  R7
        GLO  R7
        BNZ  rows
        LBR  round

; addt (SEP R6): the total at RA += RC, RA to the next total, RC = 0, and
; RC into this round's errors (R9.0, held at FF)
        .page
aret:   SEP  R3
addt:   INC  RA
        SEX  RA
        GLO  RC
        ADD
        STXD
        GHI  RC
        ADC
        STR  RA
        INC  RA
        INC  RA
        SEX  R2
        GLO  RC
        STR  R2
        GLO  R9
        ADD
        BNF  add1
        LDI  $FF
add1:   PLO  R9
        GHI  RC
        BZ   add2
        LDI  $FF
        PLO  R9
add2:   LDI  0
        PLO  RC
        PHI  RC
        BR   aret

; wtab (SEP R4): write the table at RF to the card: entries of a count n,
; a register, then n data bytes; a count of 0 ends it
wret:   SEX  R2
        SEP  R3
wtab:   LDN  RF
        BZ   wret
        PLO  RE
        INC  RF
        SEX  RF
        OUT  CTRL
wt1:    OUT  DATA
        DEC  RE
        GLO  RE
        BNZ  wt1
        BR   wtab

; hexw (SEP R5): the 16-bit total at RA (high byte first) as four hex
; digits on the text screen at RB; RA moves on by 2
hret:   SEP  R3
hexw:   SEX  R2
        LDI  $10
        STR  R2
        OUT  CTRL
        DEC  R2
        GLO  RB
        STR  R2
        OUT  DATA
        DEC  R2
        GHI  RB
        STR  R2
        OUT  DATA
        DEC  R2
        LDI  0
        STR  R2
        OUT  DATA
        DEC  R2
        LDI  $15
        STR  R2
        OUT  CTRL
        DEC  R2
        LDI  2
        PHI  RE
hb:     LDA  RA
        PLO  RE
        SHR
        SHR
        SHR
        SHR
        SMI  10
        BDF  hb1
        ADI  10 + $30
        BR   hb2
hb1:    ADI  $41
hb2:    STR  R2
        OUT  DATA
        DEC  R2
        LDI  $47
        STR  R2
        OUT  DATA
        DEC  R2
        GLO  RE
        ANI  $0F
        SMI  10
        BDF  hb3
        ADI  10 + $30
        BR   hb4
hb3:    ADI  $41
hb4:    STR  R2
        OUT  DATA
        DEC  R2
        LDI  $47
        STR  R2
        OUT  DATA
        DEC  R2
        GHI  RE
        SMI  1
        PHI  RE
        BNZ  hb
        BR   hret

; tables
adr3:   .db 3, $10, $00, $00, $03, 0       ; ADDR0 = 030000
blt:    .db $60                                ; BLT_SRC (unused by a fill)
        .db $00, $00, $00
        .db $00, $00, $02                    ; BLT_DST 020000
        .db $00, $01                          ; BLT_W 256
        .db $80, $00                          ; BLT_H 128
        .db $00, $00                          ; BLT_SSTRIDE
        .db $00, $01                          ; BLT_DSTRIDE 256
bval:   .db $FF                                ; BLT_VALUE (T5 flips it first)
        .db $00                                ; BLT_OP: fill
        .db $00                                ; (INP CTRL lands here)
adr4:   .db 3, $10, $FF, $7F, $02, 0       ; ADDR0 = 027FFF
setup:  .db 1, $08, $80                       ; CTRL.RESET: the defaults
seed:   .db 3, $10, $00, $00, $03           ; ADDR0 = 030000
        .db 16, $15
pat:    .db $11, $EE, $22, $DD, $33, $CC, $44, $BB
        .db $55, $AA, $66, $99, $77, $88, $5A, $A5
        .db 1, $0B, $A5                       ; IRQ_LINE low
        .db 1, $1B, $3C                       ; STEP1 low
        .db 0
labels:
        .db 3, $10, $44, $01, $00
        .db 142, $15, $62, $47, $75, $47, $73, $47, $77, $47, $6F, $47, $72, $47, $73, $47, $74, $47
        .db $3A, $47, $20, $47, $62, $47, $61, $47, $63, $47, $6B, $47, $2D, $47, $74, $47
        .db $6F, $47, $2D, $47, $62, $47, $61, $47, $63, $47, $6B, $47, $20, $47, $4F, $47
        .db $55, $47, $54, $47, $2F, $47, $49, $47, $4E, $47, $50, $47, $20, $47, $61, $47
        .db $74, $47, $20, $47, $74, $47, $68, $47, $65, $47, $20, $47, $31, $47, $38, $47
        .db $30, $47, $32, $47, $27, $47, $73, $47, $20, $47, $66, $47, $75, $47, $6C, $47
        .db $6C, $47, $20, $47, $72, $47, $61, $47, $74, $47, $65, $47, $20, $47, $28, $47
        .db $53, $47, $50, $47, $45, $47, $43, $47, $20, $47, $33, $47, $2E, $47, $32, $47
        .db $2C, $47, $20, $47, $51, $47, $2D, $47, $32, $47, $38, $47, $29, $47
        .db 3, $10, $E4, $01, $00
        .db 146, $15, $65, $47, $72, $47, $72, $47, $6F, $47, $72, $47, $73, $47, $20, $47, $73, $47
        .db $69, $47, $6E, $47, $63, $47, $65, $47, $20, $47, $6C, $47, $6F, $47, $61, $47
        .db $64, $47, $2C, $47, $20, $47, $68, $47, $65, $47, $78, $47, $3B, $47, $20, $47
        .db $74, $47, $68, $47, $65, $47, $20, $47, $45, $47, $6C, $47, $66, $47, $3A, $47
        .db $20, $47, $6C, $47, $65, $47, $66, $47, $74, $47, $20, $47, $3D, $47, $20, $47
        .db $72, $47, $6F, $47, $75, $47, $6E, $47, $64, $47, $73, $47, $2C, $47, $20, $47
        .db $72, $47, $69, $47, $67, $47, $68, $47, $74, $47, $20, $47, $3D, $47, $20, $47
        .db $65, $47, $72, $47, $72, $47, $6F, $47, $72, $47, $73, $47, $20, $47, $74, $47
        .db $68, $47, $69, $47, $73, $47, $20, $47, $72, $47, $6F, $47, $75, $47, $6E, $47
        .db $64, $47
        .db 3, $10, $24, $03, $00
        .db 12, $15, $72, $47, $6F, $47, $75, $47, $6E, $47, $64, $47, $73, $47
        .db 3, $10, $C4, $03, $00
        .db 30, $15, $54, $47, $31, $47, $20, $47, $73, $47, $65, $47, $6C, $47, $65, $47, $63, $47
        .db $74, $47, $2C, $47, $20, $47, $72, $47, $65, $47, $61, $47, $64, $47
        .db 3, $10, $64, $04, $00
        .db 32, $15, $54, $47, $32, $47, $20, $47, $61, $47, $64, $47, $64, $47, $72, $47, $65, $47
        .db $73, $47, $73, $47, $2C, $47, $20, $47, $72, $47, $65, $47, $61, $47, $64, $47
        .db 3, $10, $04, $05, $00
        .db 34, $15, $54, $47, $33, $47, $20, $47, $73, $47, $74, $47, $72, $47, $65, $47, $61, $47
        .db $6D, $47, $20, $47, $49, $47, $4E, $47, $50, $47, $2C, $47, $49, $47, $4E, $47
        .db $43, $47
        .db 3, $10, $A4, $05, $00
        .db 38, $15, $54, $47, $34, $47, $20, $47, $49, $47, $4E, $47, $50, $47, $20, $47, $78, $47
        .db $31, $47, $36, $47, $20, $47, $69, $47, $6E, $47, $20, $47, $61, $47, $20, $47
        .db $72, $47, $6F, $47, $77, $47
        .db 3, $10, $44, $06, $00
        .db 40, $15, $54, $47, $35, $47, $20, $47, $42, $47, $55, $47, $53, $47, $59, $47, $20, $47
        .db $61, $47, $66, $47, $74, $47, $65, $47, $72, $47, $20, $47, $42, $47, $4C, $47
        .db $54, $47, $5F, $47, $4F, $47, $50, $47
        .db 0
