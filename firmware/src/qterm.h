// Q terminal: decode serial text the host sends on its Q output (no SDK
// calls; qterm_rp.c feeds it Q edges from a GPIO interrupt).
//
// Format: 8N1, LSB first, inverted as an RS-232 driver on Q would make it:
// Q off = idle and 1 bits, Q on = start bit and 0 bits. The 1802 side is
// web/examples/qterm.asm (1200 baud at 1.79 MHz).
#pragma once
#include <stdint.h>

#define QTERM_BAUD_DEFAULT 1200

typedef struct {
    uint32_t bit_us16;      // one bit, in 1/16 us
    int level;              // Q now: 1 = on
    int state;              // 0 idle, 1 in a character, 2 waiting for Q off (framing error)
    uint32_t t_start;       // start bit's leading edge, us
    int k;                  // next sample: -1 start-bit check, 0-7 data, 8 stop
    uint8_t byte;
    uint32_t errors;        // framing errors and glitches
} qterm_t;

void qterm_init(qterm_t *q, uint32_t baud);
// Q changed to `level` at t_us (a free-running microsecond count; wraps).
// Decoded bytes go to out (room for max); returns how many.
int qterm_edge(qterm_t *q, int level, uint32_t t_us, uint8_t *out, int max);
// No edge since: finish whatever ended before now_us.
int qterm_poll(qterm_t *q, uint32_t now_us, uint8_t *out, int max);
