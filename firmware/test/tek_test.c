// Host test for the Tek 4014 decoder (firmware/src/tek.c): the address
// encoding with bytes left out and the 12-bit extra byte, mode changes, and
// end to end web/examples/tekdemo.asm: its Q edges from the reference CPU
// (qterm_edges.mjs) through the Q terminal decoder into tek.c, every vector
// checked against the star the program draws, and the frame rendered by
// the card's renderer to OUT.ppm for a look.
// usage: tek_test EDGES.txt OUT.ppm
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "../src/qterm.h"
#include "../src/tek.h"
#include "../src/vdp_render.h"

static uint8_t vram[256 * 1024], scratch[1024];
static int fails;
#define CHECK(c, ...) do { if (!(c)) { fails++; printf("FAIL tek: "); printf(__VA_ARGS__); printf("\n"); } } while (0)

static int vec[512][4], nvec;
static void on_vector(void *ctx, int x0, int y0, int x1, int y1) {
    (void)ctx;
    if (nvec < 512) { vec[nvec][0] = x0; vec[nvec][1] = y0; vec[nvec][2] = x1; vec[nvec][3] = y1; }
    nvec++;
}

static void feed(tek_t *t, const uint8_t *b, int n) { for (int i = 0; i < n; i++) tek_byte(t, b[i]); }

int main(int argc, char **argv) {
    if (argc < 3) return 2;
    vdp_t v;
    vdp_init(&v, vram, sizeof vram, 2, 0x13, scratch, sizeof scratch, NULL, NULL);
    tek_t t;

    // the encoding: GS, (100, 200) moves, (300, 400) draws, then a point
    // with only LoX sent (same y and HiX) and one with an extra byte
    tek_init(&t, &v);
    t.on_vector = on_vector;
    CHECK(!tek_byte(&t, 'A'), "plain text taken before Tek mode");
    const uint8_t a[] = {0x1D, 0x20 | 6, 0x60 | 8, 0x20 | 3, 0x40 | 4,            // (100, 200) dark
                         0x20 | 12, 0x60 | 16, 0x20 | 9, 0x40 | 12,              // (300, 400)
                         0x40 | 20,                                              // (308, 400)
                         0x60 | 1, 0x60 | 5, 0x20 | 1, 0x40 | 0};                // extra, LoY 5, HiX 1: (32, 389)
    feed(&t, a, sizeof a);
    CHECK(t.on, "GS didn't enter Tek mode");
    CHECK(nvec == 3, "%d vectors, want 3", nvec);
    int want[3][4] = {{100, 200, 300, 400}, {300, 400, 308, 400}, {308, 400, 32, 389}};
    for (int i = 0; i < 3 && i < nvec; i++)
        CHECK(!memcmp(vec[i], want[i], sizeof want[i]), "vector %d is (%d,%d)-(%d,%d)", i, vec[i][0], vec[i][1], vec[i][2], vec[i][3]);
    const uint8_t esc_etx[] = {0x1B, 0x03};
    feed(&t, esc_etx, 2);
    CHECK(!t.on && v.active[0x40] == 0x12, "ESC ETX didn't restore the text screen");
    const uint8_t csi[] = {0x1B, '[', '?', '3', '8', 'h'};
    feed(&t, csi, sizeof csi);
    CHECK(t.on && v.active[0x30] == 0x21 && v.active[0x40] == 0, "ESC [ ? 38 h didn't set the Tek layers");

    // end to end: tekdemo.asm on the reference CPU
    FILE *f = fopen(argv[1], "r");
    if (!f) { printf("FAIL tek: no %s\n", argv[1]); return 1; }
    vdp_init(&v, vram, sizeof vram, 2, 0x13, scratch, sizeof scratch, NULL, NULL);
    tek_init(&t, &v);
    t.on_vector = on_vector;
    nvec = 0;
    qterm_t q;
    qterm_init(&q, 1200);
    uint8_t out[16];
    unsigned long us;
    int level, bytes = 0, text = 0;
    while (fscanf(f, "%lu %d", &us, &level) == 2) {
        int n = qterm_edge(&q, level, (uint32_t)us, out, 16);
        for (int i = 0; i < n; i++) { bytes++; if (!tek_byte(&t, out[i])) text++; }
    }
    int n = qterm_poll(&q, (uint32_t)(us + 100000), out, 16);
    for (int i = 0; i < n; i++) { bytes++; if (!tek_byte(&t, out[i])) text++; }
    fclose(f);
    CHECK(q.errors == 0, "%u framing errors", q.errors);
    CHECK(t.on && text == 0, "Tek mode %d, %d bytes left as text", t.on, text);
    CHECK(nvec == 84, "%d vectors, want 4 x 21", nvec);
    if (getenv("TEK_DUMP")) for (int k = 0; k < nvec && k < 512; k++) printf("%d: %d,%d %d,%d\n", k, vec[k][0], vec[k][1], vec[k][2], vec[k][3]);
    // the star: quadrant (sx, sy), line i: (512 + sx*16*i, 390) to (512, 390 + sy*16*(20 - i))
    static const int sg[4][2] = {{1, 1}, {-1, 1}, {-1, -1}, {1, -1}};
    for (int k = 0; k < 84 && k < nvec; k++) {
        int qd = k / 21, i = k % 21;
        int w[4] = {512 + sg[qd][0] * 16 * i, 390, 512, 390 + sg[qd][1] * 16 * (20 - i)};
        if (memcmp(vec[k], w, sizeof w)) {
            CHECK(0, "line %d is (%d,%d)-(%d,%d), want (%d,%d)-(%d,%d)", k, vec[k][0], vec[k][1], vec[k][2],
                  vec[k][3], w[0], w[1], w[2], w[3]);
            break;
        }
    }
    // the frame, through the card's own renderer
    FILE *o = fopen(argv[2], "wb");
    fprintf(o, "P6 640 480 255\n");
    long lit = 0;
    uint8_t idx[640];
    for (uint32_t y = 0; y < 480; y++) {
        vdp_render_idx(&v, y, idx);
        for (int x = 0; x < 640; x++) {
            fwrite(v.pal + idx[x] * 3, 1, 3, o);
            if (idx[x] != 0) lit++;
        }
    }
    fclose(o);
    CHECK(lit > 5000 && lit < 60000, "%ld pixels lit", lit);
    if (fails) return 1;
    printf("ok   tek 4014: encoding, modes; tekdemo.asm on the reference CPU at 1200 baud: %d bytes, %d vectors "
           "as drawn, %ld pixels lit\n", bytes, nvec, lit);
    return 0;
}
