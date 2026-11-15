#!/usr/bin/env python3
"""The menu's fixed labels, as the starting contents of sd_store's name RAM.

    python3 tools/gen_menu_text.py        # writes src/sd/menu_text.hex

The home page's and SETTINGS' row labels used to be string constants in
menu_overlay.v, chosen by a case on the row.  Selecting among eighteen 24-byte
strings is a wide multiplexer, and on a part that is full it cost about 250
logic cells.  The name RAM already has a read port into the overlay, and the
block 1024-1535 had room, so the labels live there now, loaded with the
bitstream, and the overlay reads them the way it reads a file name.

The name RAM (2048 bytes, one block RAM):
    0-1023      the catalogue: 128 entries x 8 characters (written by the scan)
    1024-1343   home-page labels, row r at 1024 + 32*r, 24 characters
    1344-1407   name slots, slot s at 1344 + 8*s (written by sd_store)
    1408-1535   SETTINGS labels, row r at 1408 + 16*r, 16 characters
    1536-2047   the printer's buffer, and the print viewer's page
Every one of those addresses is bits put side by side -- no adder.
"""
import os

ROOT_LABELS = [
    "ROM",
    "CARTS                  >",
    "DISKS                  >",
    "TAPES                  >",
    "ROM SETS / CUSTOM ROMS >",
    "SETTINGS               >",
    "PRINTS                 >",
    "RESET",
    "HARD RESET  (COLD START)",
    "EXIT",
]
SET_LABELS = [
    "< BACK",
    "ARTIFACT COLOR",
    "ASPECT RATIO",
    "VDG CHIP",
    "VIDEO STANDARD",
    "DISPLAY",
    "HDMI AUDIO",
    "SPEED POKE",
]
ROOT_BASE, ROOT_STRIDE, ROOT_W = 1024, 32, 24
SLOT_BASE = 1344
SET_BASE, SET_STRIDE, SET_W = 1408, 16, 16


def image():
    """The 2048 bytes the name RAM starts with."""
    assert len(ROOT_LABELS) <= 10 and len(SET_LABELS) <= 8
    ram = bytearray(b" " * 2048)
    for r, s in enumerate(ROOT_LABELS):
        assert len(s) <= ROOT_W, s
        a = ROOT_BASE + ROOT_STRIDE * r
        ram[a:a + ROOT_W] = s.ljust(ROOT_W).encode()
    # slot 2: the ROM list's STANDARD row, drawn as a name
    ram[SLOT_BASE + 16: SLOT_BASE + 24] = b"STANDARD"
    for r, s in enumerate(SET_LABELS):
        assert len(s) <= SET_W, s
        a = SET_BASE + SET_STRIDE * r
        ram[a:a + SET_W] = s.ljust(SET_W).encode()
    return ram


def main():
    here = os.path.dirname(os.path.abspath(__file__))
    out = os.path.join(os.path.dirname(here), "src", "sd", "menu_text.hex")
    with open(out, "w") as f:
        f.write("\n".join("%02x" % b for b in image()) + "\n")
    print("wrote", os.path.relpath(out, os.path.dirname(here)))


if __name__ == "__main__":
    main()
