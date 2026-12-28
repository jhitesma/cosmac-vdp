// COSMAC VDP: 640 x 480 60 Hz DVI output on the RP2350's HSTX (GPIO 12-19).
#pragma once
#include <stdint.h>

#define DVI_WIDTH  640
#define DVI_HEIGHT 480

// Called from the DMA interrupt for each visible line y (0-479), just before
// it is sent: return its 640 RGB565 pixels (4-byte aligned), which must stay
// unchanged for the next line's time.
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
} dvi_timing_t;
void dvi_timing(dvi_timing_t *t);
void dvi_timing_clear(void);     // the longest gap starts again (the console's c)

// Frames started since dvi_start().
uint32_t dvi_frame_count(void);
