// Host test for the C core (firmware/src/vdp_core.c) against the reference
// model: replays each conformance program's port traffic, recorded with its
// timing by vdp_trace.mjs, and writes the final frame as RGBA for
// vdp_frames.py to hash against conformance/expected.json. Every INP must
// also read back exactly what the model returned.
// usage: vdp_test DIR   (DIR from vdp_trace.mjs; writes DIR/NAME.rgba)
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "../src/vdp_core.h"
#include "../src/vdp_render.h"
#include "../src/bus_core.h"

static uint8_t vram[256 * 1024], scratch[64 * 1024];
static uint8_t frame[VDP_W * VDP_H * 4];

static long fast_lines, fast_bad;

static void on_line(void *ctx, int sy, const uint8_t *idx, const uint8_t *pal) {
    // the fast renderer (vdp_render.c) must draw the same line from the same state
    uint8_t fast[VDP_W];
    vdp_render_idx((const vdp_t *)ctx, (uint32_t)sy, fast);
    fast_lines++;
    if (memcmp(fast, idx, VDP_W) && fast_bad++ < 3)
        printf("FAIL vdp render: line %d differs from the reference renderer\n", sy);
    uint8_t *o = frame + (size_t)sy * VDP_W * 4;
    for (int x = 0; x < VDP_W; x++, o += 4) {
        o[0] = pal[idx[x] * 3];
        o[1] = pal[idx[x] * 3 + 1];
        o[2] = pal[idx[x] * 3 + 2];
        o[3] = 255;
    }
}

// The card runs blits in steps (bus.c, v->blit_async), so a blit's setup and
// the 1802's next STATUS read can overlap: bus.c stages STATUS.BUSY before it
// applies the OUT that starts one (bus_starts_blit). Check that rule against
// the core: the word that starts a copy is recognised, BUS_ST_BUSY is the
// core's BUSY bit, and nothing else starts one (not while busy, not op 3).
static int blit_start_test(void) {
    static uint8_t vr[256 * 1024], sc[64 * 1024];
    vdp_t v;
    vdp_init(&v, vr, sizeof vr, 2, 0x13, sc, sizeof sc, NULL, NULL);
    v.blit_async = true;
    // a 4 KiB copy: SRC 0, DST 0x10000, W 64, H 64, strides 64, value 0, op 1
    const uint8_t regs[16] = {0, 0, 0, 0, 0, 1, 64, 0, 64, 0, 64, 0, 64, 0, 0, 1};
    int bad = 0;
    for (int round = 0; round < 2; round++) {
        bus_event(&v, bus_word(3, 0x60, false));
        for (int i = 0; i < 16; i++) {
            uint32_t w = bus_word(2, regs[i], false);
            bool starts = bus_starts_blit(&v, w);
            bool want = i == 15 && round == 0;           // round 1: still busy, ignored
            if (starts != want && bad++ < 3)
                printf("FAIL bus blit start: round %d byte %d starts=%d\n", round, i, starts);
            bus_event(&v, w);
        }
        if (!((bus_stage(&v) >> 8) & BUS_ST_BUSY) && bad++ < 3)
            printf("FAIL bus blit start: STATUS not BUSY after BLT_OP (round %d)\n", round);
    }
    bus_event(&v, bus_word(3, 0x6F, false));
    if (bus_starts_blit(&v, bus_word(2, 3, false)) && bad++ < 3) printf("FAIL bus blit start: op 3 starts\n");
    while (vdp_blit_step(&v, 2048)) {}
    if ((bus_stage(&v) >> 8) & BUS_ST_BUSY && bad++ < 3) printf("FAIL bus blit start: BUSY after the end\n");
    return bad;
}

int main(int argc, char **argv) {
    if (argc < 2) return 2;
    if (blit_start_test()) { printf("FAIL bus blit start\n"); return 1; }
    printf("ok   bus: STATUS.BUSY staged before a blit starts (bus_starts_blit)\n");
    char path[512], name[128];
    snprintf(path, sizeof path, "%s/list.txt", argv[1]);
    FILE *list = fopen(path, "r");
    if (!list) { printf("FAIL vdp core: no %s\n", path); return 1; }
    int failures = 0, programs = 0;
    long ahead_checked = 0, stream_fast = 0;
    while (fscanf(list, "%127s", name) == 1) {
        snprintf(path, sizeof path, "%s/%s.trace", argv[1], name);
        FILE *f = fopen(path, "r");
        if (!f) { printf("FAIL vdp core %s: no trace\n", name); failures++; continue; }
        vdp_t v;
        vdp_init(&v, vram, sizeof vram, 2, 0x13, scratch, sizeof scratch, on_line, &v);
        v.host_hz = 1789773;                // the model's host (vdp_trace.mjs): HOSTCLK the same
        unsigned long dots, now = 0;
        char kind;
        unsigned n, val;
        int bad = 0, accesses = 0;
        uint8_t tab[256], all[256];             // bus.c's select table, kept as the card keeps it
        vdp_table_all(&v, tab);
        while (fscanf(f, "%lu %c", &dots, &kind) == 2) {
            vdp_advance(&v, (uint32_t)(dots - now));
            vdp_table_live(&v, tab);            // (the card: each line's doorbell)
            now = dots;
            if (kind == 'e') break;
            if (fscanf(f, "%u %u", &n, &val) != 2) { bad++; break; }
            accesses++;
            // through the firmware's path: bus_mon's word into bus_event, and
            // each INP answered from what bus_stage had ready beforehand
            uint32_t staged = bus_stage(&v);
            uint8_t got = (uint8_t)(n == 2 ? staged : n == 3 ? staged >> 8 : 0xFF);
            uint32_t w = bus_word((uint8_t)n, (uint8_t)val, kind == 'i');
            // bus.c's stream read-ahead: k more INPs of VDATA0/1 answer what it says
            if (n == 2 && kind == 'i' && (v.sel == 0x15 || v.sel == 0x1D) && !v.busy) {
                vdp_t c = v;                    // (INPs only read VRAM)
                for (uint32_t k = 0; k <= 8; k++) {
                    uint8_t want = vdp_stream_ahead(&v, v.sel == 0x1D, k);
                    if (vdp_peek_data(&c) != want && bad++ < 3)
                        printf("FAIL vdp core %s: stream read-ahead %u INPs on gives %02X, the INPs %02X (dot %lu)\n",
                               name, (unsigned)k, want, vdp_peek_data(&c), dots);
                    bool o;
                    (void)vdp_bus_cycle(&c, 2, 0, true, &o);
                }
                ahead_checked++;
            }
            bool ours;
            const uint8_t a = v.sel;
            uint32_t next;
            if (BUS_N(w) == 2 && !BUS_MRD(w) && vdp_write_plain(&v, BUS_D(w))) {   // bus.c's fast path
                ours = true;
                tab[a] = BUS_D(w);
                next = bus_stage(&v);
            } else if (BUS_N(w) == 2 && BUS_MRD(w) && (a == 0x15 || a == 0x1D) && !v.busy) {   // and a stream's
                ours = true;
                uint8_t d = vdp_read_stream(&v, tab);
                next = bus_stage(&v);
                if ((uint8_t)next != d && bad++ < 3)
                    printf("FAIL vdp core %s: vdp_read_stream gave %02X, the register reads %02X\n", name, d, (unsigned)(uint8_t)next);
                stream_fast++;
            } else {
                next = vdp_bus_cycle(&v, BUS_N(w), BUS_D(w), BUS_MRD(w), &ours);
                if (ours && BUS_N(w) == 2) vdp_table_after(&v, tab, a, !BUS_MRD(w), BUS_D(w));
            }
            vdp_table_all(&v, all);
            for (int r = 0; r < 256; r++)
                if (tab[r] != all[r] && bad++ < 3)
                    printf("FAIL vdp core %s: select table [%02X] %02X, the register reads %02X (after %c %u %02X at dot %lu)\n",
                           name, r, tab[r], all[r], kind, n, val, dots);
            if (ours && next != bus_stage(&v) && bad++ < 3)     // the bus path's one call
                printf("FAIL vdp core %s: vdp_bus_cycle staged %04X, bus_stage %04X\n", name,
                       (unsigned)next, (unsigned)bus_stage(&v));
            if (kind == 'i' && got != val && bad++ < 3)
                printf("FAIL vdp core %s: INP %u at dot %lu staged %02X, the model read %02X\n", name, n, dots, got, val);
        }
        fclose(f);
        if (bad) failures++;
        snprintf(path, sizeof path, "%s/%s.rgba", argv[1], name);
        FILE *o = fopen(path, "wb");
        fwrite(frame, 1, sizeof frame, o);
        fclose(o);
        programs++;
        (void)accesses;
    }
    fclose(list);
    if (fast_bad) { printf("FAIL vdp render: %ld of %ld lines differ\n", fast_bad, fast_lines); return 1; }
    printf("ok   vdp render: fast renderer = reference on all %ld lines of every frame\n", fast_lines);
    if (failures) { printf("FAIL vdp core: %d of %d programs read differently\n", failures, programs); return 1; }
    if (!stream_fast) { printf("FAIL vdp core: no stream INP took the fast path\n"); return 1; }
    printf("ok   vdp core: %ld stream INPs the short way (vdp_read_stream), the select table exact after each\n", stream_fast);
    if (!ahead_checked) { printf("FAIL vdp core: no stream INP to check the read-ahead on\n"); return 1; }
    printf("ok   vdp core: the stream read-ahead right %ld INPs on at each of %ld stream INPs\n", 8L, ahead_checked);
    printf("ok   vdp core: %d programs (conformance suite, demos) replayed through vdp_bus_cycle (= bus_stage after each, the select table kept exact), every INP staged as the model read it\n", programs);
    return 0;
}
