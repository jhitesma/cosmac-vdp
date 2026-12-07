// Host test for the program loader (firmware/src/loader.c): the serial
// commands of cosmac-loader's docs/PROTOCOL.md, and the wire, edge for edge
// against a copy of the Arduino sketch's wire_send_byte() (wire.h there).
// Time is simulated: each loader_wire_step() delay is taken exactly.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "../src/loader.h"

static int failures;
#define CHECK(c, ...) do { if (!(c)) { failures++; printf("FAIL %s:%d: ", __FILE__, __LINE__); \
    printf(__VA_ARGS__); printf("\n"); } } while (0)

// ------------------------------------------------------------ the board
typedef struct { uint64_t t; char line; int level; } edge_t;   // level: 1 = asserted
static edge_t edges[20000];
static int nedges;
static uint64_t now_us;
static int clk, dat, qpin, kicked;
static char replies[256];
static unsigned nreplies;

static void edge(char line, int level) {
    if (nedges < (int)(sizeof edges / sizeof edges[0]))
        edges[nedges++] = (edge_t){now_us, line, level};
}
static void hw_clk(bool a) { if (a != clk) edge('c', a); clk = a; }
static void hw_dat(bool a) { if (a != dat) edge('d', a); dat = a; }
static bool hw_q(void) { return qpin; }
static void hw_reply(const char *s, unsigned n) {
    memcpy(replies + nreplies, s, n);
    nreplies += n;
    replies[nreplies] = 0;
}
static void hw_kick(void) { kicked = 1; }
// the DMA loader's image and state, as dmaload.c keeps them
static uint8_t image[65536];
static int armed;
static uint16_t armed_khz;
static uint8_t armed_s;
static bool d_fill(uint8_t b) { if (armed) return false; memset(image, b, sizeof image); return true; }
static bool d_write(uint16_t a, const uint8_t *d, unsigned n) {
    if (armed) return false;
    for (unsigned i = 0; i < n; i++) image[(uint16_t)(a + i)] = d[i];
    return true;
}
static bool d_arm(uint16_t khz, uint8_t s) {
    if (armed) return false;
    armed = 1; armed_khz = khz; armed_s = s;
    return true;
}
static void d_cancel(void) { armed = 0; }
static unsigned d_status(char *b, unsigned n) { return (unsigned)snprintf(b, n, armed ? "armed" : "idle"); }
static const loader_dma_t DMA = {d_fill, d_write, d_arm, d_cancel, d_status};
static const loader_hw_t HW = {hw_clk, hw_dat, hw_q, hw_reply, hw_kick, &DMA};

static uint32_t ms(void) { return (uint32_t)(now_us / 1000); }

static void wire(void) {
    // the timer: step now, then after each delay, until 0
    if (!kicked) return;
    kicked = 0;
    uint32_t d;
    while ((d = loader_wire_step()) != 0)
        now_us += d;
    loader_poll(ms());
}

static void send(const uint8_t *b, unsigned n) {
    for (unsigned i = 0; i < n; i++) {
        CHECK(loader_ready(), "not ready for byte %u", i);
        loader_rx(b[i], ms());
        loader_poll(ms());
    }
}

static void expect(const char *what, const char *want) {
    CHECK(strcmp(replies, want) == 0, "%s: replied \"%s\", want \"%s\"", what, replies, want);
    nreplies = 0;
    replies[0] = 0;
}

// ------------------------------------------------------------ the 1802 side
// Decode the edges the way the bootstrap does: a bit is the data level when
// the clock is asserted. Also check every timing minimum.
static int decode(uint8_t *out, uint16_t phase, uint16_t gap) {
    int n = 0, bits = 0, d = 0;
    uint64_t d_at = 0, c_on = 0, c_off = 0;
    int have_off = 0;
    uint8_t cur = 0;
    for (int i = 0; i < nedges; i++) {
        edge_t e = edges[i];
        if (e.line == 'd') {
            d = e.level;
            d_at = e.t;
            // data changes only with the clock released
            int c = 0;
            for (int j = i - 1; j >= 0; j--)
                if (edges[j].line == 'c') { c = edges[j].level; break; }
            CHECK(!c, "data moved at %llu us with the clock asserted", (unsigned long long)e.t);
        } else if (e.level) {
            CHECK(e.t - d_at >= phase, "data set only %llu us before the clock",
                  (unsigned long long)(e.t - d_at));
            if (have_off && bits == 0)
                CHECK(e.t - c_off >= (uint64_t)gap + phase, "byte gap %llu us",
                      (unsigned long long)(e.t - c_off));
            c_on = e.t;
            cur = (uint8_t)(cur << 1 | d);
            if (++bits == 8) { out[n++] = cur; bits = 0; cur = 0; }
        } else {
            CHECK(e.t - c_on >= phase, "clock asserted only %llu us", (unsigned long long)(e.t - c_on));
            c_off = e.t;
            have_off = 1;
        }
    }
    CHECK(bits == 0, "%d stray bits", bits);
    return n;
}

// The sketch's wire_send_byte(), verbatim but for recording instead of pins.
static edge_t ref[20000];
static int nref, rclk, rdat;
static uint64_t rt;
static void ref_clk(int a) { if (a != rclk) ref[nref++] = (edge_t){rt, 'c', a}; rclk = a; }
static void ref_dat(int a) { if (a != rdat) ref[nref++] = (edge_t){rt, 'd', a}; rdat = a; }
static void ref_send_byte(uint8_t b, uint16_t phase_us, uint16_t gap_us) {
    for (int8_t i = 7; i >= 0; i--) {
        ref_dat((b >> i) & 1);
        rt += phase_us;
        ref_clk(1);
        rt += phase_us;
        ref_clk(0);
    }
    rt += gap_us;
}

static void test_wire(const uint8_t *data, unsigned n, uint16_t phase, uint16_t gap) {
    uint8_t cmd[2 + LOADER_CHUNK] = {'D', (uint8_t)n};
    memcpy(cmd + 2, data, n);
    nedges = 0;
    uint64_t start = now_us;
    send(cmd, 2 + n);
    CHECK(kicked, "D %u: wire not started", n);
    CHECK(!loader_ready(), "D %u: ready while sending", n);
    CHECK(nreplies == 0, "D %u: replied before sending", n);
    wire();
    expect("D", "K");
    CHECK(!clk && !dat, "lines left asserted");
    uint8_t got[LOADER_CHUNK];
    int m = decode(got, phase, gap);
    CHECK(m == (int)n && memcmp(got, data, n) == 0, "D %u: the 1802 received %d bytes, not the same", n, m);

    // edge for edge against the sketch (plus our final data release)
    nref = 0; rclk = 0; rdat = 0; rt = start;
    for (unsigned i = 0; i < n; i++)
        ref_send_byte(data[i], phase, gap);
    if (rdat) ref[nref++] = (edge_t){rt, 'd', 0};
    CHECK(nref == nedges, "D %u: %d edges, the sketch makes %d", n, nedges, nref);
    for (int i = 0; i < nref && i < nedges; i++)
        if (ref[i].t != edges[i].t || ref[i].line != edges[i].line || ref[i].level != edges[i].level) {
            CHECK(0, "D %u: edge %d is %c%d at %llu, the sketch's %c%d at %llu", n, i, edges[i].line,
                  edges[i].level, (unsigned long long)(edges[i].t - start), ref[i].line, ref[i].level,
                  (unsigned long long)(ref[i].t - start));
            break;
        }
    CHECK(now_us == rt, "D %u: took %llu us, the sketch %llu", n, (unsigned long long)(now_us - start),
          (unsigned long long)(rt - start));
}

int main(void) {
    loader_init(&HW);
    CHECK(!clk && !dat, "lines asserted at start");
    CHECK(loader_phase_us() == 200 && loader_gap_us() == 600, "default timing");

    send((const uint8_t *)"I", 1);
    expect("I", "cosmac-loader 1\r\n");

    qpin = 1; send((const uint8_t *)"Q", 1); expect("Q high", "1");
    qpin = 0; send((const uint8_t *)"Q", 1); expect("Q low", "0");

    send((const uint8_t *)"G", 1);
    expect("G (no payload)", "");

    // default timing, then the tool's usual setting for the AVI Elf II
    const uint8_t some[] = {0xA5, 0x00, 0xFF, 0x01, 0x80};
    test_wire(some, sizeof some, 200, 600);
    const uint8_t t[] = {'T', 100, 0, 0x2C, 0x01};    // 100 us, 300 us
    send(t, sizeof t);
    expect("T", "K");
    CHECK(loader_phase_us() == 100 && loader_gap_us() == 300, "T: timing not set");
    uint8_t full[LOADER_CHUNK];
    srand(1802);
    for (unsigned i = 0; i < sizeof full; i++) full[i] = (uint8_t)rand();
    test_wire(full, sizeof full, 100, 300);
    test_wire(full, 1, 100, 300);

    // bad counts answer E at once and leave the bridge idle
    const uint8_t d0[] = {'D', 0}, d65[] = {'D', 65};
    send(d0, 2); expect("D 0", "E");
    send(d65, 2); expect("D 65", "E");
    CHECK(!kicked, "bad count started the wire");

    // W: K once the time is up, not before
    const uint8_t w[] = {'W', 5, 0};
    uint64_t t0 = now_us;
    send(w, sizeof w);
    CHECK(!loader_ready(), "W: ready while waiting");
    now_us = t0 + 4000; loader_poll(ms()); expect("W early", "");
    now_us = t0 + 6000; loader_poll(ms()); expect("W", "K");

    // a D cut short times out with E after 2 s, then commands work again
    const uint8_t cut[] = {'D', 5, 1, 2};
    send(cut, sizeof cut);
    now_us += 1500000; loader_poll(ms()); expect("D cut, 1.5 s", "");
    now_us += 1000000; loader_poll(ms()); expect("D cut, 2.5 s", "E");
    send((const uint8_t *)"I", 1);
    expect("I after timeout", "cosmac-loader 1\r\n");
    CHECK(!clk && !dat, "lines asserted at the end");

    // DMA loading: F, M (wrapping at FFFF), A, S, X
    const uint8_t f[] = {'F', 0xC4};
    send(f, sizeof f); expect("F", "K");
    CHECK(image[0] == 0xC4 && image[0xFFFF] == 0xC4, "F: image not filled");
    uint8_t m[4 + LOADER_CHUNK] = {'M', 0xFE, 0xFF, LOADER_CHUNK};
    for (unsigned i = 0; i < LOADER_CHUNK; i++) m[4 + i] = (uint8_t)(i + 1);
    send(m, sizeof m); expect("M 64 at FFFE", "K");
    CHECK(image[0xFFFE] == 1 && image[0xFFFF] == 2 && image[0] == 3 && image[61] == 64 && image[62] == 0xC4,
          "M: bytes not where they belong %d %d %d %d %d", image[0xFFFE], image[0xFFFF], image[0], image[61], image[62]);
    const uint8_t m0[] = {'M', 0, 0, 0};
    send(m0, sizeof m0); expect("M 0", "E");
    send((const uint8_t *)"S", 1); expect("S idle", "idle\r\n");
    const uint8_t a[] = {'A', 0xEA, 0x06, 30};         // 1770 kHz, 30 s
    send(a, sizeof a); expect("A", "K");
    CHECK(armed && armed_khz == 1770 && armed_s == 30, "A: not armed as asked");
    send(a, sizeof a); expect("A while armed", "E");
    send((const uint8_t *)"S", 1); expect("S armed", "armed\r\n");
    send(f, sizeof f); expect("F while armed", "E");
    send((const uint8_t *)"X", 1); expect("X", "K");
    CHECK(!armed, "X: still armed");

    if (failures) {
        printf("FAIL loader: %d failures\n", failures);
        return 1;
    }
    printf("ok   loader: cosmac-loader protocol 1, wire edge for edge as the Arduino sketch; DMA-load commands\n");
    return 0;
}
