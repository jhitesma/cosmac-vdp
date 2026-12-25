; INCD: add one to the ASCII digit at RA, carrying left while there are
; digits ('9' + 1 is '0' and one more to the left). RA moves left with
; each carry. (SNAKE's INCD, unchanged.)
INCD:   LDN RA
        ADI 1
        STR RA
        XRI 0x3A
        BNZ ID9
        LDI 0x30
        STR RA
        DEC RA
        LDN RA
        SMI 0x30
        BNF ID9
        SMI 10
        BDF ID9
        BR INCD
ID9:    SEP R5
