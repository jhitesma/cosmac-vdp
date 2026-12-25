; signed.asm (chapter 5): which of two signed bytes is larger?
; The display shows 0A if NUMA is larger, 0B if NUMB is, 00 if they are
; equal. Q lights when an unsigned comparison would say the opposite.

STACK   = 0x7FFF

        .org 0
        LDI HIGH(STACK)
        PHI R2
        LDI LOW(STACK)
        PLO R2
        SEX R2
        LDI HIGH(NUMA)
        PHI R9
        LDI LOW(NUMA)
        PLO R9
        LDA R9                  ; A in R7.0
        PLO R7
        LDN R9                  ; B at M(R2)
        STR R2
        GLO R7
        XOR                     ; bit 7 set: the signs differ
        ANI 0x80
        BZ BIAS
        SEQ                     ; so unsigned order is the other way
BIAS:   LDN R2                  ; B + 0x80 back at M(R2)
        XRI 0x80
        STR R2
        GLO R7                  ; A + 0x80, less B + 0x80
        XRI 0x80
        SM
        BZ SAME
        BDF ABIG                ; no borrow: A is larger
        LDI 0x0B
        BR SHOW
ABIG:   LDI 0x0A
        BR SHOW
SAME:   LDI 0
SHOW:   STR R2
        OUT 4
        DEC R2
        IDL

NUMA:   .db 0x90                ; -112
NUMB:   .db 0x30                ; +48
