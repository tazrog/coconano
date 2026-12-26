#!/usr/bin/env python3
"""Pack the current bitstream into one portable firmware zip.

    python3 tools/make_firmware.py            -> release/coco3nano-firmware-<version>.zip
    python3 tools/make_firmware.py --out DIR

`make` runs this after every build that makes a bitstream, so the zip and the
.fs are always the same build.  The zip needs nothing else to be flashed:

    coco3.fs              the bitstream
    manifest.json         what it is: version, board, device, size, SHA-256
    flash.sh              tools/flash.sh -- programs the coco3.fs beside it,
                          with Gowin's programmer_cli or openFPGALoader
    unbind-ftdi.sh        frees the JTAG interface if programmer_cli cannot
    99-gowin-fpga.rules   the udev rule that makes that permanent
    README.txt            how to flash it, from the SD card program or a shell,
                          and the licence notices
    LICENSE.txt           the GNU GPL v3, the licence of the firmware as a whole
    coco_kbd.uf2          the keyboard Pico's firmware, when it has been built
                          (tools/pico/build.sh): one firmware for the CoCo 2
                          and the CoCo 3 alike

The SD card program's Flash Nano... takes the zip as it is, checks the
manifest's SHA-256 against coco3.fs, and runs its flash.sh; Flash keyboard
Pico... copies the .uf2 onto a Pico plugged in with BOOTSEL held.

There is no BASIC in the bitstream (the machine reads its ROMs from /ROMS on
the card), so the zip holds no ROM image and can be handed to anyone.
"""
import argparse
import datetime
import hashlib
import json
import os
import sys
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FS = os.path.join(ROOT, "impl", "pnr", "coco3.fs")
UF2 = os.path.join(ROOT, "tools", "pico", "build", "coco_kbd.uf2")
FORMAT = 1          # bump if the manifest changes in a way readers must know

README = """\
CoCo 3 Nano{ed_title} firmware {version}
{rule}

The FPGA bitstream for the CoCo 3 Nano{ed_title}: a Sipeed Tang Nano 20K
({device}).  Built {built}.
{ed_text}
Flash it with the SD card program
---------------------------------
Choose the CoCo 3 profile, press "Flash Nano..." and choose this zip as it
is -- no need to unzip it.  The program checks the bitstream against
manifest.json before it writes.

The keyboard's Pico
-------------------
coco_kbd.uf2 is the firmware for the Pico that reads the USB keyboard.  It
is the same for both machines the board runs -- the CoCo 2 and the CoCo 3
-- so it only needs flashing when it is updated, not when the board
changes machine.  Take the keyboard off the Pico, hold its BOOTSEL button
while plugging it into a computer, and copy coco_kbd.uf2 onto the RPI-RP2
drive that appears (or use the SD card program's Flash keyboard Pico...).

Flash it from a shell
---------------------
Unzip it anywhere, plug the board in over USB, and:

    bash flash.sh flash     write the SPI flash: stays after power off
    bash flash.sh sram      load it into the FPGA only: gone at power off

flash.sh uses Gowin's programmer_cli if it can find it (set GOWIN to the
Gowin install folder if it cannot), otherwise openFPGALoader:

    sudo apt install openfpgaloader

If programmer_cli says "Cable failed to open via the channel", the ftdi_sio
driver is holding the JTAG interface.  "sudo bash unbind-ftdi.sh" frees it
until the board is unplugged; installing the udev rule fixes it for good:

    sudo cp 99-gowin-fpga.rules /etc/udev/rules.d/
    sudo udevadm control --reload-rules && sudo udevadm trigger

then unplug the board and plug it back in.

Power the board off and on afterwards to start the new build.

Newer builds: https://github.com/tazrog/coconano/releases

Licences
--------
This firmware is free software, released under the GNU General Public
License version 3 (LICENSE.txt).  Its source is the coconano repository,
https://github.com/tazrog/coconano, at the tag of this release.

The 6809 CPU in it is the project's own.  It contains, from XRoar by
Ciaran Anscomb, the MC6847T1 lowercase character set and the sound level
tables, under the GNU GPL version 3 or later.

It contains no ROM image: Color BASIC, Extended Color BASIC and Disk BASIC
are Microsoft's and Tandy's, and the machine reads your own copies from
/ROMS on the SD card.  Tandy, TRS-80 and Color Computer are trademarks of
their owners; this project is not affiliated with them.
"""


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def read(rel):
    try:
        with open(os.path.join(ROOT, rel)) as f:
            return f.read().strip()
    except OSError:
        return ""


# The 6309 edition (make 6309): the same machine with an HD6309 in place of
# the 6809 and no cassette.  Its zip is coco3nano-6309-firmware-<version>.zip,
# its bitstream impl/pnr/coco3_6309.fs, packed as coco3.fs so the zip's
# flash.sh programs it as it is; the manifest says "edition": "6309".
ED6309_TEXT = """
The 6309 edition
----------------
An HD6309 in place of the 6809.  It starts in emulation mode, where it runs
everything a 6809 does in the same number of cycles, so BASIC, cartridges
and disks work as on the standard firmware; a program that wants the 6309
-- NitrOS-9 for the 6309, or anything that switches on native mode with
LDMD -- gets it all: the new registers and instructions, native mode's
speed, the traps.  The menu's title bar reads COCO 3 6309.

The room for it came from the cassette: this edition has no tape player and
no CSAVE.  Use the standard CoCo 3 firmware for tapes.
"""


FUJINET_TEXT = """
The FujiNet edition
-------------------
For the REV 7 board with an ESP32-DevKitC running FujiNet's CoCo firmware.
The CoCo's bit-banger serial port (PIA1 PA1 out, PB0 in) is wired to the
DevKitC on header pads 38 and 37 (FPGA pins 71 and 72), and FujiNet talks
DriveWire over it: boot FujiDOS and CONFIG to mount disks from TNFS
servers.  The virtual printer is off, since PA1 carries DriveWire.  The
menu and everything else are as on the standard firmware.  See
docs/fujinet.md in the source for setting up the DevKitC.
"""


FUJIFAST_TEXT = """
The FujiNet Fast edition
------------------------
For the REV 7 board with its ESP32-DevKitC running FujiNet built for the
Becker port (esp32/fujinet-fast in the source).  The CoCo has a Becker port
at $FF41-$FF42 on a 1,000,000-baud UART on header pads 38 and 37 (FPGA pins
71 and 72), and FujiNet speaks DriveWire on it, much faster than on the
bit-banger: boot FujiDOS's Becker build (FUJIDOSB) from CARTS and CONFIG to
mount disks from TNFS servers.  The bit-banger, the virtual printer, the
menu and everything else are as on the standard firmware.  See
docs/fujinet.md in the source.
"""


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--out", default=os.path.join(ROOT, "release"),
                    help="folder for the zip (default: release/)")
    ap.add_argument("--edition", choices=("standard", "6309", "fujinet", "fujifast"), default="standard",
                    help="6309, fujinet, fujifast: impl/pnr/coco3_<edition>.fs")
    a = ap.parse_args(argv)
    ed = a.edition != "standard"
    FS = os.path.join(ROOT, "impl", "pnr", f"coco3_{a.edition}.fs" if ed else "coco3.fs")

    version, built = read("VERSION"), read(os.path.join("build", "version_built"))
    if not os.path.isfile(FS):
        sys.exit(f"no bitstream at {os.path.relpath(FS, ROOT)} -- run 'make{' ' + a.edition if ed else ''}' first")
    # build/version_built is written only after a build makes a .fs, so the
    # two differing means the sources moved on and this .fs is an older build
    # than VERSION says: the zip would carry the wrong number.
    if not built or built != version:
        sys.exit(f"the bitstream is build {built or '?'} but the sources are at "
                 f"{version}: run 'make' first")

    st = os.stat(FS)
    when = datetime.datetime.fromtimestamp(st.st_mtime)
    manifest = {
        "format": FORMAT,
        "name": "CoCo 3 Nano",
        "version": version,
        "board": "Sipeed Tang Nano 20K",
        "device": "GW2AR-18C",
        "bitstream": "coco3.fs",
        "size": st.st_size,
        "sha256": sha256(FS),
        "built": when.isoformat(timespec="seconds"),
    }
    if ed:
        manifest["edition"] = a.edition
    ed_title = {"6309": " 6309 edition", "fujinet": " FujiNet edition",
                "fujifast": " FujiNet Fast edition"}.get(a.edition, "")
    title = f"CoCo 3 Nano{ed_title} firmware {version}"
    readme = README.format(version=version, rule="=" * len(title), built=when.strftime("%-d %B %Y %H:%M"),
                           device=manifest["device"], ed_title=ed_title,
                           ed_text={"6309": ED6309_TEXT, "fujinet": FUJINET_TEXT,
                                     "fujifast": FUJIFAST_TEXT}.get(a.edition, ""))

    os.makedirs(a.out, exist_ok=True)
    out = os.path.join(a.out, f"coco3nano-{a.edition + '-' if ed else ''}firmware-{version}.zip")
    part = out + ".partial"
    stamp = when.timetuple()[:6]

    def add(z, name, data, mode=0o644):
        info = zipfile.ZipInfo(name, stamp)
        info.external_attr = (0o100000 | mode) << 16      # unzip keeps +x
        info.compress_type = zipfile.ZIP_DEFLATED
        z.writestr(info, data)

    def src(rel):
        with open(os.path.join(ROOT, rel), "rb") as f:
            return f.read()

    with zipfile.ZipFile(part, "w") as z:
        add(z, "README.txt", readme)
        add(z, "manifest.json", json.dumps(manifest, indent=2) + "\n")
        add(z, "coco3.fs", src(FS))
        add(z, "flash.sh", src("tools/flash.sh"), 0o755)
        add(z, "unbind-ftdi.sh", src("tools/unbind-ftdi.sh"), 0o755)
        add(z, "99-gowin-fpga.rules", src("tools/99-gowin-fpga.rules"))
        add(z, "LICENSE.txt", src("../LICENSES/GPL-3.0.txt"))
        if os.path.isfile(UF2):
            add(z, "coco_kbd.uf2", src(UF2))

    # read it back before it gets its real name
    with zipfile.ZipFile(part) as z:
        if z.testzip() is not None or \
           hashlib.sha256(z.read("coco3.fs")).hexdigest() != manifest["sha256"]:
            os.remove(part)
            sys.exit("the zip did not read back correctly")
    os.replace(part, out)
    print(f"wrote {os.path.relpath(out, ROOT)} ({os.path.getsize(out)} bytes, "
          f"build {version})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
