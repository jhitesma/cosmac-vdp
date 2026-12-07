// Host test for ReGIS in the firmware (firmware/src/regis.c through
// screen.c): draws each test script in firmware/test/regis/ and
// web/examples/regisdemo.asm's Q edges from the reference CPU (decoded by
// qterm.c, which must find 4800 baud by itself), and writes each frame as a
// PPM for make test to compare byte for byte with the model's
// (regis_frames.mjs, q_model_frame.mjs).
// usage: regis_test OUT_DIR DEMO_EDGES.txt SCRIPT.rgs ...
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "../src/qterm.h"
#include "../src/screen.h"
#include "../src/vdp_render.h"

static uint8_t vram[256 * 1024], scratch[1024];
static vdp_t v;
static screen_t scr;
static int fails;

static void frame(const char *path) {
    FILE *o = fopen(path, "wb");
    if (!o) { printf("FAIL regis: can't write %s\n", path); fails++; return; }
    fprintf(o, "P6 640 480 255\n");
    uint8_t idx[640];
    for (uint32_t y = 0; y < 480; y++) {
        vdp_render_idx(&v, y, idx);
        for (int x = 0; x < 640; x++) fwrite(v.pal + idx[x] * 3, 1, 3, o);
    }
    fclose(o);
}

static void feed(const char *s, size_t n) { for (size_t i = 0; i < n; i++) screen_byte(&scr, (uint8_t)s[i]); }

int main(int argc, char **argv) {
    if (argc < 3) return 2;
    char path[600];
    int scripts = 0;
    for (int a = 3; a < argc; a++) {
        FILE *f = fopen(argv[a], "rb");
        if (!f) { printf("FAIL regis: no %s\n", argv[a]); return 1; }
        static char text[65536], body[65536];
        size_t n = fread(text, 1, sizeof text - 1, f), m = 0;
        fclose(f);
        text[n] = 0;
        // as regis_frames.mjs: drop lines starting with ';', join the rest with LF
        int first = 1;
        for (char *line = text;;) {
            char *nl = memchr(line, '\n', (size_t)(text + n - line));
            size_t len = nl ? (size_t)(nl - line) : (size_t)(text + n - line);
            if (!(len && line[0] == ';')) {
                if (!first) body[m++] = '\n';
                memcpy(body + m, line, len);
                m += len;
                first = 0;
            }
            if (!nl) break;
            line = nl + 1;
        }
        vdp_init(&v, vram, sizeof vram, 2, 3, scratch, sizeof scratch, NULL, NULL);
        screen_init(&scr, &v);
        feed("\x1bP1p", 4);
        feed(body, m);
        feed("\x1b\\", 2);
        const char *base = strrchr(argv[a], '/');
        base = base ? base + 1 : argv[a];
        snprintf(path, sizeof path, "%s/%.*s.ppm", argv[1], (int)(strlen(base) - 4), base);
        frame(path);
        scripts++;
    }
    // the 1802 program, through the Q decoder
    FILE *f = fopen(argv[2], "r");
    if (!f) { printf("FAIL regis: no %s\n", argv[2]); return 1; }
    vdp_init(&v, vram, sizeof vram, 2, 3, scratch, sizeof scratch, NULL, NULL);
    screen_init(&scr, &v);
    qterm_t q;
    qterm_init(&q, 1200);
    uint8_t out[16];
    unsigned long us = 0;
    int level;
    while (fscanf(f, "%lu %d", &us, &level) == 2) {
        int k = qterm_edge(&q, level, (uint32_t)us, out, 16);
        for (int i = 0; i < k; i++) screen_byte(&scr, out[i]);
    }
    fclose(f);
    int k = qterm_poll(&q, (uint32_t)(us + 100000), out, 16);
    for (int i = 0; i < k; i++) screen_byte(&scr, out[i]);
    if (q.errors) { printf("FAIL regis: %u framing errors on regisdemo.asm\n", (unsigned)q.errors); fails++; }
    if (qterm_baud(&q) != 4800) { printf("FAIL regis: regisdemo.asm decoded at %u baud\n", (unsigned)qterm_baud(&q)); fails++; }
    snprintf(path, sizeof path, "%s/regisdemo.ppm", argv[1]);
    frame(path);
    if (fails) return 1;
    printf("ok   regis: %d scripts and regisdemo.asm (%u bytes, found 4800 baud) drawn by regis.c\n", scripts,
           (unsigned)scr.bytes);
    return 0;
}
