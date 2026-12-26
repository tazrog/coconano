#!/usr/bin/env python3
"""CoCo Nano -- the desktop program for the CoCo Nano (a Tang Nano 20K that
is a CoCo 2 or a CoCo 3).

  * the SD card: cartridges, disks, tapes and ROMs go on in the layout and
    names the FPGA reads, for both machines at once; what the machine saved
    comes back first (sync)
  * the board: its firmware, and the keyboard Pico's
  * the emulator (coco2/emu) on a simulated card made from the same folders
    (emulator.py)
  * cartridges and tapes captured from a real CoCo through a USB sound
    adapter (capture.py, cocotape.py)
  * help: its own pages and the Operator's Manual (helpdoc.py)

The window's Emulator, Capture and Help tabs are in ui_pages.py.

    ./nano_sdcard.py                   the window
    ./nano_sdcard.py --cli CARD  [..]  the card from a terminal (--help)
    ./nano_sdcard.py --cli --emu coco3  the emulator on the simulated card
    coco                               the same, installed by install.sh (coco help)
"""

import argparse
import dataclasses
import datetime
import os
import sys
import threading

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import sdcore  # noqa: E402
import fujirom  # noqa: E402
import github_fw  # noqa: E402
import tnfs  # noqa: E402

APP_TITLE = "CoCo Nano"


# ==========================================================================
# Command line
# ==========================================================================
def cli(argv):
    ap = argparse.ArgumentParser(prog="nano_sdcard.py --cli",
                                 description="CoCo Nano: lay out an SD card for the "
                                             "Tang Nano 20K's CoCo 2 or CoCo 3.")
    ap.add_argument("card", nargs="?", help="the card's mount point")
    ap.add_argument("--profile", choices=sdcore.PROFILE_ORDER,
                    help="the machine to set the card up for (default: the "
                         "profile last chosen in the window)")
    for kind, label in sdcore.KIND_LABEL.items():
        ap.add_argument("--fuji" if kind == "fuji" else f"--{kind}s", dest=kind, metavar="DIR",
                        help=f"{label} folder ('' to leave that folder alone)")
    ap.add_argument("--no-blank-tapes", action="store_true",
                    help="do not add the ten blank tapes in /TAPES/BLANK")
    ap.add_argument("--no-folders", action="store_true",
                    help="put every file straight into the four card folders, "
                         "instead of keeping the subfolders they are in")
    ap.add_argument("--no-replace", action="store_true",
                    help="keep card files that differ from the source")
    ap.add_argument("--tidy", action="store_true",
                    help="rewrite every category with 8.3 names, keeping every "
                         "file (the menus are A-Z after every transfer anyway)")
    ap.add_argument("--prune", action="store_true",
                    help="remove card files not in the source folders "
                         "(keeps NEWnn.DSK, CSAVE.CAS, BLANK0-9.CAS)")
    ap.add_argument("--cfg", action="store_true",
                    help="write the settings file (COCO2.CFG or COCO3.CFG)")
    ap.add_argument("--settings", type=lambda s: int(s, 0), default=None,
                    help="settings word for it (default: the profile's settings)")
    ap.add_argument("--dry-run", action="store_true",
                    help="show what would happen; nothing is synced or written")
    ap.add_argument("--sync", action="store_true",
                    help="bring the card's disks and tapes back into the profile's "
                         "machine's profile (if the card holds it), and do nothing else")
    ap.add_argument("--all-disks", action="store_true",
                    help="with --sync: every disk on the card that differs comes back, "
                         "not only those the machine changed")
    ap.add_argument("--no-merge", action="store_true",
                    help="a disk changed both on the card and here comes back whole "
                         "(the card's), instead of merged file by file")
    # A card holds all three machines now, so there is nothing to switch;
    # both are still taken, and do nothing, so old scripts keep running.
    ap.add_argument("--switch", action="store_true", help=argparse.SUPPRESS)
    ap.add_argument("--drop-leftovers", action="store_true", help=argparse.SUPPRESS)
    ap.add_argument("--prints", metavar="DIR",
                    help="save the profile's CoCo's printouts into DIR, each as .TXT "
                         "and as a PDF, and do nothing else: the CoCo 2's from the "
                         "card's /PRINTS, the CoCo 3's (--profile coco3) from /PRINTS3")
    ap.add_argument("--flash", nargs="?", const="", metavar="ZIP",
                    help="program a firmware zip onto the board's SPI flash and "
                         "do nothing else (no card needed); without ZIP, the "
                         "newest one of the profile's in its release folder")
    ap.add_argument("--latest", action="store_true",
                    help="with --flash or --flash-sram: download the latest release's "
                         f"zip for the profile from GitHub ({github_fw.REPO}) and use it "
                         "(--edition 6309 for the CoCo 3's 6309 edition, --edition fujinet "
                         "for either machine's FujiNet edition)")
    ap.add_argument("--edition", default="", metavar="ED",
                    help="with --latest: an edition of the machine (6309, fujinet)")
    ap.add_argument("--flash-sram", nargs="?", const="", metavar="ZIP",
                    help="same, but into the FPGA's SRAM: gone at power off")
    ap.add_argument("--emu", nargs="?", const="coco2", choices=sdcore.PROFILE_ORDER,
                    metavar="MACHINE",
                    help="run the emulator as coco2 (the default) or coco3 on the simulated "
                         "SD card: brought up to date from your folders first, and what it "
                         "saved synced back when it closes; no card needed")
    ap.add_argument("--no-update", action="store_true",
                    help="with --emu: start on the simulated card as it is")
    ap.add_argument("--fullscreen", action="store_true", help="with --emu: full screen")
    ap.add_argument("--videos", metavar="DIR",
                    help="with --emu: save its Ctrl-R screen recordings in DIR (remembered; "
                         "the Emulator tab's choice, ~/Videos/CoCo Nano at first)")
    ap.add_argument("--fujinet", nargs="?", const="", metavar="HOST:PORT",
                    help="with --emu: FujiNet on (remembered): the CoCo's serial port talks "
                         "DriveWire to FujiNet-PC at HOST:PORT (localhost:65504), which is "
                         "started with the emulator if it is built and not already running")
    ap.add_argument("--no-fujinet", action="store_true",
                    help="with --emu: FujiNet off (remembered): the printer is back")
    ap.add_argument("--tnfs", action="store_true",
                    help="sync the disks of a TNFS server into the profile's DISKS "
                         "folder (into DISKS/TNFS), and do nothing else: one way, new "
                         "and changed disks only, nothing deleted, a disk changed here "
                         "never overwritten; no card needed.  The server is the one "
                         "set with --tnfs-host (remembered)")
    ap.add_argument("--tnfs-host", metavar="HOST", help="with --tnfs: the server (remembered)")
    ap.add_argument("--tnfs-port", type=int, metavar="PORT",
                    help=f"with --tnfs: its UDP port (default {tnfs.DEFAULT_PORT})")
    ap.add_argument("--tnfs-path", metavar="PATH",
                    help="with --tnfs: the folder on the server to sync from (default /)")
    ap.add_argument("--tnfs-mount", metavar="PATH",
                    help="with --tnfs: the mount point asked for (default /)")
    ap.add_argument("--tnfs-folder", metavar="NAME",
                    help=f"with --tnfs: the folder in DISKS it goes into "
                         f"(default {tnfs.DEFAULT_FOLDER})")
    ap.add_argument("--tnfs-push", action="store_true",
                    help="with --tnfs: the other way: send back to the server the disks "
                         "in DISKS/TNFS the CoCo saved to since they came from it, each "
                         "to where it came from, if the server's copy is unchanged")
    ap.add_argument("--tnfs-ls", nargs="?", const="", metavar="PATH",
                    help="with --tnfs: list a folder on the server (default: the last one)")
    ap.add_argument("--tnfs-mkdir", metavar="PATH",
                    help="with --tnfs: make a folder on the server (and those above it)")
    ap.add_argument("--tnfs-send", nargs="+", metavar="FILE",
                    help="with --tnfs: copy these files (a folder: all of it) to the "
                         "server folder --tnfs-to; one already there with the same "
                         "bytes is skipped, one that differs too unless --tnfs-replace")
    ap.add_argument("--tnfs-to", metavar="PATH",
                    help="with --tnfs-send: the server folder (default: the last one)")
    ap.add_argument("--tnfs-replace", action="store_true",
                    help="with --tnfs-send: replace server files that differ")
    ap.add_argument("--pico", nargs="?", const="", metavar="UF2",
                    help="copy the profile's keyboard firmware (or UF2) onto a Pico "
                         "plugged in with BOOTSEL held, and do nothing else")
    a = ap.parse_args(argv)

    conf = sdcore.load_config()
    key = a.profile or conf["profile"]
    prof = conf["profiles"][key]
    sdcore.use_platform(key)
    name = sdcore.PLATFORMS[key].name

    if a.flash is not None or a.flash_sram is not None:
        zp = a.flash if a.flash is not None else a.flash_sram
        if a.latest and not zp:
            try:
                rel = github_fw.latest()
                asset = github_fw.pick(rel, key, a.edition)
                if asset is None:
                    print(f"release {rel.tag} has no {name} firmware zip", file=sys.stderr)
                    return 2
                print(f"latest release {rel.tag}: downloading {asset.name}")
                zp = github_fw.download(asset, rel)
            except github_fw.GitHubError as e:
                print(f"GitHub: {e}", file=sys.stderr)
                return 2
        if not zp:
            found = []
            for folder in (prof.get("firmware_dir"), sdcore.firmware_folder(key=key)):
                found = sdcore.find_firmware(folder or "", key, prof.get("firmware_edition"))
                if found:
                    break
            if not found:
                print(f"no firmware zip given, and no {name} one in its release "
                      "folder (run 'make' in its project)", file=sys.stderr)
                return 2
            zp = found[0]
        try:
            fw = sdcore.read_firmware(zp)
        except ValueError as e:
            print(f"{zp}: {e}", file=sys.stderr)
            return 2
        if fw.platform and fw.platform != key:
            print(f"{zp} is {sdcore.PLATFORMS[fw.platform].name} firmware, not "
                  f"{name}'s (use --profile {fw.platform})", file=sys.stderr)
            return 2
        print(f"{fw.label() if fw.platform else name} firmware {fw.version} ({fw.size} bytes) from {fw.path}")
        return sdcore.flash_firmware(zp, "sram" if a.flash is None else "flash")

    if a.emu:
        if a.videos:
            conf.setdefault("emulator", {})["videos"] = os.path.abspath(os.path.expanduser(a.videos))
            sdcore.save_config(conf)
        if a.fujinet is not None or a.no_fujinet:
            import emulator
            kw = {"on": not a.no_fujinet}
            if a.fujinet:
                kw["server"] = a.fujinet
            emulator.set_fujinet(conf, **kw)
            sdcore.save_config(conf)
        return run_emulator(conf, a.emu, update=not a.no_update, fullscreen=a.fullscreen)

    if a.tnfs:
        ts = tnfs.settings(conf)
        for opt, field in (("tnfs_host", "host"), ("tnfs_port", "port"),
                           ("tnfs_path", "path"), ("tnfs_mount", "mount"),
                           ("tnfs_folder", "folder")):
            if getattr(a, opt) is not None:
                ts[field] = getattr(a, opt)
        conf["tnfs"] = ts
        if not ts["host"]:
            ap.error("--tnfs needs a server: --tnfs-host HOST (remembered after)")
        # the CoCos share one DISKS folder: the CoCo 2's profile's
        disks = sdcore.profile_sources(conf["profiles"]["coco2"], "coco2", need=("disk",))["disk"]
        sdcore.mirror_coco(conf)
        sdcore.save_config(conf)
        try:
            if a.tnfs_ls is not None or a.tnfs_mkdir or a.tnfs_send:
                return tnfs_by_hand(a, conf, ts)
            res = (tnfs.push_tnfs if a.tnfs_push else tnfs.sync_tnfs)(ts, disks)
        except tnfs.TNFSError as e:
            print(f"TNFS: {e}", file=sys.stderr)
            return 2
        return 1 if res.problems else 0

    if a.pico is not None:
        if a.pico:
            got = (os.path.basename(a.pico), sdcore.read(a.pico))
        else:
            zips = sdcore.find_firmware(prof.get("firmware_dir") or
                                        sdcore.firmware_folder(key=key) or "", key)
            fw = None
            if zips:
                try:
                    fw = sdcore.read_firmware(zips[0])
                except ValueError:
                    fw = None
            got = sdcore.pico_firmware(key, fw)
        if not got:
            print(f"no Pico firmware found for {name}", file=sys.stderr)
            return 2
        drives = sdcore.pico_drives()
        if not drives:
            print("no Pico in BOOTSEL: hold its button while plugging it in, then "
                  "run this again", file=sys.stderr)
            return 2
        sdcore.install_uf2(got[1], drives[0])
        print(f"copied {got[0]} onto the Pico at {drives[0]}; it restarts on it")
        return 0

    if not a.card:
        ap.error("a card mount point is required (or use --flash, --pico or --emu on its own)")

    if a.prints:
        done = sdcore.save_prints(a.card, a.prints)
        print(f"{len(done)} new {name} printout(s) from /{sdcore.PRINTS_FOLDER} saved to {a.prints}")
        return 0

    # One card holds all three machines, each in its own part: a transfer
    # syncs and writes the profile's machine's, and leaves the others' alone.
    holds = sdcore.card_holds(a.card)
    on = key if key in holds else None
    if holds:
        print("the card holds: " + ", ".join(sdcore.PLATFORMS[k].name for k in holds))

    def show_sync(res):
        for rel, dest in res.copied:
            print(f"synced   {rel} -> {dest}")
        for old, new in res.moved:
            print(f"moved    {old} -> {new}")
        for rel, dest, what in res.merged:
            print(f"merged   {rel} -> {dest}")
            for w in what:
                print(f"           {w}")
        for rel, why in res.kept:
            if why not in ("a blank tape", "made from the files here"):
                print(f"left     {rel}: {why}")
        for p in res.problems:
            print("problem:", p)

    if a.sync:
        if not on:
            print(f"the card holds nothing of the {name}'s: nothing to sync")
            return 0
        if a.dry_run:
            print(f"would sync the card into the {sdcore.PLATFORMS[on].name} profile")
            return 0
        res = sdcore.sync_card(a.card, on, conf["profiles"][on], log=lambda t: None,
                               all_disks=a.all_disks, merge=False if a.no_merge else None)
        show_sync(res)
        sdcore.save_config(conf)
        print(f"synced {len(res.copied)} file(s) into the {sdcore.PLATFORMS[on].name} profile")
        return 1 if res.problems else 0

    sources = dict(prof.get("sources") or {})
    for kind in sdcore.FOLDERS:
        if getattr(a, kind, None) is not None:
            sources[kind] = getattr(a, kind)
    sources = {k: sources.get(k, "") for k in sdcore.FOLDERS}
    enabled = {k: bool(sources.get(k)) for k in sdcore.FOLDERS}
    settings = sdcore.Settings.from_dict(prof.get("settings") or {})
    if a.settings is not None:
        settings = sdcore.Settings.from_word(a.settings)
    items = sdcore.scan_sources(sources, blank_tapes=not a.no_blank_tapes,
                                folders=not a.no_folders)

    if not a.dry_run and on:
        res = sdcore.sync_card(a.card, on, conf["profiles"][on], log=lambda t: None,
                               merge=False if a.no_merge else None)
        show_sync(res)
        sdcore.save_config(conf)
        if res.problems:
            print("the sync had problems, so nothing is written to the card", file=sys.stderr)
            return 1
        items = sdcore.scan_sources(sources, blank_tapes=not a.no_blank_tapes,
                                    folders=not a.no_folders)
    plan_card = a.card
    plan = sdcore.make_plan(plan_card, items, tidy=a.tidy, prune=a.prune,
                            replace=not a.no_replace, write_cfg=a.cfg,
                            settings=settings, enabled=enabled,
                            shared_keep=sdcore.coco_shared_names(conf, key) if a.prune
                            else frozenset())
    plan.cfg_fallback = sdcore.profile_cfg(prof, key)
    for it in items:
        print(f"{it.status:<8} {it.where + '/':<16} {it.card_name:<13} "
              f"{it.size:>8}  {os.path.basename(it.src.split('|')[0])}  {it.note}")
    if sdcore.PLATFORMS[key].layout == "coco":
        print(f"\nmenu entries: {len(plan.catalogue)} / {sdcore.MAX_ENTRIES}")
        for place, n in sorted(plan.views.items()):
            print(f"  opening /{place}: {n} / {sdcore.MAX_ENTRIES}")
    for w in plan.warnings:
        print("warning:", w)
    if a.dry_run:
        if on:
            print(f"(a real run first syncs the card into the {sdcore.PLATFORMS[on].name} "
                  "profile)")
        return 0

    problems = sdcore.execute(a.card, plan)
    sdcore.record_card(a.card, key)
    for p in problems:
        print("problem:", p)
    return 1 if problems else 0


def tnfs_by_hand(a, conf, ts):
    """coco tnfs --tnfs-ls / --tnfs-mkdir / --tnfs-send: what the TNFS tab
    does, from a terminal."""
    def remember(path):
        ts["browse"] = path
        conf["tnfs"] = ts
        sdcore.save_config(conf)

    with tnfs.Client(ts["host"], ts["port"], ts.get("mount") or "/",
                     ts.get("user") or "", ts.get("password") or "") as c:
        if a.tnfs_mkdir:
            c.makedirs(a.tnfs_mkdir)
            print(f"TNFS: made {a.tnfs_mkdir}")
        if a.tnfs_send:
            to = a.tnfs_to or ts.get("browse") or "/"
            pairs = []
            for f in a.tnfs_send:
                f = os.path.abspath(os.path.expanduser(f))
                if os.path.isdir(f):
                    base = os.path.dirname(f.rstrip(os.sep))
                    for rel in tnfs.local_files(f):
                        full = os.path.join(f, *rel.split("/"))
                        pairs.append((full, tnfs._join(
                            to, os.path.relpath(full, base).replace(os.sep, "/"))))
                elif os.path.isfile(f):
                    pairs.append((f, tnfs._join(to, os.path.basename(f))))
                else:
                    print(f"TNFS: no file {f}", file=sys.stderr)
                    return 2
            plan = tnfs.plan_send(c, pairs)
            replace = {i.dst for i in plan if i.state == tnfs.DIFFERS} if a.tnfs_replace else set()
            for i in plan:
                if i.state == tnfs.DIFFERS and i.dst not in replace:
                    print(f"TNFS: skipped {i.dst}: differs on the server (--tnfs-replace "
                          "to replace it)")
                elif i.state == tnfs.BLOCKED:
                    print(f"TNFS: skipped {i.dst}: {i.why}")
            res = tnfs.send(c, plan, replace=replace)
            print(f"TNFS: {res.summary()}")
            remember(to)
            if res.problems:
                return 1
        if a.tnfs_ls is not None:
            path = a.tnfs_ls or ts.get("browse") or "/"
            for name, st in c.entries(path):
                print(f"{name}/" if st.is_dir else f"{name:40} {st.size:>10}")
            remember(path)
    return 0


def run_emulator(conf, machine, update=True, fullscreen=False):
    """The Emulator tab from a terminal: update the simulated card, run the
    emulator on it, and sync back what it saved when it closes."""
    import emulator
    if not emulator.find():
        print("the emulator is not built: run coco2/emu/build.sh (or Build emulator "
              "on the Emulator tab)", file=sys.stderr)
        return 2
    card = emulator.card_folder(conf)
    if update:
        print(f"updating the simulated card {card} ...")
        problems = emulator.stage(conf, log=lambda t: None)
        sdcore.save_config(conf)
        if problems:
            for p in problems:
                print("problem:", p, file=sys.stderr)
            return 1
    if not emulator.has_basic(card, machine):
        print(f"warning: the simulated card has no ROM the {sdcore.PLATFORMS[machine].name} "
              f"can start on: put one in its ROM folder (ROMS/{sdcore.LIB_MACHINE[machine]})", file=sys.stderr)
    print(f"the {sdcore.PLATFORMS[machine].name} emulator: F12 its menu, Ctrl-R records "
          f"into {emulator.videos_folder(conf)}")
    fn, fnpc = emulator.fujinet(conf), None
    if fn["on"]:
        print(f"FujiNet on: DriveWire to {fn['server']}; pick FUJIDOS in CARTS, then hold F5")
        if fn["start_pc"] and emulator.is_local(fn["server"]):
            try:
                fnpc = emulator.start_fujinet_pc(conf)
                print(f"FujiNet-PC started (its output: {emulator.FNPC_LOG})" if fnpc
                      else "FujiNet-PC is already running: using that one")
            except (OSError, RuntimeError) as e:
                print(f"warning: FujiNet-PC: {e}", file=sys.stderr)
        if not emulator.has_fujidos((conf["profiles"].get(machine, {}).get("sources") or {}).get("cart")):
            print("warning: no FUJIDOS*.CCC in the CARTS folder (the Emulator tab's "
                  "Get FujiDOS fetches it)", file=sys.stderr)
    try:
        proc = emulator.start(machine, fullscreen=fullscreen, card=card, conf=conf)
        proc.wait()
    finally:
        emulator.stop_fujinet_pc(fnpc)
    results, problems = emulator.sync_back(conf, log=lambda t: None, card=card)
    sdcore.save_config(conf)
    for res in results:
        for rel, dest in res.copied:
            print(f"synced   {rel} -> {dest}")
    for p in problems:
        print("problem:", p, file=sys.stderr)
    n = sum(len(r.copied) + len(r.merged) for r in results)
    print(f"{n} file(s) brought back from the simulated card" if n else
          "nothing to bring back from the simulated card")
    return 1 if problems else 0


# ==========================================================================
# Window
# ==========================================================================
def gui():
    import gi
    gi.require_version("Gtk", "3.0")
    from gi.repository import Gtk, GLib, Pango, Gdk, Gio, GObject

    OFFSET3 = 1 << 20          # list rows past this are the CoCo 3's ROMs,
    STATUS_TEXT = {
        "new": "copy", "replace": "replace", "same": "already on card",
        "keep": "keep card's copy", "skip": "cannot use", "off": "not copied",
        "tidy": "keep (tidied)", "remove": "remove from card",
        "oncard": "stays on card",
    }

    class SettingsDialog(Gtk.Dialog):
        ROWS = [
            ("artifact", "Artifact color", ["OFF", "PHASE A", "PHASE B"]),
            ("aspect_169", "Aspect ratio", ["4:3", "16:9"]),
            ("vdg_t1", "VDG chip", ["MC6847", "MC6847T1 (lowercase)"]),
            ("pal", "Video standard", ["NTSC 60 Hz", "PAL 50 Hz"]),
            ("kbd_pc", "Keyboard layout", ["CoCo natural", "PC modern"]),
            # Named as the CoCo's own SETTINGS menu names it (menu_overlay):
            # DISPLAY, HDMI TV or PC MONITOR (DVI).  A monitor gets DVI, which
            # carries no sound -- the headphone jack still plays.
            ("dvi", "Display", ["HDMI TV", "PC monitor (DVI, sound on the jack)"]),
            ("hdmi_mute", "HDMI audio", ["On", "Off (headphones only)"]),
            # (SPEED POKE went from the CoCo's menu on 2026-11-30)
        ]

        def __init__(self, parent, settings):
            super().__init__(title=f"{sdcore.PLATFORM.cfg_name} settings",
                             transient_for=parent, modal=True)
            if sdcore.PLATFORM.key == "coco3":
                # bit 3 is the CoCo 3's MONITOR row: composite or RGB
                self.ROWS = [r if r[0] != "vdg_t1" else
                             ("vdg_t1", "Monitor", ["RGB", "Composite"])
                             for r in self.ROWS]
            self.add_buttons("Defaults", 1, "Cancel", Gtk.ResponseType.CANCEL,
                             "OK", Gtk.ResponseType.OK)
            self.set_default_response(Gtk.ResponseType.OK)
            grid = Gtk.Grid(column_spacing=12, row_spacing=6, margin=12)
            self.get_content_area().add(grid)
            self.combos = {}
            for r, (field, label, choices) in enumerate(self.ROWS):
                lab = Gtk.Label(label=label, xalign=0)
                combo = Gtk.ComboBoxText()
                for c in choices:
                    combo.append_text(c)
                grid.attach(lab, 0, r, 1, 1)
                grid.attach(combo, 1, r, 1, 1)
                self.combos[field] = combo
            r = len(self.ROWS)
            note = Gtk.Label(xalign=0, wrap=True, max_width_chars=48)
            note.set_markup(
                "<small>There is no boot ROM to set: the CoCo 3 starts on the "
                "32 KB ROM in /ROMS/COCO3 at every power-up, with a disk ROM named "
                "DECB11 or DISK11 on top. Other ROMs can be loaded as "
                "cartridges from /CARTS.</small>"
                if sdcore.PLATFORM.key == "coco3" else
                "<small>There is no boot ROM to set: the CoCo builds its machine "
                "from what is in /ROMS/COCO2 at every power-up -- Color BASIC, the "
                "Extended half if the card has it, and a disk ROM named DECB11 "
                "or DISK11 on top. The CoCo's menu no longer lists /CUSTOM "
                "(ROM sets and custom ROMs went on 2026-11-30): load other ROMs "
                "as cartridges from /CARTS.</small>")
            grid.attach(note, 0, r, 2, 1)
            self.load(settings)
            self.show_all()

        def load(self, s):
            for field, _, _ in self.ROWS:
                self.combos[field].set_active(int(getattr(s, field)))

        def result(self):
            s = sdcore.Settings.default()
            for field, _, _ in self.ROWS:
                v = self.combos[field].get_active()
                cur = getattr(s, field)
                setattr(s, field, bool(v) if isinstance(cur, bool) else v)
            return s

    # The window's look, over the desktop theme's own colours (light or dark):
    # the tabs down the left, cards with a soft edge, a server's state as a
    # coloured pill, headings a little larger.
    CSS = b"""
    notebook.nano-tabs > header.left { background: alpha(@theme_fg_color, 0.03);
        border-right: 1px solid alpha(@theme_fg_color, 0.10); }
    notebook.nano-tabs > header.left > tabs > tab { padding: 7px 14px 7px 12px;
        min-width: 120px; border: none; border-radius: 6px; margin: 1px 6px; }
    notebook.nano-tabs > header.left > tabs > tab:checked {
        background: alpha(@theme_selected_bg_color, 0.18); }
    notebook.nano-tabs > header.left > tabs > tab:hover:not(:checked) {
        background: alpha(@theme_fg_color, 0.06); }
    notebook.nano-tabs > header.left > tabs > tab:checked label { font-weight: bold; }
    frame.nano-card > border { border: 1px solid alpha(@theme_fg_color, 0.12);
        border-radius: 8px; }
    frame.nano-card { background: alpha(@theme_fg_color, 0.025); border-radius: 8px; }
    label.nano-heading { font-size: 105%; }
    label.nano-pill { border-radius: 999px; padding: 2px 12px; font-weight: bold; }
    label.nano-pill-ok { background: #2ec27e; color: white; }
    label.nano-pill-off { background: alpha(@theme_fg_color, 0.15); }
    label.nano-pill-warn { background: #e5a50a; color: white; }
    label.nano-pill-missing { background: #c01c28; color: white; }
    """

    def add_css():
        prov = Gtk.CssProvider()
        prov.load_from_data(CSS)
        Gtk.StyleContext.add_provider_for_screen(
            Gdk.Screen.get_default(), prov, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)

    class Window(Gtk.ApplicationWindow):
        def __init__(self, app):
            super().__init__(application=app, title=APP_TITLE)
            add_css()
            # 1000 x 900, or less on a smaller screen
            w, h = 1000, 900
            try:
                area = Gdk.Display.get_default().get_primary_monitor().get_workarea()
                w, h = min(w, area.width - 40), min(h, area.height - 80)
            except (AttributeError, TypeError):
                pass
            self.set_default_size(w, h)
            # Nothing is saved until the profile is in the widgets: a page
            # saving its own settings while it is built would otherwise save
            # the folder rows still empty
            self.loading = True
            try:
                sdcore.make_library()       # the default folders, if not there
            except OSError:
                pass
            self.conf = sdcore.load_config()
            # One screen for both CoCos: the window works on the CoCo 2's
            # profile (the CoCo 3's beside it), and every transfer copies both.
            self.key = "coco2"
            self.conf["profile"] = self.key
            sdcore.mirror_coco(self.conf)
            sdcore.use_platform(self.key)
            # the CoCo 3's half of the CoCo screen: its ROM row's ticks, its
            # settings, and the plan of its ROM folder (replan)
            self.include3 = {}
            self.plan3 = None
            self.prof = self.conf["profiles"][self.key]
            self.settings = sdcore.Settings.from_dict(self.prof.get("settings") or {})
            self.settings3 = sdcore.Settings.from_dict(
                self.conf["profiles"]["coco3"].get("settings") or {})
            self.cards = []
            self.items = []
            self.plan = None
            self.busy = False
            self.cancel_flag = False
            self.card_key, self.card_how = None, "empty"
            # Card files the user unticked (delete them) or ticked back after
            # prune offered to delete them (keep them), by path on the card.
            self.drop, self.keep = set(), set()

            self.header = Gtk.HeaderBar(show_close_button=True, title=APP_TITLE)
            # minimize and maximize as well as close, whatever the desktop's
            # own button layout (GNOME's shows only close)
            self.header.set_decoration_layout("menu:minimize,maximize,close")
            self.set_titlebar(self.header)
            win = self.conf.get("window") or {}
            if win.get("w") and win.get("h"):
                self.resize(min(int(win["w"]), w), min(int(win["h"]), h))

            outer = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8,
                            margin=12)
            self.add(outer)

            # --- always in view: the machine and the card, on a card -------
            heads = Gtk.SizeGroup(mode=Gtk.SizeGroupMode.HORIZONTAL)
            topcard = Gtk.Frame()
            topcard.get_style_context().add_class("nano-card")
            top = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6, margin=10)
            topcard.add(top)
            outer.pack_start(topcard, False, False, 0)

            def headed(text):
                row = Gtk.Box(spacing=8)
                lab = self.heading(text)
                heads.add_widget(lab)
                row.pack_start(lab, False, False, 0)
                top.pack_start(row, False, False, 0)
                return row
            row = headed("Machines")
            self.machine_label = Gtk.Label(xalign=0)
            self.machine_label.set_line_wrap(True)
            row.pack_start(self.machine_label, True, True, 0)

            row = headed("SD card")
            self.card_combo = Gtk.ComboBoxText()
            self.card_combo.connect("changed", lambda *_: self.card_changed())
            row.pack_start(self.card_combo, True, True, 0)
            b = Gtk.Button.new_from_icon_name("view-refresh-symbolic", Gtk.IconSize.BUTTON)
            b.set_tooltip_text("Look for cards again")
            b.connect("clicked", lambda *_: self.refresh_cards())
            row.pack_start(b, False, False, 0)
            b = Gtk.Button(label="Folder…")
            b.set_tooltip_text("Use a folder instead (a mounted card, or a staging folder)")
            b.connect("clicked", lambda *_: self.choose_card_folder())
            row.pack_start(b, False, False, 0)
            self.eject_btn = Gtk.Button(label="Eject")
            self.eject_btn.connect("clicked", lambda *_: self.eject_card())
            row.pack_start(self.eject_btn, False, False, 0)
            row = headed("")
            self.card_status = Gtk.Label(xalign=0)
            self.card_status.set_line_wrap(True)
            row.pack_start(self.card_status, True, True, 0)

            # --- the tabs, over the log; the line between them drags -------
            self.paned = Gtk.Paned(orientation=Gtk.Orientation.VERTICAL)
            self.paned.set_wide_handle(True)
            outer.pack_start(self.paned, True, True, 0)
            self.tabs = Gtk.Notebook()
            self.tabs.set_scrollable(True)
            # the tabs as a list down the left, each an icon and a name
            self.tabs.set_tab_pos(Gtk.PositionType.LEFT)
            self.tabs.get_style_context().add_class("nano-tabs")
            self.paned.pack1(self.tabs, True, False)

            def page(title, tip=None):
                """A tab whose contents scroll when the window is too small."""
                box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10, margin=10)
                sw = Gtk.ScrolledWindow(hscrollbar_policy=Gtk.PolicyType.NEVER)
                sw.add(box)
                self.tabs.append_page(sw, self.tab_label(title, tip))
                return box

            # --- tab: what goes on the card ---------------------------------
            cardpage = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6, margin=10)
            self.tabs.append_page(cardpage, self.tab_label(
                "On the card", "What the next transfer puts on the card, and what is there"))
            head = Gtk.Box(spacing=6)
            head.pack_start(self.heading("What goes on the card"), False, False, 0)
            self.count_label = Gtk.Label(xalign=1)
            head.pack_end(self.count_label, False, False, 0)
            cardpage.pack_start(head, False, False, 0)
            # include, folder, card name, size, source, status, note, fg colour,
            # index, can-toggle, group (which of the tabs below it is on)
            self.store = Gtk.ListStore(bool, str, str, str, str, str, str, str, int, bool, str)
            # the list in tabs, one for each kind of thing on the card, and all
            self.kind_tabs = Gtk.Notebook()
            self.kind_tabs.set_scrollable(True)
            self.kind_pages = {}
            for group, title in self.GROUPS:
                model = self.store.filter_new()
                if group != "all":
                    model.set_visible_func(lambda m, it, g: m[it][10] == g, group)
                lab = Gtk.Label(label=title)
                self.kind_tabs.append_page(self.file_list(model), lab)
                self.kind_pages[group] = (lab, title)
            cardpage.pack_start(self.kind_tabs, True, True, 0)
            self.warn_label = Gtk.Label(xalign=0)
            self.warn_label.set_line_wrap(True)
            self.warn_label.set_selectable(True)
            wsw = Gtk.ScrolledWindow(hscrollbar_policy=Gtk.PolicyType.NEVER)
            wsw.set_propagate_natural_height(True)
            wsw.set_max_content_height(110)
            wsw.add(self.warn_label)
            cardpage.pack_start(wsw, False, False, 0)

            # --- tab: the folders it copies from ----------------------------
            box = page("Folders", "The folders on this computer that go onto the card")
            box.pack_start(self.heading("Copy from"), False, False, 0)
            grid = Gtk.Grid(column_spacing=10, row_spacing=6)
            self.src_check, self.src_btn = {}, {}
            rows = [k for k in sdcore.SOURCE_ORDER]
            rows.insert(rows.index("rom") + 1, "rom3")
            for r, kind in enumerate(rows):
                if kind == "rom":
                    text = f"CoCo 2 ROMs  →  /{sdcore.ROM_DIRS['coco2']}"
                elif kind == "rom3":
                    text = f"CoCo 3 ROMs  →  /{sdcore.ROM_DIRS['coco3']}"
                elif kind == "custom":
                    # (to /CUSTOM until firmware 20261130, which no longer reads it)
                    text = f"{sdcore.KIND_LABEL[kind]}  →  /CARTS, as cartridges"
                else:
                    text = f"{sdcore.KIND_LABEL[kind]}  →  /{sdcore.FOLDERS[kind][0]}"
                chk = Gtk.CheckButton(label=text)
                fc = Gtk.FileChooserButton(
                    title=("CoCo 3 ROMs" if kind == "rom3" else
                           sdcore.KIND_LABEL.get(kind, 'Files')) + " folder",
                    action=Gtk.FileChooserAction.SELECT_FOLDER)
                fc.set_hexpand(True)
                if kind == "rom3":
                    # the CoCo 3's ROMs: saved into its own profile, then
                    # the plan again
                    chk.connect("toggled", lambda *_: (self.save_conf(), self.rescan()))
                    fc.connect("file-set", lambda *_: (self.save_conf(), self.rescan()))
                else:
                    chk.connect("toggled", lambda *_: self.rescan())
                    fc.connect("file-set", lambda *_: self.rescan())
                grid.attach(chk, 0, r, 1, 1)
                grid.attach(fc, 1, r, 1, 1)
                self.src_check[kind], self.src_btn[kind] = chk, fc
            box.pack_start(grid, False, False, 0)

            # the cartridge F5 loads
            box.pack_start(self.heading("FujiNet cartridge (F5)"), False, False, 0)
            lab = Gtk.Label(xalign=0, wrap=True)
            lab.set_markup(
                "<small>F5 on the CoCo Nano loads <b>FUJI2.CCC</b> on the CoCo 2 and "
                "<b>FUJI3.CCC</b> on the CoCo 3, from the card's /FUJI folder. Choose a "
                "FujiNet ROM here, the regular FujiNet's <b>hdbdw3cc2.rom</b> or FujiDOS's, "
                "and it is made to work with the CoCo Nano and put in your FUJI folder "
                "under the right name; the file you choose is not changed. It is made for "
                "the firmware on the board, so say which that is: a ROM for the other one "
                "gives only ?IO ERROR."
                "</small>")
            box.pack_start(lab, False, False, 0)
            row = Gtk.Box(spacing=6)
            self.fujirom_btn = Gtk.Button(label="Update a FujiNet ROM…")
            self.fujirom_btn.connect("clicked", lambda *_: self.update_fujirom())
            row.pack_start(self.fujirom_btn, False, False, 0)
            row.pack_start(Gtk.Label(label="for the board's firmware:"), False, False, 0)
            self.fuji_ed = Gtk.ComboBoxText()
            for ed in fujirom.EDITIONS:
                self.fuji_ed.append(ed, ed)
            self.fuji_ed.set_tooltip_text(
                "The firmware edition flashed on the board: FujiNet (the bit-banger, with "
                "FujiNet's own DevKitC firmware) or FujiNet Fast (the Becker port)")
            self.fuji_ed.set_active_id(sdcore.fuji_edition(self.conf))
            self.fuji_ed.connect("changed", lambda *_: self.fuji_ed_chosen())
            row.pack_start(self.fuji_ed, False, False, 0)
            box.pack_start(row, False, False, 0)

            # the default folders, and the one folder to back up
            box.pack_start(self.heading("Default folders"), False, False, 0)
            lib = Gtk.Label(xalign=0, wrap=True)
            lib.set_markup(
                f"<small>A new install starts out with a folder for each of these in "
                f"<b>{GLib.markup_escape_text(sdcore.PROFILE_HOME)}</b>, with a copy of "
                f"this program's settings (settings.json). Copy that folder to keep a "
                f"backup; after installing again, paste it back into your home folder "
                f"before starting the program, and the folders and settings come back. "
                f"Any folder above can still be changed.</small>")
            box.pack_start(lib, False, False, 0)
            row = Gtk.Box(spacing=6)
            b = Gtk.Button(label="Use the default folders")
            b.set_tooltip_text("Point every row above at its folder in " + sdcore.PROFILE_HOME)
            b.connect("clicked", lambda *_: self.use_default_folders())
            row.pack_start(b, False, False, 0)
            b = Gtk.Button(label="Open")
            b.set_tooltip_text("Open " + sdcore.PROFILE_HOME + " in the file manager")
            b.connect("clicked", lambda *_: self.open_library())
            row.pack_start(b, False, False, 0)
            box.pack_start(row, False, False, 0)

            # --- tab: options, settings, printouts ----------------------------
            box = page("Options")
            box.pack_start(self.heading("How the card is written"), False, False, 0)
            opts = Gtk.FlowBox(selection_mode=Gtk.SelectionMode.NONE,
                               max_children_per_line=2, column_spacing=20)
            self.opt_blank = Gtk.CheckButton(
                label="Add blank tapes BLANK0–BLANK9 in /TAPES/BLANK")
            self.opt_blank.set_tooltip_text(
                "Ten empty tapes in a folder of their own, so they cost the menu one "
                "entry instead of ten. Mount one and CSAVE records into it. A blank "
                "tape already on the card is never overwritten, and one the CoCo "
                "recorded into is moved to /TAPES/SAVES by the next sync. (For a "
                "blank disk, use NEW BLANK DISK in the CoCo's DISKS menu.)")
            self.opt_folders = Gtk.CheckButton(
                label="Keep my subfolders as folders on the card")
            self.opt_folders.set_tooltip_text(
                "disks/Games/zork.dsk goes to /DISKS/GAMES/ZORK.DSK, and the CoCo "
                "menu opens the folder. Two levels deep, and not for ROMs, which is "
                "all the FPGA lists. "
                "Off: every file goes straight into /CARTS, /DISKS, /TAPES and the ROM folder, "
                "which is what builds before 260919.01a need.")
            self.opt_replace = Gtk.CheckButton(label="Replace card files that differ")
            self.opt_tidy = Gtk.CheckButton(
                label="Tidy every folder: 8.3 names, merge CART (keeps every file)")
            self.opt_tidy.set_tooltip_text(
                "The menus always come out A–Z, folders first then files: every "
                "transfer rewrites in order any category it changes or finds out of "
                "order. Tidy does that to every category whether or not it changes, "
                "renames long file names to what the CoCo menu can show, and merges "
                "CART into CARTS. Only exact duplicates are dropped.")
            self.opt_prune = Gtk.CheckButton(
                label="Remove card files that are not in my folders")
            self.opt_prune.set_tooltip_text(
                "Deletes files on the card that are not in the folders above. The "
                "sync before every transfer brings back what the machine made, so "
                "this only removes what you deleted here, and files that never came "
                "from here. Disks the CoCo made (NEWnn.DSK) and tapes it records "
                "into (CSAVE, BLANK0-9) are always kept.")
            for w_ in (self.opt_folders, self.opt_blank,
                       self.opt_replace, self.opt_tidy, self.opt_prune):
                w_.connect("toggled", lambda *_: self.rescan())
                opts.add(w_)
            box.pack_start(opts, False, False, 0)
            self.settings_heading = self.heading("The machines' settings")
            box.pack_start(self.settings_heading, False, False, 0)
            sbox = Gtk.FlowBox(selection_mode=Gtk.SelectionMode.NONE,
                               max_children_per_line=1)
            self.cfgbox = Gtk.Box(spacing=6)
            self.opt_cfg = Gtk.CheckButton(label="Write COCO2.CFG")
            self.opt_cfg.connect("toggled", lambda *_: self.rescan())
            self.cfgbox.pack_start(self.opt_cfg, False, False, 0)
            b = Gtk.Button(label="Settings…")
            b.connect("clicked", lambda *_: self.edit_settings("coco2"))
            self.cfgbox.pack_start(b, False, False, 0)
            self.read_cfg_btn = Gtk.Button(label="Read from card")
            self.read_cfg_btn.connect("clicked", lambda *_: self.read_card_cfg("coco2"))
            self.cfgbox.pack_start(self.read_cfg_btn, False, False, 0)
            self.cfg_label = Gtk.Label(xalign=0)
            self.cfgbox.pack_start(self.cfg_label, False, False, 6)
            sbox.add(self.cfgbox)
            # ... and the CoCo 3's, on the CoCo screen
            self.cfgbox3 = Gtk.Box(spacing=6)
            self.opt_cfg3 = Gtk.CheckButton(label="Write COCO3.CFG")
            self.opt_cfg3.connect("toggled", lambda *_: (self.save_conf(), self.rescan()))
            self.cfgbox3.pack_start(self.opt_cfg3, False, False, 0)
            b = Gtk.Button(label="Settings…")
            b.connect("clicked", lambda *_: self.edit_settings("coco3"))
            self.cfgbox3.pack_start(b, False, False, 0)
            self.read_cfg_btn3 = Gtk.Button(label="Read from card")
            self.read_cfg_btn3.set_tooltip_text("Load the settings already in the card's COCO3.CFG")
            self.read_cfg_btn3.connect("clicked", lambda *_: self.read_card_cfg("coco3"))
            self.cfgbox3.pack_start(self.read_cfg_btn3, False, False, 0)
            self.cfg_label3 = Gtk.Label(xalign=0)
            self.cfgbox3.pack_start(self.cfg_label3, False, False, 6)
            sbox.add(self.cfgbox3)
            box.pack_start(sbox, False, False, 0)

            # What each CoCo printed: its own folder on the card (the CoCo 2's
            # /PRINTS, the CoCo 3's /PRINTS3) to its own folder here, each kept
            # in that machine's profile.  One card holds both, so both rows
            # show, and a sync saves both machines' printouts.
            self.prow = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
            self.prow.pack_start(self.heading("Printouts"), False, False, 0)
            self.opt_prints, self.prints_btn, self.prints_now_btn = {}, {}, {}
            for k in ("coco2", "coco3"):
                name, folder = sdcore.PLATFORMS[k].name, sdcore.PRINT_DIRS[k][0]
                prow = Gtk.Box(spacing=6)
                cb = Gtk.CheckButton(label=f"Save the {name}'s printouts, as text and PDF, to")
                cb.set_tooltip_text(
                    f"Everything the {name} prints (LLIST, PRINT #-2) is filed on the card "
                    f"in /{folder}, one PRINTnn.TXT a print job, apart from the other "
                    f"CoCo's. Each sync copies the {name}'s new ones into this folder, "
                    "with a PDF of each on green-bar paper. The card's copies are left "
                    "where they are.")
                prow.pack_start(cb, False, False, 0)
                btn = Gtk.FileChooserButton(title=f"Folder for the {name}'s printouts",
                                            action=Gtk.FileChooserAction.SELECT_FOLDER)
                btn.set_hexpand(True)
                prow.pack_start(btn, True, True, 0)
                now = Gtk.Button(label="Save now")
                now.set_tooltip_text(f"Copy the {name}'s new printouts from the card's "
                                     f"/{folder} here now, without a transfer")
                now.connect("clicked", lambda _b, k=k: self.save_prints_now(k))
                prow.pack_start(now, False, False, 0)
                self.prow.pack_start(prow, False, False, 0)
                self.opt_prints[k], self.prints_btn[k], self.prints_now_btn[k] = cb, btn, now
            box.pack_start(self.prow, False, False, 0)

            # --- tab: sync ------------------------------------------------------
            box = page("Sync", "What the machine saved on the card, back into its profile")
            row = Gtk.Box(spacing=8)
            self.sync_btn = Gtk.Button(label="Sync now")
            self.sync_btn.set_tooltip_text(
                "Copy the disks this machine changed back into its profile (yours "
                "kept as NAME~), and the tapes it recorded and its settings. "
                "Every transfer does this first.")
            self.sync_btn.connect("clicked", lambda *_: self.sync_now())
            row.pack_start(self.sync_btn, False, False, 0)
            self.opt_syncall = Gtk.CheckButton(label="all disks that differ")
            self.opt_syncall.set_tooltip_text(
                "Sync copies back every disk on the card that is not the same as "
                "yours, not only those the machine changed: also ones changed or "
                "deleted here since (yours kept as NAME~). Only for the Sync button; "
                "a transfer's own sync never does this.")
            self.opt_syncall.set_active(self.conf.get("sync_all", False))
            self.opt_syncall.connect("toggled", lambda *_: self.save_conf())
            row.pack_start(self.opt_syncall, False, False, 0)
            box.pack_start(row, False, False, 0)
            self.opt_merge = Gtk.CheckButton(
                label="Merge a disk changed on both sides, file by file")
            self.opt_merge.set_tooltip_text(
                "When a disk changed on the card AND here (a newer game here, its "
                "high scores saved on the card), keep the disk here and put into it "
                "the files the machine saved: its data files, new files, and the "
                "files it deleted. A program changed on both sides stays yours. "
                "Disk BASIC disks only; yours before is kept as NAME~, and the card's "
                "as NAME.card~ if any of it is left out. Off: the card's whole disk "
                "comes back.")
            self.opt_merge.connect("toggled", lambda *_: self.save_conf())
            box.pack_start(self.opt_merge, False, False, 0)
            note = Gtk.Label(xalign=0, wrap=True)
            note.set_markup(
                "<small>Every transfer syncs first, so nothing the machine saved is "
                "lost. Here is what the last sync did.</small>")
            box.pack_start(note, False, False, 0)
            # card file, what happened, where here, colour
            self.sync_store = Gtk.ListStore(str, str, str, str)
            stv = Gtk.TreeView(model=self.sync_store)
            for i, (title, width) in enumerate([("On the card", 200), ("What happened", 320),
                                                ("Here", 240)]):
                cell = Gtk.CellRendererText()
                cell.set_property("ellipsize", Pango.EllipsizeMode.END)
                c = Gtk.TreeViewColumn(title, cell, text=i, foreground=3)
                c.set_resizable(True)
                c.set_min_width(width // 2)
                c.set_fixed_width(width)
                c.set_expand(i == 1)
                stv.append_column(c)
            stv.set_tooltip_column(1)
            ssw = Gtk.ScrolledWindow()
            ssw.set_vexpand(True)
            ssw.set_min_content_height(140)
            ssw.add(stv)
            box.pack_start(ssw, True, True, 0)

            # --- tab: a TNFS server, the FujiNet's disks ---------------------------
            import tnfs_page
            self.tnfs_page = tnfs_page.TNFSPage(self)
            tp = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, margin=10)
            tp.pack_start(self.tnfs_page, True, True, 0)
            self.tabs.append_page(tp, self.tab_label(
                "TNFS", "The disks a FujiNet sees on a TNFS server: send yours there, "
                "make its folders, sync both ways"))

            # --- tab: the servers on this computer: TNFS, CoCoAI -----------------
            import servers_page
            self.servers_page = servers_page.ServersPage(self)
            page("Servers", "The TNFS server FujiNet reads disks from, and the CoCoAI "
                 "server AICHAT talks to: see them and start or stop them").pack_start(
                self.servers_page, False, False, 0)

            # --- tabs: the emulator, capturing from a real CoCo -----------------
            import ui_pages
            self.emu_page = ui_pages.EmulatorPage(self)
            page("Emulator", "The CoCo 2 or CoCo 3 in a window, on a simulated SD "
                 "card made from your folders").pack_start(self.emu_page, True, True, 0)
            self.capture_page = ui_pages.CapturePage(self)
            cap = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, margin=10)
            cap.pack_start(self.capture_page, True, True, 0)
            self.tabs.append_page(cap, self.tab_label(
                "Capture", "Cartridges and tapes from a real CoCo, through a USB sound adapter"))

            # --- tab: the board and the card itself -----------------------------
            box = page("Board", "Flash the board and its keyboard Pico; format a card")
            box.pack_start(self.heading("The board"), False, False, 0)
            row = Gtk.Box(spacing=6)
            self.flash_btn = Gtk.Button(label="Flash Nano…")
            self.flash_btn.set_tooltip_text(
                "Program firmware onto the Tang Nano 20K over USB: the latest release "
                "from GitHub, or a firmware zip on this computer")
            self.flash_btn.connect("clicked", lambda *_: self.flash_fpga())
            row.pack_start(self.flash_btn, False, False, 0)
            self.pico_btn = Gtk.Button(label="Flash keyboard Pico…")
            self.pico_btn.set_tooltip_text(
                "Copy the keyboard firmware onto the Pico, plugged into this "
                "computer with its BOOTSEL button held. It is the same for every "
                "machine, so it is only needed when the firmware itself is updated "
                "(or once, on a Pico that still has an older per-machine one).")
            self.pico_btn.connect("clicked", lambda *_: self.flash_pico())
            row.pack_start(self.pico_btn, False, False, 0)
            box.pack_start(row, False, False, 0)
            self.fw_label = Gtk.Label(xalign=0)
            self.fw_label.set_line_wrap(True)
            box.pack_start(self.fw_label, False, False, 0)
            box.pack_start(self.heading("The card"), False, False, 0)
            row = Gtk.Box(spacing=6)
            self.format_btn = Gtk.Button(label="Format FAT32…")
            self.format_btn.set_tooltip_text(
                "Erase the card and make it FAT32, the only filesystem the FPGA reads")
            self.format_btn.connect("clicked", lambda *_: self.format_card())
            row.pack_start(self.format_btn, False, False, 0)
            box.pack_start(row, False, False, 0)

            # --- tab: help -------------------------------------------------------
            self.help_page = ui_pages.HelpPage(self)
            self.help_tab = self.tabs.append_page(self.help_page, self.tab_label(
                "Help", "This program's help, and the whole Operator's Manual"))
            self.pages = (self.emu_page, self.capture_page, self.help_page, self.tnfs_page,
                          self.servers_page)

            # --- the log, under the tabs ----------------------------------------
            logbox = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
            logbox.pack_start(self.heading("Log"), False, False, 0)
            self.log_view = Gtk.TextView(editable=False, monospace=True,
                                         wrap_mode=Gtk.WrapMode.WORD_CHAR)
            lsw = Gtk.ScrolledWindow()
            lsw.set_min_content_height(40)
            lsw.add(self.log_view)
            logbox.pack_start(lsw, True, True, 0)
            self.paned.pack2(logbox, False, True)

            bottom = Gtk.Box(spacing=8)
            self.progress = Gtk.ProgressBar(show_text=True)
            self.progress.set_text("")
            bottom.pack_start(self.progress, True, True, 0)
            self.go_btn = Gtk.Button(label="Transfer to card")
            self.go_btn.get_style_context().add_class("suggested-action")
            self.go_btn.connect("clicked", lambda *_: self.transfer())
            bottom.pack_end(self.go_btn, False, False, 0)
            outer.pack_start(bottom, False, False, 0)

            self.connect("delete-event", self.on_close)
            self.loading = True
            self.load_profile_widgets()
            self.loading = False
            self.show_all()
            self.capture_page.save_as_changed()     # its disk row only for a disk
            if win.get("tab") is not None and 0 <= int(win["tab"]) < self.tabs.get_n_pages():
                self.tabs.set_current_page(int(win["tab"]))
            if win.get("kind_tab") is not None and 0 <= int(win["kind_tab"]) < self.kind_tabs.get_n_pages():
                self.kind_tabs.set_current_page(int(win["kind_tab"]))
            GLib.idle_add(self.place_divider, win.get("log"))
            self.refresh_cards()
            self.seen_cards = self.card_paths()
            GLib.timeout_add_seconds(2, self.watch_cards)

        def card_paths(self):
            return sorted(c.path for c in sdcore.list_cards() if isinstance(c, sdcore.Card))

        def watch_cards(self):
            """A card put in or taken out shows up without pressing refresh."""
            if not self.busy:
                now = self.card_paths()
                if now != self.seen_cards:
                    added = [p for p in now if p not in self.seen_cards]
                    self.seen_cards = now
                    self.refresh_cards(select=added[0] if added else None)
            return True

        # --- helpers -------------------------------------------------------
        # The On the card tab's own tabs: the kinds of file each one shows
        GROUPS = [("disk", "Disks"), ("tape", "Tapes"), ("rom", "ROMs"),
                  ("cart", "Carts"), ("fuji", "FujiNet"), ("all", "All")]
        GROUP_OF = {"disk": "disk", "tape": "tape", "cart": "cart",
                    "rom": "rom", "fuji": "fuji"}

        def file_list(self, model):
            """A list of the files going on the card, showing `model`."""
            tv = Gtk.TreeView(model=model)
            tv.set_search_column(2)
            tog = Gtk.CellRendererToggle()
            tog.connect("toggled", self.on_toggle, model)
            col = Gtk.TreeViewColumn("", tog, active=0, activatable=9, sensitive=9)
            tv.append_column(col)
            for i, (title, width) in enumerate(
                    [("Folder", 120), ("Card name", 110), ("Size", 70),
                     ("From", 190), ("Action", 110), ("Note", 260)], start=1):
                cell = Gtk.CellRendererText()
                if title == "Size":
                    cell.set_property("xalign", 1.0)
                if title in ("From", "Note"):
                    cell.set_property("ellipsize", Pango.EllipsizeMode.END)
                c = Gtk.TreeViewColumn(title, cell, text=i, foreground=7)
                c.set_resizable(True)
                c.set_min_width(width)
                c.set_expand(title == "Note")
                tv.append_column(c)
            sw = Gtk.ScrolledWindow()
            sw.set_vexpand(True)
            sw.set_min_content_height(120)
            sw.add(tv)
            return sw

        def place_divider(self, log_height=None):
            """The log gets the height it had last time (else 140 px)."""
            total = self.paned.get_allocated_height()
            if total > 200:
                self.paned.set_position(max(120, total - int(log_height or 140)))
            return False

        def reveal_log(self):
            """Something worth reading is going into the log: make sure it can
            be seen, if it was dragged shut."""
            total = self.paned.get_allocated_height()
            if total - self.paned.get_position() < 80:
                self.paned.set_position(max(120, total - 180))

        def window_state(self):
            w, h = self.get_size()
            return {"w": w, "h": h, "tab": self.tabs.get_current_page(),
                    "kind_tab": self.kind_tabs.get_current_page(),
                    "log": max(40, self.paned.get_allocated_height() - self.paned.get_position())}

        TAB_ICONS = {"On the card": "media-flash-symbolic", "Folders": "folder-symbolic",
                     "Options": "preferences-system-symbolic",
                     "Sync": "emblem-synchronizing-symbolic",
                     "TNFS": "folder-remote-symbolic", "Servers": "network-server-symbolic",
                     "Emulator": "video-display-symbolic",
                     "Capture": "audio-input-microphone-symbolic",
                     "Board": "drive-harddisk-symbolic", "Help": "help-browser-symbolic"}

        def tab_label(self, title, tip=None):
            """A tab in the list down the left: an icon and its name."""
            box = Gtk.Box(spacing=8)
            box.pack_start(Gtk.Image.new_from_icon_name(
                self.TAB_ICONS.get(title, "folder-symbolic"), Gtk.IconSize.MENU), False, False, 0)
            box.pack_start(Gtk.Label(label=title, xalign=0), True, True, 0)
            box.set_name(title)
            if tip:
                box.set_tooltip_text(tip)
            box.show_all()
            return box

        def tab_named(self, name):
            """The number of the tab called name (any case), or -1."""
            for i in range(self.tabs.get_n_pages()):
                lab = self.tabs.get_tab_label(self.tabs.get_nth_page(i))
                if lab is not None and lab.get_name().lower() == name.lower():
                    return i
            return -1

        def show_help(self, sid):
            """The Help tab, at one of its pages."""
            self.tabs.set_current_page(self.help_tab)
            self.help_page.search.set_text("")
            self.help_page.show_section(sid)

        def reload_profile(self):
            """The folders again, after a sync that may have changed them."""
            self.loading = True
            self.load_profile_widgets()
            self.loading = False
            self.rescan()

        def heading(self, text):
            lab = Gtk.Label(xalign=0)
            lab.set_markup(f"<b>{GLib.markup_escape_text(text)}</b>")
            lab.get_style_context().add_class("nano-heading")
            return lab

        def message(self, kind, text, secondary=None, buttons=Gtk.ButtonsType.OK):
            d = Gtk.MessageDialog(transient_for=self, modal=True, message_type=kind,
                                  buttons=buttons, text=text)
            if secondary:
                d.format_secondary_text(secondary)
            r = d.run()
            d.destroy()
            return r

        def log(self, text):
            buf = self.log_view.get_buffer()
            buf.insert(buf.get_end_iter(), text + "\n")
            self.log_view.scroll_to_iter(buf.get_end_iter(), 0, False, 0, 0)

        def current_card(self):
            i = self.card_combo.get_active()
            if 0 <= i < len(self.cards):
                return self.cards[i]
            return None

        def card_path(self):
            c = self.current_card()
            if c is None:
                return ""
            return c.mountpoint if isinstance(c, sdcore.Card) else c

        def machine_name(self):
            """What the window sets up: both CoCos."""
            return "CoCo 2 and CoCo 3"

        def cocos_held(self):
            """The CoCos the card holds, in order (the CoCo screen's part)."""
            return [k for k in ("coco2", "coco3") if k in getattr(self, "card_holds", [])]

        def kinds(self):
            return sdcore.SOURCE_ORDER

        def sources(self):
            return {k: (self.src_btn[k].get_filename() or "") for k in self.kinds()}

        def enabled(self):
            return {k: self.src_check[k].get_active() for k in self.kinds()}

        def use_default_folders(self):
            """Every folder row to its folder in ~/CoCo Nano profiles."""
            try:
                sdcore.make_library()
            except OSError as e:
                self.message(Gtk.MessageType.ERROR, "Could not make the default folders", str(e))
                return
            rows = list(self.kinds()) + ["rom3"]
            self.loading = True
            for kind in rows:
                key = "coco3" if kind == "rom3" else self.key
                path = sdcore.library_folder(key, "rom" if kind == "rom3" else kind)
                if path:
                    self.src_btn[kind].set_filename(path)
                    self.src_check[kind].set_active(True)
                else:
                    # no default folder (the custom ROMs, since 2026-12-11)
                    self.src_btn[kind].unselect_all()
                    self.src_check[kind].set_active(False)
            self.loading = False
            self.save_conf()
            self.rescan()

        def fuji_ed_chosen(self):
            if not self.loading:
                self.conf["fujirom"] = {"edition": self.fuji_ed.get_active_id()}
                self.save_conf()

        def update_fujirom(self):
            """Choose FujiNet ROMs, and put them in the FUJI folder as F5's."""
            d = Gtk.FileChooserDialog(title="FujiNet ROMs to update", transient_for=self,
                                      action=Gtk.FileChooserAction.OPEN)
            d.add_buttons("Cancel", Gtk.ResponseType.CANCEL, "Update", Gtk.ResponseType.OK)
            d.set_select_multiple(True)
            filt = Gtk.FileFilter()
            filt.set_name("FujiNet ROMs (.rom, .ccc, .bin)")
            for ext in ("rom", "ccc", "bin"):
                filt.add_pattern("*." + ext)
                filt.add_pattern("*." + ext.upper())
            d.add_filter(filt)
            files = d.get_filenames() if d.run() == Gtk.ResponseType.OK else []
            d.destroy()
            if files:
                self.update_fujiroms(files)

        def update_fujiroms(self, files):
            folder = self.src_btn["fuji"].get_filename() or \
                sdcore.library_folder("coco2", "fuji")
            done, bad = [], []
            for path in files:
                try:
                    done.append(fujirom.update(path, folder, log=self.log,
                                               edition=self.fuji_ed.get_active_id()))
                except (OSError, ValueError) as e:
                    bad.append(str(e))
                    self.log(f"FAILED {e}")
            if done:
                self.src_btn["fuji"].set_filename(folder)
                self.src_check["fuji"].set_active(True)
                self.save_conf()
                self.rescan()
            names = ", ".join(sorted({os.path.basename(p) for p in done}))
            if bad:
                self.message(Gtk.MessageType.ERROR,
                             "Not every ROM could be updated." if done
                             else "The ROM was not updated.",
                             "\n\n".join(bad) + (f"\n\nReady in {folder}: {names}" if done else ""))
            else:
                self.message(Gtk.MessageType.INFO, f"{names} {'are' if ', ' in names else 'is'} ready.",
                             f"It is in {folder}, for the {self.fuji_ed.get_active_id()} "
                             "edition of the firmware. The next transfer puts it on the card, "
                             "and F5 on the CoCo Nano loads it.")

        def open_library(self):
            try:
                sdcore.make_library()
                Gio.AppInfo.launch_default_for_uri(
                    Gio.File.new_for_path(sdcore.PROFILE_HOME).get_uri(), None)
            except (OSError, GLib.Error) as e:
                self.message(Gtk.MessageType.ERROR, "Could not open the folder", str(e))

        # --- profiles ------------------------------------------------------
        def load_profile_widgets(self):
            """Put the current profile's folders, options and settings into
            the window."""
            p = self.prof
            for kind in self.kinds():
                fc = self.src_btn[kind]
                path = (p.get("sources") or {}).get(kind) or ""
                if path and os.path.isdir(path):
                    fc.set_filename(path)
                else:
                    fc.unselect_all()
                self.src_check[kind].set_active((p.get("enabled") or {}).get(kind, True))
            self.opt_replace.set_active(p.get("replace", True))
            self.opt_prune.set_active(p.get("prune", False))
            self.opt_blank.set_active(p.get("blank_tapes", True))
            self.opt_folders.set_active(p.get("folders", True))
            self.opt_tidy.set_active(p.get("tidy", False))
            self.opt_cfg.set_active(p.get("write_cfg", False))
            self.opt_merge.set_active(p.get("merge_disks", True))
            for k in ("coco2", "coco3"):    # each CoCo's printouts, from its profile
                pk = self.conf["profiles"][k]
                self.opt_prints[k].set_active(pk.get("save_prints", True))
                pdir = pk.get("prints_dir") or os.path.expanduser("~")
                try:
                    os.makedirs(pdir, exist_ok=True)
                except OSError:
                    pdir = os.path.expanduser("~")
                self.prints_btn[k].set_filename(pdir)
            self.settings = sdcore.Settings.from_dict(p.get("settings") or {})
            cfg = sdcore.PLATFORM.cfg_name
            self.opt_cfg.set_label(f"Write {cfg}")
            self.read_cfg_btn.set_tooltip_text(f"Load the settings already in the card's {cfg}")
            self.update_cfg_label()
            # the CoCo 3's ROM folder and settings, from its own profile
            c3 = self.conf["profiles"]["coco3"]
            path = (c3.get("sources") or {}).get("rom") or ""
            if path and os.path.isdir(path):
                self.src_btn["rom3"].set_filename(path)
            else:
                self.src_btn["rom3"].unselect_all()
            self.src_check["rom3"].set_active((c3.get("enabled") or {}).get("rom", True))
            self.opt_cfg3.set_active(c3.get("write_cfg", False))
            self.settings3 = sdcore.Settings.from_dict(c3.get("settings") or {})
            self.update_cfg_label("coco3")
            self.header.set_subtitle("Tang Nano 20K — " + self.machine_name())
            self.update_fw_label()

        def ask(self, text, detail, yes):
            """A question with a "Not now" and a button saying what yes does."""
            d = Gtk.MessageDialog(transient_for=self, modal=True,
                                  message_type=Gtk.MessageType.QUESTION,
                                  buttons=Gtk.ButtonsType.NONE, text=text)
            d.format_secondary_text(detail)
            d.add_buttons("Not now", Gtk.ResponseType.CANCEL, yes, Gtk.ResponseType.OK)
            d.set_default_response(Gtk.ResponseType.OK)
            r = d.run()
            d.destroy()
            return r == Gtk.ResponseType.OK

        def update_fw_label(self):
            found = []
            for k in sdcore.PROFILE_ORDER:
                pk = self.conf["profiles"][k]
                folder = (pk.get("firmware_dir") if k == self.key else "") or \
                    sdcore.firmware_folder(key=k)
                zips = sdcore.find_firmware(folder or "", k, pk.get("firmware_edition"))
                if zips:
                    found.append(f"{sdcore.PLATFORMS[k].name}: {os.path.basename(zips[0])}")
            if found:
                text = "Releases — " + "   ".join(found)
            else:
                text = (f"<span foreground='#c64600'>No {self.machine_name()} "
                        "firmware zip here — Flash Nano… gets the latest from GitHub, "
                        "or lets you pick one.</span>")
                self.fw_label.set_markup(f"<small>{text}</small>")
                return
            self.fw_label.set_markup(f"<small>{GLib.markup_escape_text(text)}</small>")

        def save_conf(self):
            # Not while a profile is going into the widgets: a box ticked on
            # the way (merge) would save the ones not filled in yet.
            if getattr(self, "loading", False):
                return
            p = self.prof
            p.update({"sources": dict(p.get("sources") or {}, **self.sources()),
                      "enabled": dict(p.get("enabled") or {}, **self.enabled()),
                      "replace": self.opt_replace.get_active(),
                      "prune": self.opt_prune.get_active()})
            p.update({
                "blank_tapes": self.opt_blank.get_active(),
                "folders": self.opt_folders.get_active(),
                "tidy": self.opt_tidy.get_active(),
                "write_cfg": self.opt_cfg.get_active(),
                "merge_disks": self.opt_merge.get_active(),
                "settings": dataclasses.asdict(self.settings)})
            # the CoCo 3's half, and the shared folders copied to it
            c3 = self.conf["profiles"]["coco3"]
            c3["sources"] = dict(c3.get("sources") or {},
                                 rom=self.src_btn["rom3"].get_filename() or "")
            c3["enabled"] = dict(c3.get("enabled") or {},
                                 rom=self.src_check["rom3"].get_active())
            c3["write_cfg"] = self.opt_cfg3.get_active()
            c3["settings"] = dataclasses.asdict(self.settings3)
            for k in ("coco2", "coco3"):    # each CoCo's printouts, into its profile
                pk = self.conf["profiles"][k]
                pk["save_prints"] = self.opt_prints[k].get_active()
                pk["prints_dir"] = self.prints_btn[k].get_filename() or pk.get("prints_dir", "")
            sdcore.mirror_coco(self.conf)
            self.conf["profile"] = self.key
            if hasattr(self, "opt_syncall"):
                self.conf["sync_all"] = self.opt_syncall.get_active()
            if self.get_realized() and not self.is_maximized():
                self.conf["window"] = self.window_state()
            try:
                sdcore.save_config(self.conf)
            except OSError:
                pass

        def set_busy(self, busy):
            self.busy = busy
            for w in (self.card_combo, self.format_btn, self.eject_btn, self.sync_btn,
                      self.flash_btn, self.pico_btn, self.opt_syncall,
                      self.opt_blank, self.opt_folders,
                      self.opt_replace, self.opt_tidy, self.opt_prune,
                      self.opt_cfg, self.read_cfg_btn, self.opt_cfg3, self.read_cfg_btn3,
                      *self.src_check.values(),
                      *self.opt_prints.values(), *self.prints_btn.values(),
                      *self.prints_now_btn.values(), self.opt_merge,
                      *self.src_btn.values()):
                w.set_sensitive(not busy)
            for pg in self.pages:
                pg.set_busy(busy)
            self.go_btn.set_label("Cancel" if busy else self.go_label())

        def go_label(self):
            return "Transfer all to card"

        # --- cards ---------------------------------------------------------
        def refresh_cards(self, select=None):
            # COCO2SD_SNAPSHOT_CARD: the card a snapshot shows, by device or
            # mount point, so the manual's picture is of a staged card
            prev = select or os.environ.get("COCO2SD_SNAPSHOT_CARD") or self.card_path()
            self.cards = sdcore.list_cards()
            extra = self.conf.get("last_folder")
            if extra and os.path.isdir(extra) and not any(
                    isinstance(c, sdcore.Card) and c.mountpoint == extra for c in self.cards):
                self.cards.append(extra)
            self.card_combo.remove_all()
            active = 0 if self.cards else -1
            for i, c in enumerate(self.cards):
                if isinstance(c, sdcore.Card):
                    self.card_combo.append_text(c.title())
                    if prev and (c.mountpoint == prev or c.path == prev):
                        active = i
                else:
                    self.card_combo.append_text(f"Folder: {c}")
                    if prev == c:
                        active = i
            if not self.cards:
                self.card_combo.append_text("No SD card found — insert one and press refresh")
                self.card_combo.set_active(0)
                self.card_changed()
            else:
                self.card_combo.set_active(active)

        def choose_card_folder(self):
            d = Gtk.FileChooserDialog(title="Card or staging folder", transient_for=self,
                                      action=Gtk.FileChooserAction.SELECT_FOLDER)
            d.add_buttons("Cancel", Gtk.ResponseType.CANCEL, "Use", Gtk.ResponseType.OK)
            if d.run() == Gtk.ResponseType.OK:
                path = d.get_filename()
                self.conf["last_folder"] = path
                d.destroy()
                self.refresh_cards(select=path)
                return
            d.destroy()

        def card_changed(self):
            self.drop.clear()
            self.keep.clear()
            c = self.current_card()
            ok = False
            if c is None:
                text = "<span foreground='#c01c28'>No card selected.</span>"
            elif isinstance(c, sdcore.Card):
                if not c.fstype:
                    text = "<span foreground='#c01c28'>This card has no filesystem. Format it as FAT32.</span>"
                elif not c.fat32:
                    text = (f"<span foreground='#c01c28'>This card is <b>{c.fsver or c.fstype}</b>. "
                            "The FPGA reads FAT32 only — format it first (this erases it).</span>")
                else:
                    if not c.mountpoint and not self.busy:
                        # Mounted as soon as it is chosen, so its settings
                        # file can say which machine it is for and the
                        # preview can compare against it.  udisks mounts a
                        # removable card for the user without a password.
                        try:
                            c.mountpoint = sdcore.mount(c)
                            self.log(f"mounted {c.path} at {c.mountpoint}")
                        except Exception as e:     # noqa: BLE001
                            self.log(f"could not mount {c.path}: {e}")
                    if c.mountpoint:
                        text = f"FAT32, mounted at {GLib.markup_escape_text(c.mountpoint)}."
                        ok = True
                    else:
                        text = ("<span foreground='#c01c28'>FAT32, but it could not be "
                                "mounted — see the log. Take it out and put it back, then "
                                "press refresh.</span>")
                self.format_btn.set_sensitive(c.removable and not self.busy)
                self.eject_btn.set_sensitive(bool(c.mountpoint) and not self.busy)
            else:
                text = ("A folder, not a detected card. Files are laid out the same way; "
                        "copy them onto a FAT32 card yourself.")
                ok = True
                self.format_btn.set_sensitive(False)
                self.eject_btn.set_sensitive(False)
            path = self.card_path()
            self.card_key, self.card_how = None, "empty"
            if ok and path and os.path.isdir(path):
                self.card_holds = sdcore.card_holds(path)
                self.card_key = self.key if self.key in self.card_holds else None
                self.card_how = "holds"
                waiting = []                # each CoCo's printouts, in its own folder
                for k in ("coco2", "coco3"):
                    with sdcore.platform(k):
                        n = len(sdcore.card_prints(path))
                        if n:
                            waiting.append(f"{n} {sdcore.PLATFORMS[k].name} printout"
                                           f"{'s' if n != 1 else ''} in /{sdcore.PRINTS_FOLDER}")
                if waiting:
                    text += "  " + " and ".join(waiting) + " on it."
            self.card_status.set_markup(text)
            self.card_ok = ok
            self.update_machine_label()
            self.sync_btn.set_sensitive((bool(self.card_key) or bool(getattr(self, "card_holds", [])))
                                        and not self.busy)
            self.go_btn.set_label("Cancel" if self.busy else self.go_label())
            self.rescan()

        def update_machine_label(self):
            name = self.machine_name()
            if not getattr(self, "card_ok", False) or not self.card_path():
                text = f"Set the card and the board up for the {name}."
            else:
                holds = getattr(self, "card_holds", [])
                if not holds:
                    text = ("The card holds nothing of any machine's yet: Transfer copies "
                            "every machine's files onto it.")
                else:
                    names = ", ".join(f"<b>{sdcore.PLATFORMS[k].name}</b>" for k in holds)
                    text = (f"The card holds: {names}. Transfer copies every machine's "
                            "files from the Folders tab.")
                self.machine_label.set_markup(text)
                return
            self.machine_label.set_markup(GLib.markup_escape_text(text))

        def ensure_mounted(self):
            c = self.current_card()
            if isinstance(c, sdcore.Card) and not c.mountpoint:
                c.mountpoint = sdcore.mount(c)
                self.log(f"mounted {c.path} at {c.mountpoint}")
            return self.card_path()

        def format_card(self):
            c = self.current_card()
            if not isinstance(c, sdcore.Card):
                return
            r = self.message(
                Gtk.MessageType.WARNING,
                f"Erase {os.path.basename(c.path)} and format it FAT32?",
                f"{c.title()}\n\nEVERYTHING on it will be lost, including tapes you "
                "recorded and disks you made on the CoCo, and every machine's files. "
                "Your password is asked for only if the system will not let you "
                "format it without.", Gtk.ButtonsType.OK_CANCEL)
            if r != Gtk.ResponseType.OK:
                return
            self.set_busy(True)
            self.progress.set_text("formatting…")

            def work():
                try:
                    mp = sdcore.format_fat32(c, label="COCONANO")
                    GLib.idle_add(self.after_format, None, mp)
                except Exception as e:     # noqa: BLE001
                    GLib.idle_add(self.after_format, str(e), "")
            threading.Thread(target=work, daemon=True).start()

        def after_format(self, err, mountpoint):
            self.set_busy(False)
            self.progress.set_text("")
            if err:
                self.message(Gtk.MessageType.ERROR, "Format failed", err)
            else:
                self.log(f"formatted FAT32, mounted at {mountpoint}")
            self.refresh_cards(select=mountpoint)

        # --- sync ----------------------------------------------------------
        def sync_now(self):
            if self.busy:
                return
            try:
                card = self.ensure_mounted()
            except Exception as e:         # noqa: BLE001
                self.message(Gtk.MessageType.ERROR, "Could not mount the card", str(e))
                return
            keys = [k for k in sdcore.PROFILE_ORDER if k in getattr(self, "card_holds", [])]
            if not card or not keys:
                self.message(Gtk.MessageType.INFO, "Nothing to sync.",
                             f"The card holds nothing of the {self.machine_name()}'s yet.")
                return
            self.save_conf()
            self.reveal_log()

            def next_one(res=None):
                if res is not None:
                    self.after_sync(res)
                if keys:
                    key = keys.pop(0)
                    self.log(f"--- sync of {card} into the {sdcore.PLATFORMS[key].name} profile")
                    self.run_sync(card, key, next_one, all_disks=self.opt_syncall.get_active())
            next_one()

        def run_sync(self, card, key, then, all_disks=False):
            """Sync in a thread, then call then(result) here; result is None
            if it failed or was cancelled (already reported)."""
            self.cancel_flag = False
            self.set_busy(True)
            prof = self.conf["profiles"][key]

            def work():
                try:
                    res = sdcore.sync_card(
                        card, key, prof, all_disks=all_disks,
                        log=lambda t: GLib.idle_add(self.log, t),
                        progress=lambda f, t: GLib.idle_add(self.set_progress, f, t),
                        cancel=lambda: self.cancel_flag)
                    GLib.idle_add(self.sync_done, res, None, then)
                except sdcore.Cancelled:
                    GLib.idle_add(self.sync_done, None, "cancelled", then)
                except Exception as e:     # noqa: BLE001
                    GLib.idle_add(self.sync_done, None, str(e), then)
            threading.Thread(target=work, daemon=True).start()

        def sync_done(self, res, error, then):
            self.set_busy(False)
            try:
                sdcore.save_config(self.conf)
            except OSError:
                pass
            if error == "cancelled":
                self.progress.set_text("sync cancelled")
                self.log("sync cancelled — nothing on the card was changed")
                self.card_changed()
                return
            if error or (res and res.problems):
                detail = error or "\n".join(res.problems[:20])
                self.progress.set_text("sync failed")
                self.log(f"SYNC FAILED: {detail}")
                self.message(Gtk.MessageType.ERROR,
                             "The sync did not finish, so nothing was written to the card.",
                             detail)
                self.card_changed()
                return
            self.log(self.sync_summary(res))
            self.show_sync_result(res)
            if res.platform == self.key:
                # a sync may have made the profile a disk or tape folder
                self.loading = True
                self.load_profile_widgets()
                self.loading = False
            then(res)

        def sync_summary(self, res):
            name = sdcore.PLATFORMS[res.platform].name
            parts = [f"{len(res.copied) - len(res.moved)} file(s) brought back"]
            if res.merged:
                parts.append(f"{len(res.merged)} disk(s) changed on both sides merged")
            if res.moved:
                parts.append(f"{len(res.moved)} recorded tape(s) moved to SAVES")
            if res.prints:
                parts.append(f"{len(res.prints)} printout(s) saved")
            whole = [c for c in res.conflicts if ": " not in c]
            if whole:
                parts.append(f"{len(whole)} changed on both sides (the card's "
                             "kept, the other as NAME~)")
            return f"synced into the {name} profile: " + ", ".join(parts)

        def show_sync_result(self, res):
            """The Sync tab's list: one row for each thing the sync did."""
            st = self.sync_store
            st.clear()
            moved = {old for old, _ in res.moved}
            for rel, dest in res.copied:
                st.append([rel, "recorded tape, moved to SAVES" if rel in moved
                           else "brought back (yours before kept as NAME~)"
                           if os.path.exists(dest + "~") else "brought back", dest, None])
            for rel, dest, what in res.merged:
                st.append([rel, "merged: " + "; ".join(what), dest, "#1a5fb4"])
            for c in res.conflicts:
                if ": " not in c:
                    st.append([c, "changed on both sides: the card's kept, yours as NAME~",
                               "", "#c64600"])
            for rel, why in res.kept:
                if why not in ("a blank tape", "made from the files here"):
                    st.append([rel, why, "", "#77767b"])
            for p in res.prints:
                st.append([os.path.basename(str(p)), "printout saved", str(p), None])
            for p in res.problems:
                st.append(["", p, "", "#c01c28"])
            if not len(st):
                st.append(["", "nothing to bring back: this computer had it all", "", "#77767b"])

        def after_sync(self, res):
            self.card_changed()
            self.progress.set_text("synced")
            name = sdcore.PLATFORMS[res.platform].name
            lines = [f"{rel}  →  {dest}" for rel, dest in res.copied[:15]]
            if len(res.copied) > 15:
                lines.append(f"... and {len(res.copied) - 15} more")
            for rel, dest, what in res.merged[:10]:
                lines.append(f"{rel}  merged into  {dest}:")
                lines += [f"    {w}" for w in what[:6]]
            self.message(Gtk.MessageType.INFO, self.sync_summary(res).capitalize() + ".",
                         ("\n".join(lines) + "\n\n" if lines else
                          f"The {name} profile already had everything on the card.\n\n")
                         + "Nothing was deleted from the card.")

        # --- the board -----------------------------------------------------
        def flash_fpga(self):
            """Put a firmware zip on the board: by default the latest release
            from the project's GitHub, or a zip on this computer.

            The card and the board are two halves of setting the machine up,
            so this saves a trip to a terminal.  The zip is the build's one
            portable form (the project's `make` writes it into release/, and
            each GitHub release carries one for every machine), and its own
            flash.sh does the programming."""
            if self.busy:
                return
            got = self.ask_flash_source()
            if got is None:
                return
            if got[0] == "file":
                path = self.choose_zip()
                if path:
                    self.prof["firmware_dir"] = os.path.dirname(path)
                    self.save_conf()
                    self.update_fw_label()
                    self.flash_zip(path)
                return
            _, key, edition, label = got
            self.reveal_log()
            self.log(f"--- the latest {label} firmware from GitHub ({github_fw.REPO})")
            self.set_busy(True)
            self.progress.set_fraction(0)
            self.progress.set_text("looking up the latest release…")

            def work():
                try:
                    rel = github_fw.latest()
                    GLib.idle_add(self.log, f"latest release: {rel.tag} — {rel.name}")
                    asset = github_fw.pick(rel, key, edition)
                    if asset is None:
                        raise github_fw.GitHubError(
                            f"release {rel.tag} has no {label} firmware zip")
                    GLib.idle_add(self.set_progress, 0.0, f"downloading {asset.name}…")
                    path = github_fw.download(
                        asset, rel, progress=lambda f: GLib.idle_add(
                            self.set_progress, f, f"downloading {asset.name}…"))
                    GLib.idle_add(self.downloaded, path, None)
                except github_fw.GitHubError as e:
                    GLib.idle_add(self.downloaded, None, str(e))
                except Exception as e:     # noqa: BLE001
                    GLib.idle_add(self.downloaded, None, f"{type(e).__name__}: {e}")
            threading.Thread(target=work, daemon=True).start()

        def downloaded(self, path, error):
            self.set_busy(False)
            if error:
                self.progress.set_text("download failed")
                self.log(f"GITHUB: {error}")
                self.message(Gtk.MessageType.ERROR, "The latest firmware could not be fetched.",
                             error + "\n\nFlash Nano… can still program a zip on this "
                             "computer: choose \"A firmware zip on this computer\".")
                return
            self.progress.set_text("downloaded")
            self.log(f"downloaded {path}")
            self.flash_zip(path)

        def ask_flash_source(self):
            """Where the firmware comes from -> ("github", key, edition, label),
            ("file",) or None.  The latest GitHub release is the default."""
            last = self.conf.get("flash") or {}
            d = Gtk.Dialog(title="Flash Nano", transient_for=self, modal=True)
            d.add_buttons("_Cancel", Gtk.ResponseType.CANCEL, "_Next", Gtk.ResponseType.OK)
            d.set_default_response(Gtk.ResponseType.OK)
            box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8, margin=14)
            d.get_content_area().add(box)
            box.pack_start(self.heading("Which firmware goes on the board?"), False, False, 0)
            gh = Gtk.RadioButton.new_with_label(None, "The latest release from GitHub")
            row = Gtk.Box(spacing=8, margin_start=26)
            row.pack_start(Gtk.Label(label="for the"), False, False, 0)
            combo = Gtk.ComboBoxText()
            for i, (k, ed, label) in enumerate(github_fw.CHOICES):
                combo.append(str(i), label)
            want = last.get("choice")
            if want is None:                 # the edition flashed last, else the CoCo 2
                ed2 = self.conf["profiles"]["coco2"].get("firmware_edition") or ""
                ed3 = self.conf["profiles"]["coco3"].get("firmware_edition") or ""
                want = {"6309": 2, "fujinet": 4}.get(ed3, 3 if ed2 == "fujinet" else 0)
            combo.set_active_id(str(want))
            row.pack_start(combo, False, False, 0)
            info = Gtk.Label(xalign=0, wrap=True, margin_start=26)
            info.set_markup(f"<small>Looking up {github_fw.REPO}…</small>")
            local = Gtk.RadioButton.new_with_label_from_widget(gh, "A firmware zip on this computer…")
            note = Gtk.Label(xalign=0, wrap=True, margin_start=26)
            note.set_markup("<small>A zip you built (the project's release/ folder) or "
                            "downloaded: you choose it next.</small>")
            for w in (gh, row, info, local, note):
                box.pack_start(w, False, False, 0)
            (local if last.get("source") == "file" else gh).set_active(True)
            gh.connect("toggled", lambda b: row.set_sensitive(b.get_active()))
            row.set_sensitive(gh.get_active())
            state = {"alive": True}

            def look():                      # what the latest release is, while the dialog is up
                try:
                    rel = github_fw.latest()
                    text = (f"<small>Latest: <b>{GLib.markup_escape_text(rel.tag)}</b> — "
                            f"{GLib.markup_escape_text(rel.name)} "
                            f"({GLib.markup_escape_text(rel.published[:10])})</small>")
                except github_fw.GitHubError as e:
                    text = f"<small><span foreground='#c64600'>{GLib.markup_escape_text(str(e))}</span></small>"
                GLib.idle_add(lambda: state["alive"] and info.set_markup(text) and False)
            threading.Thread(target=look, daemon=True).start()
            d.show_all()
            r = d.run()
            choice = int(combo.get_active_id() or 0)
            use_gh = gh.get_active()
            state["alive"] = False
            d.destroy()
            if r != Gtk.ResponseType.OK:
                return None
            self.conf["flash"] = {"source": "github" if use_gh else "file", "choice": choice}
            self.save_conf()
            if not use_gh:
                return ("file",)
            return ("github",) + tuple(github_fw.CHOICES[choice])

        def choose_zip(self):
            """A firmware zip on this computer, or None."""
            d = Gtk.FileChooserDialog(title="Choose the firmware zip to flash",
                                      transient_for=self,
                                      action=Gtk.FileChooserAction.OPEN)
            d.add_buttons("_Cancel", Gtk.ResponseType.CANCEL,
                          "_Open", Gtk.ResponseType.OK)
            f = Gtk.FileFilter()
            f.set_name("Firmware zip (*.zip)")
            f.add_pattern("*.zip")
            f.add_pattern("*.ZIP")
            d.add_filter(f)
            # the folder the last one came from, else the project's release/
            for folder in (self.prof.get("firmware_dir"),
                           sdcore.firmware_folder(key=self.key),
                           github_fw.FIRMWARE_DIR,
                           os.path.expanduser("~/Downloads")):
                if folder and os.path.isdir(folder):
                    newest = sdcore.find_firmware(folder, self.key,
                                                  self.prof.get("firmware_edition"))
                    if newest:
                        d.set_filename(newest[0])
                    else:
                        d.set_current_folder(folder)
                    break
            r = d.run()
            path = d.get_filename()
            d.destroy()
            return path if r == Gtk.ResponseType.OK and path else None

        def flash_zip(self, path):
            """Check a firmware zip, ask, and program it onto the board."""
            try:
                fw = sdcore.read_firmware(path)
            except ValueError as e:
                self.message(Gtk.MessageType.ERROR, "That zip cannot be flashed.",
                             str(e))
                return
            name = self.machine_name()
            mine = sdcore.PROFILE_ORDER
            if fw.platform and fw.platform not in mine:
                self.message(Gtk.MessageType.ERROR,
                             f"That is {sdcore.PLATFORMS[fw.platform].name} firmware.",
                             f"This tab is the {name}'s. Pick a {name} release, "
                             "or click the other machine's tab first.")
                return
            if fw.platform:
                name = sdcore.PLATFORMS[fw.platform].name
            try:
                when = datetime.datetime.fromisoformat(fw.built).strftime("%-d %b %Y %H:%M")
            except ValueError:
                when = "?"
            self.conf["profiles"][fw.platform or self.key]["firmware_edition"] = fw.edition
            self.save_conf()
            if fw.edition:
                name = fw.label()
            detail = (f"{name} firmware {fw.version}, built {when}, "
                      f"{fw.size / 1024 / 1024:.1f} MB, from\n"
                      f"{os.path.basename(fw.path)}.\n\n"
                      "It goes to the board's SPI flash, so it survives a power "
                      "cycle and replaces what is on there now. The board must "
                      "be plugged in over USB.")
            d = Gtk.MessageDialog(transient_for=self, modal=True,
                                  message_type=Gtk.MessageType.QUESTION,
                                  buttons=Gtk.ButtonsType.OK_CANCEL,
                                  text=f"Program the {name} firmware {fw.version} "
                                       "onto the board?")
            d.format_secondary_text(detail)
            r = d.run()
            d.destroy()
            if r != Gtk.ResponseType.OK:
                return
            self.reveal_log()
            self.log(f"--- flashing {fw.path}")
            self.cancel_flag = False
            self.set_busy(True)
            self.set_progress(0.0, "programming the board")

            def work():
                try:
                    rc = sdcore.flash_firmware(
                        path, "flash",
                        log=lambda t: GLib.idle_add(self.log, t))
                    GLib.idle_add(self.after_flash, rc, None, fw)
                except Exception as e:         # noqa: BLE001
                    GLib.idle_add(self.after_flash, 1, str(e), fw)
            threading.Thread(target=work, daemon=True).start()

        def after_flash(self, rc, error, fw=None):
            self.set_busy(False)
            if error:
                self.progress.set_text("flashing failed")
                self.log(f"FLASH FAILED: {error}")
                self.message(Gtk.MessageType.ERROR, "Could not flash the board",
                             error)
                return
            if rc != 0:
                self.progress.set_text("flashing failed")
                self.message(
                    Gtk.MessageType.ERROR, "The board was not programmed.",
                    "The log above has the programmer's own message. The usual "
                    "causes are the board not being plugged in, no programmer "
                    "installed (sudo apt install openfpgaloader), or the ftdi_sio "
                    "kernel driver holding the JTAG interface — unplug the board "
                    "and plug it back in, then try again.")
                return
            self.progress.set_text("board programmed")
            self.message(Gtk.MessageType.INFO, "The board is programmed.",
                         "Power-cycle it to start on the new build. The keyboard's "
                         "Pico needs nothing: one firmware serves every machine.")

        def flash_pico(self, pico=None):
            """Copy the profile's keyboard firmware onto a Pico in BOOTSEL,
            waiting up to two minutes for one to be plugged in."""
            if self.busy:
                return
            if pico is None:
                fw = None
                zips = sdcore.find_firmware(self.prof.get("firmware_dir") or
                                            sdcore.firmware_folder(key=self.key) or "",
                                            self.key)
                if zips:
                    try:
                        fw = sdcore.read_firmware(zips[0])
                    except ValueError:
                        fw = None
                pico = sdcore.pico_firmware(self.key, fw)
            if pico is None:
                self.message(Gtk.MessageType.ERROR,
                             "No keyboard firmware (coco_kbd.uf2) found.",
                             "It comes in the CoCo 2's firmware zip, or from "
                             "building tools/pico in the CoCo 2 project.")
                return
            name, data = pico
            d = Gtk.MessageDialog(
                transient_for=self, modal=True, message_type=Gtk.MessageType.INFO,
                buttons=Gtk.ButtonsType.CANCEL,
                text=f"Plug the Pico in with BOOTSEL held ({name})")
            d.format_secondary_text(
                "Take the keyboard's adapter off the Pico's USB socket. Hold the "
                "Pico's white BOOTSEL button while you plug it into this computer "
                "with a USB cable, then let go (in the tall case, press it through "
                "the small hole in the top with a paper clip). It shows up as a drive named "
                "RPI-RP2, and the firmware is copied as soon as it does.")
            state = {"left": 240, "done": None}

            def poll():
                drives = sdcore.pico_drives()
                if drives:
                    try:
                        sdcore.install_uf2(data, drives[0])
                        state["done"] = ("ok", drives[0])
                    except (OSError, ValueError) as e:
                        state["done"] = ("error", str(e))
                    d.response(Gtk.ResponseType.OK)
                    return False
                state["left"] -= 1
                if state["left"] <= 0:
                    state["done"] = ("timeout", "")
                    d.response(Gtk.ResponseType.CANCEL)
                    return False
                return True
            tid = GLib.timeout_add(500, poll)
            d.run()
            d.destroy()
            if state["done"] is None:
                GLib.source_remove(tid)
                return
            what, info = state["done"]
            if what == "ok":
                self.log(f"copied {name} onto the Pico at {info}")
                self.message(Gtk.MessageType.INFO, "The keyboard's Pico is updated.",
                             "It restarts on its new firmware by itself. Plug it "
                             "back into the board, with the keyboard.")
            elif what == "timeout":
                self.message(Gtk.MessageType.WARNING, "No Pico showed up in two minutes.",
                             "Try again: BOOTSEL must be held while the cable goes in.")
            else:
                self.message(Gtk.MessageType.ERROR, "The Pico was not updated.", info)

        def eject_card(self):
            c = self.current_card()
            if not isinstance(c, sdcore.Card):
                return
            try:
                sdcore.eject(c)
                self.log(f"ejected {c.path}; safe to remove")
                self.message(Gtk.MessageType.INFO, "The card can be removed.")
            except Exception as e:         # noqa: BLE001
                self.message(Gtk.MessageType.ERROR, "Could not eject", str(e))
            self.refresh_cards()

        # --- settings ------------------------------------------------------
        def update_cfg_label(self, which="coco2"):
            three = which == "coco3"
            s = self.settings3 if three else self.settings
            parts = [["ART OFF", "ART A", "ART B"][s.artifact],
                     "PAL" if s.pal else "NTSC", "MONITOR" if s.dvi else "TV"]
            (self.cfg_label3 if three else self.cfg_label).set_markup(
                f"<small>${s.word():04X}: {GLib.markup_escape_text(', '.join(parts))}</small>")

        def edit_settings(self, which="coco2"):
            """The settings dialog for one of the CoCos, by its own rules."""
            three = which == "coco3"
            with sdcore.platform(which):
                d = SettingsDialog(self, self.settings3 if three else self.settings)
                while True:
                    r = d.run()
                    if r == 1:
                        d.load(sdcore.Settings.default())
                        continue
                    if r == Gtk.ResponseType.OK:
                        if three:
                            self.settings3 = d.result()
                            self.opt_cfg3.set_active(True)
                        else:
                            self.settings = d.result()
                            self.opt_cfg.set_active(True)
                    break
                d.destroy()
            self.update_cfg_label(which)
            self.save_conf()
            self.rescan()

        def read_card_cfg(self, which="coco2"):
            card = self.card_path()
            cfg = sdcore.PLATFORMS[which].cfg_name
            p = sdcore.card_cfg_path(card, which) if card and os.path.isdir(card) else None
            if not p:
                self.message(Gtk.MessageType.INFO, f"This card has no {cfg} yet.")
                return
            got = sdcore.parse_cfg(sdcore.read(p))
            if not got:
                self.message(Gtk.MessageType.WARNING, f"{cfg} on the card is not valid.")
                return
            s, boot = got
            if which == "coco3":
                self.settings3 = s
            else:
                self.settings = s
            self.update_cfg_label(which)
            self.save_conf()
            self.log(f"read {cfg}: settings ${s.word():04X}")

        # --- preview -------------------------------------------------------
        def rescan(self):
            if self.busy or getattr(self, "loading", False):
                return
            # no edition chosen yet: the one the card's own FUJI file is for
            self.loading = True
            self.fuji_ed.set_active_id(sdcore.fuji_edition(self.conf, self.card_path()))
            self.loading = False
            old = {(it.kind, it.src, it.gen, it.sub, it.card_name): it.include
                   for it in self.items}
            self.items = sdcore.scan_sources(
                {k: v if self.enabled()[k] else "" for k, v in self.sources().items()},
                blank_tapes=self.opt_blank.get_active(),
                folders=self.opt_folders.get_active())
            for it in self.items:
                key = (it.kind, it.src, it.gen, it.sub, it.card_name)
                if key in old:
                    it.include = old[key]
            self.replan()
            self.save_conf()

        def replan(self):
            card = self.card_path() if getattr(self, "card_ok", False) else ""
            self.plan = sdcore.make_plan(
                card, self.items, tidy=self.opt_tidy.get_active(),
                prune=self.opt_prune.get_active(),
                replace=self.opt_replace.get_active(),
                write_cfg=self.opt_cfg.get_active(), settings=self.settings,
                enabled=self.enabled(), drop=self.drop, keep=self.keep,
                shared_keep=sdcore.coco_shared_names(self.conf, self.key)
                if self.opt_prune.get_active() else frozenset())
            self.plan.cfg_fallback = sdcore.profile_cfg(self.prof, self.key)
            # the CoCo screen: the CoCo 3's ROM folder and settings file too
            self.plan3 = sdcore.coco3_rom_plan(card, self.conf, self.include3)
            items3 = [it for it in self.plan3.items if it.kind == "rom"] if self.plan3 else []
            cut = {n for k, n in self.plan.hidden if k != "root"}

            def past_end(it):
                """Past the last entry the menu lists: a file at the top of a card folder, or
                anything in a folder whose own entry did not fit."""
                if it.sub:
                    return it.sub.split("/")[0].upper() + "/" in cut
                return it.card_name in cut

            self.store.clear()
            shown = sorted(range(len(self.items)), key=lambda i: (
                sdcore.kind_rank(self.items[i].kind), self.items[i].sub,
                self.items[i].gen.startswith("blank"), self.items[i].card_name))
            # the CoCo 3's rows after the CoCo 2's, numbered past them
            rows = [(idx, self.items[idx]) for idx in shown] + \
                   [(OFFSET3 + j, it) for j, it in enumerate(items3)]
            for idx, it in rows:
                colour = ""
                if it.status == "skip":
                    colour = "#c01c28"
                elif it.status in ("off", "same", "keep"):
                    colour = "#77767b"
                note = it.note
                if idx < OFFSET3 and past_end(it) and it.status not in ("skip", "off"):
                    note = f"past entry {sdcore.MAX_ENTRIES}: will not show in the menu. " + note
                    colour = "#c64600"
                if it.status == "remove":
                    colour = "#c01c28"
                if it.gen == "card":
                    origin = "(on card)"
                elif it.src:
                    origin = os.path.basename(it.src.split("|")[0])
                else:
                    origin = "(made here)"
                if it.gen == "card":
                    # Ticked means "stays on the card".  An exact duplicate
                    # that tidy drops is not offered: keeping it would only
                    # add a second menu entry with the same contents.
                    ticked = it.status != "remove"
                    can = not it.note.startswith("duplicate of")
                else:
                    ticked, can = it.include and it.ok, it.ok
                self.store.append([
                    ticked, it.where or "/", it.card_name,
                    f"{it.size / 1024:.1f} K", origin,
                    STATUS_TEXT.get(it.status, it.status), note, colour or None, idx,
                    can, self.GROUP_OF.get(it.kind, "other")])
            for group, (lab, title) in self.kind_pages.items():
                n = (len(self.store) if group == "all" else
                     sum(1 for r in self.store if r[10] == group))
                lab.set_text(f"{title} ({n})")
            n = len(self.plan.catalogue)
            colour = "#c01c28" if n > sdcore.MAX_ENTRIES else "#26a269"
            self.count_label.set_markup(
                f"menu entries <span foreground='{colour}'><b>{n}</b></span> / {sdcore.MAX_ENTRIES}")
            warn = list(self.plan.warnings)
            if self.plan3:
                warn += [f"CoCo 3: {w}" for w in self.plan3.warnings if w not in warn]
            self.warn_label.set_markup("\n".join(
                f"<span foreground='#c64600'>⚠ {GLib.markup_escape_text(w)}</span>" for w in warn))
            self.go_btn.set_sensitive(self.busy or (getattr(self, "card_ok", False)
                                                    and bool(self.card_path() or
                                                             isinstance(self.current_card(), sdcore.Card))))

        def on_toggle(self, cell, path, model):
            idx = model[path][8]
            if idx >= OFFSET3:                  # one of the CoCo 3's ROMs
                rom3 = [i for i in self.plan3.items if i.kind == "rom"] if self.plan3 else []
                j = idx - OFFSET3
                if j < len(rom3) and rom3[j].src and rom3[j].gen != "card":
                    self.include3[rom3[j].src] = not rom3[j].include
                    self.replan()
                return
            it = self.items[idx]
            if it.gen == "card":
                p = it.src
                if it.status == "remove":
                    if p in self.drop:
                        self.drop.discard(p)
                    else:
                        self.keep.add(p)          # overrule prune for this one
                else:
                    self.drop.add(p)
                    self.keep.discard(p)
            elif it.ok:
                it.include = not it.include
                # Unticking a file that is already on the card takes the card
                # copy off too -- "leave it out" means not on the card.  Not
                # for a blank tape or a disk the CoCo made, which may hold
                # something recorded; those go only by unticking the card row.
                f = getattr(it, "_card", None)
                if f is not None and not it.gen.startswith("blank") \
                        and not sdcore.protected_name(it.kind, f.upper, f.size):
                    (self.drop.add if not it.include else self.drop.discard)(f.path)
                if it.include and f is None:
                    for q in list(self.drop):
                        if sdcore.same_card_path(q, it.kind, it.sub, it.card_name):
                            self.drop.discard(q)
            self.replan()

        # --- transfer ------------------------------------------------------
        def transfer(self):
            """Sync first, then write: if the card holds this machine's part,
            its disks and tapes come back into the profile before anything on
            the card changes.  Only this machine's part is written; the other
            machines' parts of the card are left as they are."""
            if self.busy:
                self.cancel_flag = True
                self.progress.set_text("cancelling…")
                return
            try:
                card = self.ensure_mounted()
            except Exception as e:         # noqa: BLE001
                self.message(Gtk.MessageType.ERROR, "Could not mount the card", str(e))
                return
            if not card or not os.path.isdir(card):
                self.message(Gtk.MessageType.ERROR, "No card to write to.")
                return
            self.card_holds = sdcore.card_holds(card)
            self.card_key = self.key if self.key in self.card_holds else None
            self.save_conf()
            self.reveal_log()
            self.log(f"--- transfer to {card}")
            if self.card_key:
                self.log(f"sync into the {sdcore.PLATFORMS[self.card_key].name} profile first")
                self.run_sync(card, self.card_key,
                              lambda res: self.synced_for_transfer(card, res))
            else:
                self.write_card(card)

        def synced_for_transfer(self, card, res):
            self.card_changed()              # the plan again, after what the sync moved
            self.write_card(card)

        def write_card(self, card):
            self.replan()
            plan = self.plan
            if plan.hidden:
                r = self.message(Gtk.MessageType.WARNING,
                                 f"{len(plan.hidden)} entries will not show in the menu",
                                 plan.warnings[0] + "\n\nTransfer anyway?",
                                 Gtk.ButtonsType.OK_CANCEL)
                if r != Gtk.ResponseType.OK:
                    return
            plan3 = self.plan3
            gone = [it for it in plan.items if it.status == "remove"] + \
                   ([it for it in plan3.items if it.status == "remove"] if plan3 else [])
            if gone:
                listing = "\n".join(f"  {it.where}/{it.card_name}  ({it.note})"
                                     for it in gone[:25])
                if len(gone) > 25:
                    listing += f"\n  ... and {len(gone) - 25} more"
                r = self.message(Gtk.MessageType.WARNING,
                                 f"Delete {len(gone)} file(s) from the card?",
                                 listing, Gtk.ButtonsType.OK_CANCEL)
                if r != Gtk.ResponseType.OK:
                    return
            self.cancel_flag = False
            self.set_busy(True)
            key = self.key

            def log(t):
                GLib.idle_add(self.log, t)

            def progress(frac, text):
                GLib.idle_add(self.set_progress, frac, text)

            holds3 = "coco3" in sdcore.card_holds(card)
            conf, include3 = self.conf, dict(self.include3)

            def work():
                try:
                    problems = sdcore.execute(
                        card, plan, log=log, progress=progress,
                        cancel=lambda: self.cancel_flag)
                    sdcore.record_card(card, key)
                    if plan3 is not None and not self.cancel_flag:
                        # The CoCo 3's part: what it saved comes back first,
                        # then its ROM folder and settings file.  The shared
                        # folders were the CoCo 2's part, from the same folders.
                        log("--- the CoCo 3's part")
                        if holds3:
                            res = sdcore.sync_card(card, "coco3", conf["profiles"]["coco3"],
                                                   log=log)
                            problems += [f"CoCo 3 sync: {p}" for p in res.problems]
                        p3 = sdcore.coco3_rom_plan(card, conf, include3)
                        with sdcore.platform("coco3"):
                            problems += sdcore.execute(
                                card, p3, log=log, progress=progress,
                                cancel=lambda: self.cancel_flag)
                            sdcore.record_card(card, "coco3")
                    GLib.idle_add(self.after_transfer, problems, None)
                except sdcore.Cancelled:
                    try:
                        sdcore.record_card(card, key)
                    except OSError:
                        pass
                    GLib.idle_add(self.after_transfer, [], "cancelled")
                except Exception as e:     # noqa: BLE001
                    GLib.idle_add(self.after_transfer, [], str(e))
            threading.Thread(target=work, daemon=True).start()

        def save_prints_now(self, key):
            """Save now: the one CoCo's new printouts, from its own folder on
            the card (/PRINTS, /PRINTS3) to its own folder here."""
            if self.busy:
                return
            try:
                card = self.ensure_mounted()
            except Exception as e:         # noqa: BLE001
                self.message(Gtk.MessageType.ERROR, "Could not mount the card", str(e))
                return
            dest = self.prints_btn[key].get_filename()
            if not card or not os.path.isdir(card) or not dest:
                return
            self.save_conf()
            self.reveal_log()
            name = sdcore.PLATFORMS[key].name
            with sdcore.platform(key):
                folder = sdcore.PRINTS_FOLDER
                try:
                    done = sdcore.save_prints(card, dest, log=self.log)
                except Exception as e:     # noqa: BLE001
                    self.message(Gtk.MessageType.ERROR, f"Could not save the {name}'s printouts", str(e))
                    return
                n = len(sdcore.card_prints(card))
            if done:
                self.message(Gtk.MessageType.INFO,
                             f"{len(done)} {name} printout{'s' if len(done) != 1 else ''} saved",
                             f"From the card's /{folder} into {dest}, each as .TXT and .pdf.")
            else:
                self.message(Gtk.MessageType.INFO, f"No new {name} printouts",
                             f"Every {name} printout on the card is already saved." if n else
                             f"There are none on the card. The {name} files each print job "
                             f"in /{folder}, which a transfer makes.")

        def set_progress(self, frac, text):
            self.progress.set_fraction(frac)
            self.progress.set_text(text)

        def after_transfer(self, problems, error):
            self.set_busy(False)
            self.card_changed()
            if error == "cancelled":
                self.progress.set_text("cancelled")
                self.log("cancelled — the card holds what was copied so far")
                return
            if error:
                self.progress.set_text("failed")
                self.log(f"FAILED: {error}")
                self.message(Gtk.MessageType.ERROR, "Transfer failed", error)
                return
            self.progress.set_fraction(1.0)
            self.progress.set_text("done" if not problems else "done, with problems")
            self.log("--- done" + ("" if not problems else f", {len(problems)} problem(s)"))
            msg = "The card is ready." if not problems else "Finished, with problems:"
            detail = "\n".join(problems) if problems else "Press Eject before removing it."
            if not problems:
                name = self.machine_name()
                msg = "The card is ready for every machine."
                card = self.card_path()
                held = sdcore.card_holds(card) if card and os.path.isdir(card) else []
                names = [sdcore.PLATFORMS[k].name for k in held]
                detail = ((f"It holds the {', the '.join(names)}. " if names else "")
                          + "The board runs whichever machine's firmware is on it: "
                          "Flash Nano… on the Board tab changes it. "
                          "Press Eject before removing the card.")
            self.message(Gtk.MessageType.INFO if not problems else Gtk.MessageType.WARNING,
                         msg, detail)

        def on_close(self, *_):
            if self.busy:
                self.message(Gtk.MessageType.WARNING, "A transfer is still running.",
                             "Wait for it to finish or cancel it first.")
                return True
            for pg in self.pages:
                pg.closing() if hasattr(pg, "closing") else None
            self.save_conf()
            return False

    class App(Gtk.Application):
        def __init__(self):
            # A snapshot run (COCO2SD_SNAPSHOT, below) must not hand itself to
            # a copy the user already has open -- that only raises their
            # window -- so it runs as an instance of its own.
            flags = (Gio.ApplicationFlags.NON_UNIQUE
                     if os.environ.get("COCO2SD_SNAPSHOT") else Gio.ApplicationFlags.FLAGS_NONE)
            super().__init__(application_id="org.coconano.CoCoNano", flags=flags)

        def do_activate(self):
            win = self.get_active_window() or Window(self)
            win.present()
            shot = os.environ.get("COCO2SD_SNAPSHOT")
            if shot:            # for testing: render the window to a PNG and quit
                off = Gtk.OffscreenWindow()

                def move():
                    tab = os.environ.get("COCO2SD_SNAPSHOT_TAB")   # which tab it shows
                    if tab:
                        win.tabs.set_current_page(int(tab) if tab.isdigit()
                                                  else win.tab_named(tab))
                    child = win.get_child()
                    win.remove(child)
                    off.add(child)
                    # COCO2SD_SNAPSHOT_SIZE=WxH, for the manual's picture
                    w, h = (int(v) for v in os.environ.get(
                        "COCO2SD_SNAPSHOT_SIZE", "980x760").split("x"))
                    off.set_size_request(w, h)
                    off.show_all()
                    win.hide()
                    return False

                def snap():
                    try:
                        off.get_pixbuf().savev(shot, "png", [], [])
                    finally:
                        self.quit()
                    return False
                GLib.timeout_add(1500, move)
                GLib.timeout_add(3500, snap)

    Gdk.set_program_class("coconano")
    GLib.set_prgname("coconano")
    # The printed case, as the window's icon too, for a desktop that takes it
    # from the window rather than from the menu entry
    try:
        Gtk.Window.set_default_icon_from_file(os.path.join(HERE, "icon.png"))
    except GLib.Error:
        pass
    return App().run([sys.argv[0]])


if __name__ == "__main__":
    if len(sys.argv) > 1 and sys.argv[1] == "--cli":
        sys.exit(cli(sys.argv[2:]))
    if len(sys.argv) > 1 and sys.argv[1] in ("-h", "--help"):
        print(__doc__)
        sys.exit(0)
    sys.exit(gui())
