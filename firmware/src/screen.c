// The Q terminal's screen: see screen.h.
#include "screen.h"

#include "qlock.h"
#include "term.h"

static void over_picture(void *ctx) { term_over_picture(((screen_t *)ctx)->v); }

void screen_init(screen_t *s, vdp_t *v) {
    s->v = v;
    tek_init(&s->tek, v);
    regis_init(&s->regis, v);
    s->regis.on_show = over_picture;
    s->regis.ctx = s;
    s->active = s->esc = s->in_regis = false;
    s->dcs = s->dcs_param = 0;
    s->bytes = 0;
    s->seen = v->resets;
}

// The terminal's state after a reset (SPEC §3.5): ESC c, or a register
// reset from outside (CTRL.RESET, /CLEAR, the console's r).
static void forget(screen_t *s) {
    regis_reset(&s->regis);
    s->regis.shown = false;
    s->tek.on = false;
    term_set_attr(0x47);
    s->active = false;
    s->in_regis = false;
    s->dcs = 0;
    s->esc = false;
}

void screen_reset(screen_t *s) {
    uint32_t k = qlock();
    vdp_reset(s->v);
    qunlock(k);
    forget(s);
}

static void other(screen_t *s, uint8_t b) {
    bool was_tek = s->tek.on;
    bool graphics = tek_byte(&s->tek, b);
    if (was_tek && !s->tek.on) s->active = false;
    if (graphics) return;
    if (!s->active) {
        s->active = true;
        term_init(s->v);
    }
    term_putc((char)b);
    if (s->on_text) s->on_text(s->ctx, b);
}

static void route(screen_t *s, uint8_t b);

void screen_byte(screen_t *s, uint8_t b) {
    if (s->v->resets != s->seen) forget(s);     // reset from outside since the last byte
    route(s, b);
    s->seen = s->v->resets;                     // the terminal's own (ESC c, ESC ETX) don't count
}

static void route(screen_t *s, uint8_t b) {
    QWORK(200);
    s->bytes++;
    if (s->dcs == 1) {                          // ESC P params ... final
        if (b >= 48 && b <= 57) { s->dcs_param = s->dcs_param * 10 + b - 48; return; }
        if (b == 59) return;
        if (b >= 0x40 && b <= 0x7E) {
            s->dcs = 0;
            if (b == 0x70) { s->in_regis = true; regis_enter(&s->regis, s->dcs_param); }
            else s->dcs = 2;
        }
        return;
    }
    if (s->esc) {
        s->esc = false;
        if (b == 0x50) { s->dcs = 1; s->dcs_param = 0; return; }
        if (b == 0x5C) {
            if (s->in_regis) { regis_leave(&s->regis); s->in_regis = false; }
            s->dcs = 0;
            return;
        }
        if (b == 0x63) { screen_reset(s); return; }
        if (s->dcs == 2 || s->in_regis) return;
        tek_byte(&s->tek, 0x1B);
        other(s, b);
        return;
    }
    if (b == 0x1B) { s->esc = true; return; }
    if (s->dcs == 2) return;
    if (s->in_regis) { regis_byte(&s->regis, b); return; }
    other(s, b);
}
