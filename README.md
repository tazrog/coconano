# CoCo Nano

A Tandy Color Computer 2 and a Color Computer 3 on one small board, **with
sockets for real Color Computer joysticks**.

![The back of the CoCo Nano: two joystick sockets, HDMI, the DISPLAY button, keyboard and power](docs/img/ports_back.png)

- **Real CoCo joysticks.** The two DIN sockets are the same as a CoCo's: plug
  in the original Tandy sticks, the 26-3008 or any Deluxe (26-3012, 26-3012A,
  26-3012B), with no adapter. Both buttons of a two-button Deluxe work. A USB
  gamepad works too, if you have no sticks.
- **FPGA, not emulation**: a Sipeed Tang Nano 20K, with HDMI picture and sound.
- **A USB keyboard**, through a Raspberry Pi Pico.
- **Cartridges, disks and tapes from a microSD card**, picked from an
  on-screen menu.
- **FujiNet** built in, on an ESP32-DevKitC: WiFi and network disks.

The board is REV 7: built, tested and working. Start with the
[Operator's Manual](docs/CoCo_Nano_Operators_Manual.pdf), or the
[Build Manual](docs/CoCo_Nano_Build_Manual.pdf) to make one, with its parts
list and costs.

Each folder below is a complete core or part with its own build, documentation
and tools; both cores load onto the same hardware.

| Folder | What it is |
|---|---|
| [`coco2/`](coco2/README.md) | **CoCo 2 Nano** -- a Tandy Color Computer 2: 64K, the MC6847, the menu, a virtual printer, 8 MB of extended memory; its own BASIC with FujiNet drives, [`superbasic/`](coco2/superbasic/README.md); and [`emu/`](coco2/emu/README.md), the **CoCo Nano Emulator** for Linux (both machines, and FujiNet through FujiNet-PC) |
| [`coco3/`](coco3/README.md) | **CoCo 3 Nano** -- a Tandy Color Computer 3: GIME, MMU, 512K (or 2 MB) |
| [`hardware/`](hardware/) | the board (`coconano_pcb/`) and its printed case (`coconano_case/`), shared by both |
| [`sdcard/`](sdcard/README.md) | **CoCo Nano**, the desktop program that sets up a card for both, syncs back what the machine saved, flashes the board, runs the emulator on a simulated card, captures cartridges and tapes from a real CoCo, sends disks to a TNFS server and syncs them back, starts and stops this computer's TNFS server and the CoCoAI server (AICHAT's bridge to Ollama), and has the Operator's Manual as its Help |
| [`esp32/fujinet-fast/`](esp32/fujinet-fast/README.md) | **FujiNet Fast**: FujiNet patched for the board's ESP32-DevKitC on the FujiNet Fast edition's Becker port at 1,000,000 baud (patch and build script) |
| [`archive/`](archive/README.md) | work set aside: the **NanoLink** bridge to a DriveWire server, and the SD program's DriveWire tab |
| [`docs/`](docs/) | the **Operator's Manual** (both machines, and FujiNet), the **Build Manual** and the **[SUPER COCO NANO BASIC Manual](docs/SUPER_COCO_NANO_BASIC_Manual.pdf)** (the CoCo 3's BASIC: lessons, FujiNet drives, extended memory, every keyword) and the **[SUPER COCO2 NANO BASIC Manual](docs/SUPER_COCO2_NANO_BASIC_Manual.pdf)** (the same for the CoCo 2's), as HTML sources and PDFs, the FujiNet quickstart ([`fujinet.md`](docs/fujinet.md)), and the joystick, headphone and build notes |

Build a core from inside its folder (`make` there); each README says what
it needs. The manuals are built with `coco2/tools/make_manual.sh`.
ROM, cartridge, disk and tape images are never in this
repository -- you supply your own.

## Licence

The project's own work is under the [MIT License](LICENSE). Some files come
from, or build on, other projects and keep their licences, and because of them
the firmware files on the releases page are under the GPL v3 as a whole:
[`THIRD_PARTY.md`](THIRD_PARTY.md) lists every one.
