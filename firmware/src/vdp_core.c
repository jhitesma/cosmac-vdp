// COSMAC VDP core: see vdp_core.h. Section numbers (§) are SPEC.md's; the
// structure follows model/vdp.js so the two can be read side by side.
#include "vdp_core.h"

#include <string.h>

#define FONTS_DEFINE                    // the font tables live here (fonts.h)
#include "fonts.h"

// Register addresses (§4.2).
enum {
    R_VERSION = 0x04, R_VRAM_SIZE = 0x05, R_CAPS = 0x06, R_PORT = 0x07, R_CTRL = 0x08, R_CLKOUT = 0x0F,
    R_HOSTCLK = 0x70,
    R_IRQ_ENABLE = 0x09, R_IRQ_STATUS = 0x0A, R_IRQ_LINE = 0x0B, R_FLAG_SRC = 0x0D, R_BACKDROP = 0x0E,
    R_ADDR0 = 0x10, R_STEP0 = 0x13, R_VDATA0 = 0x15, R_ADDR1 = 0x18, R_STEP1 = 0x1B, R_VDATA1 = 0x1D,
    R_PAL_INDEX = 0x20, R_PAL_DATA = 0x21, R_WINDOW = 0x28, R_L0 = 0x30, R_L1 = 0x40,
    R_BLT_SRC = 0x60, R_BLT_DST = 0x63, R_BLT_W = 0x66, R_BLT_H = 0x68, R_BLT_SSTRIDE = 0x6A,
    R_BLT_DSTRIDE = 0x6C, R_BLT_VALUE = 0x6E, R_BLT_OP = 0x6F,
};
// Offsets within a layer's 16 registers.
enum { L_TYPE = 0, L_SCALE = 1, L_BASE = 2, L_PATTERN = 5, L_STRIDE = 7, L_SCROLL_X = 9,
       L_SCROLL_Y = 11, L_PAL_OFFSET = 13, L_ROWS = 14 };
enum { CTRL_COMMIT = 0x01, CTRL_AUTO = 0x02, CTRL_DISPLAY = 0x04, CTRL_RESET = 0x80 };
enum { ST_VBLANK = 0x80, ST_BUSY = 0x40, ST_IRQ = 0x20, ST_LINE = 0x10, ST_COMMIT = 0x08 };
enum { IRQ_VBLANK = 1, IRQ_LINE = 2, IRQ_BLIT = 4 };

// Writable registers; everything else is read-only or reserved.
static bool writable(uint8_t a) {
    return (a >= 0x08 && a <= 0x0E) || a == 0x20 || a == 0x21 || (a >= 0x10 && a <= 0x15) ||
           (a >= 0x18 && a <= 0x1D) || (a >= 0x28 && a <= 0x4F) || (a >= 0x60 && a <= 0x6F);
}
// Shadowed registers (§4.2, S): BACKDROP 0x0E and 0x28-0x4F (WINDOW, L0, L1).
static bool stream(uint8_t a) { return a == R_VDATA0 || a == R_VDATA1 || a == R_PAL_DATA; }

static uint32_t get16(const uint8_t *r, int a) { return r[a] | (uint32_t)r[a + 1] << 8; }
static uint32_t get24(const uint8_t *r, int a) { return get16(r, a) | (uint32_t)r[a + 2] << 16; }
static void put16(uint8_t *r, int a, uint32_t v) { r[a] = (uint8_t)v; r[a + 1] = (uint8_t)(v >> 8); }
static void put24(uint8_t *r, int a, uint32_t v) { put16(r, a, v); r[a + 2] = (uint8_t)(v >> 16); }

// §5: xterm's 256-colour palette.
static void default_palette(uint8_t *p) {
    static const uint32_t base16[16] = {0x000000, 0xcd0000, 0x00cd00, 0xcdcd00, 0x0000ee, 0xcd00cd,
                                        0x00cdcd, 0xe5e5e5, 0x7f7f7f, 0xff0000, 0x00ff00, 0xffff00,
                                        0x5c5cff, 0xff00ff, 0x00ffff, 0xffffff};
#define PUT(i, rgb) do { p[(i) * 3] = (uint8_t)((rgb) >> 16); p[(i) * 3 + 1] = (uint8_t)((rgb) >> 8); \
                         p[(i) * 3 + 2] = (uint8_t)(rgb); } while (0)
    for (int i = 0; i < 16; i++) PUT(i, base16[i]);
    for (int r = 0; r < 6; r++)
        for (int g = 0; g < 6; g++)
            for (int b = 0; b < 6; b++) {
                uint32_t lr = r ? 55 + 40 * r : 0, lg = g ? 55 + 40 * g : 0, lb = b ? 55 + 40 * b : 0;
                PUT(16 + 36 * r + 6 * g + b, lr << 16 | lg << 8 | lb);
            }
    for (int i = 0; i < 24; i++) {
        uint32_t c = 8 + 10 * i;
        PUT(232 + i, c << 16 | c << 8 | c);
    }
#undef PUT
}

static void pal565(vdp_t *v, int i) {
    const uint8_t *c = v->pal + i * 3;
    v->pal565[i] = v->pal565[i + 256] = (uint16_t)((c[0] >> 3) << 11 | (c[1] >> 2) << 5 | c[2] >> 3);
}

static void line_start(vdp_t *v, uint32_t line);

void vdp_set_pal(vdp_t *v, int i, uint8_t r, uint8_t g, uint8_t b) {
    v->pal[i * 3] = r;
    v->pal[i * 3 + 1] = g;
    v->pal[i * 3 + 2] = b;
    pal565(v, i);
}

void vdp_set_pal_at_vblank(vdp_t *v, int i, uint8_t r, uint8_t g, uint8_t b) {
    v->pal_next[i * 3] = r;
    v->pal_next[i * 3 + 1] = g;
    v->pal_next[i * 3 + 2] = b;
    v->pal_pend[i >> 5] |= 1u << (i & 31);
}

void vdp_latch_pal(vdp_t *v) {
    uint32_t any = 0;                           // (none waiting, as nearly always: a quick look)
    for (int w = 0; w < 8; w++) any |= v->pal_pend[w];
    if (!any) return;
    for (int w = 0; w < 8; w++) {
        uint32_t m = v->pal_pend[w];
        v->pal_pend[w] = 0;
        for (int b = 0; m; b++, m >>= 1)
            if (m & 1) vdp_set_pal(v, w * 32 + b, v->pal_next[(w * 32 + b) * 3], v->pal_next[(w * 32 + b) * 3 + 1],
                                   v->pal_next[(w * 32 + b) * 3 + 2]);
    }
}

void vdp_init(vdp_t *v, uint8_t *vram, uint32_t vram_size, uint8_t port, uint8_t caps,
              uint8_t *scratch, uint32_t scratch_size, vdp_line_fn fn, void *ctx) {
    memset(v, 0, sizeof *v);
    v->vram = vram;
    v->vram_size = vram_size;
    v->mask = vram_size - 1;
    v->port = port;
    v->caps = caps;
    v->scratch = scratch;
    v->scratch_size = scratch_size;
    v->line_fn = fn;
    v->line_ctx = ctx;
    vdp_power_on(v);
}

// ---- power-on and reset (§5) ----

void vdp_power_on(vdp_t *v) {
    memset(v->vram, 0, v->vram_size);
    memcpy(v->vram + v->vram_size - 6 * 1024, FONT8, sizeof FONT8);
    memcpy(v->vram + v->vram_size - 4 * 1024, FONT16, sizeof FONT16);
    for (int i = 0; i < 80 * 30; i++) {
        v->vram[i * 2] = 0x20;
        v->vram[i * 2 + 1] = 0x47;
    }
    char banner[32];
    // "COSMAC VDP v0.3  256K"
    unsigned k = v->vram_size >> 10, n = 0;
    const char *head = "COSMAC VDP v";
    while (*head) banner[n++] = *head++;
    banner[n++] = (char)('0' + (VDP_VERSION >> 4));
    banner[n++] = '.';
    banner[n++] = (char)('0' + (VDP_VERSION & 15));
    banner[n++] = ' ';
    banner[n++] = ' ';
    char digits[12];
    int d = 0;
    do digits[d++] = (char)('0' + k % 10); while ((k /= 10));
    while (d) banner[n++] = digits[--d];
    banner[n++] = 'K';
    for (unsigned i = 0; i < n; i++) v->vram[i * 2] = (uint8_t)banner[i];
    v->clkout = v->caps & VDP_CAPS_CLKOUT ? 18 : 0;   // §4.7: power-on only, not vdp_reset
    v->dot = 0;
    vdp_reset(v);
    line_start(v, 0);                   // the raster starts at the top of line 0
}

static void fetch(vdp_t *v, int n) {
    v->prefetch[n] = v->vram[get24(v->regs, n ? R_ADDR1 : R_ADDR0) & v->mask];
}

void vdp_reset(vdp_t *v) {
    v->resets++;                                // the Q terminal watches this (§3.5)
    uint8_t *g = v->regs;
    memset(g, 0, 256);
    g[R_CTRL] = CTRL_AUTO | CTRL_DISPLAY;
    g[R_BACKDROP] = 4;
    g[R_STEP0] = 1;
    g[R_STEP1] = 1;
    put16(g, R_WINDOW + 4, VDP_W);
    put16(g, R_WINDOW + 6, VDP_H);
    g[R_L1 + L_TYPE] = 0x12;
    put16(g, R_L1 + L_PATTERN, (v->vram_size - 4 * 1024) >> 8);
    memcpy(v->active, g, 256);
    default_palette(v->pal);
    for (int i = 0; i < 256; i++) pal565(v, i);
    memset(v->pal_pend, 0, sizeof v->pal_pend);
    v->commit = false;
    v->line_seen = false;
    v->busy = false;
    v->sel = 0;
    v->pal_sub = 0;
    fetch(v, 0);
    fetch(v, 1);
}

// ---- host side (§4) ----

void vdp_write_control(vdp_t *v, uint8_t value) { v->sel = value; }

bool vdp_irq(const vdp_t *v) { return (v->regs[R_IRQ_STATUS] & v->regs[R_IRQ_ENABLE] & 7) != 0; }

uint8_t vdp_read_status(const vdp_t *v) {
    uint32_t line = v->dot / VDP_LINE_DOTS;
    return (uint8_t)((line >= VDP_VBLANK_LINE ? ST_VBLANK : 0) | (v->busy ? ST_BUSY : 0) | (vdp_irq(v) ? ST_IRQ : 0) |
                     (v->line_seen ? ST_LINE : 0) | (v->commit ? ST_COMMIT : 0));
}

bool vdp_flag(const vdp_t *v) {
    uint8_t st = vdp_read_status(v);
    switch (v->regs[R_FLAG_SRC]) {
    case 0: return (st & ST_VBLANK) != 0;
    case 1: return (st & ST_IRQ) != 0;
    case 2: return (st & ST_BUSY) != 0;
    case 3: return (st & ST_LINE) != 0;
    default: return false;
    }
}

// ---- VRAM pointers (§4.3) ----

static void ptr_step(vdp_t *v, int n) {
    int ra = n ? R_ADDR1 : R_ADDR0;
    uint32_t step = get16(v->regs, n ? R_STEP1 : R_STEP0);
    int32_t s = step & 0x8000 ? (int32_t)step - 0x10000 : (int32_t)step;
    put24(v->regs, ra, (uint32_t)((int32_t)get24(v->regs, ra) + s) & 0xFFFFFF);
    fetch(v, n);
}
uint8_t vdp_stream_ahead(const vdp_t *v, int n, uint32_t k) {
    if (k == 0) return v->prefetch[n];
    int ra = n ? R_ADDR1 : R_ADDR0;
    uint32_t step = get16(v->regs, n ? R_STEP1 : R_STEP0);
    int32_t s = step & 0x8000 ? (int32_t)step - 0x10000 : (int32_t)step;
    return v->vram[(uint32_t)((int32_t)get24(v->regs, ra) + s * (int32_t)k) & 0xFFFFFF & v->mask];
}
static void stream_write(vdp_t *v, int n, uint8_t b) {
    v->vram[get24(v->regs, n ? R_ADDR1 : R_ADDR0) & v->mask] = b;
    ptr_step(v, n);
}

static void pal_step(vdp_t *v) {
    if (++v->pal_sub == 3) {
        v->pal_sub = 0;
        v->regs[R_PAL_INDEX]++;
    }
}

// ---- blitter (§4.6) ----
// An operation is set up when BLT_OP is written and then runs in steps
// (vdp_blit_step); unless v->blit_async is set it runs to the end at once,
// as in the model. Results are the same either way: a copy that fits the
// scratch buffer reads its whole source at setup ("as if the whole source
// were read before anything was written"); a larger one copies away from
// the overlap, the same unless source and destination overlap with
// different strides. A copy whose source and destination don't share a
// byte goes direct (no scratch: the same result), and the scratch is
// filled in steps too, before anything is written, so no step is long
// (Q-27: the card's bus service once spent ~300 us filling 16 KB at once).


static void blit(vdp_t *v, uint8_t op) {
    const uint8_t *g = v->regs;
    if (op > 2) return;                                 // 3-255: nothing
    vdp_blit_t *b = &v->blt;
    b->op = op;
    b->src = get24(g, R_BLT_SRC);
    b->dst = get24(g, R_BLT_DST);
    b->w = get16(g, R_BLT_W);
    b->h = get16(g, R_BLT_H);
    b->ss = get16(g, R_BLT_SSTRIDE);
    b->ds = get16(g, R_BLT_DSTRIDE);
    b->value = g[R_BLT_VALUE];
    b->i = b->j = b->fi = b->fj = 0;
    b->back = false;
    // the bytes each side spans (rows can overlap their neighbours)
    uint64_t ls = b->h ? (uint64_t)(b->h - 1) * b->ss + b->w : 0;
    uint64_t ld = b->h ? (uint64_t)(b->h - 1) * b->ds + b->w : 0;
    bool apart = ls + ld <= v->vram_size && ((b->dst - b->src) & v->mask) >= ls &&
                 ((b->src - b->dst) & v->mask) >= ld;
    if (op == 0) b->mode = B_FILL;
    else if (!apart && (uint64_t)b->w * b->h <= v->scratch_size) {
        b->mode = B_SCRATCH;                            // filled by vdp_blit_step
    } else {
        b->mode = B_DIRECT;
        b->back = ((b->dst - b->src) & v->mask) < ((b->src - b->dst) & v->mask);
    }
    v->busy = true;
    if (!v->blit_async) vdp_blit_step(v, 0xFFFFFFFF);
}

// A step's budget counts bytes done one at a time; a run that memset or
// memcpy can do (a fill, an opaque copy between stretches that don't wrap
// or overlap) gets BLIT_FAST bytes for each, so a step takes about the same
// time whatever the operation (VDP_BLIT_FAST, vdp_core.h).
#define BLIT_FAST VDP_BLIT_FAST

bool vdp_blit_step(vdp_t *v, uint32_t budget) {
    vdp_blit_t *b = &v->blt;
    uint8_t *vr = v->vram;
    const uint32_t m = v->mask;
    // a copy through scratch reads all its source first
    while (v->busy && budget && b->mode == B_SCRATCH && b->fi < b->h && b->w) {
        const uint64_t fast = (uint64_t)budget * BLIT_FAST;   // what is left of it
        uint32_t r = b->w - b->fj;
        uint32_t sa = (b->src + b->fi * b->ss + b->fj) & m;
        uint8_t *sp = v->scratch + b->fi * b->w + b->fj;
        if (sa + (r < fast ? r : fast) <= v->vram_size) {
            if (r > fast) r = (uint32_t)fast;
            memcpy(sp, vr + sa, r);
            budget -= (r + BLIT_FAST - 1) / BLIT_FAST;         // r <= budget * BLIT_FAST
        } else {
            if (r > budget) r = budget;
            for (uint32_t k = 0; k < r; k++) sp[k] = vr[(sa + k) & m];
            budget -= r;
        }
        b->fj += r;
        if (b->fj == b->w) { b->fj = 0; b->fi++; }
    }
    while (v->busy && budget) {
        if (b->i >= b->h || b->w == 0) {
            v->busy = false;
            v->regs[R_IRQ_STATUS] |= IRQ_BLIT;
            break;
        }
        // a run of the current row: x0 .. x0 + r - 1, the long kind if it
        // can go fast, else the short kind
        const uint32_t y = b->back ? b->h - 1 - b->i : b->i;
        const uint32_t rest = b->w - b->j;
        const uint64_t fast = (uint64_t)budget * BLIT_FAST;   // what is left of it
        const uint8_t *src = NULL;                      // the run's source, if it is flat
        uint32_t r = 0, x0 = 0, d = 0, sa = 0;
        bool flat = false;                              // neither side wraps, and they are apart
        for (int quick = 1; quick >= 0; quick--) {
            if (quick && b->op == 2) continue;          // skipping copies go a byte at a time
            r = quick ? (rest < fast ? rest : (uint32_t)fast) : rest < budget ? rest : budget;
            x0 = b->back ? b->w - b->j - r : b->j;
            d = (b->dst + y * b->ds + x0) & m;
            flat = d + r <= v->vram_size;
            if (b->mode == B_SCRATCH) src = v->scratch + y * b->w + x0;
            else if (b->mode == B_DIRECT) {
                sa = (b->src + y * b->ss + x0) & m;
                flat = flat && sa + r <= v->vram_size && (sa + r <= d || d + r <= sa);
                src = vr + sa;
            }
            if (flat) break;                            // (and a run that isn't: the short kind)
        }
        if (flat && b->op != 2) {
            if (b->mode == B_FILL) memset(vr + d, b->value, r);
            else memcpy(vr + d, src, r);
            budget -= (r + BLIT_FAST - 1) / BLIT_FAST;         // r <= budget * BLIT_FAST
        } else {
            if (flat) {                                 // skipping, between flat stretches
                uint8_t *dp = vr + d;
                const uint8_t skip = b->value;
                for (uint32_t k = 0; k < r; k++) {
                    uint8_t c = src[k];
                    if (c != skip) dp[k] = c;
                }
            } else if (b->mode == B_FILL) {
                for (uint32_t k = 0; k < r; k++) vr[(d + k) & m] = b->value;
            } else if (b->mode == B_SCRATCH) {
                for (uint32_t k = 0; k < r; k++)
                    if (b->op == 1 || src[k] != b->value) vr[(d + k) & m] = src[k];
            } else if (b->back) {
                // byte by byte in the chosen direction, so steps can't change the result
                for (uint32_t k = r; k-- > 0;) {
                    uint8_t c = vr[(sa + k) & m];
                    if (b->op == 1 || c != b->value) vr[(d + k) & m] = c;
                }
            } else {
                for (uint32_t k = 0; k < r; k++) {
                    uint8_t c = vr[(sa + k) & m];
                    if (b->op == 1 || c != b->value) vr[(d + k) & m] = c;
                }
            }
            budget -= r;
        }
        b->j += r;
        if (b->j == b->w) { b->j = 0; b->i++; }
    }
    return v->busy;
}

// A register's value as a read would return it, without the read's side
// effects (the stream registers step after a read: read_reg).
static uint8_t peek_reg(const vdp_t *v, uint8_t a) {
    const uint8_t *g = v->regs;
    if (a <= 3) return (uint8_t)"CVDP"[a];
    switch (a) {
    case R_VERSION: return VDP_VERSION;
    case R_VRAM_SIZE: return (uint8_t)(v->vram_size >> 16);
    case R_CAPS: return v->caps;
    case R_PORT: return v->port;
    case R_CLKOUT: return v->clkout;
    case R_HOSTCLK: return (uint8_t)v->hostclk;
    case R_HOSTCLK + 1: return v->hostclk_hi;
    case R_CTRL: return (uint8_t)((v->commit ? CTRL_COMMIT : 0) | (g[R_CTRL] & (CTRL_AUTO | CTRL_DISPLAY)));
    case R_VDATA0: return v->prefetch[0];
    case R_VDATA1: return v->prefetch[1];
    case R_PAL_DATA: return v->pal[g[R_PAL_INDEX] * 3 + v->pal_sub];
    }
    return writable(a) ? g[a] : 0;
}

static uint8_t read_reg(vdp_t *v, uint8_t a) {
    uint8_t b = peek_reg(v, a);
    if (a == R_VDATA0) ptr_step(v, 0);
    else if (a == R_VDATA1) ptr_step(v, 1);
    else if (a == R_HOSTCLK) v->hostclk_hi = (uint8_t)(v->hostclk >> 8);   // latches 0x71
    else if (a == R_PAL_DATA) pal_step(v);
    return b;
}

uint8_t vdp_peek_data(const vdp_t *v) { return peek_reg(v, v->sel); }

// The registers a write only stores (write_reg's default, no side effect):
// IRQ_ENABLE, IRQ_LINE, FLAG_SRC, BACKDROP, STEP0, STEP1, WINDOW and the
// layers, the blitter's parameters (not BLT_OP). Reads return the byte.
static bool plain_reg(uint8_t a) {
    return a == 0x09 || a == 0x0B || a == 0x0C || a == 0x0D || a == 0x0E || a == 0x13 || a == 0x14 || a == 0x1B ||
           a == 0x1C || (a >= 0x28 && a <= 0x4F) || (a >= 0x60 && a <= 0x6E);
}

// A data-port write to such a register, the short way (bus.c's fast path,
// Q-28: back-to-back OUTs at 8 MHz leave ~500 CPU cycles each): false, and
// nothing done, if the selected register isn't one or a blit is running
// (vdp_write_data then finishes it, or ignores a blitter register).
bool vdp_write_plain(vdp_t *v, uint8_t value) {
    uint8_t a = v->sel;
    if (v->busy || !plain_reg(a)) return false;
    v->regs[a] = value;
    if (a == 0x0E || (a >= 0x28 && a < 0x50)) v->shadow_dirty = true;
    v->sel = (uint8_t)(a + 1);
    return true;
}
uint8_t vdp_peek_reg(const vdp_t *v, uint8_t a) { return peek_reg(v, a); }

// The select table (bus.c, Q-28): t[a] = register a as a read returns it.
// vdp_table_live refreshes the registers that change without being written
// themselves (a stream's prefetch, the palette's step, CTRL.COMMIT, the IRQ
// latches, HOSTCLK); a written register's own entry is the caller's.
void vdp_table_live(const vdp_t *v, uint8_t *t) {
    static const uint8_t live[] = {R_CTRL, R_IRQ_STATUS, R_VDATA0, R_VDATA1, R_PAL_DATA, R_HOSTCLK, R_HOSTCLK + 1};
    for (unsigned i = 0; i < sizeof live; i++) t[live[i]] = peek_reg(v, live[i]);
}

// After a data-port cycle on register a (a write of d, or a read): the
// entries it can change, and only those (it runs in the bus interrupt)
void vdp_table_after(const vdp_t *v, uint8_t *t, uint8_t a, bool write, uint8_t d) {
    if (write && a == R_CTRL && (d & CTRL_RESET)) {
        vdp_table_all(v, t);
        return;
    }
    if (a == R_VDATA0 || a == R_VDATA1) {               // the pointer steps, the prefetch follows
        int ra = a == R_VDATA0 ? R_ADDR0 : R_ADDR1;
        for (int i = 0; i < 3; i++) t[ra + i] = peek_reg(v, (uint8_t)(ra + i));
        t[a] = peek_reg(v, a);
        return;
    }
    if (a == R_PAL_DATA) {                              // the palette steps
        t[R_PAL_INDEX] = peek_reg(v, R_PAL_INDEX);
        t[R_PAL_DATA] = peek_reg(v, R_PAL_DATA);
        return;
    }
    if (a == R_HOSTCLK) t[R_HOSTCLK + 1] = peek_reg(v, R_HOSTCLK + 1);   // a read latches the high byte
    if (!write) return;                                 // other reads change nothing
    t[a] = peek_reg(v, a);
    t[R_IRQ_STATUS] = peek_reg(v, R_IRQ_STATUS);        // a write can start or finish a blit (IRQ_BLIT)
    if (a >= R_ADDR0 && a <= R_ADDR0 + 2) t[R_VDATA0] = peek_reg(v, R_VDATA0);
    else if (a >= R_ADDR1 && a <= R_ADDR1 + 2) t[R_VDATA1] = peek_reg(v, R_VDATA1);
    else if (a == R_PAL_INDEX) t[R_PAL_DATA] = peek_reg(v, R_PAL_DATA);
}

// What a line start can change (line_start: the IRQ latches, COMMIT, HOSTCLK
// at VBLANK): whether register a is one, and their entries
bool vdp_raster_reg(uint8_t a) { return a == R_CTRL || a == R_IRQ_STATUS || a == R_HOSTCLK || a == R_HOSTCLK + 1; }

void vdp_table_raster(const vdp_t *v, uint8_t *t) {
    static const uint8_t r[] = {R_CTRL, R_IRQ_STATUS, R_HOSTCLK, R_HOSTCLK + 1};
    for (unsigned i = 0; i < sizeof r; i++) t[r[i]] = peek_reg(v, r[i]);
}

void vdp_table_all(const vdp_t *v, uint8_t *t) {
    for (int a = 0; a < 256; a++) t[a] = peek_reg(v, (uint8_t)a);
}

static void write_reg(vdp_t *v, uint8_t a, uint8_t b) {
    uint8_t *g = v->regs;
    if (a == R_CLKOUT) {                                    // §4.7
        if (b && (v->caps & VDP_CAPS_CLKOUT) && b != v->clkout) {
            v->clkout = b;
            if (v->on_clkout) v->on_clkout(b);
        }
        return;
    }
    if (!writable(a)) return;
    if (v->busy && a >= R_BLT_SRC && a <= R_BLT_OP) return;   // §4.6: ignored while busy
    switch (a) {
    case R_CTRL:
        if (b & CTRL_RESET) {
            vdp_reset(v);
            return;
        }
        g[a] = b & (CTRL_AUTO | CTRL_DISPLAY);
        if (b & CTRL_COMMIT) v->commit = true;
        return;
    case R_IRQ_STATUS: g[a] &= (uint8_t)~b; return;     // write 1 to clear
    case R_VDATA0: stream_write(v, 0, b); return;
    case R_VDATA1: stream_write(v, 1, b); return;
    case R_PAL_INDEX: g[a] = b; v->pal_sub = 0; return;
    case R_PAL_DATA:
        v->pal[g[R_PAL_INDEX] * 3 + v->pal_sub] = b;
        pal565(v, g[R_PAL_INDEX]);
        pal_step(v);
        return;
    }
    g[a] = b;
    if (a == 0x0E || (a >= 0x28 && a < 0x50)) v->shadow_dirty = true;
    if (a >= R_ADDR0 && a <= R_ADDR0 + 2) fetch(v, 0);   // §4.3: restart and prefetch
    else if (a >= R_ADDR1 && a <= R_ADDR1 + 2) fetch(v, 1);
    else if (a == R_BLT_OP) blit(v, b);
}

void vdp_write_data(vdp_t *v, uint8_t value) {
    uint8_t a = v->sel;
    // §4.6: blitter registers are ignored while busy (write_reg); any other
    // write is queued behind the operation (§4.3), so finish it first
    if (v->busy && !(a >= R_BLT_SRC && a <= R_BLT_OP)) vdp_blit_step(v, 0xFFFFFFFF);
    if (a == R_CTRL && (value & CTRL_RESET)) {          // §5: selection back to 0x00
        vdp_reset(v);
        return;
    }
    write_reg(v, a, value);
    if (!stream(a)) v->sel = (uint8_t)(a + 1);
}

uint8_t vdp_read_data(vdp_t *v) {
    if (v->busy) vdp_blit_step(v, 0xFFFFFFFF);
    uint8_t a = v->sel;
    uint8_t b = read_reg(v, a);
    if (!stream(a)) v->sel = (uint8_t)(a + 1);
    return b;
}

uint8_t vdp_read_stream(vdp_t *v, uint8_t *t) {
    const int n = v->sel == R_VDATA1;
    const int ra = n ? R_ADDR1 : R_ADDR0;
    ptr_step(v, n);
    for (int i = 0; i < 3; i++) t[ra + i] = v->regs[ra + i];
    return t[n ? R_VDATA1 : R_VDATA0] = v->prefetch[n];
}

bool vdp_out(vdp_t *v, uint8_t n, uint8_t value) {
    if (n == v->port) vdp_write_data(v, value);
    else if (n == v->port + 1) vdp_write_control(v, value);
    else return false;
    return true;
}

bool vdp_inp(vdp_t *v, uint8_t n, uint8_t *value) {
    if (n == v->port) *value = vdp_read_data(v);
    else if (n == v->port + 1) *value = vdp_read_status(v);
    else return false;
    return true;
}

// One bus cycle as the firmware's bus path applies it (bus.c drain): OUT or
// INP n, then what to stage for the next INP, the data byte in bits 0-7 and
// STATUS in 8-15 (bus_stage). *ours is false for other ports (returns 0).
// One call, so the compiler inlines the register paths (Q-28: the time from
// a cycle's TPB to its answer staged is the host's budget).
uint32_t vdp_bus_cycle(vdp_t *v, uint8_t n, uint8_t d, bool inp, bool *ours) {
    if (n == v->port) {
        if (inp) (void)vdp_read_data(v);
        else vdp_write_data(v, d);
    } else if (n == v->port + 1) {
        if (!inp) v->sel = d;           // a select; a STATUS read has no side effects
    } else {
        *ours = false;
        return 0;
    }
    *ours = true;
    return peek_reg(v, v->sel) | (uint32_t)vdp_read_status(v) << 8;
}

// ---- display (§2) ----

static uint32_t ceil_div(uint32_t a, uint32_t b) { return (a + b - 1) / b; }

bool vdp_layer(const vdp_t *v, int base, uint32_t ww, uint32_t wh, vdp_layer_t *ly) {
    const uint8_t *a = v->active;
    uint8_t type = a[base + L_TYPE];
    ly->kind = type & 3;
    if (ly->kind == 0) return false;
    uint8_t sc = a[base + L_SCALE];
    ly->sh = 1 << ((sc & 7) < 4 ? (sc & 7) : 4);
    ly->sv = 1 << (((sc >> 4) & 7) < 4 ? ((sc >> 4) & 7) : 4);
    ly->bpp = 1 << ((type >> 2) & 3);
    uint32_t nw = ceil_div(ww, (uint32_t)ly->sh), nh = ceil_div(wh, (uint32_t)ly->sv);
    ly->cell_h = ly->kind == 2 ? ((type & 0x10) ? 16 : 8) : ly->kind == 3 ? 8 : 1;
    uint32_t stride = get16(a, base + L_STRIDE), rows = get16(a, base + L_ROWS);
    if (ly->kind == 1) {
        if (!stride) stride = ceil_div(nw * (uint32_t)ly->bpp, 8);
        ly->width_px = stride * 8 / (uint32_t)ly->bpp;
    } else {
        if (!stride) stride = 2 * ceil_div(nw, 8);
        ly->width_px = stride / 2 * 8;
    }
    if (!rows) rows = ceil_div(nh, (uint32_t)ly->cell_h);
    ly->height_px = rows * (uint32_t)ly->cell_h;
    if (ly->width_px == 0 || ly->height_px == 0) return false;     // §2.2: shows nothing
    ly->stride = stride;
    ly->trans = (type & 0x20) != 0;
    ly->base = get24(a, base + L_BASE);
    ly->pattern = get16(a, base + L_PATTERN) << 8;
    ly->sx = get16(a, base + L_SCROLL_X);
    ly->sy = get16(a, base + L_SCROLL_Y);
    ly->off = a[base + L_PAL_OFFSET];
    return true;
}

// Palette index of the layer's pixel at window position (wx, wy), or -1 if transparent.
static int pixel(const vdp_t *v, const vdp_layer_t *ly, uint32_t wx, uint32_t wy) {
    const uint8_t *vr = v->vram;
    uint32_t m = v->mask;
    uint32_t x = (wx / (uint32_t)ly->sh + ly->sx) % ly->width_px;
    uint32_t y = (wy / (uint32_t)ly->sv + ly->sy) % ly->height_px;
    int bpp = ly->bpp;
    if (ly->kind == 1) {                                            // bitmap
        uint32_t bits = x * (uint32_t)bpp;
        uint8_t byte = vr[(ly->base + y * ly->stride + (bits >> 3)) & m];
        int val = (byte >> (8 - bpp - (int)(bits & 7))) & ((1 << bpp) - 1);
        if (ly->trans && val == 0) return -1;
        return bpp < 8 ? (val + ly->off) & 0xFF : val;
    }
    uint32_t e = ly->base + y / (uint32_t)ly->cell_h * ly->stride + (x >> 3) * 2;
    if (ly->kind == 2) {                                            // text
        uint8_t code = vr[e & m], attr = vr[(e + 1) & m];
        uint8_t glyph = vr[(ly->pattern + code * (uint32_t)ly->cell_h + y % (uint32_t)ly->cell_h) & m];
        int nib = (glyph >> (7 - (x & 7))) & 1 ? attr & 15 : attr >> 4;
        if (ly->trans && nib == 0) return -1;
        return (ly->off + nib) & 0xFF;
    }
    uint32_t w = vr[e & m] | (uint32_t)vr[(e + 1) & m] << 8;       // tile
    uint32_t tx = x & 7, ty = y & 7;
    if (w & 0x400) tx = 7 - tx;
    if (w & 0x800) ty = 7 - ty;
    uint32_t bits = tx * (uint32_t)bpp;
    uint8_t byte = vr[(ly->pattern + (w & 0x3FF) * 8 * (uint32_t)bpp + ty * (uint32_t)bpp + (bits >> 3)) & m];
    int val = (byte >> (8 - bpp - (int)(bits & 7))) & ((1 << bpp) - 1);
    if (ly->trans && val == 0) return -1;
    if (bpp == 8) return val;
    int mult = bpp == 4 ? 16 : bpp == 2 ? 4 : 2;
    return (int)((ly->off + (w >> 12) * (uint32_t)mult + (uint32_t)val) & 0xFF);
}

static void render_line(vdp_t *v, uint32_t sy) {
    const uint8_t *a = v->active;
    uint32_t wxo = get16(a, R_WINDOW), wyo = get16(a, R_WINDOW + 2);
    uint32_t ww = get16(a, R_WINDOW + 4), wh = get16(a, R_WINDOW + 6);
    uint8_t back = a[R_BACKDROP];
    bool show = (v->regs[R_CTRL] & CTRL_DISPLAY) != 0;
    int32_t wy = (int32_t)sy - (int32_t)wyo;
    bool in_rows = show && wy >= 0 && (uint32_t)wy < wh;
    vdp_layer_t l0, l1;
    bool h0 = in_rows && vdp_layer(v, R_L0, ww, wh, &l0);
    bool h1 = in_rows && vdp_layer(v, R_L1, ww, wh, &l1);
    for (int32_t sx = 0; sx < VDP_W; sx++) {
        int c = back;
        int32_t wx = sx - (int32_t)wxo;
        if (in_rows && wx >= 0 && (uint32_t)wx < ww) {
            int p = h1 ? pixel(v, &l1, (uint32_t)wx, (uint32_t)wy) : -1;
            if (p < 0 && h0) p = pixel(v, &l0, (uint32_t)wx, (uint32_t)wy);
            if (p >= 0) c = p;
        }
        v->line[sx] = (uint8_t)c;
    }
    v->line_fn(v->line_ctx, (int)sy, v->line, v->pal);
}

// ---- time (§2.3, §4.4, §4.5) ----

static void line_start(vdp_t *v, uint32_t line) {
    uint8_t *g = v->regs;
    if (line == 0) v->line_seen = false;
    if (line == get16(g, R_IRQ_LINE)) {
        v->line_seen = true;
        g[R_IRQ_STATUS] |= IRQ_LINE;
    }
    if (line < VDP_VBLANK_LINE && v->line_fn) render_line(v, line);
    if (line == VDP_VBLANK_LINE) {
        g[R_IRQ_STATUS] |= IRQ_VBLANK;
        if ((g[R_CTRL] & CTRL_AUTO) || v->commit) {
            // the shadowed registers (§4.2): BACKDROP, then WINDOW,
            // L0 and L1 in one run. Not a walk over all 256: on the card
            // this runs in the bus service, which an INP right after an
            // OUT waits on (SPEC 3.2, Q-28)
            // (only if one was written: active already equals regs otherwise;
            // ~80 CPU cycles a frame with interrupts off on the card, Q-28)
            if (v->shadow_dirty) {
                v->active[0x0E] = g[0x0E];
                memcpy(&v->active[0x28], &g[0x28], 0x50 - 0x28);
                v->shadow_dirty = false;
            }
            v->commit = false;
        }
        vdp_latch_pal(v);
        v->frames++;
        uint32_t u = (v->host_hz + 5000) / 10000;          // §4.7
        v->hostclk = (uint16_t)(u > 0xFFFF ? 0xFFFF : u);
    }
}

void vdp_advance(vdp_t *v, uint32_t dots) {
    while (dots > 0) {
        uint32_t to_line = VDP_LINE_DOTS - v->dot % VDP_LINE_DOTS;
        if (dots < to_line) {
            v->dot += dots;
            return;
        }
        dots -= to_line;
        v->dot = (v->dot + to_line) % VDP_FRAME_DOTS;
        line_start(v, v->dot / VDP_LINE_DOTS);
    }
}
