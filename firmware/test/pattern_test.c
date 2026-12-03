// Host test for the COSMAC VDP bring-up pattern. Builds with any C compiler;
// `make test` runs it. Writes the pattern (with the box at frame 40) as a
// binary PPM to argv[1] if given.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "../src/pattern.h"

#define W 640
#define H 480

static int fails;
#define CHECK(cond, ...) do { if (cond) printf("ok   " __VA_ARGS__); \
    else { printf("FAIL " __VA_ARGS__); fails++; } printf("\n"); } while (0)

int main(int argc, char **argv) {
    static uint8_t fb[W * H], ref[W * H];
    pattern_draw(ref, W, H);

    // Border, bars, grid, lines, ramps.
    int border_ok = 1;
    for (int x = 0; x < W; x++)
        border_ok &= ref[x] == 0xff && ref[(H - 1) * W + x] == 0xff;
    for (int y = 0; y < H; y++)
        border_ok &= ref[y * W] == 0xff && ref[y * W + W - 1] == 0xff;
    CHECK(border_ok, "1-pixel white border");

    static const uint8_t bars[8] = {0xff, 0xfc, 0x1f, 0x1c, 0xe3, 0xe0, 0x03, 0x00};
    int bars_ok = 1;
    for (int b = 0; b < 8; b++)
        bars_ok &= ref[80 * W + b * 80 + 40] == bars[b];
    CHECK(bars_ok, "colour bars white yellow cyan green magenta red blue black");

    int grid_ok = 1;
    for (int v = 0; v < 256; v++) {
        int x = (v % 16) * 40 + 20, y = 160 + (v / 16) * 16 + 8;
        grid_ok &= ref[y * W + x] == v;
    }
    CHECK(grid_ok, "all 256 colours in the grid, value = row * 16 + column");

    CHECK(ref[430 * W + 10] != ref[430 * W + 11] && ref[430 * W + 400] == ref[430 * W + 401]
          && ref[430 * W + 401] != ref[430 * W + 402], "1- and 2-pixel line bands");
    CHECK(ref[460 * W + 2] == 0x00 && ref[460 * W + 210] == 0xe0 && ref[460 * W + 425] == 0x1c
          && ref[460 * W + 637] == 0x03, "red, green and blue ramps");

    // Animate 600 frames (10 s, several bounces); only the box may differ.
    memcpy(fb, ref, sizeof fb);
    int restore_ok = 1, inside_ok = 1;
    for (uint32_t f = 0; f < 600; f++) {
        pattern_animate(fb, W, H, f);
        int diff = 0, outside = 0;
        for (int i = 0; i < W * H; i++)
            if (fb[i] != ref[i]) {
                diff++;
                int y = i / W;
                if (y < 64 || y >= 96) outside = 1;
            }
        restore_ok &= !outside;
        inside_ok &= diff > 0 && diff <= 32 * 32;
    }
    CHECK(restore_ok, "box stays in rows 64-95 and the bars are restored behind it");
    CHECK(inside_ok, "box drawn every frame, never wider than 32 x 32");

    if (argc > 1) {
        memcpy(fb, ref, sizeof fb);
        for (uint32_t f = 0; f <= 40; f++)
            pattern_animate(fb, W, H, f);
        FILE *out = fopen(argv[1], "wb");
        if (!out) { perror(argv[1]); return 1; }
        fprintf(out, "P6\n%d %d\n255\n", W, H);
        for (int i = 0; i < W * H; i++) {
            uint8_t p = fb[i];
            uint8_t rgb[3] = {(uint8_t)((p >> 5) * 255 / 7), (uint8_t)(((p >> 2) & 7) * 255 / 7),
                              (uint8_t)((p & 3) * 255 / 3)};
            fwrite(rgb, 1, 3, out);
        }
        fclose(out);
    }

    printf(fails ? "FAILED %d\n" : "ALL PASS\n", fails);
    return fails != 0;
}
