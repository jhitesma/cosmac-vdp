// TinyUSB configuration: two CDC serial ports (the console, then the
// program loader of SPEC 3.4) and the Raspberry Pi reset interface, so
// picotool can still reboot the board into BOOTSEL. Descriptors are in
// usb_descriptors.c.
#ifndef TUSB_CONFIG_H
#define TUSB_CONFIG_H

#define CFG_TUSB_RHPORT0_MODE   OPT_MODE_DEVICE
#define CFG_TUD_ENDPOINT0_SIZE  64

#define CFG_TUD_CDC             2
#define CFG_TUD_CDC_RX_BUFSIZE  256   // a whole loader D command (66 bytes) and more
#define CFG_TUD_CDC_TX_BUFSIZE  256
#define CFG_TUD_CDC_EP_BUFSIZE  64

#define CFG_TUD_VENDOR          0     // the reset interface has its own driver (pico_usb_reset)

#endif
