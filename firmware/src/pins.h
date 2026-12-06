// COSMAC VDP on the Waveshare Core2350B: GPIO assignments.
//
// bringup/buscard.py checks its netlist against these numbers (make test),
// so change both together. Constraints:
// - HSTX exists only on GPIO 12-19 (DVI, firmware/src/dvi.c).
// - A PIO block sees 32 consecutive GPIO (base 0 or 16). Every pin the bus
//   state machines touch is in 0-31, so one PIO block with base 0 sees them
//   all, and one `in pins, 12` from PIN_DIN_BASE samples D0-D7, N0-N2 and MRD
//   in a single read.
// - GPIO 47 is the module's PSRAM chip select; GPIO 39 drives the module's
//   LED (Pico SDK board file waveshare_core2350b.h). Neither is used here.
// - Bus outputs are active high at the GPIO and inverted by an open-drain
//   74LVC06A, so the RP2350's reset state (input, pull-down) leaves the data
//   bus undriven and /INT and /FLAG released.
#ifndef PINS_H
#define PINS_H

#define PIN_UART_TX     0   // debug console, 115200 baud
#define PIN_UART_RX     1

#define PIN_DOUT_BASE   2   // DOUT0-7 on GPIO 2-9, to the 74AHCT245 (INP data)
#define PIN_DOE         10  // 1 = drive the 1802 data bus (via 74LVC06A to /OE)
#define PIN_TPB         11  // TPB, via 74LVC245

#define PIN_HSTX_BASE   12  // GPIO 12-19: DVI (see dvi.c)

#define PIN_DIN_BASE    20  // DIN0-7 on GPIO 20-27, from the 74LVC245 (bus D0-D7)
#define PIN_N0          28  // N0-N2 and MRD follow DIN7, for one 12-bit sample
#define PIN_N1          29
#define PIN_N2          30
#define PIN_MRD         31

#define PIN_CLEAR       32  // /CLEAR in (low = host reset), via 74LVC245
#define PIN_INT         33  // 1 = pull /INT low (open drain, 74LVC06A)
#define PIN_FLAG        34  // 1 = pull /FLAG low (open drain, 74LVC06A)
#define PIN_CLKOUT      35  // reserved for CLKOUT (SPEC J1 pin 20); not wired on the Elf II card
#define PIN_PSEL_BASE   36  // GPIO 36-38: port-select switches to GND, pull-ups on;
                            // a closed switch reads 0 and means bit = 1 (P = 1-6)
#define PIN_LED         39  // status LED (the module's, and the Elf II card's)
#define PIN_LDR_CLK     40  // 1 = pull the loader clock /EF low (SPEC 3.4; 74LVC06A)
#define PIN_LDR_DAT     41  // 1 = pull the loader data /EF low
#define PIN_LDR_Q       42  // the host's Q, via 74LVC245 (1 = Q on)
#define PIN_LDR_DMA     43  // 1 = pull /DMA_IN low (SPEC 3.4, DMA loading; 74LVC06A)
                            // GPIO 47 is the PSRAM chip select, on the module and the card

#endif
