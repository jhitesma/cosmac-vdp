// COSMAC VDP: 640 x 480 60 Hz DVI on the RP2350 HSTX, using its command
// expander and TMDS encoder, RGB565 pixels. Two DMA channels ping-pong
// scanlines into the HSTX FIFO; an interrupt reloads whichever channel just
// finished, asking the line source for each visible line's pixels and
// telling the tick function every line. Everything runs on the core that
// calls dvi_start (core 1 in the firmware).
//
// Derived from Raspberry Pi's pico-examples hstx/dvi_out_hstx_encoder
// (BSD-3-Clause, (c) 2024 Raspberry Pi (Trading) Ltd.).
//
// Pinout (Pico DVI Sock order, see bringup/BRINGUP.md):
//   GPIO12 D0+  GPIO13 D0-  GPIO14 CK+  GPIO15 CK-
//   GPIO16 D2+  GPIO17 D2-  GPIO18 D1+  GPIO19 D1-

#include "dvi.h"

#include "hardware/clocks.h"
#include "hardware/dma.h"
#include "hardware/gpio.h"
#include "hardware/irq.h"
#include "hardware/structs/bus_ctrl.h"
#include "hardware/structs/resets.h"
#include "hardware/structs/m33.h"
#include "hardware/structs/hstx_ctrl.h"
#include "hardware/structs/hstx_fifo.h"
#include "pico/platform.h"

// ---------------------------------------------------------------------------
// DVI constants

#define TMDS_CTRL_00 0x354u
#define TMDS_CTRL_01 0x0abu
#define TMDS_CTRL_10 0x154u
#define TMDS_CTRL_11 0x2abu

#define SYNC_V0_H0 (TMDS_CTRL_00 | (TMDS_CTRL_00 << 10) | (TMDS_CTRL_00 << 20))
#define SYNC_V0_H1 (TMDS_CTRL_01 | (TMDS_CTRL_00 << 10) | (TMDS_CTRL_00 << 20))
#define SYNC_V1_H0 (TMDS_CTRL_10 | (TMDS_CTRL_00 << 10) | (TMDS_CTRL_00 << 20))
#define SYNC_V1_H1 (TMDS_CTRL_11 | (TMDS_CTRL_00 << 10) | (TMDS_CTRL_00 << 20))

// 640 x 480 at 60 Hz (VESA DMT), negative sync polarities.
#define H_FRONT_PORCH   16
#define H_SYNC_WIDTH    96
#define H_BACK_PORCH    48
#define H_ACTIVE        DVI_WIDTH
#define V_FRONT_PORCH   10
#define V_SYNC_WIDTH    2
#define V_BACK_PORCH    33
#define V_ACTIVE        DVI_HEIGHT
#define V_TOTAL         (V_FRONT_PORCH + V_SYNC_WIDTH + V_BACK_PORCH + V_ACTIVE)
#define V_BLANK         (V_TOTAL - V_ACTIVE)

#define HSTX_CMD_RAW         (0x0u << 12)
#define HSTX_CMD_RAW_REPEAT  (0x1u << 12)
#define HSTX_CMD_TMDS        (0x2u << 12)
#define HSTX_CMD_TMDS_REPEAT (0x3u << 12)
#define HSTX_CMD_NOP         (0xfu << 12)

// ---------------------------------------------------------------------------
// Command lists, padded with NOPs so DMA does not ping-pong too quickly.

static uint32_t vblank_line_vsync_off[] = {
    HSTX_CMD_RAW_REPEAT | H_FRONT_PORCH, SYNC_V1_H1,
    HSTX_CMD_RAW_REPEAT | H_SYNC_WIDTH,  SYNC_V1_H0,
    HSTX_CMD_RAW_REPEAT | (H_BACK_PORCH + H_ACTIVE), SYNC_V1_H1,
    HSTX_CMD_NOP
};

static uint32_t vblank_line_vsync_on[] = {
    HSTX_CMD_RAW_REPEAT | H_FRONT_PORCH, SYNC_V0_H1,
    HSTX_CMD_RAW_REPEAT | H_SYNC_WIDTH,  SYNC_V0_H0,
    HSTX_CMD_RAW_REPEAT | (H_BACK_PORCH + H_ACTIVE), SYNC_V0_H1,
    HSTX_CMD_NOP
};

static uint32_t vactive_line[] = {
    HSTX_CMD_RAW_REPEAT | H_FRONT_PORCH, SYNC_V1_H1, HSTX_CMD_NOP,
    HSTX_CMD_RAW_REPEAT | H_SYNC_WIDTH,  SYNC_V1_H0, HSTX_CMD_NOP,
    HSTX_CMD_RAW_REPEAT | H_BACK_PORCH,  SYNC_V1_H1,
    HSTX_CMD_TMDS       | H_ACTIVE
};

// ---------------------------------------------------------------------------
// DMA

static uint dmach_ping, dmach_pong;
static bool dma_pong = false;
// A ping and a pong are queued at start, so the first interrupt queues the
// third scanline (zero-based 2).
static uint v_scanline = 2;
// In the active area each line takes two interrupts: command list, then pixels.
static bool vactive_cmdlist_posted = false;
static dvi_line_fn line_src;
static dvi_tick_fn tick;
static volatile uint32_t frames;

static void dvi_restart(uint32_t ints);

// Where core 1 was when each interrupt came (the exception frame's PC and
// LR): a late interrupt is taken as soon as interrupts are on again, so its
// PC is just past the code that held them off. Kept for the longest gap
// between two interrupts and for the last restart (Q-28).
static bool timed;                          // last_cyc is from this run
static volatile uint32_t last_cyc, gap_max, gap_line, gap_pc, gap_lr, restart_pc, restart_lr;
// The tight spot (Q-28, out2 at 6.46 MHz): in the active area the pixel
// channel is reloaded while the other sends the short command list (9
// words, the HSTX FIFO holding 8); this is how much of it was left then
// (the least since the last clear), with the FIFO's level and core 0's
// doing; and the same for the last restart, with the gap since the
// interrupt before.
volatile uint8_t core0_at;
static volatile uint32_t m_rem = ~0u, m_fifo, m_line, m_core0, m_gap, m_pc;
static volatile uint32_t r_gap, r_fifo, r_core0;

static void __scratch_x("") dma_irq_body(const uint32_t *frame);

// The entry: hand the stacked frame (MSP or PSP, from EXC_RETURN) to the body
static void __attribute__((naked, used)) __scratch_x("") dma_irq_handler(void) {
    __asm volatile(
        "tst lr, #4\n"
        "ite eq\n"
        "mrseq r0, msp\n"
        "mrsne r0, psp\n"
        "b dma_irq_body\n");
}

static void __attribute__((used)) __scratch_x("") dma_irq_body(const uint32_t *frame) {
    uint32_t now = m33_hw->dwt_cyccnt, gap = now - last_cyc;
    last_cyc = now;
    if (gap > gap_max && timed) {
        gap_max = gap;
        gap_line = v_scanline;
        gap_pc = frame[6];
        gap_lr = frame[5];
    }
    timed = true;
    uint ch_num = dma_pong ? dmach_pong : dmach_ping;
    uint32_t ints = dma_hw->ints0 & ((1u << dmach_ping) | (1u << dmach_pong));
    if (!ints) return;
    uint32_t fifo = hstx_fifo_hw->stat & HSTX_FIFO_STAT_LEVEL_BITS;
    if (ints != 1u << ch_num) {
        r_gap = gap;
        r_fifo = fifo;
        r_core0 = core0_at;
        restart_pc = frame[6];
        restart_lr = frame[5];
        // Out of step: both channels done (this interrupt came over a whole
        // block late, and the chain has restarted the one not yet reloaded,
        // sending what follows its list), or the other one done instead.
        // Left alone the toggle stays wrong and every reload lands on the
        // running channel: lines too short, no picture until a reboot
        // (bench 2026-12-28, 167 frames a second). Start again cleanly.
        dvi_restart(ints);
        return;
    }
    if (vactive_cmdlist_posted && v_scanline >= V_BLANK) {    // pixels next, the list running
        uint32_t rem = dma_hw->ch[dma_pong ? dmach_ping : dmach_pong].transfer_count & 0x0fffffffu;
        if (rem < m_rem || (rem == m_rem && fifo < m_fifo)) {
            m_rem = rem;
            m_fifo = fifo;
            m_line = v_scanline;
            m_core0 = core0_at;
            m_gap = gap;
            m_pc = frame[6];
        }
    }
    dma_channel_hw_t *ch = &dma_hw->ch[ch_num];
    dma_hw->intr = 1u << ch_num;
    dma_pong = !dma_pong;

    if (v_scanline >= V_FRONT_PORCH && v_scanline < V_FRONT_PORCH + V_SYNC_WIDTH) {
        ch->read_addr = (uintptr_t)vblank_line_vsync_on;
        ch->transfer_count = count_of(vblank_line_vsync_on);
    } else if (v_scanline < V_BLANK) {
        ch->read_addr = (uintptr_t)vblank_line_vsync_off;
        ch->transfer_count = count_of(vblank_line_vsync_off);
    } else if (!vactive_cmdlist_posted) {
        ch->read_addr = (uintptr_t)vactive_line;
        ch->transfer_count = count_of(vactive_line);
        vactive_cmdlist_posted = true;
    } else {
        ch->read_addr = (uintptr_t)line_src(v_scanline - V_BLANK);
        ch->transfer_count = H_ACTIVE * 2 / sizeof(uint32_t);
        vactive_cmdlist_posted = false;
    }

    if (!vactive_cmdlist_posted) {
        v_scanline = (v_scanline + 1) % V_TOTAL;
        if (v_scanline == 0)
            frames++;
        // in the card's numbering: 0-479 visible, 480-524 blank (SPEC §2.3)
        tick((v_scanline + V_TOTAL - V_BLANK) % V_TOTAL);
    }
}

uint32_t dvi_frame_count(void) {
    return frames;
}

// ---------------------------------------------------------------------------

static void hstx_setup(void) {
    // TMDS encoder, RGB565 in each halfword: red bits 15-11 (lane 2,
    // rotate right 8 to bits 7-3), green 10-5 (lane 1, right 3 to 7-2),
    // blue 4-0 (lane 0, right 29 = left 3 to 7-3). NBITS fields hold
    // bits - 1.
    hstx_ctrl_hw->expand_tmds =
        4  << HSTX_CTRL_EXPAND_TMDS_L2_NBITS_LSB |
        8  << HSTX_CTRL_EXPAND_TMDS_L2_ROT_LSB   |
        5  << HSTX_CTRL_EXPAND_TMDS_L1_NBITS_LSB |
        3  << HSTX_CTRL_EXPAND_TMDS_L1_ROT_LSB   |
        4  << HSTX_CTRL_EXPAND_TMDS_L0_NBITS_LSB |
        29 << HSTX_CTRL_EXPAND_TMDS_L0_ROT_LSB;

    // Pixels arrive as two 16-bit halves per word, low half first; control
    // symbols (RAW) are a whole word.
    hstx_ctrl_hw->expand_shift =
        2 << HSTX_CTRL_EXPAND_SHIFT_ENC_N_SHIFTS_LSB |
        16 << HSTX_CTRL_EXPAND_SHIFT_ENC_SHIFT_LSB |
        1 << HSTX_CTRL_EXPAND_SHIFT_RAW_N_SHIFTS_LSB |
        0 << HSTX_CTRL_EXPAND_SHIFT_RAW_SHIFT_LSB;

    // Serialiser: clock period 5 HSTX cycles, pop the expander every 5,
    // shift 2 bits per cycle (DDR). clk_hstx must be 126 MHz (main.c): 252
    // Mbit/s per lane, a 25.2 MHz pixel clock.
    hstx_ctrl_hw->csr = 0;
    hstx_ctrl_hw->csr =
        HSTX_CTRL_CSR_EXPAND_EN_BITS |
        5u << HSTX_CTRL_CSR_CLKDIV_LSB |
        5u << HSTX_CTRL_CSR_N_SHIFTS_LSB |
        2u << HSTX_CTRL_CSR_SHIFT_LSB |
        HSTX_CTRL_CSR_EN_BITS;

    // HSTX outputs 0-7 are GPIO 12-19. Clock pair on outputs 2/3.
    hstx_ctrl_hw->bit[2] = HSTX_CTRL_BIT0_CLK_BITS;
    hstx_ctrl_hw->bit[3] = HSTX_CTRL_BIT0_CLK_BITS | HSTX_CTRL_BIT0_INV_BITS;
    static const int lane_to_output_bit[3] = {0, 6, 4};
    for (uint lane = 0; lane < 3; ++lane) {
        int bit = lane_to_output_bit[lane];
        // Even bits in the first half of each HSTX cycle, odd in the second.
        uint32_t sel = (lane * 10    ) << HSTX_CTRL_BIT0_SEL_P_LSB |
                       (lane * 10 + 1) << HSTX_CTRL_BIT0_SEL_N_LSB;
        hstx_ctrl_hw->bit[bit    ] = sel;
        hstx_ctrl_hw->bit[bit + 1] = sel | HSTX_CTRL_BIT0_INV_BITS;
    }
}

// Both channels queued with a blank line, the count at the frame's third
// line (the first interrupt queues line 2)
static void dma_setup(void) {
    dma_channel_config c = dma_channel_get_default_config(dmach_ping);
    channel_config_set_chain_to(&c, dmach_pong);
    channel_config_set_dreq(&c, DREQ_HSTX);
    dma_channel_configure(dmach_ping, &c, &hstx_fifo_hw->fifo,
                          vblank_line_vsync_off, count_of(vblank_line_vsync_off), false);
    c = dma_channel_get_default_config(dmach_pong);
    channel_config_set_chain_to(&c, dmach_ping);
    channel_config_set_dreq(&c, DREQ_HSTX);
    dma_channel_configure(dmach_pong, &c, &hstx_fifo_hw->fifo,
                          vblank_line_vsync_off, count_of(vblank_line_vsync_off), false);

    dma_pong = false;
    v_scanline = 2;
    vactive_cmdlist_posted = false;
}

static volatile uint32_t restarts, restart_line, restart_ints;

static void __not_in_flash_func(dvi_restart)(uint32_t ints) {
    uint32_t mask = (1u << dmach_ping) | (1u << dmach_pong);
    restarts++;
    timed = false;
    restart_line = v_scanline;
    restart_ints = (ints & 1u << dmach_ping ? 1 : 0) | (ints & 1u << dmach_pong ? 2 : 0) | (dma_pong ? 4 : 0);
    // Chains off first, so an abort can't start the other channel
    hw_clear_bits(&dma_hw->ch[dmach_ping].al1_ctrl, DMA_CH0_CTRL_TRIG_EN_BITS);
    hw_clear_bits(&dma_hw->ch[dmach_pong].al1_ctrl, DMA_CH0_CTRL_TRIG_EN_BITS);
    dma_hw->abort = mask;
    while (dma_hw->abort & mask) tight_loop_contents();
    dma_hw->intr = mask;
    // The HSTX holds a part-sent command and words of the bad lists: reset
    // it (EN low alone neither empties the FIFO nor the command expander)
    hw_set_bits(&resets_hw->reset, RESETS_RESET_HSTX_BITS);
    hw_clear_bits(&resets_hw->reset, RESETS_RESET_HSTX_BITS);
    while (!(resets_hw->reset_done & RESETS_RESET_HSTX_BITS)) tight_loop_contents();
    hstx_setup();
    dma_setup();
    dma_channel_start(dmach_ping);
}

void dvi_timing(dvi_timing_t *t) {
    t->gap_us = gap_max / (clock_get_hz(clk_sys) / 1000000);
    t->gap_line = gap_line;
    t->gap_pc = gap_pc;
    t->gap_lr = gap_lr;
    t->restart_pc = restart_pc;
    t->restart_lr = restart_lr;
    uint32_t mhz = clock_get_hz(clk_sys) / 1000000;
    t->m_rem = m_rem;
    t->m_fifo = m_fifo;
    t->m_line = m_line;
    t->m_core0 = m_core0;
    t->m_gap_us = m_gap / mhz;
    t->m_pc = m_pc;
    t->r_gap_us = r_gap / mhz;
    t->r_fifo = r_fifo;
    t->r_core0 = r_core0;
}

void dvi_timing_clear(void) {
    gap_max = 0;
    m_rem = ~0u;
}

uint32_t dvi_restarts(uint32_t *line, uint32_t *how) {
    if (line) *line = restart_line;
    if (how) *how = restart_ints;
    return restarts;
}

void dvi_start(dvi_line_fn src, dvi_tick_fn tick_fn) {
    line_src = src;
    tick = tick_fn;

    hstx_setup();
    for (int i = 12; i <= 19; ++i)
        gpio_set_function(i, GPIO_FUNC_HSTX);

    dmach_ping = dma_claim_unused_channel(true);
    dmach_pong = dma_claim_unused_channel(true);
    dma_setup();

    uint32_t mask = (1u << dmach_ping) | (1u << dmach_pong);
    dma_hw->ints0 = mask;
    dma_hw->inte0 = mask;
    irq_set_exclusive_handler(DMA_IRQ_0, dma_irq_handler);
    irq_set_enabled(DMA_IRQ_0, true);

    bus_ctrl_hw->priority = BUSCTRL_BUS_PRIORITY_DMA_W_BITS | BUSCTRL_BUS_PRIORITY_DMA_R_BITS;

    dma_channel_start(dmach_ping);
}
