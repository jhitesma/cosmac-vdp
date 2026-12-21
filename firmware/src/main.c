// COSMAC VDP firmware (SPEC.md v0.2) for the RP2350B on the Waveshare
// Core2350B: the card itself.
//
// Core 1: the DVI output (dvi.c) and line rendering (video.c, the fast
// renderer of vdp_render.c). Core 0: at the highest interrupt priority, the
// card's state (vdp_core.c): the host's I/O cycles from the bus PIO and the
// raster's line events (bus.c); in its main loop, more line rendering when
// there's time, USB, the program loader (EF lines, loader.c, and DMA,
// dmaload.c), the Q terminal (qterm_rp.c) and the console.
//
// USB: the first serial port is the console (also UART0 on GPIO 0/1, 115200
// baud): h for help. The second is the program loader.
#include <stdio.h>

#include "hardware/clocks.h"
#include "hardware/vreg.h"
#include "pico/multicore.h"
#include "pico/stdlib.h"
#include "tusb.h"

#include "bus.h"
#include "bus_core.h"
#include "dmaload.h"
#include "dvi.h"
#include "loader_rp.h"
#include "pins.h"
#include "qterm_rp.h"
#include "vdp_core.h"
#include "video.h"

// clk_sys: 252 MHz (5 x 25.2 MHz x 2: clk_hstx = clk_sys / 2, Q-04) at
// 1.20 V; build with -DVDP_SYS_MHZ=126 to run at the stock voltage with
// clk_hstx = clk_sys (half the rendering time; Q-04).
#ifndef VDP_SYS_MHZ
#define VDP_SYS_MHZ 252
#endif
#define VRAM_SIZE (256 * 1024)
#define CAPS 0x03                   // blitter, DVI (§4.2)

static uint8_t vram[VRAM_SIZE];
static uint8_t blit_scratch[16 * 1024];
static vdp_t card;

static void clocks(void) {
#if VDP_SYS_MHZ == 252
    vreg_set_voltage(VREG_VOLTAGE_1_20);
    busy_wait_us(1000);
    set_sys_clock_khz(252000, true);
    clock_configure_int_divider(clk_hstx, 0, CLOCKS_CLK_HSTX_CTRL_AUXSRC_VALUE_CLK_SYS, 252000000, 2);
#elif VDP_SYS_MHZ == 126
    set_sys_clock_khz(126000, true);
    clock_configure_int_divider(clk_hstx, 0, CLOCKS_CLK_HSTX_CTRL_AUXSRC_VALUE_CLK_SYS, 126000000, 1);
#else
#error "VDP_SYS_MHZ must be 252 or 126"
#endif
}

// The bus outputs (each through a 74LVC06A with a 10 kΩ pull-down): driven
// at 0, released, from the start (design review 2026-12-07). bus.c and
// dmaload.c take them over.
static void bus_outputs_released(void) {
    static const unsigned pins[] = {PIN_DOE, PIN_INT, PIN_FLAG, PIN_LDR_DMA};
    for (unsigned i = 0; i < sizeof pins / sizeof pins[0]; i++) {
        gpio_init(pins[i]);
        gpio_put(pins[i], 0);
        gpio_set_dir(pins[i], GPIO_OUT);
    }
}

static void core1_main(void) { video_core1_main(bus_tick); }
static uint32_t core1_stack[1024];          // 4 KB (SCRATCH_X holds the DVI interrupt)

// ---- the console ----

static bool monitor;

static void status(void) {
    bus_stats_t b;
    video_stats_t vs;
    bus_stats(&b);
    video_stats(&vs);
    char dl[80];
    dmaload_status(dl, sizeof dl);
    printf("COSMAC VDP v%d.%d, %u KB VRAM, clk_sys %lu MHz, frame %lu\n", VDP_VERSION >> 4,
           VDP_VERSION & 15, VRAM_SIZE / 1024, (unsigned long)(clock_get_hz(clk_sys) / 1000000),
           (unsigned long)card.frames);
    // (Q-27) the longest times are since the last s; c clears the bus counters
    uint32_t mhz = clock_get_hz(clk_sys) / 1000000;
    if (video_burn()) printf("  load test (b): every line drawn %lu more times\n", (unsigned long)video_burn());
    printf("  video: %lu lines sent, %lu late (claimed by core 0: %lu, by core 1: %lu, by neither: %lu);"
           " drawn by core 0 / 1: %lu / %lu, a line %lu / %lu us on average, the slowest %lu / %lu (of 31.7)\n",
           (unsigned long)vs.lines, (unsigned long)(vs.late[0] + vs.late[1] + vs.late[2]),
           (unsigned long)vs.late[0], (unsigned long)vs.late[1], (unsigned long)vs.late[2],
           (unsigned long)vs.drawn[0], (unsigned long)vs.drawn[1],
           (unsigned long)(vs.sum_cycles[0] / mhz / (vs.drawn[0] ? vs.drawn[0] : 1)),
           (unsigned long)(vs.sum_cycles[1] / mhz / (vs.drawn[1] ? vs.drawn[1] : 1)),
           (unsigned long)(vs.max_cycles[0] / mhz), (unsigned long)(vs.max_cycles[1] / mhz));
    printf("  core 0: longest service %lu.%lu us, line tick waited %lu us at most, cycles waited %lu us behind"
           " a blit; %lu blits, %lu KB in %lu ms of CPU, longest %lu us, longest step %lu.%lu us\n",
           (unsigned long)(b.service_max / mhz), (unsigned long)(b.service_max * 10 / mhz % 10),
           (unsigned long)b.tick_lag_max, (unsigned long)b.hold_max_us, (unsigned long)b.blits,
           (unsigned long)(b.blit_bytes / 1024), (unsigned long)(b.blit_cycles / mhz / 1000),
           (unsigned long)b.blit_max_us, (unsigned long)(b.blit_step_max / mhz),
           (unsigned long)(b.blit_step_max * 10 / mhz % 10));
    if (b.blit_steps) {
        static const char *const how[] = {"fill", "copy via scratch", "copy direct"};
        printf("  blit steps: %lu, %lu over 20 us; the longest %lu us by the timer, at %lu ms, in %s: op %u (%s),"
               " %lu x %lu, from row %lu column %lu, %lu bytes\n",
               (unsigned long)b.blit_steps, (unsigned long)b.blit_slow, (unsigned long)b.slow.us,
               (unsigned long)b.slow.at_ms, b.slow.in_service ? "the service" : "the main loop", b.slow.op,
               b.slow.mode < 3 ? how[b.slow.mode] : "?", (unsigned long)b.slow.w, (unsigned long)b.slow.h,
               (unsigned long)b.slow.row, (unsigned long)b.slow.col, (unsigned long)b.slow.bytes);
    }
    if (b.port) printf("  bus: ports %u/%u", b.port, b.port + 1);
    else printf("  bus: off (port switch reads 0 or 7)");
    printf(", host %s, INP answers %s%s, %lu I/O cycles, %lu ours, %lu resets, ring peak %lu\n",
           b.host_on ? "on" : "off", bus_drive() ? "on" : "off (d to enable)",
           bus_drive() && !b.answering ? " but idle" : "", (unsigned long)b.cycles, (unsigned long)b.ours,
           (unsigned long)b.clears, (unsigned long)b.ring_max);
    if (b.inp_checked)
        printf("  INP %u: %lu read, %lu not what the card meant%s", b.port, (unsigned long)b.inp_checked,
               (unsigned long)b.inp_wrong, b.inp_wrong ? "" : "\n");
    if (b.inp_wrong)
        printf(" (last: bus %02X, meant %02X, staged %02X)\n", b.wrong_got, b.wrong_want, b.wrong_staged);
    static const char *const rel[] = {"at once", "after 31 PIO cycles", "never"};
    printf("  /CLEAR and host power: filter %s (f), %lu and %lu blips under 100 us, host off %lu times;"
           " DOUT zeroed %s after an INP (z)\n"
           "  INP answered after N and /MRD hold %s (w)\n",
           bus_filter() ? "on" : "off", (unsigned long)b.clear_blips, (unsigned long)b.pwr_blips,
           (unsigned long)b.host_offs, rel[bus_release()],
           bus_confirm_long() ? "1300 ns" : "80 ns (the first firmware)");
    printf("  DMA loader: %s\n", dl);
    uint32_t qb, qbaud, qerr, qpeak;
    qterm_rp_stats(&qb, &qbaud, &qerr, &qpeak);
    printf("  Q terminal: %lu bytes, %lu baud, %lu framing errors, edge ring peak %lu of 1024\n",
           (unsigned long)qb, (unsigned long)qbaud, (unsigned long)qerr, (unsigned long)qpeak);
}

static void help(void) {
    printf("COSMAC VDP console: s status, m bus monitor on/off, d answer INP (drive D0-D7) on/off,\n"
           "  r reset the card's registers, p power-on state (clears VRAM; Elf idle),\n"
           "  f /CLEAR and host-power filter on/off, z how D0-D7 are let go after an INP,\n"
           "  w INP confirm 1300 ns / 80 ns, b load test (lines drawn 0-3 more times),\n"
           "  c clear the counters, h help\n");
}

static void print_cycle(uint32_t w) {
    uint8_t n = BUS_N(w);
    printf("%s %u %02X%s\n", BUS_MRD(w) ? "INP" : "OUT", n, BUS_D(w),
           n == card.port ? " (data)" : n == card.port + 1 ? " (control)" : "");
}

static void console_task(void) {
    int c = getchar_timeout_us(0);
    switch (c) {
    case 's': status(); break;
    case 'm': monitor = !monitor; printf("bus monitor %s\n", monitor ? "on" : "off"); break;
    case 'd':
        bus_set_drive(!bus_drive());
        printf("INP answers %s\n", bus_drive() ? "on: the card drives D0-D7 in its INP cycles" : "off");
        break;
    case 'r': {
        uint32_t save = save_and_disable_interrupts();
        vdp_reset(&card);
        restore_interrupts(save);
        printf("registers reset (§5)\n");
        break;
    }
    case 'p': {             // a power-on without the power cycle (for testing:
        uint32_t save = save_and_disable_interrupts();     // ~1 ms with the bus unserved)
        vdp_power_on(&card);
        restore_interrupts(save);
        printf("power-on state: VRAM cleared, registers reset (§5)\n");
        break;
    }
    case 'f':
        bus_set_filter(!bus_filter());
        printf("/CLEAR and host power: filter %s\n",
               bus_filter() ? "on (changes under 100 us are ignored and counted)" : "off (acted on at once)");
        break;
    case 'z':
        bus_set_release((uint8_t)((bus_release() + 1) % 3));
        printf("after an INP: DOE off, then DOUT zeroed %s\n",
               bus_release() == BUS_RELEASE_AT_ONCE ? "at once (the first firmware)"
               : bus_release() == BUS_RELEASE_HOLD ? "31 PIO cycles later (the default)" : "never (the byte stays)");
        break;
    case 'w':
        bus_set_confirm_long(!bus_confirm_long());
        printf("INP answered after N and /MRD hold %s\n",
               bus_confirm_long() ? "1300 ns (the default)" : "80 ns (the first firmware)");
        break;
    case 'b':
        video_set_burn((video_burn() + 1) % 4);
        printf("load test: every line drawn %lu more times%s\n", (unsigned long)video_burn(),
               video_burn() ? "" : " (off)");
        break;
    case 'c': bus_clear_stats(); video_clear_stats(); printf("counters cleared\n"); break;
    case 'h': case '?': help(); break;
    default: break;
    }
    if (monitor) {
        uint32_t w, lost;
        for (int i = 0; i < 8 && bus_monitor_next(&w, &lost); i++) {
            if (lost) printf("(%lu cycles not shown)\n", (unsigned long)lost);
            print_cycle(w);
        }
    }
}

int main(void) {
    clocks();
    bus_outputs_released();
    tusb_init();            // before stdio: it expects TinyUSB running (usb_descriptors.c)
    stdio_init_all();

    vdp_init(&card, vram, VRAM_SIZE, 0, CAPS, blit_scratch, sizeof blit_scratch, NULL, NULL);
    video_init(&card);
    bus_init(&card);        // the port switch, the bus PIO, the line doorbell
    dmaload_init();
    loader_rp_init();
    qterm_rp_init(&card);
    multicore_launch_core1_with_stack(core1_main, core1_stack, sizeof core1_stack);

#ifdef PICO_DEFAULT_LED_PIN
    gpio_init(PICO_DEFAULT_LED_PIN);
    gpio_set_dir(PICO_DEFAULT_LED_PIN, GPIO_OUT);
#endif
    absolute_time_t next_blink = make_timeout_time_ms(1000);
    bool led = false;
    bool greeted = false;
    while (true) {
        // A blit comes first and runs to its end (the host's next cycles
        // wait behind it); otherwise core 0 draws lines, any core 1 hasn't
        // taken (VIDEO_CORE0_AHEAD, Q-27)
        for (int i = 0; i < 4 && !bus_blit_task() && video_render_one(VIDEO_CORE0_AHEAD); i++) {}
        tud_task();
        loader_rp_task();
        qterm_rp_task();
        bus_task();
        dmaload_task();
        console_task();
        if (time_reached(next_blink)) {
            next_blink = delayed_by_ms(next_blink, 1000);
            led = !led;
#ifdef PICO_DEFAULT_LED_PIN
            gpio_put(PICO_DEFAULT_LED_PIN, led);
#endif
            if (!greeted && tud_cdc_n_connected(0)) {
                greeted = true;
                help();
                status();
            }
        }
    }
}
