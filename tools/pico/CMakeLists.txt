cmake_minimum_required(VERSION 3.13)

# Vendored from the SDK so the build works from a clean checkout: point
# PICO_SDK_PATH at an SDK you already have, or let this fetch one.
include(${CMAKE_CURRENT_LIST_DIR}/pico_sdk_import.cmake)

project(coco_kbd C CXX ASM)
set(CMAKE_C_STANDARD 11)
pico_sdk_init()

add_executable(coco_kbd coco_kbd.c)

# tusb_config.h lives beside the source
target_include_directories(coco_kbd PRIVATE ${CMAKE_CURRENT_LIST_DIR})

target_link_libraries(coco_kbd
    pico_stdlib
    tinyusb_host
    tinyusb_board
    hardware_uart
)

# The USB socket is the keyboard's, so there is no USB serial console to take,
# and GP0 is the link to the FPGA rather than a debug UART.
pico_enable_stdio_usb(coco_kbd 0)
pico_enable_stdio_uart(coco_kbd 0)

pico_add_extra_outputs(coco_kbd)     # produces coco_kbd.uf2
