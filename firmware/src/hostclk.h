// The host's 1802 clock from the card (Q-13, an experiment; not in SPEC.md
// yet: the CLKOUT register of GitHub #1 would be its spec form).
//
// PWM on PIN_HOSTCLK at clk_sys / n, n whole (jitter-free). On the bring-up
// stripboard it goes through U6's spare gate (a 74HCT27 at 5 V) to the Elf
// II's CLOCK (bus pin 6), with A16 pulled (its socket pin 5 is CLOCK).
// Changes take effect at the end of a PWM period, so no pulse is shorter
// than the faster of the two speeds'. The 1802 is static: while the card
// restarts, the Elf just waits.
#ifndef HOSTCLK_H
#define HOSTCLK_H

#include <stdint.h>

void hostclk_init(void);            // after clocks(): starts at HOSTCLK_BOOT_KHZ
uint32_t hostclk_khz(void);         // what it runs at now (clk_sys / n, rounded)
uint32_t hostclk_hz(void);
void hostclk_step(int dir);         // +1 / -1: the next speed in the table

#endif
