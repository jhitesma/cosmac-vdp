; ring.asm (chapter 3): four nodes in a ring, each a byte for the display
; and the address of the next node. R7 follows the addresses for ever,
; showing one node's byte a pass: 11 22 33 44 11 22 ... in Step, although
; the nodes lie in memory in the order 33 11 44 22.

STACK   = 0x7FFF

        .org 0
        LDI HIGH(STACK)
        PHI R2
        LDI LOW(STACK)
        PLO R2
        SEX R2
        LDI HIGH(N1)            ; R7 = the first node
        PHI R7
        LDI LOW(N1)
        PLO R7
LOOP:   LDA R7                  ; the node's byte
        STR R2
        OUT 4
        DEC R2
        LDA R7                  ; the next node's high byte
        PHI R8                  ; waits in R8.1
        LDN R7                  ; the low byte, the last read through R7
        PLO R7
        GHI R8
        PHI R7                  ; R7 = the next node
        BR LOOP

N3:     .db 0x33, HIGH(N4), LOW(N4)
N1:     .db 0x11, HIGH(N2), LOW(N2)
N4:     .db 0x44, HIGH(N1), LOW(N1)
N2:     .db 0x22, HIGH(N3), LOW(N3)
