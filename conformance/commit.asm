; Conformance: shadow registers and COMMIT (SPEC.md §4.4, §4.1). With AUTO off,
; a pending BACKDROP waits through two vertical blanks and reads back as
; pending; then L1 off and BACKDROP green are committed together: CTRL and
; STATUS show the commit waiting, then done. The final screen is all green.
; frames: 6
; expect 0E00: 04 01      CTRL (AUTO off) and pending BACKDROP, two frames on
; expect 0E02: 05 18      CTRL with COMMIT waiting; STATUS: LINE (IRQ_LINE 0 matched), COMMIT
; expect 0E04: 04 10      after the next vertical blank: commit done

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

script: .db 1, 1, $08, $04                          ; CTRL: AUTO off, DISPLAY on
        .db 1, 1, $0E, 1                            ; BACKDROP red, pending
        .db 3, 3                                    ; two vertical blanks
        .db 2, 1, $08                               ; CTRL
        .db 2, 1, $0E                               ; BACKDROP (pending value)
        .db 1, 1, $40, 0                            ; L1 off, pending
        .db 1, 1, $0E, 2                            ; BACKDROP green, pending
        .db 1, 1, $08, $05                          ; COMMIT
        .db 2, 1, $08
        .db 4
        .db 3
        .db 2, 1, $08
        .db 4
        .db 0
