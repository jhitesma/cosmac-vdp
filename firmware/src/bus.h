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
// Core 0's main loop, before anything else it does: the blit in progress,
// to its end or for 1 ms; true if it isn't done yet (then don't start
// anything long: the host's cycles are waiting behind it).
bool bus_blit_task(void);

typedef struct {
    uint32_t cycles;            // I/O cycles seen (any port)
    uint32_t ours;              // of them, on ports P and P + 1
    uint32_t clears;            // host resets seen (/CLEAR falling)
    uint32_t ring_max;          // most cycles waiting at once (the ring holds 1024)
    uint8_t port;               // P, 0 = off the bus
    bool host_on;
    bool answering;             // bus_inp running: INP cycles get answers
    // INP P checked: the byte on the bus at TPB against the one the card
    // should have answered (its data port as the cycle arrives); the last
    // mismatch with the word bus_inp had staged then (Q-15 diagnostics)
    uint32_t inp_checked, inp_wrong;
    uint8_t wrong_got, wrong_want, wrong_staged;
    // the last wrong INP (Q-28): the cycles before it (ring words, ns before its
    // TPB; [0] is the INP), the answers the CPU staged around it (ns relative to
    // its TPB, + after), and bus_sel's channel b then (an entry, or -1 parked)
    uint32_t snap_w[10];
    int32_t snap_ns[10];
    uint8_t snap_hd[8], snap_hs[8];
    int32_t snap_hns[8];
    int16_t snap_sel;
    bool snap_status;                   // the snapshot is of a wrong STATUS read
    uint32_t status_wrong;              // INP P + 1 not what was staged (BUSY late, Q-28)
    uint8_t status_got, status_want;
    // /CLEAR and host-power changes shorter than 100 us (with the filter on,
    // not acted on), and the times the host's power went off (Q-15)
    uint32_t clear_blips, pwr_blips, host_offs;
    // Where core 0's time goes (Q-27). The longest ones are since the last
    // bus_stats call; cycles are clk_sys cycles.
    uint32_t service_max;       // the longest service() call, in cycles
    uint32_t service_max_kind, service_max_words;  // ... its path (0 bus, 1 doorbell, 3 service()) and words applied
    uint32_t tick_lag_max;      // the longest a line's doorbell waited for service(), us
    uint32_t line_jumps;        // services that moved the raster over 8 lines (not cleared by c)
    uint32_t line_jump_max;     // the most lines one service moved it (since boot)
    uint32_t catch_ups;         // line work done in the bus interrupt, the doorbell held off (Q-28)
    uint32_t hold_max_us;       // the longest that cycles waited in the ring behind a blit
    uint32_t blits;             // blits started
    uint64_t blit_bytes;        // their W x H
    uint64_t blit_cycles;       // CPU time spent on them, in cycles
    uint32_t blit_max_us;       // the longest blit, from BLT_OP to done
    uint32_t blit_step_max;     // the longest step (interrupts off), in cycles
    // The steps, and what the longest one was doing (Q-28: a few take
    // ~200 us though the average is ~1 us)
    uint32_t blit_steps, blit_slow;     // all of them, those over 20 us
    uint32_t blit_rescues;              // times the main loop was held and an interrupt stepped the blit
    // Q-28's back-to-back budget: the time from an I/O cycle of ours (its
    // TPB) to the next answer staged, taken for the oldest such cycle in each
    // service. Bins up to 0.5, 1, 1.4 (the 6.4 MHz budget), 2, 5 (the 1.79
    // MHz budget), 10 us, then longer (or behind a blit, or past the timer).
    uint32_t lat_n, lat_bin[7];
    uint32_t lat_max_ns;                // the longest, since the last bus_stats
    // Q-28's diagnostics: the bins above for each path that applied the
    // cycle (PIO interrupt's first drain, line doorbell's first drain, a
    // later drain of either, anything else); TPB -> service() entry and
    // entry -> staged (bins 0.3 / 0.5 / 0.75 / 1 / 1.5 / 2 us, then longer),
    // and the cycles that landed while a service ran (in neither split)
    uint32_t path_n[4], path_bin[4][7];
    uint32_t wait_bin[7], work_bin[7], mid_service;
    // The wrong INPs: first in their drain, after a cycle of ours in the
    // same drain; the bus carried what was staged while the INP was being
    // driven or just before (late), or not (never: the drive, Q-28 (f))
    uint32_t wrong_first, wrong_after_ours, wrong_late, wrong_never;
    uint32_t wrong_after[6];
    uint32_t stream_fast;               // stream INPs the short way (vdp_read_stream)
    uint32_t raster_lock_max, raster_lock_line;   // the longest line start with interrupts off (cycles), its line
    uint32_t ahead_n;                   // stream answers staged ahead (read_ahead, Q-28)
    uint32_t fp_n;                      // the fast path's first word, profiled (P): entry->svc_begin done, ->drain's loop, ->written+staged, ->handler end
    uint64_t fp_sum[4];
    uint32_t fp_max[4];
    uint32_t bell_n;                    // the doorbell's lock, profiled (P): entry->drained, raster, table, staged+pins, then the slow side
    uint64_t bell_sum[5];
    uint32_t bell_max[5];            // by the card's cycles before: select, data OUT, data INP, STATUS INP, none, data OUT + select
    uint8_t never_got, never_want;
    uint16_t never_effect;              // the answer in effect before it (0x100: none known)
    uint32_t never_ago_ns;              // staged this long before its TPB (~0: unknown, over 400 us)
    // A service's first cycle of ours, in CPU cycles: entry to its first
    // word, the word and blit checks, applying it, working out and staging
    // the answer, the INP checker and the meters; and the PIO handler's whole
    // length when it timed one (sums and the longest)
    uint32_t prof_n;
    uint64_t prof_sum[6];
    uint32_t prof_max[6];
    struct {
        uint32_t us;                    // its length by the microsecond timer
        uint32_t at_ms;                 // when (ms since boot)
        uint8_t in_service, op, mode;   // (mode: B_FILL, B_SCRATCH, B_DIRECT)
        uint32_t w, h, row, col, bytes; // the blit; its row, column before; bytes done
    } slow;
} bus_stats_t;
void bus_stats(bus_stats_t *s);     // (the longest ones start again)
void bus_set_profile(bool on);  // the profile line in s (off: nothing timed, ~80 cycles a cycle saved)
bool bus_profile(void);
void bus_trace_dump(void);       // the diagnostic trace (VDP_TRACE builds), console Y
void bus_set_meters(bool on);   // the staging meters in s (bins, paths, late / never): off at power-on
bool bus_meters(void);
void bus_clear_stats(void);     // the counters back to 0

// The filter on /CLEAR and the host's +5 V (on at power-on): a change is
// acted on once it has lasted 100 us. Off: at once (the first firmware).
void bus_set_filter(bool on);
bool bus_filter(void);

// How the card lets go of D0-D7 after its INP (Q-15): DOE off, then DOUT to
// 0 at once (the first firmware), 31 PIO cycles later (the default, 123 ns),
// or never
// (the byte stays on U4's inputs, zeroed when the host goes off).
enum { BUS_RELEASE_AT_ONCE, BUS_RELEASE_HOLD, BUS_RELEASE_KEEP };
void bus_set_release(uint8_t r);
uint8_t bus_release(void);

// The bus monitor: the latest I/O cycles (bus_mon words, bus_core.h), oldest
// first; false when there is none new. Lost ones are counted in *lost.
bool bus_monitor_next(uint32_t *w, uint32_t *lost);

// Whether the card may drive D0-D7 to answer INP (on at power-on, off in the
// breakout build; VDP_BUS_DRIVE, Q-15). OUT cycles, /INT and /FLAG work either way.
void bus_set_drive(bool on);
bool bus_drive(void);

// The DMA loader (dmaload.c) borrows D0-D7 and DOE from bus_inp for a load.
void bus_lend_data_pins(bool lend);
