// Text terminal in the card's text map: see term.h.
#include "term.h"

#include <string.h>

#define COLS 80
#define ROWS 30
#define ATTR 0x47

static vdp_t *card;
static int cx, cy;

static uint8_t *cell(int x, int y) { return card->vram + (y * COLS + x) * 2; }

static void clear_row(int y) {
    for (int x = 0; x < COLS; x++) {
        cell(x, y)[0] = ' ';
        cell(x, y)[1] = ATTR;
    }
}

void term_init(vdp_t *v) {
    card = v;
    cx = cy = 0;
    for (int y = 0; y < ROWS; y++) clear_row(y);
}

static void newline(void) {
    cx = 0;
    if (++cy < ROWS) return;
    cy = ROWS - 1;
    memmove(cell(0, 0), cell(0, 1), (ROWS - 1) * COLS * 2);
    clear_row(ROWS - 1);
}

void term_putc(char ch) {
    uint8_t c = (uint8_t)ch;
    if (!card) return;
    switch (c) {
    case '\r': cx = 0; return;
    case '\n': newline(); return;
    case '\b': if (cx) cx--; return;
    case '\t': do term_putc(' '); while (cx % 8); return;
    default:
        if (cx >= COLS) newline();
        cell(cx, cy)[0] = c;
        cell(cx, cy)[1] = ATTR;
        cx++;
    }
}
