// Host test for ReGIS in the firmware (firmware/src/regis.c through
// screen.c): draws each test script in firmware/test/regis/ and
// web/examples/regisdemo.asm's Q edges from the reference CPU (decoded by
// qterm.c, which must find 4800 baud by itself), and writes each frame as a
// PPM for make test to compare byte for byte with the model's
// (regis_frames.mjs, q_model_frame.mjs).
// usage: regis_test OUT_DIR NAME_edges.txt[,NAME2_edges.txt...] SCRIPT.rgs ...
// (each demo NAME is drawn to OUT_DIR/NAME.ppm)
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "../src/qlock.h"
#include "../src/qterm.h"
#include "../src/screen.h"
#include "../src/vdp_render.h"

static uint8_t vram[256 * 1024], scratch[1024];
static vdp_t v;
static screen_t scr;
static int fails;

static void frame(const char *path) {
    vdp_latch_pal(&v);                          // as the next vertical blank would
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
        vdp_init(&v, vram, sizeof vram, 2, 0x13, scratch, sizeof scratch, NULL, NULL);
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
    // SPEC 3.5: a register reset from outside (CTRL.RESET, /CLEAR, the
    // console's r) starts the terminal again, so ReGIS sets its layers up
    // before it draws next (as model/test/qterm.test.js)
    {
        vdp_init(&v, vram, sizeof vram, 2, 0x13, scratch, sizeof scratch, NULL, NULL);
        screen_init(&scr, &v);
        const char *a = "\x1bP1pS(E)W(I1)P[0,10]V[799,10]\x1b\\", *b = "\x1bP1pW(I2)P[0,20]V[799,20]\x1b\\";
        feed(a, strlen(a));
        int before = v.regs[0x30];
        vdp_reset(&v);
        int after = v.regs[0x30];
        feed(b, strlen(b));
        uint8_t row10 = vram[0x10000 + 10 * 320 + 160], row20 = vram[0x10000 + 20 * 320 + 160];
        if (before != 0x09 || after != 0 || v.regs[0x30] != 0x09 || row10 != 0 || row20 != 0x22) {
            printf("FAIL regis: after a register reset: L0 %02x/%02x/%02x, rows 10/20 %02x/%02x\n",
                   before, after, v.regs[0x30], row10, row20);
            fails++;
        } else
            printf("ok   regis: a register reset starts the Q terminal again (L0 set up, picture erased)\n");
    }
    // the 1802 programs, through the Q decoder, in time: the card drains the
    // edge ring, decodes and draws each byte as it comes (qterm_rp.c), and
    // drawing takes the time QWORK estimates (qlock.h), so a demo that draws
    // faster than the card could must show the ring filling here
    for (char *list = argv[2], *tok; (tok = strtok(list, ",")); list = NULL) {
        FILE *f = fopen(tok, "r");
        if (!f) { printf("FAIL regis: no %s\n", tok); return 1; }
        static uint32_t et[1 << 22];
        static uint8_t el[1 << 22];
        int ne = 0, level;
        unsigned long t;
        while (ne < (1 << 22) && fscanf(f, "%lu %d", &t, &level) == 2) { et[ne] = (uint32_t)t; el[ne++] = (uint8_t)level; }
        fclose(f);
        char name[200];
        const char *base = strrchr(tok, '/');
        base = base ? base + 1 : tok;
        snprintf(name, sizeof name, "%.*s", (int)(strstr(base, "_edges") ? strstr(base, "_edges") - base : (long)strlen(base)), base);
        vdp_init(&v, vram, sizeof vram, 2, 0x13, scratch, sizeof scratch, NULL, NULL);
        screen_init(&scr, &v);
        qterm_t q;
        qterm_init(&q, 1200);
        uint8_t out[16];
        double now = 0, late = 0;                  // the card's time, us; the worst wait for a byte
        int peak = 0, holds = 0;
        double busiest = 0;
        uint32_t busiest_byte = 0;
        for (int i = 0; i < ne;) {
            double arrived = et[i];
            int k;
            if (now < et[i] - 1) {                  // idle: the main loop polls until the next edge
                if (i && et[i] - et[i - 1] >= 300000) {     // a pause: its frame, as q_model_frame.mjs
                    int k2 = qterm_poll(&q, et[i] - 1, out, 16);
                    for (int j = 0; j < k2; j++) screen_byte(&scr, out[j]);
                    snprintf(path, sizeof path, "%s/%s-%d.ppm", argv[1], name, ++holds);
                    frame(path);
                }
                now = et[i] - 1;
                k = qterm_poll(&q, et[i] - 1, out, 16);
            } else {
                k = qterm_edge(&q, el[i], et[i], out, 16);
                i++;
            }
            for (int j = 0; j < k; j++) {
                uint64_t w0 = q_work;
                screen_byte(&scr, out[j]);
                double us = (double)(q_work - w0) / 252.0;
                if (us > busiest) { busiest = us; busiest_byte = scr.bytes; }
                now += us;
            }
            if (now - arrived > late) late = now - arrived;
            int n = i;                              // edges in by now, not yet taken
            while (n < ne && et[n] <= now) n++;
            if (n - i > peak) peak = n - i;
        }
        int k = qterm_poll(&q, et[ne - 1] + 100000, out, 16);
        for (int j = 0; j < k; j++) screen_byte(&scr, out[j]);
        if (q.errors) { printf("FAIL regis: %u framing errors on %s\n", (unsigned)q.errors, name); fails++; }
        if (qterm_baud(&q) != 4800) { printf("FAIL regis: %s decoded at %u baud\n", name, (unsigned)qterm_baud(&q)); fails++; }
        // qterm_rp.c's ring holds 1024 edges; half of that is the limit here,
        // as the costs are guesses until the card's `s` shows the real peak
        if (peak > 512) {
            printf("FAIL regis: %s would fill the card's Q edge ring (%d edges waiting; byte %u alone takes %.0f us)\n",
                   name, peak, (unsigned)busiest_byte, busiest);
            fails++;
        }
        snprintf(path, sizeof path, "%s/%s.ppm", argv[1], name);
        frame(path);
        printf("ok   q terminal: %s, %u bytes at 4800 baud, drawn through screen.c (%d pauses); in time on the card: at most "
               "%d of 1024 edges waiting, %.1f ms behind, slowest byte %.1f ms\n",
               name, (unsigned)scr.bytes, holds, peak, late / 1000, busiest / 1000);
    }
    if (fails) return 1;
    printf("ok   regis: %d scripts drawn by regis.c\n", scripts);
    return 0;
}
