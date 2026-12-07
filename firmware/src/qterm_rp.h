// The Q terminal on the RP2350: Q edges by GPIO interrupt into qterm.c; text
// to the USB console and, once it starts, to the card's text map (term.c).
#pragma once
#include <stdbool.h>
#include <stdint.h>

#include "vdp_core.h"

void qterm_rp_init(vdp_t *v);
void qterm_rp_task(void);
bool qterm_rp_active(void);     // true once the first character has arrived
// For the console: bytes drawn or printed, the rate in use, framing errors,
// and the most Q edges ever waiting in the ring (of 1024; make test's
// replay of the Q demos estimates it, regis_test.c).
void qterm_rp_stats(uint32_t *bytes, uint32_t *baud, uint32_t *errors, uint32_t *ring_peak);
