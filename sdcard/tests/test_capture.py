#!/usr/bin/env python3
"""The Capture, Emulator and Help tabs' modules, with no sound card and no
window.   python3 tests/test_capture.py"""
import os
import random
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))
import capture  # noqa: E402
import cocotape  # noqa: E402
import emulator  # noqa: E402
import helpdoc  # noqa: E402
import rsdos  # noqa: E402

fails = []


def check(cond, what):
    print(("  ok   " if cond else "  FAIL ") + what)
    if not cond:
        fails.append(what)


tmp = tempfile.mkdtemp()

# --- a cartridge dumped as the CoCo dumps it: $C000-$FEFF, an 8K ROM twice --
rng = random.Random(8)
rom = bytes(rng.randrange(256) for _ in range(8192))
dump = (rom * 2)[:0xFF00 - 0xC000]
cas = cocotape.build_cas_file(cocotape.make_header("CART", 2, 0xC000, 0xC000), dump)
wav = os.path.join(tmp, "cart.wav")
cocotape.write_wav(wav, cocotape.cas_to_audio(cas))
res = cocotape.decode(wav, log=lambda t: None)
check(res.ok and len(res.files) == 1, "a cartridge recording decodes, every block good")
tf = res.files[0]
check(tf.name == "CART" and tf.kind == "ML" and tf.load == 0xC000, "its name, type and load address")
check(tf.cart == rom and tf.cart_state == "ok", "the 8K cartridge is found by its mirror and saved whole")
check(tf.cas() == cas, "the file as a tape is the tape it came from")

p = capture.save_ccc(tf, capture.free_path(tmp, tf.name, "CCC"))
check(os.path.basename(p) == "CART.CCC" and open(p, "rb").read() == rom, "saved as CART.CCC")
check(os.path.basename(capture.free_path(tmp, "cart", "CCC")) == "CART1.CCC",
      "a second one is not written over the first")
check(capture.card_name("my game!") == "MYGAME" and capture.card_name("") == "CAPTURE",
      "names are eight letters and digits")

# --- onto a disk ------------------------------------------------------------
disk = os.path.join(tmp, "CAPTURE.DSK")
check(capture.add_to_disk(tf, disk, "zaxxon") == "ZAXXON.BIN", "machine code goes on a new disk as .BIN")
files = rsdos.read(open(disk, "rb").read())
f = files["ZAXXON.BIN"]
check(f.type == 2 and f.data == cocotape.decb_bin(tf.payload, 0xC000, 0xC000),
      "in LOADM's format, as Disk BASIC's type 2")
basic = cocotape.TapeFile("HELLO", 0, 0, 0x2601, 0, b"", b"\x26\x0c\x00\x0a\x87\x00\x00\x00",
                          [], True)
check(capture.add_to_disk(basic, disk, "hello") == "HELLO.BAS", "a BASIC program goes on as .BAS")
f = rsdos.read(open(disk, "rb").read())["HELLO.BAS"]
check(f.type == 0 and f.data[:3] == b"\xff\x00\x08", "behind Disk BASIC's $FF and its length")
try:
    capture.add_to_disk(basic, disk, "hello")
    check(False, "a file already on the disk is not replaced without asking")
except FileExistsError:
    check(True, "a file already on the disk is not replaced without asking")
capture.add_to_disk(basic, disk, "hello", replace=True)
check(capture.disk_files(disk) == ["HELLO.BAS", "ZAXXON.BIN"], "replaced when asked, the disk still reads")
jvc = os.path.join(tmp, "J.DSK")
open(jvc, "wb").write(b"\x12\x01\x01\x01\x00" + capture.blank_disk())
capture.add_to_disk(basic, jvc, "j")
check(open(jvc, "rb").read()[:5] == b"\x12\x01\x01\x01\x00" and capture.disk_files(jvc) == ["J.BAS"],
      "a disk with a JVC header keeps it")
bad = os.path.join(tmp, "BAD.DSK")
open(bad, "wb").write(b"\0" * 1000)
check(capture.disk_files(bad) is None, "a file that is not a disk is not offered")

# --- no tones ------------------------------------------------------------------
quiet = os.path.join(tmp, "quiet.wav")
cocotape.write_wav(quiet, __import__("numpy").zeros(44100))
try:
    cocotape.decode(quiet, log=lambda t: None)
    check(False, "a recording with no CoCo on it says so")
except cocotape.TapeError:
    check(True, "a recording with no CoCo on it says so")

# --- help -------------------------------------------------------------------------
own = helpdoc.load(helpdoc.PROGRAM_HELP, "program")
ids = {s.id for s in own}
check({"p-about", "p-emu", "p-cart", "p-tape"} <= ids, "the program's help has its pages")
cart_page = next(s for s in own if s.id == "p-cart")
check(capture.CART_COMMAND in cart_page.text(), "the cartridge page gives the CSAVEM line the tab gives")
man = helpdoc.load(helpdoc.MANUAL, "manual")
if man:
    check(len(man) > 30 and man[0].part, "the Operator's Manual is read, part by part")
    every = {s.id for s in own + man}
    xrefs = [r[1] for s in own + man for r in s.runs if r[0] == "xref"]
    every |= set(helpdoc.build_titles())       # the Build Manual's, opened as its PDF
    missing = sorted({x for x in xrefs if x not in every})
    check(not missing, "every cross-reference leads to a page" + (f" (not: {missing})" if missing else ""))
    check(helpdoc.search(own + man, "CSAVEM cartridge"), "search finds the cartridge pages")
else:
    print("  (no docs/operator_manual.html here: its checks skipped)")

# --- the emulator's simulated card ---------------------------------------------------
import sdcore  # noqa: E402
src = os.path.join(tmp, "src")
for d in ("cart", "rom3"):
    os.makedirs(os.path.join(src, d))
open(os.path.join(src, "cart", "game.ccc"), "wb").write(rom)
real3 = os.path.join(os.path.dirname(HERE), "..", "coco3", "roms", "coco3.rom")
have3 = os.path.isfile(real3)          # (the ROM is Tandy's: not every checkout has it)
if have3:
    open(os.path.join(src, "rom3", "coco3.rom"), "wb").write(open(real3, "rb").read())
conf = {"profiles": {k: sdcore.default_profile(k) for k in sdcore.PROFILE_ORDER}}
conf["profiles"]["coco2"]["sources"] = {"cart": os.path.join(src, "cart")}
conf["profiles"]["coco2"]["enabled"] = {k: k == "cart" for k in sdcore.FOLDERS}
conf["profiles"]["coco3"]["sources"] = {"rom": os.path.join(src, "rom3")}
card = os.path.join(tmp, "emucard")
probs = emulator.stage(conf, log=lambda t: None, card=card)
check(not probs, "the simulated card is made")
check(os.path.isfile(os.path.join(card, "CARTS", "GAME.CCC")), "with the cartridges, in /CARTS")
check(not emulator.has_basic(card, "coco2"), "it knows the CoCo 2 has no BASIC to start on")
if have3:
    check(emulator.has_basic(card, "coco3"), "and that the CoCo 3 can start, on its ROM in /ROMS/COCO3")
check(sdcore.card_holds(card) == ["coco2", "coco3"], "it holds both machines, as a real card")

# --- the latest firmware from GitHub: the right zip for each machine (offline) ---
import github_fw  # noqa: E402
rel = github_fw.Release("v20261130.11b", "x", "2026-12-03", [
    github_fw.Asset(n, 1, "", "") for n in (
        "coco2nano-firmware-20261130.11b.zip", "coco3nano-6309-firmware-20261130.09b.zip",
        "coco3nano-firmware-20261130.10b.zip", "COCO3.ROM", "LEDGER.DSK")], "gh")
check([z.name for z in (github_fw.pick(rel, k, e) for k, e, _ in github_fw.CHOICES) if z] ==
      ["coco2nano-firmware-20261130.11b.zip", "coco3nano-firmware-20261130.10b.zip",
       "coco3nano-6309-firmware-20261130.09b.zip"],
      "a release's zip is picked for each machine and edition, nothing else")
check(github_fw.pick(rel, "coco2", "fujifast") is None and sdcore.zip_edition(
      "coco2nano-fujifast-firmware-20261213.01b.zip") == "fujifast" and sdcore.zip_edition(
      "coco2nano-nanolink-firmware-20261212.01b.zip") == "fujifast",
      "an edition the release has no zip for gets none; FujiNet Fast's zips, old names too, are known")

print("\nALL PASSED" if not fails else f"\n{len(fails)} FAILED")
sys.exit(1 if fails else 0)
