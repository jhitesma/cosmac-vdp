; grid.asm (chapter 7): an 8 x 8 grid at 0x7000, a byte a cell in rows
; of 64 bytes. 9 4 6 1 move a marker up, left, right and down; the
; display shows its row and column (row in the high digit). IN marks
; the cell under the marker, and Q lights while it is on a marked cell.

STACK   = 0x7FFF
GRID    = 0x7000                ; cell (r, c) is at GRID + 64 r + c

        .org 0
        LDI HIGH(STACK)
        PHI R2
        LDI LOW(STACK)
        PLO R2
        SEX R2

; clear the 64 cells: eight rows of eight bytes, 56 skipped after each
        LDI HIGH(GRID)
        PHI R8
        LDI LOW(GRID)
        PLO R8
        LDI 8
        PLO R9                  ; R9.0 = rows to go
GR1:    LDI 8
        PLO RA                  ; RA.0 = cells to go in this row
GR2:    LDI 0
        STR R8
        INC R8
        DEC RA
        GLO RA
        BNZ GR2
        GLO R8                  ; R8 + 56: the start of the next row
        ADI 56
        PLO R8
        GHI R8
        ADCI 0                  ; rows 4-7 are in the next page
        PHI R8
        DEC R9
        GLO R9
        BNZ GR1

        INP 4
        PLO RA                  ; RA.0 = the keypad byte last seen
        LDI 0x00
        PLO RB                  ; RB.0 = the marker, row and column
        LDI HIGH(MOVES)
        PHI R7

; R8 = GRID + 64 r + c, from RB.0 = 0rrr 0ccc (binary)
GR3:    GLO RB
        SHL                     ; DF = 0, the top bit
        SHL                     ; DF = row bit 2, D = row bits 0-1 on top
        ANI 0xC0                ; (64 r) AND 0xFF; DF is left alone
        STR R2
        GLO RB
        ANI 0x07                ; c
        OR
        PLO R8
        LDI HIGH(GRID)
        ADCI 0                  ; + 1 for rows 4-7
        PHI R8

        GLO RB                  ; the display shows the marker
        STR R2
        OUT 4
        DEC R2
        LDN R8                  ; Q on if the cell is marked
        BZ GR4
        SEQ
        BR GR5
GR4:    REQ

GR5:    B4 GR6                  ; IN marks the cell
        INP 4
        GLO RA
        XOR
        BZ GR5                  ; no key
        LDX
        PLO RA
        ANI 0x0F
        PLO R7                  ; R7 = MOVES + key
        LDN R7
        STR R2
        GLO RB
        ADD                     ; the marker after the move
        PLO RC
        ANI 0x88                ; bit 3 or 7 set: off the grid
        BNZ GR5
        GLO RC
        PLO RB
        BR GR3

GR6:    LDI 1
        STR R8
GR7:    B4 GR7                  ; wait for IN's release
        BR GR3

; what each key adds to the marker: 9 up, 4 left, 6 right, 1 down
        .page
MOVES:  .db 0x00, 0x10, 0x00, 0x00, 0xFF, 0x00, 0x01, 0x00
        .db 0x00, 0xF0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
