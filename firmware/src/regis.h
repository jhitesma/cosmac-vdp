// ReGIS graphics on the card (SPEC §3.5, experimental): a line-for-line C
// port of model/regis.js, which has the commentary. make test draws the same
// scripts and the same 1802 program with both and compares the frames byte
// for byte. No SDK calls.
#pragma once
#include <stdbool.h>
#include <stdint.h>

#include "vdp_core.h"

#define REGIS_BASE 0x10000u
#define REGIS_PAL 0xF0
#define REGIS_FILL_MAX 1024
#define REGIS_CURVE_MAX 64
#define REGIS_MACRO_BYTES 10000

typedef struct { int mode, fg, pat, plen, pmul, neg, pvm, planes; } regis_write_t;
typedef struct { int uw, uh, dw, dh, sx, sy; } regis_text_t;
typedef struct { int16_t x, y; } regis_pt_t;

typedef struct regis {
    vdp_t *v;
    bool shown;
    void (*on_show)(void *ctx);
    void *ctx;
    int map[16][3];
    int ax0, ay0, ax1, ay1;
    int x, y, bg;
    regis_write_t wr, saved;
    bool has_saved;
    regis_text_t text, text_saved;
    bool has_text_saved;
    int stack[16][3], nstack;
    int cmd, st, depth, q;
    bool has_arc, centre;
    int arc;
    bool curve_on, curve_closed;
    int curve_x0, curve_y0, ncurve;
    int32_t curve[REGIS_CURVE_MAX][2];
    bool fill_on;
    int nfill;
    int16_t fill[REGIS_FILL_MAX][2];
    int pat_idx, nest, macro_name, text_x;
    uint8_t pool[REGIS_MACRO_BYTES];
    int mac_off[26], mac_len[26], mac_used;
    int nbuf;
    uint8_t buf[REGIS_MACRO_BYTES];
    uint8_t grp[4096], fillgrp[4096];
} regis_t;

void regis_init(regis_t *r, vdp_t *v);
void regis_reset(regis_t *r);           // RIS: all but the layers
void regis_byte(regis_t *r, uint8_t b);
void regis_enter(regis_t *r, int param);
void regis_leave(regis_t *r);
void regis_hls(int hd, int l, int s, int rgb[3]);
