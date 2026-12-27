// The DMA loader: see dmaload.h and bus.pio (bus_dmaload).
#include "dmaload.h"

#include <stdio.h>
#include <string.h>

#include "pico/platform/sections.h"
#include "hardware/clocks.h"
#include "hardware/dma.h"
#include "hardware/gpio.h"
#include "hardware/pio.h"
#include "hardware/timer.h"

#include "bus.h"
#include "bus.pio.h"
#include "hostclk.h"
#include "pins.h"

#define PIO_DL pio2
#define SM 0

// The 64 KB image sent to the host's RAM, in PSRAM (main.c): SRAM is full,
// and a byte every few us is nothing for it. The DMA reads it through the
// XIP cache, as the CPU writes it, so the two agree.
static uint8_t __uninitialized_psram("dmaload") image[65536];
static uint off;
static int ch;
static enum { IDLE, ARMED, LOADING, DONE, ABORTED } state;
static const char *why = "";
static uint32_t armed_at_us, timeout_us, started_us, window;
// Armed with the host in RUN, nothing starts until /CLEAR has been low this
// long: a RUN switch's contacts bounce on the way down, and bus_dmaload took a
// bounce for RUN and loaded into a host still in reset (bench, 2026-12-27).
#define RESET_SETTLE_US 20000
static bool started_sm;
static uint32_t clear_low_since;
static uint32_t init_left;                  // bus_dmaload's report

void dmaload_init(void) {
    pio_set_gpio_base(PIO_DL, 16);
    pio_claim_sm_mask(PIO_DL, 1u << SM);
    off = (uint)pio_add_program(PIO_DL, &bus_dmaload_program);
    // /DMA_IN's 74LVC06A input belongs to PIO2 from now on, held at 0
    pio_sm_set_pins_with_mask64(PIO_DL, SM, 0, 1ull << PIN_LDR_DMA);
    pio_sm_set_pindirs_with_mask64(PIO_DL, SM, 1ull << PIN_LDR_DMA, 1ull << PIN_LDR_DMA);
    pio_gpio_init(PIO_DL, PIN_LDR_DMA);
    ch = dma_claim_unused_channel(true);
    memset(image, 0, sizeof image);
}

bool dmaload_fill(uint8_t b) {
    if (state == ARMED || state == LOADING) return false;
    memset(image, b, sizeof image);
    return true;
}

bool dmaload_write(uint16_t addr, const uint8_t *data, unsigned n) {
    if (state == ARMED || state == LOADING) return false;
    for (unsigned i = 0; i < n; i++) image[(uint16_t)(addr + i)] = data[i];
    return true;
}

void dmaload_halt(void) {
    pio_sm_set_enabled(PIO_DL, SM, false);
    pio_sm_exec(PIO_DL, SM, pio_encode_set(pio_pins, 0));     // DOE off, /DMA_IN released
    pio_sm_exec(PIO_DL, SM, pio_encode_mov(pio_pins, pio_null));  // D low
}

static void stop(void) {
    pio_sm_set_enabled(PIO_DL, SM, false);
    dma_channel_abort((uint)ch);
    uint64_t pins = 0xFFull << PIN_DOUT_BASE | 1ull << PIN_DOE | 1ull << PIN_LDR_DMA;
    pio_sm_set_pins_with_mask64(PIO_DL, SM, 0, pins);   // released, U4 off, D low
    pio_sm_clear_fifos(PIO_DL, SM);
    bus_lend_data_pins(false);
}

bool dmaload_arm(uint16_t host_khz, uint8_t timeout_s) {
    if (state == ARMED || state == LOADING) return false;
    if (host_khz == 0)                      // SPEC §3.4: the card's own figure (§4.7)
        host_khz = (uint16_t)(hostclk_last_hz() ? (hostclk_last_hz() + 500) / 1000 : hostclk_khz());
    bus_lend_data_pins(true);               // SPEC §3.4: no INP answers while armed
    for (int i = 0; i < 8; i++) pio_gpio_init(PIO_DL, PIN_DOUT_BASE + i);
    pio_gpio_init(PIO_DL, PIN_DOE);
    uint64_t pins = 0xFFull << PIN_DOUT_BASE | 1ull << PIN_DOE | 1ull << PIN_LDR_DMA;
    pio_sm_config c = bus_dmaload_program_get_default_config(off);
    sm_config_set_in_pin_base(&c, PIN_DIN_BASE);
    sm_config_set_jmp_pin(&c, PIN_TPB);
    sm_config_set_out_pins(&c, PIN_DOUT_BASE, 8);
    sm_config_set_out_shift(&c, true, false, 32);
    sm_config_set_in_shift(&c, false, true, 32);            // in x, 32 pushes the report
    sm_config_set_set_pins(&c, PIN_DOE, 2);                 // DOE, then /DMA_IN
    pio_sm_init(PIO_DL, SM, off, &c);
    pio_sm_set_pins_with_mask64(PIO_DL, SM, 0, pins);
    pio_sm_set_pindirs_with_mask64(PIO_DL, SM, pins, pins);
    // the window: 1.5 machine cycles (12 host clocks) of 2-instruction loops
    window = (uint32_t)((uint64_t)clock_get_hz(clk_sys) * 12 / ((uint64_t)host_khz * 1000) / 2);
    pio_sm_put(PIO_DL, SM, window);                         // X = window, by exec
    pio_sm_exec(PIO_DL, SM, pio_encode_pull(false, true));
    pio_sm_exec(PIO_DL, SM, pio_encode_mov(pio_x, pio_osr));
    pio_sm_put(PIO_DL, SM, 65534);
    dma_channel_config d = dma_channel_get_default_config((uint)ch);
    channel_config_set_transfer_data_size(&d, DMA_SIZE_8);
    channel_config_set_read_increment(&d, true);
    channel_config_set_write_increment(&d, false);
    channel_config_set_dreq(&d, pio_get_dreq(PIO_DL, SM, true));
    dma_channel_configure((uint)ch, &d, &PIO_DL->txf[SM], image, 65536, true);
    state = ARMED;                          // dmaload_task starts it (go) in RESET
    started_sm = false;
    armed_at_us = clear_low_since = time_us_32();
    timeout_us = (uint32_t)(timeout_s ? timeout_s : 60) * 1000000u;
    return true;
}

static void abort_load(const char *reason) {
    stop();
    state = ABORTED;
    why = reason;
}

void dmaload_cancel(void) {
    if (state == ARMED || state == LOADING) abort_load("cancelled");
}

// bus_dmaload runs once the host has been in RESET RESET_SETTLE_US: its first
// wait (for /CLEAR low) passes at once and the load starts at RUN.
static void go(void) {
    pio_sm_set_enabled(PIO_DL, SM, true);
    started_sm = true;
}

void dmaload_task(void) {
    uint32_t now = time_us_32();
    switch (state) {
    case ARMED:
        if (!started_sm) {
            if (gpio_get(PIN_CLEAR)) clear_low_since = now;      // RUN (or a bounce)
            else if (now - clear_low_since >= RESET_SETTLE_US) go();
            if (!started_sm) {
                if (now - armed_at_us > timeout_us) abort_load("timeout, no RESET/RUN");
                break;
            }
        }
        // bus_dmaload holds the count and a few bytes; it pulls them at RUN,
        // which shows as fewer bytes left to send
        if (!gpio_get(PIN_HOSTPWR) && (busy_wait_us(100), !gpio_get(PIN_HOSTPWR)))
            abort_load("host power off");
        else if (dma_channel_hw_addr((uint)ch)->transfer_count < 65536 - 8) {
            state = LOADING;
            started_us = now;
        } else if (now - armed_at_us > timeout_us) abort_load("timeout, no RESET/RUN");
        break;
    case LOADING:
        if (!gpio_get(PIN_HOSTPWR) && (busy_wait_us(100), !gpio_get(PIN_HOSTPWR)))
            abort_load("host power off during the load");
        else if (!pio_sm_is_rx_fifo_empty(PIO_DL, SM)) {
            init_left = pio_sm_get(PIO_DL, SM);
            stop();
            state = DONE;
        } else if (!gpio_get(PIN_CLEAR) && (busy_wait_us(100), !gpio_get(PIN_CLEAR))) {
            abort_load("host reset during the load");       // not a 100 us blip
        } else if (now - started_us > 2000000) abort_load("DMA cycles stopped (LOAD or WAIT?)");
        break;
    default:
        break;
    }
}

unsigned dmaload_status(char *buf, unsigned size) {
    int n;
    switch (state) {
    case IDLE: n = snprintf(buf, size, "idle"); break;
    case ARMED: n = snprintf(buf, size, started_sm ? "armed" : "armed, waiting for RESET (RUN down)"); break;
    case LOADING: n = snprintf(buf, size, "loading"); break;
    case DONE:
        n = snprintf(buf, size, "done, 65536 bytes; initialization cycle %s TPB",
                     init_left ? "had a" : "had no");
        break;
    default: n = snprintf(buf, size, "aborted: %s", why); break;
    }
    return n < 0 ? 0 : (unsigned)n < size ? (unsigned)n : size - 1;
}
