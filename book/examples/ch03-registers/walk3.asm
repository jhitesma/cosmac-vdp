; walk3.asm (chapter 3): LDA walks a table forward into the display, and
; DEC with LDN walks it back. Step through it: the display shows
; 11 22 33 44, then 44 33 22 11, and the CPU stops at IDL with R7 back
; at TABLE.

STACK   = 0x7FFF

        .org 0
        LDI HIGH(STACK)
        PHI R2
        LDI LOW(STACK)
        PLO R2
        SEX R2
        LDI HIGH(TABLE)
        PHI R7
        LDI LOW(TABLE)
        PLO R7
        LDA R7                  ; D = 0x11, R7 to the next byte
        STR R2
        OUT 4
        DEC R2
        LDA R7                  ; 0x22
        STR R2
        OUT 4
        DEC R2
        LDA R7                  ; 0x33
        STR R2
        OUT 4
        DEC R2
        LDA R7                  ; 0x44; R7 is now past the table
        STR R2
        OUT 4
        DEC R2
        DEC R7                  ; back onto the 0x44
        LDN R7                  ; read it; R7 stays where it is
        STR R2
        OUT 4
        DEC R2
        DEC R7                  ; 0x33
        LDN R7
        STR R2
        OUT 4
        DEC R2
        DEC R7                  ; 0x22
        LDN R7
        STR R2
        OUT 4
        DEC R2
        DEC R7                  ; 0x11, and R7 = TABLE again
        LDN R7
        STR R2
        OUT 4
        DEC R2
        IDL

TABLE:  .db 0x11, 0x22, 0x33, 0x44
