// COSMAC VDP fast line renderer: see vdp_render.h. Section numbers (§) are
// SPEC.md's.
#include "vdp_render.h"

#include <stddef.h>
#include <string.h>

#if defined(__arm__) && !defined(VDP_HOST)
#include "pico.h"
#include "hardware/sync.h"
#define FAST __not_in_flash_func
#define CORE() get_core_num()
#else
#define FAST(f) f
#define CORE() 0
#endif

enum { R_CTRL = 0x08, R_BACKDROP = 0x0E, R_WINDOW = 0x28, R_L0 = 0x30, R_L1 = 0x40 };
enum { CTRL_DISPLAY = 0x04 };
#define TRANSPARENT 0x100       // a fetched layer pixel: palette index, or this

static inline uint32_t get16(const uint8_t *r, int a) { return r[a] | (uint32_t)r[a + 1] << 8; }

// Layer pixel value v (0 .. 2^bpp - 1) of a bitmap or tile as a palette
// index, or TRANSPARENT (§2.2). add: PAL_OFFSET, plus the bank for tiles.
static inline uint16_t colour_of(uint32_t val, int bpp, bool trans, uint32_t add) {
    if (trans && val == 0) return TRANSPARENT;
    return bpp == 8 ? (uint16_t)val : (uint16_t)((val + add) & 0xFF);
}

// A byte with its bits in reverse order (a tile flipped horizontally).
static inline uint32_t rev8(uint32_t g) {
    return (((g * 0x0802u) & 0x22110u) | ((g * 0x8020u) & 0x88440u)) * 0x10101u >> 16 & 0xFF;
}

// Eight pixels of a 1-bit row byte g (bit 7 first): fg where set, else bg.
static inline void cell8(uint16_t *t, uint32_t g, uint16_t fg, uint16_t bg) {
    t[0] = g & 0x80 ? fg : bg;
    t[1] = g & 0x40 ? fg : bg;
    t[2] = g & 0x20 ? fg : bg;
    t[3] = g & 0x10 ? fg : bg;
    t[4] = g & 0x08 ? fg : bg;
    t[5] = g & 0x04 ? fg : bg;
    t[6] = g & 0x02 ? fg : bg;
    t[7] = g & 0x01 ? fg : bg;
}

// Fetch n layer pixels of row y of a text or tile layer from column x on
// (wrapping at the layer's width) into t, as palette indices or
// TRANSPARENT: scaled text and all tiles but 1 bpp at scale 1 come through
// here (bitmaps have direct paths), whole cells at a time where they can.
static void FAST(fetch)(const vdp_t *v, const vdp_layer_t *ly, uint32_t x, uint32_t y, uint32_t n,
                        uint16_t *t) {
    const uint8_t *vr = v->vram;
    const uint32_t m = v->mask, w = ly->width_px;
    const int bpp = ly->bpp;
    const uint32_t vmask = (1u << bpp) - 1;                 // (tiles)
    const uint32_t ch = (uint32_t)ly->cell_h, cols = w >> 3;
    const uint32_t erow = ly->base + y / ch * ly->stride;
    uint32_t c = x >> 3, b = x & 7, i = 0;
    if (ly->kind == 2) {                                    // text
        const uint32_t pat = ly->pattern + y % ch;
        while (i < n) {
            uint32_t e = erow + c * 2;
            uint32_t code = vr[e & m], attr = vr[(e + 1) & m];
            uint32_t g = vr[(pat + code * ch) & m];
            uint32_t fn = attr & 15, bn = attr >> 4;
            uint16_t fg = ly->trans && fn == 0 ? TRANSPARENT : (uint16_t)((ly->off + fn) & 0xFF);
            uint16_t bg = ly->trans && bn == 0 ? TRANSPARENT : (uint16_t)((ly->off + bn) & 0xFF);
            if (b == 0 && i + 8 <= n) {
                cell8(t + i, g, fg, bg);
                i += 8;
            } else {
                for (; b < 8 && i < n; b++) t[i++] = (g >> (7 - b)) & 1 ? fg : bg;
                b = 0;
            }
            if (++c == cols) c = 0;
        }
        return;
    }
    const uint32_t ty0 = y & 7;                             // tile
    const uint32_t mult = bpp == 4 ? 16 : bpp == 2 ? 4 : 2;
    while (i < n) {
        uint32_t e = erow + c * 2;
        uint32_t tw = vr[e & m] | (uint32_t)vr[(e + 1) & m] << 8;
        uint32_t ty = tw & 0x800 ? 7 - ty0 : ty0;
        uint32_t rowa = ly->pattern + (tw & 0x3FF) * 8 * (uint32_t)bpp + ty * (uint32_t)bpp;
        uint32_t add = ly->off + (tw >> 12) * mult;
        bool hf = (tw & 0x400) != 0;
        if (bpp == 1 && b == 0 && i + 8 <= n) {             // a whole 1-bit cell
            uint32_t g = vr[rowa & m];
            cell8(t + i, hf ? rev8(g) : g, colour_of(1, 1, ly->trans, add), colour_of(0, 1, ly->trans, add));
            i += 8;
        } else {
            for (; b < 8 && i < n; b++) {
                uint32_t tx = hf ? 7 - b : b;
                uint32_t bits = tx * (uint32_t)bpp;
                uint32_t val = (vr[(rowa + (bits >> 3)) & m] >> (8 - bpp - (bits & 7))) & vmask;
                t[i++] = colour_of(val, bpp, ly->trans, add);
            }
            b = 0;
        }
        if (++c == cols) c = 0;
    }
}

// PAIR: two pixels in one store, the first in the low half (little-endian;
// the M33 and the host both store unaligned words)
#define PIX uint8_t
#define PAIR uint16_t
#define COLOUR(v, i) ((uint8_t)(i))
#define NAME(f) f##_idx
#include "vdp_render_tmpl.h"
#undef PIX
#undef PAIR
#undef COLOUR
#undef NAME

#define PIX uint16_t
#define PAIR uint32_t
#define COLOUR(v, i) ((v)->pal565[(i)])
#define NAME(f) f##_565
#include "vdp_render_tmpl.h"
#undef PIX
#undef PAIR
#undef COLOUR
#undef NAME

void vdp_render_idx(const vdp_t *v, uint32_t sy, uint8_t *out) { render_idx(v, sy, out); }
void vdp_render_565(const vdp_t *v, uint32_t sy, uint16_t *out) { render_565(v, sy, out); }
