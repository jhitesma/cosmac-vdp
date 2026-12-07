// Q terminal decoder: see qterm.h.
#include "qterm.h"

void qterm_init(qterm_t *q, uint32_t baud) {
    *q = (qterm_t){0};
    q->bit_us16 = (16000000u + baud / 2) / baud;
}

// Sample k is at the middle of bit k (start bit = -1), from the start edge.
static uint32_t sample_at(const qterm_t *q, int k) {
    return q->t_start + (uint32_t)(((int64_t)(2 * k + 3) * q->bit_us16) / 32);
}

// Take every sample due before t, with Q at its current level until then.
static int advance(qterm_t *q, uint32_t t, uint8_t *out, int max) {
    int n = 0;
    while (q->state == 1 && (int32_t)(t - sample_at(q, q->k)) > 0) {
        int bit = !q->level;                    // Q off = 1
        if (q->k < 0) {
            if (bit) {                          // start bit gone already: a glitch
                q->errors++;
                q->state = 0;
            }
        } else if (q->k < 8) {
            q->byte |= (uint8_t)(bit << q->k);
        } else {
            if (bit) {
                if (n < max) out[n++] = q->byte;
                q->state = 0;
            } else {
                q->errors++;
                q->state = 2;
            }
        }
        q->k++;
    }
    return n;
}

int qterm_edge(qterm_t *q, int level, uint32_t t_us, uint8_t *out, int max) {
    int n = advance(q, t_us, out, max);
    q->level = level;
    if (q->state == 2 && !level)
        q->state = 0;
    else if (q->state == 0 && level) {          // a start bit
        q->state = 1;
        q->t_start = t_us;
        q->k = -1;
        q->byte = 0;
    }
    return n;
}

int qterm_poll(qterm_t *q, uint32_t now_us, uint8_t *out, int max) {
    return advance(q, now_us, out, max);
}
