#!/usr/bin/env python3
"""Pack the current Tang09 bitstream into one portable firmware zip.

    python3 tools/make_firmware.py            -> release/tang09-firmware-<version>.zip
    python3 tools/make_firmware.py --out DIR

The same kind of zip the CoCo 2 and CoCo 3 make (their tools/make_firmware.py),
so the SD card program's Flash Nano... takes it as it is:

    tang09.fs             the bitstream
    manifest.json         what it is: version, board, device, size, SHA-256
    flash.sh              tools/flash.sh -- programs the tang09.fs beside it
                          (FS=), with openFPGALoader or Gowin's programmer_cli
    README.txt            how to flash it, and the licence notices
    LICENSE.txt           the GNU GPL v3
    Terminus-OFL.txt      the font's licence
    coco_kbd.uf2          the keyboard Pico's firmware, when it has been built
                          (../coco2/tools/pico/build.sh): one for all three

The Tang09 has no VERSION file and no version in its RTL, so the version is
the bitstream's date and that day's count, yyyymmdd.NNb, the CoCos' form.  A
bitstream already packed (the same SHA-256 in a zip in the release folder)
keeps the number it was given, so running this twice makes no second zip.
"""
import argparse
import datetime
import hashlib
import json
import os
import re
import sys
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TOP = os.path.dirname(ROOT)
FS = os.path.join(ROOT, "impl", "pnr", "tang09.fs")
UF2 = os.path.join(TOP, "coco2", "tools", "pico", "build", "coco_kbd.uf2")
LICENSE = os.path.join(TOP, "coco2", "LICENSE")
OFL = os.path.join(TOP, "docs", "tang09", "licenses", "Terminus-OFL.txt")
PREFIX = "tang09-firmware-"
FORMAT = 1

README = """\
Tang09 firmware {version}
{rule}

The FPGA bitstream for the Tang09, a 6809 computer on a Sipeed Tang Nano
20K ({device}), with TangOS built in.  Built {built}.

Flash it with the SD card program
---------------------------------
Choose the Tang09 profile, press "Flash Nano..." and choose this zip as it
is -- no need to unzip it.  The program checks the bitstream against
manifest.json before it writes.

The keyboard's Pico
-------------------
coco_kbd.uf2, when it is here, is the firmware for the Pico that reads the
USB keyboard.  It is the same for the CoCo 2, the CoCo 3 and the Tang09, so
it only needs flashing when it is updated.  Hold the Pico's BOOTSEL button
while plugging it into a computer and copy coco_kbd.uf2 onto the RPI-RP2
drive (or use the SD card program's Flash keyboard Pico...).

Flash it from a shell
---------------------
Unzip it anywhere, plug the board in over USB, and:

    FS=tang09.fs bash flash.sh flash     write the SPI flash: stays
    FS=tang09.fs bash flash.sh sram      load the FPGA only: gone at power off

flash.sh uses openFPGALoader if it is installed (sudo apt install
openfpgaloader), otherwise Gowin's programmer_cli (set GOWIN to the Gowin
install folder if it is not in ~/Gowin*).

Power the board off and on afterwards to start the new build.

Licences
--------
This firmware is free software under the GNU General Public License
version 3 (LICENSE.txt).  cpu6809e.v, hdmi_tx.v, joystick_adc.v and
sd_spi.v come from the CoCo 2 Nano project (GPL v3).  The font is
Terminus, under the SIL Open Font License (Terminus-OFL.txt).
"""


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def pick_version(out_dir, digest, day):
    """The number this bitstream already has, or the day's next one."""
    used = 0
    try:
        names = os.listdir(out_dir)
    except OSError:
        names = []
    for n in names:
        m = re.fullmatch(re.escape(PREFIX) + r"(\d{8})\.(\d{2})b\.zip", n)
        if not m:
            continue
        try:
            with zipfile.ZipFile(os.path.join(out_dir, n)) as z:
                if json.loads(z.read("manifest.json")).get("sha256") == digest:
                    return f"{m.group(1)}.{m.group(2)}b", True
        except (OSError, zipfile.BadZipFile, KeyError, ValueError):
            pass
        if m.group(1) == day:
            used = max(used, int(m.group(2)))
    return f"{day}.{used + 1:02d}b", False


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--out", default=os.path.join(ROOT, "release"),
                    help="folder for the zip (default: release/)")
    a = ap.parse_args(argv)

    if not os.path.isfile(FS):
        sys.exit("no bitstream at impl/pnr/tang09.fs -- run 'make bitstream' first")

    st = os.stat(FS)
    when = datetime.datetime.fromtimestamp(st.st_mtime)
    digest = sha256_file(FS)
    version, done = pick_version(a.out, digest, when.strftime("%Y%m%d"))
    out = os.path.join(a.out, f"{PREFIX}{version}.zip")
    if done:
        print(f"{os.path.relpath(out, ROOT)} already holds this bitstream")
        return 0

    manifest = {
        "format": FORMAT,
        "name": "Tang09",
        "version": version,
        "board": "Sipeed Tang Nano 20K",
        "device": "GW2AR-18C",
        "bitstream": "tang09.fs",
        "size": st.st_size,
        "sha256": digest,
        "built": when.isoformat(timespec="seconds"),
    }
    title = f"Tang09 firmware {version}"
    readme = README.format(version=version, rule="=" * len(title),
                           built=when.strftime("%-d %B %Y %H:%M"),
                           device=manifest["device"])

    os.makedirs(a.out, exist_ok=True)
    part = out + ".partial"
    stamp = when.timetuple()[:6]

    def add(z, name, data, mode=0o644):
        info = zipfile.ZipInfo(name, stamp)
        info.external_attr = (0o100000 | mode) << 16
        info.compress_type = zipfile.ZIP_DEFLATED
        z.writestr(info, data)

    def src(path):
        with open(path, "rb") as f:
            return f.read()

    with zipfile.ZipFile(part, "w") as z:
        add(z, "README.txt", readme)
        add(z, "manifest.json", json.dumps(manifest, indent=2) + "\n")
        add(z, "tang09.fs", src(FS))
        add(z, "flash.sh", src(os.path.join(ROOT, "tools", "flash.sh")), 0o755)
        if os.path.isfile(LICENSE):
            add(z, "LICENSE.txt", src(LICENSE))
        if os.path.isfile(OFL):
            add(z, "Terminus-OFL.txt", src(OFL))
        if os.path.isfile(UF2):
            add(z, "coco_kbd.uf2", src(UF2))

    with zipfile.ZipFile(part) as z:
        if z.testzip() is not None or \
           hashlib.sha256(z.read("tang09.fs")).hexdigest() != digest:
            os.remove(part)
            sys.exit("the zip did not read back correctly")
    os.replace(part, out)
    print(f"wrote {os.path.relpath(out, ROOT)} ({os.path.getsize(out)} bytes, "
          f"build {version})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
