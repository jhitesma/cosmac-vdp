// Q terminal decoder: see qterm.h.
#include "qterm.h"

static const uint32_t BAUD[QTERM_RATES] = {1200, 2400, 4800, 9600};

static void set_rate(qterm_t *q, int r) {
    q->rate = r;
    q->bit_us16 = (16000000u + BAUD[r] / 2) / BAUD[r];
}

void qterm_init(qterm_t *q, uint32_t baud) {
    *q = (qterm_t){0};
    int r = 0;
    for (int i = 0; i < QTERM_RATES; i++)
        if (BAUD[i] == baud) r = i;
    set_rate(q, r);
}

uint32_t qterm_baud(const qterm_t *q) { return BAUD[q->rate]; }

// Sample k is at the middle of bit k (start bit = -1), from the start edge.
static uint32_t sample_at(const qterm_t *q, int k) {
    return q->t_start + (uint32_t)(((int64_t)(2 * k + 3) * q->bit_us16) / 32);
}

static void framing_error(qterm_t *q) {
    q->errors++;
    // two in a row: perhaps the host slowed down; start again from 1200
    if (++q->bad_run >= 2 && q->rate > 0) {
        set_rate(q, 0);
        q->bad_run = 0;
    }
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
                q->bad_run = 0;
                q->state = 0;
            } else {
                framing_error(q);
                q->state = 2;
            }
        }
        q->k++;
    }
    return n;
}

static int edge(qterm_t *q, int level, uint32_t t, uint8_t *out, int max) {
    int n = advance(q, t, out, max);
    q->level = level;
    if (q->state == 2 && !level)
        q->state = 0;
    else if (q->state == 0 && level) {          // a start bit
        q->state = 1;
        q->t_start = t;
        q->k = -1;
        q->byte = 0;
        q->nedges = 0;
    }
    if (q->state == 1 && q->nedges < 12) {
        q->edge_t[q->nedges] = t;
        q->edge_l[q->nedges++] = (uint8_t)level;
    }
    return n;
}

int qterm_edge(qterm_t *q, int level, uint32_t t_us, uint8_t *out, int max) {
    uint32_t w = t_us - q->t_edge;
    q->t_edge = t_us;
    // a second of idle line: the host may come back at another speed; start
    // from 1200 again (a faster stream is found at once, as above)
    if (q->state == 0 && level && w > 1000000u) set_rate(q, 0);
    // an interval well under a bit that fits a faster rate (within 30 %):
    // switch, and decode the character in progress again from its start
    if (q->state == 1 && w * 16 * 4 < q->bit_us16 * 3) {
        for (int r = QTERM_RATES - 1; r > q->rate; r--) {
            uint32_t b = (16000000u + BAUD[r] / 2) / BAUD[r];
            if (w * 16 * 10 > b * 7 && w * 16 * 10 < b * 13) {
                int ne = q->nedges;
                uint32_t et[12];
                uint8_t el[12];
                for (int i = 0; i < ne; i++) { et[i] = q->edge_t[i]; el[i] = q->edge_l[i]; }
                set_rate(q, r);
                q->state = 0;
                q->level = 0;
                int n = 0;
                for (int i = 0; i < ne; i++) n += edge(q, el[i], et[i], out + n, max - n);
                return n + edge(q, level, t_us, out + n, max - n);
            }
        }
    }
    return edge(q, level, t_us, out, max);
}

int qterm_poll(qterm_t *q, uint32_t now_us, uint8_t *out, int max) {
    return advance(q, now_us, out, max);
}
