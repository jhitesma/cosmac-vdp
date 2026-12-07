// A text terminal in the card's own text layer: it writes the power-on text
// map (SPEC §5: 80 x 30 cells at VRAM 0x00000, code then attribute), which
// L1 shows while the registers are at their defaults. Used by the Q terminal
// (screen.c). No SDK calls. model/qterm.js's TextTerminal is the same.
#pragma once
#include <stdint.h>

#include "vdp_core.h"

void term_init(vdp_t *v);       // clears the map: spaces in the current attribute
void term_putc(char c);         // CR, LF, BS, TAB; wraps and scrolls
void term_set_attr(uint8_t attr);   // 0x47 normally (light grey on blue)
// Over a picture (ReGIS): backgrounds transparent, attribute 0x07, and the
// map's existing cells too.
void term_over_picture(vdp_t *v);
