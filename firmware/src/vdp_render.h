// COSMAC VDP: the fast line renderer. The same picture as the core's
// reference renderer (vdp_core.c render_line, a port of model/vdp.js), drawn
// in spans: the backdrop, then L0 unless an opaque L1 hides it, then L1,
// each layer fetched once per layer pixel and widened by its scale.
// make test checks it against the reference line by line over the
// conformance programs and demos, and over random layer setups
// (firmware/test/vdp_render_test.c).
//
// Both read the active registers, VRAM and the palette as they are while
// the line is drawn, so a line can be drawn on another core while the bus
// side writes (the result is that of some moment during the drawing, as
// on any card that races the beam).
#pragma once
#include "vdp_core.h"

// Screen line sy (0-479) as 640 palette indices.
void vdp_render_idx(const vdp_t *v, uint32_t sy, uint8_t *out);
// Screen line sy as 640 RGB565 pixels, through v->pal565.
void vdp_render_565(const vdp_t *v, uint32_t sy, uint16_t *out);
// The same with only some layers (bit 0 L0, bit 1 L1; 0 the backdrop
// alone): the console's draw-cost benchmark, to see what each one costs.
void vdp_render_565_layers(const vdp_t *v, uint32_t sy, uint16_t *out, uint32_t layers);
