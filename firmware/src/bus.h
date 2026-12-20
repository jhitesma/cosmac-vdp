// COSMAC VDP: the card on the 1802 bus (SPEC §3.2) on the RP2350. PIO1's
// bus_mon reports every I/O cycle at TPB into a ring (DMA); core 0 applies
// them to the card at interrupt priority, together with the raster's line
// events (a doorbell from core 1's DVI interrupt), and stages the answers
// to the next INP in PIO0's bus_inp, which drives D0-D7 within the INP
// cycle. /INT and /FLAG follow the card's state; a falling /CLEAR resets
// its registers (§5). Nothing touches the bus while the host's +5 V is
// off (GPIO 10), or while the port switch reads 0 or 7, and D0-D7 are
// driven only once enabled (bus_set_drive).
#pragma once
#include <stdbool.h>
#include <stdint.h>

#include "vdp_core.h"

void bus_init(vdp_t *v);        // core 0, before the video starts
void bus_tick(uint32_t line);   // core 1, from the DVI interrupt: a line began
void bus_task(void);            // core 0's main loop: the port switch

typedef struct {
    uint32_t cycles;            // I/O cycles seen (any port)
    uint32_t ours;              // of them, on ports P and P + 1
    uint32_t clears;            // host resets seen (/CLEAR falling)
    uint32_t ring_max;          // most cycles waiting at once (the ring holds 2048)
    uint8_t port;               // P, 0 = off the bus
    bool host_on;
    bool answering;             // bus_inp running: INP cycles get answers
    // INP P checked: the byte on the bus at TPB against the one the card
    // should have answered (its data port as the cycle arrives); the last
    // mismatch with the word bus_inp had staged then (Q-15 diagnostics)
    uint32_t inp_checked, inp_wrong;
    uint8_t wrong_got, wrong_want, wrong_staged;
} bus_stats_t;
void bus_stats(bus_stats_t *s);

// The bus monitor: the latest I/O cycles (bus_mon words, bus_core.h), oldest
// first; false when there is none new. Lost ones are counted in *lost.
bool bus_monitor_next(uint32_t *w, uint32_t *lost);

// Whether the card may drive D0-D7 to answer INP (on at power-on, off in the
// breakout build; VDP_BUS_DRIVE, Q-15). OUT cycles, /INT and /FLAG work either way.
void bus_set_drive(bool on);
bool bus_drive(void);

// The DMA loader (dmaload.c) borrows D0-D7 and DOE from bus_inp for a load.
void bus_lend_data_pins(bool lend);
