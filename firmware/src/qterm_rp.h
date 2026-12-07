// The Q terminal on the RP2350: Q edges by GPIO interrupt into qterm.c; text
// to the USB console and, once it starts, to the card's text map (term.c).
#pragma once
#include <stdbool.h>
#include <stdint.h>

#include "vdp_core.h"

void qterm_rp_init(vdp_t *v);
void qterm_rp_task(void);
bool qterm_rp_active(void);     // true once the first character has arrived
