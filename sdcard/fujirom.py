"""FujiNet ROMs made ready for the CoCo Nano, and named for F5.

F5 on the CoCo Nano loads one cartridge: /FUJI/FUJI2.CCC on the CoCo 2,
/FUJI/FUJI3.CCC on the CoCo 3.  This turns a FujiNet ROM as its makers release
it into that file, for the firmware edition the board has:

  * HDB-DOS 1.5 DW3 (hdbdw3cc2.rom, hdbdw3cc3.rom), the regular FujiNet's ROM
  * FujiDOS 1.2 serial (fujidos-bitbanger-coco2 and -coco3)

A serial ROM talks to FujiNet on the bit-banger, which the FujiNet edition
has.  On a CoCo 2 it gets the CoCo Nano fix: as released it loses FujiNet when
a program turns on double speed, and gives up on a slow server.  The FujiNet
Fast edition has a Becker port instead, on which a serial ROM only gives
?IO ERROR, so for that the ROM's serial driver is replaced by the Becker one.

Each ROM is known by its SHA-1, and the result is checked by its own, so
nothing is patched by guesswork: any other file is refused with the reason.
These ROMs hold Disk BASIC, so none is in here, only the changes:
fujirom_deltas.json, which apps/hdbdos/make_deltas.py writes from the sources.

  identify(data)                      -> Known, or None
  convert(data, edition)              -> (new bytes, Known); ValueError says why not
  update(path, folder, log, edition=) -> the FUJI2/FUJI3 file written
  edition_in(*folders)                -> the edition the FUJI files there are for
"""

import dataclasses
import hashlib
import json
import os
import sys

SERIAL, BECKER = "FujiNet", "FujiNet Fast"      # the firmware editions
EDITIONS = (SERIAL, BECKER)
NAMES = {"coco2": "FUJI2.CCC", "coco3": "FUJI3.CCC"}


@dataclasses.dataclass(frozen=True)
class Known:
    machine: str            # "coco2" / "coco3"
    edition: str            # the firmware edition it talks to FujiNet on
    ready: bool             # as the CoCo Nano wants it already
    text: str

    @property
    def name(self):
        return NAMES[self.machine]


def _k(*a):
    return Known(*a)


KNOWN = {
    "c8c1a1fb5bcbb80db8e4c92b848868faa6f23603": _k("coco2", SERIAL, False, "HDB-DOS 1.5 DW3 for the CoCo 2, as released"),
    "ea80b531b5cad878728712defac19febe573f7eb": _k("coco2", SERIAL, True, "HDB-DOS 1.5 DW3 for the CoCo 2, with the CoCo Nano fix"),
    "ae02d42ee3eca974b22681d9936bb6afbed4d127": _k("coco2", BECKER, True, "HDB-DOS 1.5 Becker port for the CoCo 2, CoCo Nano build"),
    "50a225e25b0baa8861d42244a50c4aa2ba17992e": _k("coco2", BECKER, True, "HDB-DOS 1.5 Becker port for the CoCo 2, as released"),
    "4c80dd6556dde1b050723c90c952b978601fc5bb": _k("coco3", SERIAL, True, "HDB-DOS 1.5 DW3 for the CoCo 3"),
    "19856bafdb5105ccfdb62a40a3cd0d991296b025": _k("coco3", BECKER, True, "HDB-DOS 1.5 Becker port for the CoCo 3"),
    "037568ff752913a46ff6d41c392abe74ce0890e0": _k("coco2", SERIAL, False, "FujiDOS 1.2 for the CoCo 2, serial, as released"),
    "43da1745709aab23438266d6dd6d0d7f0d7d2243": _k("coco2", SERIAL, True, "FujiDOS 1.2 for the CoCo 2, serial, with the CoCo Nano fix"),
    "aa4b58cf16401d3967b62de6ef48c79241a3dd28": _k("coco2", BECKER, True, "FujiDOS 1.2 for the CoCo 2, Becker port, CoCo Nano build"),
    "bca0d4d6be7693cdfe57cd55051286983eb39118": _k("coco3", SERIAL, True, "FujiDOS 1.2 for the CoCo 3, serial"),
    "0e3575085567aee453bab923f196aa3d1edd1160": _k("coco3", BECKER, True, "FujiDOS 1.2 for the CoCo 3, Becker port"),
}


def _deltas():
    with open(os.path.join(os.path.dirname(os.path.abspath(__file__)),
                           "fujirom_deltas.json")) as f:
        return {(d["from"], d["edition"]): d for d in json.load(f)}


def sha1(data):
    return hashlib.sha1(data).hexdigest()


def identify(data):
    return KNOWN.get(sha1(data))


def _apply(stock, delta):
    out = bytearray()
    for op in delta.split():
        if op[0] == "=":
            out += bytes.fromhex(op[1:])
        else:
            at, n = (int(x, 16) for x in op.split("+"))
            out += stock[at:at + n]
    return bytes(out)


def edition_in(*folders):
    """The firmware edition the FUJI2/FUJI3 files in these folders are for,
    from the first one this program knows; None if there is none."""
    for folder in folders:
        try:
            names = sorted(os.listdir(folder)) if folder else []
        except OSError:
            continue
        for f in names:
            if f.upper() in NAMES.values():
                try:
                    with open(os.path.join(folder, f), "rb") as h:
                        got = identify(h.read(1 << 20))
                except OSError:
                    continue
                if got:
                    return got.edition
    return None


def why_not(data):
    """What is wrong with a file identify() does not know."""
    if not data:
        return "the file is empty"
    if not any(w in data.upper() for w in (b"FUJI", b"HDB-DOS")):
        return "it is not a FujiNet ROM: neither HDB-DOS nor FujiDOS names itself in it"
    return ("it is a version this program does not know, so it was not changed. It knows "
            "HDB-DOS 1.5 DW3 (hdbdw3cc2.rom, hdbdw3cc3.rom) and FujiDOS 1.2 (the "
            "bitbanger ROMs), for the CoCo 2 and the CoCo 3; a CoCo 1 ROM is not one of "
            "them. To use it on F5 as it is, name it FUJI2.CCC (CoCo 2) or FUJI3.CCC "
            "(CoCo 3) and put it in the FUJI folder yourself")


def convert(data, edition=None):
    """The ROM for that firmware edition (None: the one it is made for)."""
    got = identify(data)
    if got is None:
        raise ValueError(why_not(data))
    edition = edition or got.edition
    if got.ready and got.edition == edition:
        return data, got
    d = _deltas().get((sha1(data), edition))
    if d is None:
        raise ValueError(f"it is {got.text}, which works only with the {got.edition} edition "
                         f"of the firmware. For {edition}, choose the released serial ROM "
                         "instead: hdbdw3cc2.rom or fujidos-bitbanger-coco2.rom (cc3 and "
                         "coco3 for the CoCo 3)")
    new = _apply(data, d["delta"])
    if sha1(new) != d["to"]:
        raise ValueError("the change did not come out right, so nothing was written")
    return new, KNOWN[d["to"]]


def update(path, folder, log=print, replace=True, edition=None):
    """Write path's ROM into folder as FUJI2.CCC or FUJI3.CCC.  path itself is
    not changed (unless it is that very file); a different file already there
    is kept beside it as FUJI2.CCC~.  replace=False leaves one that is there."""
    with open(path, "rb") as f:
        data = f.read(1 << 20)
    try:
        new, got = convert(data, edition)
    except ValueError as e:
        raise ValueError(f"{os.path.basename(path)}: {e}") from None
    os.makedirs(folder, exist_ok=True)
    dest = os.path.join(folder, got.name)
    # a fuji2.ccc is the same file to the card: keep to its spelling
    for f in sorted(os.listdir(folder)):
        if f.upper() == got.name:
            dest = os.path.join(folder, f)
            break
    if os.path.lexists(dest):
        with open(dest, "rb") as f:
            old = f.read()
        if old == new:
            log(f"{dest} is already {got.text}")
            return dest
        if not replace:
            log(f"{dest} is there already: left as it is")
            return dest
        with open(dest + "~", "wb") as f:
            f.write(old)
        log(f"the {os.path.basename(dest)} before is kept as {os.path.basename(dest)}~")
    tmp = dest + ".tmp"
    with open(tmp, "wb") as f:
        f.write(new)
    os.replace(tmp, dest)
    log(f"{os.path.basename(path)} {'-> ' if data == new else 'updated -> '}{dest}")
    log(f"  {got.text}: for the {got.edition} edition of the firmware")
    return dest


def main(argv):
    """coco fuji FILE... : into the FUJI folder set on the Folders tab."""
    import sdcore
    edition = {"--fast": BECKER, "--regular": SERIAL}
    pick = [edition[a] for a in argv if a in edition]
    files = [a for a in argv if a not in edition]
    if not files or any(a.startswith("-") for a in files):
        print("usage: coco fuji [--regular | --fast] FILE.rom|FILE.ccc ...\n"
              "  makes FujiNet ROMs ready for F5, as FUJI2.CCC (CoCo 2) or FUJI3.CCC\n"
              "  (CoCo 3) in the FUJI folder, for the board's firmware: the FujiNet\n"
              "  edition (--regular) or FujiNet Fast (--fast).  With neither, the one\n"
              "  last chosen, else the one the files in the FUJI folder are for")
        return 0 if argv and argv[0] in ("-h", "--help") else 2
    conf = sdcore.load_config()
    folder = sdcore.fuji_folder(conf)
    ed = pick[-1] if pick else sdcore.fuji_edition(conf)
    print(f"for the {ed} edition of the firmware (--regular or --fast changes it)")
    if pick:
        conf["fujirom"] = {"edition": ed}
        sdcore.save_config(conf)
    bad = 0
    for path in files:
        try:
            update(path, folder, edition=ed)
        except (OSError, ValueError) as e:
            print(e, file=sys.stderr)
            bad = 1
    if not bad:
        print("The next transfer puts it on the card; then F5 loads it.")
    return bad


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
