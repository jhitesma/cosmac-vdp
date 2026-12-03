; Conformance: two layers (SPEC.md §2.1, §2.2). L0: 8 bpp bitmap at x16 with an
; explicit 40 x 30 size (STRIDE 40, ROWS 30) in colour bands, with a hole of
; value 0, transparent (TYPE bit 5): the grey backdrop shows through. L1 in
; front: 1 bpp bitmap at x8, 80 x 60 explicit, transparent, PAL_OFFSET 14 (so 1
; is white 15), vertical stripes scrolled by SCROLL_X 3. The window is 576 x 432
; at (32, 24), so the backdrop also shows as a border.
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

script: .db 1, 1, $0E, 8                            ; BACKDROP grey 8
        .db 1, 8, $28, 32,0, 24,0, LOW(576),HIGH(576), LOW(432),HIGH(432)
        ; L0: 8 bpp bitmap + transparent (0x2D), x16, BASE 010000, STRIDE 40, ROWS 30
        .db 1, 16, $30, $2D, $44, 0,0,1, 0,0, 40,0, 0,0, 0,0, 0, 30,0
        ; L1: 1 bpp bitmap + transparent (0x21), x8, BASE 018000, STRIDE 10,
        ; SCROLL_X 3, PAL_OFFSET 14, ROWS 60
        .db 1, 16, $40, $21, $33, 0,$80,1, 0,0, 10,0, 3,0, 0,0, 14, 60,0
        ; L0 bands: rows 0-7 196, 8-15 46, 16-23 21, 24-29 226 (fill, W 40)
        .db 1, 16, $60, 0,0,0, LOW(0),HIGH(0),1, 40,0, 8,0, 0,0, 40,0, 196, 0
        .db 1, 16, $60, 0,0,0, LOW(320),HIGH(320),1, 40,0, 8,0, 0,0, 40,0, 46, 0
        .db 1, 16, $60, 0,0,0, LOW(640),HIGH(640),1, 40,0, 8,0, 0,0, 40,0, 21, 0
        .db 1, 16, $60, 0,0,0, LOW(960),HIGH(960),1, 40,0, 6,0, 0,0, 40,0, 226, 0
        ; hole: columns 15-24 of rows 10-19 -> 0 (transparent)
        .db 1, 16, $60, 0,0,0, LOW(415),HIGH(415),1, 10,0, 10,0, 0,0, 40,0, 0, 0
        ; L1 stripes: bytes 3-6 of rows 20-39 -> $AA
        .db 1, 16, $60, 0,0,0, LOW(203),$80,1, 4,0, 20,0, 0,0, 10,0, $AA, 0
        .db 0
