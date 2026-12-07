// Q terminal: decode serial text the host sends on its Q output (no SDK
// calls; qterm_rp.c feeds it Q edges from a GPIO interrupt).
//
// Format: 8N1, LSB first, inverted as an RS-232 driver on Q would make it:
// Q off = idle and 1 bits, Q on = start bit and 0 bits. 1200, 2400, 4800
// or 9600 baud, found by itself: an interval between edges much shorter than the
// current bit that fits a faster rate switches to it, and the character in
// progress is decoded again from its start (so the first byte isn't lost);
// after a second of idle line, or two framing errors in a row, it starts
// again from 1200. The 1802 side is
// web/examples/qterm.asm (1200 baud at 1.79 MHz) and regisdemo.asm (4800).
#pragma once
#include <stdint.h>

#define QTERM_BAUD_DEFAULT 1200
#define QTERM_RATES 4               // 1200, 2400, 4800, 9600

typedef struct {
    uint32_t bit_us16;      // one bit, in 1/16 us
    int rate;               // 0 1200, 1 2400, 2 4800, 3 9600
    int level;              // Q now: 1 = on
    int state;              // 0 idle, 1 in a character, 2 waiting for Q off (framing error)
    uint32_t t_start;       // start bit's leading edge, us
    int k;                  // next sample: -1 start-bit check, 0-7 data, 8 stop
    uint8_t byte;
    uint32_t errors;        // framing errors and glitches
    uint32_t t_edge;        // the last edge, us
    int bad_run;            // framing errors since the last good byte
    int nedges;             // the current character's edges, for decoding it again
    uint32_t edge_t[12];
    uint8_t edge_l[12];
} qterm_t;

void qterm_init(qterm_t *q, uint32_t baud);
// Q changed to `level` at t_us (a free-running microsecond count; wraps).
// Decoded bytes go to out (room for max); returns how many.
int qterm_edge(qterm_t *q, int level, uint32_t t_us, uint8_t *out, int max);
// No edge since: finish whatever ended before now_us.
int qterm_poll(qterm_t *q, uint32_t now_us, uint8_t *out, int max);
// The rate in use, in baud.
uint32_t qterm_baud(const qterm_t *q);
