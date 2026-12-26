# CoCo Nano

FPGA machines for one board (REV 7, built, tested and working): a Sipeed Tang Nano 20K with HDMI, a Raspberry
Pi Pico USB keyboard bridge, DIN joystick sockets and microSD. Each folder is
a complete core with its own build, documentation and tools; they all load
onto the same hardware.

| Folder | What it is |
|---|---|
| [`coco2/`](coco2/README.md) | **CoCo 2 Nano** -- a Tandy Color Computer 2: 64K, the MC6847, the menu, a virtual printer, 8 MB of extended memory; and [`emu/`](coco2/emu/README.md), the **CoCo Nano Emulator** for Linux (both machines, and FujiNet through FujiNet-PC) |
| [`coco3/`](coco3/README.md) | **CoCo 3 Nano** -- a Tandy Color Computer 3: GIME, MMU, 512K (or 2 MB) |
| [`hardware/`](hardware/) | the board (`coconano_pcb/`) and its printed case (`coconano_case/`), shared by both |
| [`sdcard/`](sdcard/README.md) | **CoCo Nano**, the desktop program that sets up a card for both, syncs back what the machine saved, flashes the board, runs the emulator on a simulated card, captures cartridges and tapes from a real CoCo, sends disks to a TNFS server and syncs them back, starts and stops this computer's TNFS server and the CoCoAI server (AICHAT's bridge to Ollama), and has the Operator's Manual as its Help |
| [`esp32/fujinet-fast/`](esp32/fujinet-fast/README.md) | **FujiNet Fast**: FujiNet patched for the board's ESP32-DevKitC on the FujiNet Fast edition's Becker port at 1,000,000 baud (patch and build script) |
| [`archive/`](archive/README.md) | work set aside: the **NanoLink** bridge to a DriveWire server, and the SD program's DriveWire tab |
| [`docs/`](docs/) | the **Operator's Manual** (both machines, and FujiNet) and the **Build Manual**, as HTML sources and PDFs, the FujiNet quickstart ([`fujinet.md`](docs/fujinet.md)), and the joystick, headphone and build notes |

Build a core from inside its folder (`make` there); each README says what
it needs. The manuals are built with `coco2/tools/make_manual.sh`.
ROM, cartridge, disk and tape images are never in this
repository -- you supply your own.

## Licence

The project's own work is under the [MIT License](LICENSE). Some files come
from, or build on, other projects and keep their licences, and because of them
the firmware files on the releases page are under the GPL v3 as a whole:
[`THIRD_PARTY.md`](THIRD_PARTY.md) lists every one.
