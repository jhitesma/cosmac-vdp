// The Q terminal's screen (SPEC §3.5): bytes from the host's Q go to ReGIS
// (ESC P p ... ESC \), Tektronix 4014 (GS, ESC FF, ...) or the text map, as
// a VT340 with a 4014 emulator would. ESC c resets it all. No SDK calls;
// model/qterm.js's QTerminal is the same, line for line.
#pragma once
#include <stdbool.h>
#include <stdint.h>

#include "regis.h"
#include "tek.h"
#include "vdp_core.h"

typedef struct {
    vdp_t *v;
    tek_t tek;
    regis_t regis;
    bool active, esc, in_regis;
    int dcs, dcs_param;
    void (*on_text)(void *ctx, uint8_t b);      // each text byte (a console)
    void *ctx;
    uint32_t bytes;
    uint32_t seen;                              // v->resets when last looked at
} screen_t;

void screen_init(screen_t *s, vdp_t *v);
void screen_byte(screen_t *s, uint8_t b);
void screen_reset(screen_t *s);
