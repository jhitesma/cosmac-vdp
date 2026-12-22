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
// USB: the first serial port is the console (h for help), the second the
// program loader. There is no UART console (Q-27: at 115200 baud its output
// held the main loop).
#include <stdio.h>
#include <string.h>

#include "hardware/clocks.h"
#include "hardware/structs/m33.h"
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
#include "vdp_render.h"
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

// The longest pass of core 0's main loop (cycles, since the last s), and
// which part of it: the lines core 0 draws are only as timely as this
// (Q-27)
static uint32_t loop_max, loop_part_max[3];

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
    printf("  main loop: longest pass %lu us (USB %lu, loaders and Q %lu, console %lu)\n", (unsigned long)(loop_max / mhz),
           (unsigned long)(loop_part_max[0] / mhz), (unsigned long)(loop_part_max[1] / mhz), (unsigned long)(loop_part_max[2] / mhz));
    loop_max = loop_part_max[0] = loop_part_max[1] = loop_part_max[2] = 0;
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
        printf("  blit steps: %lu, %lu over 20 us, %lu runs while the main loop was held; the longest %lu us"
               " by the timer, at %lu ms, in %s: op %u (%s), %lu x %lu, from row %lu column %lu, %lu bytes\n",
               (unsigned long)b.blit_steps, (unsigned long)b.blit_slow, (unsigned long)b.blit_rescues,
               (unsigned long)b.slow.us,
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

// k: what the screen as it stands costs to draw (Q-27). Every line drawn
// on core 0 three times, the fastest kept (so the bus service and line
// ticks that land in one don't count), against the 31.7 us a line takes to
// send. The Elf can keep running (the bus is served as usual; for the
// ~50 ms it takes, core 1 draws the picture alone). Not RUN down: /CLEAR
// resets the registers, and with them the screen being measured.
static uint16_t bench_line[DVI_WIDTH];

// The cost in cycles of drawing each line with the given layers (bit 0
// L0, bit 1 L1), the best of 3 with interrupts off, into t
// by 8-line band; returns the sum, max and its line through the pointers.
static uint32_t bench_pass(uint32_t layers, uint32_t *t, uint32_t *max, uint32_t *maxy, uint32_t *over,
                           uint32_t budget) {
    uint32_t sum = 0, band = 0;
    *max = *maxy = *over = 0;
    for (uint32_t y = 0; y < DVI_HEIGHT; y++) {
        uint32_t best = 0xFFFFFFFF;
        for (int k = 0; k < 3; k++) {
            // interrupts off: a line can take longer than the line tick
            // (31.7 us) that interrupts core 0, so the best of 3 would
            // still include it
            uint32_t save = save_and_disable_interrupts();
            uint32_t c0 = m33_hw->dwt_cyccnt;
            vdp_render_565_layers(&card, y, bench_line, layers);
            uint32_t c = m33_hw->dwt_cyccnt - c0;
            restore_interrupts(save);
            if (c < best) best = c;
        }
        sum += best;
        band += best;
        if (best > *max) { *max = best; *maxy = y; }
        if (best > budget) (*over)++;
        if (y % 8 == 7) { t[y / 8] = band; band = 0; }
    }
    return sum;
}

static void bench_bands(const uint32_t *t, uint32_t mhz) {
    for (uint32_t b = 0; b < DVI_HEIGHT / 48; b++) {
        uint32_t c = 0;
        for (uint32_t i = 0; i < 6; i++) c += t[b * 6 + i];
        printf(" %lu", (unsigned long)(c / 48 / mhz));
    }
    printf("\n");
}

static void bench(void) {
    uint32_t mhz = clock_get_hz(clk_sys) / 1000000, budget = mhz * 317 / 10;
    uint32_t t[DVI_HEIGHT / 8];                     // the cost of each 8-line band, cycles
    uint32_t max, maxy, over;
    uint32_t sum = bench_pass(3, t, &max, &maxy, &over, budget);
    // Two cores keep up if, over any stretch of lines, drawing them takes
    // no more than twice the time to send them (the 6 lines drawn ahead
    // absorb the rest): the worst 32-line stretch, as a share of that
    uint32_t worst = 0, worst_y = 0;
    for (uint32_t b = 0; b + 4 <= DVI_HEIGHT / 8; b++) {
        uint32_t w = t[b] + t[b + 1] + t[b + 2] + t[b + 3];
        if (w > worst) { worst = w; worst_y = b * 8; }
    }
    const uint8_t *a = card.active;
    printf("draw cost (k), L0 type %02X scale %02X, L1 type %02X scale %02X:\n", a[0x30], a[0x31], a[0x40], a[0x41]);
    printf("  a line %lu us on average, the slowest %lu.%lu us (line %lu), %lu lines over 31.7 us\n",
           (unsigned long)(sum / DVI_HEIGHT / mhz), (unsigned long)(max / mhz), (unsigned long)(max * 10 / mhz % 10),
           (unsigned long)maxy, (unsigned long)over);
    printf("  two cores: the worst 32 lines (from %lu) need %lu%% of the time to send them\n",
           (unsigned long)worst_y, (unsigned long)(100ull * worst / (2ull * 32 * budget)));
    printf("  by band of 48 lines, top to bottom, us a line:");
    bench_bands(t, mhz);
    // the same with core 1 not drawing (it runs the same code from the
    // same SRAM: is it in core 0's way?)
    video_hold = true;
    busy_wait_us_32(200);                           // core 1 finishes the line it is on
    uint32_t s_held = bench_pass(3, t, &max, &maxy, &over, budget);
    uint32_t l0_held = bench_pass(1, t, &max, &maxy, &over, budget);
    video_hold = false;
    printf("  core 1 held: both %lu us on average, L0 only %lu\n", (unsigned long)(s_held / DVI_HEIGHT / mhz),
           (unsigned long)(l0_held / DVI_HEIGHT / mhz));
    // each layer alone, and the backdrop alone (the cost of the stores)
    static const char *const name[3] = {"backdrop only", "L0 only", "L1 only"};
    for (uint32_t layers = 1; layers <= 3; layers++) {
        uint32_t lm = layers % 3;                   // 1 L0, 2 L1, then 0 the backdrop
        uint32_t s = bench_pass(lm, t, &max, &maxy, &over, budget);
        printf("  %s: %lu us on average, slowest %lu, by band:", name[lm], (unsigned long)(s / DVI_HEIGHT / mhz),
               (unsigned long)(max / mhz));
        bench_bands(t, mhz);
    }
}

// The scene bench (tools/scene-snap.mjs makes the scenes from the model,
// tools/scene-bench.ps1 sends them): U, then a scene's lines straight into
// the card: "G hex" the written registers, "A hex" the active ones, "P hex"
// the palette, "V addr hex" VRAM at addr, "# ..." skipped, "E" the end;
// VRAM is zeroed first. Then k: what each line of that picture costs to
// draw. For the bench only: the host should be quiet (RUN down: the card
// resets on /CLEAR's edge, not while it is held).
static int hexval(int c) {
    return c >= '0' && c <= '9' ? c - '0' : c >= 'A' && c <= 'F' ? c - 'A' + 10 : c >= 'a' && c <= 'f' ? c - 'a' + 10 : -1;
}

static void scene_load(void) {
    memset(vram, 0, VRAM_SIZE);
    uint8_t *dst = NULL;
    uint32_t room = 0, addr = 0, bytes = 0, lines = 0, lost = 0;
    int state = 0, hi = -1, digits = 0;     // state: 0 line start, 1 skip, 2 address, 3 data
    absolute_time_t quiet = make_timeout_time_ms(3000);
    bool end = false;
    while (!end) {
        tud_task();
        uint8_t buf[64];
        uint32_t n = tud_cdc_n_available(0) ? tud_cdc_n_read(0, buf, sizeof buf) : 0;
        if (!n) {
            if (time_reached(quiet)) { printf("scene: nothing for 3 s, stopped after %lu lines\n", (unsigned long)lines); return; }
            continue;
        }
        quiet = make_timeout_time_ms(3000);
        for (uint32_t i = 0; i < n && !end; i++) {
            int c = buf[i];
            if (c == '\r') continue;
            if (c == '\n') { state = 0; hi = -1; lines++; continue; }
            switch (state) {
            case 0:
                state = 3; hi = -1;
                if (c == 'G') { dst = card.regs; room = 256; }
                else if (c == 'A') { dst = card.active; room = 256; }
                else if (c == 'P') { dst = card.pal; room = 768; }
                else if (c == 'V') { addr = 0; digits = 0; state = 2; }
                else if (c == 'E') end = true;
                else state = 1;
                break;
            case 2: {                           // V's address, then the data
                int h = hexval(c);
                if (h >= 0) { addr = addr << 4 | (uint32_t)h; digits++; }
                else if (c == ' ' && digits) {
                    if (addr < VRAM_SIZE) { dst = vram + addr; room = VRAM_SIZE - addr; state = 3; }
                    else state = 1;
                } else if (c != ' ') state = 1;
                break;
            }
            case 3: {
                int h = hexval(c);
                if (h < 0) break;               // spaces
                if (hi < 0) { hi = h; break; }
                if (room) { *dst++ = (uint8_t)(hi << 4 | h); room--; bytes++; } else lost++;
                hi = -1;
                break;
            }
            default: break;
            }
        }
    }
    for (int i = 0; i < 256; i++) vdp_set_pal(&card, i, card.pal[i * 3], card.pal[i * 3 + 1], card.pal[i * 3 + 2]);
    printf("scene: %lu lines, %lu bytes%s\n", (unsigned long)lines, (unsigned long)bytes, lost ? ", some too long (lost)" : "");
}

static void help(void) {
    printf("COSMAC VDP console: s status, m bus monitor on/off, d answer INP (drive D0-D7) on/off,\n"
           "  r reset the card's registers, p power-on state (clears VRAM; Elf idle),\n"
           "  f /CLEAR and host-power filter on/off, z how D0-D7 are let go after an INP,\n"
           "  w INP confirm 1300 ns / 80 ns, b load test (lines drawn 0-3 more times),\n"
           "  k what the screen on show costs to draw, line by line,\n"
           "  U load a scene (tools/scene-bench.ps1), then k, H hold the main loop 100 ms (a test),\n"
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
    case 'k': bench(); break;
    case 'H':   // hold the main loop 100 ms, as a long print did (Q-27): a blit
                // running then must still finish, the ring must not fill
        printf("main loop held 100 ms\n");
        busy_wait_us(100000);
        break;
    case 'U': scene_load(); bench(); printf("scene done\n"); break;
    case 'c':               // (print first: a print can wait for USB, and that would count)
        printf("counters cleared\n");
        stdio_flush();
        bus_clear_stats();
        video_clear_stats();
        loop_max = loop_part_max[0] = loop_part_max[1] = loop_part_max[2] = 0;
        break;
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
        uint32_t l0 = m33_hw->dwt_cyccnt;
        for (int i = 0; i < 4 && !bus_blit_task() && video_render_one(VIDEO_CORE0_AHEAD); i++) {}
        uint32_t l1 = m33_hw->dwt_cyccnt;
        tud_task();
        uint32_t l2 = m33_hw->dwt_cyccnt;
        loader_rp_task();
        qterm_rp_task();
        bus_task();
        dmaload_task();
        uint32_t l3 = m33_hw->dwt_cyccnt;
        console_task();
        uint32_t l4 = m33_hw->dwt_cyccnt, away = l4 - l1;          // not drawing
        if (away > loop_max) loop_max = away;
        if (l2 - l1 > loop_part_max[0]) loop_part_max[0] = l2 - l1;
        if (l3 - l2 > loop_part_max[1]) loop_part_max[1] = l3 - l2;
        if (l4 - l3 > loop_part_max[2]) loop_part_max[2] = l4 - l3;
        (void)l0;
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
