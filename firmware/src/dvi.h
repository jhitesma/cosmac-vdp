// COSMAC VDP: 640 x 480 60 Hz DVI output on the RP2350's HSTX (GPIO 12-19).
#pragma once
#include <stdint.h>

#define DVI_WIDTH  640
#define DVI_HEIGHT 480

// Start scanning out `framebuf`: DVI_WIDTH * DVI_HEIGHT bytes of RGB332
// (bits 7-5 red, 4-2 green, 1-0 blue). The system clock must already be
// 126 MHz: clk_hstx follows clk_sys, and 126 MHz gives the exact 25.2 MHz
// pixel clock of 640 x 480 at 60 Hz.
void dvi_start(const uint8_t *framebuf);

// Frames started since dvi_start(). It increments when vertical blank begins,
// so after it changes there are 45 blank lines (about 1.4 ms) to draw in
// without tearing.
uint32_t dvi_frame_count(void);
