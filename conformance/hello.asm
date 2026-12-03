; Conformance: text. The blitter clears the power-on map with strides (characters
; and attributes separately), then VDATA0 streams two messages, the second with
; a colour per character. Table-driven: X points at the table and each OUT sends
; the next byte, the 1802 way of feeding the card (SPEC.md §4).
; frames: 3

DATA = 2
CTRL = 3

        .org 0
        LDI  HIGH(table)
        PHI  RF
        LDI  LOW(table)
        PLO  RF
        SEX  RF                 ; X -> table
next:   LDN  RF                 ; entry: count, register, count data bytes; 0 ends
        BZ   done
        PLO  RE
        INC  RF
        OUT  CTRL               ; select the register
more:   OUT  DATA               ; one data byte; RF advances
        DEC  RE
        GLO  RE
        BNZ  more
        BR   next
done:   IDL
        BR   done

table:  ; blitter fill: every character byte of the 80 x 30 map -> space
        .db 16, $60, 0,0,0, $00,$00,$00, 1,0, LOW(2400),HIGH(2400), 0,0, 2,0, $20, 0
        ; every attribute byte -> $4E (bright cyan 14 on blue 4)
        .db 16, $60, 0,0,0, $01,$00,$00, 1,0, LOW(2400),HIGH(2400), 0,0, 2,0, $4E, 0
        ; ADDR0 = row 2, column 4 (cell 164, byte 328); STEP0 = 2: characters only
        .db 5, $10, LOW(328), HIGH(328), 0, 2, 0
        .db m1e - m1, $15
m1:     .db "HELLO, COSMAC VDP"
m1e:
        ; ADDR0 = row 4, column 4 (byte 648); STEP0 = 1: character, attribute pairs
        .db 5, $10, LOW(648), HIGH(648), 0, 1, 0
        .db m2e - m2, $15
m2:     .db "R",$49,"G",$4A,"B",$4C," ",$4E,"1",$E0,"8",$E0,"0",$E0,"2",$E0
m2e:
        .db 0
