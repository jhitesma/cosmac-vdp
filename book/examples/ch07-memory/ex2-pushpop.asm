; ex2-pushpop.asm (chapter 7, exercise 2): three pushes, two pops (one
; of them wrong) and a push. Run it, then read D and R2 in the
; register panel.

STACK   = 0x7FFF

        .org 0
        LDI HIGH(STACK)
        PHI R2
        LDI LOW(STACK)
        PLO R2
        SEX R2

        LDI 0x11
        STXD
        LDI 0x22
        STXD
        LDI 0x33
        STXD
        IRX
        LDX
        IRX
        LDXA
        LDI 0x44
        STXD
        IDL
