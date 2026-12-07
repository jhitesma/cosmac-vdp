// COSMAC VDP bring-up firmware: a 640 x 480 DVI test pattern with a moving
// box, a blinking LED, and a status line once a second on the first USB
// serial port (and UART0 on GPIO 0/1, 115200 baud). The second USB serial
// port is the program loader (SPEC 3.4, loader.c). The Q terminal
// (qterm_rp.c) decodes serial text the host sends on Q; its first character
// turns the screen into a text terminal. No 1802 bus yet.

#include <stdio.h>

#include "hardware/clocks.h"
#include "pico/stdlib.h"
#include "tusb.h"

#include "dvi.h"
#include "pins.h"
#include "loader_rp.h"
#include "pattern.h"
#include "qterm_rp.h"

static uint8_t framebuf[DVI_WIDTH * DVI_HEIGHT];

// The bus outputs (each through a 74LVC06A with a 10 kΩ pull-down): drive
// them at 0, released, from the start, instead of leaving them to the
// GPIO's own pull-downs (design review 2026-12-07). Nothing here drives the
// 1802 bus yet.
static void bus_outputs_released(void) {
    static const unsigned pins[] = {PIN_DOE, PIN_INT, PIN_FLAG, PIN_LDR_DMA};
    for (unsigned i = 0; i < sizeof pins / sizeof pins[0]; i++) {
        gpio_init(pins[i]);
        gpio_put(pins[i], 0);
        gpio_set_dir(pins[i], GPIO_OUT);
    }
}

int main(void) {
    // 126 MHz: the HSTX serialiser runs from clk_sys and needs 5 x 25.2 MHz.
    set_sys_clock_khz(126000, true);
    bus_outputs_released();
    tusb_init();            // before stdio: it expects TinyUSB running (usb_descriptors.c)
    stdio_init_all();
    loader_rp_init();

#ifdef PICO_DEFAULT_LED_PIN
    gpio_init(PICO_DEFAULT_LED_PIN);
    gpio_set_dir(PICO_DEFAULT_LED_PIN, GPIO_OUT);
#endif

    pattern_draw(framebuf, DVI_WIDTH, DVI_HEIGHT);
    dvi_start(framebuf);
    qterm_rp_init(framebuf, DVI_WIDTH, DVI_HEIGHT);

    uint32_t last_frame = 0, frames_at_second = 0;
    absolute_time_t next_report = make_timeout_time_ms(1000);
    bool led = false;

    while (true) {
        uint32_t f = dvi_frame_count();
        if (f != last_frame) {
            // Vertical blank has just begun: move the box.
            last_frame = f;
            if (!qterm_rp_active())
                pattern_animate(framebuf, DVI_WIDTH, DVI_HEIGHT, f);
        }
        if (time_reached(next_report)) {
            next_report = delayed_by_ms(next_report, 1000);
            led = !led;
#ifdef PICO_DEFAULT_LED_PIN
            gpio_put(PICO_DEFAULT_LED_PIN, led);
#endif
            if (!qterm_rp_active())     // the console carries the Elf's text once it starts
                printf("COSMAC VDP bring-up: clk_sys %lu Hz, %lu frames/s (expect 60), frame %lu\n",
                   (unsigned long)clock_get_hz(clk_sys),
                   (unsigned long)(f - frames_at_second), (unsigned long)f);
            frames_at_second = f;
        }
        tud_task();
        loader_rp_task();
        qterm_rp_task();
    }
}
