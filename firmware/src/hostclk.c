// The host's 1802 clock from the card: see hostclk.h.
#include "hostclk.h"

#include "hardware/clocks.h"
#include "hardware/gpio.h"
#include "hardware/pwm.h"

#include "pins.h"

// The speeds the console steps through (kHz, nominal). The Elf II runs at
// 1.7898 MHz (3.579545 / 2); the CDP1802AC is rated to 3.2 MHz at 5 V, so
// above that it's the chip's own limit being found. SPEC §3.2's fastest
// host is 6.4 MHz.
static const uint16_t steps_khz[] = {1790, 2000, 2500, 3000, 3200, 3600, 4000, 4500,
                                     5000, 5600, 6000, 6400};
#define NSTEPS (sizeof steps_khz / sizeof steps_khz[0])
#define HOSTCLK_BOOT_STEP 0

static unsigned slice, step;
static uint32_t div_n;              // clk_sys / div_n is the clock

static void set_div(uint32_t n) {
    // TOP and the compare level are latched at the end of a period; set in
    // either order, a period caught between the two writes has a high or a
    // low as long as the slower speed's, never shorter than the faster's
    pwm_set_wrap(slice, (uint16_t)(n - 1));
    pwm_set_chan_level(slice, pwm_gpio_to_channel(PIN_HOSTCLK), (uint16_t)(n / 2));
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
    step = HOSTCLK_BOOT_STEP;
    uint32_t n = div_for(steps_khz[step]);
    pwm_config_set_wrap(&c, (uint16_t)(n - 1));
    pwm_init(slice, &c, false);
    pwm_set_chan_level(slice, pwm_gpio_to_channel(PIN_HOSTCLK), (uint16_t)(n / 2));
    div_n = n;
    gpio_set_function(PIN_HOSTCLK, GPIO_FUNC_PWM);
    pwm_set_enabled(slice, true);
}

uint32_t hostclk_hz(void) { return clock_get_hz(clk_sys) / div_n; }
uint32_t hostclk_khz(void) { return (hostclk_hz() + 500) / 1000; }

void hostclk_step(int dir) {
    if (dir > 0 && step + 1 < NSTEPS) step++;
    else if (dir < 0 && step > 0) step--;
    set_div(div_for(steps_khz[step]));
}
