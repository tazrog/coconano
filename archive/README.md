# Archive

Work set aside: kept for reference, not built, tested or documented with the
rest. Nothing here is part of a release.

## nanolink/

NanoLink, set aside on 12 December 2026 to stay with FujiNet: the board's
ESP32-DevKitC flashed with a bridge (in FujiNet's place) that carried the
FPGA's Becker port over WiFi to a DriveWire server on the PC, pyDriveWire.
It worked on the board with HDB-DOS's Becker build.

| Here | Was | What |
|---|---|---|
| `esp32/nanolink/` | `esp32/nanolink/` | the bridge's firmware (ESP-IDF), and `pc/nanolink-server.sh`, which installs pyDriveWire |
| `sdcard/nanolink.py`, `sdcard/drivewire_page.py` | `sdcard/` | the SD card program's DriveWire tab: pyDriveWire, its drives, a relay that survived the bridge's restarts, the bridge's settings |
| `sdcard/tests/test_nanolink.py` | `sdcard/tests/` | their tests, with the real pyDriveWire |
| `emu/build_pydrivewire.sh`, `emu/test_nanolink.py` | `coco2/emu/` | the emulator's Becker port against pyDriveWire (its FujiNet half lives on as `coco2/emu/test_fujifast.py`) |
| `docs/nanolink.md` | `docs/` | the setup, troubleshooting and what was tried |

What stayed: the FPGA's Becker port (`becker_uart.v`) is the **FujiNet Fast**
edition now (`make fujifast`, once `make nanolink`; the bitstream is the
same), for FujiNet itself at 1,000,000 baud (`esp32/fujinet-fast`,
`docs/fujinet.md`). The emulator's `--nanolink` option is that port, and
still reaches FujiNet-PC. Old `*-nanolink-firmware-*.zip` firmware is the
same edition, and Flash Nano… still knows it.

To bring the DriveWire tab back: move the two `sdcard/` files and the test
back, and add the tab to `nano_sdcard.py` again (its page class is
`DriveWirePage`, a window page like the TNFS tab's). The files' paths
inside still say where they were.
