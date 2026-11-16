#!/usr/bin/env python3
"""Convert CoCo ROM images into $readmemh files for Gowin BSRAM inference.

Each output line is one byte in hex, which is what `$readmemh` expects for a
`reg [7:0] mem [0:N-1]` array.  Images shorter than the requested size are
padded with $FF (an unprogrammed EPROM reads as $FF, which is also what the
6809 sees on the CoCo's floating cartridge bus).

Usage:
    rom2hex.py <infile> <outfile> [--size N] [--pad BYTE]
    rom2hex.py --blank <outfile> --size N [--pad BYTE]

`--blank` writes an image of nothing but the pad byte, which is how the BASIC
window is built: the CoCo's BASIC is Microsoft's and Tandy's, so no image of
it goes into the bitstream.  The machine loads one off the card instead.
"""

import argparse
import sys
from pathlib import Path


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("infile", type=Path, nargs="?",
                    help="ROM image; omit it and pass --blank for an empty one")
    ap.add_argument("outfile", type=Path)
    ap.add_argument("--blank", action="store_true",
                    help="no input file: fill the whole image with the pad byte")
    ap.add_argument("--size", type=lambda s: int(s, 0), default=None,
                    help="pad/truncate to exactly this many bytes")
    ap.add_argument("--pad", type=lambda s: int(s, 0), default=0xFF,
                    help="pad byte (default 0xFF)")
    args = ap.parse_args()
    if args.blank == (args.infile is not None):
        ap.error("give an input file, or --blank, but not both")
    if args.blank and args.size is None:
        ap.error("--blank needs --size")

    name = args.infile.name if args.infile else f"nothing (--blank, ${args.pad:02X})"
    data = bytearray(args.infile.read_bytes()) if args.infile else bytearray()

    if args.size is not None:
        if len(data) > args.size:
            print(f"{name}: truncating {len(data)} -> {args.size} bytes",
                  file=sys.stderr)
            del data[args.size:]
        elif len(data) < args.size:
            data.extend([args.pad] * (args.size - len(data)))

    args.outfile.parent.mkdir(parents=True, exist_ok=True)
    with args.outfile.open("w") as f:
        f.write(f"// generated from {name} ({len(data)} bytes)\n")
        for b in data:
            f.write(f"{b:02x}\n")

    print(f"{name} -> {args.outfile.name} ({len(data)} bytes)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
