; Conformance: tiles (SPEC.md §2.2). L0 is a 4 bpp tile layer at x4 (20 x 15
; map, natural size). Tile 1 is a square outline in colour 1; tile 2 an
; asymmetric "F" in colours 2 and 3, shown plain, flipped H, V and both, and in
; palette banks 1, 2 and 15 (bank x 16 is added at 4 bpp). The blitter fills
; the map: tile numbers in the low bytes, flags and bank in the high bytes.
; frames: 3

DATA = 2
CTRL = 3

; Script interpreter. RD -> script, RF -> results (0E00 on). Commands:
;   1, n, reg, n bytes    write n bytes from reg (n = 0 means 256)
;   2, n, reg             read n bytes from reg into the results
;   3                     wait for a vertical blank to start and end (/FLAG on EF2)
;   4                     read STATUS into the results
;   0                     end: idle
        .org 0
        LDI  HIGH(script)
        PHI  RD
        LDI  LOW(script)
        PLO  RD
        LDI  $0E
        PHI  RF
        LDI  $00
        PLO  RF
next:   SEX  RD
        LDA  RD
        BZ   done
        SMI  1
        BZ   write
        SMI  1
        BZ   read
        SMI  1
        BZ   vbl
        SEX  RF                 ; 4: STATUS
        INP  CTRL
        INC  RF
        BR   next
vbl:    BN2  vbl                ; until /FLAG: vertical blank
vbl2:   B2   vbl2               ; until it ends
        BR   next
read:   LDA  RD
        PLO  RE
        OUT  CTRL
        SEX  RF
rloop:  INP  DATA
        INC  RF
        DEC  RE
        GLO  RE
        BNZ  rloop
        BR   next
write:  LDA  RD
        PLO  RE
        OUT  CTRL
wloop:  OUT  DATA
        DEC  RE
        GLO  RE
        BNZ  wloop
        BR   next
done:   IDL
        BR   done

script: .db 1, 1, $40, 0                            ; L1 off
        ; L0: tile, 4 bpp (0x0B), x4 x4, BASE 010000, PATTERN 0200 (020000)
        .db 1, 7, $30, $0B, $22, 0,0,1, 0,2
        ; tile 1 at 020020 and tile 2 at 020040, 32 bytes each (4 bytes a row)
        .db 1, 5, $10, $20,0,2, 1,0                 ; ADDR0 = 020020, STEP0 = 1
        .db 1, 64, $15
        .db $11,$11,$11,$11, $10,$00,$00,$01, $10,$00,$00,$01, $10,$00,$00,$01
        .db $10,$00,$00,$01, $10,$00,$00,$01, $10,$00,$00,$01, $11,$11,$11,$11
        .db $22,$22,$00,$00, $20,$00,$00,$00, $22,$20,$00,$00, $20,$00,$00,$00
        .db $20,$00,$00,$00, $20,$00,$00,$00, $20,$00,$00,$00, $20,$00,$00,$03
        ; map: 300 entries; low bytes = tile 1, high bytes = 0 already
        .db 1, 16, $60, 0,0,0, 0,0,1, 1,0, LOW(300),HIGH(300), 0,0, 2,0, 1, 0
        ; row 7, columns 2-8: tile 2 with flags / banks (entries little-endian)
        .db 1, 5, $10, LOW(7*40+4),HIGH(7*40+4),1, 1,0
        .db 1, 14, $15, 2,$00, 2,$04, 2,$08, 2,$0C, 2,$10, 2,$20, 2,$F0
        .db 0
