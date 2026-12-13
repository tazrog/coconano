# FujiNet over NanoLink

FujiNet's own CoCo firmware, built for the REV 7 board's ESP32-DevKitC on the
NanoLink edition's **Becker port at 1,000,000 baud**, instead of the
bit-banger at 57,600. The FPGA side is the NanoLink edition, unchanged (the
same as for the NanoLink bridge), and the CoCo side is FujiDOS's Becker build
for the CoCo 2, `FUJIDOSB2.CCC` from [`apps/fujidos`](../../apps/fujidos).
Everything FujiNet does works as on the bit-banger: CONFIG, TNFS, its network
device, clock and printer. See [`docs/fujinet.md`](../../docs/fujinet.md#fujinet-over-nanolink).

Only the patch and the build script are here. FujiNet's source is fetched
into `build/` (not committed); nothing goes upstream.

```sh
./build.sh              # FujiNet at the tested commit, patched, built: build/out
./build.sh --latest     # the same from FujiNet's newest source
```

`build/out` then holds `bootloader.bin`, `partitions.bin`, `firmware.bin`,
`littlefs.bin` (CONFIG and the web page), `FUJINET_COMMIT` and `SHA256SUMS`.

## What the patch changes

| File | Change |
|---|---|
| `build-platforms/platformio-fujinet-coco-nanolink.ini` | a board, `fujinet-coco-nanolink`: the DevKitC build with `PINMAP_COCO_NANOLINK` and `FORCE_UART_BAUD=1000000` |
| `include/pinmap/coco_devkitc.h` | `PINMAP_COCO_NANOLINK`: the DevKitC pin map (UART 2, IO33 in, IO21 out, both inverted), no SD card detect, no cassette motor |
| `lib/hardware/fnSystem.cpp` | the CoCo's card detect set up only if it has a pin |
| `lib/bus/drivewire/drivewire.cpp` | the cassette motor's interrupt left off with `NO_CASSETTE_MOTOR` |

- **The line** is the NanoLink bridge's exactly: UART 2 on IO33 (from FPGA
  pin 71) and IO21 (to FPGA pin 72), 1,000,000 baud, 8N1, both lines
  inverted (FujiNet's UART 2 default on the CoCo, as the bridge's
  `uart_set_line_inverse`), matching `becker_uart.v`. `FORCE_UART_BAUD` is the
  Becker cartridge build's (`fujinet-coco-becker`) setting, and it overrides
  the DevKitC's speed pins, so jumper JP1 does nothing here.
- **GPIO 15**, SD card detect: REV 7 leaves it floating, and FujiNet took a
  floating high for a card pulled out and rebooted. With no pin it is never
  set up. The DevKitC has no SD card; FujiNet's storage is its flash.
- **GPIO 14** is left alone: FujiNet's own DevKitC pin map already gives the
  safe-reset button no pin (FujiNet #2034).
- **GPIO 34**, the cassette motor: not wired on REV 7, and with no pulls of
  its own it would float under an interrupt. Its handler is never armed.

Nothing on the board changes: the pins are the ones REV 7 wires.

## Flashing it

Not done by any script here. With the board **unpowered** and the case open
(or the DevKitC lifted out of its headers), the DevKitC's USB to the PC:

```sh
cd build/out
~/.platformio/penv/bin/pio pkg exec -p tool-esptoolpy -- esptool.py --chip esp32 \
    --port /dev/ttyUSB0 --baud 460800 write_flash \
    0x1000 bootloader.bin 0x8000 partitions.bin 0x10000 firmware.bin 0x570000 littlefs.bin
```

or, from the patched source, FujiNet's own way: `cd build/fujinet-firmware`,
then `./build.sh -u` (firmware) and `./build.sh -f` (file system). If the
upload will not start, hold **BOOT**, press and release **EN**, then release
BOOT. Then:

1. The Nano runs the **NanoLink edition** (`make flash-nanolink`), as for
   the bridge.
2. `FUJIDOSB2.CCC` (`apps/fujidos/build.sh`) in CARTS; pick it, then hold
   the reset button for a cold start. The banner reads
   `FUJI-DOS 1.2 BECKER COCO 2 NANO`.
3. FujiNet's WiFi the first time, as always: it opens its own network for
   setup.

## Back to the NanoLink bridge

```sh
cd esp32/nanolink && pio run -t upload --upload-port /dev/ttyUSB0
```

The bridge writes its own bootloader, partition table and program; the FPGA
edition stays the same. Put HDB-DOS's Becker build back in CARTS, and start
the PC's pyDriveWire. Flashing FujiNet does not write the bridge's settings
area (NVS, at 0x9000), so they should still be there and it rejoins your
WiFi by itself; if FujiNet cleared them, the bridge opens its setup network,
NanoLink-XXXX, as on its first start. (Not yet tried.)

Back to FujiNet on the bit-banger: FujiNet's `fujinet-coco-devkitc` build
(`docs/fujinet.md`), the FujiNet edition (`make flash-fujinet`), and
`FUJIDOS2.CCC` in CARTS.
