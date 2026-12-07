// A text terminal drawn into the RGB332 frame buffer: 80 x 30 cells of the
// 8 x 16 power-on font, white on blue like the card's power-on console.
// Used by the Q terminal (qterm_rp.c) until the card's own text layer runs.
// No SDK calls.
#pragma once
#include <stdint.h>

void term_init(uint8_t *fb, int width, int height);   // clears the screen
void term_putc(char c);                               // CR, LF, BS, TAB; wraps and scrolls
