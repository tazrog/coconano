"""ui_pages.py -- the window's Emulator, Capture and Help tabs.

Each page is a Gtk.Box given the main window (nano_sdcard.Window), whose
log(), message(), sources(), conf, set_busy() and rescan() it uses.  Only
imported by the window, after GTK is loaded.
"""

import datetime
import os
import threading

import gi
gi.require_version("Gtk", "3.0")
from gi.repository import Gtk, GLib, Gio, Gdk, GdkPixbuf, Pango  # noqa: E402

import capture  # noqa: E402
import cocotape  # noqa: E402
import emulator  # noqa: E402
import helpdoc  # noqa: E402
import sdcore  # noqa: E402

RED, ORANGE, GREEN, GREY, BLUE = "#c01c28", "#c64600", "#26a269", "#77767b", "#1a5fb4"


def heading(text):
    lab = Gtk.Label(xalign=0)
    lab.set_markup(f"<b>{GLib.markup_escape_text(text)}</b>")
    return lab


def note(markup):
    lab = Gtk.Label(xalign=0, wrap=True)
    lab.set_markup(f"<small>{markup}</small>")
    lab.set_max_width_chars(90)
    return lab


def open_path(win, path):
    try:
        Gio.AppInfo.launch_default_for_uri(Gio.File.new_for_path(path).get_uri(), None)
    except GLib.Error as e:
        win.message(Gtk.MessageType.ERROR, f"Could not open {path}", str(e))


def esc(s):
    return GLib.markup_escape_text(str(s))


# ==========================================================================
# Emulator
# ==========================================================================
class EmulatorPage(Gtk.Box):
    """Run the emulator on a simulated card made from the Folders tab."""

    def __init__(self, win):
        super().__init__(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        self.win = win
        self.proc = None
        self.running = None             # "coco2" / "coco3" while it runs

        self.pack_start(heading("The CoCo Nano emulator"), False, False, 0)
        self.pack_start(note(
            "The Nano's own machine, menu and keys in a window, on a <b>simulated SD "
            "card</b> made from the folders on the Folders tab — so it runs what the "
            "board would. When its window closes, what it saved (disks, recorded tapes, "
            "printouts, settings) comes back into your folders, as from a real card. "
            "F12 opens its menu; <b>Ctrl-R</b> records its screen and sound, into the "
            "folder below."), False, False, 0)

        row = Gtk.Box(spacing=6)
        self.start_btn = {}
        for key, label in (("coco2", "Start CoCo 2"), ("coco3", "Start CoCo 3")):
            b = Gtk.Button(label=label)
            b.get_style_context().add_class("suggested-action")
            b.connect("clicked", lambda _b, k=key: self.start(k))
            row.pack_start(b, False, False, 0)
            self.start_btn[key] = b
        self.stop_btn = Gtk.Button(label="Stop")
        self.stop_btn.set_tooltip_text("Close the emulator (what it saved is still synced back)")
        self.stop_btn.connect("clicked", lambda *_: self.stop())
        row.pack_start(self.stop_btn, False, False, 0)
        self.state = Gtk.Label(xalign=0)
        row.pack_start(self.state, True, True, 6)
        self.pack_start(row, False, False, 0)

        opts = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        self.opt_update = Gtk.CheckButton(label="Update the simulated card from my folders first")
        self.opt_update.set_tooltip_text(
            "Sync back what the emulator saved last time, then copy on what changed in "
            "your folders — as a transfer to a real card does. Off: start straight away "
            "on the card as it is.")
        self.opt_sync = Gtk.CheckButton(label="Bring back what it saved when it closes")
        self.opt_full = Gtk.CheckButton(label="Full screen (F7 switches)")
        econf = win.conf.get("emulator") or {}
        self.opt_update.set_active(econf.get("update", True))
        self.opt_sync.set_active(econf.get("sync", True))
        self.opt_full.set_active(econf.get("fullscreen", False))
        for w in (self.opt_update, self.opt_sync, self.opt_full):
            w.connect("toggled", lambda *_: self.save())
            opts.pack_start(w, False, False, 0)
        self.pack_start(opts, False, False, 0)

        # where Ctrl-R's screen recordings go
        row = Gtk.Box(spacing=6)
        row.pack_start(Gtk.Label(label="Save recordings (Ctrl-R) in"), False, False, 0)
        self.videos_btn = Gtk.FileChooserButton(title="Save the emulator's recordings in",
                                                action=Gtk.FileChooserAction.SELECT_FOLDER)
        self.videos_btn.set_hexpand(True)
        vdir = emulator.videos_folder(win.conf)
        try:
            os.makedirs(vdir, exist_ok=True)
        except OSError:
            vdir = os.path.expanduser("~")
        self.videos_btn.set_filename(vdir)
        self.videos_btn.connect("file-set", lambda *_: self.save())
        row.pack_start(self.videos_btn, True, True, 0)
        b = Gtk.Button(label="Open")
        b.set_tooltip_text("Show the recordings in the file manager")
        b.connect("clicked", lambda *_: self.open_videos())
        row.pack_start(b, False, False, 0)
        b = Gtk.Button(label="Default")
        b.set_tooltip_text(emulator.VIDEOS)
        b.connect("clicked", lambda *_: self.default_videos())
        row.pack_start(b, False, False, 0)
        self.pack_start(row, False, False, 0)

        # --- FujiNet: the REV 7 board's, on the emulator's serial port -------
        self.fnpc = None                # the FujiNet-PC this tab started
        self.pack_start(heading("FujiNet"), False, False, 0)
        self.pack_start(note(
            "The REV 7 board's FujiNet in the emulator: the CoCo's serial port talks "
            "DriveWire to <b>FujiNet-PC</b>, FujiNet's own firmware built for a PC — "
            "CONFIG, disks from TNFS servers, the clock and network files. Without it "
            "the printer is there instead. In the emulator pick <b>FUJIDOS2</b> "
            "(<b>FUJIDOS3</b> on the CoCo 3) in CARTS, then <b>hold F5</b> for a cold "
            "start: CONFIG comes up."), False, False, 0)
        fn = emulator.fujinet(win.conf)
        row = Gtk.Box(spacing=6)
        self.opt_fuji = Gtk.CheckButton(label="FujiNet on")
        self.opt_fuji.set_tooltip_text(
            "The FujiNet edition: PA1 and PB0 are FujiNet's serial line, and there is no "
            "virtual printer (the emulator's SETTINGS > FUJINET; this choice wins)")
        self.opt_fuji.set_active(fn["on"])
        row.pack_start(self.opt_fuji, False, False, 0)
        row.pack_start(Gtk.Label(label="   FujiNet-PC at"), False, False, 0)
        self.fuji_server = Gtk.Entry()
        self.fuji_server.set_text(fn["server"])
        self.fuji_server.set_width_chars(22)
        self.fuji_server.set_tooltip_text(
            "HOST:PORT where FujiNet-PC (or a DriveWire server) waits: localhost:65504 "
            "for one on this computer")
        row.pack_start(self.fuji_server, False, False, 0)
        self.fuji_web = Gtk.Button(label="Web page")
        self.fuji_web.set_tooltip_text("FujiNet-PC's web page, http://localhost:8000")
        self.fuji_web.connect("clicked", lambda *_: self.open_web())
        row.pack_start(self.fuji_web, False, False, 0)
        self.pack_start(row, False, False, 0)
        self.opt_fnpc = Gtk.CheckButton(
            label="Start FujiNet-PC with the emulator, and stop it when it closes")
        self.opt_fnpc.set_tooltip_text(
            "Only when FujiNet-PC is on this computer and not already running. Its "
            "output goes to " + emulator.FNPC_LOG)
        self.opt_fnpc.set_active(fn["start_pc"])
        self.pack_start(self.opt_fnpc, False, False, 0)
        for w in (self.opt_fuji, self.opt_fnpc):
            w.connect("toggled", lambda *_: (self.save(), self.refresh()))
        self.fuji_server.connect("changed", lambda *_: self.save())

        row = Gtk.Box(spacing=6)
        row.pack_start(Gtk.Label(label="FujiNet-PC folder"), False, False, 0)
        self.fnpc_btn = Gtk.FileChooserButton(title="FujiNet-PC's folder (the one with fujinet)",
                                              action=Gtk.FileChooserAction.SELECT_FOLDER)
        self.fnpc_btn.set_hexpand(True)
        d = emulator.fujinet_pc(win.conf) or fn["pc_dir"]
        if d and os.path.isdir(d):
            self.fnpc_btn.set_filename(d)
        self.fnpc_btn.connect("file-set", lambda *_: (self.save(), self.refresh()))
        row.pack_start(self.fnpc_btn, True, True, 0)
        self.fnpc_build_btn = Gtk.Button(label="Build FujiNet-PC")
        self.fnpc_build_btn.set_tooltip_text(
            "Run coco2/emu/build_fujinet.sh: fetch FujiNet's source and build FujiNet-PC "
            "for the CoCo (git, a C++ compiler and python3; a few minutes the first time)")
        self.fnpc_build_btn.connect("clicked", lambda *_: self.build_fnpc())
        row.pack_start(self.fnpc_build_btn, False, False, 0)
        self.pack_start(row, False, False, 0)
        self.fnpc_label = Gtk.Label(xalign=0, wrap=True)
        self.pack_start(self.fnpc_label, False, False, 0)

        row = Gtk.Box(spacing=6)
        self.fujidos_btn = Gtk.Button(label="Get FujiDOS")
        self.fujidos_btn.set_tooltip_text(
            "Download FujiDOS's serial-port ROMs for the CoCo 2 and the CoCo 3 from "
            "github.com/" + emulator.FUJIDOS_REPO + " into the CARTS folder (Folders "
            "tab), as FUJIDOS2.CCC and FUJIDOS3.CCC. They go on the simulated card, "
            "and on a real card at its next transfer. If the FUJI folder has none yet, "
            "it also gets them updated for the CoCo Nano, as the FUJI2.CCC and FUJI3.CCC "
            "that F5 loads on the board")
        self.fujidos_btn.connect("clicked", lambda *_: self.get_fujidos())
        row.pack_start(self.fujidos_btn, False, False, 0)
        self.fujidos_label = Gtk.Label(xalign=0, wrap=True)
        row.pack_start(self.fujidos_label, True, True, 0)
        self.pack_start(row, False, False, 0)

        self.pack_start(heading("The simulated SD card"), False, False, 0)
        self.card_label = Gtk.Label(xalign=0, wrap=True, selectable=True)
        self.pack_start(self.card_label, False, False, 0)
        row = Gtk.Box(spacing=6)
        b = Gtk.Button(label="Open card folder")
        b.connect("clicked", lambda *_: self.open_card())
        row.pack_start(b, False, False, 0)
        self.rebuild_btn = Gtk.Button(label="Rebuild…")
        self.rebuild_btn.set_tooltip_text(
            "Sync back what the emulator saved, then empty the simulated card and make "
            "it again from your folders")
        self.rebuild_btn.connect("clicked", lambda *_: self.rebuild())
        row.pack_start(self.rebuild_btn, False, False, 0)
        self.sync_btn = Gtk.Button(label="Sync back now")
        self.sync_btn.set_tooltip_text("Bring what the emulator saved into your folders now")
        self.sync_btn.connect("clicked", lambda *_: self.sync_back(then=None, quiet=False))
        row.pack_start(self.sync_btn, False, False, 0)
        self.pack_start(row, False, False, 0)

        self.pack_start(heading("The emulator program"), False, False, 0)
        row = Gtk.Box(spacing=6)
        self.exe_label = Gtk.Label(xalign=0, wrap=True)
        row.pack_start(self.exe_label, True, True, 0)
        self.build_btn = Gtk.Button(label="Build emulator")
        self.build_btn.set_tooltip_text("Run coco2/emu/build.sh (needs gcc and SDL2)")
        self.build_btn.connect("clicked", lambda *_: self.build())
        row.pack_start(self.build_btn, False, False, 0)
        self.pack_start(row, False, False, 0)
        b = Gtk.Button(label="Help: the emulator")
        b.connect("clicked", lambda *_: win.show_help("p-emu"))
        b.set_halign(Gtk.Align.START)
        self.pack_start(b, False, False, 0)
        self.refresh()

    # --- state -------------------------------------------------------------
    def card(self):
        return emulator.card_folder(self.win.conf)

    def save(self):
        econf = self.win.conf.get("emulator") or {}
        videos = self.videos_btn.get_filename() or econf.get("videos") or ""
        self.win.conf["emulator"] = {"update": self.opt_update.get_active(),
                                     "sync": self.opt_sync.get_active(),
                                     "fullscreen": self.opt_full.get_active(),
                                     "videos": "" if videos == emulator.VIDEOS else videos,
                                     "fujinet": econf.get("fujinet") or {}}
        if hasattr(self, "opt_fnpc"):
            emulator.set_fujinet(self.win.conf, on=self.opt_fuji.get_active(),
                                 server=self.fuji_server.get_text().strip() or emulator.SERVER,
                                 start_pc=self.opt_fnpc.get_active(),
                                 pc_dir=self.fnpc_btn.get_filename() or "")
        self.win.save_conf()

    def open_videos(self):
        d = emulator.videos_folder(self.win.conf)
        os.makedirs(d, exist_ok=True)
        open_path(self.win, d)

    def default_videos(self):
        os.makedirs(emulator.VIDEOS, exist_ok=True)
        self.videos_btn.set_filename(emulator.VIDEOS)
        econf = self.win.conf.setdefault("emulator", {})
        econf["videos"] = ""
        self.win.save_conf()

    def refresh(self):
        card = self.card()
        exists = os.path.isdir(card)
        holds = sdcore.card_holds(card) if exists else []
        what = (", holding " + " and ".join(sdcore.PLATFORMS[k].name for k in holds)
                if holds else ": not made yet — it is made when the emulator starts"
                if not exists else ": empty")
        self.card_label.set_markup(f"<tt>{esc(card)}</tt>{esc(what)}")
        exe = emulator.find()
        if exe:
            self.exe_label.set_markup(f"<small>{esc(exe)}</small>")
            self.build_btn.set_label("Rebuild emulator")
        else:
            self.exe_label.set_markup(
                f"<span foreground='{ORANGE}'>The emulator is not built yet.</span> "
                "<small>Build emulator makes it (gcc and SDL2 needed).</small>")
            self.build_btn.set_label("Build emulator")
        self.build_btn.set_visible(emulator.can_build())
        if hasattr(self, "fnpc_label"):
            self.refresh_fujinet()
        self.update_sensitive()

    def carts_folder(self):
        prof = self.win.conf["profiles"].get(self.win.conf.get("profile") or "coco2") or {}
        return (prof.get("sources") or {}).get("cart") or ""

    def refresh_fujinet(self):
        fn = emulator.fujinet(self.win.conf)
        d = emulator.fujinet_pc(self.win.conf)
        if d:
            self.fnpc_label.set_markup(f"<small>FujiNet-PC: {esc(os.path.join(d, 'fujinet'))}</small>")
            self.fnpc_build_btn.set_label("Rebuild FujiNet-PC")
        else:
            self.fnpc_label.set_markup(
                f"<small><span foreground='{ORANGE}'>FujiNet-PC is not built yet.</span> "
                "Build FujiNet-PC makes it, or choose its folder if you have one. A "
                "DriveWire server on that port works too, with no CONFIG.</small>")
            self.fnpc_build_btn.set_label("Build FujiNet-PC")
        self.fnpc_build_btn.set_visible(emulator.can_build_fujinet_pc())
        carts = self.carts_folder()
        have = emulator.has_fujidos(carts)
        if not carts:
            self.fujidos_label.set_markup("<small>No CARTS folder is set on the Folders tab.</small>")
        elif have:
            self.fujidos_label.set_markup(
                "<small>In CARTS: " + esc(", ".join(have[k] for k in sorted(have))) + "</small>")
        else:
            colour = f" foreground='{ORANGE}'" if fn["on"] else ""
            self.fujidos_label.set_markup(
                f"<small><span{colour}>No FujiDOS in CARTS yet</span>: "
                "it is the disk ROM FujiNet needs.</small>")

    def update_sensitive(self):
        busy = self.win.busy
        idle = not busy and self.running is None
        for b in self.start_btn.values():
            b.set_sensitive(idle and bool(emulator.find()))
        for w in (self.rebuild_btn, self.sync_btn, self.build_btn, self.opt_update):
            w.set_sensitive(idle)
        for w in (self.fnpc_build_btn, self.fujidos_btn, self.opt_fuji, self.opt_fnpc,
                  self.fuji_server, self.fnpc_btn):
            w.set_sensitive(idle)
        self.stop_btn.set_sensitive(self.running is not None)
        if self.running:
            self.state.set_markup(f"<span foreground='{GREEN}'>running the "
                                  f"{sdcore.PLATFORMS[self.running].name}</span>")
        elif not busy:
            self.state.set_text("")

    def set_busy(self, busy):
        self.update_sensitive()

    # --- running ------------------------------------------------------------
    def start(self, key):
        if self.win.busy or self.running:
            return
        self.save()
        name = sdcore.PLATFORMS[key].name
        if self.opt_update.get_active():
            self.state.set_text("updating the simulated card…")
            self.stage(lambda ok: ok and self.launch(key))
        else:
            self.launch(key)
        self.win.log(f"--- the emulator, as the {name}")

    def stage(self, then, empty_first=False):
        """Sync back, then make the card from the folders (in a thread)."""
        win = self.win
        win.save_conf()
        win.reveal_log()
        win.cancel_flag = False
        win.set_busy(True)
        card = self.card()
        conf = win.conf

        def log(t):
            GLib.idle_add(win.log, t)

        def work():
            try:
                if empty_first and os.path.isdir(card):
                    # what it saved comes back before anything is removed
                    res, problems = emulator.sync_back(conf, log, card)
                    if problems:
                        GLib.idle_add(self.staged, problems, None, then)
                        return
                    import shutil
                    shutil.rmtree(card)
                problems = emulator.stage(
                    conf, log=log, card=card, cancel=lambda: win.cancel_flag,
                    progress=lambda f, t: GLib.idle_add(win.set_progress, f, t))
                GLib.idle_add(self.staged, problems, None, then)
            except sdcore.Cancelled:
                GLib.idle_add(self.staged, [], "cancelled", then)
            except Exception as e:     # noqa: BLE001
                GLib.idle_add(self.staged, [], f"{type(e).__name__}: {e}", then)
        threading.Thread(target=work, daemon=True).start()

    def staged(self, problems, error, then):
        win = self.win
        win.set_busy(False)
        sdcore.save_config(win.conf)
        win.reload_profile()
        self.refresh()
        if error or problems:
            detail = error or "\n".join(problems[:20])
            win.progress.set_text("simulated card not updated")
            win.log(f"simulated card: {detail}")
            win.message(Gtk.MessageType.ERROR, "The simulated card was not updated.", detail)
            then(False)
            return
        win.progress.set_text("simulated card ready")
        win.log(f"simulated card ready: {self.card()}")
        then(True)

    def launch(self, key):
        card = self.card()
        name = sdcore.PLATFORMS[key].name
        if not emulator.has_basic(card, key):
            folder = "ROMS/COCO3" if key == "coco3" else "ROMS/COCO2"
            if not self.win.ask(
                    f"The simulated card has no ROM the {name} can start on.",
                    f"Put {'the 32 KB CoCo 3 ROM' if key == 'coco3' else 'a Color BASIC (bas13.rom, and extbas11.rom)'} "
                    f"in {folder} folder (the Folders tab). The emulator will open on its "
                    "menu and say so.", "Start anyway"):
                self.state.set_text("")
                return
        fn = emulator.fujinet(self.win.conf)
        if fn["on"] and fn["start_pc"] and emulator.is_local(fn["server"]) and self.fnpc is None:
            self.state.set_text("starting FujiNet-PC…")
            self.win.set_busy(True)
            conf = self.win.conf

            def work():
                try:
                    p, err = emulator.start_fujinet_pc(conf), None
                except (OSError, RuntimeError) as e:
                    p, err = None, str(e)
                GLib.idle_add(self.fnpc_started, key, p, err)
            threading.Thread(target=work, daemon=True).start()
            return
        self.run_emulator(key)

    def fnpc_started(self, key, p, err):
        self.win.set_busy(False)
        if err:
            self.win.log(f"FujiNet-PC: {err}")
            if not self.win.ask("FujiNet-PC did not start.", err +
                                "\n\nThe emulator's FujiNet will say NO SERVER until "
                                "something answers on that port.", "Start anyway"):
                self.state.set_text("")
                self.update_sensitive()
                return
        elif p:
            self.fnpc = p
            self.win.log(f"FujiNet-PC started (its output: {emulator.FNPC_LOG})")
        else:
            self.win.log("FujiNet-PC is already running: using that one")
        self.run_emulator(key)

    def run_emulator(self, key):
        card = self.card()
        name = sdcore.PLATFORMS[key].name
        try:
            self.proc = emulator.start(key, fullscreen=self.opt_full.get_active(), card=card,
                                       conf=self.win.conf)
        except OSError as e:
            self.win.message(Gtk.MessageType.ERROR, "Could not start the emulator", str(e))
            self.stop_fnpc()
            self.update_sensitive()
            return
        self.running = key
        self.update_sensitive()
        self.win.log(f"emulator started: {name}, card {card}")
        proc = self.proc

        def wait():
            err = proc.stderr.read() if proc.stderr else ""
            rc = proc.wait()
            GLib.idle_add(self.exited, rc, err)
        threading.Thread(target=wait, daemon=True).start()

    def stop(self):
        if self.proc and self.proc.poll() is None:
            self.proc.terminate()

    def closing(self):
        """The window closes: FujiNet-PC goes too, unless the emulator it
        serves is still open."""
        if self.running is None:
            self.stop_fnpc()

    def open_web(self):
        try:
            Gio.AppInfo.launch_default_for_uri("http://localhost:8000", None)
        except GLib.Error as e:
            self.win.message(Gtk.MessageType.ERROR, "Could not open FujiNet-PC's web page", str(e))

    def stop_fnpc(self):
        if self.fnpc is not None:
            emulator.stop_fujinet_pc(self.fnpc)
            self.fnpc = None
            self.win.log("FujiNet-PC stopped")

    # --- FujiNet: building FujiNet-PC, fetching FujiDOS ---------------------
    def background(self, what, job, done):
        """Run job(log) in a thread, its lines in the log; done(result, error)."""
        win = self.win
        win.reveal_log()
        win.log(f"--- {what}")
        win.set_busy(True)

        def log(t):
            GLib.idle_add(win.log, t)

        def work():
            try:
                r, e = job(log), None
            except Exception as ex:     # noqa: BLE001
                r, e = None, f"{type(ex).__name__}: {ex}"
            GLib.idle_add(finish, r, e)

        def finish(r, e):
            win.set_busy(False)
            done(r, e)
            self.refresh()
        threading.Thread(target=work, daemon=True).start()

    def build_fnpc(self):
        def done(rc, e):
            if e or rc:
                self.win.message(Gtk.MessageType.ERROR, "FujiNet-PC was not built.",
                                 e or "The log below says why.")
            else:
                self.win.progress.set_text("FujiNet-PC built")
                d = emulator.fujinet_pc(self.win.conf)
                if d:
                    self.fnpc_btn.set_filename(d)
                    self.save()
        self.background("building FujiNet-PC (coco2/emu/build_fujinet.sh)",
                        emulator.build_fujinet_pc, done)

    def get_fujidos(self):
        carts = self.carts_folder()
        fuji = sdcore.fuji_folder(self.win.conf)
        edition = sdcore.fuji_edition(self.win.conf, self.win.card_path() or "")
        if not carts:
            self.win.message(Gtk.MessageType.INFO, "Set a CARTS folder on the Folders tab first.")
            return

        def done(files, e):
            if e or not files:
                self.win.message(Gtk.MessageType.ERROR, "FujiDOS was not downloaded.",
                                 e or "The release had no serial-port ROMs: see the log.")
            else:
                self.win.progress.set_text(f"FujiDOS in {carts}")
        self.background("FujiDOS, into " + carts,
                        lambda log: emulator.get_fujidos(carts, log, fuji, edition), done)

    def exited(self, rc, err):
        name = sdcore.PLATFORMS[self.running].name if self.running else "emulator"
        self.running, self.proc = None, None
        self.win.log(f"the {name} emulator closed" + (f" (exit {rc})" if rc else ""))
        for line in (err or "").strip().splitlines()[-5:]:
            self.win.log(f"  {line}")
        self.stop_fnpc()
        self.update_sensitive()
        if self.opt_sync.get_active():
            self.sync_back(then=None, quiet=True)

    def sync_back(self, then=None, quiet=False):
        win = self.win
        if win.busy:
            return
        card = self.card()
        if not os.path.isdir(card):
            if not quiet:
                win.message(Gtk.MessageType.INFO, "There is no simulated card yet.")
            return
        win.reveal_log()
        win.log("--- sync of the simulated card")
        win.set_busy(True)
        conf = win.conf

        def work():
            try:
                res, problems = emulator.sync_back(conf, lambda t: GLib.idle_add(win.log, t), card)
                GLib.idle_add(self.synced, res, problems, quiet)
            except Exception as e:     # noqa: BLE001
                GLib.idle_add(self.synced, [], [f"{type(e).__name__}: {e}"], quiet)
        threading.Thread(target=work, daemon=True).start()

    def synced(self, results, problems, quiet):
        win = self.win
        win.set_busy(False)
        sdcore.save_config(win.conf)
        win.reload_profile()
        self.refresh()
        if problems:
            win.message(Gtk.MessageType.ERROR, "The sync of the simulated card had problems.",
                        "\n".join(problems[:20]))
            return
        n = 0
        for res in results:
            win.log(win.sync_summary(res))
            win.show_sync_result(res)
            n += len(res.copied) + len(res.merged)
        win.progress.set_text(f"emulator: {n} file(s) brought back" if n else "emulator: nothing to bring back")
        if n:
            win.rescan()
        if not quiet:
            win.message(Gtk.MessageType.INFO,
                        f"{n} file(s) brought back from the simulated card." if n else
                        "Nothing to bring back: your folders had it all.")

    def rebuild(self):
        if not self.win.ask("Make the simulated card again?",
                            "What the emulator saved is synced back into your folders "
                            "first; then the card folder is emptied and made again from "
                            "your folders.", "Rebuild"):
            return
        self.stage(lambda ok: None, empty_first=True)

    def open_card(self):
        card = self.card()
        os.makedirs(card, exist_ok=True)
        open_path(self.win, card)

    def build(self):
        win = self.win
        if win.busy:
            return
        win.reveal_log()
        win.log("--- building the emulator (coco2/emu/build.sh)")
        win.set_busy(True)
        win.progress.set_text("building the emulator…")

        def work():
            try:
                rc = emulator.build(lambda t: GLib.idle_add(win.log, t))
            except OSError as e:
                GLib.idle_add(win.log, str(e))
                rc = 1
            GLib.idle_add(self.built, rc)
        threading.Thread(target=work, daemon=True).start()

    def built(self, rc):
        self.win.set_busy(False)
        self.win.progress.set_text("emulator built" if rc == 0 else "the build failed")
        if rc:
            self.win.message(Gtk.MessageType.ERROR, "The emulator did not build.",
                             "The log has the compiler's messages. It needs gcc and SDL2: "
                             "sudo apt install build-essential libsdl2-dev")
        self.refresh()

    def closing(self):
        """The window is closing: an emulator still running keeps running
        (on its own), and is synced back the next time."""
        self.save()


# ==========================================================================
# Capture
# ==========================================================================
SAVE_AS = [("ccc", "Cartridge (.CCC) → Cartridges folder", "cart"),
           ("cas", "This file as a tape (.CAS) → Tapes folder", "tape"),
           ("tape", "The whole tape (.CAS) → Tapes folder", "tape"),
           ("disk", "On a disk (.BIN / .BAS / .DAT) → Disks folder", "disk")]
SAVE_KIND = {k: kind for k, _, kind in SAVE_AS}


class CapturePage(Gtk.Box):
    """Cartridges and tapes from a real CoCo: record, decode, save."""

    def __init__(self, win):
        super().__init__(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        self.win = win
        self.rec = None
        self.decoded = None             # cocotape.Decoded
        self.source = ""                # the recording it came from
        self.folder_override = {}       # save kind -> folder chosen with Change…
        self.decoding = False
        cconf = win.conf.get("capture") or {}

        # --- what is being captured ------------------------------------------
        row = Gtk.Box(spacing=8)
        row.pack_start(heading("Capture"), False, False, 0)
        self.mode_cart = Gtk.RadioButton.new_with_label(None, "a cartridge")
        self.mode_tape = Gtk.RadioButton.new_with_label_from_widget(self.mode_cart, "a tape")
        (self.mode_tape if cconf.get("mode") == "tape" else self.mode_cart).set_active(True)
        for b in (self.mode_cart, self.mode_tape):
            b.connect("toggled", lambda *_: self.mode_changed())
            row.pack_start(b, False, False, 0)
        hb = Gtk.Button(label="How to…")
        hb.connect("clicked", lambda *_: win.show_help("p-cart" if self.mode() == "cart" else "p-tape"))
        row.pack_end(hb, False, False, 0)
        self.pack_start(row, False, False, 0)
        self.howto = Gtk.Label(xalign=0, wrap=True, selectable=True)
        self.howto.set_max_width_chars(100)
        self.pack_start(self.howto, False, False, 0)

        # --- the recording ----------------------------------------------------
        grid = Gtk.Grid(column_spacing=8, row_spacing=6)
        grid.attach(Gtk.Label(label="Record from", xalign=0), 0, 0, 1, 1)
        self.dev_combo = Gtk.ComboBoxText()
        self.dev_combo.set_hexpand(True)
        grid.attach(self.dev_combo, 1, 0, 1, 1)
        b = Gtk.Button.new_from_icon_name("view-refresh-symbolic", Gtk.IconSize.BUTTON)
        b.set_tooltip_text("Look for sound cards again")
        b.connect("clicked", lambda *_: self.refresh_devices())
        grid.attach(b, 2, 0, 1, 1)
        box = Gtk.Box(spacing=6)
        box.pack_start(Gtk.Label(label="Gain"), False, False, 0)
        self.gain = Gtk.SpinButton.new_with_range(0, 35, 1)
        self.gain.set_value(cconf.get("gain", capture.DEFAULT_GAIN))
        self.gain.set_tooltip_text("The adapter's Mic Capture Volume, 0-35 (12 = 0 dB)")
        box.pack_start(self.gain, False, False, 0)
        box.pack_start(Gtk.Label(label="Stop after"), False, False, 6)
        self.silence = Gtk.SpinButton.new_with_range(0.5, 10, 0.5)
        self.silence.set_digits(1)
        self.silence.set_value(cconf.get("silence", 1.0))
        self.silence.set_tooltip_text("Seconds without tones that end the recording. "
                                      "Longer for a tape with gaps between programs.")
        box.pack_start(self.silence, False, False, 0)
        box.pack_start(Gtk.Label(label="s of quiet"), False, False, 0)
        grid.attach(box, 3, 0, 1, 1)
        self.pack_start(grid, False, False, 0)

        row = Gtk.Box(spacing=6)
        self.rec_btn = Gtk.Button(label="Record")
        self.rec_btn.get_style_context().add_class("suggested-action")
        self.rec_btn.connect("clicked", lambda *_: self.record())
        row.pack_start(self.rec_btn, False, False, 0)
        self.stop_btn = Gtk.Button(label="Stop")
        self.stop_btn.connect("clicked", lambda *_: self.rec and self.rec.stop())
        row.pack_start(self.stop_btn, False, False, 0)
        self.open_btn = Gtk.Button(label="Open recording…")
        self.open_btn.set_tooltip_text("Decode a recording you already have (WAV; FLAC or MP3 with ffmpeg)")
        self.open_btn.connect("clicked", lambda *_: self.open_recording())
        row.pack_start(self.open_btn, False, False, 0)
        self.meter = Gtk.ProgressBar(show_text=True)
        self.meter.set_valign(Gtk.Align.CENTER)
        row.pack_start(self.meter, True, True, 6)
        self.pack_start(row, False, False, 0)
        self.rec_state = Gtk.Label(xalign=0, wrap=True)
        self.pack_start(self.rec_state, False, False, 0)

        # --- what was on it ---------------------------------------------------
        self.pack_start(heading("On the recording"), False, False, 0)
        # name, type, load, exec, size, status, colour, index
        self.store = Gtk.ListStore(str, str, str, str, str, str, str, int)
        self.tv = Gtk.TreeView(model=self.store)
        for i, (title, width) in enumerate([("Name", 90), ("Type", 60), ("Load", 60),
                                            ("Exec", 60), ("Size", 70), ("Status", 300)]):
            cell = Gtk.CellRendererText()
            if title == "Status":
                cell.set_property("ellipsize", Pango.EllipsizeMode.END)
            c = Gtk.TreeViewColumn(title, cell, text=i, foreground=6)
            c.set_resizable(True)
            c.set_min_width(width)
            c.set_expand(title == "Status")
            self.tv.append_column(c)
        self.tv.set_tooltip_column(5)
        self.tv.get_selection().connect("changed", lambda *_: self.selection_changed())
        sw = Gtk.ScrolledWindow()
        sw.set_min_content_height(90)
        sw.set_vexpand(True)
        sw.add(self.tv)
        self.pack_start(sw, True, True, 0)

        # --- saving -----------------------------------------------------------
        grid = Gtk.Grid(column_spacing=8, row_spacing=6)
        grid.attach(Gtk.Label(label="Save as", xalign=0), 0, 0, 1, 1)
        self.save_as = Gtk.ComboBoxText()
        for k, label, _ in SAVE_AS:
            self.save_as.append(k, label)
        self.save_as.connect("changed", lambda *_: self.save_as_changed())
        grid.attach(self.save_as, 1, 0, 2, 1)
        grid.attach(Gtk.Label(label="Name", xalign=0), 0, 1, 1, 1)
        self.name_entry = Gtk.Entry(max_length=8, width_chars=10)
        self.name_entry.set_tooltip_text("Up to eight letters and digits, as the CoCo shows it")
        self.name_entry.connect("changed", lambda *_: self.update_save())
        grid.attach(self.name_entry, 1, 1, 1, 1)
        self.disk_box = Gtk.Box(spacing=6)
        self.disk_box.pack_start(Gtk.Label(label="on the disk"), False, False, 0)
        self.disk_combo = Gtk.ComboBoxText.new_with_entry()
        self.disk_combo.set_tooltip_text("A disk in your Disks folder, or a new one's name")
        self.disk_combo.get_child().connect("changed", lambda *_: self.update_save())
        self.disk_box.pack_start(self.disk_combo, True, True, 0)
        grid.attach(self.disk_box, 2, 1, 1, 1)
        grid.attach(Gtk.Label(label="Save to", xalign=0), 0, 2, 1, 1)
        self.dest_label = Gtk.Label(xalign=0, ellipsize=Pango.EllipsizeMode.START)
        self.dest_label.set_hexpand(True)
        self.dest_label.set_selectable(True)
        grid.attach(self.dest_label, 1, 2, 2, 1)
        b = Gtk.Button(label="Change…")
        b.connect("clicked", lambda *_: self.change_folder())
        grid.attach(b, 3, 2, 1, 1)
        self.change_btn = b
        self.save_btn = Gtk.Button(label="Save")
        self.save_btn.get_style_context().add_class("suggested-action")
        self.save_btn.connect("clicked", lambda *_: self.save())
        grid.attach(self.save_btn, 3, 0, 1, 2)
        self.pack_start(grid, False, False, 0)
        self.save_note = Gtk.Label(xalign=0, wrap=True)
        self.pack_start(self.save_note, False, False, 0)

        self.refresh_devices(cconf.get("device"))
        self.mode_changed()
        self.meter.set_text("")
        self.update_buttons()

    # --- settings -------------------------------------------------------------
    def mode(self):
        return "cart" if self.mode_cart.get_active() else "tape"

    def save_settings(self):
        self.win.conf["capture"] = {
            "mode": self.mode(), "gain": int(self.gain.get_value()),
            "silence": self.silence.get_value(),
            # the adapter chosen (not the "no sound card" line shown when there is none)
            "device": (self.dev_combo.get_active_text() or "") if self.dev_combo.get_active_id() else
            (self.win.conf.get("capture") or {}).get("device", "")}
        self.win.save_conf()

    def mode_changed(self):
        if self.mode() == "cart":
            self.howto.set_markup(
                "<small>Switch the CoCo off, cover the cartridge's <b>pin 8</b> (CART) with "
                "thin tape so it does not start, plug it in and switch on. Press "
                "<b>Record</b>, then on the CoCo type</small>\n"
                f"<tt><b>    {esc(capture.CART_COMMAND)}</b></tt>\n"
                "<small>and press ENTER. It stops by itself when the tones end, and the "
                "cartridge is saved into your Cartridges folder.</small>")
        else:
            self.howto.set_markup(
                "<small>Press <b>Record</b>, then PLAY on the cassette player — or, on the "
                "CoCo, <tt>CSAVE \"NAME\"</tt> (or <tt>CSAVEM</tt>). It stops by itself when "
                "the tones end. Save a file as a .CAS in your Tapes folder, or onto a disk "
                "in your Disks folder.</small>")
        if not self.decoding:
            self.selection_changed()
        if hasattr(self, "rec_btn") and not self.win.loading:
            self.save_settings()

    def refresh_devices(self, want=None):
        want = want or self.dev_combo.get_active_text()
        self.devices = capture.devices()
        self.dev_combo.remove_all()
        for card, name in self.devices:
            self.dev_combo.append(str(card), f"{name}  (card {card})")
        if not self.devices:
            self.dev_combo.append("", "No sound card that records — plug in the USB adapter")
        active = 0
        for i, (card, name) in enumerate(self.devices):
            if want and want == f"{name}  (card {card})":
                active = i
        self.dev_combo.set_active(active)
        self.update_buttons()

    def set_busy(self, busy):
        self.update_buttons()

    def update_buttons(self):
        recording = self.rec is not None
        free = not self.win.busy and not recording and not self.decoding
        self.rec_btn.set_sensitive(free and bool(self.devices))
        self.open_btn.set_sensitive(free)
        self.stop_btn.set_sensitive(recording)
        for w in (self.dev_combo, self.gain, self.silence, self.mode_cart, self.mode_tape):
            w.set_sensitive(not recording and not self.decoding)
        self.update_save()

    # --- recording ------------------------------------------------------------
    def record(self):
        dev = self.dev_combo.get_active_id()
        if not dev:
            return
        self.save_settings()
        folder = os.path.join(sdcore.PROFILE_HOME, "Recordings")
        os.makedirs(folder, exist_ok=True)
        stamp = datetime.datetime.now().strftime("%Y%m%d-%H%M%S")
        path = os.path.join(folder, f"{self.mode()}-{stamp}.wav")
        self.rec = capture.Recorder(
            int(dev), path, gain=int(self.gain.get_value()),
            silence=self.silence.get_value(),
            on_level=lambda *a: GLib.idle_add(self.level, *a),
            on_done=lambda *a: GLib.idle_add(self.recorded, *a))
        try:
            self.rec.start()
        except OSError as e:
            self.rec = None
            self.win.message(Gtk.MessageType.ERROR, "Could not record", str(e))
            return
        self.win.log(f"--- recording from card {dev} into {path}")
        self.rec_state.set_markup("Waiting for the CoCo's tones… "
                                  + ("type the CSAVEM line and press ENTER."
                                     if self.mode() == "cart" else "press PLAY, or CSAVE on the CoCo."))
        self.update_buttons()

    def level(self, state, seconds, dbfs):
        if self.rec is None:
            return False
        self.meter.set_fraction(max(0.0, min(1.0, (dbfs + 60) / 60)))
        text = {"waiting": "waiting for tones", "recording": "recording",
                "gap": "no tone…"}[state]
        self.meter.set_text(f"{dbfs:5.1f} dBFS   {text}   {seconds:5.1f} s")
        if state != "waiting":
            colour = GREEN if state == "recording" else ORANGE
            self.rec_state.set_markup(f"<span foreground='{colour}'><b>{esc(text.capitalize())}</b></span>"
                                      f" — {seconds:.0f} s. It stops by itself "
                                      f"{self.silence.get_value():g} s after the tones end.")
        return False

    def recorded(self, path, reason, seconds):
        rec, self.rec = self.rec, None
        self.meter.set_fraction(0)
        self.meter.set_text("")
        self.win.log(f"recording stopped ({reason}): {seconds:.1f} s in {path}")
        if not rec.started:
            self.rec_state.set_markup(
                f"<span foreground='{RED}'>No CoCo tones were heard.</span> Check the cable "
                "(try its other plug) and the gain, and record again.")
            self.update_buttons()
            return False
        try:
            peak, clip, advice = capture.level_report(path)
            self.win.log(f"  peak {peak:.1f} dBFS, clipped {clip:.2f}%" + (f" — {advice}" if advice else ""))
        except Exception:      # noqa: BLE001
            advice = ""
        self.rec_state.set_markup(f"Recorded {seconds:.0f} s" + (
            f" — <span foreground='{ORANGE}'>{esc(advice)}</span>" if advice else "") + ". Decoding…")
        self.decode(path)
        return False

    def open_recording(self):
        d = Gtk.FileChooserDialog(title="A recording of a CoCo tape", transient_for=self.win,
                                  action=Gtk.FileChooserAction.OPEN)
        d.add_buttons("_Cancel", Gtk.ResponseType.CANCEL, "_Open", Gtk.ResponseType.OK)
        f = Gtk.FileFilter()
        f.set_name("Recordings (WAV, FLAC, MP3, OGG)")
        for ext in ("wav", "flac", "mp3", "ogg"):
            f.add_pattern(f"*.{ext}")
            f.add_pattern(f"*.{ext.upper()}")
        d.add_filter(f)
        last = (self.win.conf.get("capture") or {}).get("last_dir") or \
            os.path.join(sdcore.PROFILE_HOME, "Recordings")
        if os.path.isdir(last):
            d.set_current_folder(last)
        r = d.run()
        path = d.get_filename()
        d.destroy()
        if r != Gtk.ResponseType.OK or not path:
            return
        self.save_settings()
        self.win.conf["capture"]["last_dir"] = os.path.dirname(path)
        self.win.save_conf()
        self.rec_state.set_text(f"Decoding {os.path.basename(path)}…")
        self.decode(path)

    # --- decoding -------------------------------------------------------------
    def decode(self, path):
        self.decoding = True
        self.update_buttons()
        self.win.reveal_log()
        self.win.log(f"--- decoding {path}")
        self.win.progress.set_text("decoding the recording…")
        self.win.progress.pulse()
        cart = self.mode() == "cart"

        def work():
            try:
                res = cocotape.decode(path, cart=cart, log=lambda t: GLib.idle_add(self.win.log, t))
                GLib.idle_add(self.decode_done, path, res, None)
            except (cocotape.TapeError, ValueError, OSError, EOFError) as e:
                GLib.idle_add(self.decode_done, path, None, str(e))
            except Exception as e:     # noqa: BLE001
                GLib.idle_add(self.decode_done, path, None, f"{type(e).__name__}: {e}")
        threading.Thread(target=work, daemon=True).start()

    def decode_done(self, path, res, error):
        self.decoding = False
        self.win.progress.set_text("")
        self.decoded, self.source = res, path
        self.store.clear()
        if error:
            self.rec_state.set_markup(f"<span foreground='{RED}'>{esc(error)}</span>")
            self.win.log(f"decoding failed: {error}")
            self.update_buttons()
            return False
        for i, f in enumerate(res.files):
            if f.problems:
                status, colour = f.problems[0], RED
            elif f.cart is not None:
                size = f"{len(f.cart) // 1024} K" if len(f.cart) % 1024 == 0 else f"{len(f.cart)} bytes"
                status = f"cartridge, {size}, " + ("complete — every lost block covered" if f.holes else "complete")
                colour = GREEN
            else:
                status, colour = ("complete", GREEN) if not f.holes else ("repaired", GREEN)
            for n in f.notes:
                if n.startswith("cart: "):
                    status += f" — {n[6:]}"
            self.store.append([f.name or "(no name)", f.kind + (" (ASCII)" if f.ascii else ""),
                               f"${f.load:04X}", f"${f.exec:04X}", f"{len(f.payload)}", status,
                               colour, i])
            self.win.log(f"  {f.name}: {f.kind}, load ${f.load:04X}, exec ${f.exec:04X}, "
                         f"{len(f.payload)} bytes — {status}")
        n = len(res.files)
        good = res.ok
        self.rec_state.set_markup(
            f"<span foreground='{GREEN if good else RED}'><b>{n} file{'s' if n != 1 else ''} "
            f"found{'' if good else ', with problems — see the list'}</b></span>"
            f" in {esc(os.path.basename(path))} ({res.seconds:.0f} s).")
        # the first cartridge, else the first file
        pick = next((i for i, f in enumerate(res.files) if f.cart is not None), 0)
        self.tv.get_selection().select_path(Gtk.TreePath(pick))
        self.update_buttons()
        return False

    # --- saving ---------------------------------------------------------------
    def current(self):
        model, it = self.tv.get_selection().get_selected()
        if it is None or not self.decoded:
            return None
        return self.decoded.files[model[it][7]]

    def selection_changed(self):
        tf = self.current()
        if tf is None:
            self.update_save()
            return
        if tf.cart is not None and tf.cart_state != "bad":
            want = "ccc"
        elif self.mode() == "tape" and len(self.decoded.files) > 1:
            want = "tape"
        else:
            want = "cas"
        self.name_entry.set_text(capture.card_name(tf.name))
        self.save_as.set_active_id(want)
        self.save_as_changed()

    def save_as_changed(self):
        k = self.save_as.get_active_id()
        self.disk_box.set_visible(k == "disk")
        self.disk_box.set_no_show_all(k != "disk")
        if k == "disk":
            self.fill_disks()
        elif k == "tape" and self.source:
            stem = os.path.splitext(os.path.basename(self.source))[0]
            tf = self.current()
            self.name_entry.set_text(capture.card_name(tf.name if tf and len(self.decoded.files) == 1
                                                       else stem.split("-")[0]))
        self.update_save()

    def folder(self, k=None):
        k = k or self.save_as.get_active_id()
        if not k:
            return ""
        kind = SAVE_KIND[k]
        if kind in self.folder_override:
            return self.folder_override[kind]
        src = self.win.sources().get(kind) or ""
        return src if src and os.path.isdir(src) else sdcore.library_folder("coco2", kind)

    def fill_disks(self):
        folder = self.folder("disk")
        keep = self.disk_combo.get_child().get_text()
        self.disk_combo.remove_all()
        disks = []
        if os.path.isdir(folder):
            for root, dirs, files in os.walk(folder):
                dirs[:] = [d for d in dirs if not d.startswith(".")]
                if os.path.relpath(root, folder).count(os.sep) >= 2:
                    dirs[:] = []
                for f in files:
                    if f.lower().endswith((".dsk", ".jvc")):
                        disks.append(os.path.relpath(os.path.join(root, f), folder))
        for d in sorted(disks, key=str.lower):
            self.disk_combo.append_text(d)
        self.disk_combo.get_child().set_text(keep or "CAPTURE.DSK")

    def disk_path(self):
        name = self.disk_combo.get_child().get_text().strip()
        if not name:
            return ""
        if not name.lower().endswith((".dsk", ".jvc")):
            name += ".DSK"
        return os.path.join(self.folder("disk"), name)

    def target(self):
        """(path, what) the Save button writes, or (None, why not)."""
        k = self.save_as.get_active_id()
        tf = self.current()
        if not self.decoded or not k:
            return None, ""
        if k != "tape" and tf is None:
            return None, "Choose a file in the list."
        name = capture.card_name(self.name_entry.get_text())
        folder = self.folder(k)
        if k == "ccc":
            if tf.cart is None:
                return None, (f"{tf.name} is not a cartridge dump. A cartridge is saved with "
                              f"{capture.CART_COMMAND}. Choose Capture: a cartridge before "
                              "opening the recording to make one of any machine code.")
            return os.path.join(folder, f"{name}.CCC"), "cartridge"
        if k in ("cas", "tape"):
            return os.path.join(folder, f"{name}.CAS"), "tape"
        disk = self.disk_path()
        if not disk:
            return None, "Name the disk."
        if os.path.exists(disk) and capture.disk_files(disk) is None:
            return None, f"{os.path.basename(disk)} is not a Disk BASIC disk this can add to."
        ext = cocotape.decb_file(tf)[0]
        return disk, f"{name}.{ext}"

    def update_save(self):
        path, what = self.target()
        k = self.save_as.get_active_id()
        self.dest_label.set_text(self.folder(k) if k else "")
        ok = bool(path) and not self.win.busy and not self.decoding and self.rec is None
        self.save_btn.set_sensitive(ok)
        self.change_btn.set_sensitive(bool(k))
        if path:
            where = os.path.basename(path) if k != "disk" else \
                f"{what} on {os.path.relpath(path, self.folder(k))}" + \
                ("" if os.path.exists(path) else " (a new disk)")
            exists = os.path.exists(path) and k != "disk"
            tf = self.current()
            warn = ""
            if k == "ccc" and tf is not None and tf.cart_state == "incomplete":
                warn = f" <span foreground='{RED}'>Incomplete: blocks were lost. Record again.</span>"
            elif k == "ccc" and tf is not None and tf.cart_state == "bad":
                warn = f" <span foreground='{RED}'>Corrupt: a data line never changes.</span>"
            self.save_note.set_markup(
                f"<small>Saves <b>{esc(where)}</b>"
                + (f" <span foreground='{ORANGE}'>(replacing the one there)</span>" if exists else "")
                + " — on the card at the next transfer." + warn + "</small>")
        else:
            self.save_note.set_markup(f"<small><span foreground='{ORANGE}'>{esc(what)}</span></small>"
                                      if what else "")

    def change_folder(self):
        k = self.save_as.get_active_id()
        if not k:
            return
        d = Gtk.FileChooserDialog(title="Save into this folder", transient_for=self.win,
                                  action=Gtk.FileChooserAction.SELECT_FOLDER)
        d.add_buttons("_Cancel", Gtk.ResponseType.CANCEL, "_Select", Gtk.ResponseType.OK)
        cur = self.folder(k)
        if os.path.isdir(cur):
            d.set_current_folder(cur)
        if d.run() == Gtk.ResponseType.OK and d.get_filename():
            self.folder_override[SAVE_KIND[k]] = d.get_filename()
        d.destroy()
        self.save_as_changed()

    def save(self):
        k = self.save_as.get_active_id()
        path, what = self.target()
        if not path:
            return
        tf = self.current()
        win = self.win
        try:
            if k == "ccc":
                if tf.cart_state != "ok" and not win.ask(
                        "Save a cartridge image that is not complete?",
                        "Bytes that were lost read as $FF; the cartridge may crash. "
                        "Recording it again is better.", "Save anyway"):
                    return
                if os.path.exists(path) and not win.ask(
                        f"Replace {os.path.basename(path)}?", path, "Replace"):
                    return
                capture.save_ccc(tf, path)
            elif k in ("cas", "tape"):
                if os.path.exists(path) and not win.ask(
                        f"Replace {os.path.basename(path)}?", path, "Replace"):
                    return
                capture.save_cas(self.decoded.files if k == "tape" else tf, path)
            else:
                name = capture.card_name(self.name_entry.get_text())
                try:
                    what = capture.add_to_disk(tf, path, name)
                except FileExistsError as e:
                    if not win.ask(str(e), "Replace the file on the disk?", "Replace"):
                        return
                    what = capture.add_to_disk(tf, path, name, replace=True)
        except (OSError, ValueError) as e:
            win.message(Gtk.MessageType.ERROR, "Not saved", str(e))
            return
        shown = f"{what} on {path}" if k == "disk" else path
        win.log(f"saved {shown}")
        self.save_note.set_markup(f"<small><span foreground='{GREEN}'>Saved <b>{esc(shown)}</b>"
                                  "</span> — on the card at the next transfer.</small>")
        if k == "disk":
            self.fill_disks()
        win.rescan()

    def closing(self):
        if self.rec:
            self.rec.stop()


# ==========================================================================
# Help
# ==========================================================================
class HelpPage(Gtk.Paned):
    """This program's help and the Operator's Manual: topics on the left,
    the page on the right, a search box over both."""

    IMAGE_WIDTH = 560

    def __init__(self, win):
        super().__init__(orientation=Gtk.Orientation.HORIZONTAL)
        self.win = win
        self.sections = helpdoc.load_all()
        self.by_id = {s.id: s for s in self.sections}
        self.build = helpdoc.build_titles()
        self.pixbufs = {}
        self.current = None

        left = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6, margin=6)
        self.search = Gtk.SearchEntry(placeholder_text="Search the help")
        self.search.connect("search-changed", lambda *_: self.fill_tree())
        left.pack_start(self.search, False, False, 0)
        self.tree = Gtk.TreeStore(str, str)        # title, section id
        self.tv = Gtk.TreeView(model=self.tree, headers_visible=False)
        cell = Gtk.CellRendererText(ellipsize=Pango.EllipsizeMode.END)
        self.tv.append_column(Gtk.TreeViewColumn("", cell, markup=0))
        self.tv.get_selection().connect("changed", self.picked)
        sw = Gtk.ScrolledWindow()
        sw.add(self.tv)
        left.pack_start(sw, True, True, 0)
        row = Gtk.Box(spacing=6)
        b = Gtk.Button(label="Manual (PDF)")
        b.set_tooltip_text(helpdoc.MANUAL_PDF)
        b.connect("clicked", lambda *_: open_path(win, helpdoc.MANUAL_PDF))
        b.set_sensitive(os.path.isfile(helpdoc.MANUAL_PDF))
        row.pack_start(b, True, True, 0)
        b = Gtk.Button(label="In a browser")
        b.set_tooltip_text(helpdoc.MANUAL)
        b.connect("clicked", lambda *_: open_path(win, helpdoc.MANUAL))
        b.set_sensitive(os.path.isfile(helpdoc.MANUAL))
        row.pack_start(b, True, True, 0)
        left.pack_start(row, False, False, 0)
        left.set_size_request(240, -1)
        self.pack1(left, False, False)

        self.view = Gtk.TextView(editable=False, cursor_visible=False,
                                 wrap_mode=Gtk.WrapMode.WORD, left_margin=18,
                                 right_margin=18, top_margin=12, bottom_margin=24,
                                 pixels_below_lines=1)
        self.view.connect("event-after", self.clicked)
        self.view.connect("motion-notify-event", self.hover)
        self.buf = self.view.get_buffer()
        self.make_tags()
        sw = Gtk.ScrolledWindow()
        sw.add(self.view)
        self.scroller = sw
        self.pack2(sw, True, False)
        self.set_position(260)
        self.fill_tree()
        self.show_section("p-about")

    def make_tags(self):
        b = self.buf
        grey = Gdk.RGBA()
        grey.parse("rgba(127,127,127,0.14)")
        blue = Gdk.RGBA()
        blue.parse("rgba(53,132,228,0.12)")
        red = Gdk.RGBA()
        red.parse("rgba(224,27,36,0.12)")
        green = Gdk.RGBA()
        green.parse("rgba(46,194,126,0.14)")
        b.create_tag("title", weight=Pango.Weight.BOLD, scale=1.6, pixels_below_lines=4)
        b.create_tag("part", foreground="#c01c28", weight=Pango.Weight.BOLD, scale=0.85)
        b.create_tag("b", weight=Pango.Weight.BOLD)
        b.create_tag("i", style=Pango.Style.ITALIC)
        b.create_tag("code", family="monospace", background_rgba=grey)
        b.create_tag("pre", family="monospace", left_margin=40, paragraph_background_rgba=grey,
                     wrap_mode=Gtk.WrapMode.NONE)
        b.create_tag("h4", weight=Pango.Weight.BOLD, scale=1.15, pixels_above_lines=6)
        b.create_tag("caption", style=Pango.Style.ITALIC, scale=0.92, foreground="#77767b")
        b.create_tag("lede", scale=1.05)
        b.create_tag("box", left_margin=34, right_margin=34, paragraph_background_rgba=blue)
        b.create_tag("warn", paragraph_background_rgba=red)
        b.create_tag("tip", paragraph_background_rgba=green)
        b.create_tag("th", weight=Pango.Weight.BOLD)
        b.create_tag("link", foreground=BLUE, underline=Pango.Underline.SINGLE)
        b.create_tag("found", background="#f6d32d", foreground="#000000")

    # --- the topics -----------------------------------------------------------
    def fill_tree(self):
        q = self.search.get_text().strip()
        self.tree.clear()
        found = helpdoc.search(self.sections, q) if q else self.sections
        if q:
            for s in found:
                where = "This program" if s.group == "program" else (s.part.split("·")[-1].strip() or "Manual")
                self.tree.append(None, [f"{esc(s.title)}\n<small><span foreground='{GREY}'>{esc(where)}</span></small>", s.id])
            if not found:
                self.tree.append(None, [f"<i>Nothing found for “{esc(q)}”</i>", ""])
            elif self.current not in {s.id for s in found}:
                self.show_section(found[0].id)
            else:
                self.show_section(self.current)
            return
        top = self.tree.append(None, ["<b>This program</b>", ""])
        part = None
        for s in self.sections:
            if s.group == "program":
                self.tree.append(top, [esc(s.title), s.id])
            elif s.level == 2:
                label = s.part.split("·")[0].strip() if s.part else ""
                part = self.tree.append(None, [f"<b>{esc(s.title)}</b>" + (
                    f"  <small><span foreground='{GREY}'>{esc(label)}</span></small>" if label else ""), s.id])
            else:
                self.tree.append(part, [esc(s.title), s.id])
        self.tv.expand_row(self.tree.get_path(top), False)
        self.select_in_tree(self.current)

    def select_in_tree(self, sid):
        if not sid:
            return

        def visit(model, path, it):
            if model[it][1] == sid:
                self.tv.expand_to_path(path)
                self.tv.get_selection().select_path(path)
                self.tv.scroll_to_cell(path, None, False, 0, 0)
                return True
            return False
        self.tree.foreach(visit)

    def picked(self, sel):
        model, it = sel.get_selected()
        if it is not None and model[it][1] and model[it][1] != self.current:
            self.show_section(model[it][1])

    # --- a page ---------------------------------------------------------------
    def pixbuf(self, path):
        if path not in self.pixbufs:
            try:
                _, w, h = GdkPixbuf.Pixbuf.get_file_info(path)
                if w > self.IMAGE_WIDTH:
                    pb = GdkPixbuf.Pixbuf.new_from_file_at_scale(path, self.IMAGE_WIDTH, -1, True)
                else:
                    pb = GdkPixbuf.Pixbuf.new_from_file(path)
            except (GLib.Error, TypeError):
                pb = None
            self.pixbufs[path] = pb
        return self.pixbufs[path]

    def show_section(self, sid):
        s = self.by_id.get(sid)
        if s is None:
            return
        self.current = sid
        b = self.buf
        b.set_text("")
        end = b.get_end_iter
        where = "This program" if s.group == "program" else (s.part or "Operator's Manual")
        b.insert_with_tags_by_name(end(), where.upper() + "\n", "part")
        b.insert_with_tags_by_name(end(), s.title + "\n\n", "title")
        for kind, val, styles in s.runs:
            tags = [t for t in styles if b.get_tag_table().lookup(t)]
            if kind == "text":
                b.insert_with_tags_by_name(end(), val, *tags) if tags else b.insert(end(), val)
            elif kind == "image":
                pb = self.pixbuf(val)
                if pb is not None:
                    b.insert_pixbuf(end(), pb)
            elif kind == "xref":
                target = self.by_id.get(val)
                if target:
                    text, name = f"“{target.title}”", f"xref:{val}"
                elif val in self.build:
                    text, name = f"the Build Manual's “{self.build[val]}”", "xref:#build"
                else:
                    text, name = "another section", f"xref:{val}"
                tag = b.get_tag_table().lookup(name) or \
                    b.create_tag(name, foreground=BLUE, underline=Pango.Underline.SINGLE)
                b.insert_with_tags(end(), text, tag, *[b.get_tag_table().lookup(t) for t in tags])
        # children of a part are listed at its end, as links
        if s.level == 2:
            kids = []
            i = self.sections.index(s) + 1
            while i < len(self.sections) and self.sections[i].level == 3 and self.sections[i].group == s.group:
                kids.append(self.sections[i])
                i += 1
            if kids:
                b.insert_with_tags_by_name(end(), "\n\nIn this part\n", "h4")
                for k in kids:
                    tag = b.get_tag_table().lookup(f"xref:{k.id}") or \
                        b.create_tag(f"xref:{k.id}", foreground=BLUE, underline=Pango.Underline.SINGLE)
                    b.insert(end(), "  •  ")
                    b.insert_with_tags(end(), k.title, tag)
                    b.insert(end(), "\n")
        self.highlight()
        self.select_in_tree(sid)

    def highlight(self):
        b = self.buf
        q = [w for w in self.search.get_text().split() if w]
        first = None
        for w in q:
            it = b.get_start_iter()
            while True:
                m = it.forward_search(w, Gtk.TextSearchFlags.CASE_INSENSITIVE, None)
                if not m:
                    break
                b.apply_tag_by_name("found", m[0], m[1])
                if first is None or m[0].compare(first) < 0:
                    first = m[0].copy()
                it = m[1]
        if first is not None:
            mark = b.create_mark(None, first, True)
            GLib.idle_add(lambda: self.view.scroll_to_mark(mark, 0.1, True, 0, 0.2) and False)
        else:
            GLib.idle_add(lambda: self.scroller.get_vadjustment().set_value(0) and False)

    def link_at(self, x, y):
        bx, by = self.view.window_to_buffer_coords(Gtk.TextWindowType.WIDGET, int(x), int(y))
        found, it = self.view.get_iter_at_location(bx, by)
        if not found:
            return None
        for t in it.get_tags():
            name = t.props.name or ""
            if name.startswith("xref:"):
                return name[5:]
        return None

    def clicked(self, view, ev):
        if ev.type != Gdk.EventType.BUTTON_RELEASE or ev.button != 1:
            return False
        if self.buf.get_has_selection():
            return False
        sid = self.link_at(ev.x, ev.y)
        if sid == "#build":
            open_path(self.win, helpdoc.BUILD_PDF if os.path.isfile(helpdoc.BUILD_PDF)
                      else helpdoc.BUILD_MANUAL)
        elif sid:
            if self.search.get_text():
                self.search.set_text("")
            GLib.idle_add(lambda: self.show_section(sid) and False)
        return False

    def hover(self, view, ev):
        win = view.get_window(Gtk.TextWindowType.TEXT)
        if win is None:
            return False
        cursor = Gdk.Cursor.new_from_name(view.get_display(), "pointer" if self.link_at(ev.x, ev.y) else "text")
        win.set_cursor(cursor)
        return False

    def set_busy(self, busy):
        pass
