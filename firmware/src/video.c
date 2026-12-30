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

// each slot a line's whole DMA block: the HSTX commands, then the pixels
static struct {
    uint32_t cmd[DVI_LINE_CMD_WORDS];
    uint16_t px[DVI_WIDTH];
} slot[NBUF] __attribute__((aligned(4)));
#define ring(i) (slot[i].px)
static volatile uint32_t done[NBUF];        // the ticket last rendered into each slot
static volatile uint32_t shown;             // the ticket being sent (starts at -1)
static uint32_t next;                       // the next ticket to claim (under the lock)
static spin_lock_t *lock;
static vdp_t *card;
static volatile uint32_t claimed[NBUF];     // the ticket last claimed for each slot,
static volatile uint8_t who[NBUF];          // and the core that did
// video_stats: [0], [1] by the rendering core; late[2]: lines nobody had claimed
static volatile uint32_t n_lines, n_drawn[2], n_late[3], max_cycles[2];
static volatile uint64_t sum_cycles[2];
// A load test (the console's b): each line drawn `burn` more times, over
// itself (the same pixels again: no RAM for a spare buffer), so both cores
// work as hard as a heavy picture whatever the host shows, and the bus can
// be checked under that load (Q-15)
static volatile uint32_t burn;
// Added to card->frames in the claim test. A frame's commit can be lost (core
// 0 held over a frame: service() moves the raster to the line, a frame
// short), and then no line could be claimed in time again: every line late
// until a restart (bench, 2026-12-27). At each frame's first line,
// card->frames + frame_off must be the frame shown + 1.
static volatile uint32_t frame_off, n_resyncs, n_skipped;

static const void *__not_in_flash_func(line_src)(uint32_t y) {
    uint32_t t = shown + 1;
    if (t % DVI_HEIGHT != y)                // (never: 480 visible lines a frame)
        t += (y + DVI_HEIGHT - t % DVI_HEIGHT) % DVI_HEIGHT;
    shown = t;
    n_lines++;
    if (y == 0) {
        uint32_t off = t / DVI_HEIGHT + 1 - card->frames;
        if (off != frame_off) {
            frame_off = off;
            n_resyncs++;
        }
    }
    if (done[t % NBUF] != t) {
        n_late[claimed[t % NBUF] == t ? who[t % NBUF] : 2]++;
        // Late: send the line above again if it was drawn (its slot is the
        // one renderers may not claim yet), not this slot's line of 8 ago
        if (done[(t - 1) % NBUF] == t - 1) return &slot[(t - 1) % NBUF];
    }
    return &slot[t % NBUF];
}

// Whether a ticket could be claimed now (the test under the lock below)
static inline bool claimable(uint32_t s, uint32_t t, uint32_t ahead) {
    if ((int32_t)(t - (s + 1)) < 0) t = s + 1;
    return !((int32_t)(t - (s + NBUF - 1)) >= 0 || (int32_t)(t - (s + ahead)) < 0 ||
             (int32_t)(t - DVI_HEIGHT * (card->frames + frame_off)) >= 0);
}

bool __not_in_flash_func(video_render_one)(uint32_t ahead) {
    // Both cores call this whenever they are idle, and in vertical blank
    // nothing can be claimed for 45 lines: taking the lock on every call
    // kept it busy enough that core 1, spinning for it with interrupts off,
    // held the DVI interrupt off for over a line (bench 2026-12-28: the
    // output restarted at DVI line 3-4, core 1 just past this lock). So look
    // first without it, and wait for it with interrupts on.
    if (!claimable(shown, next, ahead)) return false;
    uint32_t save;
    for (;;) {
        save = save_and_disable_interrupts();
        if (spin_try_lock_unsafe(lock)) break;
        restore_interrupts_from_disabled(save);
    }
    uint32_t s = shown, t = next;
    if ((int32_t)(t - (s + 1)) < 0) t = s + 1;              // fell behind: skip to the beam
    if ((int32_t)(t - (s + NBUF - 1)) >= 0 || (int32_t)(t - (s + ahead)) < 0 || (int32_t)(t - DVI_HEIGHT * (card->frames + frame_off)) >= 0) {
        spin_unlock(lock, save);
        return false;
    }
    next = t + 1;
    // The slot still being drawn for its ticket of 8 ago: that renderer was
    // held up over 6 lines (core 0 under a long bus burst, Q-28), and the line
    // went out late without it. Drawing over it would mix two lines; this one
    // is skipped (sent late too).
    if (claimed[t % NBUF] != done[t % NBUF]) {
        n_skipped++;
        spin_unlock(lock, save);
        return false;
    }
    uint core = get_core_num();
    who[t % NBUF] = (uint8_t)core;
    claimed[t % NBUF] = t;
    spin_unlock(lock, save);
    if (core == 0) core0_at = CORE0_RENDER;
    uint32_t c0 = m33_hw->dwt_cyccnt;
    vdp_render_565(card, t % DVI_HEIGHT, ring(t % NBUF));
    uint32_t c = m33_hw->dwt_cyccnt - c0;                   // (with core 0's interrupts in it)
    if (core == 0) core0_at = CORE0_IDLE;
    done[t % NBUF] = t;
    for (uint32_t k = burn; k; k--) vdp_render_565(card, t % DVI_HEIGHT, ring(t % NBUF));
    if (c > max_cycles[core]) max_cycles[core] = c;
    sum_cycles[core] += c;
    n_drawn[core]++;
    return true;
}

static void cycle_counter_on(void) {
    m33_hw->demcr |= M33_DEMCR_TRCENA_BITS;
    m33_hw->dwt_ctrl |= M33_DWT_CTRL_CYCCNTENA_BITS;
}

volatile bool video_hold, video_awake;

void video_core1_main(void (*tick)(uint32_t line)) {
    cycle_counter_on();
    dvi_start(line_src, tick);
    while (true)
        if ((video_hold || !video_render_one(0)) && !video_awake)
            __wfe();                        // the next DVI interrupt wakes us
}

void video_init(vdp_t *v) {
    card = v;
    shown = (uint32_t)-1;
    next = 0;
    for (int i = 0; i < NBUF; i++) {
        done[i] = claimed[i] = (uint32_t)-1;
        dvi_line_init(slot[i].cmd);
    }
    lock = spin_lock_init((uint)spin_lock_claim_unused(true));
    cycle_counter_on();
}

void video_stats(video_stats_t *s) {
    s->lines = n_lines;
    for (int i = 0; i < 2; i++) {
        s->drawn[i] = n_drawn[i];
        s->sum_cycles[i] = sum_cycles[i];
        s->max_cycles[i] = max_cycles[i];
        max_cycles[i] = 0;
    }
    for (int i = 0; i < 3; i++) s->late[i] = n_late[i];
    s->resyncs = n_resyncs;
    s->skipped = n_skipped;
}

void video_clear_stats(void) {
    n_lines = 0;
    for (int i = 0; i < 2; i++) {
        n_drawn[i] = max_cycles[i] = 0;
        sum_cycles[i] = 0;
    }
    for (int i = 0; i < 3; i++) n_late[i] = 0;
    n_skipped = 0;
}

void video_set_burn(uint32_t n) { burn = n; }
uint32_t video_burn(void) { return burn; }
