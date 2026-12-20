// COSMAC VDP: the bus side of the card in portable C (no SDK calls), so the
// host tests run it: decoding the I/O cycles bus_mon reports, staging the
// answers bus_inp gives, and reading the port switch. bus.c binds it to the
// RP2350's PIO.
#pragma once
#include <stdbool.h>
#include <stdint.h>

#include "vdp_core.h"

// A word from bus_mon (bus.pio): the pins from GPIO 20 at TPB.
#define BUS_D(w)     ((uint8_t)(w))
#define BUS_N(w)     ((uint8_t)(((w) >> 8) & 7))
#define BUS_MRD(w)   (((w) >> 20) & 1)     // /MRD: 0 in an output cycle (memory read)
#define BUS_CLEAR(w) (((w) >> 22) & 1)
static inline uint32_t bus_word(uint8_t n, uint8_t d, bool inp) {
    return d | (uint32_t)n << 8 | (inp ? 1u : 0) << 20 | 1u << 22;
}

// One I/O cycle: OUT P / OUT P+1 write; INP P / INP P+1 take the read's side
// effects (the value itself was already on the bus, from bus_stage).
// Cycles on other ports are ignored. Returns true if it was the card's.
bool bus_event(vdp_t *v, uint32_t w);

// While a blit runs in steps (v->busy), whether this cycle can be applied
// now without finishing it: selects, STATUS reads, writes to the blitter
// registers (ignored while busy, §4.6) and other ports' cycles. Anything
// else waits behind the blit.
static inline bool bus_event_now(const vdp_t *v, uint32_t w) {
    uint8_t n = BUS_N(w);
    if (n != v->port) return true;
    return !BUS_MRD(w) && v->sel >= 0x60 && v->sel <= 0x6F;
}

// STATUS.BUSY (SPEC 4.1): the blitter is running.
#define BUS_ST_BUSY 0x40

// Whether this cycle starts a blit: an OUT P with BLT_OP selected, an
// operation 0-2 and the blitter free (4.6). Its setup can take hundreds of
// microseconds (a copy reads its whole source first), and the 1802 may read
// STATUS again within a few, so bus.c stages BUSY before applying it: a
// program waiting for the blitter must never see it free while a blit is
// starting (it would send the next blit's registers, ignored while busy).
static inline bool bus_starts_blit(const vdp_t *v, uint32_t w) {
    return !BUS_MRD(w) && BUS_N(w) == v->port && v->sel == 0x6F && !v->busy && BUS_D(w) <= 2;
}

// What bus_inp should answer next: bits 0-7 INP P, bits 8-15 INP P+1.
static inline uint32_t bus_stage(const vdp_t *v) {
    return vdp_peek_data(v) | (uint32_t)vdp_read_status(v) << 8;
}

// The port switch SW3 (GPIO 7-9, pull-ups, a closed switch reads 0 and
// means 1): P = 1-6, or 0 (the card stays off the bus) for 0 and 7, which
// SPEC §3.2 doesn't allow (Q-15).
static inline uint8_t bus_port_from_switch(uint32_t gpio7_9) {
    uint8_t p = (uint8_t)(~gpio7_9 & 7);
    return p == 7 ? 0 : p;
}

// The jump table for bus_inp's first eight instructions, as targets:
// table[n] = data for P, status for P + 1, idle otherwise (and all idle for
// P = 0).
void bus_table(uint8_t port, uint8_t idle, uint8_t data, uint8_t status, uint8_t table[8]);
