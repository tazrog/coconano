"""emulator.py -- the CoCo Nano emulator (coco2/emu) on a simulated SD card.

The simulated card is a folder laid out exactly as a real card, made from the
same folders a transfer copies -- so what runs in the emulator is what the
board would run.  Around a run:

    before   what the emulator saved last time (disks, recorded tapes,
             printouts, settings) is synced back into the profiles, as from a
             real card; then the card is brought up to date from the folders
    after    the same sync again, so a game saved in the emulator is in your
             Disks folder when the window closes

    find()                     the emulator's program, or None
    stage(conf, log)           sync, then write the simulated card -> problems
    sync_back(conf, log)       sync only -> (results, problems)
    start(machine, ...)        run it on the simulated card -> Popen

FujiNet (the REV 7 board's, in the emulator: SETTINGS > FUJINET there) sends
the CoCo's serial port to FujiNet-PC, FujiNet's firmware built for a PC:

    fujinet(conf)              the choices: on, server, start FujiNet-PC, its folder
    fujinet_pc(conf)           FujiNet-PC's folder (the one with `fujinet`), or None
    start_fujinet_pc(conf)     run it, unless one already answers -> Popen or None
    build_fujinet_pc(log)      coco2/emu/build_fujinet.sh -> exit code
    get_fujidos(carts, log)    FujiDOS's serial ROMs from their GitHub release into
                               a CARTS folder -> the files written
"""

import json
import os
import shutil
import socket
import subprocess
import time
import urllib.request

import fujirom
import sdcore

HERE = os.path.dirname(os.path.abspath(__file__))
EMU_DIR = os.path.normpath(os.path.join(HERE, "..", "coco2", "emu"))
EMU_BIN = os.path.join(EMU_DIR, "build", "coconano-emu")
CARD = os.path.join(sdcore.PROFILE_HOME, "Emulator SD card")
VIDEOS = os.path.join(os.path.expanduser("~"), "Videos", "CoCo Nano")   # Ctrl-R's recordings
FNPC_DIR = os.path.join(EMU_DIR, "build", "fujinet", "fujinet-firmware", "build", "dist")
FNPC_BUILD = os.path.join(EMU_DIR, "build_fujinet.sh")
FNPC_LOG = os.path.join(os.path.expanduser("~"), ".cache", "coconano", "fujinet-pc.log")
SERVER = "localhost:65504"                # FujiNet-PC's CoCo build: its Becker port
FUJIDOS_REPO = "RichStephens/fujidos-coco"
# (and in FUJI, updated and named for the board's F5 key: fujirom.py)
FUJIDOS = {"coco2": "FUJIDOS2.CCC", "coco3": "FUJIDOS3.CCC"}   # in CARTS


def find():
    """The emulator's program: the project's build, else one on the PATH."""
    if os.access(EMU_BIN, os.X_OK):
        return EMU_BIN
    return shutil.which("coconano-emu")


def can_build():
    return os.path.isfile(os.path.join(EMU_DIR, "build.sh"))


def build(log=print):
    """Build the emulator with its build.sh (gcc and SDL2 needed) -> exit code."""
    p = subprocess.Popen(["bash", os.path.join(EMU_DIR, "build.sh")], cwd=EMU_DIR,
                         stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    for line in p.stdout:
        log(line.rstrip())
    return p.wait()


def card_folder(conf):
    return conf.get("emu_card") or CARD


def videos_folder(conf):
    """Where the emulator's Ctrl-R recordings go: the folder chosen, else
    ~/Videos/CoCo Nano."""
    return (conf.get("emulator") or {}).get("videos") or VIDEOS


def sync_back(conf, log=print, card=None):
    """Bring what the emulator saved back into the profiles -> (results, problems)."""
    card = card or card_folder(conf)
    results, problems = [], []
    if not os.path.isdir(card):
        return results, problems
    for key in sdcore.card_holds(card):
        if key not in conf["profiles"]:
            continue
        res = sdcore.sync_card(card, key, conf["profiles"][key], log=log)
        results.append(res)
        problems += [f"{sdcore.PLATFORMS[key].name}: {p}" for p in res.problems]
    return results, problems


def stage(conf, log=print, progress=None, cancel=None, card=None):
    """The simulated card made from the folders, after a sync -> problems.
    Nothing is written if the sync had problems (a disk could be lost)."""
    card = card or card_folder(conf)
    os.makedirs(card, exist_ok=True)
    sdcore.mirror_coco(conf)
    _, problems = sync_back(conf, log, card)
    if problems:
        return problems
    plan = sdcore.profile_plan(card, conf, "coco2")
    with sdcore.platform("coco2"):
        problems += sdcore.execute(card, plan, log=log, progress=progress, cancel=cancel)
        sdcore.record_card(card, "coco2")
    p3 = sdcore.coco3_rom_plan(card, conf)
    with sdcore.platform("coco3"):
        problems += sdcore.execute(card, p3, log=log, progress=progress, cancel=cancel)
        sdcore.record_card(card, "coco3")
    return problems


def start(machine="coco2", fullscreen=False, card=None, conf=None, videos=None):
    """Run the emulator on the simulated card, as the CoCo 2 or the CoCo 3,
    its recordings going to `videos` (else the folder chosen in conf), with
    FujiNet on or off as conf says (always said, so this choice is the one
    that counts, not what the emulator remembers)."""
    exe = find()
    if not exe:
        raise FileNotFoundError("the emulator is not built (coco2/emu/build.sh)")
    args = [exe, card or card_folder(conf or {}), f"--{machine}"]
    if fullscreen:
        args.append("--fullscreen")
    args += ["--videos", videos or videos_folder(conf or {})]
    fn = fujinet(conf or {})
    args.append(f"--fujinet={fn['server']}" if fn["on"] else "--no-fujinet")
    return subprocess.Popen(args, cwd=EMU_DIR, stdout=subprocess.DEVNULL,
                            stderr=subprocess.PIPE, text=True)


def has_basic(card, machine):
    """Whether the simulated card has a ROM the machine can start on."""
    found = sdcore.find_ci(card, (sdcore.ROM_DIRS[machine],))
    if not found:
        return False
    d = os.path.join(card, found[0])
    sizes = [os.path.getsize(os.path.join(d, f)) for f in os.listdir(d)
             if os.path.isfile(os.path.join(d, f))]
    return any(s == 32768 for s in sizes) if machine == "coco3" else \
        any(s >= 8192 for s in sizes)


# --------------------------------------------------------------------------
# FujiNet
# --------------------------------------------------------------------------
def fujinet(conf):
    """The Emulator tab's FujiNet choices, with their defaults."""
    f = (conf.get("emulator") or {}).get("fujinet") or {}
    return {"on": bool(f.get("on", False)),
            "server": f.get("server") or SERVER,
            "start_pc": bool(f.get("start_pc", True)),
            "pc_dir": f.get("pc_dir") or ""}


def set_fujinet(conf, **kw):
    f = fujinet(conf)
    f.update(kw)
    if f["server"] == SERVER:
        f["server"] = ""
    if f["pc_dir"] == FNPC_DIR:
        f["pc_dir"] = ""
    conf.setdefault("emulator", {})["fujinet"] = f


def split_server(server):
    """"HOST:PORT", "HOST", "[V6]:PORT" -> (host, port)."""
    s = server.strip()
    if s.startswith("["):
        host, _, rest = s[1:].partition("]")
        return host, int(rest[1:]) if rest.startswith(":") else 65504
    if s.count(":") == 1:
        host, port = s.split(":")
        return host, int(port)
    return s, 65504


def is_local(server):
    try:
        host = split_server(server)[0]
    except ValueError:
        return False
    return host in ("localhost", "127.0.0.1", "::1", "")


def answers(server, timeout=0.3):
    """Whether something accepts a connection there.  (FujiNet-PC takes one
    client at a time, but a probe that only connects and closes is let go.)"""
    try:
        host, port = split_server(server)
    except ValueError:
        return False
    for fam in (socket.AF_INET, socket.AF_INET6):
        try:
            for ai in socket.getaddrinfo(host or "localhost", port, fam, socket.SOCK_STREAM):
                with socket.socket(ai[0], ai[1]) as so:
                    so.settimeout(timeout)
                    if so.connect_ex(ai[4]) == 0:
                        return True
        except OSError:
            pass
    return False


def port_taken(server):
    """For a server on this computer: whether its port is already bound.
    FujiNet-PC takes one client at a time and stops accepting while it has
    one, so with an emulator connected a probe can go unanswered although it
    is running; a bind still fails."""
    try:
        port = split_server(server)[1]
    except ValueError:
        return False
    for fam, addr in ((socket.AF_INET, "127.0.0.1"), (socket.AF_INET6, "::1")):
        try:
            with socket.socket(fam, socket.SOCK_STREAM) as so:
                so.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
                so.bind((addr, port))
        except OSError as e:
            if e.errno == 98:            # EADDRINUSE
                return True
    return False


def fujinet_pc(conf):
    """FujiNet-PC's folder: the one chosen, else the one build_fujinet.sh
    makes; None if neither has the program."""
    for d in (fujinet(conf)["pc_dir"], FNPC_DIR):
        if d and os.access(os.path.join(d, "fujinet"), os.X_OK):
            return d
    return None


def start_fujinet_pc(conf, wait=8.0):
    """Run FujiNet-PC from its folder, its output into FNPC_LOG, and wait
    until it answers on the server's port -> the Popen, or None if one
    already answers there.  Raises FileNotFoundError if it is not built,
    and RuntimeError if it did not come up."""
    server = fujinet(conf)["server"]
    if port_taken(server) or answers(server):
        return None
    d = fujinet_pc(conf)
    if not d:
        raise FileNotFoundError("FujiNet-PC is not built (Build FujiNet-PC, or "
                                "coco2/emu/build_fujinet.sh)")
    os.makedirs(os.path.dirname(FNPC_LOG), exist_ok=True)
    log = open(FNPC_LOG, "w")
    p = subprocess.Popen(["./fujinet", "-c", "fnconfig.ini"], cwd=d, stdout=log,
                         stderr=subprocess.STDOUT, start_new_session=True)
    log.close()
    end = time.time() + wait
    while time.time() < end:
        if p.poll() is not None:
            raise RuntimeError(f"FujiNet-PC stopped at once (exit {p.returncode}): see {FNPC_LOG}")
        try:
            if "accepting connections" in open(FNPC_LOG, errors="replace").read():
                return p
        except OSError:
            pass
        time.sleep(0.2)
    p.terminate()
    raise RuntimeError(f"FujiNet-PC did not start listening on {server}: see {FNPC_LOG} "
                       "(its own port is [BOIP] port= in fnconfig.ini, beside it)")


def stop_fujinet_pc(p):
    if p and p.poll() is None:
        p.terminate()
        try:
            p.wait(5)
        except subprocess.TimeoutExpired:
            p.kill()


def can_build_fujinet_pc():
    return os.path.isfile(FNPC_BUILD)


def build_fujinet_pc(log=print):
    """coco2/emu/build_fujinet.sh: fetch FujiNet's source and build
    FujiNet-PC for the CoCo -> exit code."""
    p = subprocess.Popen(["bash", FNPC_BUILD], cwd=EMU_DIR,
                         stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    for line in p.stdout:
        log(line.rstrip())
    return p.wait()


def has_fujidos(carts):
    """The FujiDOS cartridges a CARTS folder has, by machine."""
    found = {}
    if carts and os.path.isdir(carts):
        for f in os.listdir(carts):
            u = f.upper()
            if u.startswith("FUJIDOS") and u.endswith(".CCC"):
                found.setdefault("coco3" if "3" in u[7:-4] else "coco2", f)
    return found


def get_fujidos(carts, log=print, fuji="", edition=None):
    """FujiDOS's serial-port (bit-banger) ROMs for the CoCo 2 and the CoCo 3,
    from the newest fujidos-coco release on GitHub, into the CARTS folder as
    FUJIDOS2.CCC and FUJIDOS3.CCC -> the files written.  With a FUJI folder,
    also into that as FUJI2.CCC and FUJI3.CCC, ready for the board's F5 key,
    where there are none yet (one there may be for another edition)."""
    req = urllib.request.Request(f"https://api.github.com/repos/{FUJIDOS_REPO}/releases/latest",
                                 headers={"Accept": "application/vnd.github+json",
                                          "User-Agent": "coconano-sdcard"})
    with urllib.request.urlopen(req, timeout=20) as r:
        rel = json.load(r)
    log(f"FujiDOS {rel.get('tag_name', '?')}, from github.com/{FUJIDOS_REPO}")
    os.makedirs(carts, exist_ok=True)
    wrote = []
    for key, name in FUJIDOS.items():
        want = f"fujidos-bitbanger-{key}-"
        asset = next((a for a in rel.get("assets", []) if a["name"].startswith(want)
                      and a["name"].endswith(".rom")), None)
        if not asset:
            log(f"  no {want}*.rom in that release")
            continue
        with urllib.request.urlopen(urllib.request.Request(
                asset["browser_download_url"], headers={"User-Agent": "coconano-sdcard"}),
                timeout=60) as r:
            data = r.read()
        if len(data) != 16384:
            log(f"  {asset['name']} is {len(data)} bytes, not 16384: left out")
            continue
        dest = os.path.join(carts, name)
        with open(dest, "wb") as f:
            f.write(data)
        log(f"  {asset['name']} -> {dest}")
        wrote.append(dest)
        if fuji:
            try:
                fujirom.update(dest, fuji, log=lambda t: log("  " + t),
                               replace=False, edition=edition)
            except (OSError, ValueError) as e:
                log(f"  not put in {fuji} for F5: {e}")
    return wrote
