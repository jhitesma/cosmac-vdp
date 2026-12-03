// COSMAC VDP bring-up test pattern (plain C, also built on the host by
// `make test` so the pattern can be checked without hardware).
#pragma once
#include <stdint.h>

// RGB332: bits 7-5 red, 4-2 green, 1-0 blue.
#define RGB332(r3, g3, b2) ((uint8_t)(((r3) << 5) | ((g3) << 2) | (b2)))

// Draw the full pattern into a width x height RGB332 buffer:
//   rows   0-159  eight colour bars: white yellow cyan green magenta red blue black
//   rows 160-415  all 256 RGB332 values, 16 x 16 cells, value = row * 16 + column
//   rows 416-447  1-pixel vertical lines (left half), 2-pixel lines (right half)
//   rows 448-479  red, green and blue ramps, one third of the width each
//   a 1-pixel white border on the outermost pixels
void pattern_draw(uint8_t *fb, int width, int height);

// Move the 32 x 32 "alive" box across the colour bars for frame number
// `frame`, restoring the bars it leaves. Call once per frame in vertical blank.
void pattern_animate(uint8_t *fb, int width, int height, uint32_t frame);
