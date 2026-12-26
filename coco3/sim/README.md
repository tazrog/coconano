# Simulation

Everything here runs the synthesised RTL under `iverilog` (13 or later; the
[OSS CAD Suite](https://github.com/YosysHQ/oss-cad-suite-build) has it). Card
images are made with `mkfs.vfat` and loop-mounted through `udisksctl`, so
nothing needs root. Your own ROMs are read from `roms/` at the project root
(`coco3.rom`, and a disk ROM whose name begins with `d`); none is in the
repository.

## The whole machine

```bash
python3 tools/coco3_sim.py --ms 600 --disk roms/Disk21.bin
```

`sim/rtl/tb_coco3.v` is `coco3_top` with the real SDRAM controller
(`sdram_device.v` is the memory), the real card loader and `sd_card_model.v`
holding a FAT32 image. It prints a status line and the 32-column text screen
every `--step` ms:

```
T 400 ok=1 run=1 INIT0=ce instr=70637 pc=010c..ffff wait=0 turbo=0 sd=10
| DISK EXTENDED COLOR BASIC 2.1    |
| COPR. 1982, 1986 BY TANDY        |
```

| Option | |
|---|---|
| `--disk FILE` | a disk ROM for `/ROMS` |
| `--cart FILE` `--cart-at MS` | a cartridge for `/CARTS`, loaded as the menu loads one |
| `--dsk FILE` `--mount-at MS` `--type-at MS` | a disk in drive 0, then `DIR` typed |
| `--tape FILE` | a tape on the deck at `--mount-at` |
| `--auto FILE` | a file for `/AUTO`, started by the auto start |
| `--cfg HEX` | a `COCO3.CFG` with that settings word (`0089`: 2 MB) |
| `--key MS:POS` | a key held 60 ms (`A`=1 ... `Z`=26, `0`=32, ENTER=48), up to 16 |
| `--fire MS` / `--fire2 MS` | the right stick's button 1 / button 2, 150 ms |
| `--frame MS` `--frames N` | the HDMI picture as `frame_<ms>.ppm`, and every N ms after |
| `--trace` | GIME, MMU and SAM writes, interrupts, the PC range |
| `--watch HEX` / `--pwatch HEX` | CPU writes to 16 bytes at a CPU / physical address |
| `--fast` | leave out HDMI, sound and the menu's drawing: a quarter quicker |
| `--verilator` | compile with Verilator (`~/opt/verilator`, or the OSS CAD Suite's; needs `g++`) into `build/vl`, or `build/vl_fast` with `--fast` |
| `--limit S` | wall-clock seconds before the run is stopped regardless |
| `--out DIR` | the work folder; runs that overlap need one each |

iverilog takes about 3 s of wall clock a simulated millisecond, more with
several runs at once. Verilator takes 0.12 s, and 0.08 s with `--fast`, where
the 135 MHz serial clock is left out too (`SIM_FAST_CLK` in `gowin_prims.v`):
a cartridge's title screen, four or five seconds in, is a six-minute run. A cold start has the banner up at 400 ms; a cartridge
asked for at 600 ms has reset the machine by 700, and BASIC enters it some
850 ms after it was asked for.

`$time` in these benches is in **nanoseconds** (`timescale 1ns/1ps`), so one
millisecond is `1e6`.

## The card side, on the real `sd_store.v`

| Run | Bench | What it checks |
|---|---|---|
| `tools/basic_rom_sim.py` | `tb_basic.v` | which file becomes the ROM, the disk ROM on top, `.BIN`, a card shared with a CoCo 2, HARD RESET, `/CUSTOM` and a saved ROM set ignored |
| `tools/sdslot_sim.py` | `tb_sdslot.v` | the two card sockets: the Nano's first, the board's if it is empty |
| `tools/subfolder_sim.py` | `tb_sdfold.v` | folders in the lists, NEW BLANK DISK inside one |
| `tools/tape_multi_sim.py` | `tb_tape.v` | a tape as a cassette: several saves, F6 and F8, the `<<<` and `>>>` marks |
| `tools/rename_sim.py` | | renaming from the menu |
| `tools/secfail_sim.py` | `tb_secfail.v` | a card that stops answering mid-read is answered and recovered from |
| `tools/mountsave_sim.py` | `tb_mountsave.v` | disks and a tape from folders kept across HARD RESET and three power-ups of one FAT32 image; EJECT forgets; a deleted disk is not put back (no root or udisks; Verilator if there is no iverilog) |
| `tools/mkfile_test.py` | | file creation against `fsck.vfat` |

## Module benches

```bash
iverilog -g2012 -I src/video -o /tmp/m.vvp -s tb_menu_keys sim/rtl/tb_menu_keys.v src/io/menu.v
vvp -n /tmp/m.vvp
```

| Bench | Sources beside it | |
|---|---|---|
| `tb_menu_open.v`, `tb_menu_keys.v`, `tb_menu_fuji.v` (F5), `tb_settings_save.v`, `tb_tape_keys.v` | `src/io/menu.v` | the menu's keys, pages and saves |
| `tb_menu_drives.v` | `src/io/menu.v` | DISKS: Right into a drive and on round them, Left ejects (on a disk or the DRIVE row; no EJECT row), R renames |
| `tb_buttons_hold.v` | `src/io/menu.v src/io/buttons.v` | S1/S2 taps and holds, the DISPLAY button |
| `tb_tape_replay.v` | `src/io/tape_player.v` | a motor restart never replays a byte |
| `tb_kbd_frames.v` | `src/io/kbd_bridge.v` | the Pico's frames, the CoCo 3's keys in byte 2 |
| `tb_video.v`, `tb_sdram.v` | `src/gime/`, `src/mem/` | the GIME's video fetch and the SDRAM arbiter |
| `tb_hdmi_de.v`, `tb_hdmi_audio.v`, `tb_pillarbox.v`, `tb_menu_colours.v` | `src/video/` | HDMI and the overlay |

## Test programs

- `sim/carts/mem2m.ccc` -- writes `A`-`E` to blocks `$00`, `$40`, `$80`,
  `$C0`, `$01` through `$FFA2` and reads them back onto the top line: `ABCDE`
  at 2 MB, `DDDDE` at 512K (the four alias). The ninth character is `$FFA2`
  read back after `$40` was written.
- `sim/tapes/tapetest.cas` -- a `CLOADM` tape whose program writes
  `TAPELOADED` on the top line.

## Left from the CoCo 2 core

`tb_dir.v`, `tb_warm.v`, `tb_dskcon.v`, `tb_nitros9.v`, `tb_vdg.v`,
`tb_printer.v` and `sim/coco_tb.py` came with the fork and name modules this
tree does not have (`sam.v`, `mc6847.v`, `coco_memory.v`) or the printer,
which is not built. They are kept for reference and do not run here; the same
tests run in the coco2nano repository.

The 6809 core's own tests are in [`sim/cpu/`](cpu/README.md).
