// Tektronix 4014 on the card: see tek.h.
#include "tek.h"

#include <string.h>

#include "fonts.h"
#include "qlock.h"

#define W 640
#define H 480
#define STRIDE (W / 8)
#define GREEN 46                // xterm palette: 00ff00 (bitmap value 1 + PAL_OFFSET 45)

static uint8_t *bitmap(tek_t *t) { return t->v->vram + TEK_BASE; }

static void put16(uint8_t *r, int a, uint32_t v) { r[a] = (uint8_t)v; r[a + 1] = (uint8_t)(v >> 8); }

void tek_layers(tek_t *t) {
    uint32_t s = qlock();
    uint8_t *g = t->v->regs;
    g[0x0E] = 0;                                // BACKDROP: black
    put16(g, 0x28, 0); put16(g, 0x2A, 0); put16(g, 0x2C, W); put16(g, 0x2E, H);
    memset(g + 0x30, 0, 32);
    g[0x30] = 0x21;                             // L0: bitmap, 1 bpp, 0 transparent
    g[0x32] = (uint8_t)TEK_BASE; g[0x33] = (uint8_t)(TEK_BASE >> 8); g[0x34] = (uint8_t)(TEK_BASE >> 16);
    g[0x3D] = GREEN - 1;                        // PAL_OFFSET: 1 -> green
    g[0x40] = 0;                                // L1 off
    g[0x08] |= 0x04;                            // DISPLAY
    memcpy(t->v->active + 0x0E, g + 0x0E, 1);
    memcpy(t->v->active + 0x28, g + 0x28, 0x50 - 0x28);
    qunlock(s);
}

static void clear(tek_t *t) {
    memset(bitmap(t), 0, STRIDE * H);
    t->ax = 0;
    t->ay = 0;
    t->x = 0;
    t->y = 767;                                 // home: top left
}

void tek_init(tek_t *t, vdp_t *v) {
    memset(t, 0, sizeof *t);
    t->v = v;
}

static void enter(tek_t *t) {
    if (t->on) return;
    t->on = true;
    t->mode = 0;
    clear(t);
    tek_layers(t);
}

static void leave(tek_t *t) {
    t->on = false;
    uint32_t s = qlock();
    vdp_reset(t->v);                            // the power-on registers: the text screen again
    qunlock(s);
}

// Tek units to pixels: 1024 -> 640 across, 780 -> 480 up (y grows upwards).
static int px(int x) { return x * 5 / 8; }
static int py(int y) { int p = H - 1 - y * 8 / 13; return p < 0 ? 0 : p; }

static void plot(tek_t *t, int x, int y) {
    if ((unsigned)x >= W || (unsigned)y >= H) return;
    bitmap(t)[y * STRIDE + (x >> 3)] |= (uint8_t)(0x80 >> (x & 7));
}

static void line(tek_t *t, int x0, int y0, int x1, int y1) {
    int dx = x1 > x0 ? x1 - x0 : x0 - x1, sx = x0 < x1 ? 1 : -1;
    int dy = y1 > y0 ? y0 - y1 : y1 - y0, sy = y0 < y1 ? 1 : -1;    // dy <= 0
    int err = dx + dy;
    for (;;) {
        plot(t, x0, y0);
        if (x0 == x1 && y0 == y1) break;
        int e2 = 2 * err;
        if (e2 >= dy) { err += dy; x0 += sx; }
        if (e2 <= dx) { err += dx; y0 += sy; }
    }
}

static void glyph(tek_t *t, uint8_t c) {
    if (t->ax + 8 > W) { t->ax = 0; t->ay += 16; }
    if (t->ay + 16 > H) t->ay = 0;               // the 4014 wraps to the top
    for (int r = 0; r < 16; r++) {
        uint8_t bits = FONT16[c * 16 + r];
        uint8_t *p = bitmap(t) + (t->ay + r) * STRIDE;
        int x = t->ax;
        p[x >> 3] |= (uint8_t)(bits >> (x & 7));
        if (x & 7) p[(x >> 3) + 1] |= (uint8_t)(bits << (8 - (x & 7)));
    }
    t->ax += 8;
}

// The beam's position as the alpha cursor: its cell's bottom on the beam.
static void alpha_at_beam(tek_t *t) {
    t->ax = px(t->x);
    t->ay = py(t->y) - 15;
    if (t->ay < 0) t->ay = 0;
}

static void address(tek_t *t, uint8_t b) {
    int tag = b >> 5, v = b & 31;
    if (tag == 1) {                             // HiY, or HiX after a LoY
        if (t->last_tag == 3) t->hix = v; else t->hiy = v;
    } else if (tag == 3) {
        t->loy = v;                             // a LoY after a LoY: the first was the extra byte
    } else {                                    // LoX: the address is complete
        int x = t->hix << 5 | v, y = t->hiy << 5 | t->loy;
        if (y > 779) y = 779;
        if (t->mode == 1 && !t->dark) {
            line(t, px(t->x), py(t->y), px(x), py(y));
            t->vectors++;
            if (t->on_vector) t->on_vector(t->ctx, t->x, t->y, x, y);
        } else if (t->mode == 2) {
            plot(t, px(x), py(y));
        }
        t->x = x;
        t->y = y;
        t->dark = false;
    }
    t->last_tag = tag;
}

bool tek_byte(tek_t *t, uint8_t b) {
    if (t->esc == 2) {                          // CSI: parameters until a final byte
        if (b >= 0x40 && b <= 0x7E) {
            t->esc = 0;
            if (b == 'h' && t->ncsi == 3 && !memcmp(t->csi, "?38", 3)) enter(t);  // xterm: Tek mode
        } else if (t->ncsi < (int)sizeof t->csi) {
            t->csi[t->ncsi++] = (char)b;
        }
        return true;
    }
    if (t->esc == 1) {
        t->esc = 0;
        switch (b) {
        case 0x0C: enter(t); clear(t); t->mode = 0; return true;     // ESC FF
        case 0x03: if (t->on) leave(t); return true;                 // ESC ETX
        case '[': t->esc = 2; t->ncsi = 0; return true;
        default: return true;                   // character size, line style, ...
        }
    }
    if (b == 0x1B) { t->esc = 1; return true; }
    if (!t->on) {
        if (b != 0x1D) return false;            // text for the terminal
        enter(t);
    }
    if (b >= 0x20 && t->mode != 0) {
        address(t, b);
        return true;
    }
    switch (b) {
    case 0x1D: t->mode = 1; t->dark = true; t->last_tag = 0; break;        // GS
    case 0x1C: t->mode = 2; t->last_tag = 0; break;                         // FS
    case 0x1F: if (t->mode != 0) alpha_at_beam(t); t->mode = 0; break;     // US
    case 0x0D:                                                              // CR
        if (t->mode != 0) alpha_at_beam(t);
        t->mode = 0;
        t->ax = 0;
        break;
    case 0x0A: if (t->mode == 0) { t->ay += 16; if (t->ay + 16 > H) t->ay = 0; } break;
    case 0x08: if (t->mode == 0 && t->ax >= 8) t->ax -= 8; break;
    default:
        if (b >= 0x20 && t->mode == 0) glyph(t, b);
        break;                                  // BEL and the rest: nothing
    }
    return true;
}
