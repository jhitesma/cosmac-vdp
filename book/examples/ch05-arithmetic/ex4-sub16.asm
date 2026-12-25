; ex4-sub16.asm (chapter 5, exercise 4): NUMA - NUMB, 16 bits, with X
; pointing into the numbers themselves. The display shows the high byte
; of the difference, IN the low; Q lights on a borrow (NUMB was larger).

STACK   = 0x7FFF

        .org 0
        LDI HIGH(STACK)
        PHI R2
        LDI LOW(STACK)
        PLO R2
        SEX R2
        LDI HIGH(NUMA+1)        ; RA at A's low byte
        PHI RA
        LDI LOW(NUMA+1)
        PLO RA
        LDI HIGH(NUMB+1)        ; R9 at B's low byte
        PHI R9
        LDI LOW(NUMB+1)
        PLO R9
        SEX R9                  ; X = 9 while the operands come from NUMB
        LDN RA                  ; low: A - B
        SM
        PLO R7
        DEC RA
        DEC R9
        LDN RA                  ; high: A - B - borrow
        SMB
        PHI R7
        SEX R2                  ; X = 2 again
        BDF NOBOR               ; DF = 0: a borrow out of bit 15
        SEQ
NOBOR:  GHI R7
        STR R2
        OUT 4
        DEC R2
PRESS:  BN4 PRESS               ; wait for IN
FREE:   B4 FREE                 ; and for its release
        GLO R7
        STR R2
        OUT 4
        DEC R2
        IDL

NUMA:   .db 0x12, 0x34          ; 0x1234, high byte first
NUMB:   .db 0x56, 0x78          ; 0x5678
