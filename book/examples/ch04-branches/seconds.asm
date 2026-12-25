; seconds.asm (chapter 4): the display counts seconds in hex.
; Q is on during odd seconds. One pass of the loop is 111,861
; instruction times; a second at 1.79 MHz is 111,860.78.

STACK   = 0x7FFF

        .org 0
        LDI HIGH(STACK)
        PHI R2
        LDI LOW(STACK)
        PLO R2
        SEX R2
        LDI 0
        PLO R7
SECS:   GLO R7                  ; show the count
        STR R2
        OUT 4
        DEC R2
        SHR                     ; DF = bit 0: is it odd?
        BDF SC1
        REQ
        BR SC2
SC1:    SEQ
        BR SC2                  ; evens the two paths
SC2:    INC R7
        LDI 100                 ; 100 units of 1,117
        PLO RF
SC3:    LDI 0                   ; 256 turns of 3
        PLO RE
SC4:    DEC RE
        GLO RE
        BNZ SC4
        LDI 114                 ; 114 more
        PLO RE
SC5:    DEC RE
        GLO RE
        BNZ SC5
        DEC RF
        GLO RF
        BNZ SC3
        LDI 49                  ; 49 turns more makes 111,861
        PLO RE
SC6:    DEC RE
        GLO RE
        BNZ SC6
        BR SECS
