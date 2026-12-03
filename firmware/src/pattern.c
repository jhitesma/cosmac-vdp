// COSMAC VDP bring-up test pattern. See pattern.h for the layout.
#include "pattern.h"

#define BARS_H   160
#define GRID_Y   160
#define GRID_H   256
#define LINES_Y  416
#define RAMPS_Y  448
#define BOX      32

static const uint8_t bars[8] = {
    RGB332(7, 7, 3),   // white
    RGB332(7, 7, 0),   // yellow
    RGB332(0, 7, 3),   // cyan
    RGB332(0, 7, 0),   // green
    RGB332(7, 0, 3),   // magenta
    RGB332(7, 0, 0),   // red
    RGB332(0, 0, 3),   // blue
    RGB332(0, 0, 0),   // black
};

static uint8_t base_pixel(int x, int y, int w, int h) {
    if (x == 0 || y == 0 || x == w - 1 || y == h - 1)
        return RGB332(7, 7, 3);
    if (y < BARS_H)
        return bars[x * 8 / w];
    if (y < GRID_Y + GRID_H) {
        int row = (y - GRID_Y) * 16 / GRID_H, col = x * 16 / w;
        return (uint8_t)(row * 16 + col);
    }
    if (y < RAMPS_Y) {
        int period = x < w / 2 ? 1 : 2;
        return ((x / period) & 1) ? RGB332(0, 0, 0) : RGB332(7, 7, 3);
    }
    int third = w / 3, part = x / third;
    if (part > 2) part = 2;
    int pos = x - part * third;
    if (part == 0) return RGB332(pos * 8 / third, 0, 0);
    if (part == 1) return RGB332(0, pos * 8 / third, 0);
    return RGB332(0, 0, pos * 4 / third);
}

void pattern_draw(uint8_t *fb, int width, int height) {
    for (int y = 0; y < height; y++)
        for (int x = 0; x < width; x++)
            fb[y * width + x] = base_pixel(x, y, width, height);
}

static int box_x(uint32_t frame, int width) {
    // Bounce between the borders, 4 pixels a frame.
    int span = width - 2 - BOX;
    int p = (int)((frame * 4) % (uint32_t)(2 * span));
    return 1 + (p < span ? p : 2 * span - p);
}

void pattern_animate(uint8_t *fb, int width, int height, uint32_t frame) {
    const int y0 = (BARS_H - BOX) / 2;
    if (frame > 0) {
        int old = box_x(frame - 1, width);
        for (int y = y0; y < y0 + BOX; y++)
            for (int x = old; x < old + BOX; x++)
                fb[y * width + x] = base_pixel(x, y, width, height);
    }
    int nx = box_x(frame, width);
    for (int y = y0; y < y0 + BOX; y++)
        for (int x = nx; x < nx + BOX; x++) {
            int edge = y == y0 || y == y0 + BOX - 1 || x == nx || x == nx + BOX - 1;
            fb[y * width + x] = edge ? RGB332(0, 0, 0) : RGB332(7, 7, 3);
        }
}
