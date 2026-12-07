// The body of the fast renderer (vdp_render.c), included once per output
// type: PIX the pixel type, COLOUR(v, i) palette index i as a PIX, NAME the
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

static void FAST(NAME(render))(const vdp_t *v, uint32_t sy, PIX *out) {
    const uint8_t *a = v->active;
    PIX back = COLOUR(v, a[R_BACKDROP]);
    for (int i = 0; i < VDP_W; i++) out[i] = back;
    uint32_t wxo = get16(a, R_WINDOW), wyo = get16(a, R_WINDOW + 2);
    uint32_t ww = get16(a, R_WINDOW + 4), wh = get16(a, R_WINDOW + 6);
    if (!(v->regs[R_CTRL] & CTRL_DISPLAY) || sy < wyo || sy - wyo >= wh || wxo >= VDP_W || ww == 0)
        return;
    uint32_t wy = sy - wyo;
    uint32_t x0 = wxo, x1 = wxo + ww < VDP_W ? wxo + ww : VDP_W;   // screen span of the window
    uint32_t n = x1 - x0;
    vdp_layer_t l0, l1;
    bool h1 = vdp_layer(v, R_L1, ww, wh, &l1);
    bool h0 = !(h1 && !l1.trans) && vdp_layer(v, R_L0, ww, wh, &l0);   // an opaque L1 hides L0
    uint16_t tmp[VDP_W + 1];
    for (int k = 0; k < 2; k++) {
        const vdp_layer_t *ly = k == 0 ? &l0 : &l1;
        if (!(k == 0 ? h0 : h1)) continue;
        uint32_t sh = (uint32_t)ly->sh;
        // the window starts on screen (wxo < 640), so its first pixel is
        // window x 0: whole layer pixels from the left edge
        uint32_t wx0 = x0 - wxo, phase = wx0 % sh;
        uint32_t lp = (phase + n + sh - 1) / sh;
        uint32_t x = (wx0 / sh + ly->sx) % ly->width_px;
        uint32_t y = (wy / (uint32_t)ly->sv + ly->sy) % ly->height_px;
        fetch(v, ly, x, y, lp, tmp);
        NAME(expand)(out + x0, tmp, n, sh, phase, v);
    }
}
