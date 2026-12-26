#!/usr/bin/env python3
"""Write sdcard/fujirom_deltas.json, the changes the SD card program's Update a
FujiNet ROM… makes (sdcard/fujirom.py), from the ROMs built here:

    ../fujidos/build.sh && ./build.sh && python3 make_deltas.py

Run it again whenever either patch changes.  Each entry turns one released ROM
(by SHA-1) into the ROM for one firmware edition: "offset+length", in hex,
copies from the released ROM and "=hex" adds bytes."""
import hashlib
import json
import os

HERE = os.path.dirname(os.path.abspath(__file__))
H = os.path.join(HERE, "build")
F = os.path.join(HERE, "..", "fujidos", "build")
S = os.path.join(F, "released")
OUT = os.path.join(HERE, "..", "..", "sdcard", "fujirom_deltas.json")
SERIAL, FAST = "FujiNet", "FujiNet Fast"
ROMS = [    # released ROM, edition, the ROM for it
    (S + "/fujidos-bitbanger-coco2.rom", SERIAL, F + "/FUJIDOS2.CCC"),
    (S + "/fujidos-bitbanger-coco2.rom", FAST, F + "/FUJIDOSB2.CCC"),
    (S + "/fujidos-bitbanger-coco3.rom", FAST, F + "/FUJIDOSB.CCC"),
    (H + "/hdbdw3cc2.rom", SERIAL, H + "/HDB2N.CCC"),
    (H + "/hdbdw3cc2.rom", FAST, H + "/HDB2B.CCC"),
    (H + "/hdbdw3cc3.rom", FAST, H + "/hdbdw3bc3.rom"),
]


def delta(a, b, least=5):
    at = {}
    for i in range(len(a) - least + 1):
        at.setdefault(a[i:i + least], []).append(i)
    ops, lit, j = [], bytearray(), 0
    while j < len(b):
        best = (0, 0)
        for i in at.get(b[j:j + least], ())[:400]:
            n = least
            while i + n < len(a) and j + n < len(b) and a[i + n] == b[j + n]:
                n += 1
            best = max(best, (n, -i))
        if best[0]:
            if lit:
                ops.append("=" + lit.hex())
                lit = bytearray()
            ops.append(f"{-best[1]:x}+{best[0]:x}")
            j += best[0]
        else:
            lit.append(b[j])
            j += 1
    if lit:
        ops.append("=" + lit.hex())
    return " ".join(ops)


def main():
    out = []
    for src, edition, dst in ROMS:
        a, b = open(src, "rb").read(), open(dst, "rb").read()
        d = delta(a, b)
        out.append({"from": hashlib.sha1(a).hexdigest(), "edition": edition,
                    "to": hashlib.sha1(b).hexdigest(), "delta": d})
        added = sum(len(o) // 2 for o in d.split() if o[0] == "=")
        print(f"{os.path.basename(src)} -> {os.path.basename(dst)}: {added} bytes added")
    with open(OUT, "w") as f:
        json.dump(out, f, indent=1)
        f.write("\n")


if __name__ == "__main__":
    main()
