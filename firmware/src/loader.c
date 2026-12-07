// cosmac-loader bridge (SPEC 3.4): see loader.h. This follows the Arduino
// sketch (cosmac-loader firmware/cosmac_loader/cosmac_loader.ino and
// wire.h) command for command and edge for edge, so the cosmac-load tool
// and the bootstrap keyed into the 1802 can't tell the two apart.
#include "loader.h"

#include <stddef.h>

static const loader_hw_t *hw;

// ---------------------------------------------------------------- the wire
// Shared with the timer: the main side fills these only while wire_busy is
// false, then sets it and kicks; the timer side clears it when done.
static uint8_t wire_buf[LOADER_CHUNK];
static uint8_t wire_len;
static uint16_t phase_us = 200, gap_us = 600;   // the sketch's defaults
static volatile bool wire_busy;
static uint8_t wire_idx;
static int8_t wire_bit;
static enum { W_DATA, W_CLK_ON, W_CLK_OFF, W_END } wire_state;

// One edge per call, as wire_send_byte() in the sketch's wire.h:
// for each bit, MSB first: set data, wait a phase; assert the clock, wait a
// phase; release the clock. After the 8th bit, wait the gap.
uint32_t loader_wire_step(void) {
    if (!wire_busy)
        return 0;
    uint8_t b = wire_buf[wire_idx < wire_len ? wire_idx : 0];
    switch (wire_state) {
    case W_DATA:
        hw->dat((b >> wire_bit) & 1);
        wire_state = W_CLK_ON;
        return phase_us ? phase_us : 1;
    case W_CLK_ON:
        hw->clk(true);
        wire_state = W_CLK_OFF;
        return phase_us ? phase_us : 1;
    case W_CLK_OFF:
        hw->clk(false);
        wire_state = W_DATA;
        if (--wire_bit >= 0)
            return loader_wire_step();          // next bit's data, at once
        wire_bit = 7;
        if (++wire_idx == wire_len)
            wire_state = W_END;
        return gap_us ? gap_us : 1;             // the gap, then the next byte
    case W_END:
        // The sketch leaves data at the last bit; releasing it is the same
        // to the 1802 (it reads data only while the clock is asserted) and
        // leaves no line pulled.
        hw->dat(false);
        wire_busy = false;
        return 0;
    }
    return 0;
}

// ---------------------------------------------------------------- commands
static enum { IDLE, ARGS, WIRE, WAIT } state = IDLE;
static uint8_t cmd;                  // the command collecting arguments
static uint8_t args[3 + LOADER_CHUNK];
static unsigned nargs, want;
static uint32_t last_ms;             // when the last byte came (timeouts)
static uint32_t until_ms;            // end of a W, or of the last byte's gap

static void reply(const char *s, unsigned n) { hw->reply(s, n); }

void loader_init(const loader_hw_t *h) {
    hw = h;
    wire_busy = false;
    state = IDLE;
    hw->clk(false);
    hw->dat(false);
}

bool loader_ready(void) { return state == IDLE || state == ARGS; }

uint16_t loader_phase_us(void) { return phase_us; }
uint16_t loader_gap_us(void) { return gap_us; }

static void run(uint32_t now_ms) {
    switch (cmd) {
    case 'T':
        phase_us = (uint16_t)(args[0] | args[1] << 8);
        gap_us = (uint16_t)(args[2] | args[3] << 8);
        reply("K", 1);
        state = IDLE;
        break;
    case 'W':
        until_ms = now_ms + (uint32_t)(args[0] | args[1] << 8);
        state = WAIT;
        break;
    case 'F':
        hw->dma->fill(args[0]);
        reply("K", 1);
        state = IDLE;
        break;
    case 'M':
        hw->dma->write((uint16_t)(args[0] | args[1] << 8), args + 3, args[2]);
        reply("K", 1);
        state = IDLE;
        break;
    case 'A':
        reply(hw->dma->arm((uint16_t)(args[0] | args[1] << 8), args[2]) ? "K" : "E", 1);
        state = IDLE;
        break;
    case 'D':
        for (unsigned i = 0; i < want - 1; i++)
            wire_buf[i] = args[1 + i];
        wire_len = (uint8_t)(want - 1);
        wire_idx = 0;
        wire_bit = 7;
        wire_state = W_DATA;
        wire_busy = true;
        state = WIRE;
        hw->kick_wire();
        break;
    }
}

void loader_rx(uint8_t b, uint32_t now_ms) {
    last_ms = now_ms;
    if (state == ARGS) {
        args[nargs++] = b;
        if (cmd == 'D' && nargs == 1) {
            if (b < 1 || b > LOADER_CHUNK) {
                reply("E", 1);
                state = IDLE;
                return;
            }
            want = 1u + b;
        }
        if (cmd == 'M' && nargs == 3) {
            if (b < 1 || b > LOADER_CHUNK) {
                reply("E", 1);
                state = IDLE;
                return;
            }
            want = 3u + b;
        }
        if (nargs == want)
            run(now_ms);
        return;
    }
    if (state != IDLE)
        return;                         // not ready: the caller should have waited
    cmd = b;
    nargs = 0;
    switch (b) {
    case 'I': {
        static const char id[] = "cosmac-loader 1\r\n";   // Serial.println: CR LF
        _Static_assert(LOADER_PROTOCOL == 1, "update the identify line");
        reply(id, sizeof id - 1);
        break;
    }
    case 'Q':
        reply(hw->q() ? "1" : "0", 1);
        break;
    case 'T': want = 4; state = ARGS; break;
    case 'W': want = 2; state = ARGS; break;
    case 'D': want = 1; state = ARGS; break;   // the count, then want grows
    default:
        if (!hw->dma) break;                    // unknown: ignored, as the sketch does
        switch (b) {
        case 'F': want = 1; state = ARGS; break;
        case 'M': want = 3; state = ARGS; break; // address and count, then want grows
        case 'A': want = 3; state = ARGS; break;
        case 'X': hw->dma->cancel(); reply("K", 1); break;
        case 'S': {
            char line[80];
            unsigned n = hw->dma->status(line, sizeof line - 2);
            line[n++] = '\r';
            line[n++] = '\n';
            reply(line, n);
            break;
        }
        }
        break;                                    // 'G' too: no built-in payload
        break;
    }
}

void loader_poll(uint32_t now_ms) {
    switch (state) {
    case ARGS:
        // The sketch gives up after 2 s without a byte; a half-sent D
        // answers 'E'. (For T and W it carries on with 0xFF bytes; an 'E'
        // is more useful and the tool treats both as a failure.)
        if (now_ms - last_ms > LOADER_TIMEOUT_MS) {
            reply("E", 1);
            state = IDLE;
        }
        break;
    case WIRE:
        if (!wire_busy) {               // all sent, the last gap included
            reply("K", 1);
            state = IDLE;
        }
        break;
    case WAIT:
        if ((int32_t)(now_ms - until_ms) >= 0) {
            reply("K", 1);
            state = IDLE;
        }
        break;
    case IDLE:
        break;
    }
}
