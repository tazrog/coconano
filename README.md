# CoCo Nano

FPGA machines for one board: a Sipeed Tang Nano 20K with HDMI, a Raspberry
Pi Pico USB keyboard bridge, DIN joystick sockets and microSD. Each folder is
a complete core with its own build, documentation and tools; they all load
onto the same hardware.

| Folder | What it is |
|---|---|
| [`coco2/`](coco2/README.md) | **CoCo 2 Nano** -- a Tandy Color Computer 2: 64K, the MC6847, the menu, a virtual printer, 1 MB of extended memory |
| [`coco3/`](coco3/README.md) | **CoCo 3 Nano** -- a Tandy Color Computer 3: GIME, MMU, 512K (or 2 MB) |
| [`hardware/`](hardware/) | the board (`coconanopcb/`), the Full CoCo board (`fullcoco/`) and the printed cases, shared by both |
| [`sdcard/`](sdcard/README.md) | **Nano SD Card**, the desktop program that sets up a card for both, syncs back what the machine saved, and flashes the board |
| [`docs/`](docs/) | the **Operator's Manual** (both machines) and the **Build Manual**, as HTML sources and PDFs, and the joystick, headphone and build notes |

Build a core from inside its folder (`make` there); each README says what
it needs. The manuals are built with `coco2/tools/make_manual.sh`.
ROM, cartridge, disk and tape images are never in this
repository -- you supply your own.
