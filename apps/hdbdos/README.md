# HDB-DOS for the CoCo Nano's FujiNet

HDB-DOS 1.5 DW3 (`hdbdw3cc2.rom`) is the ROM the regular FujiNet uses on a CoCo
2. It comes from [ToolShed](https://github.com/nitros9project/toolshed), whose
source at `645a7f9` builds it byte for byte. This folder builds it for the
Nano:

- `HDB2N.CCC`, for the **FujiNet edition**: `apps/fujidos`'s double-speed and
  slow-server fix, moved over (`coco2-nano.patch`). As released, a program that
  sets `POKE 65497,0` gets `?IO ERROR`, and `POKE 65495,0` is undone. The
  drivers and the fix are above `$E000`, so it is a 16 KB cartridge.
- `HDB2B.CCC`, for **FujiNet Fast**: the Becker port, keeping a program's
  speed. A serial ROM on that edition gives only `?IO ERROR`.

```bash
../fujidos/build.sh     # once
./build.sh
./make_deltas.py        # sdcard/fujirom_deltas.json, for Update a FujiNet ROM…
```

`drives_off.py` makes an HDB-DOS or FujiDOS ROM that starts at `OK` with its
drives off, instead of booting CONFIG. `HDB2B.CCC` made this way can be the CoCo
2's disk ROM, `/ROMS/COCO2/DECB11.ROM` (8 KB; the 16 KB ROMs cannot). On the
whole-machine RTL simulation it was at `OK` 1.50 s after power-up, against 1.42 s
for Disk BASIC 1.1. Not tried yet: the board.

```bash
./drives_off.py HDB2B.CCC DECB11.ROM
```

Tested in the emulator against a DriveWire server, both ROMs: `DIR`, `RUN`,
`SAVE`, and 180 sectors with `DSKI$` at normal speed and with `POKE 65495,0`
and `POKE 65497,0`, the speed kept each time. Not tried yet: a real FujiNet on
the board.

The ROMs hold Tandy's and Microsoft's Disk Extended BASIC and are not kept here.
