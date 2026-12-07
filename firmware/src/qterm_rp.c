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

#define RING 256                        // edges; 1200 baud makes at most 1200 a second

static volatile uint32_t ring_t[RING];
static volatile uint8_t ring_l[RING];
static volatile uint32_t head, tail;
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
        // ReGIS, Tektronix 4014 or text (screen.c); the registers they set
        // are the bus side's too, so its interrupts wait meanwhile
        uint32_t save = save_and_disable_interrupts();
        screen_byte(&screen, b[i]);
        restore_interrupts(save);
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
