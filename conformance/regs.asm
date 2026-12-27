; Conformance: register readback (SPEC.md §4, §4.2, §4.3, §5). A script of
; writes and reads; reads land in RAM from 0E00 and are checked byte by byte.
; frames: 2
; expect 0E00: 43 56 44 50 03 04 13 02    ID "CVDP", VERSION, VRAM_SIZE 256K, CAPS, PORT
; expect 0E08: 00 00 EE CD 00 CD          palette 4 and 5 (xterm blue2, magenta3)
; expect 0E0E: 06                          PAL_INDEX advanced to 6
; expect 0E0F: 03 00 01                    ADDR0 after three VDATA0 writes from 010000
; expect 0E12: 11 22 33                    the three bytes read back through VDATA1
; expect 0E15: 06 12 00                    CTRL (AUTO, DISPLAY), CLKOUT 18 (§4.7), 80 reserved
; expect 0E18: 04 02                       BACKDROP after CTRL.RESET, PORT
; expect 0E1A: 00 00 00 00 80 02 E0 01     WINDOW default 0, 0, 640, 480

DATA = 2
CTRL = 3

        .org 0
        LDI  HIGH(script)
        PHI  RD
        LDI  LOW(script)
        PLO  RD
        LDI  $0E
        PHI  RF
        LDI  $00
        PLO  RF                 ; RF -> results
next:   SEX  RD
        LDA  RD                 ; kind: 0 end, 1 write, 2 read
        BZ   done
        SMI  1
        BZ   write
        LDA  RD                 ; read: count, register
        PLO  RE
        OUT  CTRL
        SEX  RF
rloop:  INP  DATA               ; register -> M(RF) and D
        INC  RF
        DEC  RE
        GLO  RE
        BNZ  rloop
        BR   next
write:  LDA  RD                 ; write: count, register, data
        PLO  RE
        OUT  CTRL
wloop:  OUT  DATA
        DEC  RE
        GLO  RE
        BNZ  wloop
        BR   next
done:   IDL
        BR   done

script: .db 2, 8, $00               ; read ID .. PORT
        .db 1, 1, $20, 4            ; PAL_INDEX = 4
        .db 2, 6, $21               ; read palette 4 and 5 (R, G, B each)
        .db 2, 1, $20               ; read PAL_INDEX
        .db 1, 5, $10, 0,0,1, 1,0   ; ADDR0 = 010000, STEP0 = 1
        .db 1, 3, $15, $11,$22,$33  ; three bytes through VDATA0
        .db 2, 3, $10               ; read ADDR0
        .db 1, 5, $18, 0,0,1, 1,0   ; ADDR1 = 010000, STEP1 = 1
        .db 2, 3, $1D               ; read VDATA1 x 3
        .db 2, 1, $08               ; read CTRL
        .db 2, 1, $0F               ; CLKOUT (power-on 18)
        .db 2, 1, $80               ; reserved
        .db 1, 1, $0E, 9            ; BACKDROP = 9 (pending)
        .db 1, 1, $08, $80          ; CTRL.RESET
        .db 2, 1, $0E               ; BACKDROP: back to 4
        .db 2, 1, $07               ; PORT
        .db 2, 8, $28               ; WINDOW
        .db 0
