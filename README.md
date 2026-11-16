# CoCo Nano

FPGA machines for one board: a Sipeed Tang Nano 20K with HDMI, a Raspberry
Pi Pico USB keyboard bridge, DIN joystick sockets and microSD. Each folder is
a complete core with its own build, documentation and tools; they all load
onto the same hardware.

| Folder | What it is |
|---|---|
| [`coco2/`](coco2/README.md) | **CoCo 2 Nano** -- a Tandy Color Computer 2, with the board's build manual and operator's manual |
| [`coco3/`](coco3/README.md) | **CoCo 3 Nano** -- a Tandy Color Computer 3: GIME, MMU, 512K (or 2 MB) |
| [`tang09/`](tang09/README.md) | **Tang09** -- a new 6809 computer: TangOS, 8 MB, 1280x720 |
| [`hardware/`](hardware/) | the board (`coconanopcb/`), the Full CoCo board (`fullcoco/`) and the printed cases, shared by all three |

Build a core from inside its folder (`make` there); each README says what
it needs. ROM, cartridge, disk and tape images are never in this
repository -- you supply your own.
