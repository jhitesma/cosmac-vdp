// The program loader of SPEC 3.4: a cosmac-loader bridge
// (github.com/jhitesma/cosmac-loader, docs/PROTOCOL.md, protocol 1).
//
// The PC's cosmac-load tool talks to it over the card's second USB serial
// port, exactly as to that project's Arduino sketch: single-byte commands
// I, T, D, W, Q. D bytes go out MSB first on two open-drain lines into the
// host's /EF inputs (clock and data, both active low), and Q comes back so
// the tool can read the result.
//
// No SDK here, so the host test (firmware/test/loader_test.c) runs it. The
// board supplies the lines and the clock through loader_hw_t:
// - loader_rx() takes serial bytes, but only while loader_ready();
// - loader_poll() runs often from the main loop (timeouts, W, replies);
// - once a D command is complete, kick_wire() must arrange for
//   loader_wire_step() to be called now and then again after each delay it
//   returns, until it returns 0 (on the RP2350, a timer alarm). Each delay
//   is a minimum: late calls only slow the wire, which the 1802 side
//   tolerates, since it waits for every level.
#ifndef LOADER_H
#define LOADER_H

#include <stdbool.h>
#include <stdint.h>

#define LOADER_PROTOCOL     1
#define LOADER_CHUNK        64      // most bytes in one D command
#define LOADER_TIMEOUT_MS   2000    // longest wait for a command's next byte

typedef struct {
    void (*clk)(bool asserted);     // asserted = pull the clock /EF line low
    void (*dat)(bool asserted);     // asserted = pull the data /EF line low = a 1 bit
    bool (*q)(void);                // the host's Q output (true = high)
    void (*reply)(const char *s, unsigned n);
    void (*kick_wire)(void);        // start calling loader_wire_step()
} loader_hw_t;

void loader_init(const loader_hw_t *hw);
bool loader_ready(void);
void loader_rx(uint8_t b, uint32_t now_ms);
void loader_poll(uint32_t now_ms);
uint32_t loader_wire_step(void);    // microseconds until the next call; 0 = done

// The current timing, in microseconds (the 'T' command sets it).
uint16_t loader_phase_us(void);
uint16_t loader_gap_us(void);

#endif
