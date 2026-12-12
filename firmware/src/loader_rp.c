// The program loader (loader.c, SPEC 3.4) on the RP2350: GPIO 4 and 5
// through the 74LVC06A to the host's /EF lines, Q in on GPIO 6, commands on
// the second USB serial port, and the wire's timing from a timer alarm, so
// the main loop's work (video, USB) only ever lengthens a phase. The DMA
// loader's commands go to dmaload.c.
#include "hardware/gpio.h"
#include "pico/time.h"
#include "tusb.h"

#include "dmaload.h"
#include "loader.h"
#include "loader_rp.h"
#include "pins.h"
#include "usb_ports.h"

// 1 at the GPIO = the 74LVC06A pulls the /EF line low = asserted
static void clk(bool asserted) { gpio_put(PIN_LDR_CLK, asserted); }
static void dat(bool asserted) { gpio_put(PIN_LDR_DAT, asserted); }
static bool q(void) { return gpio_get(PIN_LDR_Q); }

static void reply(const char *s, unsigned n) {
    tud_cdc_n_write(USB_PORT_LOADER, s, n);
    tud_cdc_n_write_flush(USB_PORT_LOADER);
}

static int64_t wire_alarm(alarm_id_t id, void *user) {
    (void)id; (void)user;
    // >0: again this many us after this returns, so each delay is a minimum
    return loader_wire_step();
}

static void kick_wire(void) { add_alarm_in_us(1, wire_alarm, NULL, true); }

static const loader_dma_t dma = {dmaload_fill, dmaload_write, dmaload_arm, dmaload_cancel, dmaload_status};
static const loader_hw_t hw = {clk, dat, q, reply, kick_wire, &dma};

void loader_rp_init(void) {
    // GPIO reset state is input with pull-down, which already leaves the
    // 74LVC06A's outputs released; drive the same level from here on.
#if VDP_TXB_BREAKOUT
    // Interim wiring through a TXS0108E breakout (bringup/BREAKOUT.md): it
    // doesn't invert, so the pins are inverted here (1 = asserted = low),
    // and its OE (GPIO 11, held low until now) enables it once they idle.
    gpio_init(PIN_TXB_OE);
    gpio_put(PIN_TXB_OE, 0);
    gpio_set_dir(PIN_TXB_OE, GPIO_OUT);
#endif
    for (unsigned pin = PIN_LDR_CLK; pin <= PIN_LDR_DAT; pin++) {
        gpio_init(pin);
#if VDP_TXB_BREAKOUT
        gpio_set_outover(pin, GPIO_OVERRIDE_INVERT);
#endif
        gpio_put(pin, 0);
        gpio_set_dir(pin, GPIO_OUT);
    }
    gpio_init(PIN_LDR_Q);              // the 74LVC245 (or the TXS0108E) always drives it
    gpio_disable_pulls(PIN_LDR_Q);
#if VDP_TXB_BREAKOUT
    gpio_put(PIN_TXB_OE, 1);
#endif
    loader_init(&hw);
}

void loader_rp_task(void) {
    uint32_t now = to_ms_since_boot(get_absolute_time());
    loader_poll(now);
    while (loader_ready() && tud_cdc_n_available(USB_PORT_LOADER)) {
        uint8_t b;
        if (tud_cdc_n_read(USB_PORT_LOADER, &b, 1) != 1)
            break;
        loader_rx(b, now);
        loader_poll(now);
    }
}
