// Frame-buffer text terminal: see term.h.
#include "term.h"

#include <string.h>

#include "font16.h"
#include "pattern.h"

#define FG RGB332(7, 7, 3)
#define BG RGB332(0, 0, 2)

static uint8_t *fb;
static int w, h, cols, rows, cx, cy;

void term_init(uint8_t *buf, int width, int height) {
    fb = buf;
    w = width;
    h = height;
    cols = w / 8;
    rows = h / 16;
    cx = cy = 0;
    memset(fb, BG, (size_t)w * h);
}

static void glyph(int x, int y, uint8_t c) {
    for (int r = 0; r < 16; r++) {
        uint8_t bits = FONT16[c * 16 + r];
        uint8_t *p = fb + (size_t)(y * 16 + r) * w + x * 8;
        for (int i = 0; i < 8; i++) p[i] = (bits & (0x80 >> i)) ? FG : BG;
    }
}

static void newline(void) {
    cx = 0;
    if (++cy < rows) return;
    cy = rows - 1;
    memmove(fb, fb + (size_t)16 * w, (size_t)(rows - 1) * 16 * w);
    memset(fb + (size_t)(rows - 1) * 16 * w, BG, (size_t)16 * w);
}

void term_putc(char ch) {
    uint8_t c = (uint8_t)ch;
    if (!fb) return;
    switch (c) {
    case '\r': cx = 0; return;
    case '\n': newline(); return;
    case '\b': if (cx) cx--; return;
    case '\t': do term_putc(' '); while (cx % 8); return;
    default:
        if (cx >= cols) newline();
        glyph(cx++, cy, c);
    }
}
