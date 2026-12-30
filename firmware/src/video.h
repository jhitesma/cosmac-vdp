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

// Either core: render the next line if one is due and at least `ahead`
// lines ahead of the one being sent (1 = the next); false if none is.
// Core 1 passes 0; core 0 VIDEO_CORE0_AHEAD. At 3 (lines it had two line
// times to draw, as the bus service interrupts it) core 0 sat out exactly
// when core 1 fell behind: on out2 the beam passed 167k lines nobody had
// claimed. At 1 it takes any line core 1 hasn't (Q-27).
#define VIDEO_CORE0_AHEAD 1
bool video_render_one(uint32_t ahead);

typedef struct {
    uint32_t lines;         // lines sent
    uint32_t drawn[2];      // lines rendered by core 0, core 1
    // Lines sent before they were rendered (a stale line showed): claimed by
    // core 0 (drawn too slowly: its interrupts), by core 1 (the picture costs
    // more than the two cores have), by nobody ([2]: the frame's commit came
    // late, or both cores were busy elsewhere)
    uint32_t late[3];
    uint32_t resyncs;       // frame count put right at a frame's top (a lost commit; since boot)
    uint32_t skipped;       // lines not drawn: their slot still being drawn 8 lines before
    // each core's slowest line since the last call, in clk_sys cycles, with
    // whatever interrupted it
    uint32_t max_cycles[2];
    uint64_t sum_cycles[2]; // and all its lines' together (the average: / drawn)
} video_stats_t;
void video_stats(video_stats_t *s);
void video_clear_stats(void);     // the counters back to 0 (a race with the DVI interrupt loses a count)
// Load test: each line drawn n more times (over itself; 0 = off).
// The line times above leave the extra drawing out.
void video_set_burn(uint32_t n);
uint32_t video_burn(void);

// Core 1 draws no lines while set (the console's draw-cost benchmark: to
// see what core 0's drawing costs with core 1 not drawing at the same time).
extern volatile bool video_hold;
// Core 1 polls for work instead of sleeping in WFE between lines (the
// console's W; Q-28: the DVI interrupt comes over a line late while core 1
// sleeps, cause not found)
extern volatile bool video_awake;
