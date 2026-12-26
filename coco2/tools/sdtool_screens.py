#!/usr/bin/env python3
"""Draw the SD card program's tabs for the Operator's Manual.

    python3 tools/sdtool_screens.py ROMDIR [NAME...]  # writes docs/img/sdtool/NAME.png

ROMDIR holds your own bas13.rom, extbas11.rom and disk11.rom (and, optionally,
edtasm.rom and hdbdos.rom), so the ROMs tab sorts real ROMs.  Only file names
appear in the pictures.

The program is run as it is, headless: GTK's broadway backend (broadwayd, part
of GTK 3) stands in for a display, and the program's own snapshot mode
(COCO2SD_SNAPSHOT, in sdcard/nano_sdcard.py) renders the window to a PNG and quits.
It runs with HOME set to a scratch folder holding a staged set of sample
cartridges, disks and tapes and an empty "SD card" folder, so nothing of the
user's own setup -- folders, cards, history -- shows, and nothing of it is
touched.
"""
import os
import random
import shutil
import subprocess
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
APP = os.path.join(ROOT, "..", "sdcard", "nano_sdcard.py")
OUT = os.path.join(ROOT, "..", "docs", "img", "sdtool")
# picture name -> the tab it shows, by the tab's name (not its place)
TABS = {"card": "On the card", "folders": "Folders", "options": "Options",
        "sync": "Sync", "board": "Board", "tnfs": "TNFS", "servers": "Servers"}
# The TNFS and Servers tabs show servers, which are stood in for: a small TNFS
# server of test_tnfs.py's over a staged folder, and two running servers'
# states with made-up addresses -- never this computer's own servers, address
# or folders.  The window that draws them is the program's own.
STANDIN = """
import os, runpy, sys
app, tab, served = sys.argv[1:4]
sys.path.insert(0, os.path.dirname(app))
import servers, tnfs
ADDR = "192.168.1.20"
servers.local_addresses = lambda: [ADDR]
servers.firewall_row = lambda *a: None
def tnfs_status(self):
    return servers.Status("running", "Running", "unit", "~/FUJISD", True, [
        ("Folder", "~/FUJISD"), ("Address for CONFIG", ADDR),
        ("Files", f"{sum(len(f) for _, _, f in os.walk(served))} in the folder")])
def ai_status(self):
    st = servers.Status("running", "Running", "child", ADDR, None, [
        ("Address for AICHAT", ADDR + ":8642"), ("Model", "llama3.1:8b"),
        ("Ollama", "running")])
    st.models, st.ours = ["llama3.1:8b", "llama3.2:3b"], True
    return st
servers.TNFSServer.status = tnfs_status
servers.CoCoAIServer.status = ai_status
servers.CoCoAIServer.ollama = lambda self: "ollama"
if tab == "TNFS":
    import test_tnfs, tnfs_page
    fake = test_tnfs.FakeServer(served)
    real = tnfs.Client
    tnfs.Client = lambda host, port=0, *a, **k: real("127.0.0.1", fake.port, *a, **k)
    init = tnfs_page.TNFSPage.__init__
    def opened(self, win):
        init(self, win)
        self.host.set_text(ADDR)
        self.list_remote("/")
    tnfs_page.TNFSPage.__init__ = opened
    local = tnfs_page.TNFSPage.load_local
    def titled(self):                   # not the scratch folder's own name
        local(self)
        self.local_title.set_markup("<b>On this computer:</b> ~/CoCo/disks")
    tnfs_page.TNFSPage.load_local = titled
sys.argv = [app]
runpy.run_path(app, run_name="__main__")
"""


def disk(path, files):
    """A Disk BASIC disk holding `files`: (name, ext, ascii BASIC text)."""
    img = bytearray(b"\xff" * 161280)
    off = lambda t, s: (t * 18 + s - 1) * 256
    fat = bytearray(b"\xff" * 68)
    dirs = bytearray(b"\xff" * (9 * 256))
    for i, (name, ext, text) in enumerate(files):
        data = text.replace("\n", "\r").encode()
        g = i * 2
        t, s = g // 2, 1 + (g % 2) * 9
        img[off(t, s):off(t, s) + len(data)] = data
        nsec = (len(data) + 255) // 256
        fat[g] = 0xC0 + nsec
        last = len(data) - (nsec - 1) * 256
        dirs[i * 32:i * 32 + 32] = ((name.ljust(8)[:8] + ext.ljust(3)[:3]).encode()
                                   + bytes([0, 0xFF, g, last >> 8, last & 255]) + bytes(16))
    img[off(17, 2):off(17, 2) + 68] = fat
    img[off(17, 3):off(17, 3) + len(dirs)] = dirs
    os.makedirs(os.path.dirname(path), exist_ok=True)
    open(path, "wb").write(img)


def cas(name):
    blk = lambda t, d: (b"\x55" * 128 + bytes([0x55, 0x3C, t, len(d)]) + d
                        + bytes([(t + len(d) + sum(d)) & 255]) + b"\x55")
    return (blk(0, name.ljust(8).encode()[:8] + bytes(7))
            + blk(1, b'10 PRINT"HELLO"\r') + blk(0xFF, b""))


def stage(home, romdir):
    c = os.path.join(home, "CoCo")
    for d in ("cartridges", "disks/Games", "tapes", "roms", "fuji", "custom"):
        os.makedirs(os.path.join(c, d), exist_ok=True)
    os.makedirs(os.path.join(home, "SD card"))
    random.seed(1)
    for n in ("blocks", "chess", "galaxy", "mazerun", "pinball", "tennis"):
        open(os.path.join(c, "cartridges", n + ".ccc"), "wb").write(
            b"\x8e" + bytes(random.randrange(256) for _ in range(8191)))
    D = os.path.join(c, "disks")
    disk(D + "/adventure.dsk", [("ADVENTUR", "BAS", '10 CLS:PRINT"YOU ARE IN A CAVE"\n')])
    disk(D + "/basicprg.dsk", [("HELLO", "BAS", '10 PRINT"HELLO"\n'),
                               ("SQUARES", "BAS", "10 FOR I=1TO9:PRINT I*I:NEXT\n")])
    disk(D + "/mywork.dsk", [("BUDGET", "BAS", "10 REM BUDGET\n")])
    disk(D + "/utilities.dsk", [("DISKFIX", "BAS", "10 REM DISK FIX\n")])
    disk(D + "/Games/blackjack.dsk", [("BLKJACK", "BAS", "10 REM BLACKJACK\n")])
    disk(D + "/Games/startrek.dsk", [("STARTREK", "BAS", "10 REM STAR TREK\n")])
    for n in ("STARTREK", "LUNAR", "HANGMAN"):
        open(os.path.join(c, "tapes", n.lower() + ".cas"), "wb").write(cas(n))
    for f in ("bas13.rom", "extbas11.rom", "disk11.rom"):
        shutil.copy(os.path.join(romdir, f), os.path.join(c, "roms", f))
    for f in ("edtasm.rom", "hdbdos.rom"):
        if os.path.exists(os.path.join(romdir, f)):
            shutil.copy(os.path.join(romdir, f), os.path.join(c, "custom", f))

    for n in ("FUJI2", "FUJI3"):            # made up: FujiDOS holds Disk BASIC
        open(os.path.join(c, "fuji", n + ".CCC"), "wb").write(
            b"\x8e" + bytes(random.randrange(256) for _ in range(16383)))

    served = os.path.join(home, "FUJISD")       # what the stand-in TNFS server serves
    disk(served + "/AICHAT.DSK", [("AUTOEXEC", "BAS", '10 LOADM"AICHAT":EXEC\n')])
    disk(served + "/MYWORK.DSK", [("BUDGET", "BAS", "10 REM BUDGET\n")])
    disk(served + "/GAMES/BLACKJACK.DSK", [("BLKJACK", "BAS", "10 REM BLACKJACK\n")])
    disk(served + "/GAMES/STARTREK.DSK", [("STARTREK", "BAS", "10 REM STAR TREK\n")])

    # the program's settings, as if these folders had been chosen in it
    env = dict(os.environ, HOME=home)
    code = f"""
import sys; sys.path.insert(0, {os.path.dirname(APP)!r}); import sdcore
cfg = sdcore.load_config(); cfg["profile"] = "coco2"; p = cfg["profiles"]["coco2"]
p["sources"] = {{"cart": "CoCo/cartridges", "disk": "CoCo/disks", "tape": "CoCo/tapes",
                 "rom": "CoCo/roms", "fuji": "CoCo/fuji", "custom": "CoCo/custom"}}
p["enabled"] = {{k: True for k in p["sources"]}}
p["write_cfg"] = True; p["prints_dir"] = "CoCo2 prints"
cfg["last_folder"] = "SD card"; cfg["window"] = {{"w": 1000, "h": 820, "tab": 0}}
sdcore.save_config(cfg)
"""
    subprocess.run([sys.executable, "-c", code], env=env, cwd=home, check=True)


def main():
    if len(sys.argv) < 2 or set(sys.argv[2:]) - set(TABS):
        raise SystemExit(__doc__)
    romdir = sys.argv[1]
    home = tempfile.mkdtemp(prefix="sdtool_screens_")
    stage(home, romdir)
    os.makedirs(OUT, exist_ok=True)
    for name, tab in TABS.items():
        if sys.argv[2:] and name not in sys.argv[2:]:
            continue
        # broadwayd does not survive its client leaving, so one per picture
        bw = subprocess.Popen(["broadwayd", ":7"], stdout=subprocess.DEVNULL,
                              stderr=subprocess.DEVNULL)
        time.sleep(1)
        out = os.path.join(OUT, f"{name}.png")
        env = dict(os.environ, HOME=home, GTK_THEME="Adwaita:light",
                   GDK_BACKEND="broadway", BROADWAY_DISPLAY=":7",
                   COCO2SD_SNAPSHOT=out, COCO2SD_SNAPSHOT_TAB=tab,
                   COCO2SD_SNAPSHOT_SIZE="1000x760", COCO2SD_SNAPSHOT_CARD="SD card")
        size = {"servers": "1000x1000"}.get(name, "1000x760")
        env["COCO2SD_SNAPSHOT_SIZE"] = size
        cmd = ([sys.executable, "-c", STANDIN, APP, tab, os.path.join(home, "FUJISD")]
               if name in ("tnfs", "servers") else [sys.executable, APP])
        subprocess.run(cmd, env=env, cwd=home, timeout=90,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        bw.terminate(); bw.wait()
        print("wrote", os.path.relpath(out, ROOT) if os.path.exists(out) else f"NOTHING for {name}")
    shutil.rmtree(home, ignore_errors=True)


if __name__ == "__main__":
    main()
