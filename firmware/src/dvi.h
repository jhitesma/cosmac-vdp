// COSMAC VDP: 640 x 480 60 Hz DVI output on the RP2350's HSTX (GPIO 12-19).
#pragma once
#include <stdint.h>

#define DVI_WIDTH  640
#define DVI_HEIGHT 480

// Each visible line is sent as one DMA block: DVI_LINE_CMD_WORDS words of
// HSTX commands (the line's sync and porches, filled once by
// dvi_line_init), then its 640 RGB565 pixels (Q-28: sent as two blocks,
// the interrupt had ~1 us to reload the pixels' channel, and a DMA held up
// that long, as in a DMA load from PSRAM, restarted the output).
#define DVI_LINE_CMD_WORDS 9
void dvi_line_init(uint32_t *cmd);
// Called from the DMA interrupt for each visible line y (0-479), just before
// it is sent: return the line's block (4-byte aligned: the command words,
// the pixels right after them), which must stay unchanged for the next line's time.
typedef const void *(*dvi_line_fn)(uint32_t y);
// Called from the same interrupt as each line starts: the line in the
// card's numbering (SPEC §2.3: 0-479 visible, 480 the start of vertical
// blank, ... 524).
typedef void (*dvi_tick_fn)(uint32_t line);

// Start the output, with its DMA interrupt on the calling core. clk_hstx
// must already be 126 MHz: 5 x 25.2 MHz, the pixel clock of 640 x 480 at 60
// Hz (SPEC §2.3: the v1 card's clock; the standard's 25.175 MHz is 0.1 % slower).
void dvi_start(dvi_line_fn src, dvi_tick_fn tick);

// Times the output fell out of step and was started again at a frame
// (the DMA interrupt a whole block late); the last one's line (the DVI's
// numbering, 0 = the front porch) and channels (bit 0 ping done, 1 pong
// done, 2 pong expected).
uint32_t dvi_restarts(uint32_t *line, uint32_t *how);

// The DMA interrupt's timing (Q-28): the longest time between two of its
// interrupts since the last clear (normally a line, 31.7 us), the DVI line it came
// at and where core 1 was then (the PC and LR it interrupted); and where
// core 1 was at the last restart.
typedef struct {
    uint32_t gap_us, gap_line, gap_pc, gap_lr, restart_pc, restart_lr;
    // the least of the running line's block left when the interrupt came
    // (words of DVI_LINE_CMD_WORDS + 320; ~0 none yet), the HSTX FIFO's level then, the
    // line, core 0's doing (core0_at), the gap since the interrupt before
    // and core 1's PC; at the last restart: the gap, FIFO level, core 0
    uint32_t m_rem, m_fifo, m_line, m_core0, m_gap_us, m_pc, r_gap_us, r_fifo, r_core0;
} dvi_timing_t;
// What core 0 is doing, set by it (CORE0_*), read at the DVI interrupt
enum { CORE0_IDLE, CORE0_BUS, CORE0_BELL, CORE0_BLIT, CORE0_RENDER, CORE0_SERVICE, CORE0_RESCUE };
extern volatile uint8_t core0_at;
void dvi_timing(dvi_timing_t *t);
void dvi_timing_clear(void);     // the longest gap starts again (the console's c)

// Frames started since dvi_start().
uint32_t dvi_frame_count(void);
