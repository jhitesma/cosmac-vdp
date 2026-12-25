; PUTHEX: send D as two hex digits. PUTDIG: send D (0-15) as one.
; Uses RE, RF, and one byte at M(R2) while it works.
PUTHEX: STXD                    ; keep the byte
        SHR
        SHR
        SHR
        SHR
        SEP R4
        .db HIGH(PUTDIG), LOW(PUTDIG)
        IRX
        LDX
        ANI 0x0F                ; on into PUTDIG with the low digit
PUTDIG: SMI 10
        BDF PD1
        ADI 10 + 0x30           ; 0-9: '0'-'9'
        BR PD2
PD1:    ADI 0x41                ; 10-15: 'A'-'F'
PD2:    SEP R4
        .db HIGH(PUTC), LOW(PUTC)
        SEP R5
