# NanoLink bridge for the ESP32-DevKitC

Firmware for the REV 7 board's ESP32-DevKitC, in FujiNet's place: it carries
the NanoLink edition's Becker port (a 1,000,000-baud UART on FPGA pins 71/72)
to a DriveWire server on a PC, over WiFi (TCP) or the DevKitC's USB port.
Setting it up, the PC side and going back to FujiNet are in
[`docs/nanolink.md`](../../docs/nanolink.md).

```sh
pio run                                        # build (ESP-IDF 5.4, espressif32 6.10.0)
pio run -t upload --upload-port /dev/ttyUSB0   # flash, with the board unpowered
pio device monitor -p /dev/ttyUSB0             # the log, 115,200 baud
```

| | |
|---|---|
| `src/main.c` | the bridge: the UART, the TCP connection kept up, the USB transport, the setup page, settings in NVS |
| `pc/nanolink-server.sh` | the PC end from a terminal: installs pyDriveWire and serves disks from the profiles' DISKS folder. The SD card program's **DriveWire** tab does the same in its window, and takes the bridge back after it restarts with nothing to do |
| `sdkconfig.defaults` | a 1 ms tick and the UART interrupt in IRAM |
| `partitions.csv` | NVS and one 1.5 MB app: it fits a 4 MB or an 8 MB DevKitC |

**Pins.** UART 2: GPIO 33 in (from FPGA pin 71), GPIO 21 out (to FPGA pin
72), both inverted, as FujiNet's DevKitC pin map has them and REV 7 wires
them. GPIO 0, the DevKitC's own BOOT button, is read once at start-up (held:
the setup network). Nothing else is configured: not GPIO 14 or 15, not the SD
card's pins, not SVP/SVN (JP1's speed jumper, which NanoLink does not need).

**Connecting to the server.** `server_task` keeps one TCP connection to the
DriveWire server, and starts again whenever it drops or the WiFi does.

- `connect()` has a **5 s limit** (non-blocking, then `select`), so a server
  that never answers -- a wrong address, the PC asleep -- is tried again
  instead of holding the task for good.
- **The `uart_flush_input` deadlock (fixed 12 December 2026).** After a
  connect, whatever was half-sent from before has to go. `server_task` used
  to call `uart_flush_input()` itself, but `coco_task` holds the UART driver's
  lock while it waits for bytes, so the flush waited for ever: the page
  said connected, but nothing went to or from the server. Now `server_task` only
  sets `flush_link`, and `coco_task` empties the UART itself between reads.
  A DevKitC flashed before the fix should be flashed again.

A bridge that restarts opens a new connection without closing the old one
(it cannot: it lost it). pyDriveWire listening on its own keeps the old,
dead one; the SD card program's DriveWire tab puts a relay in front that
always takes the newest. `nanolink-server.sh` alone needs restarting.

