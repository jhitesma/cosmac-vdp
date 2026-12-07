// The Q terminal draws with interrupts on, so Q's edges keep their times
// and the bus keeps its answers while a large fill runs (tens of ms). Only
// its writes to the card's registers and palette, which the bus side's
// interrupts (bus.c, core 0) also make, hold them off: QLOCK() ... QUNLOCK().
// No SDK on the host.
#pragma once
#include <stdint.h>

#ifdef VDP_HOST
static inline uint32_t qlock(void) { return 0; }
static inline void qunlock(uint32_t s) { (void)s; }
#else
#include "hardware/sync.h"
static inline uint32_t qlock(void) { return save_and_disable_interrupts(); }
static inline void qunlock(uint32_t s) { restore_interrupts(s); }
#endif

// QWORK(n): on the host, n RP2350 cycles of drawing (a conservative guess
// per operation), for the test that replays a demo's Q edges in time and
// checks the edge ring never fills (regis_test.c). Nothing on the card.
#ifdef VDP_HOST
__attribute__((weak)) uint64_t q_work;
#define QWORK(n) (q_work += (uint64_t)(n))
#else
#define QWORK(n) ((void)0)
#endif
