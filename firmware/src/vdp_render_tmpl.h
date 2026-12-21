// The body of the fast renderer (vdp_render.c), included once per output
// type: PIX the pixel type, PAIR two of them, COLOUR(v, i) palette index i as a PIX, NAME the
// function. No include guard on purpose.

#define NB (8 * sizeof(PIX))                    // bits in a pixel
static inline PAIR NAME(pair)(PIX a, PIX b) { return (PAIR)(a | (PAIR)b << NB); }
static inline void NAME(put2)(PIX *o, PAIR p) { memcpy(o, &p, sizeof p); }

// Direct paths: layer pixels straight into the line, no buffer between,
// two pixels a store where they can, one for each kind of layer (every
// type, bpp and scale; the costs are measured on the card by the scene
// bench, tools/scene-sweep.mjs, Q-27). The bitmap paths split the span into stretches
// that neither wrap at the layer's width nor at the end of VRAM, so the
// inner loops are pointer runs.

// n pixels of colour c
static void FAST(NAME(fill))(PIX *o, uint32_t n, PIX c) {
    PAIR p = NAME(pair)(c, c);
    uint32_t i = 0;
#pragma GCC unroll 4
    for (; i + 1 < n; i += 2) NAME(put2)(o + i, p);
    if (i < n) o[i] = c;
}

// 8 bpp bitmap, any horizontal scale: value = palette index, 0 transparent if set.
static void FAST(NAME(bm8))(const vdp_t *v, const vdp_layer_t *ly, uint32_t x, uint32_t y, PIX *o,
                            uint32_t n, uint32_t sh) {
    const uint8_t *vr = v->vram;
    const uint32_t m = v->mask, w = ly->width_px, row = ly->base + y * ly->stride;
    const bool tr = ly->trans;
    if (w == 1) {                               // one byte across the line (out2's copper bars)
        uint32_t c = vr[row & m];
        if (!tr || c) NAME(fill)(o, n, COLOUR(v, c));
        return;
    }
    if (sh == 1) {
        while (n) {
            uint32_t len = w - x < n ? w - x : n, a = (row + x) & m;
            if (len > m + 1 - a) len = m + 1 - a;
            const uint8_t *p = vr + a;
            if (tr) {
                for (uint32_t i = 0; i < len; i++) {
                    uint32_t c = p[i];
                    if (c) o[i] = COLOUR(v, c);
                }
            } else {
                uint32_t i = 0;
#pragma GCC unroll 4
                for (; i + 1 < len; i += 2) NAME(put2)(o + i, NAME(pair)(COLOUR(v, p[i]), COLOUR(v, p[i + 1])));
                if (i < len) o[i] = COLOUR(v, p[i]);
            }
            o += len;
            n -= len;
            if ((x += len) == w) x = 0;
        }
        return;
    }
    if (sh == 2) {                              // each layer pixel one doubled store (LIFE-4)
        while (n >= 2) {
            uint32_t len = w - x < n / 2 ? w - x : n / 2, a = (row + x) & m;
            if (len > m + 1 - a) len = m + 1 - a;
            const uint8_t *p = vr + a;
#pragma GCC unroll 4
            for (uint32_t i = 0; i < len; i++) {
                uint32_t c = p[i];
                if (!tr || c) {
                    PIX k = COLOUR(v, c);
                    NAME(put2)(o + 2 * i, NAME(pair)(k, k));
                }
            }
            o += 2 * len;
            n -= 2 * len;
            if ((x += len) == w) x = 0;
        }
        if (n) {
            uint32_t c = vr[(row + x) & m];
            if (!tr || c) o[0] = COLOUR(v, c);
        }
        return;
    }
    // each layer pixel sh wide (4, 8 or 16): sh / 2 doubled stores
#define BM8_RUNS(S)                                                         \
    for (uint32_t i = 0; i < len; i++) {                                    \
        uint32_t c = p[i];                                                  \
        if (tr && !c) continue;                                             \
        PIX k = COLOUR(v, c);                                               \
        PAIR pp = NAME(pair)(k, k);                                         \
        for (uint32_t j = 0; j < (S); j += 2) NAME(put2)(o + (S) * i + j, pp); \
    }
    while (n >= sh) {
        uint32_t len = w - x < n / sh ? w - x : n / sh, a = (row + x) & m;
        if (len > m + 1 - a) len = m + 1 - a;
        const uint8_t *p = vr + a;
        switch (sh) {
        case 4: BM8_RUNS(4) break;
        case 8: BM8_RUNS(8) break;
        default: BM8_RUNS(16) break;
        }
        o += sh * len;
        n -= sh * len;
        if ((x += len) == w) x = 0;
    }
#undef BM8_RUNS
    if (n) {                                    // the last one, cut by the window's edge
        uint32_t c = vr[(row + x) & m];
        if (!tr || c) NAME(fill)(o, n, COLOUR(v, c));
    }
}

// Whole bytes of a 1, 2 or 4 bpp bitmap at scale SC (2, 4, 8 or 16; PPN
// pixels a nibble; both constants: each its own loop the compiler keeps in
// registers, see tilen). A byte whose pixels are all drawn is two table
// loads and its stores; a transparent layer skips a zero byte and goes
// pixel by pixel through a byte with some pixels 0. Returns o past them.
#define BMSN_LOOP(PPN, SC)                                                          \
    for (const uint8_t *pe = p + nb; p < pe; o += 2 * (PPN) * (SC)) {               \
        uint32_t b = *p++, h = b >> 4, l = b & 15;                                  \
        if (tr) {                                                                   \
            if (!b) continue;                                                       \
            if ((drawn[h] & drawn[l]) != all) {                                     \
                for (uint32_t j = 0; j < (PPN); j++) {                              \
                    if (drawn[h] >> j & 1)                                          \
                        for (uint32_t t = 0; t < (SC); t += 2) NAME(put2)(o + (SC) * j + t, nt[h][j]); \
                    if (drawn[l] >> j & 1)                                          \
                        for (uint32_t t = 0; t < (SC); t += 2) NAME(put2)(o + (SC) * ((PPN) + j) + t, nt[l][j]); \
                }                                                                   \
                continue;                                                           \
            }                                                                       \
        }                                                                           \
        const PAIR *pa = nt[h], *pc = nt[l];                                        \
        for (uint32_t j = 0; j < (PPN); j++)                                        \
            for (uint32_t t = 0; t < (SC); t += 2) NAME(put2)(o + (SC) * j + t, pa[j]); \
        for (uint32_t j = 0; j < (PPN); j++)                                        \
            for (uint32_t t = 0; t < (SC); t += 2) NAME(put2)(o + (SC) * ((PPN) + j) + t, pc[j]); \
    }
#define BMSN_PPN(SC)                                                                \
    switch (ppn) {                                                                  \
    case 1: BMSN_LOOP(1, SC) break;                                                 \
    case 2: BMSN_LOOP(2, SC) break;                                                 \
    default: BMSN_LOOP(4, SC) break;                                                \
    }

static PIX *FAST(NAME(bmsn))(PIX *o, const uint8_t *p, uint32_t nb, uint32_t ppn, uint32_t S, bool tr,
                             const PAIR (*nt)[4], const uint8_t *drawn, uint32_t all) {
    switch (S) {
    case 2: BMSN_PPN(2) break;
    case 4: BMSN_PPN(4) break;
    default: BMSN_PPN(S) break;                 // x8, x16: few pixels; RAM is short
    }
    return o;
}
#undef BMSN_LOOP
#undef BMSN_PPN

// 1, 2 or 4 bpp bitmap, each layer pixel S screen pixels wide (S = 2, 4, 8
// or 16): out2's starfield, ship and vector balls. Whole bytes a nibble at
// a time from a table built per call: the nibble's layer pixels as doubled
// stores, and which of them are drawn (a transparent layer skips value 0,
// and a zero byte costs one test). A partial byte at either end of a
// stretch goes pixel by pixel.
static void FAST(NAME(bms))(const vdp_t *v, const vdp_layer_t *ly, uint32_t x, uint32_t y, PIX *o,
                            uint32_t n, const uint32_t S) {
    const uint8_t *vr = v->vram;
    const uint32_t m = v->mask, w = ly->width_px, row = ly->base + y * ly->stride;
    const uint32_t bpp = (uint32_t)ly->bpp, ppb = 8 / bpp, ppn = 4 / bpp, vmask = (1u << bpp) - 1;
    const bool tr = ly->trans;
    PAIR dbl[16];
    for (uint32_t i = 0; i <= vmask; i++) {
        PIX c = COLOUR(v, (i + ly->off) & 0xFF);
        dbl[i] = NAME(pair)(c, c);
    }
    PAIR nt[16][4];                                         // a nibble's pixels, first one first
    uint8_t drawn[16];                                      // bit j: pixel j is drawn
    for (uint32_t h = 0; h < 16; h++) {
        drawn[h] = 0;
        for (uint32_t j = 0; j < ppn; j++) {
            uint32_t val = (h >> (4 - bpp * (j + 1))) & vmask;
            nt[h][j] = dbl[val];
            if (!tr || val) drawn[h] |= (uint8_t)(1u << j);
        }
    }
    const uint32_t all = (1u << ppn) - 1;
    while (n) {
        uint32_t need = (n + S - 1) / S;                        // layer pixels to the line's end
        uint32_t len = w - x < need ? w - x : need, a = (row + x / ppb) & m;
        uint32_t room = (m + 1 - a) * ppb - x % ppb;            // pixels before VRAM wraps
        if (len > room) len = room;
        const uint8_t *p = vr + a;
        uint32_t i = 0, k = x % ppb;                            // pixel within the byte
        if (k) {                                                // a partial byte first
            uint32_t b = *p++;
            for (; k < ppb && i < len; k++, i++) {
                uint32_t val = (b >> (8 - bpp - k * bpp)) & vmask, r = S < n ? S : n;
                if (!tr || val)
                    for (uint32_t j = 0; j < r; j++) o[j] = (PIX)dbl[val];
                o += r;
                n -= r;
            }
        }
        uint32_t nb = (len - i) / ppb, fit = n / (ppb * S);     // whole bytes, each drawn whole
        if (nb > fit) nb = fit;
        o = NAME(bmsn)(o, p, nb, ppn, S, tr, (const PAIR (*)[4])nt, drawn, all);
        p += nb;
        i += nb * ppb;
        n -= nb * ppb * S;
        while (i < len) {                                       // a partial byte last, cut at the line's end
            uint32_t b = *p++;
            for (k = 0; k < ppb && i < len; k++, i++) {
                uint32_t val = (b >> (8 - bpp - k * bpp)) & vmask, r = S < n ? S : n;
                if (!tr || val)
                    for (uint32_t j = 0; j < r; j++) o[j] = (PIX)dbl[val];
                o += r;
                n -= r;
            }
        }
        if ((x += len) == w) x = 0;
    }
}

// 4 bpp bitmap at scale 1 (ReGIS): two pixels a byte, high nibble first.
static void FAST(NAME(bm4))(const vdp_t *v, const vdp_layer_t *ly, uint32_t x, uint32_t y, PIX *o,
                            uint32_t n) {
    const uint8_t *vr = v->vram;
    const uint32_t m = v->mask, w = ly->width_px, row = ly->base + y * ly->stride;
    const bool tr = ly->trans;
    PIX col[16];
    for (uint32_t i = 0; i < 16; i++) col[i] = COLOUR(v, (i + ly->off) & 0xFF);
    // both pixels of a byte in one load: a table per core, rebuilt only when
    // the 16 colours change (each core draws lines on its own)
    static struct { PIX col[16]; bool ok; PAIR two[256]; } cache[2];
    PAIR *two = cache[CORE()].two;
    if (!tr && (!cache[CORE()].ok || memcmp(cache[CORE()].col, col, sizeof col))) {
        for (uint32_t i = 0; i < 256; i++) two[i] = NAME(pair)(col[i >> 4], col[i & 15]);
        memcpy(cache[CORE()].col, col, sizeof col);
        cache[CORE()].ok = true;
    }
    while (n) {
        uint32_t len = w - x < n ? w - x : n, a = (row + (x >> 1)) & m;
        uint32_t room = (m + 1 - a) * 2 - (x & 1);              // pixels before VRAM wraps
        if (len > room) len = room;
        const uint8_t *p = vr + a;
        uint32_t i = 0;
        if (x & 1) {
            uint32_t c = *p++ & 15;
            if (!tr || c) o[0] = col[c];
            i = 1;
        }
        if (tr) {
            for (; i + 1 < len; i += 2) {
                uint32_t b = *p++;
                if (!b) continue;
                if (b >> 4) o[i] = col[b >> 4];
                if (b & 15) o[i + 1] = col[b & 15];
            }
        } else {
#pragma GCC unroll 4
            for (; i + 1 < len; i += 2) NAME(put2)(o + i, two[*p++]);
        }
        if (i < len) {
            uint32_t c = *p >> 4;
            if (!tr || c) o[i] = col[c];
        }
        o += len;
        n -= len;
        if ((x += len) == w) x = 0;
    }
}

// 1 or 2 bpp bitmap at scale 1 (Tek): whole bytes a nibble at a time from
// a table built per call (a nibble's pixels as pairs: 2 bpp one, 1 bpp
// two), as bms; a zero byte of a transparent layer is skipped whole, and a
// byte with some pixels 0 goes pixel by pixel, as does a partial byte at
// either end of a stretch.
#define BMLOW_LOOP(PPN)                                                             \
    for (const uint8_t *pe = p + nb; p < pe; o += 2 * (PPN)) {                      \
        uint32_t b = *p++, h = b >> 4, l = b & 15;                                  \
        if (tr) {                                                                   \
            if (!b) continue;                                                       \
            if ((drawn[h] & drawn[l]) != all) {                                     \
                for (uint32_t j = 0; j < 2 * (PPN); j++) {                          \
                    uint32_t c = (b >> (8 - bpp - j * bpp)) & vmask;                \
                    if (c) o[j] = col[c];                                           \
                }                                                                   \
                continue;                                                           \
            }                                                                       \
        }                                                                           \
        for (uint32_t j = 0; j < (PPN) / 2; j++) NAME(put2)(o + 2 * j, nt[h][j]);   \
        for (uint32_t j = 0; j < (PPN) / 2; j++) NAME(put2)(o + (PPN) + 2 * j, nt[l][j]); \
    }

static void FAST(NAME(bmlow))(const vdp_t *v, const vdp_layer_t *ly, uint32_t x, uint32_t y, PIX *o,
                              uint32_t n) {
    const uint8_t *vr = v->vram;
    const uint32_t m = v->mask, w = ly->width_px, row = ly->base + y * ly->stride;
    const uint32_t bpp = (uint32_t)ly->bpp, ppb = 8 / bpp, ppn = 4 / bpp, vmask = (1u << bpp) - 1;
    const bool tr = ly->trans;
    PIX col[4];
    for (uint32_t i = 0; i <= vmask; i++) col[i] = COLOUR(v, (i + ly->off) & 0xFF);
    PAIR nt[16][2];
    uint8_t drawn[16];
    for (uint32_t h = 0; h < 16; h++) {
        uint32_t px[4];
        drawn[h] = 0;
        for (uint32_t j = 0; j < ppn; j++) {
            px[j] = (h >> (4 - bpp * (j + 1))) & vmask;
            if (!tr || px[j]) drawn[h] |= (uint8_t)(1u << j);
        }
        for (uint32_t j = 0; j < ppn / 2; j++) nt[h][j] = NAME(pair)(col[px[2 * j]], col[px[2 * j + 1]]);
    }
    const uint32_t all = (1u << ppn) - 1;
    while (n) {
        uint32_t len = w - x < n ? w - x : n, a = (row + x / ppb) & m;
        uint32_t room = (m + 1 - a) * ppb - x % ppb;
        if (len > room) len = room;
        const uint8_t *p = vr + a;
        PIX *oe = o + len;
        uint32_t i = 0, k = x % ppb;                            // pixel within the byte
        if (k) {                                                // a partial byte first
            uint32_t b = *p++;
            for (; k < ppb && i < len; k++, i++, o++) {
                uint32_t c = (b >> (8 - bpp - k * bpp)) & vmask;
                if (!tr || c) *o = col[c];
            }
        }
        uint32_t nb = (len - i) / ppb;
        if (ppn == 4) { BMLOW_LOOP(4) } else { BMLOW_LOOP(2) }
        i += nb * ppb;
        if (i < len) {                                          // a partial byte last
            uint32_t b = *p;
            for (k = 0; i < len; k++, i++, o++) {
                uint32_t c = (b >> (8 - bpp - k * bpp)) & vmask;
                if (!tr || c) *o = col[c];
            }
        }
        o = oe;
        n -= len;
        if ((x += len) == w) x = 0;
    }
}
#undef BMLOW_LOOP

// Text at scale 1: per character a glyph byte, its two colours, 8 pixels.
static void FAST(NAME(text))(const vdp_t *v, const vdp_layer_t *ly, uint32_t x, uint32_t y, PIX *o,
                             uint32_t n) {
    const uint8_t *vr = v->vram;
    const uint32_t m = v->mask, ch = (uint32_t)ly->cell_h, cols = ly->width_px >> 3;
    const uint32_t erow = ly->base + y / ch * ly->stride, pat = ly->pattern + y % ch;
    const bool tr = ly->trans;
    uint32_t c = x >> 3, b = x & 7;
    uint32_t last = 0x10000;                                    // the attribute tbl is for
    PAIR tbl[4] = {0, 0, 0, 0};                                 // two pixels by their glyph bits
    // the row's cells and the font as plain pointers when neither wraps at
    // the end of VRAM (they always fit on the real screens)
    const bool flat = erow + cols * 2 <= m + 1 && pat + 255 * ch < m + 1;
    const uint8_t *cells = vr + (erow & m), *font = vr + (pat & m);
    while (n) {
        if (flat && b == 0 && n >= 8) {
            // whole cells up to the line's end or the row's wrap: the tight loop
            uint32_t nch = n / 8 < cols - c ? n / 8 : cols - c;
            const uint8_t *cp = cells + c * 2;
            PIX *oe = o + nch * 8;
            for (; o < oe; o += 8, cp += 2) {
                uint32_t attr = cp[1], g = font[cp[0] * ch];
                if (attr != last) {
                    uint32_t fn = attr & 15, bn = attr >> 4;
                    if (tr && !bn) {                            // background transparent (text over a picture)
                        if (fn && g) {                          // a blank cell costs only this test
                            PIX fg = COLOUR(v, (ly->off + fn) & 0xFF);
                            for (uint32_t j = 0; j < 8; j++)
                                if ((g << j) & 0x80) o[j] = fg;
                        }
                        continue;
                    }
                    if (tr && !fn) {                            // foreground transparent
                        PIX bg = COLOUR(v, (ly->off + bn) & 0xFF);
                        for (uint32_t j = 0; j < 8; j++)
                            if (!((g << j) & 0x80)) o[j] = bg;
                        continue;
                    }
                    PIX fg = COLOUR(v, (ly->off + fn) & 0xFF), bg = COLOUR(v, (ly->off + bn) & 0xFF);
                    tbl[0] = NAME(pair)(bg, bg);
                    tbl[1] = NAME(pair)(bg, fg);
                    tbl[2] = NAME(pair)(fg, bg);
                    tbl[3] = NAME(pair)(fg, fg);
                    last = attr;
                }
                NAME(put2)(o, tbl[(g >> 6) & 3]);
                NAME(put2)(o + 2, tbl[(g >> 4) & 3]);
                NAME(put2)(o + 4, tbl[(g >> 2) & 3]);
                NAME(put2)(o + 6, tbl[g & 3]);
            }
            n -= nch * 8;
            if ((c += nch) == cols) c = 0;
            continue;
        }
        uint32_t code, attr, g;
        if (flat) {
            code = cells[c * 2];
            attr = cells[c * 2 + 1];
            g = (uint32_t)font[code * ch] << b;                 // bit 7: the first pixel drawn
        } else {
            uint32_t e = erow + c * 2;
            code = vr[e & m];
            attr = vr[(e + 1) & m];
            g = (uint32_t)vr[(pat + code * ch) & m] << b;
        }
        uint32_t fn = attr & 15, bn = attr >> 4;
        bool fo = !tr || fn, bo = !tr || bn;                    // opaque?
        uint32_t k = 8 - b < n ? 8 - b : n;
        if (fo && bo && k == 8) {                               // a whole cell: four pairs
            if (attr != last) {
                PIX fg = COLOUR(v, (ly->off + fn) & 0xFF), bg = COLOUR(v, (ly->off + bn) & 0xFF);
                tbl[0] = NAME(pair)(bg, bg);
                tbl[1] = NAME(pair)(bg, fg);
                tbl[2] = NAME(pair)(fg, bg);
                tbl[3] = NAME(pair)(fg, fg);
                last = attr;
            }
            NAME(put2)(o, tbl[(g >> 6) & 3]);
            NAME(put2)(o + 2, tbl[(g >> 4) & 3]);
            NAME(put2)(o + 4, tbl[(g >> 2) & 3]);
            NAME(put2)(o + 6, tbl[g & 3]);
        } else if (fo && bo) {
            PIX fg = COLOUR(v, (ly->off + fn) & 0xFF), bg = COLOUR(v, (ly->off + bn) & 0xFF);
            for (uint32_t j = 0; j < k; j++) o[j] = (g << j) & 0x80 ? fg : bg;
        } else if (fo) {
            if (g & 0xFF) {
                PIX fg = COLOUR(v, (ly->off + fn) & 0xFF);
                for (uint32_t j = 0; j < k; j++)
                    if ((g << j) & 0x80) o[j] = fg;
            }
        } else if (bo) {
            PIX bg = COLOUR(v, (ly->off + bn) & 0xFF);
            for (uint32_t j = 0; j < k; j++)
                if (!((g << j) & 0x80)) o[j] = bg;
        }
        o += k;
        n -= k;
        b = 0;
        if (++c == cols) c = 0;
    }
}

// Tiles, any bpp and scale. Per tile: its map word,
// then its pattern row read whole (rows are aligned: bpp bytes at a
// multiple of bpp from a 256-byte boundary) into w, pixel 0 in the top
// bits (8 bpp: two words, a and b, pixel 0 in a's low byte), and its 8
// pixels through the palette with the tile's bank. On this card a taken
// branch costs several cycles and so does a store to an array, so each
// loop has its bpp or its scale as a constant, keeps everything in
// registers and has no branch per pixel where the row is all drawn (a
// transparent row with a 0 pixel goes pixel by pixel). A tile cut by the
// window's edge or the scroll goes pixel by pixel too.
#define TILE_ROW(BPP)                                                               \
    uint32_t ty = tw & 0x800 ? 7 - ty0 : ty0;                                       \
    uint32_t rowa = (pat + (tw & 0x3FF) * 8 * (BPP) + ty * (BPP)) & m;              \
    uint32_t add = (BPP) == 8 ? 0 : off + ((tw >> 12) << (BPP));   /* < 496: COLOURX */      \
    const bool hf = (tw & 0x400) != 0;                                              \
    uint32_t w = 0, a8 = 0, b8 = 0;                                                 \
    if ((BPP) == 8) {                                                               \
        memcpy(&a8, vr + rowa, 4);                                                  \
        memcpy(&b8, vr + rowa + 4, 4);                                              \
        if (hf) { uint32_t t8 = a8; a8 = BSWAP32(b8); b8 = BSWAP32(t8); }           \
    } else {                                                                        \
        if ((BPP) == 4) { memcpy(&w, vr + rowa, 4); w = BSWAP32(w); }               \
        else if ((BPP) == 2) w = (uint32_t)vr[rowa] << 8 | vr[rowa + 1];            \
        else if ((BPP) == 1) w = vr[rowa];                                          \
        else for (uint32_t k = 0; k < (BPP); k++) w = w << 8 | vr[rowa + k];        \
        if (hf) w = REVPX(w, BPP);                                                  \
    }
#define TILE_HEAD(BPP)                                                              \
    uint32_t e = erow + c * 2;                                                      \
    uint32_t tw = vr[e & m] | (uint32_t)vr[(e + 1) & m] << 8;                       \
    TILE_ROW(BPP)

// pixel j (0-7) of the row: a palette index before the bank, 0 transparent
#define TILE_PX(BPP, j) ((BPP) == 8 ? (((j) < 4 ? a8 >> 8 * (j) : b8 >> 8 * ((j) - 4)) & 0xFF) \
                                    : (w >> (7 - (j)) * (BPP) & ((1u << (BPP)) - 1)))
// some pixel of the row is 0
#define TILE_GAP(BPP) ((BPP) == 8 ? ((((a8 - 0x01010101u) & ~a8) | ((b8 - 0x01010101u) & ~b8)) & 0x80808080u) != 0 \
                     : (BPP) == 4 ? (((w - 0x11111111u) & ~w & 0x88888888u) != 0)          \
                     : (BPP) == 2 ? (((w - 0x5555u) & ~w & 0xAAAAu) != 0) : (w != 0xFF))

#define TILE_PART(BPP)                                                              \
    for (; b < 8 && n; b++) {                                                       \
        uint32_t val = TILE_PX(BPP, b), r = S < n ? S : n;                          \
        if (!tr || val) {                                                           \
            PIX c0 = COLOURX(v, val + add);                                 \
            for (uint32_t j = 0; j < r; j++) o[j] = c0;                             \
        }                                                                           \
        o += r;                                                                     \
        n -= r;                                                                     \
    }

// One whole tile at scale 1 from its map word tw (any BPP): a pixel
// is its field and one load from its bank's colours (pt).
#define TILE1_BODY(BPP)                                                             \
    {                                                                               \
        TILE_ROW(BPP)                                                               \
        const PIX *pt = PALX(v) + add;                                              \
        if (tr && (BPP == 8 ? !(a8 | b8) : !w)) {}                                  \
        else if (!tr || !TILE_GAP(BPP)) {                                           \
            for (uint32_t j = 0; j < 8; j += 2)                                     \
                NAME(put2)(o + j, NAME(pair)(pt[TILE_PX(BPP, j)], pt[TILE_PX(BPP, j + 1)])); \
        } else {                        /* a gap: pixel by pixel (reading back what is under */ \
            for (uint32_t j = 0; j < 8; j++) {  /* them to avoid the branches measured slower) */ \
                uint32_t val = TILE_PX(BPP, j);                                     \
                if (val) o[j] = pt[val];                                            \
            }                                                                       \
        }                                                                           \
        o += 8;                                                                     \
    }

// scale 1, any BPP: a partial tile first, then runs of whole tiles
// walking the map with a pointer (up to the row's wrap or the end of
// VRAM), then a partial one last
#define TILE1_LOOP(BPP)                                                             \
    while (n) {                                                                     \
        if (b || n < 8) {                                                           \
            TILE_HEAD(BPP)                                                          \
            TILE_PART(BPP)                                                          \
        } else {                                                                    \
            uint32_t e0 = (erow + c * 2) & m, run = cols - c;                       \
            if (run > n / 8) run = n / 8;                                           \
            if (e0 + 2 * run > m + 1) run = (m + 1 - e0) / 2;                       \
            if (!run) {                                     /* the map word straddles the end of VRAM */ \
                uint32_t tw = vr[e0] | (uint32_t)vr[(e0 + 1) & m] << 8;             \
                TILE1_BODY(BPP)                                                     \
                n -= 8;                                                             \
                run = 1;                                                            \
            } else {                                                                \
                const uint8_t *mp = vr + e0, *me = mp + 2 * run;                    \
                for (; mp < me; mp += 2) {                                          \
                    uint32_t tw = mp[0] | (uint32_t)mp[1] << 8;                     \
                    TILE1_BODY(BPP)                                                 \
                }                                                                   \
                n -= 8 * run;                                                       \
            }                                                                       \
            c += run - 1;                                                           \
        }                                                                           \
        b = 0;                                                                      \
        if (++c == cols) c = 0;                                                     \
    }

// scale SC (2, 4, 8 or 16), any bpp: each pixel SC / 2 doubled stores
#define TILES_LOOP(SC)                                                              \
    while (n) {                                                                     \
        TILE_HEAD(bpp)                                                              \
        if (b == 0 && n >= 8 * (SC)) {                                              \
            if (!(tr && (bpp == 8 ? !(a8 | b8) : !w)))                              \
                for (uint32_t j = 0; j < 8; j++) {                                  \
                    uint32_t val = TILE_PX(bpp, j);                                 \
                    if (tr && !val) continue;                                       \
                    PIX c0 = COLOURX(v, val + add);                         \
                    PAIR pp = NAME(pair)(c0, c0);                                   \
                    for (uint32_t t = 0; t < (SC); t += 2) NAME(put2)(o + (SC) * j + t, pp); \
                }                                                                   \
            o += 8 * (SC);                                                          \
            n -= 8 * (SC);                                                          \
        } else TILE_PART(bpp)                                                       \
        b = 0;                                                                      \
        if (++c == cols) c = 0;                                                     \
    }

static void FAST(NAME(tilen))(const vdp_t *v, const vdp_layer_t *ly, uint32_t x, uint32_t y, PIX *o,
                              uint32_t n, const uint32_t S) {
    const uint8_t *vr = v->vram;
    const uint32_t m = v->mask, cols = ly->width_px >> 3, ty0 = y & 7, pat = ly->pattern, off = ly->off;
    const uint32_t erow = ly->base + (y >> 3) * ly->stride, bpp = (uint32_t)ly->bpp;
    const bool tr = ly->trans;
    uint32_t c = x >> 3, b = x & 7;
    switch (S) {
    case 1:
        switch (bpp) {
        case 1: TILE1_LOOP(1) break;
        case 2: TILE1_LOOP(2) break;
        case 4: TILE1_LOOP(4) break;
        default: TILE1_LOOP(8) break;
        }
        break;
    case 2: TILES_LOOP(2) break;
    case 4: TILES_LOOP(4) break;
    default: TILES_LOOP(S) break;               // x8, x16: few tiles; RAM is short
    }
}
#undef TILE_HEAD
#undef TILE_ROW
#undef TILE1_BODY
#undef TILE_PX
#undef TILE_GAP
#undef TILE_PART
#undef TILE1_LOOP
#undef TILES_LOOP

// Text at scale 2 or more: per character its glyph row and two colours,
// each glyph pixel SC screen pixels wide (SC / 2 doubled stores, chosen
// without a branch where both colours are drawn; SC a constant in each
// loop: see tilen). A transparent half is skipped pixel by pixel; a
// character cut by the window's edge or the scroll goes pixel by pixel.
#define TEXTS_LOOP(SC)                                                              \
    while (n) {                                                                     \
        uint32_t e = erow + c * 2;                                                  \
        uint32_t code = vr[e & m], attr = vr[(e + 1) & m];                          \
        uint32_t g = vr[(pat + code * ch) & m];                                     \
        uint32_t fn = attr & 15, bn = attr >> 4;                                    \
        bool fo = !tr || fn, bo = !tr || bn;                                        \
        PIX fg = COLOUR(v, (ly->off + fn) & 0xFF), bg = COLOUR(v, (ly->off + bn) & 0xFF); \
        if (b == 0 && n >= 8 * (SC)) {                                              \
            PAIR fp = NAME(pair)(fg, fg), bp = NAME(pair)(bg, bg);                  \
            if (fo && bo) {                                                         \
                for (uint32_t j = 0; j < 8; j++) {                                  \
                    PAIR pp = (g << j) & 0x80 ? fp : bp;                            \
                    for (uint32_t t = 0; t < (SC); t += 2) NAME(put2)(o + (SC) * j + t, pp); \
                }                                                                   \
            } else if (fo || bo) {                                                  \
                for (uint32_t j = 0; j < 8; j++) {                                  \
                    bool on = (g << j) & 0x80;                                      \
                    if (on ? !fo : !bo) continue;                                   \
                    PAIR pp = on ? fp : bp;                                         \
                    for (uint32_t t = 0; t < (SC); t += 2) NAME(put2)(o + (SC) * j + t, pp); \
                }                                                                   \
            }                                                                       \
            o += 8 * (SC);                                                          \
            n -= 8 * (SC);                                                          \
        } else {                                                                    \
            for (; b < 8 && n; b++) {                                               \
                uint32_t r = (SC) < n ? (SC) : n;                                   \
                bool on = (g << b) & 0x80;                                          \
                if (on ? fo : bo)                                                   \
                    for (uint32_t j = 0; j < r; j++) o[j] = on ? fg : bg;           \
                o += r;                                                             \
                n -= r;                                                             \
            }                                                                       \
        }                                                                           \
        b = 0;                                                                      \
        if (++c == cols) c = 0;                                                     \
    }

static void FAST(NAME(texts))(const vdp_t *v, const vdp_layer_t *ly, uint32_t x, uint32_t y, PIX *o,
                              uint32_t n, const uint32_t S) {
    const uint8_t *vr = v->vram;
    const uint32_t m = v->mask, ch = (uint32_t)ly->cell_h, cols = ly->width_px >> 3;
    const uint32_t erow = ly->base + y / ch * ly->stride, pat = ly->pattern + y % ch;
    const bool tr = ly->trans;
    uint32_t c = x >> 3, b = x & 7;
    switch (S) {
    case 2: TEXTS_LOOP(2) break;
    case 4: TEXTS_LOOP(4) break;
    default: TEXTS_LOOP(S) break;               // x8, x16: few characters; RAM is short
    }
}
#undef TEXTS_LOOP

static void FAST(NAME(render))(const vdp_t *v, uint32_t sy, PIX *out, uint32_t lm) {
    const uint8_t *a = v->active;
    PIX back = COLOUR(v, a[R_BACKDROP]);
    uint32_t wxo = get16(a, R_WINDOW), wyo = get16(a, R_WINDOW + 2);
    uint32_t ww = get16(a, R_WINDOW + 4), wh = get16(a, R_WINDOW + 6);
    if (!(v->regs[R_CTRL] & CTRL_DISPLAY) || sy < wyo || sy - wyo >= wh || wxo >= VDP_W || ww == 0) {
        NAME(fill)(out, VDP_W, back);
        return;
    }
    uint32_t wy = sy - wyo;
    uint32_t x0 = wxo, x1 = wxo + ww < VDP_W ? wxo + ww : VDP_W;   // screen span of the window
    uint32_t n = x1 - x0;
    vdp_layer_t l0, l1;
    bool h1 = (lm & 2) && vdp_layer(v, R_L1, ww, wh, &l1);             // lm: the layers to draw
    bool h0 = (lm & 1) && !(h1 && !l1.trans) && vdp_layer(v, R_L0, ww, wh, &l0);   // an opaque L1 hides L0
    // the backdrop: outside the window, and inside it unless the bottom layer is opaque
    const vdp_layer_t *bottom = h0 ? &l0 : h1 ? &l1 : NULL;
    NAME(fill)(out, x0, back);
    NAME(fill)(out + x1, VDP_W - x1, back);
    if (!bottom || bottom->trans) NAME(fill)(out + x0, n, back);
    for (int k = 0; k < 2; k++) {
        const vdp_layer_t *ly = k == 0 ? &l0 : &l1;
        if (!(k == 0 ? h0 : h1)) continue;
        uint32_t sh = (uint32_t)ly->sh;
        // the window starts on screen (wxo < 640), so its first pixel is
        // window x 0: whole layer pixels from the left edge
        uint32_t x = ly->sx % ly->width_px;
        uint32_t y = (wy / (uint32_t)ly->sv + ly->sy) % ly->height_px;
        PIX *o = out + x0;
        if (ly->kind == 1 && ly->bpp == 8) NAME(bm8)(v, ly, x, y, o, n, sh);
        else if (ly->kind == 1 && sh == 1 && ly->bpp == 4) NAME(bm4)(v, ly, x, y, o, n);
        else if (ly->kind == 1 && sh == 1) NAME(bmlow)(v, ly, x, y, o, n);
        else if (ly->kind == 1) NAME(bms)(v, ly, x, y, o, n, sh);
        else if (ly->kind == 2 && sh == 1) NAME(text)(v, ly, x, y, o, n);
        else if (ly->kind == 2) NAME(texts)(v, ly, x, y, o, n, sh);
        else NAME(tilen)(v, ly, x, y, o, n, sh);
    }
}
#undef NB
