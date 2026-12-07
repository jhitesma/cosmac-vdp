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

int main(int argc, char **argv) {
    if (argc < 2) return 2;
    char path[512], name[128];
    snprintf(path, sizeof path, "%s/list.txt", argv[1]);
    FILE *list = fopen(path, "r");
    if (!list) { printf("FAIL vdp core: no %s\n", path); return 1; }
    int failures = 0, programs = 0;
    while (fscanf(list, "%127s", name) == 1) {
        snprintf(path, sizeof path, "%s/%s.trace", argv[1], name);
        FILE *f = fopen(path, "r");
        if (!f) { printf("FAIL vdp core %s: no trace\n", name); failures++; continue; }
        vdp_t v;
        vdp_init(&v, vram, sizeof vram, 2, 0x03, scratch, sizeof scratch, on_line, &v);
        unsigned long dots, now = 0;
        char kind;
        unsigned n, val;
        int bad = 0, accesses = 0;
        while (fscanf(f, "%lu %c", &dots, &kind) == 2) {
            vdp_advance(&v, (uint32_t)(dots - now));
            now = dots;
            if (kind == 'e') break;
            if (fscanf(f, "%u %u", &n, &val) != 2) { bad++; break; }
            accesses++;
            // through the firmware's path: bus_mon's word into bus_event, and
            // each INP answered from what bus_stage had ready beforehand
            uint32_t staged = bus_stage(&v);
            uint8_t got = (uint8_t)(n == 2 ? staged : n == 3 ? staged >> 8 : 0xFF);
            bus_event(&v, bus_word((uint8_t)n, (uint8_t)val, kind == 'i'));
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
    printf("ok   vdp core: %d programs (conformance suite, demos) replayed, bus_event/bus_stage, every INP staged as the model read it\n", programs);
    return 0;
}
