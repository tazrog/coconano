# Simulation

Two kinds of simulation check the machine without a board: a Python model
that boots the real ROMs, and testbenches that run the synthesised Verilog
itself under `iverilog`. Both read your own ROM images from a `roms/` folder
beside the project; none is in this repository.

The 6809 core has its own checks in [`cpu/`](cpu/README.md).

## The machine model: `coco_tb.py`

```bash
make sim
```

boots Color BASIC and Disk Extended Color BASIC against a Python port of the
FPGA's disk controller, points them at a real `.DSK`, types `DIR` and prints
the screen. Many tools in `tools/` drive it to trace sound, video, tape and
printer traffic on the real ROMs.

The 6809 is the [MC6809](https://pypi.org/project/MC6809/) Python package
(GPL v3), **not** vendored here: the script downloads it into `sim/.deps/` on
first run, and patches its timing in memory.

What it models:

- **`FDC`** is a line-by-line port of `fdc1793.v`: the same status layouts,
  command decode and DRQ/INTRQ/HALT conditions. If the two disagree, the port
  is wrong.
- **`PIA`** is a port of `pia6821.v`, including the port A / port B read-back
  asymmetry and the flags cleared by reading a data register.
- **Video timing** drives HS on PIA0 CA1 and FS on CB1 at the real rates, so
  the 60 Hz interrupt runs.
- **The joystick comparator** as `coco_joystick.v` has it, with the axis
  chosen by PIA0 CA2/CB2 and the fire buttons on keyboard rows 0 and 1, so a
  cartridge waiting on a stick or a button can be started.

Not modelled: the VDG and SAM (the screen is read straight out of `$0400`) and
the card. Sector data comes straight from the file, so this answers whether
the controller's handshake with RS-DOS is right; the storage path is checked
by the RTL testbenches below.

`run()` takes `end_dly` and `use_halt` to compare controller variants.

## RTL testbenches: `rtl/`

These run the modules that go into the bitstream. `gowin_prims.v` supplies a
behavioural `DPX9B`; `tools/cartstore_sim.py` can use Gowin's own simulation
model instead when the IDE is installed.

| Testbench | What it runs | Driven by |
|---|---|---|
| `tb_dskcon.v` | CPU, memory, PIAs and WD1793 calling DSKCON twice the way `DIR` does, from a stub BASIC (see below) | by hand |
| `tb_dir.v`, `tb_warm.v` | Disk BASIC loading, a `.DSK` mounted, `DIR` typed through the keyboard matrix; `+skipmotor=1` skips the spin-up delays | by hand |
| `tb_sdfold.v` | the real `sd_store.v` against `sd_card_model.v` and a FAT32 image: folders, loads, disks across folder changes, NEW BLANK DISK, renames, CSAVE into a folder | `tools/subfolder_sim.py` |
| `tb_mountsave.v` | `sd_store.v` over three power-ups of one FAT32 image: disks and a tape from folders mounted, EJECT, HARD RESET keeping them, all put back at power-up, and a deleted disk not | `tools/mountsave_sim.py` (no root or udisks; Verilator if there is no iverilog) |
| `tb_sdtool.v` | `sd_store.v` reading a card written by the SD card program, F5's `/FUJI` cartridge included | `sdcard/tests/test_rtl.py` |
| `tb_basic.v` | how `/ROMS` becomes the machine, and that `/CUSTOM` and a saved ROM set are ignored | `tools/basic_rom_sim.py` |
| `tb_tape.v` | tape playback and recording, several programs on one tape | `tools/tape_multi_sim.py` |
| `tb_printer.v` | print jobs filed on a FAT32 card, catalogued in /PRINTS, and read back through the menu's viewer page by page | `tools/printer_sim.py` |
| `tb_cartstore.v` | the cartridge store in the RAM's ninth bits, under an all-RAM fill | `tools/cartstore_sim.py` |
| `tb_sdslot.v` | the two SD sockets: a card in the Nano's slot, in the header socket, in both, in neither | `tools/sdslot_sim.py` |
| `tb_secfail.v` | a card that withholds a read's data: the failure must be answered and recovered from | `tools/secfail_sim.py` |
| `tb_nitros9.v` | NitrOS-9 booting from its floppy to `OS9:` | `tools/nitros9_rtl_sim.sh` |
| `tb_vdg.v` | `video_timing`, `mc6847` and the character ROM drawing a line, text or artifact colour, normal or PC MONITOR pillarbox (`+narrow=1`) | `tools/vdg_narrow_sim.py` |
| `tb_hdmi_de.v` | `hdmi_tx` in PC MONITOR mode: the active line must be one run of 640 starting at 40 | by hand |
| `tb_hdmi_audio.v` | `hdmi_tx`'s data islands, decoded by a software HDMI sink | `tools/hdmi_audio_check.py` |
| `tb_becker.v` | the FujiNet Fast edition's Becker port, `becker_uart.v`: frames at 1,000,000 baud, a loopback, both FIFOs full, a line 3% off speed, a glitch, reset | by hand |
| `tb_xmem.v` | the extended-memory port, the SDRAM controller and `sdram_device.v`: runs, address changes, the 1 MB wrap, every bank, refresh | `tools/xmem_examples_check.py` |
| `tb_buttons_hold.v` | S1/S2 taps and 1.5 s holds into `menu.v`; nothing during the boot guard; the S2 hold and the DISPLAY button stepping through the four display modes | by hand |
| `tb_menu_open.v` | the menu appearing only when the card gave no BASIC, on the home page | by hand |
| `tb_fuji_off.v` | F4's typing (`fuji_off.v`): SHIFT through the cold start, DRIVE OFF and ENTER, the key timing, and when nothing is typed | by hand |
| `tb_menu_fuji.v` | F5: loads the FujiNet cartridge, or opens CARTS when there is none | by hand |
| `tb_menu_keys.v` | Page Up / Page Down, and a picked tape reopening TAPES | by hand |
| `tb_menu_drives.v` | RIGHT / LEFT putting a disk in a drive, moving it round the drives and ejecting it; no EJECT row, LEFT on the DRIVE row emptying that drive; R opening the rename editor | by hand |
| `tb_menu_prints.v` | PRINTS: its key, the list, and the viewer's paging (DOWN on from the screen's end and into the next page, UP back), no rename there; SETTINGS without KEYBOARD LAYOUT or SPEED POKE, and no ROM SETS row | by hand |
| `tb_kbd_bridge.v` | the keyboard link, modern layout only: the matrix from 0xA6 frames, the menu keys from 0xA5, bad checksums dropped, keys released when 0xA6 stops | by hand |
| `tb_settings_save.v` | SETTINGS saved once on leaving, only if changed; S1/S2 holds still saving at once; an old card's SPEED POKE bits masked off | by hand |
| `tb_tape_keys.v` | F6 / F8 working the tape at any time, menu closed or on any page | by hand |
| `tb_menu_colours.v` | `menu_overlay.v` drawing whole frames | `tools/menu_render.py` (writes `sim/menu_scene*.png`) |

The menu testbenches need no card image and run in under a minute:

```bash
iverilog -g2012 -o /tmp/m.vvp -s tb_menu_open sim/rtl/tb_menu_open.v src/io/menu.v
vvp -n /tmp/m.vvp
```

`tb_xmem.v`:

```bash
iverilog -o /tmp/x.vvp sim/rtl/tb_xmem.v sim/rtl/sdram_device.v src/mem/xmem.v src/mem/sdram.v && vvp /tmp/x.vvp
```

`tb_becker.v`, in under a second:

```bash
iverilog -g2012 -o /tmp/b.vvp sim/rtl/tb_becker.v src/io/becker_uart.v && vvp -n /tmp/b.vvp
```

`tb_dskcon.v` needs its own stub as the BASIC image, so run it in a scratch
directory with `cp rom_basic_dskcon.hex rom_basic.hex` (`coco_memory.v` reads
that name from the working directory); given the real image it sits in Color
BASIC's RAM test and never reaches DSKCON. It takes three defines, and
`+slow_first=<pclk cycles>` makes the first sector read slow, as a card's is:

```bash
iverilog -g2012 -s tb_dskcon -DSD_LATENCY=200 -DDONE_PC="16'h800E" \
  -DLIMIT_MS=900 -o dsk.vvp ...
```

## Notes

- Expect about 0.62 s of wall clock per millisecond simulated.
- vvp buffers its output: write the log to a file rather than piping it
  through `tail`.
- `$time` is in **nanoseconds** (`timescale 1ns/1ps`), so a millisecond is
  `1e6`.
