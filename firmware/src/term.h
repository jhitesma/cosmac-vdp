// A text terminal in the card's own text layer: it writes the power-on text
// map (SPEC §5: 80 x 30 cells at VRAM 0x00000, code then attribute), which
// L1 shows while the registers are at their defaults. Used by the Q terminal
// (qterm_rp.c). No SDK calls.
#pragma once
#include <stdint.h>

#include "vdp_core.h"

void term_init(vdp_t *v);       // clears the map: spaces, light grey on blue (0x47)
void term_putc(char c);         // CR, LF, BS, TAB; wraps and scrolls
