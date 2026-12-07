// COSMAC VDP: the picture. The DVI output (dvi.c) asks for each visible line
// just before it is sent; the lines come from a ring of NBUF buffers that
// both cores fill ahead of the beam with the fast renderer (vdp_render.c),
// from the card's state as it is then. So host writes show within a few
// lines, as on the reference model, which draws each line at its start
// (Q-12).
#pragma once
#include <stdbool.h>
#include <stdint.h>

#include "vdp_core.h"

// Core 0, first: the card whose state is drawn.
void video_init(vdp_t *v);
// Core 1: start the DVI output (its interrupt on core 1) and render
// forever. tick is called every line from that interrupt (dvi.h).
void video_core1_main(void (*tick)(uint32_t line));

// Either core: render the next line if one is due; false if none is.
bool video_render_one(void);

typedef struct {
    uint32_t lines;         // lines sent
    uint32_t late;          // lines sent before they were rendered (a stale line showed)
    uint32_t core0;         // lines rendered by core 0
    uint32_t max_cycles;    // the slowest line's render time, in clk_sys cycles
} video_stats_t;
void video_stats(video_stats_t *s);
