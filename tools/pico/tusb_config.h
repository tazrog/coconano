// TinyUSB configuration: USB host, HID only.  Everything else is off, because
// the only device this ever talks to is a keyboard.
#ifndef _TUSB_CONFIG_H_
#define _TUSB_CONFIG_H_

#define CFG_TUSB_MCU              OPT_MCU_RP2040
#define CFG_TUSB_OS               OPT_OS_PICO
#define CFG_TUSB_RHPORT0_MODE     OPT_MODE_HOST

#define CFG_TUH_ENUMERATION_BUFSIZE 256
#define CFG_TUH_HUB               1     // so a keyboard behind a hub still works
#define CFG_TUH_HID               4     // a keyboard often presents several
#define CFG_TUH_CDC               0
#define CFG_TUH_MSC               0
#define CFG_TUH_VENDOR            0
#define CFG_TUH_DEVICE_MAX        (CFG_TUH_HUB ? 5 : 1)

#define CFG_TUH_HID_EPIN_BUFSIZE  64
#define CFG_TUH_HID_EPOUT_BUFSIZE 64

#endif
