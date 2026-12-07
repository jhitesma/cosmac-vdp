; Demo: Q-line serial out, for the card's Q terminal (no card needed). The
; Elf sends numbered lines of text on Q; the card decodes them and shows them
; on HDMI and its USB console (firmware/src/qterm.c). The line number also
; goes to the hex display (OUT 4).
;
; Format: 8N1, LSB first, 1200 baud at 1.79 MHz, inverted as an RS-232
; driver on Q would be: Q off = idle and 1 bits (mark), Q on = start bit and
; 0 bits (space). Each bit is 93 instructions of 2 machine cycles:
; 186 x 8 clocks / 1.7898 MHz = 831.4 us, 1202.8 baud (0.2 % fast).
; putc keeps every bit path the same length; change N to retime it:
; one bit = 12 + 3N instructions.

N = 27

        .org 0
        LDI  HIGH(putc)         ; R5: putc, entered by SEP R5, back by SEP R0
        PHI  R5
        LDI  LOW(putc)
        PLO  R5
        LDI  HIGH(scratch)      ; R2: X, one byte for OUT 4
        PHI  R2
        LDI  LOW(scratch)
        PLO  R2
        SEX  R2
        LDI  0
        PLO  R7                 ; line number
line:   LDI  HIGH(msg)
        PHI  R6
        LDI  LOW(msg)
        PLO  R6
        BR   text
send:   SEP  R5
text:   LDA  R6
        BNZ  send
        GLO  R7                 ; the line number, two hex digits
        SHR
        SHR
        SHR
        SHR
        SMI  10
        BDF  hi_af
        ADI  10 + 48            ; '0'-'9'
        BR   hi_out
hi_af:  ADI  65                 ; 'A'-'F'
hi_out: SEP  R5
        GLO  R7
        ANI  $0F
        SMI  10
        BDF  lo_af
        ADI  10 + 48
        BR   lo_out
lo_af:  ADI  65
lo_out: SEP  R5
        LDI  13                 ; CR LF
        SEP  R5
        LDI  10
        SEP  R5
        GLO  R7                 ; show it, then count
        STR  R2
        OUT  4
        DEC  R2
        INC  R7
        BR   line

; putc: send D on Q. Uses RD (delay), RE (shift), RF (bit count). All
; instructions here take 2 machine cycles.
pret:   SEP  R0
putc:   PLO  RE
        LDI  8
        PLO  RF
        SEQ                     ; start bit
        GLO  RF                 ; 5 pads: start bit = 12 + 3N too
        GLO  RF
        GLO  RF
        GLO  RF
        GLO  RF
bit:    LDI  N
        PLO  RD
wait1:  DEC  RD
        GLO  RD
        BNZ  wait1
        GLO  RE
        SHR                     ; DF = next bit, LSB first
        PLO  RE
        BDF  one
        SEQ                     ; 0: Q on
        BR   next
one:    REQ                     ; 1: Q off
        BR   next
next:   GLO  RF                 ; pad
        DEC  RF
        GLO  RF
        BNZ  bit
        LDI  N
        PLO  RD
wait2:  DEC  RD
        GLO  RD
        BNZ  wait2
        GLO  RF                 ; 4 pads: last data bit = 12 + 3N too
        GLO  RF
        GLO  RF
        GLO  RF
        REQ                     ; stop bit
        LDI  N
        PLO  RD
wait3:  DEC  RD                 ; hold it at least one bit
        GLO  RD
        BNZ  wait3
        BR   pret

msg:    .db  "COSMAC ELF II ON Q, LINE ", 0
scratch: .db 0
