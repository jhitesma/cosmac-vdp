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

    // a short glitch is not a character (30 us: under any rate's window;
    // 100 us would be a bit at 9600)
    qterm_init(&q, 1200);
    ntext = 0;
    take(b, qterm_edge(&q, 1, 1000, b, sizeof b));
    take(b, qterm_edge(&q, 0, 1030, b, sizeof b));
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

    // 2400, 4800 and 9600 baud, +-3 %, found from the default 1200 with nothing
    // lost: "ESC P" starts with a one-bit pulse, 'P' has its first narrow
    // interval later in the character
    const char *firsts[] = {"\x1bP1p", "P[100,200]V[300]"};
    const double bauds[] = {2400, 4800, 9600};
    for (int r = 0; r < 3; r++)
        for (int fi = 0; fi < 2; fi++)
            for (int i = 0; i < 3; i++) {
                double baud = bauds[r];
                qterm_init(&q, 1200);
                ntext = 0;
                int len = (int)strlen(firsts[fi]);
                send(&q, firsts[fi], len, 1e6 / baud * speeds[i], 5000);
                CHECK(ntext == len && memcmp(text, firsts[fi], len) == 0 && q.errors == 0 &&
                      qterm_baud(&q) == (uint32_t)baud,
                      "%.0f baud x%.2f from %.4s: \"%s\", %u errors, at %u", baud, speeds[i], firsts[fi] + 1, text,
                      (unsigned)q.errors, (unsigned)qterm_baud(&q));
            }
    // and back: 4800, a pause, then the host at 1200; then 4800 again
    qterm_init(&q, 1200);
    ntext = 0;
    uint32_t t = send(&q, "fast", 4, 1e6 / 4800, 1000);
    t = send(&q, "slow down now", 13, 1e6 / 1200, t + 1200000);
    send(&q, "!", 1, 1e6 / 4800, t + 1500000);
    CHECK(qterm_baud(&q) == 4800 && strcmp(text, "fastslow down now!") == 0 && q.errors == 0,
          "4800 then 1200: \"%s\", at %u", text, (unsigned)qterm_baud(&q));
    // a host that speeds up without a pause: 4800, then 9600 straight after
    qterm_init(&q, 1200);
    ntext = 0;
    t = send(&q, "\x1bPp", 3, 1e6 / 4800, 1000);
    send(&q, "P[100,200]V[300]", 16, 1e6 / 9600, t);
    CHECK(qterm_baud(&q) == 9600 && strcmp(text, "\x1bPpP[100,200]V[300]") == 0 && q.errors == 0,
          "4800 then 9600: \"%s\", at %u, %u errors", text, (unsigned)qterm_baud(&q), (unsigned)q.errors);

    if (failures) {
        printf("FAIL qterm: %d failures\n", failures);
        return 1;
    }
    printf("ok   qterm: qterm.asm on the reference CPU decodes at 1200 baud; +-3 %% at 1200, 2400, 4800, 9600 found by itself, 4800 to 9600, back to 1200, glitch, break\n");
    return 0;
}
