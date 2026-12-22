// The card on the 1802 bus: see bus.h.
#include "bus.h"

#include "hardware/dma.h"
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
#include "dmaload.h"
#include "pins.h"

#define PIO_INP pio0
#define PIO_MON pio1
#define SM 0
#define RING_BITS 12                            // 4 KB: 1024 cycles (8 KB cost ~8 KB of padding: its alignment)
#define RING_N (1u << (RING_BITS - 2))
#define MON_N 256
#ifndef VDP_BLIT_ASYNC
#define VDP_BLIT_ASYNC 1
#endif
// bus_inp's re-check of N and /MRD (Q-15). An OUT cycle has N set and /MRD
// still high for its first ~740 ns (CDP1802 data sheet Fig. 4: N valid
// after 0.0, /MRD low only after 1.5), so a short confirm drives U4 at the
// start of every OUT to the card's ports. 1300 ns is past that, and the
// byte is still on the bus long before the INP's /MWR rises at 7.0 (3.9 us).
// PIO0 runs at clk_sys / 12 for it (one delay is at most 31 cycles); the
// console's w key goes back to the first firmware's 80 ns at full speed.
#define CONFIRM_NS_LONG 1300
#define CONFIRM_DIV_LONG 12
#define CONFIRM_NS_SHORT 80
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

static uint32_t ring[RING_N] __attribute__((aligned(1u << RING_BITS)));
static uint32_t rd;
static int dma_ch;
static int doorbell;
static vdp_t *card;
static volatile uint32_t tick_line;
static uint32_t staged = 0xFFFFFFFF;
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
static volatile bool confirm_long = true;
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

// ---- PIO0 bus_inp: the jump table and the confirm delay ----

static void patch_table(uint8_t p) {
    uint8_t t[8];
    bus_table(p, bus_inp_offset_idle, bus_inp_offset_port_data, bus_inp_offset_port_status, t);
    for (int n = 0; n < 8; n++) PIO_INP->instr_mem[n] = pio_encode_jmp(t[n]);
}

static void patch_delay(void) {
    uint32_t div = confirm_long ? CONFIRM_DIV_LONG : 1;
    uint32_t ns = confirm_long ? CONFIRM_NS_LONG : CONFIRM_NS_SHORT;
    pio_sm_set_clkdiv_int_frac(PIO_INP, SM, (uint16_t)div, 0);
    uint32_t cycles = (uint32_t)((uint64_t)clock_get_hz(clk_sys) / div * ns / 1000000000u);
    if (cycles > 31) cycles = 31;
    uint16_t a = bus_inp_program_instructions[bus_inp_offset_port_data_delay] & ~(0x1Fu << 8);
    uint16_t b = bus_inp_program_instructions[bus_inp_offset_port_status_delay] & ~(0x1Fu << 8);
    // jmp targets were relocated by 0 (the program is at offset 0)
    PIO_INP->instr_mem[bus_inp_offset_port_data_delay] = (uint16_t)(a | cycles << 8);
    PIO_INP->instr_mem[bus_inp_offset_port_status_delay] = (uint16_t)(b | cycles << 8);
}

// How bus_inp lets go of D0-D7 (Q-15): DOE off, then DOUT to 0. U4's /OE
// rises through R19 (2.2 kΩ) after U5 lets go, so with DOUT zeroed at once
// U4 can put 00 on the bus for tens of ns while the host may still be
// storing the byte. HOLD zeroes DOUT 31 PIO cycles (123 ns) after DOE;
// KEEP leaves the byte there (zeroed when the host goes off, inp_run).
static void patch_release(void) {
    uint16_t d = bus_inp_program_instructions[bus_inp_offset_done] & ~(0x1Fu << 8);
    PIO_INP->instr_mem[bus_inp_offset_done] =
        (uint16_t)(d | (release == BUS_RELEASE_AT_ONCE ? 0u : 31u << 8));
    PIO_INP->instr_mem[bus_inp_offset_unset] = release == BUS_RELEASE_KEEP
        ? (uint16_t)pio_encode_nop() : bus_inp_program_instructions[bus_inp_offset_unset];
}

// D0-D7 low and DOE off, from the CPU (bus_inp stopped or not)
static void data_pins_quiet(void) {
    uint64_t mask = 0xFFull << PIN_DOUT_BASE | 1ull << PIN_DOE;
    pio_sm_set_pins_with_mask64(PIO_INP, SM, 0, mask);
}

static void inp_run(bool on) {
    inp_on = on;
    pio_sm_set_enabled(PIO_INP, SM, false);
    data_pins_quiet();
    pio_sm_clear_fifos(PIO_INP, SM);
    pio_sm_restart(PIO_INP, SM);
    pio_sm_exec(PIO_INP, SM, pio_encode_jmp(bus_inp_offset_idle));
    staged = 0xFFFFFFFF;
    if (on) pio_sm_set_enabled(PIO_INP, SM, true);
}

static void inp_init(void) {
    pio_set_gpio_base(PIO_INP, 16);
    pio_claim_sm_mask(PIO_INP, 1u << SM);
    hard_assert(pio_add_program_at_offset(PIO_INP, &bus_inp_program, 0) == 0);
    pio_sm_config c = bus_inp_program_get_default_config(0);
    sm_config_set_in_pin_base(&c, PIN_N0);
    sm_config_set_in_shift(&c, false, false, 32);           // N into ISR's low bits
    sm_config_set_out_pins(&c, PIN_DOUT_BASE, 8);
    sm_config_set_out_shift(&c, true, false, 32);
    sm_config_set_set_pins(&c, PIN_DOE, 1);
    sm_config_set_jmp_pin(&c, PIN_MRD);
    pio_sm_init(PIO_INP, SM, 0, &c);
    data_pins_quiet();
    patch_delay();
    pio_sm_set_pindirs_with_mask64(PIO_INP, SM, 0xFFull << PIN_DOUT_BASE | 1ull << PIN_DOE,
                                   0xFFull << PIN_DOUT_BASE | 1ull << PIN_DOE);
    for (int i = 0; i < 8; i++) pio_gpio_init(PIO_INP, PIN_DOUT_BASE + i);
    pio_gpio_init(PIO_INP, PIN_DOE);
    patch_release();
    patch_table(0);
}

// ---- PIO1 bus_mon and its DMA ring ----

static void mon_init(void) {
    pio_set_gpio_base(PIO_MON, 16);
    pio_claim_sm_mask(PIO_MON, 1u << SM);
    uint off = (uint)pio_add_program(PIO_MON, &bus_mon_program);
    pio_sm_config c = bus_mon_program_get_default_config(off);
    sm_config_set_in_pin_base(&c, PIN_DIN_BASE);
    sm_config_set_in_shift(&c, false, true, 32);
    sm_config_set_jmp_pin(&c, PIN_TPB);
    sm_config_set_fifo_join(&c, PIO_FIFO_JOIN_RX);
    pio_sm_init(PIO_MON, SM, off, &c);
    dma_ch = dma_claim_unused_channel(true);
    dma_channel_config d = dma_channel_get_default_config((uint)dma_ch);
    channel_config_set_transfer_data_size(&d, DMA_SIZE_32);
    channel_config_set_read_increment(&d, false);
    channel_config_set_write_increment(&d, true);
    channel_config_set_ring(&d, true, RING_BITS);
    channel_config_set_dreq(&d, pio_get_dreq(PIO_MON, SM, false));
    dma_channel_configure((uint)dma_ch, &d, ring, &PIO_MON->rxf[SM], dma_encode_endless_transfer_count(), true);
}

// ---- the service: core 0, highest priority, from either interrupt ----

static void stage(uint32_t s) {
    if (s == staged) return;
    if (!pio_sm_is_tx_fifo_empty(PIO_INP, SM)) pio_sm_clear_fifos(PIO_INP, SM);
    pio_sm_put(PIO_INP, SM, s);
    staged = s;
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
        uint32_t us = time_us_32() - blit_since;
        if (us > st.blit_max_us) st.blit_max_us = us;
    }
    return more;
}

// Apply the waiting cycles in order; true if one has to wait behind a blit.
static bool __not_in_flash_func(drain)(vdp_t *v) {
    uint32_t wr = ring_wr();
    uint32_t waiting = (wr - rd) % RING_N;
    if (waiting > st.ring_max) st.ring_max = waiting;
    while (rd != wr) {
        uint32_t w = ring[rd];
        if (v->busy && !bus_event_now(v, w)) return true;
        rd = (rd + 1) % RING_N;
        st.cycles++;
        bool starts = bus_starts_blit(v, w);
        if (starts && inp_on) stage(bus_stage(v) | (uint32_t)BUS_ST_BUSY << 8);
        if (inp_on && BUS_MRD(w) && BUS_N(w) == port && !v->busy) {
            uint8_t want = vdp_peek_data(v);
            st.inp_checked++;
            if (BUS_D(w) != want) {
                st.inp_wrong++;
                st.wrong_got = BUS_D(w);
                st.wrong_want = want;
                st.wrong_staged = (uint8_t)staged;
            }
        }
        if (bus_event(v, w)) st.ours++;
        if (starts) {                                   // its first step: a small one is done here
            st.blits++;
            st.blit_bytes += (uint64_t)v->blt.w * v->blt.h;
            blit_since = time_us_32();
            blit_step(v, true);
        }
        mon[mon_head % MON_N] = w;
        mon_head++;
    }
    return false;
}

static void __not_in_flash_func(service)(void) {
    vdp_t *v = card;
#if VDP_SERVICE_PIN >= 0
    gpio_put(VDP_SERVICE_PIN, 1);
#endif
    uint32_t c0 = m33_hw->dwt_cyccnt;
    uint32_t now = time_us_32();
    // The cycles that are waiting were answered from the state staged
    // before this call, so they go first; then the raster: line events (IRQ
    // latches, the commit at 480). The other way round, an INP that crossed
    // a line start in here was applied to a state it never saw.
    bool held = drain(v);
    uint32_t target = tick_line;
    if (target != seen_line) {                  // how long this line's doorbell waited
        seen_line = target;
        uint32_t lag = now - tick_us;
        if (lag < 0x80000000u && lag > st.tick_lag_max) st.tick_lag_max = lag;
    }
    while (vdp_line(v) != target) vdp_advance(v, VDP_LINE_DOTS - v->dot % VDP_LINE_DOTS);

    bool pwr = debounce(&pwr_pin, gpio_get(PIN_HOSTPWR), now, &st.pwr_blips);
    bool on = pwr && port != 0;
    if (on != host_on) {
        if (host_on) st.host_offs++;
        host_on = on;
        pio_sm_set_enabled(PIO_MON, SM, on);
        clear_was_low = false;
    }
    bool answer = on && drive && !lent;
    if (answer != inp_on) inp_run(answer);
    if (on) {
        bool low = !debounce(&clear_pin, gpio_get(PIN_CLEAR), now, &st.clear_blips);
        if (low && !clear_was_low) {            // the host went into reset (§5)
            vdp_reset(v);
            st.clears++;
        }
        clear_was_low = low;
    }

    if (lent && !pwr) dmaload_halt();    // never drive an unpowered host

    // drain the ring again (cycles behind a blit wait there: bus_blit_task);
    // a word can be on its way from the PIO's FIFO, so look again for a
    // moment before leaving (or it would wait a whole line)
    for (int tries = 0; tries < 4 && !held;) {
        held = drain(v);
        if (!held && pio_sm_is_rx_fifo_empty(PIO_MON, SM) && ring_wr() == rd) {
            busy_wait_at_least_cycles(16);
            tries++;
        }
    }
    if (v->busy && rescue_irq >= 0 && time_us_32() - blit_task_at > BLIT_RESCUE_US)
        irq_set_pending((uint)rescue_irq);      // the main loop is held: step it from there
    if (held) {
        if (!hold_since) hold_since = now | 1;
    } else if (hold_since) {                    // how long cycles waited behind a blit
        uint32_t waited = time_us_32() - hold_since;
        if (waited > st.hold_max_us) st.hold_max_us = waited;
        hold_since = 0;
    }

    if (inp_on) stage(bus_stage(v));
    gpio_put(PIN_INT, on && vdp_irq(v));
    gpio_put(PIN_FLAG, on && vdp_flag(v));
#if VDP_SERVICE_PIN >= 0
    gpio_put(VDP_SERVICE_PIN, 0);
#endif
    uint32_t c = m33_hw->dwt_cyccnt - c0;
    if (c > st.service_max) st.service_max = c;
}

static void __not_in_flash_func(on_pio)(void) {
    pio_interrupt_clear(PIO_MON, 0);
    service();
}

static void __not_in_flash_func(on_bell)(void) {
    multicore_doorbell_clear_current_core((uint)doorbell);
    service();
}

void __not_in_flash_func(bus_tick)(uint32_t line) {
    tick_us = time_us_32();
    tick_line = line;
    multicore_doorbell_set_other_core((uint)doorbell);
}

// ---- setup and the slow side ----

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

    doorbell = multicore_doorbell_claim_unused(0x3, true);
    irq_set_exclusive_handler(multicore_doorbell_irq_num((uint)doorbell), on_bell);
    irq_set_priority(multicore_doorbell_irq_num((uint)doorbell), PICO_HIGHEST_IRQ_PRIORITY);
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

bool __not_in_flash_func(bus_blit_task)(void) {
    uint32_t t0 = time_us_32();
    blit_task_at = t0;
    if (!card->busy) return false;
    while (card->busy) {
        // interrupts get in between the steps; a reset there ends the blit
        uint32_t save = save_and_disable_interrupts();
        if (card->busy && !blit_step(card, false)) service();  // done: the held cycles, BUSY off
        restore_interrupts(save);
        uint32_t t = time_us_32();
        blit_task_at = t;
        if (t - t0 >= BLIT_TASK_US) break;
    }
    return card->busy;
}

static void __not_in_flash_func(on_rescue)(void) {
    st.blit_rescues++;
    bus_blit_task();
}

void bus_task(void) {
    static uint32_t last_us;
    uint32_t now = time_us_32();
    if (now - last_us < 100000) return;
    last_us = now;
    uint8_t p = read_switch();
    if (p == port) return;
    uint32_t save = save_and_disable_interrupts();
    port = p;
    card->port = p;
    patch_table(p);
    restore_interrupts(save);
}

void bus_stats(bus_stats_t *s) {
    *s = st;
    s->port = port;
    s->host_on = host_on;
    s->answering = inp_on;
    st.ring_max = 0;
    st.service_max = st.tick_lag_max = st.hold_max_us = st.blit_max_us = st.blit_step_max = 0;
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

void bus_set_confirm_long(bool on) {
    uint32_t save = save_and_disable_interrupts();
    confirm_long = on;
    bool was = inp_on;
    inp_run(false);
    patch_delay();
    inp_run(was);
    if (was) service();
    restore_interrupts(save);
}
bool bus_confirm_long(void) { return confirm_long; }
void bus_set_filter(bool on) { filter = on; }
bool bus_filter(void) { return filter; }

void bus_clear_stats(void) {
    uint32_t save = save_and_disable_interrupts();
    st.cycles = st.ours = st.clears = st.ring_max = 0;
    st.inp_checked = st.inp_wrong = 0;
    st.clear_blips = st.pwr_blips = st.host_offs = 0;
    st.blits = 0;
    st.blit_bytes = st.blit_cycles = 0;
    st.blit_steps = st.blit_slow = 0;
    st.service_max = st.tick_lag_max = st.hold_max_us = st.blit_max_us = st.blit_step_max = 0;
    restore_interrupts(save);
}

void bus_set_drive(bool on) { drive = on; }
bool bus_drive(void) { return drive; }
