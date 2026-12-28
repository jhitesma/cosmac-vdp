// The host's 1802 clock: the card's CLKOUT (SPEC §4.7, the register of
// GitHub #1; Q-13) and HOSTCLK, the clock the card measures.
//
// PWM on PIN_HOSTCLK at clk_sys / n, n whole (jitter-free). On the bring-up
// stripboard it goes through U6's spare gate (a 74HCT27 at 5 V) to the Elf
// II's CLOCK (bus pin 6), with A16 pulled (its socket pin 5 is CLOCK).
// Changes take effect at the end of a PWM period, so no pulse is shorter
// than the faster of the two speeds'. The 1802 is static: while the card
// restarts, the Elf just waits.
#ifndef HOSTCLK_H
#define HOSTCLK_H

#include <stdbool.h>
#include <stdint.h>

// Driven only while the host's +5 V is there (hostclk_power): into an
// unpowered host the clock would feed its supply through an input's
// protection diode (2026-12-27: the Elf's 5 V rail, with U6 unpowered).
void hostclk_init(void);            // after clocks(): 1.8 MHz (CLKOUT 18), output held low
void hostclk_power(bool on);        // the host's +5 V came or went (bus.c)
void hostclk_set_units(uint8_t u);  // CLKOUT: u x 100 kHz, nearest whole divider
uint32_t hostclk_khz(void);         // what it runs at now (clk_sys / n, rounded)
uint32_t hostclk_hz(void);
void hostclk_step(int dir);         // +1 / -1: the next speed in the table (console)
uint8_t hostclk_units(void);        // the CLKOUT value it runs (the console steps set it too)

// HOSTCLK: TPB pulses counted by PIO1 (bus.pio, tpb_count) over the time
// since the last call, times 8; 0 if the host gave none. Call once a frame.
void hostclk_measure_init(void);    // after bus_init (PIO1's GPIO base)
void hostclk_debug(void);           // Status: the counter's state machine
uint32_t hostclk_measure(void);     // Hz
uint32_t hostclk_last_hz(void);
void hostclk_set_filter(uint32_t cycles);   // TPB counts if still high this many PIO cycles after rising     // the last nonzero measurement (the loader's figure)

#endif
