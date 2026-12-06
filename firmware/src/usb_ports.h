// The firmware's two USB serial ports (CDC interfaces): see usb_descriptors.c.
#ifndef USB_PORTS_H
#define USB_PORTS_H

#define USB_PORT_CONSOLE 0      // stdio (pico_stdio_usb uses CDC 0)
#define USB_PORT_LOADER  1      // the program loader (loader.c, SPEC 3.4)

#endif
