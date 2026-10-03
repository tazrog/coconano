#!/usr/bin/env python3
"""Generate the MC6847 / MC6847T1 internal character generator ROM.

The VDG's alphanumeric mode uses a 64-entry 5x7 uppercase font.  The six
character-code bits map to ASCII in two halves:

    VDG $00-$1F  ->  ASCII $40-$5F   @ A..Z [ \\ ] ^ _
    VDG $20-$3F  ->  ASCII $20-$3F   space ! " # .. ?

A second 64-glyph half follows, holding the MC6847T1's lowercase set, taken
from the real part's character ROM.  A T1 only uses it once its lowercase mode
is on (PIA1 PB4 = GM0, i.e. POKE 65314,16) -- see mc6847.v.  Those are glyphs
64-95, corresponding to ASCII $60-$7F.  Glyphs 96-127 are unused and left
blank.

Each glyph is emitted into an 8-pixel-wide, 12-scanline cell: the 5x7 bitmap is
left-aligned with three blank columns to its right, and sits on scanlines
GLYPH_TOP..GLYPH_TOP+6 with blank scanlines above and below.

Output is a $readmemh file of 128 * 16 = 2048 bytes, indexed by
{half, char_code[5:0], row[3:0]}.
"""

import argparse
import sys
from pathlib import Path

GLYPH_TOP = 2          # blank scanlines above the 7-row glyph
CELL_ROWS = 16        # padded to 16 so the ROM indexes as {char[5:0], row[3:0]}

# Each glyph is 7 strings of 5 characters.  '#' is foreground, '.' background.
GLYPHS = {
    "@": [".###.", "#...#", "#.###", "#.###", "#....", "#...#", ".###."],
    "A": ["..#..", ".#.#.", "#...#", "#...#", "#####", "#...#", "#...#"],
    "B": ["####.", "#...#", "#...#", "####.", "#...#", "#...#", "####."],
    "C": [".###.", "#...#", "#....", "#....", "#....", "#...#", ".###."],
    "D": ["####.", "#...#", "#...#", "#...#", "#...#", "#...#", "####."],
    "E": ["#####", "#....", "#....", "###..", "#....", "#....", "#####"],
    "F": ["#####", "#....", "#....", "###..", "#....", "#....", "#...."],
    "G": [".###.", "#...#", "#....", "#.###", "#...#", "#...#", ".####"],
    "H": ["#...#", "#...#", "#...#", "#####", "#...#", "#...#", "#...#"],
    "I": [".###.", "..#..", "..#..", "..#..", "..#..", "..#..", ".###."],
    "J": ["..###", "...#.", "...#.", "...#.", "...#.", "#..#.", ".##.."],
    "K": ["#...#", "#..#.", "#.#..", "##...", "#.#..", "#..#.", "#...#"],
    "L": ["#....", "#....", "#....", "#....", "#....", "#....", "#####"],
    "M": ["#...#", "##.##", "#.#.#", "#.#.#", "#...#", "#...#", "#...#"],
    "N": ["#...#", "#...#", "##..#", "#.#.#", "#..##", "#...#", "#...#"],
    "O": [".###.", "#...#", "#...#", "#...#", "#...#", "#...#", ".###."],
    "P": ["####.", "#...#", "#...#", "####.", "#....", "#....", "#...."],
    "Q": [".###.", "#...#", "#...#", "#...#", "#.#.#", "#..#.", ".##.#"],
    "R": ["####.", "#...#", "#...#", "####.", "#.#..", "#..#.", "#...#"],
    "S": [".####", "#....", "#....", ".###.", "....#", "....#", "####."],
    "T": ["#####", "..#..", "..#..", "..#..", "..#..", "..#..", "..#.."],
    "U": ["#...#", "#...#", "#...#", "#...#", "#...#", "#...#", ".###."],
    "V": ["#...#", "#...#", "#...#", "#...#", "#...#", ".#.#.", "..#.."],
    "W": ["#...#", "#...#", "#...#", "#.#.#", "#.#.#", "##.##", "#...#"],
    "X": ["#...#", "#...#", ".#.#.", "..#..", ".#.#.", "#...#", "#...#"],
    "Y": ["#...#", "#...#", ".#.#.", "..#..", "..#..", "..#..", "..#.."],
    "Z": ["#####", "....#", "...#.", "..#..", ".#...", "#....", "#####"],
    "[": ["####.", "##...", "##...", "##...", "##...", "##...", "####."],
    "\\": ["#....", "#....", ".#...", "..#..", "...#.", "....#", "....#"],
    "]": [".####", "...##", "...##", "...##", "...##", "...##", ".####"],
    "^": ["..#..", ".###.", "#.#.#", "..#..", "..#..", "..#..", "..#.."],
    "_": [".....", ".....", ".....", ".....", ".....", ".....", "#####"],
    " ": [".....", ".....", ".....", ".....", ".....", ".....", "....."],
    "!": ["..#..", "..#..", "..#..", "..#..", "..#..", ".....", "..#.."],
    '"': [".#.#.", ".#.#.", ".#.#.", ".....", ".....", ".....", "....."],
    "#": [".#.#.", ".#.#.", "#####", ".#.#.", "#####", ".#.#.", ".#.#."],
    "$": ["..#..", ".####", "#.#..", ".###.", "..#.#", "####.", "..#.."],
    "%": ["##...", "##..#", "...#.", "..#..", ".#...", "#..##", "...##"],
    "&": [".#...", "#.#..", "#.#..", ".#...", "#.#.#", "#..#.", ".##.#"],
    "'": ["..#..", "..#..", "..#..", ".....", ".....", ".....", "....."],
    "(": ["...#.", "..#..", ".#...", ".#...", ".#...", "..#..", "...#."],
    ")": [".#...", "..#..", "...#.", "...#.", "...#.", "..#..", ".#..."],
    "*": ["..#..", "#.#.#", ".###.", "..#..", ".###.", "#.#.#", "..#.."],
    "+": ["..#..", "..#..", "..#..", "#####", "..#..", "..#..", "..#.."],
    ",": [".....", ".....", ".....", ".....", "..##.", "..##.", ".#..."],
    "-": [".....", ".....", ".....", "#####", ".....", ".....", "....."],
    ".": [".....", ".....", ".....", ".....", ".....", "..##.", "..##."],
    "/": [".....", "....#", "...#.", "..#..", ".#...", "#....", "....."],
    "0": [".###.", "#...#", "#..##", "#.#.#", "##..#", "#...#", ".###."],
    "1": ["..#..", ".##..", "..#..", "..#..", "..#..", "..#..", ".###."],
    "2": [".###.", "#...#", "....#", "...#.", "..#..", ".#...", "#####"],
    "3": ["#####", "...#.", "..#..", "...#.", "....#", "#...#", ".###."],
    "4": ["...#.", "..##.", ".#.#.", "#..#.", "#####", "...#.", "...#."],
    "5": ["#####", "#....", "####.", "....#", "....#", "#...#", ".###."],
    "6": ["..##.", ".#...", "#....", "####.", "#...#", "#...#", ".###."],
    "7": ["#####", "....#", "...#.", "..#..", ".#...", ".#...", ".#..."],
    "8": [".###.", "#...#", "#...#", ".###.", "#...#", "#...#", ".###."],
    "9": [".###.", "#...#", "#...#", ".####", "....#", "...#.", ".##.."],
    ":": [".....", "..##.", "..##.", ".....", "..##.", "..##.", "....."],
    ";": [".....", "..##.", "..##.", ".....", "..##.", "..##.", ".#..."],
    "<": ["...#.", "..#..", ".#...", "#....", ".#...", "..#..", "...#."],
    "=": [".....", ".....", "#####", ".....", "#####", ".....", "....."],
    ">": [".#...", "..#..", "...#.", "....#", "...#.", "..#..", ".#..."],
    "?": [".###.", "#...#", "....#", "...#.", "..#..", ".....", "..#.."],
}

# --- MC6847T1 lowercase half ------------------------------------------------
# The real part's own lowercase, not a drawing of it: glyphs $00-$1F of the
# MC6847T1 character ROM as dumped in XRoar (src/mc6847/font-6847t1.c, by
# Ciaran Anscomb, GPL v3 or later -- the licence this project is under), which
# is where a T1 takes lowercase from.  They have true descenders -- g j p q y
# drop two scanlines below the baseline -- which a 5x7 box cannot show.
#
# Moved onto this ROM's grid: the dump sits in columns 2-6 with the cap line on
# row 1, the 6847 half here in columns 0-4 with it on row 2, so each is shifted
# two columns left and one row down.  12 scanlines each, ASCII $60-$7F.
T1_LOWER = [
    [0x00, 0x00, 0x20, 0x50, 0x88, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00],   # $60
    [0x00, 0x00, 0x00, 0x00, 0x70, 0x08, 0x78, 0x88, 0x78, 0x00, 0x00, 0x00],   # $61
    [0x00, 0x00, 0x80, 0x80, 0xB0, 0xC8, 0x88, 0xC8, 0xB0, 0x00, 0x00, 0x00],   # $62
    [0x00, 0x00, 0x00, 0x00, 0x70, 0x88, 0x80, 0x88, 0x70, 0x00, 0x00, 0x00],   # $63
    [0x00, 0x00, 0x08, 0x08, 0x68, 0x98, 0x88, 0x98, 0x68, 0x00, 0x00, 0x00],   # $64
    [0x00, 0x00, 0x00, 0x00, 0x70, 0x88, 0xF8, 0x80, 0x70, 0x00, 0x00, 0x00],   # $65
    [0x00, 0x00, 0x10, 0x28, 0x20, 0x70, 0x20, 0x20, 0x20, 0x00, 0x00, 0x00],   # $66
    [0x00, 0x00, 0x00, 0x00, 0x68, 0x98, 0x98, 0x68, 0x08, 0x88, 0x70, 0x00],   # $67
    [0x00, 0x00, 0x80, 0x80, 0xB0, 0xC8, 0x88, 0x88, 0x88, 0x00, 0x00, 0x00],   # $68
    [0x00, 0x00, 0x20, 0x00, 0x60, 0x20, 0x20, 0x20, 0x70, 0x00, 0x00, 0x00],   # $69
    [0x00, 0x00, 0x00, 0x08, 0x00, 0x08, 0x08, 0x08, 0x08, 0x88, 0x70, 0x00],   # $6A
    [0x00, 0x00, 0x80, 0x80, 0x90, 0xA0, 0xC0, 0xA0, 0x90, 0x00, 0x00, 0x00],   # $6B
    [0x00, 0x00, 0x60, 0x20, 0x20, 0x20, 0x20, 0x20, 0x70, 0x00, 0x00, 0x00],   # $6C
    [0x00, 0x00, 0x00, 0x00, 0xD0, 0xA8, 0xA8, 0xA8, 0xA8, 0x00, 0x00, 0x00],   # $6D
    [0x00, 0x00, 0x00, 0x00, 0xB0, 0xC8, 0x88, 0x88, 0x88, 0x00, 0x00, 0x00],   # $6E
    [0x00, 0x00, 0x00, 0x00, 0x70, 0x88, 0x88, 0x88, 0x70, 0x00, 0x00, 0x00],   # $6F
    [0x00, 0x00, 0x00, 0x00, 0xB0, 0xC8, 0x88, 0xC8, 0xB0, 0x80, 0x80, 0x00],   # $70
    [0x00, 0x00, 0x00, 0x00, 0x68, 0x98, 0x88, 0x98, 0x68, 0x08, 0x08, 0x00],   # $71
    [0x00, 0x00, 0x00, 0x00, 0xB0, 0xC8, 0x80, 0x80, 0x80, 0x00, 0x00, 0x00],   # $72
    [0x00, 0x00, 0x00, 0x00, 0x78, 0x80, 0x70, 0x08, 0xF0, 0x00, 0x00, 0x00],   # $73
    [0x00, 0x00, 0x20, 0x20, 0xF8, 0x20, 0x20, 0x28, 0x10, 0x00, 0x00, 0x00],   # $74
    [0x00, 0x00, 0x00, 0x00, 0x88, 0x88, 0x88, 0x98, 0x68, 0x00, 0x00, 0x00],   # $75
    [0x00, 0x00, 0x00, 0x00, 0x88, 0x88, 0x88, 0x50, 0x20, 0x00, 0x00, 0x00],   # $76
    [0x00, 0x00, 0x00, 0x00, 0x88, 0x88, 0xA8, 0xA8, 0x50, 0x00, 0x00, 0x00],   # $77
    [0x00, 0x00, 0x00, 0x00, 0x88, 0x50, 0x20, 0x50, 0x88, 0x00, 0x00, 0x00],   # $78
    [0x00, 0x00, 0x00, 0x00, 0x88, 0x88, 0x88, 0x78, 0x08, 0x88, 0x70, 0x00],   # $79
    [0x00, 0x00, 0x00, 0x00, 0xF8, 0x10, 0x20, 0x40, 0xF8, 0x00, 0x00, 0x00],   # $7A
    [0x00, 0x00, 0x10, 0x20, 0x20, 0x40, 0x20, 0x20, 0x10, 0x00, 0x00, 0x00],   # $7B
    [0x00, 0x00, 0x20, 0x20, 0x20, 0x00, 0x20, 0x20, 0x20, 0x00, 0x00, 0x00],   # $7C
    [0x00, 0x00, 0x40, 0x20, 0x20, 0x10, 0x20, 0x20, 0x40, 0x00, 0x00, 0x00],   # $7D
    [0x00, 0x00, 0x40, 0xA8, 0x10, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00],   # $7E
    [0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xF8, 0x00, 0x00, 0x00],   # $7F
]


def vdg_order():
    """Return the 64 characters in VDG code order."""
    chars = [chr(c) for c in range(0x40, 0x60)]   # codes $00-$1F
    chars += [chr(c) for c in range(0x20, 0x40)]  # codes $20-$3F
    return chars


def emit(rows, glyph):
    """Append one glyph's 16 scanlines."""
    for r in range(CELL_ROWS):
        gi = r - GLYPH_TOP
        if glyph is not None and 0 <= gi < 7:
            bits = "".join("1" if p == "#" else "0" for p in glyph[gi])
            # left-aligned in an 8-pixel cell, 3 blank columns to the right
            rows.append(int(bits, 2) << 3)
        else:
            rows.append(0)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("outfile", type=Path)
    ap.add_argument("--preview", action="store_true",
                    help="print every glyph as ASCII art for visual checking")
    args = ap.parse_args()

    chars = vdg_order()
    missing = [c for c in chars if c not in GLYPHS]
    if missing:
        print(f"ERROR: no glyph for {missing!r}", file=sys.stderr)
        return 1

    for name, table in (("GLYPHS", GLYPHS),):
        for ch, g in table.items():
            if len(g) != 7 or any(len(r) != 5 for r in g):
                print(f"ERROR: {name} glyph {ch!r} is not 5x7", file=sys.stderr)
                return 1

    rows = []
    for ch in chars:                       # glyphs 0-63: the MC6847's own set
        emit(rows, GLYPHS[ch])
    for g in T1_LOWER:                     # glyphs 64-95: the T1 lowercase half
        rows.extend(g + [0] * (CELL_ROWS - len(g)))
    for _ in range(32):                    # glyphs 96-127: spare
        emit(rows, None)

    args.outfile.parent.mkdir(parents=True, exist_ok=True)
    with args.outfile.open("w") as f:
        f.write("// MC6847 + MC6847T1 character generator:"
                " 128 glyphs x 16 rows (12 used)\n")
        for b in rows:
            f.write(f"{b:02x}\n")

    print(f"wrote {args.outfile} ({len(rows)} bytes)")

    if args.preview:
        for i, ch in enumerate(chars + [chr(c) for c in range(0x60, 0x80)]):
            print(f"\n--- VDG ${i:02X}  {ch!r} ---")
            for r in range(CELL_ROWS):
                byte = rows[i * CELL_ROWS + r]
                print("".join("#" if byte & (0x80 >> b) else "." for b in range(8)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
