// Host test for the Q terminal decoder (firmware/src/qterm.c): the edges of
// web/examples/qterm.asm running on the reference CPU (qterm_edges.mjs)
// must decode to its text, and synthetic edges check speed tolerance,
// glitches and framing errors.
#include <stdio.h>
#include <string.h>

#include "../src/qterm.h"

static int failures;
#define CHECK(c, ...) do { if (!(c)) { failures++; printf("FAIL %s:%d: ", __FILE__, __LINE__); \
    printf(__VA_ARGS__); printf("\n"); } } while (0)

static char text[8192];
static int ntext;

static void take(const uint8_t *b, int n) {
    for (int i = 0; i < n && ntext < (int)sizeof text - 1; i++) text[ntext++] = (char)b[i];
    text[ntext] = 0;
}

// Send `s` as the format says, with bit time `bit` us, from time t; returns the end.
static uint32_t send(qterm_t *q, const char *s, int len, double bit, uint32_t t0) {
    uint8_t b[16];
    double t = t0;
    int level = 0;
    for (const char *end = s + len; s < end; s++) {
        int bits[10] = {1};                                    // Q levels: start = on
        for (int i = 0; i < 8; i++) bits[1 + i] = !((*s >> i) & 1);
        bits[9] = 0;
        for (int i = 0; i < 10; i++) {
            if (bits[i] != level) {
                level = bits[i];
                take(b, qterm_edge(q, level, (uint32_t)t, b, sizeof b));
            }
            t += bit;
        }
        t += bit / 2;                                          // a little idle
    }
    take(b, qterm_poll(q, (uint32_t)(t + 2 * bit), b, sizeof b));
    return (uint32_t)t;
}

int main(int argc, char **argv) {
    qterm_t q;
    uint8_t b[16];

    // the real program
    FILE *f = argc > 1 ? fopen(argv[1], "r") : NULL;
    CHECK(f, "no edge file %s", argc > 1 ? argv[1] : "(none)");
    if (f) {
        qterm_init(&q, QTERM_BAUD_DEFAULT);
        unsigned long t;
        int level;
        uint32_t last = 0;
        while (fscanf(f, "%lu %d", &t, &level) == 2) {
            take(b, qterm_edge(&q, level, (uint32_t)t, b, sizeof b));
            last = (uint32_t)t;
        }
        fclose(f);
        take(b, qterm_poll(&q, last + 20000, b, sizeof b));
        CHECK(strncmp(text, "COSMAC ELF II ON Q, LINE 00\r\nCOSMAC ELF II ON Q, LINE 01\r\n", 58) == 0,
              "qterm.asm decoded as \"%.60s\"", text);
        CHECK(q.errors == 0, "%u errors on qterm.asm", (unsigned)q.errors);
        CHECK(ntext > 80, "only %d characters in 1.2 s", ntext);
    }

    // +-3 % speed, starting near the wrap of the microsecond count
    const double speeds[] = {0.97, 1.0, 1.03};
    for (int i = 0; i < 3; i++) {
        qterm_init(&q, 1200);
        ntext = 0;
        send(&q, "Hello, 1802!\x00\xff\x55", 15, 1e6 / 1200 * speeds[i], 0xFFFFF000u);
        CHECK(ntext == 15 && memcmp(text, "Hello, 1802!\x00\xff\x55", 15) == 0 && q.errors == 0,
              "speed x%.2f: \"%s\", %u errors", speeds[i], text, (unsigned)q.errors);
    }

    // a short glitch is not a character
    qterm_init(&q, 1200);
    ntext = 0;
    take(b, qterm_edge(&q, 1, 1000, b, sizeof b));
    take(b, qterm_edge(&q, 0, 1100, b, sizeof b));
    take(b, qterm_poll(&q, 20000, b, sizeof b));
    CHECK(ntext == 0 && q.errors == 1, "glitch: %d characters, %u errors", ntext, (unsigned)q.errors);

    // Q held on (a break): one framing error, then it recovers
    qterm_init(&q, 1200);
    ntext = 0;
    take(b, qterm_edge(&q, 1, 1000, b, sizeof b));
    take(b, qterm_poll(&q, 100000, b, sizeof b));
    take(b, qterm_edge(&q, 0, 100000, b, sizeof b));
    send(&q, "ok", 2, 1e6 / 1200, 110000);
    CHECK(strcmp(text, "ok") == 0 && q.errors == 1, "break: \"%s\", %u errors", text, (unsigned)q.errors);

    if (failures) {
        printf("FAIL qterm: %d failures\n", failures);
        return 1;
    }
    printf("ok   qterm: qterm.asm on the reference CPU decodes at 1200 baud; +-3 %%, glitch, break\n");
    return 0;
}
