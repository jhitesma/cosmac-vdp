// Host test for the blitter in steps (v->blit_async, as the firmware runs
// it): random fills and copies, overlapping or not, wrapping VRAM or not,
// with random step budgets, must leave VRAM exactly as the same operation
// run at once (the model's way, checked by the replay test), with BUSY
// set until done, blitter registers ignored meanwhile, and the
// blit-done interrupt latched at the end.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "../src/vdp_core.h"

#define VS (256 * 1024)
static uint8_t va[VS], vb[VS], sa[4096], sb[4096];
static uint32_t seed = 1802;
static uint32_t rnd(void) { seed = seed * 1103515245u + 12345u; return seed >> 8; }

static void reg(vdp_t *v, uint8_t a, uint32_t val, int n) {
    vdp_write_control(v, a);
    for (int i = 0; i < n; i++) vdp_write_data(v, (uint8_t)(val >> (8 * i)));
}

// bytes done so far (a copy through scratch reads its source first)
static uint32_t progress(const vdp_t *v) {
    const vdp_blit_t *b = &v->blt;
    return (b->mode == B_SCRATCH ? b->fi * b->w + b->fj : 0) + b->i * b->w + b->j;
}
static uint32_t total(const vdp_t *v) { return (v->blt.mode == B_SCRATCH ? 2 : 1) * v->blt.w * v->blt.h; }

int main(void) {
    vdp_t a, b;
    int fails = 0, ops = 3000;
    vdp_init(&a, va, VS, 2, 0x13, sa, sizeof sa, NULL, NULL);
    vdp_init(&b, vb, VS, 2, 0x13, sb, sizeof sb, NULL, NULL);
    b.blit_async = true;
    for (uint32_t i = 0; i < VS; i++) va[i] = vb[i] = (uint8_t)rnd();
    for (int k = 0; k < ops && fails < 3; k++) {
        uint32_t src = rnd() & 0x3FFFF, dst = rnd() % 8 ? (src + (rnd() % 600) - 300) & 0x3FFFF : rnd() & 0x3FFFF;
        if (rnd() % 10 == 0) dst = 0x3FFFF - rnd() % 100;           // wrap the end of VRAM
        uint32_t w = rnd() % 5 ? rnd() % 90 : rnd() % 400, h = rnd() % 5 ? rnd() % 40 : rnd() % 200;
        uint32_t ss = rnd() % 3 ? w + rnd() % 8 : rnd() % 700, ds = rnd() % 3 ? w + rnd() % 8 : rnd() % 700;
        uint8_t op = (uint8_t)(rnd() % 4), val = (uint8_t)(rnd() % 4);
        vdp_t *vs[2] = {&a, &b};
        for (int n = 0; n < 2; n++) {
            vdp_t *v = vs[n];
            v->regs[0x0A] = 0;
            reg(v, 0x60, src, 3); reg(v, 0x63, dst, 3); reg(v, 0x66, w, 2); reg(v, 0x68, h, 2);
            reg(v, 0x6A, ss, 2); reg(v, 0x6C, ds, 2); reg(v, 0x6E, val, 1); reg(v, 0x6F, op, 1);
        }
        if (op <= 2 && w * h > 0 && !(vdp_read_status(&b) & 0x40)) { printf("FAIL blit: not BUSY after BLT_OP\n"); fails++; }
        if (b.busy) {                                                // ignored while busy
            uint8_t before = b.regs[0x66];
            reg(&b, 0x66, before ^ 0x55, 1);
            if (b.regs[0x66] != before) { printf("FAIL blit: BLT_W written while busy\n"); fails++; }
        }
        for (bool more = b.busy; more;) {
            // each step bounded by its budget (on the card a step runs with
            // interrupts off: an unbounded one held them off for a whole
            // 32 KB fill, Q-28)
            uint32_t budget = 1 + rnd() % 300, before = progress(&b);
            more = vdp_blit_step(&b, budget);
            uint32_t did = (more ? progress(&b) : total(&b)) - before;
            if (did > budget * VDP_BLIT_FAST) {
                printf("FAIL blit %d: op %u %ux%u: a step of budget %u did %u bytes\n", k, op, w, h, budget, did);
                fails++;
                while (vdp_blit_step(&b, 0xFFFFFFFF)) {}
                break;
            }
        }
        if (vdp_read_status(&b) & 0x40) { printf("FAIL blit: BUSY after the end\n"); fails++; }
        if ((a.regs[0x0A] & 4) != (b.regs[0x0A] & 4)) { printf("FAIL blit %d: done interrupt differs\n", k); fails++; }
        if (memcmp(va, vb, VS)) {
            printf("FAIL blit %d: op %u src %05X dst %05X %ux%u strides %u/%u: VRAM differs\n", k, op, src, dst, w, h, ss, ds);
            fails++;
            memcpy(vb, va, VS);
        }
    }
    if (fails) return 1;
    printf("ok   vdp blit: %d random operations in random steps = at once, each step within its budget (BUSY, ignored writes, done IRQ)\n", ops);
    return 0;
}
