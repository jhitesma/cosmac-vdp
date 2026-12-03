; Conformance: a scrolling text console (SPEC.md §2.2). The map's 30 rows hold
; "LINE nn"; SCROLL_Y moves by 3 rows (48 pixels at 8 x 16), map rows 0-2 are
; cleared with the blitter and reused: with natural ROWS (30) they wrap to the
; bottom of the screen. No map data is copied.
; frames: 4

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

table:  ; clear the banner: characters of row 0 -> spaces
        .db 16, $60, 0,0,0, 0,0,0, 1,0, 80,0, 0,0, 2,0, $20, 0
        .db 5, $10, LOW(4), HIGH(4), 0, 2, 0
        .db 7, $15, "LINE 00"
        .db 5, $10, LOW(164), HIGH(164), 0, 2, 0
        .db 7, $15, "LINE 01"
        .db 5, $10, LOW(324), HIGH(324), 0, 2, 0
        .db 7, $15, "LINE 02"
        .db 5, $10, LOW(484), HIGH(484), 0, 2, 0
        .db 7, $15, "LINE 03"
        .db 5, $10, LOW(644), HIGH(644), 0, 2, 0
        .db 7, $15, "LINE 04"
        .db 5, $10, LOW(804), HIGH(804), 0, 2, 0
        .db 7, $15, "LINE 05"
        .db 5, $10, LOW(964), HIGH(964), 0, 2, 0
        .db 7, $15, "LINE 06"
        .db 5, $10, LOW(1124), HIGH(1124), 0, 2, 0
        .db 7, $15, "LINE 07"
        .db 5, $10, LOW(1284), HIGH(1284), 0, 2, 0
        .db 7, $15, "LINE 08"
        .db 5, $10, LOW(1444), HIGH(1444), 0, 2, 0
        .db 7, $15, "LINE 09"
        .db 5, $10, LOW(1604), HIGH(1604), 0, 2, 0
        .db 7, $15, "LINE 10"
        .db 5, $10, LOW(1764), HIGH(1764), 0, 2, 0
        .db 7, $15, "LINE 11"
        .db 5, $10, LOW(1924), HIGH(1924), 0, 2, 0
        .db 7, $15, "LINE 12"
        .db 5, $10, LOW(2084), HIGH(2084), 0, 2, 0
        .db 7, $15, "LINE 13"
        .db 5, $10, LOW(2244), HIGH(2244), 0, 2, 0
        .db 7, $15, "LINE 14"
        .db 5, $10, LOW(2404), HIGH(2404), 0, 2, 0
        .db 7, $15, "LINE 15"
        .db 5, $10, LOW(2564), HIGH(2564), 0, 2, 0
        .db 7, $15, "LINE 16"
        .db 5, $10, LOW(2724), HIGH(2724), 0, 2, 0
        .db 7, $15, "LINE 17"
        .db 5, $10, LOW(2884), HIGH(2884), 0, 2, 0
        .db 7, $15, "LINE 18"
        .db 5, $10, LOW(3044), HIGH(3044), 0, 2, 0
        .db 7, $15, "LINE 19"
        .db 5, $10, LOW(3204), HIGH(3204), 0, 2, 0
        .db 7, $15, "LINE 20"
        .db 5, $10, LOW(3364), HIGH(3364), 0, 2, 0
        .db 7, $15, "LINE 21"
        .db 5, $10, LOW(3524), HIGH(3524), 0, 2, 0
        .db 7, $15, "LINE 22"
        .db 5, $10, LOW(3684), HIGH(3684), 0, 2, 0
        .db 7, $15, "LINE 23"
        .db 5, $10, LOW(3844), HIGH(3844), 0, 2, 0
        .db 7, $15, "LINE 24"
        .db 5, $10, LOW(4004), HIGH(4004), 0, 2, 0
        .db 7, $15, "LINE 25"
        .db 5, $10, LOW(4164), HIGH(4164), 0, 2, 0
        .db 7, $15, "LINE 26"
        .db 5, $10, LOW(4324), HIGH(4324), 0, 2, 0
        .db 7, $15, "LINE 27"
        .db 5, $10, LOW(4484), HIGH(4484), 0, 2, 0
        .db 7, $15, "LINE 28"
        .db 5, $10, LOW(4644), HIGH(4644), 0, 2, 0
        .db 7, $15, "LINE 29"
        ; scroll up 3 rows: L1 SCROLL_Y = 48
        .db 2, $4B, 48, 0
        ; clear map rows 0-2 (characters), then write the new lines there
        .db 16, $60, 0,0,0, 0,0,0, 1,0, 240,0, 0,0, 2,0, $20, 0
        .db 5, $10, LOW(4), HIGH(4), 0, 2, 0
        .db 10, $15, "NEW LINE A"
        .db 5, $10, LOW(164), HIGH(164), 0, 2, 0
        .db 10, $15, "NEW LINE B"
        .db 5, $10, LOW(324), HIGH(324), 0, 2, 0
        .db 10, $15, "NEW LINE C"
        .db 0
