// Tektronix 4014 graphics from the Q terminal (experimental; SPEC §3.5,
// Q-24): the vector protocol the cosmacelf list already drives from 1802
// BASIC (xterm's -tn tek4014 speaks it too). Drawn into the card's own
// layers: L0 becomes a 640 x 480 1 bpp bitmap at VRAM 0x10000, phosphor
// green on black, L1 is turned off. No SDK calls (firmware/test/tek_test.c).
//
// Subset: GS graph mode (the first address after GS moves, the rest draw),
// US alpha mode (text at the beam, the card's 8 x 16 font), FS point plot,
// ESC FF clear and home, ESC ETX back to the text terminal (as xterm),
// CR / LF / BS in alpha mode. Addresses are the 4014's HiY LoY HiX LoX
// bytes (bytes may be left out as on the 4014; the 12-bit extra byte is
// accepted and its bits ignored). 1024 x 780 maps to 640 x 480. Other ESC
// sequences (CSI such as xterm's ESC [ ? 38 h, character sizes, line
// styles) are consumed.
#pragma once
#include <stdbool.h>
#include <stdint.h>

#include "vdp_core.h"

#define TEK_BASE 0x10000u       // the bitmap in VRAM (38,400 bytes)

typedef struct {
    vdp_t *v;
    bool on;                    // Tek mode: bytes are graphics
    int mode;                   // 0 alpha, 1 graph, 2 point
    bool dark;                  // the next graph address moves without drawing
    int esc;                    // 0 none, 1 after ESC, 2 in a CSI sequence
    char csi[8];                // a CSI's parameter bytes (ESC [ ? 38 h enters Tek mode)
    int ncsi;
    int last_tag;               // 1 Hi, 2 LoX, 3 LoY (address bytes)
    int hiy, loy, hix;
    int x, y;                   // the beam, Tek units (0-1023, 0-779 up)
    int ax, ay;                 // the alpha cursor, screen pixels (top left of a cell)
    uint32_t vectors;
    // tests: called for every drawn vector, in Tek units
    void (*on_vector)(void *ctx, int x0, int y0, int x1, int y1);
    void *ctx;
} tek_t;

void tek_init(tek_t *t, vdp_t *v);
// One byte from the serial line. Returns true if Tek consumed it; false:
// it is text for the ordinary terminal. GS or ESC FF (or ESC [ ? 38 h)
// enter Tek mode, which sets the card's layers (tek_layers); ESC ETX
// leaves it and restores the registers' power-on values.
bool tek_byte(tek_t *t, uint8_t b);
// Point the card's registers at the Tek bitmap (both shadow and active
// copies, so it shows at once). The caller keeps the bus side out
// meanwhile (firmware: interrupts off).
void tek_layers(tek_t *t);
