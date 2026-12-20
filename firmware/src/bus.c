// The card on the 1802 bus: see bus.h.
#include "bus.h"

#include "hardware/dma.h"
#include "hardware/gpio.h"
#include "hardware/irq.h"
#include "hardware/pio.h"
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
#define RING_BITS 13                            // 8 KB: 2048 cycles
#define RING_N (1u << (RING_BITS - 2))
#define MON_N 256
#ifndef VDP_BLIT_ASYNC
#define VDP_BLIT_ASYNC 1
#endif
#define CONFIRM_NS 80                           // bus_inp's re-check of N and /MRD (Q-15)
#define BLIT_SLICE 2048                         // blit bytes per service() while BUSY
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

// ---- PIO0 bus_inp: the jump table and the confirm delay ----

static void patch_table(uint8_t p) {
    uint8_t t[8];
    bus_table(p, bus_inp_offset_idle, bus_inp_offset_port_data, bus_inp_offset_port_status, t);
    for (int n = 0; n < 8; n++) PIO_INP->instr_mem[n] = pio_encode_jmp(t[n]);
}

static void patch_delay(void) {
    uint32_t cycles = (uint32_t)((uint64_t)clock_get_hz(clk_sys) * CONFIRM_NS / 1000000000u);
    if (cycles > 31) cycles = 31;
    uint16_t a = bus_inp_program_instructions[bus_inp_offset_port_data_delay] & ~(0x1Fu << 8);
    uint16_t b = bus_inp_program_instructions[bus_inp_offset_port_status_delay] & ~(0x1Fu << 8);
    // jmp targets were relocated by 0 (the program is at offset 0)
    PIO_INP->instr_mem[bus_inp_offset_port_data_delay] = (uint16_t)(a | cycles << 8);
    PIO_INP->instr_mem[bus_inp_offset_port_status_delay] = (uint16_t)(b | cycles << 8);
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
    pio_sm_set_pindirs_with_mask64(PIO_INP, SM, 0xFFull << PIN_DOUT_BASE | 1ull << PIN_DOE,
                                   0xFFull << PIN_DOUT_BASE | 1ull << PIN_DOE);
    for (int i = 0; i < 8; i++) pio_gpio_init(PIO_INP, PIN_DOUT_BASE + i);
    pio_gpio_init(PIO_INP, PIN_DOE);
    patch_delay();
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
        if (inp_on && bus_starts_blit(v, w)) stage(bus_stage(v) | (uint32_t)BUS_ST_BUSY << 8);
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
        mon[mon_head % MON_N] = w;
        mon_head++;
        if (v->busy) vdp_blit_step(v, BLIT_SLICE);      // BLT_OP: the first slice at once
    }
    return false;
}

static void __not_in_flash_func(service)(void) {
    vdp_t *v = card;
#if VDP_SERVICE_PIN >= 0
    gpio_put(VDP_SERVICE_PIN, 1);
#endif
    // the raster first: line events (IRQ latches, the commit at 480)
    uint32_t target = tick_line;
    while (vdp_line(v) != target) vdp_advance(v, VDP_LINE_DOTS - v->dot % VDP_LINE_DOTS);

    bool on = gpio_get(PIN_HOSTPWR) && port != 0;
    if (on != host_on) {
        host_on = on;
        pio_sm_set_enabled(PIO_MON, SM, on);
        clear_was_low = false;
    }
    bool answer = on && drive && !lent;
    if (answer != inp_on) inp_run(answer);
    if (on) {
        bool low = !gpio_get(PIN_CLEAR);
        if (low && !clear_was_low) {            // the host went into reset (§5)
            vdp_reset(v);
            st.clears++;
        }
        clear_was_low = low;
    }

    if (lent && !gpio_get(PIN_HOSTPWR)) dmaload_halt();    // never drive an unpowered host

    // a blit in steps: a slice now; cycles behind it wait in the ring
    if (v->busy) vdp_blit_step(v, BLIT_SLICE);
    // drain the ring; a word can be on its way from the PIO's FIFO, so look
    // again for a moment before leaving (or it would wait a whole line)
    for (int tries = 0; tries < 4;) {
        if (drain(v)) break;                            // held behind a blit
        if (pio_sm_is_rx_fifo_empty(PIO_MON, SM) && ring_wr() == rd) {
            busy_wait_at_least_cycles(16);
            tries++;
        }
    }

    if (inp_on) stage(bus_stage(v));
    gpio_put(PIN_INT, on && vdp_irq(v));
    gpio_put(PIN_FLAG, on && vdp_flag(v));
#if VDP_SERVICE_PIN >= 0
    gpio_put(VDP_SERVICE_PIN, 0);
#endif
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
    // blits in slices (drain, service); -DVDP_BLIT_ASYNC=0 runs each to the
    // end when BLT_OP is written, as the host tests do (a diagnostic build)
    card->blit_async = VDP_BLIT_ASYNC;
    gpio_init(PIN_HOSTPWR);
    gpio_pull_down(PIN_HOSTPWR);                // no bus card (the breakout build): host off
    inp_init();
    mon_init();
    busy_wait_us(1);                            // the pulls settle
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

void bus_set_drive(bool on) { drive = on; }
bool bus_drive(void) { return drive; }
