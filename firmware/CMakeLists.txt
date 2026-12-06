# COSMAC VDP firmware for the Waveshare Core2350B (RP2350B).
# Needs the Pico SDK 2.3.1 or later (first with the waveshare_core2350b board)
# in PICO_SDK_PATH and arm-none-eabi-gcc. Build: `make fw` from the repo root.
cmake_minimum_required(VERSION 3.13)

set(PICO_BOARD waveshare_core2350b CACHE STRING "Board type")
set(PICO_PLATFORM rp2350-arm-s CACHE STRING "Platform")

include(pico_sdk_import.cmake)
project(cosmac_vdp C CXX ASM)
set(CMAKE_C_STANDARD 11)
pico_sdk_init()

add_executable(cosmac_vdp
    src/main.c
    src/dvi.c
    src/pattern.c
    src/loader.c
    src/loader_rp.c
    src/usb_descriptors.c
)
target_include_directories(cosmac_vdp PRIVATE src)   # tusb_config.h
target_compile_options(cosmac_vdp PRIVATE -Wall -Wextra -Werror)
target_link_libraries(cosmac_vdp
    pico_stdlib
    hardware_dma
    tinyusb_device          # our own descriptors: two CDC ports (usb_descriptors.c)
    pico_unique_id
    pico_usb_reset
)
# The reset interface (picotool) and the 1200-baud reset, which the SDK only
# turns on by itself when it owns the descriptors.
target_compile_definitions(cosmac_vdp PRIVATE
    PICO_ENABLE_USB_RESET_VIA_VENDOR_INTERFACE=1
    PICO_ENABLE_USB_RESET_VIA_BAUD_RATE=1
    PICO_USB_RESET_SUPPORT_MS_OS_20_DESCRIPTOR=1
    PICO_USB_RESET_MS_OS_20_DESCRIPTOR_ITF=4
    PICO_USB_RESET_INCLUDE_DEFAULT_APP_DRIVER_CB=1
)
pico_enable_stdio_usb(cosmac_vdp 1)
pico_enable_stdio_uart(cosmac_vdp 1)
pico_set_program_name(cosmac_vdp "COSMAC VDP bring-up")
pico_add_extra_outputs(cosmac_vdp)
