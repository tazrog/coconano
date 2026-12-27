# What is not under the MIT License

The CoCo Nano's own work is under the [MIT License](LICENSE): the board, the
case, the 6809 core, BASIC, the menu, the tools, the desktop program and the
manuals. The files below come from other projects, or are derived from them,
and **keep those projects' licences**. A licence notice in a file itself
always wins over this list.

## Built files are GPL v3

These contain GPL parts, so each is under the GPL v3 as a whole
([`LICENSES/GPL-3.0.txt`](LICENSES/GPL-3.0.txt)), whatever licence its other
source files have:

- every FPGA bitstream (`.fs`) and firmware zip, of both machines
- the CoCo Nano Emulator, and the test emulators `cocomini` and `cocomini3`
- the FujiNet Fast firmware for the ESP32
- the CoCoAI chat program (AICHAT), which links `libfujinet-coco.a`

## GPL v3 or later: from XRoar, by Ciaran Anscomb

<https://www.6809.org.uk/xroar/>

| Files | What comes from XRoar |
|---|---|
| `coco2/tools/gen_charrom.py`, `coco3/tools/gen_charrom.py`, and the character ROM files they generate (`charrom.hex`, `charrom_init.vh`, `charrom.v`) | the MC6847T1 lower-case glyphs |
| `sdcard/printout.py` | the same glyphs |
| `coco2/src/sound/coco_audio.v`, `coco3/src/sound/coco_audio.v` | the gain and offset tables, and the structure around them |
| `coco2/src/video/mc6847.v`, `coco2/tools/sam_vcounter.py`, `coco3/tools/sam_vcounter.py` | the SAM's counter chain and the VDG's sampling |
| `coco3/src/gime/gime_mmu.v`, `gime_regs.v`, `gime_video.v` | the GIME's address decode and register details |
| `coco3/tools/gen_palette.py`, and the `palette.hex` it generates | the measured palette voltages |
| `coco3/src/cpu/cpu6309e.v` | the 6309's behaviour, checked against `hd6309.c` |
| `coco2/emu/src/machine.c`, `coco2/nanobasic/tools/cocomini.c`, `coco3/basic/tools/cocomini3.c`, `coco*/sim/cpu/ref6809.c`, `coco3/sim/cpu/ref6309.c` | linked with XRoar's CPU sources, which are downloaded when needed and not kept here |

`coco2/sim/coco_tb.py` and `coco3/sim/coco_tb.py` use the MC6809 Python
package, GPL v3, which they download.

## GPL v3: from FujiNet

| Files | From |
|---|---|
| `esp32/fujinet-fast/fujinet-fast.patch` | a patch to [fujinet-firmware](https://github.com/FujiNetWIFI/fujinet-firmware); `build.sh` fetches the source it applies to |
| `cocoai/lib/libfujinet-coco.a` | built from [fujinet-lib](https://github.com/FujiNetWIFI/fujinet-lib), whose source is there |

## Other licences

| Files | From | Licence |
|---|---|---|
| `coco2/src/mem/sdram.v`, `coco3/src/sdram/sdram.v` | [nand2mario](https://github.com/nand2mario/sdram-tang-nano-20k) | Apache 2.0 ([`docs/LICENSE.sdram.md`](docs/LICENSE.sdram.md)) |
| `coco2/src/cpu/mc6809i.v`, `coco3/src/cpu/mc6809i.v` (modified; a test reference, not in the firmware) | Greg Miller | BSD 3-clause ([`docs/LICENSE.mc6809.md`](docs/LICENSE.mc6809.md)) |
| `coco*/tools/pico/pico_sdk_import.cmake` | Raspberry Pi (Trading) Ltd. | BSD 3-clause |
| `cocoai/hirestxt/` | Pierre Sarrazin | public domain (its [`README.md`](cocoai/hirestxt/README.md)) |
| Fira Sans and Fira Mono, embedded in the manual PDFs | The Mozilla Foundation and others | SIL Open Font License |

## No licence stated by the original

The patches in `apps/fujidos/` and `apps/hdbdos/`, and
`sdcard/fujirom_deltas.json`, change
[FujiDOS](https://github.com/RichStephens/fujidos-coco) and HDB-DOS
([ToolShed](https://github.com/nitros9project/toolshed)), whose sources carry
no licence we could find. They hold the changes only. The originals are
downloaded from their authors, are not in this repository, and are not covered
by the licence here.

## Not here at all

Color BASIC, Extended Color BASIC, Disk Extended Color BASIC and the CoCo 3's
ROM belong to their owners. None is in this repository, its history, or any
release: supply your own. The same goes for commercial cartridges, disks and tapes.

Tandy, TRS-80 and Color Computer are trademarks of their owners. This project
is not affiliated with or endorsed by them.
