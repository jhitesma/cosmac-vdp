// The card's bus side, portable: see bus_core.h.
#include "bus_core.h"

bool bus_event(vdp_t *v, uint32_t w) {
    uint8_t n = BUS_N(w);
    if (!BUS_MRD(w))
        return vdp_out(v, n, BUS_D(w));
    uint8_t ignored;
    return vdp_inp(v, n, &ignored);
}

void bus_table(uint8_t port, uint8_t idle, uint8_t data, uint8_t status, uint8_t table[8]) {
    for (int n = 0; n < 8; n++) table[n] = idle;
    if (port >= 1 && port <= 6) {
        table[port] = data;
        table[port + 1] = status;
    }
}
