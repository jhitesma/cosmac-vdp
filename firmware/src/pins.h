// COSMAC VDP on the Waveshare Core2350B: GPIO assignments.
//
// bringup/buscard.py checks its netlist against these numbers (make test),
// so change both together. Constraints:
// - HSTX exists only on GPIO 12-19 (DVI, firmware/src/dvi.c).
// - A PIO block sees 32 consecutive GPIO (base 0 or 16). Every bus line,
//   including /DMA_IN and /CLEAR, is in 20-46, so one PIO block with base
//   16 sees them all: inputs by `in pins, 32` (or `mov isr, pins`) and
//   DOUT0-7 as 8 consecutive out pins. GPIO 45 and 46 are kept for
//   memory on the card (TPA, /MWR; Q-21, shelved); GPIO 39 is the LED.
// - GPIO 2-11 carry the slow lines, which the CPU drives: the port switch,
//   /INT, /FLAG, the loader's EF lines and Q, and host-power sense.
// - GPIO 47 is the module's PSRAM chip select; GPIO 39 drives the module's
//   LED (Pico SDK board file waveshare_core2350b.h).
// - Bus outputs are active high at the GPIO and inverted by an open-drain
//   74LVC06A, with a 10 kΩ pull-down on each 74LVC06A input, so the
//   RP2350's reset state (input, pull-down), or a loose wire, leaves the
//   data bus undriven and /INT, /FLAG, the EF lines and /DMA_IN released.
// Changed 2026-12-07 from the stage2-strip-v1 map (bus on 0-11 and 20-31,
// slow lines on 32-43): /DMA_IN and /CLEAR now share the bus PIO's window.
#ifndef PINS_H
#define PINS_H

#define PIN_UART_TX     0   // J4 on the bring-up boards; no UART: the console
#define PIN_UART_RX     1   // is USB only since 2026-12-22 (1 free for Q-29)
#define PIN_HOSTCLK     0   // the host's 1802 clock (Q-13 experiment, hostclk.c):
                            // J4 pin 1, to U6's spare gate (74HCT27) at 5 V

#define PIN_INT         2   // 1 = pull /INT low (open drain, 74LVC06A)
#define PIN_FLAG        3   // 1 = pull /FLAG low (open drain, 74LVC06A)
#define PIN_LDR_CLK     4   // 1 = pull the loader clock /EF low (SPEC 3.4; 74LVC06A)
#define PIN_LDR_DAT     5   // 1 = pull the loader data /EF low
#define PIN_LDR_Q       6   // the host's Q, via 74LVC245 (1 = Q on)
#define PIN_PSEL_BASE   7   // GPIO 7-9: port-select switches to GND, pull-ups on;
                            // a closed switch reads 0 and means bit = 1 (P = 1-6)
#define PIN_HOSTPWR     10  // 1 = the host's +5 V is present (74LVC245 B8 on +5V_BUS)
                            // GPIO 11: kept for RAM_CE (memory on the card, Q-21)
#define PIN_TXB_OE      11  // the interim TXS0108E breakout's OE (cosmac_vdp_txb only;
                            // bringup/BREAKOUT.md)

#define PIN_HSTX_BASE   12  // GPIO 12-19: DVI (see dvi.c)

#define PIN_DIN_BASE    20  // DIN0-7 on GPIO 20-27, from the 74LVC245 (bus D0-D7)
#define PIN_N0          28  // N0-N2 follow DIN7
#define PIN_N1          29
#define PIN_N2          30
#define PIN_DOUT_BASE   31  // DOUT0-7 on GPIO 31-38, to the 74AHCT245 (INP data)
#define PIN_LED         39  // status LED (the module's, and the Elf II card's)
#define PIN_MRD         40  // /MRD, via 74LVC245
#define PIN_TPB         41  // TPB, via 74LVC245
#define PIN_CLEAR       42  // /CLEAR in (low = host reset), via 74LVC245
#define PIN_DOE         43  // 1 = drive the 1802 data bus (via 74LVC06A to /OE)
#define PIN_LDR_DMA     44  // 1 = pull /DMA_IN low (SPEC 3.4, DMA loading; 74LVC06A)
                            // GPIO 45, 46: kept for TPA and /MWR (Q-21)
                            // GPIO 47 is the PSRAM chip select, on the module and the card

#endif
