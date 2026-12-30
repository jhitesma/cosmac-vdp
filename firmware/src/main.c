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
#include "hardware/psram.h"
#include "hardware/xip_cache.h"
#include "hardware/structs/dma.h"
#include "hardware/structs/pio.h"
#include "hardware/structs/pwm.h"
#include "hardware/structs/timer.h"
#include "hardware/structs/sio.h"
#include "hardware/structs/m33.h"
#include "hardware/structs/qmi.h"
#include "hardware/vreg.h"
#include "pico/multicore.h"
#include "pico/stdlib.h"
#include "tusb.h"

#include "bus.h"
#include "bus_core.h"
#include "dmaload.h"
#include "dvi.h"
#include "hostclk.h"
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
#define CAPS 0x13                   // blitter, DVI, CLKOUT (§4.2, §4.7)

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

// The module's PSRAM (2 MB, CS1 on GPIO 47; the SDK's board file, Core2350B):
// the SDK finds and sets it up before main() at the boot clock; clocks()
// then changes clk_sys, so it is timed again here. 90 MHz at most (84 at
// 252 MHz, clk_sys / 3): the DMA loader needs a byte every 1.25 us at most.
// Code that is timed to the line (VRAM, the renderer, the bus rings) stays
// in SRAM; PSRAM holds what is only used now and then.
#define PSRAM_MAX_HZ (90 * MHZ)
static size_t psram_bytes;

static void psram_setup(void) {
    if (!psram_is_available()) return;
    if (psram_configure_params(PSRAM_MAX_HZ, PICO_DEFAULT_PSRAM_MAX_SELECT,
                               PICO_DEFAULT_PSRAM_MIN_DESELECT) != PICO_OK) return;
    if (psram_reinitialize() != PICO_OK) return;
    psram_bytes = psram_get_size();
}

extern uint8_t __psram_start__, __psram_end__;      // what the linker put there
extern uint8_t end, __HeapLimit;                    // SRAM left over (the heap)

// Console M: write the PSRAM that nothing uses through the cache, read it
// back around the cache, and time both. Holds the main loop (2.7 s for 8 MB).
static void psram_test(void) {
    if (!psram_bytes) { printf("PSRAM: none found\n"); return; }
    uint32_t used = (uint32_t)(&__psram_end__ - &__psram_start__);
    uint32_t from = (used + 3u) & ~3u, n = (uint32_t)psram_bytes - from;
    volatile uint32_t *w = (volatile uint32_t *)((uintptr_t)&__psram_start__ + from);
    volatile uint32_t *r = (volatile uint32_t *)((uintptr_t)w - XIP_BASE + XIP_NOCACHE_NOALLOC_BASE);
    uint32_t errs = 0, first = 0, pass_errs[2] = {0, 0};
    uint32_t t0 = time_us_32(), tw = 0, tr = 0;
    for (int pass = 0; pass < 2; pass++) {
        uint32_t k = pass ? 0xFFFFFFFFu : 0;           // the pattern, then its complement
        uint32_t a = time_us_32();
        for (uint32_t i = 0; i < n / 4; i++) w[i] = (i * 2654435761u) ^ (i << 7) ^ k;
        xip_cache_clean_all();                         // out to the chip
        uint32_t b = time_us_32();
        for (uint32_t i = 0; i < n / 4; i++) {
            uint32_t want = (i * 2654435761u) ^ (i << 7) ^ k;
            if (r[i] != want) { if (!errs) first = from + i * 4; errs++; pass_errs[pass]++; }
        }
        uint32_t c = time_us_32();
        tw += b - a; tr += c - b;
    }
    printf("PSRAM: %u KB at %lu MHz, %lu bytes in use, tested %lu KB twice in %lu ms: "
           "%lu errors (%lu, %lu)", (unsigned)(psram_bytes / 1024),
           (unsigned long)(clock_get_hz(clk_sys) / (qmi_hw->m[1].timing & QMI_M1_TIMING_CLKDIV_BITS) / MHZ),
           (unsigned long)used, (unsigned long)(n / 1024), (unsigned long)((time_us_32() - t0) / 1000),
           (unsigned long)errs, (unsigned long)pass_errs[0], (unsigned long)pass_errs[1]);
    if (errs) printf(", the first at +%lu", (unsigned long)first);
    printf("; writes %lu KB/ms, uncached reads %lu KB/ms\n",
           (unsigned long)(2 * n / 1024 / (tw / 1000 + 1)), (unsigned long)(2 * n / 1024 / (tr / 1000 + 1)));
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
static absolute_time_t hold_until;         // the C key: core 1 held until then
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
    printf("  video: %lu lines sent, %lu late (claimed by core 0: %lu, by core 1: %lu, by neither: %lu, of them %lu skipped: their slot still being drawn);"
           " drawn by core 0 / 1: %lu / %lu, a line %lu / %lu us on average, the slowest %lu / %lu (of 31.7)\n",
           (unsigned long)vs.lines, (unsigned long)(vs.late[0] + vs.late[1] + vs.late[2]),
           (unsigned long)vs.late[0], (unsigned long)vs.late[1], (unsigned long)vs.late[2], (unsigned long)vs.skipped,
           (unsigned long)vs.drawn[0], (unsigned long)vs.drawn[1],
           (unsigned long)(vs.sum_cycles[0] / mhz / (vs.drawn[0] ? vs.drawn[0] : 1)),
           (unsigned long)(vs.sum_cycles[1] / mhz / (vs.drawn[1] ? vs.drawn[1] : 1)),
           (unsigned long)(vs.max_cycles[0] / mhz), (unsigned long)(vs.max_cycles[1] / mhz));
    printf("  frame count resyncs: %lu; raster jumps over 8 lines: %lu, the most %lu lines (since boot); line work"
           " done by the bus interrupt, its doorbell held off: %lu\n",
           (unsigned long)vs.resyncs, (unsigned long)b.line_jumps, (unsigned long)b.line_jump_max,
           (unsigned long)b.catch_ups);
    uint32_t rl, rh, rn = dvi_restarts(&rl, &rh);
    printf("  DVI out of step, started again: %lu times (since boot; core 1 %s between lines)", (unsigned long)rn,
           video_awake ? "polls" : "sleeps");
    dvi_timing_t dt;
    dvi_timing(&dt);
    static const char *const c0n[] = {"idle", "bus", "line", "blit", "drawing", "service", "rescue"};
#define C0N(x) ((x) < sizeof c0n / sizeof *c0n ? c0n[x] : "?")
    if (rn) printf(", the last at DVI line %lu, channels %lu, core 1 at pc %08lx lr %08lx, %lu us after the one"
                   " before, FIFO %lu, core 0 %s", (unsigned long)rl,
                   (unsigned long)rh, (unsigned long)dt.restart_pc, (unsigned long)dt.restart_lr,
                   (unsigned long)dt.r_gap_us, (unsigned long)dt.r_fifo, C0N(dt.r_core0));
    if (dt.m_rem != ~0u)
        printf("\n  DVI margin: least of the next line's block left when the interrupt came %lu of 329 words, FIFO %lu of 8, at DVI line"
               " %lu, %lu us after the one before, core 1 at pc %08lx, core 0 %s", (unsigned long)dt.m_rem,
               (unsigned long)dt.m_fifo, (unsigned long)dt.m_line, (unsigned long)dt.m_gap_us,
               (unsigned long)dt.m_pc, C0N(dt.m_core0));
    printf("\n  DVI interrupt: longest gap %lu us (a line is 31.7), at DVI line %lu, core 1 at pc %08lx lr %08lx\n",
           (unsigned long)dt.gap_us, (unsigned long)dt.gap_line, (unsigned long)dt.gap_pc, (unsigned long)dt.gap_lr);
    printf("  core 0: longest service %lu.%lu us (path %lu, %lu words), line tick waited %lu us at most, cycles waited %lu us behind"
           " a blit; %lu blits, %lu KB in %lu ms of CPU, longest %lu us, longest step %lu.%lu us\n",
           (unsigned long)(b.service_max / mhz), (unsigned long)(b.service_max * 10 / mhz % 10),
           (unsigned long)b.service_max_kind, (unsigned long)b.service_max_words, (unsigned long)b.tick_lag_max, (unsigned long)b.hold_max_us, (unsigned long)b.blits,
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
    if (b.ahead_n || b.stream_fast)
        printf("    stream INPs the short way: %lu; answers staged ahead (read-ahead): %lu\n", (unsigned long)b.stream_fast,
               (unsigned long)b.ahead_n);
    printf("    a line start with interrupts off, cycles at most: line 480 %lu, the others %lu\n", (unsigned long)b.raster_lock_max,
           (unsigned long)b.raster_lock_line);
    if (b.lat_n) {
        // Q-28: TPB of a cycle of ours to the next answer staged. The budget
        // is the time to the next INP's N: ~1.4 us at 6.4 MHz, ~5 at 1.79.
        uint32_t fast = b.lat_bin[0] + b.lat_bin[1] + b.lat_bin[2];
        printf("  staging after a cycle (Q-28): %lu, the longest %lu.%02lu us; by 0.5 / 1 / 1.4 / 2 / 5 / 10 us:"
               " %lu / %lu / %lu / %lu / %lu / %lu, longer %lu; within 6.4 MHz's 1.4 us: %lu.%02lu %%\n",
               (unsigned long)b.lat_n, (unsigned long)(b.lat_max_ns / 1000),
               (unsigned long)(b.lat_max_ns % 1000 / 10), (unsigned long)b.lat_bin[0],
               (unsigned long)b.lat_bin[1], (unsigned long)b.lat_bin[2], (unsigned long)b.lat_bin[3],
               (unsigned long)b.lat_bin[4], (unsigned long)b.lat_bin[5], (unsigned long)b.lat_bin[6],
               (unsigned long)((uint64_t)fast * 100 / b.lat_n),
               (unsigned long)((uint64_t)fast * 10000 / b.lat_n % 100));
    }
    if (b.lat_n) {
        // Q-28's diagnostics: who applied each cycle, and where its time went
        static const char *const path[] = {"PIO irq", "line irq", "later drain", "other"};
        for (int p = 0; p < 4; p++)
            if (b.path_n[p])
                printf("    by %-11s %8lu: %lu / %lu / %lu / %lu / %lu / %lu, longer %lu\n", path[p],
                       (unsigned long)b.path_n[p], (unsigned long)b.path_bin[p][0],
                       (unsigned long)b.path_bin[p][1], (unsigned long)b.path_bin[p][2],
                       (unsigned long)b.path_bin[p][3], (unsigned long)b.path_bin[p][4],
                       (unsigned long)b.path_bin[p][5], (unsigned long)b.path_bin[p][6]);
        const uint32_t *bins[2] = {b.wait_bin, b.work_bin};
        static const char *const what[2] = {"TPB to service entry", "entry to staged"};
        for (int k = 0; k < 2; k++)
            printf("    %-20s by 0.3 / 0.5 / 0.75 / 1 / 1.5 / 2 us: %lu / %lu / %lu / %lu / %lu / %lu, longer %lu\n",
                   what[k], (unsigned long)bins[k][0], (unsigned long)bins[k][1], (unsigned long)bins[k][2],
                   (unsigned long)bins[k][3], (unsigned long)bins[k][4], (unsigned long)bins[k][5],
                   (unsigned long)bins[k][6]);
        printf("    landed while a service ran: %lu\n", (unsigned long)b.mid_service);
    }
    if (b.prof_n) {
        static const char *const seg[6] = {"to the word", "word + blit checks", "applying + the answer",
                                           "staging", "checker + meters", "| the PIO handler in all"};
        printf("    a service's first cycle, CPU cycles on average (longest), %lu timed:", (unsigned long)b.prof_n);
        for (int k = 0; k < 6; k++)
            printf("%s %s %lu (%lu)", k ? "," : "", seg[k], (unsigned long)(b.prof_sum[k] / b.prof_n),
                   (unsigned long)b.prof_max[k]);
        printf("\n");
    }
    if (b.fp_n)
        printf("    the fast path (a data OUT), CPU cycles on average (longest), %lu timed: entry to svc_begin done %lu (%lu),"
               " to the word %lu (%lu), written + staged %lu (%lu), to the handler's end %lu (%lu)\n", (unsigned long)b.fp_n,
               (unsigned long)(b.fp_sum[0] / b.fp_n), (unsigned long)b.fp_max[0], (unsigned long)(b.fp_sum[1] / b.fp_n),
               (unsigned long)b.fp_max[1], (unsigned long)(b.fp_sum[2] / b.fp_n), (unsigned long)b.fp_max[2],
               (unsigned long)(b.fp_sum[3] / b.fp_n), (unsigned long)b.fp_max[3]);
    if (b.bell_n) {
        printf("    the line doorbell, CPU cycles on average (longest), %lu timed: entry %lu (%lu), raster %lu (%lu),"
               " restage %lu (%lu) (the parts with interrupts off), table + pins %lu (%lu), the slow side %lu (%lu)\n", (unsigned long)b.bell_n,
               (unsigned long)(b.bell_sum[0] / b.bell_n), (unsigned long)b.bell_max[0],
               (unsigned long)(b.bell_sum[1] / b.bell_n), (unsigned long)b.bell_max[1],
               (unsigned long)(b.bell_sum[2] / b.bell_n), (unsigned long)b.bell_max[2],
               (unsigned long)(b.bell_sum[3] / b.bell_n), (unsigned long)b.bell_max[3],
               (unsigned long)(b.bell_sum[4] / b.bell_n), (unsigned long)b.bell_max[4]);
    }
    if (b.status_wrong)
        printf("  STATUS right after a blit started, BUSY clear: %lu (last: bus %02X)\n", (unsigned long)b.status_wrong, b.status_got);
    if (b.inp_wrong || b.status_wrong) {
        printf("    the last wrong %s: cycles before it (N, D, OUT/INP, ns before its TPB):", b.snap_status ? "STATUS read" : "data INP");
        for (int k = 9; k >= 0; k--)
            printf(" %u:%02X%s@%ld", (unsigned)((b.snap_w[k] >> 8) & 7), (unsigned)(b.snap_w[k] & 0xFF),
                   (b.snap_w[k] >> 20) & 1 ? "i" : "o", (long)b.snap_ns[k]);
        printf("\n      staged by the CPU (data/STATUS@ns from its TPB):");
        for (int k = 7; k >= 0; k--) printf(" %02X/%02X@%ld", b.snap_hd[k], b.snap_hs[k], (long)b.snap_hns[k]);
        printf("; bus_sel's channel at entry %d\n", b.snap_sel);
    }
    if (b.inp_wrong) {
        printf("  wrong INPs: %lu late (the bus had what was staged as it was driven), %lu never staged then;"
               " %lu first in their drain, %lu after a cycle of ours in it\n",
               (unsigned long)b.wrong_late, (unsigned long)b.wrong_never, (unsigned long)b.wrong_first,
               (unsigned long)b.wrong_after_ours);
        printf("    by the card's cycles before: a select %lu (T1), a data OUT then a select %lu (T2), a data INP %lu (T3, T4),"
               " a STATUS INP %lu (T5), a data OUT %lu, none %lu\n",
               (unsigned long)b.wrong_after[0], (unsigned long)b.wrong_after[5], (unsigned long)b.wrong_after[2],
               (unsigned long)b.wrong_after[3], (unsigned long)b.wrong_after[1], (unsigned long)b.wrong_after[4]);
        if (b.wrong_never) {
            printf("    last never staged: bus %02X, meant %02X, ", b.never_got, b.never_want);
            if (b.never_effect > 0xFF) printf("nothing staged known before it\n");
            else if (b.never_ago_ns == 0xFFFFFFFF) printf("in effect %02X (staged over 400 us before)\n", b.never_effect);
            else printf("in effect %02X (staged %lu ns before its TPB)\n", b.never_effect,
                        (unsigned long)b.never_ago_ns);
        }
    }
    static const char *const rel[] = {"at once", "after 31 PIO cycles", "never"};
    printf("  /CLEAR and host power: filter %s (f), %lu and %lu blips under 100 us, host off %lu times;"
           " DOUT zeroed %s after an INP (z)\n"
           "  INP: known by its opcode at the fetch, driven ~40 ns after N\n",
           bus_filter() ? "on" : "off", (unsigned long)b.clear_blips, (unsigned long)b.pwr_blips,
           (unsigned long)b.host_offs, rel[bus_release()]);
    printf("  DMA loader: %s\n", dl);
    printf("  host clock out (GPIO %d, CLKOUT %u): %lu kHz (+ / -); measured (HOSTCLK) %lu kHz\n", PIN_HOSTCLK,
           card.clkout, (unsigned long)hostclk_khz(), (unsigned long)((card.host_hz + 500) / 1000));
    hostclk_debug();
    printf("  memory: PSRAM %u KB (%lu bytes in use), SRAM %lu bytes left over\n",
           (unsigned)(psram_bytes / 1024), (unsigned long)(&__psram_end__ - &__psram_start__),
           (unsigned long)(&__HeapLimit - &end));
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


// Q-28: what does code cost to fetch from SRAM (the M33's system bus, shared
// with every load and store) against the XIP cache (its code bus)? The same
// loop of loads, stores and branches twice: one in RAM, one in flash (.flashdata)
#define XBENCH_BODY \
    uint32_t y = 0; \
    for (int i = 0; i < n; i++) { \
        uint8_t a = r[(i * 7) & 255]; \
        y += t[a]; \
        if (y & 1) r[i & 255] ^= (uint8_t)y; \
        else y += a; \
    } \
    return y;
static uint32_t __attribute__((noinline)) xbench_ram(uint8_t *r, const uint8_t *t, int n) { XBENCH_BODY }
static uint32_t __attribute__((noinline, section(".flashdata.xbench"))) xbench_flash(uint8_t *r, const uint8_t *t, int n) { XBENCH_BODY }

static void xbench(void) {
    static uint8_t r[256], t[256];
    for (int i = 0; i < 256; i++) { r[i] = (uint8_t)(i * 13); t[i] = (uint8_t)(i * 29); }
    uint32_t save = save_and_disable_interrupts();
    uint32_t c[2][2], y = 0;
    for (int pass = 0; pass < 2; pass++) {          // the second pass: the cache warm
        uint32_t c0 = m33_hw->dwt_cyccnt;
        y += xbench_ram(r, t, 4096);
        uint32_t c1 = m33_hw->dwt_cyccnt;
        y += xbench_flash(r, t, 4096);
        uint32_t c2 = m33_hw->dwt_cyccnt;
        c[pass][0] = c1 - c0;
        c[pass][1] = c2 - c1;
    }
    // and one access to each kind of register the bus handler touches, 64 times
    uint32_t pa[6];
    volatile uint32_t sink = 0;
#define XTIME(k, stmt) do { uint32_t q0 = m33_hw->dwt_cyccnt; for (int j = 0; j < 64; j++) { stmt; } pa[k] = m33_hw->dwt_cyccnt - q0; } while (0)
    XTIME(0, sink += dma_hw->ch[11].read_addr);
    XTIME(1, pio2_hw->rxf_putget[3][3] = (uint32_t)j);
    XTIME(2, sink += pwm_hw->slice[11].ctr);
    XTIME(3, sink += timer_hw->timerawl);
    XTIME(4, sink += sio_hw->gpio_hi_in);
    XTIME(5, sink += r[j]);
    // line 480's start (the commit, the palette, HOSTCLK) on a copy of the card,
    // and an ordinary line's (Q-28: 300 cycles against 100, interrupts off)
    static vdp_t cc;
    uint32_t lv[4];
    for (int k = 0; k < 4; k++) {
        cc = card;
        cc.line_fn = NULL;
        uint32_t line = k < 2 ? VDP_VBLANK_LINE - 1 : 100;
        cc.dot = line * VDP_LINE_DOTS + VDP_LINE_DOTS - 1;
        if (k & 1) cc.commit = false, cc.regs[0x08] &= (uint8_t)~0x02;   // (CTRL.AUTO off: no commit)
        uint32_t q0 = m33_hw->dwt_cyccnt;
        vdp_advance(&cc, 1);
        lv[k] = m33_hw->dwt_cyccnt - q0;
    }
    restore_interrupts(save);
    printf("line starts (X), CPU cycles: 480 %lu (no commit %lu), line 101 %lu (%lu)\n", (unsigned long)lv[0],
           (unsigned long)lv[1], (unsigned long)lv[2], (unsigned long)lv[3]);
    printf("register access (X), CPU cycles each: DMA read %lu.%02lu, PIO write %lu.%02lu, PWM read %lu.%02lu,"
           " timer read %lu.%02lu, SIO GPIO read %lu.%02lu, SRAM read %lu.%02lu\n",
           (unsigned long)(pa[0] / 64), (unsigned long)(pa[0] % 64 * 100 / 64), (unsigned long)(pa[1] / 64),
           (unsigned long)(pa[1] % 64 * 100 / 64), (unsigned long)(pa[2] / 64), (unsigned long)(pa[2] % 64 * 100 / 64),
           (unsigned long)(pa[3] / 64), (unsigned long)(pa[3] % 64 * 100 / 64), (unsigned long)(pa[4] / 64),
           (unsigned long)(pa[4] % 64 * 100 / 64), (unsigned long)(pa[5] / 64), (unsigned long)(pa[5] % 64 * 100 / 64));
    printf("code fetch (X): 4096 iterations, CPU cycles each: from RAM %lu.%02lu, from flash (XIP cache) %lu.%02lu"
           " (cold %lu.%02lu) [%lu]\n",
           (unsigned long)(c[1][0] / 4096), (unsigned long)(c[1][0] % 4096 * 100 / 4096),
           (unsigned long)(c[1][1] / 4096), (unsigned long)(c[1][1] % 4096 * 100 / 4096),
           (unsigned long)(c[0][1] / 4096), (unsigned long)(c[0][1] % 4096 * 100 / 4096), (unsigned long)(y & 1));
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
           "  b load test (lines drawn 0-3 more times), W core 1 polls instead of sleeping (Q-28),\n"
           "  k what the screen on show costs to draw, line by line,\n"
           "  P the bus profile on / off, T the staging meters on / off, C core 1 held 2 s then s (Q-28),\n"
           "  U load a scene (tools/scene-bench.ps1), then k, H hold the main loop 100 ms (a test),\n"
           "  + / - the host clock out (GPIO 0, Q-13) a step faster / slower,\n"
           "  M test the PSRAM nothing uses (holds the main loop ~2.7 s; Elf idle),\n"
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
    case 'M': psram_test(); break;
    case '+': case '-':
        hostclk_step(c == '+' ? 1 : -1);
        card.clkout = hostclk_units();      // the register follows (SPEC §4.7)
        printf("host clock out: %lu Hz (clk_sys / %lu; CLKOUT %u)\n", (unsigned long)hostclk_hz(),
               (unsigned long)(clock_get_hz(clk_sys) / hostclk_hz()), card.clkout);
        break;
    case 'U': scene_load(); bench(); printf("scene done\n"); break;
    case 'c':               // (print first: a print can wait for USB, and that would count)
        printf("counters cleared\n");
        stdio_flush();
        bus_clear_stats();
        video_clear_stats();
        dvi_timing_clear();
        loop_max = loop_part_max[0] = loop_part_max[1] = loop_part_max[2] = 0;
        break;
    case 'P':               // the bus profile (s): costs the host ~80 CPU cycles a cycle when on
        bus_set_profile(!bus_profile());
        printf("bus profile %s\n", bus_profile() ? "on" : "off");
        break;
    case 'X': xbench(); break;
    case 'Y': bus_trace_dump(); break;
    case 'T':               // the staging meters (s): ~100 CPU cycles a bus cycle when on
        bus_set_meters(!bus_meters());
        printf("staging meters %s\n", bus_meters() ? "on" : "off");
        break;
    case 'C':               // Q-28: is core 1 in core 0's way? Core 1 stops drawing 2 s (core 0
        printf("core 1 held 2 s, then s\n");   // draws what it can: lines go late), then s
        stdio_flush();
        bus_clear_stats();
        video_hold = true;
        hold_until = make_timeout_time_ms(2000);
        break;
    case 'W':
        video_awake = !video_awake;
        printf("core 1 between lines: %s\n", video_awake ? "polls (awake)" : "sleeps (WFE, the default)");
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
    hostclk_init();         // first: on the Elf with A16 pulled, nothing runs without it
    psram_setup();
    bus_outputs_released();
    tusb_init();            // before stdio: it expects TinyUSB running (usb_descriptors.c)
    stdio_init_all();

    vdp_init(&card, vram, VRAM_SIZE, 0, CAPS, blit_scratch, sizeof blit_scratch, NULL, NULL);
    card.on_clkout = hostclk_set_units;   // SPEC §4.7: the host asks for its clock
    video_init(&card);
    bus_init(&card);        // the port switch, the bus PIO, the line doorbell
    dmaload_init();
    hostclk_measure_init(); // PIO1, beside bus_mon: HOSTCLK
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
    uint32_t measured_frame = 0;
    while (true) {
        if (video_hold && !is_nil_time(hold_until) && time_reached(hold_until)) {
            video_hold = false;                     // the C key's test is over
            hold_until = nil_time;
            status();
        }
        if (card.frames != measured_frame) {        // HOSTCLK, once a frame (SPEC §4.7)
            measured_frame = card.frames;
            card.host_hz = hostclk_measure();
        }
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
