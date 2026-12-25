; ones.asm (chapter 7): builds a 256-byte table of how many bits are
; 1 in each byte, then shows the count for the INP 4 byte, over and
; over. Flip the emulator's switches, or press keys: 4 then 6 makes
; the byte 0x46, binary 0100 0110, and the display shows 03.

STACK   = 0x7FFF
ONES    = 0x0100                ; the table: a whole page

        .org 0
        LDI HIGH(STACK)
        PHI R2
        LDI LOW(STACK)
        PLO R2
        SEX R2

; ONES[n] = ONES[n / 2] + (n AND 1), for n = 1 to 255
        LDI HIGH(ONES)
        PHI R7                  ; R7 walks the table, writing
        PHI R8                  ; R8 reads the entry for n / 2
        LDI 0
        PLO R7
        STR R7                  ; ONES[0] = 0
        INC R7
ON1:    GLO R7                  ; n
        SHR                     ; D = n / 2, DF = n AND 1
        PLO R8
        LDN R8                  ; ONES[n / 2], already written
        ADCI 0                  ; plus DF
        STR R7
        INC R7
        GLO R7
        BNZ ON1                 ; until R7 leaves the page

ON2:    INP 4                   ; the byte, also put at M(R2)
        PLO R8
        LDN R8
        STR R2
        OUT 4
        DEC R2
        BR ON2
