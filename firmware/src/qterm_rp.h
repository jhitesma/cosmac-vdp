// The Q terminal on the RP2350: Q edges by GPIO interrupt into qterm.c; text
// to the USB console and, once it starts, to the screen (term.c).
#pragma once
#include <stdbool.h>
#include <stdint.h>

void qterm_rp_init(uint8_t *fb, int width, int height);
void qterm_rp_task(void);
bool qterm_rp_active(void);     // true once the first character has arrived
