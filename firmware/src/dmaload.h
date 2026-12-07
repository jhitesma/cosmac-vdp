// COSMAC VDP: the DMA loader (SPEC §3.4) on the RP2350. The PC fills a
// 64 KB image of the host's address space (loader.c commands F and M),
// then arms it (A); at the host's next RESET -> RUN, PIO2's bus_dmaload
// holds /DMA_IN low and drives one byte per DMA-in cycle, 0000 to FFFF,
// releasing /DMA_IN in the last, so R(0) wraps to 0000 and the program
// runs. An armed load that doesn't start within its timeout disarms.
#pragma once
#include <stdbool.h>
#include <stdint.h>

void dmaload_init(void);
void dmaload_task(void);                    // core 0's main loop

// false (and nothing changed) while a load is armed or running
bool dmaload_fill(uint8_t b);
bool dmaload_write(uint16_t addr, const uint8_t *data, unsigned n);
// host clock in kHz (for the initialization-cycle window), timeout in s
bool dmaload_arm(uint16_t host_khz, uint8_t timeout_s);
void dmaload_cancel(void);
// From bus.c's interrupt when the host's power goes: stop driving at once
// (dmaload_task then aborts the load).
void dmaload_halt(void);
// a status line: "idle", "armed", "loading", "done ..." or "aborted ..."
unsigned dmaload_status(char *buf, unsigned size);
