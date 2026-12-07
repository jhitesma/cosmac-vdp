// The picture: see video.h.
//
// Lines are numbered by tickets: ticket t is screen line t % 480 of frame
// t / 480, rendered into ring slot t % NBUF. The DMA interrupt sends ticket
// `shown`; a renderer may claim ticket t while t < shown + NBUF - 1 (the
// slot's last user has been sent), and a ticket of frame f only once the
// card has committed its registers for frame f: v->frames counts the line
// 480 events (the commit, §4.4), and the first comes before frame 0 is
// shown (the DVI output starts in vertical blank), so frame f needs
// v->frames > f. No line of a new frame is drawn with the old registers.
// Tickets and v->frames wrap together (mod 2^32); t % 480 doesn't, so once
// every 41 hours one frame is drawn a line out and line_src resyncs.
#include "video.h"

#include "hardware/structs/m33.h"
#include "hardware/sync.h"
#include "pico/multicore.h"
#include "pico.h"

#include "dvi.h"
#include "vdp_render.h"

#define NBUF 8

static uint16_t ring[NBUF][DVI_WIDTH] __attribute__((aligned(4)));
static volatile uint32_t done[NBUF];        // the ticket last rendered into each slot
static volatile uint32_t shown;             // the ticket being sent (starts at -1)
static uint32_t next;                       // the next ticket to claim (under the lock)
static spin_lock_t *lock;
static vdp_t *card;
static volatile uint32_t n_lines, n_late, n_core0, max_cycles;

static const void *__not_in_flash_func(line_src)(uint32_t y) {
    uint32_t t = shown + 1;
    if (t % DVI_HEIGHT != y)                // (never: 480 visible lines a frame)
        t += (y + DVI_HEIGHT - t % DVI_HEIGHT) % DVI_HEIGHT;
    shown = t;
    n_lines++;
    if (done[t % NBUF] != t) n_late++;
    return ring[t % NBUF];
}

bool __not_in_flash_func(video_render_one)(void) {
    uint32_t save = spin_lock_blocking(lock);
    uint32_t s = shown, t = next;
    if ((int32_t)(t - (s + 1)) < 0) t = s + 1;              // fell behind: skip to the beam
    if ((int32_t)(t - (s + NBUF - 1)) >= 0 || (int32_t)(t - DVI_HEIGHT * card->frames) >= 0) {
        spin_unlock(lock, save);
        return false;
    }
    next = t + 1;
    spin_unlock(lock, save);
    uint32_t c0 = m33_hw->dwt_cyccnt;
    vdp_render_565(card, t % DVI_HEIGHT, ring[t % NBUF]);
    uint32_t c = m33_hw->dwt_cyccnt - c0;
    done[t % NBUF] = t;
    if (c > max_cycles) max_cycles = c;                     // a race between cores only loses a sample
    if (get_core_num() == 0) n_core0++;
    return true;
}

static void cycle_counter_on(void) {
    m33_hw->demcr |= M33_DEMCR_TRCENA_BITS;
    m33_hw->dwt_ctrl |= M33_DWT_CTRL_CYCCNTENA_BITS;
}

void video_core1_main(void (*tick)(uint32_t line)) {
    cycle_counter_on();
    dvi_start(line_src, tick);
    while (true)
        if (!video_render_one())
            __wfe();                        // the next DVI interrupt wakes us
}

void video_init(vdp_t *v) {
    card = v;
    shown = (uint32_t)-1;
    next = 0;
    for (int i = 0; i < NBUF; i++) done[i] = (uint32_t)-1;
    lock = spin_lock_init((uint)spin_lock_claim_unused(true));
    cycle_counter_on();
}

void video_stats(video_stats_t *s) {
    s->lines = n_lines;
    s->late = n_late;
    s->core0 = n_core0;
    s->max_cycles = max_cycles;
    max_cycles = 0;
}
