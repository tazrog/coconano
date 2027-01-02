#!/usr/bin/env python3
"""drives_off.py -- an HDB-DOS or FujiDOS that starts with its drives off.

    python3 drives_off.py FUJI2.CCC DECB11.ROM

As released, both DOSes start with drives 0-3 on the FujiNet and boot CONFIG
from it.  The ROM this writes starts at OK with drives 0-3 the SD card's, as
after DRIVE OFF; DRIVE ON gives them back to the FujiNet.  Its DriveWire
routines are untouched, so programs still reach the network through it.

It replaces the start of BOOTUP (the SHIFT test before the autoboot, $D96A)
with LDB #4 / STB HDFLAG / RTS: six bytes.  An 8 KB HDB-DOS written this way
can be the CoCo 2's disk ROM, /ROMS/COCO2/DECB11.ROM.  A 16 KB FujiDOS cannot:
the firmware takes a file that size in /ROMS for a BASIC.

The ROMs hold Tandy's and Microsoft's Disk Extended BASIC: bring your own.
"""
import sys

BOOTUP = bytes.fromhex("867fb7ff02b6ff0043844026")   # LDA #$7F / STA $FF02 ... BNE
OFF = bytes.fromhex("c604f7014e39")                   # LDB #4 / STB $014E / RTS


def drives_off(rom):
    if rom.count(BOOTUP) != 1:
        raise ValueError("not an HDB-DOS 1.5 or FujiDOS 1.2 ROM as released "
                         "or as the SD card program makes it (or already done)")
    return rom.replace(BOOTUP, OFF + BOOTUP[len(OFF):])


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    try:
        out = drives_off(open(sys.argv[1], "rb").read())
    except (OSError, ValueError) as e:
        sys.exit(f"{sys.argv[1]}: {e}")
    with open(sys.argv[2], "wb") as f:
        f.write(out)
    print(f"wrote {sys.argv[2]}, {len(out)} bytes: starts with its drives off")
    if len(out) >= 16384:
        print("note: 16 KB, so it works from CARTS or /FUJI, not as the disk ROM in /ROMS")
