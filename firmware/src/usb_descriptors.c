// USB descriptors: a composite device with two CDC serial ports and the
// Raspberry Pi reset interface (pico_usb_reset).
//
//   interfaces 0-1  CDC 0  "COSMAC VDP console"  stdio (printf)
//   interfaces 2-3  CDC 1  "COSMAC VDP loader"   cosmac-loader bridge (loader.c)
//   interface  4           reset                 picotool reboot into BOOTSEL
//
// The IDs are the Pico SDK's own (stdio_usb_descriptors.c), so picotool
// finds the board. Q-16: a PID of our own (raspberrypi/usb-pid) before a
// release.
#include "pico/unique_id.h"
#include "pico/usb_reset_interface.h"
#include "pico/usb_reset_tusb.h"
#include "tusb.h"

#include "usb_ports.h"

#define USBD_VID 0x2E8A        // Raspberry Pi
#define USBD_PID 0x0009        // Pico SDK CDC

enum { ITF_CDC0, ITF_CDC0_DATA, ITF_CDC1, ITF_CDC1_DATA, ITF_RESET, ITF_COUNT };
_Static_assert(ITF_RESET == PICO_USB_RESET_MS_OS_20_DESCRIPTOR_ITF, "reset interface number");
_Static_assert(ITF_CDC1 / 2 == USB_PORT_LOADER, "loader port");

enum { STR_LANG, STR_MANUF, STR_PRODUCT, STR_SERIAL, STR_CDC0, STR_CDC1, STR_RESET, STR_COUNT };

#define DESC_LEN (TUD_CONFIG_DESC_LEN + 2 * TUD_CDC_DESC_LEN + TUD_RPI_RESET_DESC_LEN)

static const tusb_desc_device_t desc_device = {
    .bLength = sizeof(tusb_desc_device_t),
    .bDescriptorType = TUSB_DESC_DEVICE,
    .bcdUSB = 0x0210,          // with the MS OS 2.0 descriptor (pico_usb_reset) for driverless reset on Windows
    .bDeviceClass = TUSB_CLASS_MISC,
    .bDeviceSubClass = MISC_SUBCLASS_COMMON,
    .bDeviceProtocol = MISC_PROTOCOL_IAD,
    .bMaxPacketSize0 = CFG_TUD_ENDPOINT0_SIZE,
    .idVendor = USBD_VID,
    .idProduct = USBD_PID,
    .bcdDevice = 0x0200,
    .iManufacturer = STR_MANUF,
    .iProduct = STR_PRODUCT,
    .iSerialNumber = STR_SERIAL,
    .bNumConfigurations = 1,
};

static const uint8_t desc_cfg[DESC_LEN] = {
    TUD_CONFIG_DESCRIPTOR(1, ITF_COUNT, 0, DESC_LEN, 0, 250),
    TUD_CDC_DESCRIPTOR(ITF_CDC0, STR_CDC0, 0x81, 8, 0x02, 0x82, 64),
    TUD_CDC_DESCRIPTOR(ITF_CDC1, STR_CDC1, 0x83, 8, 0x04, 0x84, 64),
    TUD_RPI_RESET_DESCRIPTOR(ITF_RESET, STR_RESET),
};

static char serial[PICO_UNIQUE_BOARD_ID_SIZE_BYTES * 2 + 1];

static const char *const strings[STR_COUNT] = {
    [STR_MANUF] = "cosmac-vdp",
    [STR_PRODUCT] = "COSMAC VDP",
    [STR_SERIAL] = serial,
    [STR_CDC0] = "COSMAC VDP console",
    [STR_CDC1] = "COSMAC VDP loader",
    [STR_RESET] = "Reset",
};

const uint8_t *tud_descriptor_device_cb(void) { return (const uint8_t *)&desc_device; }

const uint8_t *tud_descriptor_configuration_cb(uint8_t index) {
    (void)index;
    return desc_cfg;
}

const uint16_t *tud_descriptor_string_cb(uint8_t index, uint16_t langid) {
    (void)langid;
    static uint16_t out[32];
    unsigned len;
    if (!serial[0])
        pico_get_unique_board_id_string(serial, sizeof serial);
    if (index == STR_LANG) {
        out[1] = 0x0409;       // English
        len = 1;
    } else {
        if (index >= STR_COUNT || !strings[index])
            return NULL;
        const char *s = strings[index];
        for (len = 0; len < 31 && s[len]; len++)
            out[1 + len] = (uint8_t)s[len];
    }
    out[0] = (uint16_t)((TUSB_DESC_STRING << 8) | (2 * len + 2));
    return out;
}
