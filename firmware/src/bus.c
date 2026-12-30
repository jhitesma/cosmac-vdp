// The card on the 1802 bus: see bus.h.
#include <stdio.h>
#include "bus.h"
#include "hostclk.h"

#include "hardware/dma.h"
#include "hardware/pwm.h"
#include "hardware/gpio.h"
#include "hardware/irq.h"
#include "hardware/pio.h"
#include "hardware/structs/m33.h"
#include "hardware/clocks.h"
#include "pico/multicore.h"
#include "pico.h"
#include "hardware/timer.h"
#include "hardware/sync.h"

#include "bus.pio.h"
#include "bus_core.h"
#include "dvi.h"
#include "dmaload.h"
#include "pins.h"

#define PIO_INP pio0
#define PIO_MON pio1
#define SM 0
#define RING_BITS 12                            // 4 KB: 1024 cycles (8 KB cost ~8 KB of padding: its alignment)
#define RING_N (1u << (RING_BITS - 2))
#define MON_N 256
#ifndef VDP_READ_AHEAD
#define VDP_READ_AHEAD 1                        // the stream read-ahead (Q-28; 0: off, to compare)
#endif
#ifndef VDP_BLIT_ASYNC
#define VDP_BLIT_ASYNC 1
#endif
// bus_inp (bus.pio) reads D0-D7 this long after each TPB rises (a TPB is a
// clock wide: 156 ns at 6.4 MHz, 560 at 1.79), and waits this long after N
// appears before it drives, for the fetch's RAM to let go of D0-D7 (Q-28)
#define SAMPLE_NS 100
#define DRIVE_NS 40
// Blits run in core 0's main loop (bus_blit_task), ahead of everything else
// there, a step at a time with interrupts off: BLIT_STEP bytes one by one
// or eight times as many by memset/memcpy (vdp_blit_step). At 96 the
// host measured 1-2 us a step, the card 20 us on out2, long enough with
// interrupts off to make INP answers stale; 24 until we know why. service() only does the first step, when BLT_OP is written (a small
// blit is then done at once): a long service held off core 0's rendering
// and the INP staging (Q-27). bus_blit_task gives up after BLIT_TASK_US, so
// the main loop's other work is never held for long.
#define BLIT_STEP 24
#define BLIT_TASK_US 1000
// If the main loop is held (a long printf, a long Q-terminal pass), the blit
// stops, the host's cycles wait behind it, and the 1024-cycle ring is full
// after ~20 ms of OUTs at 1.79 MHz: then cycles are lost (Q-27, ring peak
// 1023 on the Elf). So service() watches: a blit the main loop hasn't
// stepped for BLIT_RESCUE_US is stepped from a spare interrupt at the lowest
// priority (below USB and the loader's timer), which preempts the held loop.
#define BLIT_RESCUE_US 500
// /CLEAR and the host's +5 V are acted on once a change has lasted this long
// (the filter, console f): a shorter one is a blip, counted (Q-15)
#define BLIP_US 100
// GPIO 45 (free until card memory, Q-21) is high while service() runs: scope
// it against TPB to see the INP staging time (Q-15). -DVDP_SERVICE_PIN=-1: off.
#ifndef VDP_SERVICE_PIN
#define VDP_SERVICE_PIN 45
#endif
// -DVDP_PIN_AT_STAGE=1 (a scope build, Q-28): the pin falls as soon as an
// answer is staged instead, so its width is entry -> staged on the scope
#ifndef VDP_PIN_AT_STAGE
#define VDP_PIN_AT_STAGE 0
#endif

static uint32_t ring[RING_N] __attribute__((aligned(1u << RING_BITS)));
// Each ring word's arrival time (Q-28's meter): a second DMA channel,
// chained to the ring's, copies a free PWM counter here after every word.
// STAMP_SLICE's pins are never PWM, so it only counts: clk_sys / 4 (15.9 ns
// at 252 MHz), wrapping every 1.04 ms. A stamp lands ~160 ns after its TPB
// rose (bus_mon's [31] and the DMA), added back in STAMP_LAG_NS.
static uint32_t ring_t[RING_N] __attribute__((aligned(1u << RING_BITS)));
#define STAMP_SLICE 11
#define STAMP_DIV 4
#define STAMP_LAG_NS 160
static uint32_t rd;
static int dma_ch, dma_t;
static uint32_t lat_bound[6];       // the bins' bounds in stamp ticks (lag taken off)
static uint32_t lat_max_t;          // the longest since the last bus_stats, in ticks
static bool lat_held;               // the last service left cycles behind a blit
// Q-28's diagnostic meters (console s): which path applied each cycle of
// ours, and its staging time split into TPB -> service() entry and entry ->
// staged. A cycle is applied by the first drain of a PIO interrupt's
// service, of a line doorbell's, by a later drain of either (it landed
// while the service ran), or by another caller (a blit's end, a lend).
enum { PATH_PIO, PATH_BELL, PATH_TRAIL, PATH_OTHER };
static uint8_t svc_path = PATH_OTHER;   // the path of the drain running now
static uint8_t svc_kind;                // the path a service started on, and its words (the longest's, s)
static uint32_t svc_words;
static uint32_t svc_t;                  // service()'s entry stamp
static uint32_t wait_bound[6];          // TPB -> entry bins in ticks (lag taken off)
static uint32_t work_bound[6];          // entry -> staged bins in ticks
// The data-port answers staged, newest last, so a wrong INP can be told
// apart: did the bus carry what was staged when it was driven (staging was
// late), or something never staged then (the drive itself, Q-28 (f))?
#define HIST_N 16
static struct { uint32_t t, us; uint8_t d, st; } hist[HIST_N];
static uint32_t hist_n;
static volatile uint32_t mcyc_ticks = 300;  // a host machine cycle (8 clocks) + the stamp's lag, in ticks
static uint32_t drain_applied;          // cycles applied by the drain running now
// Where a service's first cycle spends its CPU cycles (console s): from
// service() entry, at each step of the first drain's first word
static uint32_t svc_c0;                 // service()'s entry, DWT cycles
static bool prof_on;                    // this drain's first word is being timed
static volatile bool prof_enabled;      // the console's P (off at power-on)
// The staging meters (lat_note's bins, the paths, the stage history): the
// console's T. Off at power-on: they cost the bus handler ~100 cycles a cycle
static volatile bool meters_on;
static uint32_t fp_c0, fp_c[4];         // the fast path's profile points (P)
static bool fp_on, fp_hit;
static bool pins_dirty;                 // a data OUT may have changed /INT or /FLAG
static volatile uint32_t applied_gen;   // cycles of ours applied (the doorbell's table refresh reruns if it moved)
static bool drain_ours;                 // one of them was ours
static uint8_t prev_kind = 4, prev2_kind = 4;   // the card's last two cycles: 0 select, 1 data OUT, 2 data INP, 3 STATUS INP
static int doorbell;
static vdp_t *card;
static volatile uint32_t tick_line;
static uint32_t staged = 0xFFFFFFFF;
// Q-28's spike (fix 5): a register select answered by PIO1's bus_sel and two
// DMA channels from sel_tab, which the CPU keeps of what every register reads
// as. -DVDP_SEL_DMA=0: the CPU answers selects, as before.
#ifndef VDP_SEL_DMA
#define VDP_SEL_DMA 1
#endif
#if VDP_SEL_DMA
static uint8_t sel_tab[256] __attribute__((aligned(256)));
// Whether bus_sel has answered a select the CPU hasn't applied yet: the
// CPU parks channel b's read address at 0 as it applies each select, and a
// lookup since then has left the entry's address there. While one has, a
// newer select's answer is in bus_inp's register, and the CPU must not stage
// an older cycle's answer over it. (A repeat lookup within one TPB changes
// nothing: the same address again.)
static int sel_cb = -1;
static inline bool sel_newer(void) { return sel_cb >= 0 && dma_hw->ch[sel_cb].read_addr != 0; }
#endif
static bool host_on, clear_was_low, lent, inp_on;
// Whether bus_inp may answer INP cycles (drive D0-D7). On at power-on since
// the bus card's INP decoding was proven on an Elf II (2026-12-20, Q-15); the
// console's d key turns it off (a first bring-up does, until BUSCARD.md's
// step 4). Off in the breakout build, which has no bus card.
#ifndef VDP_BUS_DRIVE
#define VDP_BUS_DRIVE (!VDP_TXB_BREAKOUT)
#endif
static volatile bool drive = VDP_BUS_DRIVE;
static uint8_t port;
static uint32_t mon[MON_N];
static volatile uint32_t mon_head;
static uint32_t mon_tail;
static volatile bus_stats_t st;
static volatile bool filter = true;
static volatile uint8_t release = BUS_RELEASE_HOLD;
// Q-27 diagnostics (bus_stats): where core 0's time goes
static volatile uint32_t tick_us;       // when core 1 rang for tick_line
static uint32_t seen_line = 0xFFFFFFFF; // the tick_line service() last saw
static uint32_t hold_since;             // when cycles began to wait behind a blit (0: none do)
static uint32_t blit_since;             // when the blit in progress began
static volatile uint32_t blit_task_at;  // when bus_blit_task last stepped (or looked)
static int rescue_irq = -1;             // the spare interrupt that steps a held blit
static void on_rescue(void);

// A pin's level as the card acts on it: with the filter on, a change counts
// once it has lasted BLIP_US, and a shorter one is counted as a blip.
typedef struct {
    bool level;                 // the level acted on
    bool raw;                   // the last sample
    uint32_t since;             // when the samples left `level`
} debounce_t;
static debounce_t pwr_pin, clear_pin;

static bool __not_in_flash_func(debounce)(debounce_t *d, bool raw, uint32_t now, volatile uint32_t *blips) {
    if (raw != d->level) {
        if (d->raw == d->level) d->since = now;     // just left it
        if (!filter || now - d->since >= BLIP_US) d->level = raw;
    } else if (d->raw != d->level) {
        (*blips)++;                                 // back before BLIP_US
    }
    d->raw = raw;
    return d->level;
}

// ---- PIO0 bus_fetch + bus_inp: the jump table and the delays ----

#define SM_FETCH 0                  // bus_fetch: reads each fetch, flags INP P / P + 1
#define SM_INP 1                    // bus_inp: drives the answer
static uint inp_off;                // where bus_inp was loaded

// bus_fetch's table on the fetched byte's low three bits: P and P + 1 go on
// to check the rest of it (an INP to the card), the others back to top.
static void patch_table(uint8_t p) {
    uint8_t t[8];
    bus_table(p, bus_fetch_offset_top, bus_fetch_offset_check, bus_fetch_offset_check, t);
    for (int n = 0; n < 8; n++) PIO_INP->instr_mem[n] = pio_encode_jmp(t[n]);
}

// A delay field set from clk_sys (none of these instructions is a jmp, so
// the unrelocated instruction is the one loaded)
static void patch_one_delay(uint at, uint16_t instr, uint32_t ns) {
    uint32_t cycles = (uint32_t)((uint64_t)clock_get_hz(clk_sys) * ns / 1000000000u);
    if (cycles > 31) cycles = 31;
    PIO_INP->instr_mem[at] = (uint16_t)((instr & ~(0x1Fu << 8)) | cycles << 8);
}

static void patch_delay(void) {
    patch_one_delay(bus_fetch_offset_sample_delay,
                    bus_fetch_program_instructions[bus_fetch_offset_sample_delay], SAMPLE_NS);
    patch_one_delay(inp_off + bus_inp_offset_drive_delay,
                    bus_inp_program_instructions[bus_inp_offset_drive_delay], DRIVE_NS);
}

// How bus_inp lets go of D0-D7 (Q-15): DOE off, then DOUT to 0. U4's /OE
// rises through R19 (2.2 kΩ) after U5 lets go, so with DOUT zeroed at once
// U4 can put 00 on the bus for tens of ns while the host may still be
// storing the byte. HOLD zeroes DOUT 31 PIO cycles (123 ns) after DOE;
// KEEP leaves the byte there (zeroed when the host goes off, inp_run).
static void patch_release(void) {
    uint16_t d = bus_inp_program_instructions[bus_inp_offset_done] & ~(0x1Fu << 8);
    PIO_INP->instr_mem[inp_off + bus_inp_offset_done] =
        (uint16_t)(d | (release == BUS_RELEASE_AT_ONCE ? 0u : 31u << 8));
    PIO_INP->instr_mem[inp_off + bus_inp_offset_unset] = release == BUS_RELEASE_KEEP
        ? (uint16_t)pio_encode_nop() : bus_inp_program_instructions[bus_inp_offset_unset];
}

// D0-D7 low and DOE off, from the CPU (bus_inp stopped or not)
static void data_pins_quiet(void) {
    uint64_t mask = 0xFFull << PIN_DOUT_BASE | 1ull << PIN_DOE;
    pio_sm_set_pins_with_mask64(PIO_INP, SM_INP, 0, mask);
}

static void inp_run(bool on) {
    const uint32_t both = 1u << SM_FETCH | 1u << SM_INP;
    inp_on = on;
    pio_set_sm_mask_enabled(PIO_INP, both, false);
    data_pins_quiet();
    pio_sm_clear_fifos(PIO_INP, SM_FETCH);
    pio_sm_clear_fifos(PIO_INP, SM_INP);
    pio_restart_sm_mask(PIO_INP, both);
    pio_sm_exec(PIO_INP, SM_FETCH, pio_encode_set(pio_x, 0x68 >> 3));     // an INP's top five bits
    pio_sm_exec(PIO_INP, SM_FETCH, pio_encode_jmp(bus_fetch_offset_top));
    pio_sm_exec(PIO_INP, SM_INP, pio_encode_jmp(inp_off + bus_inp_offset_top));
    pio_interrupt_clear(PIO_INP, 4);                                    // no fetch seen yet
    staged = 0xFFFFFFFF;
    if (on) pio_enable_sm_mask_in_sync(PIO_INP, both);
}

static void inp_init(void) {
    pio_set_gpio_base(PIO_INP, 16);
    pio_claim_sm_mask(PIO_INP, 1u << SM_FETCH | 1u << SM_INP);
    hard_assert(pio_add_program_at_offset(PIO_INP, &bus_fetch_program, 0) == 0);
    inp_off = (uint)pio_add_program(PIO_INP, &bus_inp_program);

    pio_sm_config f = bus_fetch_program_get_default_config(0);
    sm_config_set_in_pin_base(&f, PIN_DIN_BASE);            // D0-D7, N0-N2, ... TPB
    sm_config_set_out_shift(&f, true, false, 32);
    sm_config_set_jmp_pin(&f, PIN_TPB);
    sm_config_set_clkdiv_int_frac(&f, 1, 0);
    pio_sm_init(PIO_INP, SM_FETCH, 0, &f);

    pio_sm_config c = bus_inp_program_get_default_config(inp_off);
    sm_config_set_in_pin_base(&c, PIN_N0);
    sm_config_set_in_pin_count(&c, 3);                      // a pin read is N0-N2 alone
    sm_config_set_out_pins(&c, PIN_DOUT_BASE, 8);
    sm_config_set_out_shift(&c, true, false, 32);
    sm_config_set_set_pins(&c, PIN_DOE, 1);
    sm_config_set_jmp_pin(&c, PIN_TPB);
    sm_config_set_fifo_join(&c, PIO_FIFO_JOIN_TXGET);       // the RX FIFO as four registers: the answers
    sm_config_set_clkdiv_int_frac(&c, 1, 0);
    pio_sm_init(PIO_INP, SM_INP, inp_off, &c);

    data_pins_quiet();
    patch_delay();
    pio_sm_set_pindirs_with_mask64(PIO_INP, SM_INP, 0xFFull << PIN_DOUT_BASE | 1ull << PIN_DOE,
                                   0xFFull << PIN_DOUT_BASE | 1ull << PIN_DOE);
    for (int i = 0; i < 8; i++) pio_gpio_init(PIO_INP, PIN_DOUT_BASE + i);
    pio_gpio_init(PIO_INP, PIN_DOE);
    patch_release();
    patch_table(0);
}

// ---- PIO1 bus_mon and its DMA ring ----

static uint mon_off;
static uint32_t tpb_filter = 31;

// bus_mon's and tpb_count's TPB qualifier from the host's clock: TPB is one
// host clock wide, so a fixed 31 PIO cycles (123 ns) missed every TPB above
// ~7.8 MHz (Q-28). 60 % of a TPB, at most 31 (the noise filter of Q-15/19
// is unchanged at the Elf II's 1.79 MHz), at least 8.
static void patch_tpb_filter(uint32_t host_hz) {
    if (host_hz < 100000) return;
    uint32_t c = (uint32_t)(clock_get_hz(clk_sys) / host_hz * 6 / 10);
    if (c > 31) c = 31;
    if (c < 8) c = 8;
    if (c == tpb_filter) return;
    tpb_filter = c;
    static const uint8_t at[2] = {bus_mon_offset_rise, bus_mon_offset_fall};
    for (int k = 0; k < 2; k++) {
        uint16_t i = bus_mon_program_instructions[at[k]];
        PIO_MON->instr_mem[mon_off + at[k]] = (uint16_t)((i & ~(0x1Fu << 8)) | c << 8);
    }
    hostclk_set_filter(c);
}

static void mon_init(void) {
    pio_set_gpio_base(PIO_MON, 16);
    pio_claim_sm_mask(PIO_MON, 1u << SM);
    uint off = (uint)pio_add_program(PIO_MON, &bus_mon_program);
    mon_off = off;
    pio_sm_config c = bus_mon_program_get_default_config(off);
    sm_config_set_in_pin_base(&c, PIN_DIN_BASE);
    sm_config_set_in_shift(&c, false, true, 32);
    sm_config_set_jmp_pin(&c, PIN_TPB);
    sm_config_set_fifo_join(&c, PIO_FIFO_JOIN_RX);
    pio_sm_init(PIO_MON, SM, off, &c);
    pwm_config pc = pwm_get_default_config();
    pwm_config_set_clkdiv_int(&pc, STAMP_DIV);
    pwm_config_set_wrap(&pc, 0xFFFF);
    pwm_init(STAMP_SLICE, &pc, true);
    static const uint32_t bound_ns[6] = {500, 1000, 1400, 2000, 5000, 10000};
    for (int i = 0; i < 6; i++)
        lat_bound[i] = (uint32_t)((uint64_t)(bound_ns[i] - STAMP_LAG_NS) * clock_get_hz(clk_sys) /
                                  (STAMP_DIV * 1000000000ull));
    static const uint32_t split_ns[6] = {300, 500, 750, 1000, 1500, 2000};
    for (int i = 0; i < 6; i++) {
        wait_bound[i] = (uint32_t)((uint64_t)(split_ns[i] - STAMP_LAG_NS) * clock_get_hz(clk_sys) /
                                   (STAMP_DIV * 1000000000ull));
        work_bound[i] = (uint32_t)((uint64_t)split_ns[i] * clock_get_hz(clk_sys) / (STAMP_DIV * 1000000000ull));
    }
    // The ring's channel moves one word and triggers the stamp's, which
    // copies the counter and triggers it back: a stamp for every word, in
    // step (both rings wrap at RING_N; a chain trigger keeps the addresses
    // and reloads the count of 1).
    dma_ch = dma_claim_unused_channel(true);
    dma_t = dma_claim_unused_channel(true);
    dma_channel_config d = dma_channel_get_default_config((uint)dma_ch);
    channel_config_set_transfer_data_size(&d, DMA_SIZE_32);
    channel_config_set_read_increment(&d, false);
    channel_config_set_write_increment(&d, true);
    channel_config_set_ring(&d, true, RING_BITS);
    channel_config_set_dreq(&d, pio_get_dreq(PIO_MON, SM, false));
    channel_config_set_chain_to(&d, (uint)dma_t);
    dma_channel_config t = dma_channel_get_default_config((uint)dma_t);
    channel_config_set_transfer_data_size(&t, DMA_SIZE_32);
    channel_config_set_read_increment(&t, false);
    channel_config_set_write_increment(&t, true);
    channel_config_set_ring(&t, true, RING_BITS);
    channel_config_set_chain_to(&t, (uint)dma_ch);
    dma_channel_configure((uint)dma_t, &t, ring_t, &pwm_hw->slice[STAMP_SLICE].ctr, 1, false);
    dma_channel_configure((uint)dma_ch, &d, ring, &PIO_MON->rxf[SM], 1, true);
}

static inline uint32_t stamp_now(void) { return pwm_hw->slice[STAMP_SLICE].ctr; }

// A diagnostic trace (-DVDP_TRACE=1, Q-28): core 0's bus work on the stamp
// clock, frozen at the first late BUSY (check_status); the console's Y prints it
#ifndef VDP_TRACE
#define VDP_TRACE 0
#endif
enum { TR_ST = 0x20000000, TR_PIO_IN = 1, TR_PIO_OUT, TR_BELL_IN, TR_BELL_UNLOCK, TR_BELL_OUT, TR_STEP_IN, TR_STEP_OUT, TR_SVC_IN, TR_SVC_OUT,
       TR_WORD = 0x40000000, TR_DATA = 0x10000000 };
#if VDP_TRACE
#define TR_N 160
static struct { uint32_t t, tpb, what; } tr[TR_N];
static uint32_t tr_n, tr_at;
static volatile bool tr_frozen;
static void trace2(uint32_t what, uint32_t tpb) {
    if (tr_frozen) return;
    uint32_t i = tr_n++ % TR_N;
    tr[i].t = stamp_now();
    tr[i].tpb = tpb;
    tr[i].what = what;
}
#define trace(w) trace2((w), 0)
#else
#define trace(w) ((void)0)
#define trace2(w, t) ((void)0)
#endif

// The stamp of ring word i: its channel runs right after the word lands,
// so wait for it a moment (never long: a few bus clocks)
static uint32_t __not_in_flash_func(stamp_of)(uint32_t i) {
    for (int n = 0; n < 32; n++) {
        uint32_t w = (uint32_t)((dma_hw->ch[dma_t].write_addr - (uintptr_t)ring_t) / 4) % RING_N;
        if (w != i) break;
        busy_wait_at_least_cycles(4);
    }
    return ring_t[i];
}

// The time from a cycle of ours (its stamp t0) to its answer staged, into
// the bins (Q-28's meter). In ticks here: no division in the service.
static inline int bin_of(uint32_t ticks, const uint32_t *bound) {
    int b = 0;
    while (b < 6 && ticks > bound[b]) b++;
    return b;
}

static void __not_in_flash_func(lat_note)(uint32_t t0) {
    uint32_t now = stamp_now();
    uint32_t ticks = (now - t0) & 0xFFFF;
    int b = lat_held ? 6 : bin_of(ticks, lat_bound);   // behind a blit: long, maybe past the wrap
    st.lat_bin[b]++;
    st.lat_n++;
    st.path_n[svc_path]++;
    st.path_bin[svc_path][b]++;
    if (!lat_held) {
        if (ticks > lat_max_t) lat_max_t = ticks;
        int16_t waited = (int16_t)(svc_t - t0);
        if (waited < 0) st.mid_service++;       // it landed while this service ran
        else {
            st.wait_bin[bin_of((uint32_t)waited, wait_bound)]++;
            st.work_bin[bin_of((now - svc_t) & 0xFFFF, work_bound)]++;
        }
    }
    lat_held = false;
}

// A wrong INP (bus byte d, its ring stamp t): was d staged while the INP was
// being driven (from a machine cycle before its TPB), or the answer in
// effect just before that? Then the card staged it late; if not, the bus
// carried a byte the card never staged then.
static bool __not_in_flash_func(was_staged)(uint8_t d, uint32_t t, uint32_t *effect, uint32_t *ago) {
    uint32_t w = mcyc_ticks, us = time_us_32();
    *effect = 0x100;
    *ago = 0xFFFF;
    for (uint32_t k = 0; k < HIST_N && k < hist_n; k++) {
        const uint32_t i = (hist_n - 1 - k) % HIST_N;
        bool old = us - hist[i].us > 400;       // stamps wrap at 1.04 ms
        int16_t dt = (int16_t)(t - hist[i].t);
        if (!old && dt < 0) continue;           // staged after the INP
        if (!old && (uint32_t)dt < w) {         // staged during it
            if (hist[i].d == d) return true;
            continue;
        }
        *effect = hist[i].d;                    // in effect before it
        if (!old) *ago = (uint32_t)dt;
        return hist[i].d == d;
    }
    return false;
}

static uint32_t lat_ns(uint32_t ticks) {
    return (uint32_t)((uint64_t)ticks * STAMP_DIV * 1000000000u / clock_get_hz(clk_sys)) + STAMP_LAG_NS;
}

// ---- the service: core 0, highest priority, from either interrupt ----

// The answers into bus_inp's registers (bus.pio): the data port's byte
// (bits 0-7) at P & 3, STATUS (bits 8-15) at (P + 1) & 3. bus_inp reads one
// as it drives an INP, so whatever is here then is what the host gets.
#if VDP_TRACE
static uint8_t tr_last_st = 0xFF;
#define TRACE_ST(b, src) do { if ((uint8_t)(b) != tr_last_st) { tr_last_st = (uint8_t)(b); trace(TR_ST | (src) << 8 | (uint8_t)(b)); } } while (0)
#else
#define TRACE_ST(b, src) ((void)0)
#endif
#if VDP_TRACE
#define TRACE_D(b, src) trace(TR_DATA | (src) << 8 | (uint8_t)(b))
#else
#define TRACE_D(b, src) ((void)0)
#endif
#if VDP_SEL_DMA
// The data port's answer alone (STATUS unchanged), for the fast path: the
// table's entry for the register now selected (it is exact: make test)
static inline void stage_data(uint8_t d) {
    if (sel_newer()) return;                    // a select's lookup is newer
    PIO_INP->rxf_putget[SM_INP][port & 3] = d;
    if (sel_newer()) PIO_INP->rxf_putget[SM_INP][port & 3] = *(volatile uint8_t *)dma_hw->ch[sel_cb].read_addr;
    staged = (staged & 0xFF00) | d;
    TRACE_D(d, 1);
}
#endif

static void stage(uint32_t s) {
    TRACE_ST(s >> 8, 1);
#if !VDP_SEL_DMA
    if (s == staged) return;
#else
    // bus_sel has answered a select this CPU hasn't applied yet: its answer is
    // in the data-port register and newer than anything here (the doorbell's
    // restage once wrote over it, 2026-12-28); STATUS still goes
    if (sel_newer()) {
        PIO_INP->rxf_putget[SM_INP][(port + 1) & 3] = (s >> 8) & 0xFF;
        staged = (staged & 0xFF) | (s & 0xFF00);
        return;
    }
#endif
    PIO_INP->rxf_putget[SM_INP][port & 3] = s & 0xFF;
    PIO_INP->rxf_putget[SM_INP][(port + 1) & 3] = (s >> 8) & 0xFF;
    TRACE_D(s, 2);
#if VDP_SEL_DMA
    // a lookup between the look above and the write: put its answer back
    // (channel b's read address is the newest lookup's entry)
    if (sel_newer()) PIO_INP->rxf_putget[SM_INP][port & 3] = *(volatile uint8_t *)dma_hw->ch[sel_cb].read_addr;
#endif
#if VDP_SERVICE_PIN >= 0 && VDP_PIN_AT_STAGE
    gpio_put(VDP_SERVICE_PIN, 0);
#endif
    staged = s;
    uint32_t i = hist_n++ % HIST_N;
    if (!meters_on) return;
    hist[i].t = stamp_now();
    hist[i].us = time_us_32();
    hist[i].d = (uint8_t)s;
    hist[i].st = (uint8_t)(s >> 8);
}

static inline uint32_t ring_wr(void) {
    return (uint32_t)((dma_hw->ch[dma_ch].write_addr - (uintptr_t)ring) / 4) % RING_N;
}

// One step of the blit in progress (interrupts off, or in service()); false
// when that finished it.
static bool __not_in_flash_func(blit_step)(vdp_t *v, bool in_service) {
    const vdp_blit_t *b = &v->blt;
    uint32_t row = b->mode == B_SCRATCH && b->fi < b->h ? b->fi : b->i;
    uint32_t col = b->mode == B_SCRATCH && b->fi < b->h ? b->fj : b->j;
    uint32_t done0 = (b->mode == B_SCRATCH ? b->fi * b->w + b->fj : 0) + b->i * b->w + b->j;
    uint32_t t0 = time_us_32();
    uint32_t c0 = m33_hw->dwt_cyccnt;
    bool more = vdp_blit_step(v, BLIT_STEP);
    uint32_t c = m33_hw->dwt_cyccnt - c0;
    uint32_t us = time_us_32() - t0;
    st.blit_cycles += c;
    st.blit_steps++;
    if (us > 20) st.blit_slow++;
    if (c > st.blit_step_max) {
        st.blit_step_max = c;
        uint32_t done1 = more ? (b->mode == B_SCRATCH ? b->fi * b->w + b->fj : 0) + b->i * b->w + b->j
                              : (b->mode == B_SCRATCH ? 2 : 1) * b->w * b->h;
        st.slow.us = us;
        st.slow.at_ms = t0 / 1000;
        st.slow.in_service = in_service;
        st.slow.op = b->op;
        st.slow.mode = b->mode;
        st.slow.w = b->w;
        st.slow.h = b->h;
        st.slow.row = row;
        st.slow.col = col;
        st.slow.bytes = done1 - done0;
    }
    if (!more) {
#if VDP_SEL_DMA
        vdp_table_live(v, sel_tab);             // IRQ_STATUS.BLIT
#endif
        uint32_t us = time_us_32() - blit_since;
        if (us > st.blit_max_us) st.blit_max_us = us;
    }
    return more;
}

static inline void __not_in_flash_func(prof)(int k, uint32_t *at) {
    uint32_t c = m33_hw->dwt_cyccnt, d = c - *at;
    st.prof_sum[k] += d;
    if (d > st.prof_max[k]) st.prof_max[k] = d;
    *at = c;
}

#if VDP_SEL_DMA && VDP_READ_AHEAD
// The stream read-ahead (Q-28, T3/T4): while the CPU is behind a run of
// back-to-back INPs of VDATA0/1, the answer it would stage after applying
// them all is known now (vdp_stream_ahead): stage it at once, not after
// applying each one (that was ~14 % stale at 4.5-6.46 MHz). Only when every
// waiting cycle of ours is an INP (an OUT changes what comes next).
// ahead[i]: the byte staged this way for ring word i, the next INP to come
// when it was staged (bit 8 set), so the checker knows what that INP saw.
static uint16_t ahead[RING_N];
static uint32_t ahead_wr = 0xFFFFFFFF;          // the ring's wr the last look saw
static void __not_in_flash_func(read_ahead)(vdp_t *v, uint32_t wr) {
    ahead_wr = wr;
    const uint8_t a = v->sel;
    if (!inp_on || v->busy || !(a == 0x15 || a == 0x1D)) return;
    uint32_t k = 0;
    for (uint32_t j = rd; j != wr; j = (j + 1) % RING_N) {
        uint32_t u = ring[j];
        if (BUS_N(u) == port) {
            if (!BUS_MRD(u)) return;
            k++;
        } else if (BUS_N(u) == port + 1 && !BUS_MRD(u)) return;
    }
    if (k == 0) return;
    uint8_t d = vdp_stream_ahead(v, a == 0x1D, k);
    if (sel_newer()) return;
    PIO_INP->rxf_putget[SM_INP][port & 3] = d;
    if (sel_newer()) {
        PIO_INP->rxf_putget[SM_INP][port & 3] = *(volatile uint8_t *)dma_hw->ch[sel_cb].read_addr;
        return;
    }
    ahead[wr] = 0x100 | d;
    TRACE_D(d, 3);
    st.ahead_n++;
}
#else
#define read_ahead(v, wr) ((void)0)
#endif

// Apply the waiting cycles in order; true if one has to wait behind a blit.
// The INP checker (Q-15 diagnostics): an INP P against what the card meant,
// the answer staged before the cycle was applied (Q-28: it runs after the next
// answer is staged, so it costs the host nothing)
static void __not_in_flash_func(snap)(uint32_t i, bool status) {
    st.snap_status = status;
    uint32_t t0 = stamp_of(i);
    for (int k = 0; k < 10; k++) {
        uint32_t j = (i + RING_N - (uint32_t)k) % RING_N;
        st.snap_w[k] = ring[j];
        st.snap_ns[k] = (int32_t)(int16_t)(t0 - ring_t[j]) * (int32_t)(STAMP_DIV * 1000) / 252;
    }
    for (uint32_t k = 0; k < 8 && meters_on; k++) {
        const uint32_t h = (hist_n - 1 - k) % HIST_N;
        st.snap_hd[k] = hist[h].d;
        st.snap_hs[k] = hist[h].st;
        st.snap_hns[k] = (int32_t)(int16_t)(hist[h].t - t0) * (int32_t)(STAMP_DIV * 1000) / 252;
    }
#if VDP_SEL_DMA
    uint32_t ra = sel_cb >= 0 ? dma_hw->ch[sel_cb].read_addr : 0;
    st.snap_sel = ra ? (int16_t)(ra - (uintptr_t)sel_tab) : -1;
#endif
}

// STATUS read against what was staged (Q-28: BUSY late after BLT_OP)
// (only the read right after a blit's start: BUSY must be set, SPEC 4.6)
static bool blit_just_started;
static void __not_in_flash_func(check_status)(uint32_t w, uint32_t meant, uint32_t i) {
    (void)meant;
    if (BUS_D(w) & BUS_ST_BUSY) return;
    st.status_wrong++;
#if VDP_TRACE
    if (!tr_frozen) {
        trace2(TR_WORD | 0x80000 | (w & 0x1007FF), stamp_of(i));    // this STATUS read, marked
        tr_at = stamp_of(i);
        tr_frozen = true;
    }
#endif
    st.status_got = BUS_D(w);
    st.status_want = (uint8_t)(meant >> 8);
    snap(i, true);
}

static void __not_in_flash_func(check_inp)(uint32_t w, uint32_t meant, uint32_t i) {
    uint8_t want = (uint8_t)meant;
    st.inp_checked++;
    if (BUS_D(w) == want) return;
    st.inp_wrong++;
    st.wrong_after[prev_kind == 0 && prev2_kind == 1 ? 5 : prev_kind]++;
    snap(i, false);
#if VDP_TRACE
    if (!tr_frozen) {
        trace2(TR_WORD | 0x80000 | (w & 0x1007FF), stamp_of(i));    // this INP, marked
        tr_at = stamp_of(i);
        tr_frozen = true;
    }
#endif
    st.wrong_got = BUS_D(w);
    st.wrong_want = want;
    st.wrong_staged = (uint8_t)staged;
    if (drain_applied == 0) st.wrong_first++;
    if (drain_ours) st.wrong_after_ours++;
    uint32_t effect, ago;
    if (!meters_on) {                           // (no stage history kept: not told apart)
    } else if (was_staged(BUS_D(w), stamp_of(i), &effect, &ago)) {
        st.wrong_late++;
    } else {
        st.wrong_never++;
        st.never_got = BUS_D(w);
        st.never_want = want;
        st.never_effect = (uint16_t)effect;
        st.never_ago_ns = ago == 0xFFFF ? 0xFFFFFFFF : lat_ns(ago) - STAMP_LAG_NS;
    }
}

// Apply the waiting cycles in order; true if one has to wait behind a blit.
// Each cycle's answer is staged as soon as it is applied, before anything
// else (Q-28: the host's next INP can come 10 host clocks after its TPB,
// 1.6 us at 6.4 MHz); the checks and the meters come after.
static void catch_up(vdp_t *v);

static bool __not_in_flash_func(drain)(vdp_t *v) {
    uint32_t wr = ring_wr();
    drain_applied = 0;
    drain_ours = false;
    uint32_t pc = svc_c0;
    bool timing = prof_on && rd != wr;
    prof_on = false;
    if (timing) prof(0, &pc);                   // 0: entry to the first word
    if (rd != wr) {
        uint32_t waiting = (wr - rd) % RING_N;
        if (waiting > st.ring_max) st.ring_max = waiting;
        // Behind: a blit started by a write still waiting here has started on the
        // bus already, and STATUS must say BUSY now (SPEC 4.6), not when the
        // CPU gets to it (Q-28: after 16 back-to-back writes it was 12 words
        // behind). Follow the selection through the waiting words to find one.
        if (waiting > 1 && !v->busy && inp_on) {
            uint8_t sel = v->sel;
            for (uint32_t j = rd; j != wr; j = (j + 1) % RING_N) {
                uint32_t u = ring[j];
                if (BUS_N(u) == port + 1) {
                    if (!BUS_MRD(u)) sel = BUS_D(u);
                } else if (BUS_N(u) == port) {
                    if (!BUS_MRD(u) && sel == 0x6F && BUS_D(u) <= 2) {
                        PIO_INP->rxf_putget[SM_INP][(port + 1) & 3] = (staged >> 8 | BUS_ST_BUSY) & 0xFF;
                        TRACE_ST(staged >> 8 | BUS_ST_BUSY, 2);
                        break;
                    }
                    if (!(sel == 0x15 || sel == 0x1D || sel == 0x21)) sel++;    // (VDATA0, VDATA1, PAL_DATA: streams)
                }
            }
        }
    }
    // (wr again before leaving: a word that landed meanwhile goes on here, not
    // after a return and a new drain, ~1 us later, Q-28)
    while (rd != wr || (wr = ring_wr()) != rd) {
        uint32_t i = rd;
        uint32_t w = ring[i];
#if VDP_SEL_DMA && VDP_READ_AHEAD
        if (ahead[i]) {                         // this word came after a read-ahead staged this
            staged = (staged & 0xFF00) | (ahead[i] & 0xFF);
            ahead[i] = 0;
        }
        {
            uint32_t now_wr = ring_wr();
            if (now_wr != ahead_wr) read_ahead(v, now_wr);
        }
#endif
        if (tick_line != seen_line) catch_up(v);     // (cheap unless a line is due)
        if (v->busy && !bus_event_now(v, w)) return true;
        rd = (i + 1) % RING_N;
        // The short way for the commonest cycle: a data OUT to a register that only
        // stores it (Q-28: a blit's 15 parameters, layers, ...; ~half the CPU cycles)
        if (BUS_N(w) == port && !BUS_MRD(w)) {
            const uint8_t a = v->sel;
            if (fp_on && !fp_hit) fp_c[1] = m33_hw->dwt_cyccnt;
            if (vdp_write_plain(v, BUS_D(w))) {
#if VDP_SEL_DMA
                sel_tab[a] = BUS_D(w);
#endif
#if VDP_SEL_DMA
                if (inp_on && rd == ring_wr()) {        // (live: a read-ahead may have staged newer words)
                    if (a == 0x09) stage(bus_stage(v));     // IRQ_ENABLE: STATUS.IRQ may change
                    else stage_data(sel_tab[v->sel]);
                }
#else
                if (inp_on && rd == wr) stage(bus_stage(v));
#endif
                if (fp_on && !fp_hit) { fp_c[2] = m33_hw->dwt_cyccnt; fp_hit = true; }
                if (a == 0x09 || a == 0x0D) pins_dirty = true;     // IRQ_ENABLE, FLAG_SRC
                applied_gen++;
                prev2_kind = prev_kind;
                prev_kind = 1;
                blit_just_started = false;
                drain_applied++;
        svc_words++;
                drain_ours = true;
                st.cycles++;
                st.ours++;
                if (meters_on) lat_note(stamp_of(i));
                mon[mon_head % MON_N] = w;
                mon_head++;
                trace2(TR_WORD | (w & 0x1007FF), ring_t[i]);
                timing = false;
                continue;
            }
        }
#if VDP_SEL_DMA
        // the short way for a stream's INP (T3/T4: VDATA0 back to back): the
        // pointer steps, the table follows, the next byte is staged
        if (BUS_N(w) == port && BUS_MRD(w) && (v->sel == 0x15 || v->sel == 0x1D) && !v->busy && inp_on) {
            uint32_t meant = staged;
            uint8_t d = vdp_read_stream(v, sel_tab);
            {                                   // the next byte, or past INPs that landed meanwhile
                uint32_t now_wr = ring_wr();    // (a burst once stayed one INP late throughout,
                if (rd == now_wr) stage_data(d);    // its read-ahead each time just past the deadline)
                else if (now_wr != ahead_wr) read_ahead(v, now_wr);
            }
            if (meant != 0xFFFFFFFF) check_inp(w, meant, i);
            applied_gen++;
            prev2_kind = prev_kind;
            prev_kind = 2;
            blit_just_started = false;
            drain_applied++;
        svc_words++;
            drain_ours = true;
            st.cycles++;
            st.ours++;
            st.stream_fast++;
            if (meters_on) lat_note(stamp_of(i));
            mon[mon_head % MON_N] = w;
            mon_head++;
            trace2(TR_WORD | (w & 0x1007FF), ring_t[i]);
            timing = false;
            continue;
        }
#endif
        bool was_busy = v->busy;
        bool starts = bus_starts_blit(v, w);
        uint32_t busy = starts ? (uint32_t)BUS_ST_BUSY << 8 : 0;
        if (starts && inp_on) {                 // BUSY first, straight into the register: the host's
            uint8_t sb = (uint8_t)(vdp_read_status(v) | BUS_ST_BUSY);   // STATUS read can be 1.5 us away
            PIO_INP->rxf_putget[SM_INP][(port + 1) & 3] = sb;
            staged = (staged & 0xFF) | (uint32_t)sb << 8;
            TRACE_ST(sb, 1);
        }
        uint32_t meant = staged;                // what an INP here was answered from
        if (timing) prof(1, &pc);               // 1: the word read, the blit checks
        bool ours;
        const uint8_t a = v->sel;               // the register a data cycle reads or writes
        uint32_t next = vdp_bus_cycle(v, BUS_N(w), BUS_D(w), BUS_MRD(w), &ours);
        if (timing) prof(2, &pc);               // 2: applying it and working out the answer
#if VDP_SEL_DMA
        // the table first: a select right after this cycle looks it up ~0.2 us after its TPB
        if (ours && BUS_N(w) == port) vdp_table_after(v, sel_tab, a, !BUS_MRD(w), BUS_D(w));
        // a select bus_sel has answered since this cycle: its answer is in the
        // register, and this cycle's would overwrite it; that select stages its own
        if (ours && BUS_N(w) == port + 1 && !BUS_MRD(w)) {     // a select: its own lookup is done
            // channel b still at this select's entry: no newer one since. Park it, and
            // stage (the table could have been behind); at another entry: leave both
            if (dma_hw->ch[sel_cb].read_addr == (uintptr_t)&sel_tab[BUS_D(w)]) {
                // bus_sel looks again while TPB is high (560 ns at 1.79 MHz): park after it
                for (int n = 0; n < 200 && gpio_get(PIN_TPB); n++) {}
                dma_hw->ch[sel_cb].read_addr = 0;
                if (inp_on) stage(next | busy);
            }
        } else if (ours && inp_on && rd == ring_wr()) stage(next | busy);  // (stage() minds a newer select)
        // (more cycles waiting: only the newest one's answer matters, and catching
        // up sooner is what the host is waiting on)
#else
        if (ours && inp_on) stage(next | busy);
#endif
        if (timing) prof(3, &pc);               // 3: the answer worked out and staged
        // ---- the host has its answer: the rest is upkeep and measuring
        st.cycles++;
        if (inp_on && BUS_MRD(w) && BUS_N(w) == port && !was_busy && meant != 0xFFFFFFFF)
            check_inp(w, meant, i);
        if (inp_on && BUS_MRD(w) && BUS_N(w) == port + 1 && blit_just_started) check_status(w, meant, i);
        if (ours) blit_just_started = starts;
        drain_applied++;
        svc_words++;
        if (ours) {
            applied_gen++;
            // /INT and /FLAG follow IRQ_ENABLE, IRQ_STATUS, FLAG_SRC and BUSY
            if (BUS_N(w) == port && !BUS_MRD(w) && (starts || a == 0x09 || a == 0x0A || a == 0x0D || a == 0x08))
                pins_dirty = true;
            prev2_kind = prev_kind;
            prev_kind = BUS_N(w) == port ? (BUS_MRD(w) ? 2 : 1) : (BUS_MRD(w) ? 3 : 0);
            st.ours++;
            drain_ours = true;
            if (meters_on) lat_note(stamp_of(i));
        }
        if (timing) {
            prof(4, &pc);                       // 4: the checker and the meters
            st.prof_n++;
        }
        timing = false;
        if (starts) {                                   // its first step: a small one is done here
            st.blits++;
            st.blit_bytes += (uint64_t)v->blt.w * v->blt.h;
            blit_since = time_us_32();
            blit_step(v, true);
        }
        mon[mon_head % MON_N] = w;
        mon_head++;
        trace2(TR_WORD | (w & 0x1007FF), ring_t[i]);
    }
    return false;
}

// A word can be on its way from the PIO's FIFO to the ring (the DMA): wait
// for it here rather than for another interrupt
static inline bool __not_in_flash_func(word_coming)(void) {
    return !pio_sm_is_rx_fifo_empty(PIO_MON, SM) || ring_wr() != rd;
}

static void __not_in_flash_func(note_held)(bool held, uint32_t now) {
    if (held) {
        if (!hold_since) hold_since = now | 1;
        lat_held = true;                        // the next cycle applied waited behind a blit
    } else if (hold_since) {                    // how long cycles waited behind a blit
        uint32_t waited = time_us_32() - hold_since;
        if (waited > st.hold_max_us) st.hold_max_us = waited;
        hold_since = 0;
    }
}

static inline void __not_in_flash_func(pins)(vdp_t *v) {
    gpio_put(PIN_INT, host_on && vdp_irq(v));
    gpio_put(PIN_FLAG, host_on && vdp_flag(v));
}

// The raster up to the line core 1 rang for: line events (IRQ latches, the
// commit at 480). Interrupts off: the cycles that were waiting were answered
// from the state staged before, so they are applied first (drain), then the
// raster; the other way round, an INP that crossed a line start would be
// applied to a state it never saw.
static void __not_in_flash_func(raster)(vdp_t *v, uint32_t now) {
    uint32_t target = tick_line;
    if (target != seen_line) {                  // how long this line's doorbell waited
        seen_line = target;
        uint32_t lag = now - tick_us;
        if (lag < 0x80000000u && lag > st.tick_lag_max) st.tick_lag_max = lag;
    }
    uint32_t jump = (target + VDP_FRAME_LINES - vdp_line(v)) % VDP_FRAME_LINES;
    if (jump > 8) {                             // a stall: over a frame, and a commit is lost
        st.line_jumps++;                        // (video.c puts the frame count right)
        if (jump > st.line_jump_max) st.line_jump_max = jump;
    }
    // a line at a time with interrupts off (the IRQ latches against a bus write
    // clearing them); the bus interrupt can come in between lines
    for (;;) {
        uint32_t save = save_and_disable_interrupts();
        uint32_t lc = m33_hw->dwt_cyccnt;
        // (the line now, not `target`: the bus interrupt's catch_up can come
        // in between two lines and take the raster past it, and this loop
        // would then go round the whole frame to get back to it)
        bool more = vdp_line(v) != tick_line;
        if (more) vdp_advance(v, VDP_LINE_DOTS - v->dot % VDP_LINE_DOTS);
        lc = m33_hw->dwt_cyccnt - lc;
        restore_interrupts(save);
        if (vdp_line(v) == VDP_VBLANK_LINE) {
            if (lc > st.raster_lock_max) st.raster_lock_max = lc;
        } else if (lc > st.raster_lock_line) st.raster_lock_line = lc;
        if (!more) break;
    }
}

// The slow side: the host's power and /CLEAR (debounced), the blit rescue.
// Run with interrupts on from the doorbell (the PIO interrupt can come in
// between); what changes the card or the PIO is done with them off.
static void __not_in_flash_func(slow_side)(vdp_t *v, uint32_t now) {
    bool pwr = debounce(&pwr_pin, gpio_get(PIN_HOSTPWR), now, &st.pwr_blips);
    hostclk_power(pwr);                         // CLKOUT only into a powered host
    bool on = pwr && port != 0;
    bool low = on && !debounce(&clear_pin, gpio_get(PIN_CLEAR), now, &st.clear_blips);
    bool answer = on && drive && !lent;
    if (on != host_on || answer != inp_on || (on && low != clear_was_low) || (lent && !pwr)) {
        uint32_t save = save_and_disable_interrupts();
        if (on != host_on) {
            if (host_on) st.host_offs++;
            host_on = on;
            pio_sm_set_enabled(PIO_MON, SM, on);
            clear_was_low = false;
        }
        if (answer != inp_on) inp_run(answer);
        if (on) {
            if (low && !clear_was_low) {        // the host went into reset (§5)
                vdp_reset(v);
#if VDP_SEL_DMA
                vdp_table_all(v, sel_tab);
#endif
                st.clears++;
            }
            clear_was_low = low;
        }
        if (lent && !pwr) dmaload_halt();       // never drive an unpowered host
        if (inp_on) stage(bus_stage(v));
        pins(v);
        restore_interrupts(save);
    }
    if (v->busy && rescue_irq >= 0 && time_us_32() - blit_task_at > BLIT_RESCUE_US)
        irq_set_pending((uint)rescue_irq);      // the main loop is held: step it from there
}

static inline void __not_in_flash_func(svc_begin)(uint8_t path) {
#if VDP_SERVICE_PIN >= 0
    gpio_put(VDP_SERVICE_PIN, 1);
#endif
    svc_c0 = m33_hw->dwt_cyccnt;
    prof_on = prof_enabled;
    if (meters_on) svc_t = stamp_now();
    svc_path = path;
    svc_kind = path;
    svc_words = 0;
}

static inline void __not_in_flash_func(svc_end)(void) {
    uint32_t c = m33_hw->dwt_cyccnt - svc_c0;
    if (c > st.service_max) {
        st.service_max = c;
        st.service_max_kind = svc_kind;
        st.service_max_words = svc_words;
    }
    svc_path = PATH_OTHER;
#if VDP_SERVICE_PIN >= 0
    gpio_put(VDP_SERVICE_PIN, 0);
#endif
}

// Everything at once, interrupts off (the callers: a blit's end in the main
// loop, lending the data pins, the release setting): the ring, the raster,
// the slow side, the ring again.
static void __not_in_flash_func(service)(void) {
    vdp_t *v = card;
    uint8_t at0 = core0_at;
    core0_at = CORE0_SERVICE;
    trace(TR_SVC_IN);
    svc_begin(PATH_OTHER);
    uint32_t now = time_us_32();
    bool held = drain(v);
    raster(v, now);
    slow_side(v, now);
    svc_path = PATH_TRAIL;
    for (int n = 0; n < 64 && !held && word_coming(); n++) held = drain(v);
    note_held(held, now);
    if (inp_on) stage(bus_stage(v));
    pins(v);
    svc_end();
    trace(TR_SVC_OUT);
    core0_at = at0;
}

// The bus (PIO1's IRQ 0, the highest priority): the cycles that have landed,
// each applied and its answer staged at once, and nothing else (Q-28 fix 1);
// the raster and the slow side are the doorbell's, below it.
static void __not_in_flash_func(on_pio)(void) {
    fp_c0 = m33_hw->dwt_cyccnt;
    uint8_t at0 = core0_at;
    core0_at = CORE0_BUS;
    pio_interrupt_clear(PIO_MON, 0);
    // BUSY before anything else: the next word to apply writes BLT_OP and
    // starts a blit, and the host may read STATUS 9.4 host clocks after its
    // TPB (1.27 us at 7.4 MHz, Q-28); the drain repeats this, harmlessly
    {
        uint32_t w0 = ring[rd];
        if (rd != ring_wr() && inp_on && BUS_N(w0) == port && !BUS_MRD(w0) && card->sel == 0x6F && !card->busy &&
            BUS_D(w0) <= 2)
            PIO_INP->rxf_putget[SM_INP][(port + 1) & 3] = (uint8_t)(staged >> 8) | BUS_ST_BUSY;
    }
    read_ahead(card, ring_wr());                // then a stream's next byte (Q-28, T3/T4)
    fp_on = prof_enabled;
    fp_hit = false;
    trace(TR_PIO_IN);
    vdp_t *v = card;
    svc_begin(PATH_PIO);
    if (fp_on) fp_c[0] = m33_hw->dwt_cyccnt;
    uint32_t n0 = st.prof_n;
    bool held = drain(v);
    svc_path = PATH_TRAIL;
    // (bounded: a word on its way takes a few cycles, and the host can't
    // keep the ring busy for long; the next word raises the interrupt anyway)
    for (int n = 0; n < 64 && !held && word_coming(); n++) held = drain(v);
    if (held) note_held(true, time_us_32());
    if (pins_dirty) {                           // only a data OUT changes /INT or /FLAG here
        pins_dirty = false;
        pins(v);
    }
    // one that landed meanwhile: now, not after leaving and coming back (~0.5 us)
    for (int n = 0; n < 64 && !held && word_coming(); n++) held = drain(v);
    if (st.prof_n != n0) {                      // 5: the whole handler, entry to here
        uint32_t d = m33_hw->dwt_cyccnt - svc_c0;
        st.prof_sum[5] += d;
        if (d > st.prof_max[5]) st.prof_max[5] = d;
    }
    svc_end();
    trace(TR_PIO_OUT);
    core0_at = at0;
    if (fp_on && fp_hit) {
        fp_c[3] = m33_hw->dwt_cyccnt;
        uint32_t prev = fp_c0;
        for (int k = 0; k < 4; k++) {
            uint32_t d = fp_c[k] - prev;
            prev = fp_c[k];
            st.fp_sum[k] += d;
            if (d > st.fp_max[k]) st.fp_max[k] = d;
        }
        st.fp_n++;
    }
}

// A line (core 1's doorbell, below the bus): with interrupts off the ring and
// the raster, restaged; then the slow side with them on.
static inline void __not_in_flash_func(bell_prof)(int k, uint32_t *at) {
    uint32_t c = m33_hw->dwt_cyccnt, d = c - *at;
    st.bell_sum[k] += d;
    if (d > st.bell_max[k]) st.bell_max[k] = d;
    *at = c;
}

// A line's work: the raster, STATUS restaged, the select table, the pins.
// From the doorbell, or from the bus interrupt when the doorbell has been
// held off two lines or more (catch_up).
static void __not_in_flash_func(line_work)(vdp_t *v, uint32_t now, bool p, uint32_t *pcp) {
    uint32_t pc = *pcp;
    // No drain here (Q-28: holding the bus interrupt off for one was the
    // longest wait an INP had): the bus interrupt is above this one, so the
    // cycles that came before this line have been applied already, and those
    // that come now are applied as they come. Only a line start's own updates
    // run with interrupts off (raster), and STATUS restaged after them.
    raster(v, now);
    if (p) bell_prof(1, &pc);
    if (inp_on) {
        // a line start changes STATUS, and the data port's answer only if a
        // raster register is selected
        if (vdp_raster_reg(v->sel)) {
            uint32_t save = save_and_disable_interrupts();
            stage(bus_stage(v));
            restore_interrupts(save);
        } else {
            // STATUS alone: worked out with interrupts on, written with them off
            // only if no cycle was applied meanwhile (Q-28: the whole restage
            // locked, ~200 cycles a line, made INPs late at 5.04 MHz, where a
            // line is 160 host clocks and busworst keeps step with it)
            for (int n = 0; n < 8; n++) {
                uint32_t g = applied_gen;
                uint8_t sv = vdp_read_status(v);
                uint32_t save = save_and_disable_interrupts();
                bool same = g == applied_gen;
                if (same) {
                    PIO_INP->rxf_putget[SM_INP][(port + 1) & 3] = sv;
                    staged = (staged & 0xFF) | (uint32_t)sv << 8;
                    TRACE_ST(sv, 3);
                }
                restore_interrupts(save);
                if (same) break;
            }
        }
    }
    if (p) bell_prof(2, &pc);
    trace(TR_BELL_UNLOCK);
#if VDP_SEL_DMA
    for (uint32_t g = applied_gen - 1; g != applied_gen;) {     // again if a cycle came in meanwhile
        g = applied_gen;
        vdp_table_raster(v, sel_tab);
    }
#endif
    pins(v);
    *pcp = pc;
}

// The doorbell held off by a long run of the bus's own work (Q-28: out2 at
// 6.46 MHz kept core 0 in the bus interrupt up to 11 ms, 4,358 words: the
// raster, the IRQ latches and the frame's commit waited): its line work
// here, between the words, once two lines behind.
static void __not_in_flash_func(catch_up)(vdp_t *v) {
    uint32_t behind = (tick_line + VDP_FRAME_LINES - vdp_line(v)) % VDP_FRAME_LINES;
    if (behind < 2 || behind > VDP_FRAME_LINES / 2) return;
    uint32_t pc = 0;
    st.catch_ups++;
    line_work(v, time_us_32(), false, &pc);
}

static void __not_in_flash_func(on_bell)(void) {
    multicore_doorbell_clear_current_core((uint)doorbell);
    uint8_t at0 = core0_at;
    core0_at = CORE0_BELL;
    vdp_t *v = card;
    trace(TR_BELL_IN);
    const bool p = prof_enabled;
    uint32_t pc = m33_hw->dwt_cyccnt;
    uint32_t now = time_us_32();
    if (p) bell_prof(0, &pc);
    line_work(v, now, p, &pc);
    if (p) bell_prof(3, &pc);
    slow_side(v, now);
    trace(TR_BELL_OUT);
    core0_at = at0;
    if (p) {
        bell_prof(4, &pc);
        st.bell_n++;
    }
}

void __not_in_flash_func(bus_tick)(uint32_t line) {
    tick_us = time_us_32();
    tick_line = line;
    multicore_doorbell_set_other_core((uint)doorbell);
}

// ---- setup and the slow side ----

#if VDP_SEL_DMA
// bus_sel (PIO1) and its two channels: the select's entry pushed as an
// address, channel a writes it into channel b's read address and triggers
// it, b copies the byte into bus_inp's data-port register (an 8-bit write:
// the bus replicates it in all four byte lanes; bus_inp drives bits 0-7).
static void sel_init(vdp_t *v, uint8_t p) {
    vdp_table_all(v, sel_tab);
    if (p == 0) return;
    uint sm = (uint)pio_claim_unused_sm(PIO_MON, true);
    uint off = (uint)pio_add_program(PIO_MON, &bus_sel_program);
    const uint8_t k = (uint8_t)(p + 1);
    const uint8_t at[3] = {bus_sel_offset_j0, bus_sel_offset_j1, bus_sel_offset_j2};
    for (int b = 0; b < 3; b++)
        PIO_MON->instr_mem[off + at[b]] = (uint16_t)((k >> b & 1) ? pio_encode_jmp_not_y(off) : pio_encode_jmp_y_dec(off));
    pio_sm_config c = bus_sel_program_get_default_config(off);
    sm_config_set_in_pin_base(&c, PIN_DIN_BASE);
    sm_config_set_in_shift(&c, false, false, 32);           // left: the address, then the byte
    sm_config_set_out_shift(&c, true, false, 32);
    sm_config_set_clkdiv_int_frac(&c, 1, 0);
    pio_sm_init(PIO_MON, sm, off, &c);
    pio_sm_put(PIO_MON, sm, (uint32_t)(uintptr_t)sel_tab >> 8);
    pio_sm_exec(PIO_MON, sm, pio_encode_pull(false, true));
    pio_sm_exec(PIO_MON, sm, pio_encode_mov(pio_x, pio_osr));
    int cb = dma_claim_unused_channel(true), ca = dma_claim_unused_channel(true);
    dma_channel_config b = dma_channel_get_default_config((uint)cb);
    channel_config_set_transfer_data_size(&b, DMA_SIZE_8);
    channel_config_set_read_increment(&b, false);
    channel_config_set_write_increment(&b, false);
    dma_channel_configure((uint)cb, &b, &PIO_INP->rxf_putget[SM_INP][p & 3], sel_tab, 1, false);
    dma_channel_config a = dma_channel_get_default_config((uint)ca);
    channel_config_set_transfer_data_size(&a, DMA_SIZE_32);
    channel_config_set_read_increment(&a, false);
    channel_config_set_write_increment(&a, false);
    channel_config_set_dreq(&a, pio_get_dreq(PIO_MON, sm, false));
    dma_channel_configure((uint)ca, &a, &dma_hw->ch[cb].al3_read_addr_trig, &PIO_MON->rxf[sm],
                          dma_encode_endless_transfer_count(), true);
    dma_hw->ch[cb].read_addr = 0;                    // parked (sel_newer)
    sel_cb = cb;
    pio_sm_set_enabled(PIO_MON, sm, true);
}
#endif

static uint8_t read_switch(void) {
    uint32_t bits = 0;
    for (int i = 0; i < 3; i++) bits |= (uint32_t)gpio_get(PIN_PSEL_BASE + i) << i;
    return bus_port_from_switch(bits);
}

void bus_init(vdp_t *v) {
    card = v;
    for (int i = 0; i < 3; i++) {
        gpio_init(PIN_PSEL_BASE + i);
        gpio_pull_up(PIN_PSEL_BASE + i);
    }
    // inputs from the 74LVC245s, which always drive them
    static const uint8_t in[] = {PIN_N0, PIN_N1, PIN_N2, PIN_MRD, PIN_TPB, PIN_CLEAR};
    for (int i = 0; i < 8; i++) { gpio_init(PIN_DIN_BASE + i); gpio_disable_pulls(PIN_DIN_BASE + i); }
    for (unsigned i = 0; i < sizeof in; i++) { gpio_init(in[i]); gpio_disable_pulls(in[i]); }
#if VDP_SERVICE_PIN >= 0
    gpio_init(VDP_SERVICE_PIN);
    gpio_set_dir(VDP_SERVICE_PIN, GPIO_OUT);
#endif
    // blits in steps (blit_step, bus_blit_task); -DVDP_BLIT_ASYNC=0 runs each to the
    // end when BLT_OP is written, as the host tests do (a diagnostic build)
    card->blit_async = VDP_BLIT_ASYNC;
    gpio_init(PIN_HOSTPWR);
    gpio_pull_down(PIN_HOSTPWR);                // no bus card (the breakout build): host off
    inp_init();
    mon_init();
    busy_wait_us(1);                            // the pulls settle
    pwr_pin.level = pwr_pin.raw = gpio_get(PIN_HOSTPWR);
    clear_pin.level = clear_pin.raw = gpio_get(PIN_CLEAR);
    port = read_switch();
    v->port = port;
    patch_table(port);
#if VDP_SEL_DMA
    sel_init(v, port);
#endif

    doorbell = multicore_doorbell_claim_unused(0x3, true);
    irq_set_exclusive_handler(multicore_doorbell_irq_num((uint)doorbell), on_bell);
    // below the bus, above USB and the timers (PICO_DEFAULT_IRQ_PRIORITY): the PIO
    // interrupt comes in during a line's slow side (Q-28 fix 1)
    irq_set_priority(multicore_doorbell_irq_num((uint)doorbell), 0x40);
    irq_set_enabled(multicore_doorbell_irq_num((uint)doorbell), true);
    pio_set_irq0_source_enabled(PIO_MON, pis_interrupt0, true);
    irq_set_exclusive_handler(PIO1_IRQ_0, on_pio);
    irq_set_priority(PIO1_IRQ_0, PICO_HIGHEST_IRQ_PRIORITY);
    irq_set_enabled(PIO1_IRQ_0, true);

    rescue_irq = user_irq_claim_unused(true);
    irq_set_exclusive_handler((uint)rescue_irq, on_rescue);
    irq_set_priority((uint)rescue_irq, PICO_LOWEST_IRQ_PRIORITY);
    irq_set_enabled((uint)rescue_irq, true);
}

// A blit the main loop finished (interrupts off): BUSY off and /INT at once.
// The cycles that waited behind it are the bus interrupt's, raised now, and
// the raster the doorbell's: service() here held interrupts off for all of
// it, up to 44 us with nothing held (Q-28: a T4 burst of 16 INPs at 6.46 MHz
// answered stale, 2026-12-28)
static void __not_in_flash_func(blit_done)(vdp_t *v) {
    if (inp_on && rd == ring_wr()) stage(bus_stage(v));
    pins(v);
    note_held(false, time_us_32());
    irq_set_pending(PIO1_IRQ_0);
}

bool __not_in_flash_func(bus_blit_task)(void) {
    uint32_t t0 = time_us_32();
    blit_task_at = t0;
    if (!card->busy) return false;
    while (card->busy) {
        // interrupts get in between the steps; a reset there ends the blit
        uint32_t save = save_and_disable_interrupts();
        uint8_t at0 = core0_at;
        core0_at = CORE0_BLIT;
        trace(TR_STEP_IN);
        if (card->busy && !blit_step(card, false)) blit_done(card);   // done: BUSY off, the held cycles next
        trace(TR_STEP_OUT);
        core0_at = at0;
        restore_interrupts(save);
        uint32_t t = time_us_32();
        blit_task_at = t;
        if (t - t0 >= BLIT_TASK_US) break;
    }
    return card->busy;
}

static void __not_in_flash_func(on_rescue)(void) {
    uint8_t at0 = core0_at;
    core0_at = CORE0_RESCUE;
    st.blit_rescues++;
    bus_blit_task();
    core0_at = at0;
}

void bus_task(void) {
    static uint32_t last_us;
    uint32_t now = time_us_32();
    if (now - last_us < 100000) return;
    last_us = now;
    // the TPB filter: the faster of the clock the card makes and the one measured
    uint32_t fhz = hostclk_hz() > hostclk_last_hz() ? hostclk_hz() : hostclk_last_hz();
    patch_tpb_filter(fhz);
    uint32_t hz = hostclk_last_hz();            // the wrong-INP check's window: 8 host clocks
    if (hz < 100000) hz = 1789773;
    mcyc_ticks = (uint32_t)(8ull * clock_get_hz(clk_sys) / STAMP_DIV / hz +
                            (uint64_t)STAMP_LAG_NS * clock_get_hz(clk_sys) / (STAMP_DIV * 1000000000ull));
    uint8_t p = read_switch();
    if (p == port) return;
    uint32_t save = save_and_disable_interrupts();
    port = p;
    card->port = p;
    patch_table(p);
    staged = 0xFFFFFFFF;                        // the answers move to the new port's registers
    if (inp_on) stage(bus_stage(card));
    restore_interrupts(save);
}

void bus_stats(bus_stats_t *s) {
    *s = st;
    s->lat_max_ns = lat_max_t ? lat_ns(lat_max_t) : 0;
    s->port = port;
    s->host_on = host_on;
    s->answering = inp_on;
    st.ring_max = 0;
    st.service_max = st.tick_lag_max = st.hold_max_us = st.blit_max_us = st.blit_step_max = 0;
    lat_max_t = 0;
}

bool bus_monitor_next(uint32_t *w, uint32_t *lost) {
    uint32_t h = mon_head;
    *lost = 0;
    if (h - mon_tail > MON_N) {
        *lost = h - mon_tail - MON_N;
        mon_tail = h - MON_N;
    }
    if (mon_tail == h) return false;
    *w = mon[mon_tail % MON_N];
    mon_tail++;
    return true;
}

void bus_lend_data_pins(bool lend) {
    uint32_t save = save_and_disable_interrupts();
    lent = lend;
    if (lend) {
        inp_run(false);                     // bus_inp stopped, D0-D7 low, DOE off
    } else {
        for (int i = 0; i < 8; i++) pio_gpio_init(PIO_INP, PIN_DOUT_BASE + i);
        pio_gpio_init(PIO_INP, PIN_DOE);
        inp_run(host_on && drive);
        service();                              // stage the answers now, not a line later
    }
    restore_interrupts(save);
}

void bus_set_release(uint8_t r) {
    uint32_t save = save_and_disable_interrupts();
    release = r;
    bool was = inp_on;
    inp_run(false);
    patch_release();
    inp_run(was);
    if (was) service();
    restore_interrupts(save);
}
uint8_t bus_release(void) { return release; }

void bus_set_filter(bool on) { filter = on; }
bool bus_filter(void) { return filter; }

void bus_trace_dump(void) {
#if VDP_TRACE
    if (!tr_frozen) { printf("trace (Y): not frozen yet (no late BUSY or wrong INP)\n"); return; }
    static const char *const nm[] = {"", "pio in", "pio out", "bell in", "bell unlock", "bell out", "step in", "step out",
                                     "service in", "service out"};
    printf("trace (Y): ns from the marked read's TPB (a late STATUS or a wrong data INP); words: N:D o/i, its TPB\n");
    for (uint32_t k = 0; k < TR_N; k++) {
        uint32_t i = (tr_n + k) % TR_N;
        int32_t ns = (int32_t)(int16_t)(tr[i].t - tr_at) * (int32_t)(STAMP_DIV * 1000) / 252;
        uint32_t wv = tr[i].what;
        if (wv & TR_WORD) {
            int32_t tp = (int32_t)(int16_t)(tr[i].tpb - tr_at) * (int32_t)(STAMP_DIV * 1000) / 252;
            printf("  %7ld  word %u:%02X%s (TPB %ld)%s\n", (long)ns, (unsigned)((wv >> 8) & 7), (unsigned)(wv & 0xFF),
                   (wv >> 20) & 1 ? "i" : "o", (long)tp, wv & 0x80000 ? "  <== this one" : "");
        } else if (wv & TR_ST) printf("  %7ld  STATUS %02X (by %s)\n", (long)ns, (unsigned)(wv & 0xFF),
                                       ((wv >> 8) & 3) == 1 ? "stage" : ((wv >> 8) & 3) == 2 ? "lookahead" : "doorbell");
        else if (wv & TR_DATA) printf("  %7ld  data %02X (by %s)\n", (long)ns, (unsigned)(wv & 0xFF),
                                         ((wv >> 8) & 3) == 1 ? "fast path" : ((wv >> 8) & 3) == 2 ? "stage" : "read-ahead");
        else printf("  %7ld  %s\n", (long)ns, wv < 10 ? nm[wv] : "?");
    }
    tr_frozen = false;
#else
    printf("trace (Y): build with -DVDP_TRACE=1\n");
#endif
}

void bus_set_profile(bool on) { prof_enabled = on; }
void bus_set_meters(bool on) { meters_on = on; }
bool bus_meters(void) { return meters_on; }
bool bus_profile(void) { return prof_enabled; }

void bus_clear_stats(void) {
    uint32_t save = save_and_disable_interrupts();
    st.cycles = st.ours = st.clears = st.ring_max = st.catch_ups = 0;
    st.inp_checked = st.inp_wrong = 0;
    st.ahead_n = st.stream_fast = 0;
    st.raster_lock_max = st.raster_lock_line = 0;
    st.clear_blips = st.pwr_blips = st.host_offs = 0;
    st.blits = 0;
    st.blit_bytes = st.blit_cycles = 0;
    st.blit_steps = st.blit_slow = 0;
    st.service_max = st.tick_lag_max = st.hold_max_us = st.blit_max_us = st.blit_step_max = 0;
    st.lat_n = lat_max_t = 0;
    for (int i = 0; i < 7; i++) st.lat_bin[i] = st.wait_bin[i] = st.work_bin[i] = 0;
    for (int p = 0; p < 4; p++) {
        st.path_n[p] = 0;
        for (int i = 0; i < 7; i++) st.path_bin[p][i] = 0;
    }
    st.prof_n = 0;
    for (int k = 0; k < 6; k++) st.prof_sum[k] = st.prof_max[k] = 0;
    st.status_wrong = 0;
    st.mid_service = st.wrong_first = st.wrong_after_ours = st.wrong_late = st.wrong_never = 0;
    for (int k = 0; k < 6; k++) st.wrong_after[k] = 0;
    st.bell_n = st.fp_n = 0;
    for (int k = 0; k < 4; k++) st.fp_sum[k] = st.fp_max[k] = 0;
    for (int k = 0; k < 5; k++) st.bell_sum[k] = st.bell_max[k] = 0;
    restore_interrupts(save);
}

void bus_set_drive(bool on) { drive = on; }
bool bus_drive(void) { return drive; }
