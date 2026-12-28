// The host's 1802 clock from the card, and the host's clock measured: see hostclk.h.
#include "hostclk.h"
#include <stdio.h>

#include "hardware/clocks.h"
#include "hardware/gpio.h"
#include "hardware/pio.h"
#include "hardware/pwm.h"
#include "hardware/timer.h"

#include "bus.pio.h"
#include "pins.h"

// The speeds the console steps through, in CLKOUT's 100 kHz units. The Elf
// II runs at 1.7898 MHz (3.579545 / 2); the CDP1802AC is rated to 3.2 MHz
// at 5 V, so above that it's the chip's own limit being found. SPEC §3.2's
// fastest host is 6.4 MHz; 7.0-8.1 MHz (clk_sys / 36, 34, 33, 32, 31) look
// past it (Q-14, Q-28: the design aims at 8 MHz).
static const uint8_t steps[] = {18, 20, 25, 30, 32, 36, 40, 45, 50, 56, 60, 64, 70, 74, 76, 79, 81};
#define NSTEPS (sizeof steps / sizeof steps[0])

static unsigned slice;
static uint32_t div_n;              // clk_sys / div_n is the clock
static uint8_t units = 18;          // what CLKOUT asked for
static bool powered;

static void set_div(uint32_t n) {
    // TOP and the compare level are latched at the end of a period; set in
    // either order, a period caught between the two writes has a high or a
    // low as long as the slower speed's, never shorter than the faster's
    pwm_set_wrap(slice, (uint16_t)(n - 1));
    pwm_set_chan_level(slice, pwm_gpio_to_channel(PIN_HOSTCLK), (uint16_t)(powered ? n / 2 : 0));
    div_n = n;
}

static uint32_t div_for(uint32_t khz) {
    uint32_t sys = clock_get_hz(clk_sys);
    uint32_t n = (sys + khz * 500u) / (khz * 1000u);        // nearest whole divider
    if (n < 2) n = 2;
    if (n > 65536) n = 65536;
    return n;
}

void hostclk_init(void) {
    slice = pwm_gpio_to_slice_num(PIN_HOSTCLK);
    pwm_config c = pwm_get_default_config();
    pwm_config_set_clkdiv_int(&c, 1);
    uint32_t n = div_for(units * 100u);
    pwm_config_set_wrap(&c, (uint16_t)(n - 1));
    pwm_init(slice, &c, false);
    pwm_set_chan_level(slice, pwm_gpio_to_channel(PIN_HOSTCLK), 0);     // low until the host has power
    div_n = n;
    gpio_set_function(PIN_HOSTCLK, GPIO_FUNC_PWM);
    pwm_set_enabled(slice, true);
}

void hostclk_power(bool on) {
    if (on == powered) return;
    powered = on;
    // the level is latched at the period's end: the clock starts and stops
    // on a whole period, and at level 0 the pin stays low
    pwm_set_chan_level(slice, pwm_gpio_to_channel(PIN_HOSTCLK), (uint16_t)(on ? div_n / 2 : 0));
}

void hostclk_set_units(uint8_t u) {
    if (!u) return;                 // §4.7: writes of 0 are ignored
    units = u;
    set_div(div_for(u * 100u));
}

uint8_t hostclk_units(void) { return units; }
uint32_t hostclk_hz(void) { return clock_get_hz(clk_sys) / div_n; }
uint32_t hostclk_khz(void) { return (hostclk_hz() + 500) / 1000; }

void hostclk_step(int dir) {
    uint8_t to = units;
    if (dir > 0) {
        for (unsigned i = 0; i < NSTEPS; i++) if (steps[i] > units) { to = steps[i]; break; }
    } else {
        for (unsigned i = NSTEPS; i-- > 0;) if (steps[i] < units) { to = steps[i]; break; }
    }
    hostclk_set_units(to);
}

// ---- HOSTCLK: TPB counted in PIO1, beside bus_mon ----
// (PIO2 is full: bus_dmaload takes 31 of its 32 instructions.)

#define PIO_TC pio1
static int sm = -1;
static uint32_t last_x, last_us, last_hz;
static int init_rc = 1;
static uint tc_off;

void hostclk_measure_init(void) {
    if (!pio_can_add_program(PIO_TC, &tpb_count_program)) return;   // no room: HOSTCLK reads 0
    sm = pio_claim_unused_sm(PIO_TC, false);
    if (sm < 0) return;
    uint off = (uint)pio_add_program(PIO_TC, &tpb_count_program);
    tc_off = off;
    pio_sm_config c = tpb_count_program_get_default_config(off);
    sm_config_set_in_pin_base(&c, PIN_TPB);
    sm_config_set_jmp_pin(&c, PIN_TPB);
    init_rc = pio_sm_init(PIO_TC, (uint)sm, off, &c);
    pio_sm_exec(PIO_TC, (uint)sm, pio_encode_mov_not(pio_x, pio_null));   // X = 0xFFFFFFFF
    pio_sm_set_enabled(PIO_TC, (uint)sm, true);
    last_x = 0xFFFFFFFF;
    last_us = time_us_32();
}

uint32_t hostclk_measure(void) {
    if (sm < 0) return 0;
    pio_sm_exec(PIO_TC, (uint)sm, pio_encode_mov(pio_isr, pio_x));
    pio_sm_exec(PIO_TC, (uint)sm, pio_encode_push(false, false));
    uint32_t now = time_us_32();
    if (pio_sm_is_rx_fifo_empty(PIO_TC, (uint)sm)) return 0;
    uint32_t x = pio_sm_get(PIO_TC, (uint)sm);
    uint32_t tpbs = last_x - x, dt = now - last_us;           // X counts down
    last_x = x;
    last_us = now;
    if (!dt) return 0;
    uint32_t hz = (uint32_t)((uint64_t)tpbs * 8 * 1000000 / dt);
    if (hz) last_hz = hz;
    return hz;
}

uint32_t hostclk_last_hz(void) { return last_hz; }

// The TPB qualifier (bus.c sets it from the host clock): how long TPB must
// stay high to count, in PIO cycles (Q-28: 31, 123 ns, missed TPBs above 7.8 MHz)
void hostclk_set_filter(uint32_t cycles) {
    if (sm < 0) return;
    uint16_t i = tpb_count_program_instructions[tpb_count_offset_rise];
    PIO_TC->instr_mem[tc_off + tpb_count_offset_rise] = (uint16_t)((i & ~(0x1Fu << 8)) | (cycles & 31) << 8);
}

void hostclk_debug(void) {
    if (sm < 0) { printf("    TPB counter: no state machine\n"); return; }
    printf("    TPB counter: PIO1 SM %d, init %d, pc %u, x %08lX, rx %u, gpiobase %u, TPB pin %d, enabled %d\n",
           sm, init_rc, (unsigned)pio_sm_get_pc(PIO_TC, (uint)sm), (unsigned long)last_x,
           (unsigned)pio_sm_get_rx_fifo_level(PIO_TC, (uint)sm), (unsigned)pio_get_gpio_base(PIO_TC),
           (int)gpio_get(PIN_TPB), (int)((PIO_TC->ctrl >> sm) & 1));
}
