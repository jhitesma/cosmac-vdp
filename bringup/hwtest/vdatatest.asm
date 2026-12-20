; VDATA0 stream test: write 00..FF to VRAM 030000, stream it back with
; INP DATA (one read per 8 instructions, like out2.asm's title zoom) and count
; bytes that differ. The Elf's display, every 16 passes (about 0.4 s): the
; left digit counts up (the test is running), the right one is the number of
; bytes wrong in those 16 passes (F = 15 or more). x0 = ok.
DATA = 2
CTRL = 3
        .org 0
        LDI  $02
        PHI  R2
        LDI  $00
        PLO  R2                 ; R2 = 0200, scratch
        SEX  R2
        LDI  0
        PLO  R9                 ; R9.0 = errors in this block of 16 passes
        PHI  R9
        PLO  R8                 ; R8.0 = passes
again:
        LDI  $10                ; select ADDR0
        STR  R2
        OUT  CTRL
        DEC  R2
        LDI  $00
        STR  R2
        OUT  DATA
        DEC  R2
        LDI  $00
        STR  R2
        OUT  DATA
        DEC  R2
        LDI  $03
        STR  R2
        OUT  DATA
        DEC  R2
        LDI  $01
        STR  R2
        OUT  DATA
        DEC  R2
        LDI  $00
        STR  R2
        OUT  DATA
        DEC  R2
        LDI  HIGH(table)        ; 256 bytes 00..FF into VRAM
        PHI  RF
        LDI  0
        PLO  RF
        SEX  RF
wr:     OUT  DATA
        GLO  RF
        BNZ  wr
        SEX  R2
        LDI  $10                ; select ADDR0
        STR  R2
        OUT  CTRL
        DEC  R2
        LDI  $00
        STR  R2
        OUT  DATA
        DEC  R2
        LDI  $00
        STR  R2
        OUT  DATA
        DEC  R2
        LDI  $03
        STR  R2
        OUT  DATA
        DEC  R2
        LDI  $01
        STR  R2
        OUT  DATA
        DEC  R2
        LDI  $00
        STR  R2
        OUT  DATA
        DEC  R2
        LDI  0
        PLO  RC                 ; RC.0 = the byte expected
rd:     INP  DATA               ; M(R2) = D = the next byte
        GLO  RC
        XOR
        BZ   good
        GLO  R9
        XRI  $FF
        BZ   good               ; stays at FF
        INC  R9
good:   INC  RC
        GLO  RC
        BNZ  rd
        INC  R8
        GLO  R8
        ANI  $0F
        BNZ  again              ; not the end of a block
        GLO  R9
        SMI  $10
        BNF  few                ; under 16
        LDI  $0F
        PLO  R9
few:    GLO  R8
        ANI  $F0
        STR  R2
        GLO  R9
        OR                      ; passes / 16 in the left digit, errors right
        STR  R2
        OUT  4
        DEC  R2
        LDI  0
        PLO  R9
        BR   again

        .org $100
table:
        .db $00,$01,$02,$03,$04,$05,$06,$07,$08,$09,$0A,$0B,$0C,$0D,$0E,$0F
        .db $10,$11,$12,$13,$14,$15,$16,$17,$18,$19,$1A,$1B,$1C,$1D,$1E,$1F
        .db $20,$21,$22,$23,$24,$25,$26,$27,$28,$29,$2A,$2B,$2C,$2D,$2E,$2F
        .db $30,$31,$32,$33,$34,$35,$36,$37,$38,$39,$3A,$3B,$3C,$3D,$3E,$3F
        .db $40,$41,$42,$43,$44,$45,$46,$47,$48,$49,$4A,$4B,$4C,$4D,$4E,$4F
        .db $50,$51,$52,$53,$54,$55,$56,$57,$58,$59,$5A,$5B,$5C,$5D,$5E,$5F
        .db $60,$61,$62,$63,$64,$65,$66,$67,$68,$69,$6A,$6B,$6C,$6D,$6E,$6F
        .db $70,$71,$72,$73,$74,$75,$76,$77,$78,$79,$7A,$7B,$7C,$7D,$7E,$7F
        .db $80,$81,$82,$83,$84,$85,$86,$87,$88,$89,$8A,$8B,$8C,$8D,$8E,$8F
        .db $90,$91,$92,$93,$94,$95,$96,$97,$98,$99,$9A,$9B,$9C,$9D,$9E,$9F
        .db $A0,$A1,$A2,$A3,$A4,$A5,$A6,$A7,$A8,$A9,$AA,$AB,$AC,$AD,$AE,$AF
        .db $B0,$B1,$B2,$B3,$B4,$B5,$B6,$B7,$B8,$B9,$BA,$BB,$BC,$BD,$BE,$BF
        .db $C0,$C1,$C2,$C3,$C4,$C5,$C6,$C7,$C8,$C9,$CA,$CB,$CC,$CD,$CE,$CF
        .db $D0,$D1,$D2,$D3,$D4,$D5,$D6,$D7,$D8,$D9,$DA,$DB,$DC,$DD,$DE,$DF
        .db $E0,$E1,$E2,$E3,$E4,$E5,$E6,$E7,$E8,$E9,$EA,$EB,$EC,$ED,$EE,$EF
        .db $F0,$F1,$F2,$F3,$F4,$F5,$F6,$F7,$F8,$F9,$FA,$FB,$FC,$FD,$FE,$FF
