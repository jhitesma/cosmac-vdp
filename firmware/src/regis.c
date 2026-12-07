// ReGIS on the card: see regis.h. A line-for-line port of model/regis.js;
// keep the two in step (make test compares their frames).
#include "regis.h"

#include <math.h>
#include <string.h>

#include "fonts.h"
#include "qlock.h"

#define W 640
#define H 480
#define STRIDE 320
#define ITEMS_MAX 48

static const int16_t SIN[91] = {0, 286, 572, 857, 1143, 1428, 1713, 1997, 2280, 2563, 2845, 3126, 3406, 3686, 3964,
    4240, 4516, 4790, 5063, 5334, 5604, 5872, 6138, 6402, 6664, 6924, 7182, 7438, 7692, 7943, 8192, 8438, 8682, 8923,
    9162, 9397, 9630, 9860, 10087, 10311, 10531, 10749, 10963, 11174, 11381, 11585, 11786, 11982, 12176, 12365,
    12551, 12733, 12911, 13085, 13255, 13421, 13583, 13741, 13894, 14044, 14189, 14330, 14466, 14598, 14726,
    14849, 14968, 15082, 15191, 15296, 15396, 15491, 15582, 15668, 15749, 15826, 15897, 15964, 16026, 16083,
    16135, 16182, 16225, 16262, 16294, 16322, 16344, 16362, 16374, 16382, 16384};
static int isin(int d) {
    d = ((d % 360) + 360) % 360;
    if (d <= 90) return SIN[d];
    if (d <= 180) return SIN[180 - d];
    if (d <= 270) return -SIN[d - 180];
    return -SIN[360 - d];
}
static int icos(int d) { return isin(d + 90); }
static int iabs(int v) { return v < 0 ? -v : v; }
static int imin(int a, int b) { return a < b ? a : b; }
static int imax(int a, int b) { return a > b ? a : b; }
static int isqrt(int64_t n) {
    int64_t r = (int64_t)sqrt((double)n);
    while (r * r > n) r--;
    while ((r + 1) * (r + 1) <= n) r++;
    return (int)r;
}
static int wrap16(int64_t v) { return (int)((((v + 32768) % 65536) + 65536) % 65536) - 32768; }

static const uint8_t DEFAULT_MAP[16][3] = {{0, 0, 0}, {20, 20, 80}, {80, 13, 13}, {20, 80, 20}, {80, 20, 80},
    {20, 80, 80}, {80, 80, 20}, {53, 53, 53}, {26, 26, 26}, {33, 33, 60}, {60, 26, 26}, {33, 60, 33}, {60, 33, 60},
    {33, 60, 60}, {60, 60, 33}, {80, 80, 80}};
static bool letter_rgb(int k, int rgb[3]) {
    static const char L[] = "DRGBCYMW";
    static const uint8_t V[8][3] = {{0, 0, 0}, {100, 0, 0}, {0, 100, 0}, {0, 0, 100}, {0, 100, 100}, {100, 100, 0},
                                    {100, 0, 100}, {100, 100, 100}};
    for (int i = 0; i < 8; i++)
        if (L[i] == k) { rgb[0] = V[i][0]; rgb[1] = V[i][1]; rgb[2] = V[i][2]; return true; }
    return false;
}
static const uint8_t PATTERN[10] = {0x00, 0xFF, 0xF0, 0xE4, 0xAA, 0xEA, 0x88, 0x84, 0xC8, 0x86};
static const int8_t PV[8][2] = {{1, 0}, {1, -1}, {0, -1}, {-1, -1}, {-1, 0}, {-1, 1}, {0, 1}, {1, 1}};

static int hf(int p, int q, int t) {
    t = ((t % 360) + 360) % 360;
    if (t < 60) return p + (q - p) * t / 60;
    if (t < 180) return q;
    if (t < 240) return p + (q - p) * (240 - t) / 60;
    return p;
}
void regis_hls(int hd, int l, int s, int rgb[3]) {
    if (s == 0) { rgb[0] = rgb[1] = rgb[2] = l; return; }
    int h = (hd + 240) % 360;
    int q = l < 50 ? l * (100 + s) : (l + s) * 100 - l * s;
    int p = 2 * l * 100 - q;
    rgb[0] = hf(p, q, h + 120) / 100;
    rgb[1] = hf(p, q, h) / 100;
    rgb[2] = hf(p, q, h - 120) / 100;
}

// ---- small parsers ----
static bool is_digit(int c) { return c >= 48 && c <= 57; }
static bool is_letter(int c) { return (c >= 65 && c <= 90) || (c >= 97 && c <= 122); }
static int upper(int c) { return c >= 97 && c <= 122 ? c - 32 : c; }

static int number(const uint8_t *s, int n, int i, int64_t *val, bool *any_out, bool *signed_out) {
    int sign = 1;
    bool sgn = false, any = false;
    if (i < n && (s[i] == 43 || s[i] == 45)) { sgn = true; if (s[i] == 45) sign = -1; i++; }
    int64_t mant = 0;
    int frac = 0;
    while (i < n && is_digit(s[i])) { if (mant < 1000000000) mant = mant * 10 + s[i] - 48; i++; any = true; }
    if (i < n && s[i] == 46) {
        i++;
        while (i < n && is_digit(s[i])) { if (frac < 6) { mant = mant * 10 + s[i] - 48; frac++; } i++; any = true; }
    }
    if (any && i < n && (s[i] == 69 || s[i] == 101) &&
        ((i + 1 < n && is_digit(s[i + 1])) || (i + 2 < n && (s[i + 1] == 43 || s[i + 1] == 45) && is_digit(s[i + 2])))) {
        int es = 1;
        i++;
        if (s[i] == 43 || s[i] == 45) { if (s[i] == 45) es = -1; i++; }
        int e = 0;
        while (i < n && is_digit(s[i])) { if (e < 99) e = e * 10 + s[i] - 48; i++; }
        frac -= es * e;
    }
    int64_t v = mant;
    while (frac > 0) { v /= 10; frac--; }
    while (frac < 0 && v < 1000000000) { v *= 10; frac++; }
    *val = sign * v;
    *any_out = any;
    if (signed_out) *signed_out = sgn;
    return i;
}

static void coord(const uint8_t *s, int n, int rx, int ry, int *ox, int *oy) {
    int64_t x = rx, y = ry;
    int i = 0, part = 0;
    while (i <= n && part < 2) {
        while (i < n && s[i] == 32) i++;
        if (i >= n || s[i] == 44) { part++; i++; continue; }
        int64_t v;
        bool any, sg;
        int j = number(s, n, i, &v, &any, &sg);
        if (!any) { i = j + 1; continue; }
        if (part == 0) x = sg ? rx + v : v; else y = sg ? ry + v : v;
        i = j;
        while (i < n && s[i] != 44) i++;
        part++;
        i++;
    }
    *ox = wrap16(x);
    *oy = wrap16(y);
}

typedef struct {
    int k;
    bool has_num;
    int64_t num;
    const uint8_t *sub;
    int nsub;
    const uint8_t *br[2];
    int nbr[2], nbrs;
    const uint8_t *digits;
    int ndigits;
} item_t;

static int items(const uint8_t *s, int n, item_t *out) {
    int cnt = 0, i = 0;
    while (i < n && cnt < ITEMS_MAX) {
        int c = s[i];
        if (is_letter(c)) {
            item_t *it = &out[cnt];
            memset(it, 0, sizeof *it);
            it->k = upper(c);
            i++;
            while (i < n && s[i] == 32) i++;
            if (i < n && (is_digit(s[i]) || s[i] == 43 || s[i] == 45 || s[i] == 46)) {
                int d = i;
                while (d < n && is_digit(s[d])) d++;
                it->digits = s + i;
                it->ndigits = d - i;
                int64_t v;
                bool any;
                int j = number(s, n, i, &v, &any, NULL);
                if (any) { it->has_num = true; it->num = v; }
                i = j;
            }
            for (;;) {
                if (i < n && s[i] == 40) {
                    int dp = 1, j = i + 1, q = 0;
                    while (j < n && dp) {
                        if (q) { if (s[j] == q) q = 0; }
                        else if (s[j] == 39 || s[j] == 34) q = s[j];
                        else if (s[j] == 40) dp++;
                        else if (s[j] == 41) dp--;
                        j++;
                    }
                    it->sub = s + i + 1;
                    it->nsub = (dp ? j : j - 1) - (i + 1);
                    i = j;
                } else if (i < n && s[i] == 91) {
                    int j = i + 1;
                    while (j < n && s[j] != 93) j++;
                    if (it->nbrs < 2) { it->br[it->nbrs] = s + i + 1; it->nbr[it->nbrs] = j - (i + 1); }
                    it->nbrs++;
                    i = j + 1;
                } else break;
            }
            if (it->nbrs > 2) it->nbrs = 2;
            cnt++;
        } else if (is_digit(c)) {
            item_t *it = &out[cnt];
            memset(it, 0, sizeof *it);
            int64_t v;
            bool any;
            int j = number(s, n, i, &v, &any, NULL);
            it->has_num = true;
            it->num = v;
            i = j;
            if (i < n && s[i] == 40) {
                int dp = 1, k = i + 1;
                while (k < n && dp) { if (s[k] == 40) dp++; else if (s[k] == 41) dp--; k++; }
                it->sub = s + i + 1;
                it->nsub = (dp ? k : k - 1) - (i + 1);
                i = k;
            }
            cnt++;
        } else if (c == 39 || c == 34) {
            int j = i + 1;
            while (j < n && s[j] != c) j++;
            i = j + 1;
        } else i++;
    }
    return cnt;
}

// ---- state ----
static void default_write(regis_write_t *w) {
    *w = (regis_write_t){.mode = 0x56, .fg = 7, .pat = 0xFF, .plen = 8, .pmul = 2, .neg = 0, .pvm = 1, .planes = 15};
}
static void default_text(regis_text_t *t) { *t = (regis_text_t){8, 20, 9, 20, 9, 0}; }

void regis_reset(regis_t *r) {
    for (int i = 0; i < 16; i++)
        for (int c = 0; c < 3; c++) r->map[i][c] = DEFAULT_MAP[i][c];
    r->ax0 = 0; r->ay0 = 0; r->ax1 = 799; r->ay1 = 479;
    r->x = 0; r->y = 0;
    r->bg = 0;
    default_write(&r->wr);
    r->has_saved = false;
    default_text(&r->text);
    r->has_text_saved = false;
    r->nstack = 0;
    r->cmd = 0; r->st = 0; r->nbuf = 0; r->depth = 0; r->q = 0;
    r->has_arc = false; r->centre = false;
    r->curve_on = false;
    r->fill_on = false;
    r->pat_idx = 0; r->nest = 0; r->macro_name = 0;
    memset(r->mac_len, 0, sizeof r->mac_len);
    r->mac_used = 0;
    r->text_x = 0;
}

void regis_init(regis_t *r, vdp_t *v) {
    memset(r, 0, sizeof *r);
    r->v = v;
    regis_reset(r);
}

// ---- the card ----
static void set_colour(regis_t *r, int i, const int rgb[3]) {
    uint8_t c[3];
    for (int k = 0; k < 3; k++) {
        r->map[i][k] = rgb[k];
        c[k] = (uint8_t)(imax(0, imin(100, rgb[k])) * 255 / 100);
    }
    uint32_t s = qlock();
    vdp_set_pal_at_vblank(r->v, REGIS_PAL + i, c[0], c[1], c[2]);   // at the next frame: cycling doesn't tear
    qunlock(s);
}
static void layers(regis_t *r) {
    uint32_t s = qlock();
    uint8_t *g = r->v->regs;
    g[0x0E] = REGIS_PAL;
    g[0x28] = 0; g[0x29] = 0; g[0x2A] = 0; g[0x2B] = 0;
    g[0x2C] = W & 0xFF; g[0x2D] = W >> 8; g[0x2E] = H & 0xFF; g[0x2F] = H >> 8;
    memset(g + 0x30, 0, 16);
    g[0x30] = 0x09;
    g[0x32] = (uint8_t)REGIS_BASE; g[0x33] = (uint8_t)(REGIS_BASE >> 8); g[0x34] = (uint8_t)(REGIS_BASE >> 16);
    g[0x3D] = REGIS_PAL;
    g[0x40] = 0x32;
    g[0x08] |= 0x04;
    r->v->active[0x0E] = g[0x0E];
    memcpy(r->v->active + 0x28, g + 0x28, 0x50 - 0x28);
    qunlock(s);
    for (int i = 0; i < 16; i++) set_colour(r, i, r->map[i]);
}
static void erase(regis_t *r) { QWORK(STRIDE * H / 2); memset(r->v->vram + REGIS_BASE, r->bg * 0x11, STRIDE * H); }
static void show(regis_t *r) {
    if (r->shown) return;
    r->shown = true;
    layers(r);
    erase(r);
    if (r->on_show) r->on_show(r->ctx);
}

// ---- coordinates ----
static int sxd(const regis_t *r) { return r->ax1 - r->ax0 + (r->ax1 >= r->ax0 ? 1 : -1); }
static int syd(const regis_t *r) { return r->ay1 - r->ay0 + (r->ay1 >= r->ay0 ? 1 : -1); }
static int scr_x(const regis_t *r, int x) { return (int)((int64_t)(x - r->ax0) * W / sxd(r)); }
static int scr_y(const regis_t *r, int y) { return (int)((int64_t)(y - r->ay0) * H / syd(r)); }
static int reg_x(const regis_t *r, int px) { return r->ax0 + (int)((int64_t)px * sxd(r) / W); }
static int reg_y(const regis_t *r, int py) { return r->ay0 + (int)((int64_t)py * syd(r) / H); }

// ---- pixels ----
static int pat_bit(regis_t *r) {
    const regis_write_t *w = &r->wr;
    int n = (r->pat_idx++ / w->pmul) % w->plen;
    int on = (w->pat >> (w->plen - 1 - n)) & 1;
    return w->neg ? on ^ 1 : on;
}
static void put(regis_t *r, int x, int y, int on) {
    QWORK(40);
    if (x < 0 || x >= W || y < 0 || y >= H) return;
    const regis_write_t *w = &r->wr;
    uint8_t *p = r->v->vram + REGIS_BASE + y * STRIDE + (x >> 1);
    int sh = x & 1 ? 0 : 4, old = (*p >> sh) & 15, nv;
    switch (w->mode) {
    case 0x45: nv = w->neg ? w->fg : r->bg; break;
    case 0x43: if (!on) return; nv = old ^ 15; break;
    case 0x52: nv = on ? w->fg : r->bg; break;
    default: if (!on) return; nv = w->fg;
    }
    nv = (old & ~w->planes) | (nv & w->planes);
    *p = (uint8_t)((*p & ~(15 << sh)) | (nv << sh));
}
static void line(regis_t *r, int x0, int y0, int x1, int y1, bool first) {
    int dx = iabs(x1 - x0), sx = x0 < x1 ? 1 : -1, dy = -iabs(y1 - y0), sy = y0 < y1 ? 1 : -1;
    int err = dx + dy;
    if (!first) {
        if (x0 == x1 && y0 == y1) return;
        int e2 = 2 * err;
        if (e2 >= dy) { err += dy; x0 += sx; }
        if (e2 <= dx) { err += dx; y0 += sy; }
    }
    for (;;) {
        put(r, x0, y0, pat_bit(r));
        if (x0 == x1 && y0 == y1) break;
        int e2 = 2 * err;
        if (e2 >= dy) { err += dy; x0 += sx; }
        if (e2 <= dx) { err += dx; y0 += sy; }
    }
}
static void fill_push(regis_t *r, int x, int y) {
    if (r->nfill < REGIS_FILL_MAX) { r->fill[r->nfill][0] = (int16_t)x; r->fill[r->nfill][1] = (int16_t)y; r->nfill++; }
}
// pts as x0 y0 x1 y1 ...
static void path(regis_t *r, const int32_t (*pts)[2], int n, bool closed) {
    if (r->fill_on) { for (int i = 0; i < n; i++) fill_push(r, pts[i][0], pts[i][1]); return; }
    for (int i = 1; i < n; i++) line(r, pts[i - 1][0], pts[i - 1][1], pts[i][0], pts[i][1], i == 1);
    if (closed && n > 2) line(r, pts[n - 1][0], pts[n - 1][1], pts[0][0], pts[0][1], false);
}
static int32_t g_pts[1100][2];          // arc and spline points (one at a time; never nested)
static int arc_points(int cx, int cy, int rad, int a0, int sweep) {
    int n = iabs(sweep), s = sweep < 0 ? -1 : 1, cnt = 0;
    if (n > 1080) n = 1080;
    QWORK(30 * (n + 1));
    for (int k = 0; k <= n; k++) {
        int d = a0 + s * k, c = icos(d), sn = isin(d);
        g_pts[cnt][0] = cx + (rad * c + (c >= 0 ? 8192 : -8192)) / 16384;
        g_pts[cnt][1] = cy - (rad * sn + (sn >= 0 ? 8192 : -8192)) / 16384;
        cnt++;
    }
    return cnt;
}
static int angle_of(int dx, int dy) {
    int best = 0;
    int64_t bd = INT64_MAX;
    QWORK(360 * 40);
    int rad = isqrt((int64_t)dx * dx + (int64_t)dy * dy);
    if (!rad) rad = 1;
    for (int d = 0; d < 360; d++) {
        int64_t ex = rad * icos(d) / 16384 - dx, ey = -(rad * isin(d) / 16384) - dy;
        int64_t e = ex * ex + ey * ey;
        if (e < bd) { bd = e; best = d; }
    }
    return best;
}
static void poly_fill(regis_t *r) {
    int n = r->nfill;
    if (n < 3) return;
    int y0 = H, y1 = -1;
    for (int i = 0; i < n; i++) { if (r->fill[i][1] < y0) y0 = r->fill[i][1]; if (r->fill[i][1] > y1) y1 = r->fill[i][1]; }
    if (y0 < 0) y0 = 0;
    if (y1 >= H) y1 = H - 1;
    static int xs[REGIS_FILL_MAX];
    for (int y = y0; y <= y1; y++) {
        QWORK(20 + 12 * n);
        int nx = 0, yc = 2 * y + 1;
        for (int i = 0; i < n; i++) {
            int ax = r->fill[i][0], ay = r->fill[i][1], bx = r->fill[(i + 1) % n][0], by = r->fill[(i + 1) % n][1];
            int ya = 2 * ay, yb = 2 * by;
            if ((ya <= yc && yb > yc) || (yb <= yc && ya > yc)) xs[nx++] = ax + (yc - ya) * (bx - ax) / (yb - ya);
        }
        for (int i = 1; i < nx; i++) {             // insertion sort
            int v = xs[i], j = i - 1;
            while (j >= 0 && xs[j] > v) { xs[j + 1] = xs[j]; j--; }
            xs[j + 1] = v;
        }
        for (int i = 0; i + 1 < nx; i += 2)
            for (int x = xs[i]; x < xs[i + 1]; x++) put(r, x, y, 1);    // pixel centres inside: fills tile
    }
}
static int spline(const int32_t (*pts)[2], int n, bool closed) {
    int cnt = 0, first = closed ? 0 : 1, last = closed ? n : n - 2;
    for (int i = first; i < last; i++) {
        int idx[4];
        for (int k = 0; k < 4; k++) {
            int j = i - 1 + k;
            idx[k] = closed ? ((j % n) + n) % n : imax(0, imin(n - 1, j));
        }
        for (int k = i == first ? 0 : 1; k <= 16; k++) {
            for (int c = 0; c < 2; c++) {
                int p0 = pts[idx[0]][c], p1 = pts[idx[1]][c], p2 = pts[idx[2]][c], p3 = pts[idx[3]][c];
                g_pts[cnt][c] = (2 * p1 * 4096 + (-p0 + p2) * k * 256 + (2 * p0 - 5 * p1 + 4 * p2 - p3) * k * k * 16 +
                                 (-p0 + 3 * p1 - 3 * p2 + p3) * k * k * k) / 8192;
            }
            if (cnt < 1099) cnt++;
        }
    }
    return cnt;
}

// ---- text ----
static void glyph(regis_t *r, int ch) {
    const regis_text_t *t = &r->text;
    int x0 = scr_x(r, r->x), y0 = scr_y(r, r->y);
    int w = imax(1, t->uw * W / (iabs(r->ax1 - r->ax0) + 1));
    int h = imax(1, t->uh * H / (iabs(r->ay1 - r->ay0) + 1));
    for (int ty = 0; ty < h; ty++) {
        int bits = FONT16[ch * 16 + ty * 16 / h];
        for (int tx = 0; tx < w; tx++) {
            int on = (bits >> (7 - tx * 8 / w)) & 1;
            if (r->wr.neg) on ^= 1;
            if (on || r->wr.mode == 0x52) put(r, x0 + tx, y0 + ty, on);
        }
    }
}
static void string(regis_t *r, const uint8_t *s, int n) {
    const regis_text_t *t = &r->text;
    for (int i = 0; i < n; i++) {
        int c = s[i];
        if (c == 13) r->x = r->text_x;
        else if (c == 10) r->y += t->dh;
        else if (c == 8) { r->x -= t->sx; r->y -= t->sy; }
        else if (c == 9) { r->x += t->sx; r->y += t->sy; }
        else if (c >= 32) { glyph(r, c); r->x += t->sx; r->y += t->sy; }
    }
}
static void text_size(regis_t *r, int64_t n) {
    if (n < 0 || n > 16) return;
    int k = (int)n;
    if (k == 0) r->text = (regis_text_t){8, 10, 9, 10, 9, 0};
    else if (k == 1) r->text = (regis_text_t){8, 20, 9, 20, 9, 0};
    else r->text = (regis_text_t){8 * k, 15 * k, 9 * k, 15 * k, 9 * k, 0};
}

// ---- colours ----
static bool colour_spec(const uint8_t *sub, int n, int rgb[3]) {
    item_t it[ITEMS_MAX];
    int cnt = items(sub, n, it);
    int h = 0, l = 0, s = 0;
    bool hls = false, have = false;
    for (int i = 0; i < cnt; i++) {
        if (it[i].k == 0x41 && it[i].sub) return colour_spec(it[i].sub, it[i].nsub, rgb);
        if (it[i].k == 0x48) { h = it[i].has_num ? (int)it[i].num : 0; hls = true; }
        else if (it[i].k == 0x4C) { l = it[i].has_num ? (int)it[i].num : 0; hls = true; }
        else if (it[i].k == 0x53) { s = it[i].has_num ? (int)it[i].num : 0; hls = true; }
        else if (it[i].k && !it[i].has_num && letter_rgb(it[i].k, rgb)) have = true;
    }
    if (hls) { regis_hls(h, l, s, rgb); return true; }
    return have;
}
static int nearest(const regis_t *r, const int rgb[3]) {
    int best = 0;
    int64_t bd = INT64_MAX;
    for (int i = 0; i < 16; i++) {
        int64_t a = r->map[i][0] - rgb[0], b = r->map[i][1] - rgb[1], c = r->map[i][2] - rgb[2];
        int64_t d = a * a + b * b + c * c;
        if (d < bd) { bd = d; best = i; }
    }
    return best;
}
static int intensity(const regis_t *r, const item_t *it) {
    if (it->has_num) return (int)(it->num < 0 ? 0 : it->num > 15 ? 15 : it->num);
    int rgb[3];
    if (it->sub && colour_spec(it->sub, it->nsub, rgb)) return nearest(r, rgb);
    return -1;
}

// ---- W ----
static void write_opts(regis_t *r, const uint8_t *sub, int n) {
    regis_write_t *w = &r->wr;
    item_t it[ITEMS_MAX];
    int cnt = items(sub, n, it);
    for (int i = 0; i < cnt; i++) {
        switch (it[i].k) {
        case 0x56: case 0x52: case 0x45: case 0x43: w->mode = it[i].k; break;
        case 0x49: { int v = intensity(r, &it[i]); if (v >= 0) w->fg = v; break; }
        case 0x4E: w->neg = it[i].has_num && it[i].num ? 1 : 0; break;
        case 0x46: if (it[i].has_num) w->planes = (int)(it[i].num & 15); break;
        case 0x4D: if (it[i].has_num && it[i].num > 0) w->pvm = (int)(it[i].num < 32767 ? it[i].num : 32767); break;
        case 0x50: {
            const uint8_t *dg = it[i].digits;
            int nd = it[i].ndigits;
            if (dg && nd == 1) { w->pat = PATTERN[dg[0] - 48]; w->plen = 8; }
            else if (dg && nd > 1) {
                const uint8_t *bits = dg + (nd > 8 ? nd - 8 : 0);
                int nb = nd > 8 ? 8 : nd, p = 0;
                for (int k = 0; k < nb; k++) p = p << 1 | (bits[k] == 49 ? 1 : 0);
                int full = p, len = nb;
                while (len + nb <= 8) { full = full << nb | p; len += nb; }
                w->pat = full;
                w->plen = len;
            }
            if (it[i].sub) {
                item_t s2[ITEMS_MAX];
                int c2 = items(it[i].sub, it[i].nsub, s2);
                for (int k = 0; k < c2; k++)
                    if (s2[k].k == 0x4D && s2[k].has_num && s2[k].num)
                        w->pmul = (int)(s2[k].num < 1 ? 1 : s2[k].num > 16 ? 16 : s2[k].num);
            }
            break;
        }
        default: break;
        }
    }
}
static void temp_write(regis_t *r, const uint8_t *sub, int n) {
    if (!r->has_saved) { r->saved = r->wr; r->has_saved = true; }
    write_opts(r, sub, n);
}
static void end_temp(regis_t *r) {
    if (r->has_saved) { r->wr = r->saved; r->has_saved = false; }
}

// ---- commands ----
static void finish_curve(regis_t *r);
static void fill_group(regis_t *r, const uint8_t *sub, int n);

static void end_cmd(regis_t *r) {
    if (r->cmd == 0x43 && r->curve_on) finish_curve(r);
    end_temp(r);
    r->cmd = 0;
    r->has_arc = false;
    r->centre = false;
}
static void begin_cmd(regis_t *r, int c) {
    end_cmd(r);
    r->cmd = c;
    r->pat_idx = 0;
    if (c == 0x54) r->text_x = r->x;
}

static void vector(regis_t *r, int x, int y) {
    show(r);
    int ax = scr_x(r, r->x), ay = scr_y(r, r->y), bx = scr_x(r, x), by = scr_y(r, y);
    if (r->fill_on) {
        if (!r->nfill) fill_push(r, ax, ay);
        fill_push(r, bx, by);
        return;
    }
    line(r, ax, ay, bx, by, true);
}
static void circle(regis_t *r, int x, int y) {
    show(r);
    int cx, cy, px, py;
    if (r->centre) { cx = scr_x(r, x); cy = scr_y(r, y); px = scr_x(r, r->x); py = scr_y(r, r->y); }
    else { cx = scr_x(r, r->x); cy = scr_y(r, r->y); px = scr_x(r, x); py = scr_y(r, y); }
    int dx = px - cx, dy = py - cy, rad = isqrt((int64_t)dx * dx + (int64_t)dy * dy);
    if (!r->has_arc) { int n = arc_points(cx, cy, rad, 0, 360); path(r, (const int32_t (*)[2])g_pts, n, false); return; }
    int a0 = angle_of(dx, dy), n = arc_points(cx, cy, rad, a0, r->arc);
    g_pts[0][0] = px;
    g_pts[0][1] = py;
    path(r, (const int32_t (*)[2])g_pts, n, false);
    if (r->centre) { r->x = reg_x(r, g_pts[n - 1][0]); r->y = reg_y(r, g_pts[n - 1][1]); }
}
static void finish_curve(regis_t *r) {
    if (!r->curve_on) return;
    r->curve_on = false;
    show(r);
    static int32_t pts[REGIS_CURVE_MAX][2];
    for (int i = 0; i < r->ncurve; i++) { pts[i][0] = scr_x(r, r->curve[i][0]); pts[i][1] = scr_y(r, r->curve[i][1]); }
    if (r->curve_closed) {
        if (r->ncurve >= 2) { int n = spline((const int32_t (*)[2])pts, r->ncurve, true); path(r, (const int32_t (*)[2])g_pts, n, false); }
        r->x = r->curve_x0;
        r->y = r->curve_y0;
    } else {
        if (r->ncurve >= 3) { int n = spline((const int32_t (*)[2])pts, r->ncurve, false); path(r, (const int32_t (*)[2])g_pts, n, false); }
        r->x = r->curve[r->ncurve - 1][0];
        r->y = r->curve[r->ncurve - 1][1];
    }
}
static void to(regis_t *r, int x, int y) {
    switch (r->cmd) {
    case 0x50: r->x = x; r->y = y; break;
    case 0x56: vector(r, x, y); r->x = x; r->y = y; break;
    case 0x43: circle(r, x, y); break;
    default: break;
    }
}
static void curve_push(regis_t *r, int x, int y) {
    if (r->ncurve < REGIS_CURVE_MAX) { r->curve[r->ncurve][0] = x; r->curve[r->ncurve][1] = y; r->ncurve++; }
}
static void coordinate(regis_t *r, const uint8_t *s, int n) {
    int c = r->cmd, x, y;
    if (c == 0x54) { coord(s, n, 0, 0, &x, &y); r->text.sx = x; r->text.sy = y; return; }
    if (c == 0x53) return;
    if (c == 0x43 && r->curve_on) {
        coord(s, n, r->curve[r->ncurve - 1][0], r->curve[r->ncurve - 1][1], &x, &y);
        curve_push(r, x, y);
        return;
    }
    coord(s, n, r->x, r->y, &x, &y);
    to(r, x, y);
}
static void pv(regis_t *r, int d) {
    int m = r->cmd == 0x53 ? 1 : r->wr.pvm, dx = PV[d][0], dy = PV[d][1];
    if (r->cmd == 0x43 && r->curve_on) {
        curve_push(r, wrap16((int64_t)r->curve[r->ncurve - 1][0] + dx * m),
                   wrap16((int64_t)r->curve[r->ncurve - 1][1] + dy * m));
        return;
    }
    if (r->cmd == 0x50 || r->cmd == 0x56 || r->cmd == 0x43)
        to(r, wrap16((int64_t)r->x + dx * m), wrap16((int64_t)r->y + dy * m));
}
static void stack_op(regis_t *r, const item_t *it) {
    if (it->k == 0x42 || it->k == 0x53) {
        if (r->nstack < 16) { r->stack[r->nstack][0] = r->x; r->stack[r->nstack][1] = r->y; r->stack[r->nstack][2] = it->k == 0x42; r->nstack++; }
    } else if (it->k == 0x45 && r->nstack) {
        r->nstack--;
        int x = r->stack[r->nstack][0], y = r->stack[r->nstack][1];
        if (r->stack[r->nstack][2]) {
            if (r->cmd == 0x56) vector(r, x, y);
            r->x = x;
            r->y = y;
        }
    }
}
static void text_option(regis_t *r, const item_t *it) {
    regis_text_t *t = &r->text;
    int w, h;
    switch (it->k) {
    case 0x53:
        if (it->has_num) text_size(r, it->num);
        else if (it->nbrs) { coord(it->br[0], it->nbr[0], t->dw, t->dh, &w, &h); t->dw = w; t->dh = h; t->uw = w; t->uh = h; t->sx = w; t->sy = 0; }
        break;
    case 0x55: if (it->nbrs) { coord(it->br[0], it->nbr[0], t->uw, t->uh, &w, &h); t->uw = w; t->uh = h; } break;
    case 0x4D: if (it->nbrs) { coord(it->br[0], it->nbr[0], 1, 2, &w, &h); t->uw = 8 * imax(1, imin(16, w)); t->uh = 10 * imax(1, h); } break;
    case 0x48: if (it->has_num) t->uh = 10 * (int)(it->num < 1 ? 1 : it->num > 256 ? 256 : it->num); break;
    case 0x42: r->text_saved = *t; r->has_text_saved = true; break;
    case 0x45: if (r->has_text_saved) { r->text = r->text_saved; r->has_text_saved = false; } break;
    default: break;
    }
}
static void screen_option(regis_t *r, const item_t *it) {
    switch (it->k) {
    case 0x45: show(r); erase(r); break;
    case 0x49: { int v = intensity(r, it); if (v >= 0) r->bg = v; break; }
    case 0x41:
        if (it->nbrs >= 2) {
            int x1, y1, x2, y2;
            coord(it->br[0], it->nbr[0], 0, 0, &x1, &y1);
            coord(it->br[1], it->nbr[1], 0, 0, &x2, &y2);
            if (x1 != x2 && y1 != y2) { r->ax0 = x1; r->ay0 = y1; r->ax1 = x2; r->ay1 = y2; }
        }
        break;
    default: break;
    }
}
static void option(regis_t *r, const uint8_t *sub, int n) {
    int c = r->cmd;
    if (c == 0x46) { if (!r->fill_on) fill_group(r, sub, n); return; }
    item_t it[ITEMS_MAX];
    int cnt = items(sub, n, it);
    bool in_map = false;
    for (int i = 0; i < cnt; i++) {
        if (it[i].k == 0x57 && it[i].sub) { temp_write(r, it[i].sub, it[i].nsub); continue; }
        if (c == 0x53 && (it[i].k == 0x4D || (it[i].k == 0 && in_map))) {
            in_map = true;
            if (it[i].has_num && it[i].num >= 0 && it[i].num < 16 && it[i].sub) {
                int rgb[3];
                if (colour_spec(it[i].sub, it[i].nsub, rgb)) set_colour(r, (int)it[i].num, rgb);
            }
            continue;
        }
        in_map = false;
        switch (c) {
        case 0x57: write_opts(r, sub, n); return;
        case 0x53: screen_option(r, &it[i]); break;
        case 0x50: case 0x56: stack_op(r, &it[i]); break;
        case 0x43:
            if (it[i].k == 0x41) { r->has_arc = true; r->arc = it[i].has_num ? (int)it[i].num : 360; }
            else if (it[i].k == 0x43) r->centre = true;
            else if (it[i].k == 0x42 || it[i].k == 0x53) {
                finish_curve(r);
                r->curve_on = true;
                r->curve_closed = it[i].k == 0x42;
                r->ncurve = 0;
                curve_push(r, r->x, r->y);
                r->curve_x0 = r->x;
                r->curve_y0 = r->y;
            } else if (it[i].k == 0x45) finish_curve(r);
            break;
        case 0x54: text_option(r, &it[i]); break;
        default: break;
        }
    }
}
static void fill_group(regis_t *r, const uint8_t *sub, int n) {
    show(r);
    if (n > (int)sizeof r->fillgrp) n = (int)sizeof r->fillgrp;
    memcpy(r->fillgrp, sub, (size_t)n);
    int sx = r->x, sy = r->y, outer = r->cmd, st = r->st;
    r->fill_on = true;
    r->nfill = 0;
    r->cmd = 0;
    r->st = 0;
    for (int i = 0; i < n; i++) regis_byte(r, r->fillgrp[i]);
    if (r->st == 4) regis_byte(r, 32);
    if (r->curve_on) finish_curve(r);
    r->fill_on = false;
    poly_fill(r);
    end_cmd(r);
    r->x = sx;
    r->y = sy;
    r->cmd = outer;
    r->st = st;
}

// ---- macrographs ----
static void define(regis_t *r, int name, const uint8_t *body, int n) {
    int k = name - 65;
    if (k < 0 || k >= 26) return;
    if (r->mac_len[k]) {                         // free the old one: close the gap
        int off = r->mac_off[k], len = r->mac_len[k];
        memmove(r->pool + off, r->pool + off + len, (size_t)(r->mac_used - off - len));
        for (int i = 0; i < 26; i++) if (r->mac_len[i] && r->mac_off[i] > off) r->mac_off[i] -= len;
        r->mac_used -= len;
        r->mac_len[k] = 0;
    }
    if (n && r->mac_used + n <= REGIS_MACRO_BYTES) {
        memcpy(r->pool + r->mac_used, body, (size_t)n);
        r->mac_off[k] = r->mac_used;
        r->mac_len[k] = n;
        r->mac_used += n;
    }
}
static void invoke(regis_t *r, int name) {
    int k = name - 65;
    if (k < 0 || k >= 26 || !r->mac_len[k] || r->nest >= 16) return;
    r->nest++;
    r->st = 0;
    const uint8_t *m = r->pool + r->mac_off[k];
    int n = r->mac_len[k];
    for (int i = 0; i < n; i++) regis_byte(r, m[i]);
    if (r->st == 4) regis_byte(r, 32);
    r->st = 0;
    r->nest--;
}

// ---- the byte stream (states as in regis.js) ----
void regis_byte(regis_t *r, uint8_t b) {
    QWORK(30);
    switch (r->st) {
    case 1:
        if (r->q) { if (b == r->q) r->q = 0; }
        else if (b == 39 || b == 34) r->q = b;
        else if (b == 40) r->depth++;
        else if (b == 41 && --r->depth == 0) {
            r->st = 0;
            int n = r->nbuf < (int)sizeof r->grp ? r->nbuf : (int)sizeof r->grp;
            memcpy(r->grp, r->buf, (size_t)n);
            r->nbuf = 0;
            option(r, r->grp, n);
            return;
        }
        if (r->nbuf < 4096) r->buf[r->nbuf++] = b;
        return;
    case 2:
        if (b == 93) { r->st = 0; int n = r->nbuf; r->nbuf = 0; coordinate(r, r->buf, n); }
        else if (r->nbuf < 64) r->buf[r->nbuf++] = b;
        return;
    case 3:
        if (b == r->q) { r->st = 4; return; }
        if (r->nbuf < 256) r->buf[r->nbuf++] = b;
        return;
    case 4:
        if (b == r->q) { r->st = 3; if (r->nbuf < 256) r->buf[r->nbuf++] = b; return; }
        r->st = 0;
        if (r->cmd == 0x54) { show(r); string(r, r->buf, r->nbuf); }
        r->nbuf = 0;
        break;
    case 5:
        r->st = 0;
        if (b == 58) { r->st = 6; return; }
        if (b == 46) { if (!r->nest) { memset(r->mac_len, 0, sizeof r->mac_len); r->mac_used = 0; } return; }
        if (is_letter(b)) { invoke(r, upper(b)); return; }
        break;
    case 6:
        if (is_letter(b)) { r->macro_name = upper(b); r->nbuf = 0; r->q = 0; r->st = 7; }
        else r->st = 0;
        return;
    case 7:
        if (r->q) { if (b == r->q) r->q = 0; }
        else if (b == 39 || b == 34) r->q = b;
        else if (b == 59 && r->nbuf && r->buf[r->nbuf - 1] == 64) {
            r->nbuf--;
            if (!r->nest) define(r, r->macro_name, r->buf, r->nbuf);
            r->nbuf = 0;
            r->st = 0;
            return;
        }
        if (r->nbuf < REGIS_MACRO_BYTES) r->buf[r->nbuf++] = b;
        return;
    default: break;
    }
    if (b < 32 || b == 32 || b == 44) return;
    if (is_letter(b)) { begin_cmd(r, upper(b)); return; }
    if (b == 40) { r->st = 1; r->depth = 1; r->q = 0; r->nbuf = 0; return; }
    if (b == 91) { r->st = 2; r->nbuf = 0; return; }
    if (b == 39 || b == 34) { r->st = 3; r->q = b; r->nbuf = 0; return; }
    if (b == 59) { end_cmd(r); return; }
    if (b == 64) { r->st = 5; return; }
    if (b >= 48 && b <= 55 && r->cmd) { show(r); pv(r, b - 48); return; }
}

void regis_enter(regis_t *r, int param) {
    if (param == 1 || param == 3) { end_cmd(r); r->st = 0; r->nbuf = 0; }
}

void regis_leave(regis_t *r) {
    if (r->st == 4) regis_byte(r, 32);
    end_cmd(r);
    r->st = 0;
    r->nbuf = 0;
}
