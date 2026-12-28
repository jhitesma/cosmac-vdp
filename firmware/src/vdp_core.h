// COSMAC VDP core: the card of SPEC.md v0.3 in portable C (no SDK calls), a
// line-for-line port of the reference model model/vdp.js. Where the two
// disagree, the model (and above it the spec) is right. Host-tested against
// the conformance suite (firmware/test/vdp_test.c): the same port reads and
// writes at the same times must give the same frames, bit for bit.
//
// Host side: vdp_out / vdp_inp (the 1802's OUT/INP on ports P and P + 1).
// Time: vdp_advance(dots), in 25.2 MHz pixel clocks (§2.3). Each visible
// line is rendered at its start into palette indices and handed to the
// line callback, with the palette as it is at that moment.
#pragma once
#include <stdbool.h>
#include <stdint.h>

#define VDP_VERSION     0x03
#define VDP_CAPS_CLKOUT 0x10    // CAPS bit 4: CLKOUT (§4.7)
#define VDP_W           640
#define VDP_H           480
#define VDP_LINE_DOTS   800
#define VDP_FRAME_LINES 525
#define VDP_VBLANK_LINE 480
#define VDP_FRAME_DOTS  (VDP_LINE_DOTS * VDP_FRAME_LINES)

typedef struct vdp vdp_t;

// vdp_blit_step(v, budget) does at most budget bytes one at a time, or
// budget x VDP_BLIT_FAST bytes by memset/memcpy.
#define VDP_BLIT_FAST 8

// A blitter operation in progress (vdp_core.c). mode: how it runs.
enum { B_FILL, B_SCRATCH, B_DIRECT };
typedef struct {
    uint8_t op, mode, value;
    bool back;
    uint32_t src, dst, w, h, ss, ds, i, j;
    uint32_t fi, fj;        // B_SCRATCH: the source read into scratch so far (row, column)
} vdp_blit_t;
// sy: screen line; idx: 640 palette indices; pal: 256 x RGB.
typedef void (*vdp_line_fn)(void *ctx, int sy, const uint8_t *idx, const uint8_t *pal);

struct vdp {
    uint8_t *vram;
    uint32_t vram_size, mask;
    uint8_t port, caps;
    uint8_t regs[256];      // written values; shadowed ones pending
    uint8_t active[256];    // shadowed registers as displayed
    uint8_t pal[768];
    uint16_t pal565[512];   // pal as RGB565, twice over (index + bank needs no & 0xFF), for
                            // the fast renderer (vdp_render.h)
    uint8_t pal_next[768];  // entries for the next vertical blank (vdp_set_pal_at_vblank)
    uint32_t pal_pend[8];   // which
    uint8_t prefetch[2];
    uint8_t sel, pal_sub;
    bool commit, line_seen;
    bool shadow_dirty;      // a shadowed register (BACKDROP, 0x28-0x4F) written since the last commit (an optimisation)
    uint32_t dot;           // position in the frame, 0 .. VDP_FRAME_DOTS - 1
    uint32_t frames;
    uint32_t resets;        // vdp_reset calls, watched by the Q terminal (screen.c, SPEC §3.5)
    // §4.7: CLKOUT as written (power-on 18; not reset); on_clkout, if set, is called when a
    // write changes it (from the bus service: keep it short). host_hz is the host clock the
    // platform measures (0 = none), taken into HOSTCLK at each vertical blank.
    uint8_t clkout, hostclk_hi;
    uint16_t hostclk;
    uint32_t host_hz;
    void (*on_clkout)(uint8_t units);
    bool busy, blit_async;  // a blit in progress; whether it runs in steps
    vdp_blit_t blt;
    uint8_t *scratch;       // the blitter's copy buffer (see vdp_init)
    uint32_t scratch_size;
    vdp_line_fn line_fn;
    void *line_ctx;
    uint8_t line[VDP_W];
};

// vram: vram_size bytes, a power of two, at least 256 KiB. scratch: a buffer
// for overlap-safe blitter copies (SPEC §4.6: as if the whole source were
// read first); a copy larger than it falls back to a direction-chosen copy,
// which is the same unless source and destination overlap with different
// strides. Powers on (§5).
void vdp_init(vdp_t *v, uint8_t *vram, uint32_t vram_size, uint8_t port, uint8_t caps,
              uint8_t *scratch, uint32_t scratch_size, vdp_line_fn fn, void *ctx);
void vdp_power_on(vdp_t *v);
void vdp_reset(vdp_t *v);                       // CTRL.RESET and /CLEAR
// Set palette entry i (as PAL_DATA would; the RGB565 copy too).
void vdp_set_pal(vdp_t *v, int i, uint8_t r, uint8_t g, uint8_t b);
// The same at the next vertical blank, with any others set so (the Q
// terminal's ReGIS colour map, SPEC §3.5: colour cycling without tearing);
// vdp_latch_pal applies them now (the raster does at line 480).
void vdp_set_pal_at_vblank(vdp_t *v, int i, uint8_t r, uint8_t g, uint8_t b);
void vdp_latch_pal(vdp_t *v);

void vdp_write_control(vdp_t *v, uint8_t value);
uint8_t vdp_read_status(const vdp_t *v);
void vdp_write_data(vdp_t *v, uint8_t value);
uint8_t vdp_read_data(vdp_t *v);
bool vdp_out(vdp_t *v, uint8_t n, uint8_t value);       // false: not our port
bool vdp_inp(vdp_t *v, uint8_t n, uint8_t *value);
// OUT / INP n (inp) as the bus path applies it, and the answer to stage
// next (data | STATUS << 8); *ours false for other ports (vdp_core.c)
uint32_t vdp_bus_cycle(vdp_t *v, uint8_t n, uint8_t d, bool inp, bool *ours);
// The byte the next data-port INP will return, without its side effects
// (the bus firmware stages it for the PIO before the INP arrives).
uint8_t vdp_peek_data(const vdp_t *v);
// The byte a stream register (VDATA0: n 0, VDATA1: n 1) will answer after k
// more data-port INPs of it, nothing else in between (bus.c's read-ahead, Q-28)
uint8_t vdp_stream_ahead(const vdp_t *v, int n, uint32_t k);
// A data-port INP of VDATA0/1 (the one selected; no blit running) the short
// way: as vdp_read_data, with the select table t kept (as vdp_table_after);
// returns the next answer, the new prefetch (bus.c's fast path, Q-28)
uint8_t vdp_read_stream(vdp_t *v, uint8_t *t);
// A data-port write to a register that only stores it (no side effects), done the
// short way; false (nothing done) for any other register or while a blit runs
bool vdp_write_plain(vdp_t *v, uint8_t value);
// Register a as a read would return it, no side effects (bus.c's select table, Q-28)
uint8_t vdp_peek_reg(const vdp_t *v, uint8_t a);
// The select table: every register's read value (all), or those that change
// without being written themselves (live)
void vdp_table_all(const vdp_t *v, uint8_t *t);
void vdp_table_live(const vdp_t *v, uint8_t *t);
// the registers a line start can change, and their entries
bool vdp_raster_reg(uint8_t a);
void vdp_table_raster(const vdp_t *v, uint8_t *t);
// after a data-port cycle on register a (write: the byte d): the entries it changed
void vdp_table_after(const vdp_t *v, uint8_t *t, uint8_t a, bool write, uint8_t d);
bool vdp_irq(const vdp_t *v);                   // /INT low
bool vdp_flag(const vdp_t *v);                  // /FLAG low
// Advance the raster. Each visible line is rendered at its start by the
// slow reference renderer only if a line callback was given (fn != NULL);
// firmware passes NULL and renders with vdp_render.h instead.
void vdp_advance(vdp_t *v, uint32_t dots);
// With v->blit_async set, BLT_OP only starts the operation (STATUS.BUSY);
// this does up to budget more bytes of it (eight times as many where it
// can memset or memcpy, so a step's time is about the same). True while it
// isn't done. While
// busy, blitter register writes are ignored (§4.6) and any other data-port
// access finishes it first (§4.3).
bool vdp_blit_step(vdp_t *v, uint32_t budget);
// The raster's line, 0-524 (0-479 visible).
static inline uint32_t vdp_line(const vdp_t *v) { return v->dot / VDP_LINE_DOTS; }

// A layer as displayed (§2.1, §2.2), from the active registers: false if
// it is off or shows nothing. Shared by both renderers.
typedef struct {
    int kind, bpp, cell_h, sh, sv;
    uint32_t stride, width_px, height_px, base, pattern, sx, sy;
    bool trans;
    uint8_t off;
} vdp_layer_t;
bool vdp_layer(const vdp_t *v, int base, uint32_t ww, uint32_t wh, vdp_layer_t *ly);
