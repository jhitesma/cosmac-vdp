; Conformance: blitter copies (SPEC.md §4.6). On the text map: "ABCDEFGH" on
; row 1 is copied to rows 3-6 with source stride 0 (one row repeated); row 3 is
; shifted right one cell by an overlapping copy; row 8's "*  *  *" is copied
; over row 5 skipping spaces (op 2). Rows 3 and 5 are read back through VDATA1.
; frames: 3
; expect 0E00: 41 41 42 43 44 45 46 47 48    row 3 after the overlapping shift
; expect 0E09: 2A 42 43 2A 45 46 2A 48       row 5 after the copy that skips spaces
; expect 0E11: 06                            IRQ_STATUS: blitter done, line 0 match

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

script: ; banner off: row 0 characters -> spaces
        .db 1, 16, $60, 0,0,0, 0,0,0, 1,0, 80,0, 0,0, 2,0, $20, 0
        .db 1, 5, $10, LOW(160),HIGH(160),0, 2,0     ; ADDR0 = row 1, STEP0 = 2
        .db 1, 8, $15, "ABCDEFGH"
        .db 1, 5, $10, LOW(1280),HIGH(1280),0, 2,0   ; row 8
        .db 1, 7, $15, "*  *  *"
        ; row 1 (16 bytes) -> rows 3-6: SSTRIDE 0, DSTRIDE 160
        .db 1, 16, $60, LOW(160),HIGH(160),0, LOW(480),HIGH(480),0, 16,0, 4,0, 0,0, 160,0, 0, 1
        ; row 3 right by one cell, overlapping
        .db 1, 16, $60, LOW(480),HIGH(480),0, LOW(482),HIGH(482),0, 16,0, 1,0, 0,0, 0,0, 0, 1
        ; row 8 over row 5, skipping bytes equal to $20
        .db 1, 16, $60, LOW(1280),HIGH(1280),0, LOW(800),HIGH(800),0, 14,0, 1,0, 0,0, 0,0, $20, 2
        .db 1, 5, $18, LOW(480),HIGH(480),0, 2,0     ; ADDR1 = row 3, STEP1 = 2
        .db 2, 9, $1D
        .db 1, 5, $18, LOW(800),HIGH(800),0, 2,0     ; row 5
        .db 2, 8, $1D
        .db 2, 1, $0A                                ; IRQ_STATUS
        .db 0
