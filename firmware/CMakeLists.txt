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

# Two builds: cosmac_vdp for the bus card (74LVC06A open-drain loader
# lines), cosmac_vdp_txb for the interim TXS0108E breakout (bringup/BREAKOUT.md).
function(vdp_firmware name txb)
add_executable(${name}
    src/main.c
    src/dvi.c
    src/video.c
    src/vdp_core.c
    src/vdp_render.c
    src/bus_core.c
    src/bus.c
    src/dmaload.c
    src/hostclk.c
    src/loader.c
    src/loader_rp.c
    src/qterm.c
    src/qterm_rp.c
    src/term.c
    src/tek.c
    src/regis.c
    src/screen.c
    src/usb_descriptors.c
)
target_include_directories(${name} PRIVATE src)   # tusb_config.h
pico_generate_pio_header(${name} ${CMAKE_CURRENT_LIST_DIR}/src/bus.pio)
target_compile_options(${name} PRIVATE -Wall -Wextra -Werror)
target_link_libraries(${name}
    pico_stdlib
    pico_multicore
    hardware_dma
    hardware_pio
    tinyusb_device          # our own descriptors: two CDC ports (usb_descriptors.c)
    pico_unique_id
    pico_usb_reset
    hardware_pwm            # the host clock out (hostclk.c, Q-13)
    hardware_psram          # the module's 2 MB PSRAM (GPIO 47): the DMA loader's image
)
# The reset interface (picotool) and the 1200-baud reset, which the SDK only
# turns on by itself when it owns the descriptors.
target_compile_definitions(${name} PRIVATE
    PICO_ENABLE_USB_RESET_VIA_VENDOR_INTERFACE=1
    PICO_ENABLE_USB_RESET_VIA_BAUD_RATE=1
    PICO_USB_RESET_SUPPORT_MS_OS_20_DESCRIPTOR=1
    PICO_USB_RESET_MS_OS_20_DESCRIPTOR_ITF=4
    PICO_USB_RESET_INCLUDE_DEFAULT_APP_DRIVER_CB=1
)
pico_enable_stdio_usb(${name} 1)
pico_enable_stdio_uart(${name} 0)     # the console is USB only (Q-27: UART output blocked the main loop)
pico_set_program_name(${name} "COSMAC VDP")
# Everything runs from RAM (flash stays at its boot-time clock while clk_sys
# runs at 252 MHz, and no XIP miss can stall the bus or the renderer) ...
pico_set_binary_type(${name} copy_to_ram)
# The module's 2 MB PSRAM (Waveshare: "2MB PSRAM"), for __uninitialized_psram
# data; the SDK finds the chip and its real size at boot (main.c).
pico_override_psram_size(${name} 2097152)
# ... except the Q terminal's code, which stays in flash (ld/: RAM is short)
pico_add_linker_script_override_path(${name} ${CMAKE_CURRENT_LIST_DIR}/ld FILES section_copy_to_ram_rodata.incl)
target_compile_definitions(${name} PRIVATE
    PICO_STACK_SIZE=0x1000          # all of SCRATCH_Y: line rendering puts 1.3 KB on the stack
    PICO_CORE1_STACK_SIZE=0x400     # unused: core 1 gets its own 4 KB (main.c)
)
# No %f, %e or %lld anywhere: printf without them (2-3 KB less code, and it
# all sits in RAM beside the 256 KB of VRAM, with a few KB to spare).
target_compile_definitions(${name} PRIVATE
    PICO_PRINTF_SUPPORT_FLOAT=0
    PICO_PRINTF_SUPPORT_EXPONENTIAL=0
    PICO_PRINTF_SUPPORT_LONG_LONG=0
)
target_compile_definitions(${name} PRIVATE VDP_TXB_BREAKOUT=${txb})
# -DVDP_SYNC_BLIT=ON: blits run to the end when BLT_OP is written, as in the
# host tests, instead of in slices between bus cycles (a diagnostic build)
if(VDP_SYNC_BLIT)
    target_compile_definitions(${name} PRIVATE VDP_BLIT_ASYNC=0)
endif()
# -DVDP_TRACE=ON: the bus trace (console Y, Q-28), frozen at the first late
# BUSY or wrong data INP (a diagnostic build: it costs the bus service time)
if(VDP_TRACE)
    target_compile_definitions(${name} PRIVATE VDP_TRACE=1)
endif()
pico_add_extra_outputs(${name})
endfunction()
vdp_firmware(cosmac_vdp 0)
vdp_firmware(cosmac_vdp_txb 1)
