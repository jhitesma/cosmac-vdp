// Host test for the fast renderer (firmware/src/vdp_render.c) against the
// core's reference renderer: random VRAM and random layer, window and
// palette setups, every line of each compared index for index, and the
// RGB565 output against the palette. Covers what the conformance programs
// don't: every type, bpp, scale and flip, scroll and wrap, odd strides,
// transparency on both layers, windows off the screen's edge.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "../src/vdp_core.h"
#include "../src/vdp_render.h"

static uint8_t vram[256 * 1024], scratch[1024];
static uint8_t slow[VDP_W];
static int failures;

static void on_line(void *ctx, int sy, const uint8_t *idx, const uint8_t *pal) {
    (void)sy; (void)pal;
    (void)ctx;
    memcpy(slow, idx, VDP_W);
}

static uint32_t seed = 12345;
static uint32_t rnd(void) { seed = seed * 1103515245u + 12345u; return seed >> 8; }
static uint32_t pick(const uint32_t *xs, int n) { return xs[rnd() % (uint32_t)n]; }

int main(void) {
    vdp_t v;
    vdp_init(&v, vram, sizeof vram, 2, 0x13, scratch, sizeof scratch, on_line, NULL);
    for (uint32_t i = 0; i < sizeof vram; i++) vram[i] = (uint8_t)(rnd() & 0xFF);
    // sparse zeros make transparency show
    for (uint32_t i = 0; i < sizeof vram; i += 1 + rnd() % 5) vram[i] = 0;
    for (int i = 0; i < 768; i++) {             // a random palette, through the port
        vdp_write_control(&v, 0x20);
        vdp_write_data(&v, (uint8_t)(i / 3));
        vdp_write_control(&v, 0x21);
        for (int k = 0; k <= i % 3; k++) vdp_write_data(&v, (uint8_t)rnd());
    }
    static const uint32_t wins[][4] = {{0, 0, 640, 480}, {64, 112, 512, 256}, {3, 7, 101, 33},
                                       {600, 470, 200, 100}, {0, 0, 0, 480}, {639, 0, 1, 480},
                                       {17, 0, 640, 480}, {0, 0, 65535, 65535}};
    static const uint32_t strides[] = {0, 0, 0, 1, 2, 3, 7, 160, 161, 320, 77};
    static const uint32_t rowsv[] = {0, 0, 1, 3, 30, 31, 480, 9};
    static const uint32_t scrolls[] = {0, 1, 7, 8, 9, 300, 65535, 1234};
    int lines = 0, setups = 4000;
    uint8_t fast[VDP_W];
    uint16_t f565[VDP_W];
    for (int s = 0; s < setups && failures < 5; s++) {
        uint8_t *g = v.active;
        const uint32_t *w = wins[rnd() % 8];
        for (int k = 0; k < 4; k++) { g[0x28 + 2 * k] = (uint8_t)w[k]; g[0x29 + 2 * k] = (uint8_t)(w[k] >> 8); }
        g[0x0E] = (uint8_t)rnd();
        for (int L = 0x30; L <= 0x40; L += 0x10) {
            g[L] = (uint8_t)(rnd() & 0x3F);
            g[L + 1] = (uint8_t)(rnd() & 0x77);
            uint32_t base = rnd() & 0x3FFFF, pat = rnd() & 0x3FF;
            g[L + 2] = (uint8_t)base; g[L + 3] = (uint8_t)(base >> 8); g[L + 4] = (uint8_t)(base >> 16);
            g[L + 5] = (uint8_t)pat; g[L + 6] = (uint8_t)(pat >> 8);
            uint32_t st = pick(strides, 11), ro = pick(rowsv, 8), sx = pick(scrolls, 8), sy = pick(scrolls, 8);
            g[L + 7] = (uint8_t)st; g[L + 8] = (uint8_t)(st >> 8);
            g[L + 9] = (uint8_t)sx; g[L + 10] = (uint8_t)(sx >> 8);
            g[L + 11] = (uint8_t)sy; g[L + 12] = (uint8_t)(sy >> 8);
            g[L + 13] = (uint8_t)rnd();
            g[L + 14] = (uint8_t)ro; g[L + 15] = (uint8_t)(ro >> 8);
        }
        v.regs[0x08] = (uint8_t)((rnd() % 16) ? 0x06 : 0x02);      // DISPLAY now and then off
        for (int k = 0; k < 6; k++) {
            uint32_t sy = k == 0 ? 0 : k == 1 ? 479 : rnd() % 480;
            v.line_fn = on_line;
            // the reference: render_line through the line callback, at the line's start
            v.dot = (sy == 0 ? VDP_FRAME_LINES - 1 : sy - 1) * VDP_LINE_DOTS;
            vdp_advance(&v, VDP_LINE_DOTS);
            // vdp_advance at line 0 only clears LINE; at 480 it would commit
            vdp_render_idx(&v, sy, fast);
            vdp_render_565(&v, sy, f565);
            lines++;
            for (int x = 0; x < VDP_W; x++) {
                if (fast[x] != slow[x] || f565[x] != v.pal565[slow[x]]) {
                    printf("FAIL vdp render: setup %d line %u x %d: fast %u (565 %04X), reference %u (565 %04X)\n",
                           s, sy, x, fast[x], f565[x], slow[x], v.pal565[slow[x]]);
                    failures++;
                    break;
                }
            }
        }
    }
    if (failures) return 1;
    printf("ok   vdp render: fast renderer = reference on %d random setups, %d lines\n", setups, lines);
    return 0;
}
