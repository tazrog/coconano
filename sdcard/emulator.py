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
"""

import os
import shutil
import subprocess

import sdcore

HERE = os.path.dirname(os.path.abspath(__file__))
EMU_DIR = os.path.normpath(os.path.join(HERE, "..", "coco2", "emu"))
EMU_BIN = os.path.join(EMU_DIR, "build", "coconano-emu")
CARD = os.path.join(sdcore.PROFILE_HOME, "Emulator SD card")
VIDEOS = os.path.join(os.path.expanduser("~"), "Videos", "CoCo Nano")   # Ctrl-R's recordings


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
    its recordings going to `videos` (else the folder chosen in conf)."""
    exe = find()
    if not exe:
        raise FileNotFoundError("the emulator is not built (coco2/emu/build.sh)")
    args = [exe, card or card_folder(conf or {}), f"--{machine}"]
    if fullscreen:
        args.append("--fullscreen")
    args += ["--videos", videos or videos_folder(conf or {})]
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
