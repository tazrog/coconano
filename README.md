# CoCo Nano

FPGA machines for one board: a Sipeed Tang Nano 20K with HDMI, a Raspberry
Pi Pico USB keyboard bridge, DIN joystick sockets and microSD. Each folder is
a complete core with its own build, documentation and tools; they all load
onto the same hardware.

| Folder | What it is |
|---|---|
| [`coco2/`](coco2/README.md) | **CoCo 2 Nano** -- a Tandy Color Computer 2: 64K, the MC6847, the menu, a virtual printer, 1 MB of extended memory; and [`emu/`](coco2/emu/README.md), the **CoCo Nano Emulator** for Linux (both machines, and FujiNet through FujiNet-PC) |
| [`coco3/`](coco3/README.md) | **CoCo 3 Nano** -- a Tandy Color Computer 3: GIME, MMU, 512K (or 2 MB) |
| [`hardware/`](hardware/) | the board (`coconano_pcb/`) and its printed case (`coconano_case/`), shared by both |
| [`sdcard/`](sdcard/README.md) | **CoCo Nano**, the desktop program that sets up a card for both, syncs back what the machine saved, flashes the board, runs the emulator on a simulated card, captures cartridges and tapes from a real CoCo, syncs a TNFS server's disks into its DISKS folder, serves its disks over DriveWire to the NanoLink bridge, and has the Operator's Manual as its Help |
| [`esp32/nanolink/`](esp32/nanolink/README.md) | the **NanoLink bridge**: firmware for the board's ESP32-DevKitC in FujiNet's place, carrying the NanoLink edition's Becker port to a DriveWire server on the PC over WiFi ([`nanolink.md`](docs/nanolink.md)) |
| [`docs/`](docs/) | the **Operator's Manual** (both machines, FujiNet and NanoLink) and the **Build Manual**, as HTML sources and PDFs, the FujiNet quickstart ([`fujinet.md`](docs/fujinet.md)), NanoLink ([`nanolink.md`](docs/nanolink.md)), and the joystick, headphone and build notes |

Build a core from inside its folder (`make` there); each README says what
it needs. The manuals are built with `coco2/tools/make_manual.sh`.
ROM, cartridge, disk and tape images are never in this
repository -- you supply your own.
