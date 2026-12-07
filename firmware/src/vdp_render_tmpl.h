// The body of the fast renderer (vdp_render.c), included once per output
// type: PIX the pixel type, PAIR two of them, COLOUR(v, i) palette index i as a PIX, NAME the
// function. No include guard on purpose.

static void FAST(NAME(expand))(PIX *o, const uint16_t *t, uint32_t n, uint32_t sh, uint32_t phase,
                         const vdp_t *v) {
    (void)v;
    if (sh == 1) {
        for (uint32_t i = 0; i < n; i++) {
            uint16_t p = t[i];
            if (!(p & TRANSPARENT)) o[i] = COLOUR(v, p);
        }
        return;
    }
    uint32_t run = sh - phase;
    while (n) {
        uint32_t r = run < n ? run : n;
        uint16_t p = *t++;
        if (!(p & TRANSPARENT)) {
            PIX c = COLOUR(v, p);
            for (uint32_t j = 0; j < r; j++) o[j] = c;
        }
        o += r;
        n -= r;
        run = sh;
    }
}

// Direct paths: layer pixels straight into the line, no buffer between,
// two pixels a store where they can. They cover the modes the card spends
// its time in (text at scale 1, bitmaps); tiles and scaled text or sub-byte
// bitmaps go through fetch and expand. Each splits the span into stretches
// that neither wrap at the layer's width nor at the end of VRAM, so the
// inner loops are pointer runs.

#define NB (8 * sizeof(PIX))                    // bits in a pixel
static inline PAIR NAME(pair)(PIX a, PIX b) { return (PAIR)(a | (PAIR)b << NB); }
static inline void NAME(put2)(PIX *o, PAIR p) { memcpy(o, &p, sizeof p); }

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
    while (n) {                                 // each layer pixel sh wide (the window starts at 0)
        uint32_t r = sh < n ? sh : n, c = vr[(row + x) & m];
        if (!tr || c) NAME(fill)(o, r, COLOUR(v, c));
        o += r;
        n -= r;
        if (++x == w) x = 0;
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

// 1 or 2 bpp bitmap at scale 1 (Tek): a zero byte of a transparent layer
// is skipped whole.
static void FAST(NAME(bmlow))(const vdp_t *v, const vdp_layer_t *ly, uint32_t x, uint32_t y, PIX *o,
                              uint32_t n) {
    const uint8_t *vr = v->vram;
    const uint32_t m = v->mask, w = ly->width_px, row = ly->base + y * ly->stride;
    const uint32_t bpp = (uint32_t)ly->bpp, ppb = 8 / bpp, vmask = (1u << bpp) - 1;
    const bool tr = ly->trans;
    PIX col[4];
    for (uint32_t i = 0; i <= vmask; i++) col[i] = COLOUR(v, (i + ly->off) & 0xFF);
    while (n) {
        uint32_t len = w - x < n ? w - x : n, a = (row + x / ppb) & m;
        uint32_t room = (m + 1 - a) * ppb - x % ppb;
        if (len > room) len = room;
        const uint8_t *p = vr + a;
        uint32_t i = 0, k = x % ppb;                            // pixel within the byte
        while (i < len) {
            uint32_t b = *p++;
            if (tr && !b) {                                     // nothing to draw in this byte
                i += ppb - k;
                k = 0;
                continue;
            }
            for (; k < ppb && i < len; k++, i++) {
                uint32_t c = (b >> (8 - bpp - k * bpp)) & vmask;
                if (!tr || c) o[i] = col[c];
            }
            k = 0;
        }
        o += len;
        n -= len;
        if ((x += len) == w) x = 0;
    }
}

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

static void FAST(NAME(render))(const vdp_t *v, uint32_t sy, PIX *out) {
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
    bool h1 = vdp_layer(v, R_L1, ww, wh, &l1);
    bool h0 = !(h1 && !l1.trans) && vdp_layer(v, R_L0, ww, wh, &l0);   // an opaque L1 hides L0
    // the backdrop: outside the window, and inside it unless the bottom layer is opaque
    const vdp_layer_t *bottom = h0 ? &l0 : h1 ? &l1 : NULL;
    NAME(fill)(out, x0, back);
    NAME(fill)(out + x1, VDP_W - x1, back);
    if (!bottom || bottom->trans) NAME(fill)(out + x0, n, back);
    uint16_t tmp[VDP_W + 1];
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
        else if (ly->kind == 2 && sh == 1) NAME(text)(v, ly, x, y, o, n);
        else {
            fetch(v, ly, x, y, (n + sh - 1) / sh, tmp);
            NAME(expand)(o, tmp, n, sh, 0, v);
        }
    }
}
#undef NB
