; Conformance: a CHIP-8 sized screen (SPEC.md §2.1). 64 x 32 at 1 bpp, x8 in a
; 512 x 256 window centred on the screen, black border; PAL_OFFSET 2 makes the
; pixels green (2) and yellow (3). 256 bytes streamed through VDATA0.
; frames: 3

DATA = 2
CTRL = 3

        .org 0
        LDI  HIGH(table)
        PHI  RF
        LDI  LOW(table)
        PLO  RF
        SEX  RF
next:   LDN  RF                 ; entry: count, register, count data bytes; 0 ends
        BZ   done
        PLO  RE
        INC  RF
        OUT  CTRL
more:   OUT  DATA
        DEC  RE
        GLO  RE
        BNZ  more
        BR   next
done:   IDL
        BR   done

table:  .db 1, $40, 0                                       ; L1 off
        ; L0: TYPE 1 bpp bitmap, SCALE x8 x8, BASE 010000, PATTERN, STRIDE, SCROLL 0, PAL_OFFSET 2
        .db 14, $30, $01, $33, 0,0,1, 0,0, 0,0, 0,0, 0,0, 2
        .db 8, $28, 64,0, 112,0, LOW(512),HIGH(512), 0,1   ; WINDOW 64, 112, 512, 256
        .db 1, $0E, 0                                       ; BACKDROP black
        .db 5, $10, 0,0,1, 1,0                              ; ADDR0 = 010000, STEP0 = 1
        .db 128, $15
        .db $FF,$FF,$FF,$FF,$FF,$FF,$FF,$FF,$C0,$00,$00,$00,$00,$00,$00,$03
        .db $A0,$00,$00,$00,$00,$00,$00,$05,$90,$00,$00,$00,$00,$00,$00,$09
        .db $88,$00,$00,$00,$00,$00,$00,$11,$84,$00,$00,$00,$00,$00,$00,$21
        .db $82,$00,$00,$00,$00,$00,$00,$41,$81,$00,$00,$00,$00,$00,$00,$81
        .db $80,$80,$00,$00,$00,$00,$01,$01,$80,$40,$00,$00,$00,$00,$02,$01
        .db $80,$20,$00,$00,$00,$00,$04,$01,$80,$10,$00,$00,$03,$1F,$BF,$7F
        .db $80,$08,$00,$00,$03,$1F,$BF,$7F,$80,$04,$00,$00,$0F,$19,$B3,$07
        .db $80,$02,$00,$00,$0F,$19,$F3,$07,$80,$01,$00,$00,$03,$1F,$B3,$7F
        .db 128, $15
        .db $80,$00,$80,$00,$03,$1F,$B3,$7F,$80,$00,$40,$00,$03,$1B,$B3,$61
        .db $80,$00,$20,$00,$03,$1D,$B3,$61,$80,$00,$10,$00,$0F,$DF,$BF,$7F
        .db $80,$00,$08,$00,$0F,$DF,$BF,$7F,$80,$00,$04,$00,$00,$20,$00,$01
        .db $80,$00,$02,$00,$00,$40,$00,$01,$80,$00,$01,$00,$00,$80,$00,$01
        .db $80,$00,$00,$80,$01,$00,$00,$01,$80,$00,$00,$40,$02,$00,$00,$01
        .db $80,$00,$00,$20,$04,$00,$00,$01,$80,$00,$00,$10,$08,$00,$00,$01
        .db $80,$00,$00,$08,$10,$00,$00,$01,$80,$00,$00,$04,$20,$00,$00,$01
        .db $80,$00,$00,$02,$40,$00,$00,$01,$FF,$FF,$FF,$FF,$FF,$FF,$FF,$FF
        .db 0
