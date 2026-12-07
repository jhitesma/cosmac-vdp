// The Q terminal on the RP2350 (see qterm_rp.h). Q is PIN_LDR_Q, the same
// input the loader reads: the loader only samples it during a load.
#include "qterm_rp.h"

#include <stdio.h>

#include "hardware/gpio.h"
#include "hardware/sync.h"
#include "hardware/timer.h"

#include "pins.h"
#include "qterm.h"
#include "screen.h"
#include "term.h"

#define RING 1024                       // edges: about 100 characters at 4800 baud (50 at 9600) while a fill runs

static volatile uint32_t ring_t[RING];
static volatile uint8_t ring_l[RING];
static volatile uint32_t head, tail, peak;
static qterm_t q;
static screen_t screen;
static bool active, was_tek, was_regis;

static void on_edge(uint gpio, uint32_t events) {
    if (gpio != PIN_LDR_Q) return;
    uint32_t t = time_us_32();
    // both edges at once (a pulse shorter than the interrupt latency): skip it
    if ((events & GPIO_IRQ_EDGE_RISE) && (events & GPIO_IRQ_EDGE_FALL)) return;
    uint32_t h = head;
    if (h - tail >= RING) return;       // full: drop (the decoder will see a framing error)
    ring_t[h % RING] = t;
    ring_l[h % RING] = (events & GPIO_IRQ_EDGE_RISE) ? 1 : 0;
    head = h + 1;
    if (h + 1 - tail > peak) peak = h + 1 - tail;
}

static void console(void *ctx, uint8_t b) {
    (void)ctx;
    active = true;
    putchar(b);
}

void qterm_rp_init(vdp_t *v) {
    screen_init(&screen, v);
    screen.on_text = console;
    qterm_init(&q, QTERM_BAUD_DEFAULT);
    gpio_set_irq_enabled_with_callback(PIN_LDR_Q, GPIO_IRQ_EDGE_RISE | GPIO_IRQ_EDGE_FALL, true, on_edge);
}

static void emit(const uint8_t *b, int n) {
    for (int i = 0; i < n; i++) {
        // ReGIS, Tektronix 4014 or text (screen.c), with interrupts on: a
        // fill can take tens of ms, and Q's edges must keep their times
        // meanwhile; its register writes hold the bus side off (qlock.h)
        screen_byte(&screen, b[i]);
        if (screen.tek.on != was_tek) {
            was_tek = screen.tek.on;
            printf(was_tek ? "\n[Tektronix 4014 graphics]\n" : "\n[text]\n");
        }
        if (screen.in_regis != was_regis) {
            was_regis = screen.in_regis;
            printf(was_regis ? "\n[ReGIS graphics, %lu baud]\n" : "\n[text]\n", (unsigned long)qterm_baud(&q));
        }
    }
}

void qterm_rp_task(void) {
    uint8_t b[16];
    // the time first: any edge before it is in the ring by now (the
    // interrupt stamps its own time, later than the edge)
    uint32_t now = time_us_32();
    while (tail != head) {
        uint32_t i = tail % RING;
        emit(b, qterm_edge(&q, ring_l[i], ring_t[i], b, sizeof b));
        tail++;
    }
    emit(b, qterm_poll(&q, now, b, sizeof b));
}

bool qterm_rp_active(void) { return active; }

void qterm_rp_stats(uint32_t *bytes, uint32_t *baud, uint32_t *errors, uint32_t *ring_peak) {
    *bytes = screen.bytes;
    *baud = qterm_baud(&q);
    *errors = q.errors;
    *ring_peak = peak;
}
