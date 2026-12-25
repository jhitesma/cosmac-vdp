; reaction.asm (chapter 4): a reaction timer.
; Let go of IN and wait. Two seconds later Q lights: press IN as fast as
; you can. The display shows the time in hundredths of a second, in hex
; (FF: too slow to count; EE: pressed before Q lit). Press IN to go again.

STACK   = 0x7FFF

        .org 0
        LDI HIGH(STACK)
        PHI R2
        LDI LOW(STACK)
        PLO R2
        SEX R2
START:  LDI 0x00                ; a new try: the display reads 00
        STR R2
        OUT 4
        DEC R2
RT1:    B4 RT1                  ; wait until IN is up
        LDI 200                 ; 200 hundredths before Q lights
        PLO RF
RT2:    B4 EARLY                ; pressed too soon
        LDI 0                   ; 256 turns of 3
        PLO RE
RT3:    DEC RE
        GLO RE
        BNZ RT3
        LDI 114                 ; 114 more
        PLO RE
RT4:    DEC RE
        GLO RE
        BNZ RT4
        DEC RF
        GLO RF
        LBNZ RT2                ; long for its 1.5, not its reach
        SEQ                     ; go
        LDI 0
        PLO R7
RC1:    B4 RC4                  ; pressed: stop counting
        LDI 0                   ; 256 turns of 3
        PLO RE
RC2:    DEC RE
        GLO RE
        BNZ RC2
        LDI 114                 ; 114 more
        PLO RE
RC3:    DEC RE
        GLO RE
        BNZ RC3
        INC R7                  ; one more hundredth
        GLO R7
        LBNZ RC1
        DEC R7                  ; 256 would show 00: stop at FF
RC4:    REQ
        GLO R7
        BR SHOW
EARLY:  LDI 0xEE
SHOW:   STR R2
        OUT 4
        DEC R2
RC5:    B4 RC5                  ; wait for IN to come up,
RC6:    BN4 RC6                 ; then for the next press
        BR START
