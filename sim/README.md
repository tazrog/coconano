# Disk controller testbench

When this was written there was no Verilog simulator on this machine, so every
change to `src/io/fdc1793.v` had to be argued from the code rather than tested.
That is how several wrong versions of the write-protect bit and the HALT/NMI
handshake got as far as the board.  `iverilog` is installed now -- see
[Real-RTL testbenches](#real-rtl-testbenches) below.

This closes the gap for the part that matters. It boots the real Color BASIC
and Disk Extended Color BASIC images against a Python port of the FPGA's disk
controller, points them at a real `.DSK`, types `DIR`, and prints the screen.

```bash
make sim
```

The 6809 core is [MC6809](https://pypi.org/project/MC6809/), GPL v3. It is
**not** vendored into this tree — the script downloads it into `sim/.deps/` on
first run, which keeps the licence boundary clean.

## What it does and does not model

`FDC` in `coco_tb.py` is a line-by-line port of `fdc1793.v`: the same status
layouts, the same command decode, the same DRQ/INTRQ/HALT conditions. If the
two disagree, the port is wrong and should be corrected — it is meant to track
the hardware, not replace it.

Both PIAs are modelled properly -- `PIA` in `coco_tb.py` is a port of
`pia6821.v`, including the port A / port B readback asymmetry and the
"reading the data register clears the interrupt flags" behaviour the whole
interrupt scheme rests on. Video timing drives HS on PIA0 CA1 and FS on CB1 at
the real rates, so the 60 Hz interrupt fires and the CPU takes IRQs (about 3300
in a typical run). That matters because DECB's disk NMI handler begins with
`ANDCC #$AF`, which unmasks interrupts at exactly the point where the hardware
misbehaves.

Still stubbed: the VDG, the SAM, and sound. The screen is read straight out of
video RAM at `$0400`.

Crucially, the sector data comes **straight from the file**. The FAT32
catalogue, the cluster-chain walk and the SD read in `sd_store.v` are not
modelled at all, so a fault in those is invisible here. That is deliberate:
it makes the testbench answer exactly one question — *is the controller's
handshake with RS-DOS correct?* — and leaves the storage path to the
on-screen diagnostics.

## What it has ruled out

The hardware fails on the first disk operation of a session and works on every
one after. The testbench reproduces that sequence exactly -- DECB booting
against an empty drive, the disk appearing afterwards -- and does **not**
reproduce the failure. Ruled out so far:

| Suspected | Result |
|---|---|
| The controller handshake | Passes on all three revisions of it |
| Interrupts being unmasked by the NMI handler | Modelled, thousands taken, still passes |
| Slow sector fetch tripping DECB's timeout | Swept to 111 ms; DECB waits longer |
| The `$0982` transfer-flag parity | Reaches `DIR` as `$00`, which is the working value |
| Disk inserted after boot rather than before | Reproduced; still passes |

What is left that the model does not have: the SAM, the VDG, the exact cycle
timing of the 6809 core (`sim/cpu/` checks that), and the fact that on real hardware DECB's ROM image
lives in main RAM behind the cartridge decode rather than in a separate array.

## Running variants

`run()` takes `end_dly` and `use_halt`, which reproduce earlier revisions of
the controller, so a behaviour change can be compared against the version that
was on the board rather than guessed at.

## Real-RTL testbenches

`sim/rtl/` runs the synthesised modules themselves under `iverilog`: CPU, SAM,
RAM, ROM, both PIAs, the WD1793 and the VDG.  The testbench stands in for
`sd_store` and the card, and `gowin_prims.v` supplies a behavioural `DPB`.

- `tb_dskcon.v` -- calls DSKCON twice the way `DIR` does.  It needs its own
  stub as the BASIC image, so run it in a scratch directory with
  `cp rom_basic_dskcon.hex rom_basic.hex` (`coco_memory.v` reads that bare
  name from the working directory).  Given the real `rom_basic.hex` instead it
  boots Color BASIC, sits in its RAM-sizing loop and never reaches DSKCON --
  which looks exactly like a hang.  Its three required defines:

  ```bash
  iverilog -g2012 -s tb_dskcon -DSD_LATENCY=200 -DDONE_PC="16'h800E" \
    -DLIMIT_MS=900 -o dsk.vvp ...
  ```

  `DONE_PC` is the stub's `BRA *` after the second DSKCON call, at `$800E`.
  `+slow_first=<pclk cycles>` makes the FIRST read take that long, as a card
  does; before 2026-09-21 the condition was inverted and it made every read
  *after* the first the slow one instead.
- `tb_dir.v`, `tb_warm.v` -- load Disk BASIC, mount a `.DSK` and type `DIR`
  through the keyboard matrix.  `+skipmotor=1` skips DECB's two 0.6 s spin-up
  delays.
- `tb_sdfold.v`, `tb_sdtool.v`, `tb_basic.v` -- the real `sd_store.v` against
  `sd_card_model.v` and a real FAT32 image.  Driven by `tools/subfolder_sim.py`,
  `coco2_sdcard/tests/test_rtl.py` and `tools/basic_rom_sim.py`.
- `tb_vdg.v` -- `video_timing` + `mc6847` + the character ROM drawing one line,
  text or RG6 artifact colour, normal or PC MONITOR pillarbox (`+narrow=1`).
  Driven by `tools/vdg_narrow_sim.py`, which checks every VDG pixel lands where
  the 3-to-2 pillarbox puts it with the colour the normal layout gives it.
- `tb_hdmi_de.v` -- the real `hdmi_tx` with `+mon=1` as PC MONITOR: prints each
  run of non-control TMDS characters on a line, which is what a DVI sink takes
  for pixels.  Monitor mode must be one run, 640 long, starting at 40.
- `tb_xmem.v` -- the extended-memory port end to end: `xmem_port`, `xmem_ram`,
  nand2mario's `sdram.v` and the behavioural `sdram_device.v` (copied from the
  CoCo 3 tree).  Runs of bytes, a read straight after an address change, the
  wrap at 1 MB, every bank, and the data held across 2 ms of refresh, with
  accesses 15 pclk apart (the ROM's closest are 195):
  `iverilog -o /tmp/x.vvp sim/rtl/tb_xmem.v sim/rtl/sdram_device.v src/mem/xmem.v src/mem/sdram.v && vvp /tmp/x.vvp`
- `tb_secfail.v` -- the real `sd_store` against a card that answers one read's
  command and then withholds its data token (`card.deadarm`, set from the
  testbench).  The token wait expires and the failure must be ANSWERED and
  recovered from; swallowing it froze the machine in a way no CoCo reset could
  clear.  **This is the one fault path the testbenches above cannot reach**,
  because they stand in for `sd_store` rather than running it.  Driven by
  `tools/secfail_sim.py`; `sd_store`'s `TOK_SEC` parameter shrinks the 340 ms
  wait so it runs in seconds.
- `tb_buttons_hold.v` -- `buttons.v`'s `button_tap` into `menu.v`: S1/S2
  taps act as the button is let go; S2 held switches HDMI TV / PC MONITOR and
  S1 held 480p NTSC / 576p PAL, each saved, every hold switching (the press
  that began it does nothing); nothing during the boot guard.
- `tb_menu_open.v` -- `menu.v` on its own: the menu appears only when the card
  gave the machine no BASIC, and takes itself away when one arrives.  Runs in
  under a minute with no card image.

```bash
iverilog -g2012 -o /tmp/m.vvp -s tb_menu_open sim/rtl/tb_menu_open.v src/io/menu.v
vvp -n /tmp/m.vvp
```
- `tb_menu_keys.v` -- `menu.v` on its own too: Page Up / Page Down move 16
  rows and stop at the ends, and picking a tape closes the menu so that F12
  opens it in TAPES again on the same row. Same command with `tb_menu_keys`.

Expect about 0.62 s of wall clock per millisecond simulated.  vvp buffers its
output, so write the log to a file rather than piping it through `tail`.

## A trap in these testbenches

`$time` here is in **nanoseconds** (`timescale 1ns/1ps`), so one millisecond is
`1e6`.  Several older prints divide by `1e9` and therefore report `0 ms` for
everything; do not copy them, and do not trust a "0 ms" in old output.

- `tb_menu_colours.v` -- the real `menu_overlay.v` and character ROM drawing
  one whole frame, root / DISKS / SETTINGS / TAPES, with a stub for the name
  RAM. `python3 tools/menu_render.py` runs all four and writes
  `sim/menu_scene0..3.png`: the menu's layout and colours, checked without a
  build.
