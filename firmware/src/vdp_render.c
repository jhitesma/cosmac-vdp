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

static inline uint32_t get16(const uint8_t *r, int a) { return r[a] | (uint32_t)r[a + 1] << 8; }

// A byte with its bits in reverse order (a tile flipped horizontally).
static inline uint32_t rev8(uint32_t g) {
    return (((g * 0x0802u) & 0x22110u) | ((g * 0x8020u) & 0x88440u)) * 0x10101u >> 16 & 0xFF;
}

// A word's bytes in reverse order.
#define BSWAP32(x) __builtin_bswap32(x)

// The 8 pixels of a tile row in w (8 x bpp bits, pixel 0 at the top) in
// reverse order (a tile flipped horizontally).
static inline uint32_t revpx(uint32_t w, uint32_t bpp) {
    if (bpp == 1) return rev8(w);
    if (bpp == 2) {
        w = (w & 0x00FF) << 8 | (w & 0xFF00) >> 8;
        w = (w & 0x0F0F) << 4 | (w & 0xF0F0) >> 4;
        return (w & 0x3333) << 2 | (w & 0xCCCC) >> 2;
    }
    w = BSWAP32(w);                                         // 4 bpp
    return (w & 0x0F0F0F0Fu) << 4 | (w & 0xF0F0F0F0u) >> 4;
}
#define REVPX(w, bpp) revpx((w), (bpp))

// The indices 0-511 mod 256: the index renderer's PALX (host tests only).
static const uint8_t idx512[512] = {
#define R16(b) b, b + 1, b + 2, b + 3, b + 4, b + 5, b + 6, b + 7, b + 8, b + 9, b + 10, b + 11, b + 12, b + 13, b + 14, b + 15
#define R256 R16(0), R16(16), R16(32), R16(48), R16(64), R16(80), R16(96), R16(112), R16(128), R16(144), \
             R16(160), R16(176), R16(192), R16(208), R16(224), R16(240)
    R256, R256
#undef R16
#undef R256
};

// PAIR: two pixels in one store, the first in the low half (little-endian;
// the M33 and the host both store unaligned words)
#define PIX uint8_t
#define PAIR uint16_t
#define COLOUR(v, i) ((uint8_t)(i))
#define COLOURX(v, i) ((uint8_t)(i))         // i < 512: the index mod 256
#define PALX(v) idx512                       // COLOURX's table: PALX(v)[i] == COLOURX(v, i)
#define NAME(f) f##_idx
#include "vdp_render_tmpl.h"
#undef PIX
#undef PAIR
#undef COLOUR
#undef COLOURX
#undef PALX
#undef NAME

#define PIX uint16_t
#define PAIR uint32_t
#define COLOUR(v, i) ((v)->pal565[(i)])
#define COLOURX(v, i) ((v)->pal565[(i)])     // i < 512: pal565 is there twice
#define PALX(v) ((v)->pal565)
#define NAME(f) f##_565
#include "vdp_render_tmpl.h"
#undef PIX
#undef PAIR
#undef COLOUR
#undef COLOURX
#undef PALX
#undef NAME

void vdp_render_idx(const vdp_t *v, uint32_t sy, uint8_t *out) { render_idx(v, sy, out, 3); }
void vdp_render_565(const vdp_t *v, uint32_t sy, uint16_t *out) { render_565(v, sy, out, 3); }
void vdp_render_565_layers(const vdp_t *v, uint32_t sy, uint16_t *out, uint32_t layers) {
    render_565(v, sy, out, layers);
}
