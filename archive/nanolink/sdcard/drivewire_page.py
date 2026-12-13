"""drivewire_page.py -- the window's DriveWire tab: the DriveWire server
(pyDriveWire) that the CoCo Nano reaches over NanoLink -- the NanoLink edition's
Becker port and the ESP32 bridge (docs/nanolink.md) -- its drives, and the
bridge itself.  Not TNFS: that is FujiNet's file server, on the TNFS tab.

    Server   install pyDriveWire, start and stop it (a child of this program,
             behind nanolink.Relay, so a bridge that reboots is taken back
             with nothing to do), its state, and this PC's address for the
             bridge's page
    Drives   the disks in DISKS beside the drive slots: put a disk in a
             drive, eject it, a new blank disk; while the server runs, each
             change goes to it at once.  Save as default keeps the slots for
             the next start.
    Bridge   find it, its state from its own page, open its page, and set its
             WiFi, server and transport.  The WiFi password goes to the
             bridge only: it is never saved here.

Uses the main window (nano_sdcard.Window): conf, log(), message(),
save_conf(), busy.  Only imported by the window, after GTK is loaded.
"""

import os
import threading
import time

import gi
gi.require_version("Gtk", "3.0")
from gi.repository import Gtk, GLib, Gio, Pango  # noqa: E402

import nanolink  # noqa: E402
import sdcore  # noqa: E402

GREY, GREEN, RED, ORANGE = "#77767b", "#26a269", "#c01c28", "#c64600"
MAX_DRIVES = 8


def _heading(text):
    lab = Gtk.Label(xalign=0)
    lab.set_markup(f"<b>{GLib.markup_escape_text(text)}</b>")
    return lab


def _note(markup):
    lab = Gtk.Label(xalign=0, wrap=True)
    lab.set_markup(f"<small>{markup}</small>")
    lab.set_max_width_chars(100)
    return lab


def _button(label, tip, cb):
    b = Gtk.Button(label=label)
    b.set_tooltip_text(tip)
    b.connect("clicked", lambda *_: cb())
    return b


def _esc(s):
    return GLib.markup_escape_text(str(s))


def _bytes(n):
    if n is None:
        return "?"
    if n < 10000:
        return f"{n} bytes"
    if n < 10 * 1024 * 1024:
        return f"{n / 1024:.0f} KB"
    return f"{n / 1024 / 1024:.1f} MB"


class DriveWirePage(Gtk.Box):
    def __init__(self, win):
        super().__init__(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        self.win = win
        st = nanolink.settings(win.conf)
        self.server = None
        self.working = False           # install, start or stop under way
        self.bridge_busy = False
        self.slots = list(st["drives"])
        self._disks = None

        # --- the server -----------------------------------------------------------
        self.pack_start(_heading("DriveWire server"), False, False, 0)
        row = Gtk.Box(spacing=6)
        self.install_btn = _button(
            "Install pyDriveWire",
            "Fetch pyDriveWire (the DriveWire server NanoLink was tested with) and "
            "its Python into ~/.local/share/coconano/nanolink. Needs git and python3.",
            self.install)
        row.pack_start(self.install_btn, False, False, 0)
        self.start_btn = _button(
            "Start server",
            "Start pyDriveWire with the drives below. The bridge connects to this "
            "PC on the port given; it stops when this program closes.", self.start_stop)
        self.start_btn.get_style_context().add_class("suggested-action")
        row.pack_start(self.start_btn, False, False, 0)
        row.pack_start(Gtk.Label(label="Port"), False, False, 0)
        self.port = Gtk.Entry(width_chars=6)
        self.port.set_text(str(st["port"]))
        self.port.set_tooltip_text("The TCP port the bridge connects to: 65504 unless "
                                   "you set another on the bridge")
        self.port.connect("changed", lambda *_: self.save())
        row.pack_start(self.port, False, False, 0)
        self.pack_start(row, False, False, 0)
        self.server_state = Gtk.Label(xalign=0, wrap=True, selectable=True)
        self.pack_start(self.server_state, False, False, 0)

        # --- the drives -----------------------------------------------------------
        self.pack_start(_heading("Drives"), False, False, 0)
        paned = Gtk.Paned(orientation=Gtk.Orientation.HORIZONTAL)
        paned.set_wide_handle(True)
        paned.set_vexpand(True)
        self.pack_start(paned, True, True, 0)

        left = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6, margin_end=6)
        self.disks_title = _heading("Disks in DISKS")
        self.disks_title.set_ellipsize(Pango.EllipsizeMode.START)
        left.pack_start(self.disks_title, False, False, 0)
        # name, abs path, is folder, colour
        self.disk_store = Gtk.TreeStore(str, str, bool, str)
        self.disk_view = Gtk.TreeView(model=self.disk_store)
        cell = Gtk.CellRendererText(ellipsize=Pango.EllipsizeMode.MIDDLE)
        col = Gtk.TreeViewColumn("Disk", cell, text=0, foreground=3)
        col.set_expand(True)
        self.disk_view.append_column(col)
        self.disk_view.set_search_column(0)
        self.disk_view.connect("row-activated", lambda *_: self.put_in())
        self.disk_view.get_selection().connect("changed", lambda *_: self.update_sensitive())
        left.pack_start(self._scrolled(self.disk_view), True, True, 0)
        row = Gtk.Box(spacing=6)
        row.pack_start(_button("Refresh", "List the DISKS folder again", self.load_disks),
                       False, False, 0)
        row.pack_start(_button("New blank disk…",
                               "Make an empty Disk BASIC disk (35 tracks, 157.5 KB) in "
                               "DISKS, and put it in the chosen drive", self.new_disk),
                       False, False, 0)
        left.pack_start(row, False, False, 0)
        paned.pack1(left, True, False)

        right = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6, margin_start=6)
        right.pack_start(_heading("HDB-DOS's drives"), False, False, 0)
        # drive, disk (shown), abs path, colour, state
        self.slot_store = Gtk.ListStore(int, str, str, str, str)
        self.slot_view = Gtk.TreeView(model=self.slot_store)
        for i, (t, idx) in enumerate((("Drive", 0), ("Disk", 1), ("", 4))):
            c = Gtk.CellRendererText()
            if idx == 1:
                c.set_property("ellipsize", Pango.EllipsizeMode.MIDDLE)
            tc = Gtk.TreeViewColumn(t, c, text=idx, foreground=3)
            tc.set_expand(idx == 1)
            self.slot_view.append_column(tc)
        self.slot_view.get_selection().connect("changed", lambda *_: self.update_sensitive())
        right.pack_start(self._scrolled(self.slot_view), True, True, 0)
        row = Gtk.Box(spacing=6)
        self.put_btn = _button("← Put in drive",
                               "Put the disk chosen on the left in the chosen drive "
                               "(double-click a disk does it too)", self.put_in)
        row.pack_start(self.put_btn, False, False, 0)
        self.eject_btn = _button("Eject", "Take the disk out of the chosen drive", self.eject)
        row.pack_start(self.eject_btn, False, False, 0)
        self.more_btn = _button("Add a drive", f"Another drive slot (up to {MAX_DRIVES})",
                                self.add_drive)
        row.pack_start(self.more_btn, False, False, 0)
        self.default_btn = _button("Save as default",
                                   "Start the server with these disks in these drives "
                                   "from now on", self.save_default)
        row.pack_end(self.default_btn, False, False, 0)
        right.pack_start(row, False, False, 0)
        self.slot_note = Gtk.Label(xalign=0, wrap=True)
        right.pack_start(self.slot_note, False, False, 0)
        paned.pack2(right, True, False)

        # --- the bridge -----------------------------------------------------------
        self.pack_start(_heading("The NanoLink bridge"), False, False, 0)
        row = Gtk.Box(spacing=6)
        row.pack_start(Gtk.Label(label="Address"), False, False, 0)
        self.addr = Gtk.Entry(hexpand=True)
        self.addr.set_text(st["bridge"] or "")
        self.addr.set_placeholder_text("the bridge's address on your WiFi; Find looks for it")
        self.addr.connect("changed", lambda *_: self.save())
        self.addr.connect("activate", lambda *_: self.read_bridge())
        row.pack_start(self.addr, True, True, 0)
        self.find_btn = _button("Find", "Look for the bridge on this PC's network "
                                "(and at the address the server last saw it)", self.find)
        row.pack_start(self.find_btn, False, False, 0)
        self.read_btn = _button("Refresh", "Read the bridge's page again", self.read_bridge)
        row.pack_start(self.read_btn, False, False, 0)
        self.open_btn = _button("Open its page", "The bridge's own web page, in the browser",
                                self.open_page)
        row.pack_start(self.open_btn, False, False, 0)
        self.pack_start(row, False, False, 0)
        self.bridge_state = Gtk.Label(xalign=0, wrap=True, selectable=True)
        self.pack_start(self.bridge_state, False, False, 0)

        exp = Gtk.Expander(label="Set the bridge's WiFi, server and transport")
        grid = Gtk.Grid(column_spacing=8, row_spacing=4, margin_top=4)
        self.ssid = Gtk.Entry(hexpand=True, max_length=32)
        self.passwd = Gtk.Entry(hexpand=True, max_length=64, visibility=False)
        self.passwd.set_placeholder_text("blank: keep the one it has. Not saved here")
        self.host = Gtk.Entry(hexpand=True, max_length=63)
        self.host.set_tooltip_text("This PC's address, where the server runs")
        here = _button("This PC", "This PC's address on the network", self.this_pc)
        self.bport = Gtk.Entry(width_chars=6)
        self.transport = Gtk.ComboBoxText()
        self.transport.append("0", "WiFi: TCP to the server")
        self.transport.append("1", "USB: the DevKitC's USB port, 921,600 baud")
        self.transport.set_active_id("0")
        for r, (lab, w) in enumerate((("WiFi network", self.ssid), ("Password", self.passwd),
                                      ("Server", self.host), ("Port", self.bport),
                                      ("Transport", self.transport))):
            grid.attach(Gtk.Label(label=lab, xalign=0), 0, r, 1, 1)
            grid.attach(w, 1, r, 1, 1)
        grid.attach(here, 2, 2, 1, 1)
        self.save_btn = _button("Save to the bridge and restart it",
                                "Send these settings to the bridge's page; it restarts "
                                "with them", self.save_bridge)
        grid.attach(self.save_btn, 1, 5, 1, 1)
        exp.add(grid)
        self.pack_start(exp, False, False, 0)
        self.pack_start(_note(
            "The bridge's page fills these in when it is read. pyDriveWire listens on "
            "every network interface: anything on your network that reaches the port can "
            "read and write the disks, so keep it to a home network. Writes go straight "
            "into the disk files in DISKS."), False, False, 0)

        self.connect("map", lambda *_: self.mapped())
        self.load_slots()
        self.update_server_state()
        GLib.timeout_add_seconds(2, self.tick)

    # --- helpers -----------------------------------------------------------------
    def _scrolled(self, w):
        sw = Gtk.ScrolledWindow()
        sw.set_min_content_height(130)
        sw.add(w)
        return sw

    def log(self, text):
        GLib.idle_add(self.win.log, text)

    def settings(self):
        st = nanolink.settings(self.win.conf)
        try:
            st["port"] = int(self.port.get_text().strip() or nanolink.DEFAULT_PORT)
        except ValueError:
            pass
        st["bridge"] = self.addr.get_text().strip()
        return st

    def save(self):
        if getattr(self.win, "loading", False):
            return
        old = nanolink.settings(self.win.conf)
        st = self.settings()
        st["drives"] = old["drives"]           # only Save as default changes these
        self.win.conf["nanolink"] = st
        try:
            sdcore.save_config(self.win.conf)
        except OSError:
            pass

    def disks_dir(self):
        self.win.save_conf()
        return sdcore.profile_sources(self.win.conf["profiles"]["coco2"], "coco2",
                                      need=("disk",))["disk"]

    def thread(self, work, done):
        def run():
            try:
                r = work()
                GLib.idle_add(done, r, None)
            except Exception as e:     # noqa: BLE001
                GLib.idle_add(done, None, str(e))
        threading.Thread(target=run, daemon=True).start()

    def set_busy(self, busy):
        self.update_sensitive()

    def running(self):
        return self.server is not None and self.server.running

    def update_sensitive(self):
        free = not self.working
        have = nanolink.installed()
        self.install_btn.set_visible(not have)
        self.install_btn.set_sensitive(free)
        self.start_btn.set_sensitive(free and have)
        self.start_btn.set_label("Stop server" if self.running() else "Start server")
        self.port.set_sensitive(free and not self.running())
        disk = self.chosen_disk()
        slot = self.chosen_slot()
        self.put_btn.set_sensitive(free and disk is not None and slot is not None)
        self.eject_btn.set_sensitive(free and slot is not None and bool(self.slots[slot]))
        self.more_btn.set_sensitive(free and len(self.slots) < MAX_DRIVES)
        b = not self.bridge_busy
        for w in (self.find_btn, self.read_btn, self.save_btn):
            w.set_sensitive(b)
        self.open_btn.set_sensitive(bool(self.addr.get_text().strip()))

    def mapped(self):
        self.load_disks()
        if self.addr.get_text().strip() and not self.bridge_busy:
            self.read_bridge(quiet=True)

    def tick(self):
        self.update_server_state()
        return True

    # --- the server -----------------------------------------------------------------
    def install(self):
        if self.working:
            return
        self.working = True
        self.update_sensitive()
        self.win.reveal_log()
        self.server_state.set_markup("<small>installing pyDriveWire…</small>")

        def done(_r, err):
            self.working = False
            if err:
                self.win.log(f"DriveWire: {err}")
                self.win.message(Gtk.MessageType.ERROR, "pyDriveWire was not installed.", err)
            else:
                self.win.log("DriveWire: pyDriveWire is installed")
            self.update_server_state()
        self.thread(lambda: nanolink.install(log=self.log), done)

    def start_stop(self):
        if self.working:
            return
        self.save()
        self.working = True
        self.update_sensitive()
        if self.running():
            srv, self.server = self.server, None
            self.server_state.set_markup("<small>stopping…</small>")

            def done(_r, err):
                self.working = False
                self.win.log("DriveWire: the server is stopped")
                self.update_server_state()
            self.thread(srv.stop, done)
            return
        st = self.settings()
        srv = nanolink.Server(port=st["port"], log=self.log)
        slots = list(self.slots)
        self.server_state.set_markup("<small>starting pyDriveWire…</small>")
        self.win.reveal_log()

        def done(_r, err):
            self.working = False
            if err:
                self.win.log(f"DriveWire: {err}")
                self.win.message(Gtk.MessageType.ERROR, "The server did not start.", err)
            else:
                self.server = srv
                self.load_slots()
            self.update_server_state()
        self.thread(lambda: srv.start(drives=slots), done)

    def update_server_state(self):
        self.update_sensitive()
        if self.working:
            return
        if not nanolink.installed():
            self.server_state.set_markup(
                "<small>pyDriveWire is not installed: <b>Install pyDriveWire</b> fetches "
                "it (once).</small>")
            return
        if time.monotonic() - getattr(self, "_addr_at", -99) > 30:
            self._addrs, self._addr_at = nanolink.local_addresses(), time.monotonic()
        addrs = self._addrs
        where = ", ".join(addrs) or "this PC's address"
        if not self.running():
            if self.server is not None:          # it stopped by itself
                self.server.stop()
                self.server = None
                self.load_slots()
            self.server_state.set_markup(
                f"<small><span foreground='{GREY}'>Stopped.</span> When it runs, the "
                f"bridge's server is <b>{_esc(where)}</b>, port "
                f"<b>{_esc(self.port.get_text().strip() or nanolink.DEFAULT_PORT)}</b>."
                "</small>")
            return
        s = self.server.status()
        if s["connected"]:
            since = time.strftime("%H:%M:%S", time.localtime(s["since"])) if s["since"] else ""
            link = (f"<span foreground='{GREEN}'>The bridge is connected</span> from "
                    f"{_esc(s['bridge'])} since {since}: {_bytes(s['to_server'])} from it, "
                    f"{_bytes(s['from_server'])} to it")
            if s["connections"] > 1:
                link += f" ({s['connections']} connections taken, the newest kept)"
        else:
            link = (f"<span foreground='{ORANGE}'>Waiting for the bridge</span>"
                    + (f" (last seen at {_esc(s['bridge'])})" if s["bridge"] else ""))
        self.server_state.set_markup(
            f"<small><b>Running</b> on port <b>{s['port']}</b>: give the bridge "
            f"<b>{_esc(where)}</b>. {link}.</small>")

    # --- the disks and the drives -------------------------------------------------------
    def load_disks(self):
        try:
            top = self.disks_dir()
        except OSError as e:
            self.win.log(f"DriveWire: no DISKS folder: {e}")
            return
        self._disks = top
        self.disks_title.set_markup(f"<b>Disks in</b> {_esc(top)}")
        chosen = self.chosen_disk()
        expanded = set()
        self.disk_view.map_expanded_rows(lambda tv, p: expanded.add(self.disk_store[p][1]))
        self.disk_store.clear()
        parents = {"": None}
        for rel in nanolink.disk_files(top):
            parts = rel.split("/")
            for n in range(1, len(parts)):
                d = "/".join(parts[:n])
                if d not in parents:
                    parents[d] = self.disk_store.append(
                        parents["/".join(parts[:n - 1])],
                        [parts[n - 1], os.path.join(top, *parts[:n]), True, GREY])
            self.disk_store.append(parents["/".join(parts[:-1])],
                                   [parts[-1], os.path.join(top, *parts), False, None])
        sel = self.disk_view.get_selection()

        def again(model, path, it):
            if model[it][1] in expanded:
                self.disk_view.expand_row(path, False)
            if model[it][1] == chosen:
                self.disk_view.expand_to_path(path)
                sel.select_path(path)
        self.disk_store.foreach(again)
        self.load_slots()

    def shown(self, path):
        if not path:
            return ""
        top = self._disks
        if top and os.path.abspath(path).startswith(os.path.abspath(top) + os.sep):
            return "DISKS/" + os.path.relpath(path, top).replace(os.sep, "/")
        return path

    def load_slots(self):
        chosen = self.chosen_slot()
        live = self.server.drives if self.running() else None
        self.slot_store.clear()
        for n, path in enumerate(self.slots):
            if not path:
                state, colour = "empty", GREY
            elif not os.path.isfile(path):
                state, colour = "missing", RED
            elif live is None:
                state, colour = "", None
            elif live.get(n) == os.path.abspath(path):
                state, colour = "in", GREEN
            else:
                state, colour = "not in", ORANGE
            self.slot_store.append([n, self.shown(path) or "—", path, colour, state])
        if chosen is not None and chosen < len(self.slots):
            self.slot_view.get_selection().select_path(Gtk.TreePath(chosen))
        elif self.slots:
            self.slot_view.get_selection().select_path(Gtk.TreePath(0))
        saved = nanolink.settings(self.win.conf)["drives"]
        notes = []
        if not self.slots[0] and any(self.slots[1:]):
            notes.append(f"<span foreground='{RED}'>Drive 0 is empty</span>: HDB-DOS "
                         "reaches every drive through drive 0's, so with it empty the "
                         "others do not answer either.")
        if [p for p in self.slots] != (saved + [""] * len(self.slots))[:len(self.slots)]:
            notes.append("Not the default: <b>Save as default</b> keeps these for the "
                         "next start.")
        notes.append("HDB-DOS's <tt>DRIVE 1</tt> is drive 1. A disk in two drives at "
                     "once is written through both: keep each disk in one.")
        self.slot_note.set_markup("<small>" + " ".join(notes) + "</small>")
        self.update_sensitive()

    def chosen_disk(self):
        model, it = self.disk_view.get_selection().get_selected()
        if it is None or model[it][2]:
            return None
        return model[it][1]

    def chosen_slot(self):
        model, it = self.slot_view.get_selection().get_selected()
        return None if it is None else model[it][0]

    def put_in(self, path=None, slot=None):
        path = path or self.chosen_disk()
        slot = self.chosen_slot() if slot is None else slot
        if path is None or slot is None:
            return
        for n, p in enumerate(self.slots):
            if n != slot and p and os.path.abspath(p) == os.path.abspath(path):
                if self.win.message(
                        Gtk.MessageType.QUESTION,
                        f"{os.path.basename(path)} is in drive {n} already.",
                        "Two drives writing one file can spoil it. Put it in "
                        f"drive {slot} as well?", Gtk.ButtonsType.YES_NO) != Gtk.ResponseType.YES:
                    return
        self.slots[slot] = path
        self.apply(slot)

    def eject(self):
        slot = self.chosen_slot()
        if slot is None:
            return
        self.slots[slot] = ""
        self.apply(slot)

    def apply(self, slot):
        """Into the running server at once; otherwise only the setup."""
        if not self.running():
            self.load_slots()
            return
        srv, path = self.server, self.slots[slot]

        def work():
            return srv.insert(slot, path) if path else srv.eject(slot)

        def done(r, err):
            if err:
                self.win.log(f"DriveWire: drive {slot}: {err}")
            elif not r[0]:
                self.win.log(f"DriveWire: drive {slot}: {r[1]}")
                self.win.message(Gtk.MessageType.ERROR, f"Drive {slot} did not take it.", r[1])
            else:
                self.win.log(f"DriveWire: drive {slot}: " +
                             (self.shown(path) if path else "ejected"))
            self.load_slots()
        self.thread(work, done)

    def add_drive(self):
        if len(self.slots) < MAX_DRIVES:
            self.slots.append("")
            self.load_slots()
            self.slot_view.get_selection().select_path(Gtk.TreePath(len(self.slots) - 1))

    def save_default(self):
        st = self.settings()
        st["drives"] = list(self.slots)
        self.win.conf["nanolink"] = st
        try:
            sdcore.save_config(self.win.conf)
        except OSError as e:
            self.win.message(Gtk.MessageType.ERROR, "Not saved", str(e))
        self.win.log("DriveWire: the drives are saved as the default")
        self.load_slots()

    def new_disk(self):
        top = self._disks
        if not top:
            return
        n = 1
        while os.path.exists(os.path.join(top, f"DWDISK{n:02d}.DSK")):
            n += 1
        d = Gtk.Dialog(title="New blank disk", transient_for=self.win, modal=True)
        d.add_buttons("Cancel", Gtk.ResponseType.CANCEL, "Make it", Gtk.ResponseType.OK)
        d.set_default_response(Gtk.ResponseType.OK)
        box = d.get_content_area()
        box.set_spacing(6)
        box.set_margin_start(12)
        box.set_margin_end(12)
        box.pack_start(Gtk.Label(label="A blank Disk BASIC disk in DISKS, named:", xalign=0),
                       False, False, 0)
        e = Gtk.Entry(activates_default=True)
        e.set_text(f"DWDISK{n:02d}.DSK")
        box.pack_start(e, False, False, 0)
        d.show_all()
        r = d.run()
        name = e.get_text().strip()
        d.destroy()
        if r != Gtk.ResponseType.OK or not name:
            return
        if "/" in name or "\\" in name or name.startswith("."):
            self.win.message(Gtk.MessageType.ERROR, f"“{name}” cannot be a name.")
            return
        if not name.lower().endswith(".dsk"):
            name += ".DSK"
        path = os.path.join(top, name)
        if os.path.exists(path):
            self.win.message(Gtk.MessageType.ERROR, f"{name} is there already.")
            return
        import capture
        with open(path, "wb") as f:
            f.write(capture.blank_disk())
        self.win.log(f"DriveWire: made the blank disk {path}")
        self.load_disks()
        if self.chosen_slot() is not None:
            self.put_in(path)

    # --- the bridge ---------------------------------------------------------------------
    def bridge_addr(self):
        return self.addr.get_text().strip()

    def find(self):
        if self.bridge_busy:
            return
        self.bridge_busy = True
        self.update_sensitive()
        self.bridge_state.set_markup("<small>looking on this PC's network…</small>")
        hints = [self.bridge_addr()]
        if self.running() and self.server.status()["bridge"]:
            hints.insert(0, self.server.status()["bridge"])

        def done(found, err):
            self.bridge_busy = False
            self.update_sensitive()
            if err or not found:
                self.bridge_state.set_markup(
                    f"<small><span foreground='{RED}'>No bridge found</span>"
                    f"{': ' + _esc(err) if err else ''}. Is it on, and on the same "
                    "network? With no WiFi set it has a network of its own, "
                    "NanoLink-XXXX (password nanolink): join it, then Find "
                    "again (it is 192.168.4.1 there).</small>")
                return
            self.addr.set_text(found[0])
            self.win.log("NanoLink: found the bridge at " + ", ".join(found))
            self.read_bridge()
        self.thread(lambda: nanolink.find_bridges(hints), done)

    def read_bridge(self, quiet=False):
        addr = self.bridge_addr()
        if not addr or self.bridge_busy:
            return
        self.bridge_busy = True
        self.update_sensitive()

        def done(p, err):
            self.bridge_busy = False
            self.update_sensitive()
            if err:
                self.bridge_state.set_markup(
                    f"<small><span foreground='{RED}'>{_esc(err)}</span></small>")
                return
            colour = GREEN if p["server"] == "connected" else ORANGE
            self.bridge_state.set_markup(
                f"<small>WiFi <b>{_esc(p['network'])}</b>, address {_esc(p['address'])}. "
                f"Server: <span foreground='{colour}'><b>{_esc(p['server'])}</b></span>"
                f" ({_esc(p['host'])}:{_esc(p['port'])}). {_bytes(p['to_server'])} to "
                f"the server, {_bytes(p['from_server'])} from it.</small>")
            # the form shows what it has, unless it is being typed into
            if not self.ssid.has_focus():
                self.ssid.set_text(p["ssid"])
            if not self.host.has_focus():
                self.host.set_text(p["host"])
            if not self.bport.has_focus():
                self.bport.set_text(p["port"])
            self.transport.set_active_id(str(p["transport"]))
        self.thread(lambda: nanolink.bridge_status(addr), done)

    def open_page(self):
        addr = self.bridge_addr()
        if not addr:
            return
        try:
            Gio.AppInfo.launch_default_for_uri(
                addr if addr.startswith("http") else f"http://{addr}/", None)
        except GLib.Error as e:
            self.win.message(Gtk.MessageType.ERROR, "Could not open the page", str(e))

    def this_pc(self):
        a = nanolink.local_addresses()
        if a:
            self.host.set_text(a[0])
        if not self.bport.get_text().strip():
            self.bport.set_text(self.port.get_text().strip() or str(nanolink.DEFAULT_PORT))

    def save_bridge(self):
        addr = self.bridge_addr()
        if not addr:
            self.win.message(Gtk.MessageType.INFO, "Which bridge?",
                             "Type its address, or press Find.")
            return
        try:
            port = int(self.bport.get_text().strip() or nanolink.DEFAULT_PORT)
        except ValueError:
            self.win.message(Gtk.MessageType.ERROR, "The port is a number.")
            return
        ssid, pw, host = self.ssid.get_text(), self.passwd.get_text(), self.host.get_text().strip()
        usb = self.transport.get_active_id() == "1"
        if not ssid or not host:
            self.win.message(Gtk.MessageType.ERROR, "The WiFi network and the server are needed.")
            return
        if self.win.message(
                Gtk.MessageType.QUESTION, f"Send these settings to the bridge at {addr}?",
                f"WiFi {ssid}{', a new password' if pw else ', its password kept'}; server "
                f"{host}:{port}; {'USB' if usb else 'WiFi'}. It restarts with them; a wrong "
                "WiFi brings up its own network, NanoLink-XXXX, after 30 seconds."
                + (" On USB, DriveWire goes over its USB port to a server run with "
                   "nanolink-server.sh --usb; its page stays on your WiFi." if usb else ""),
                Gtk.ButtonsType.YES_NO) != Gtk.ResponseType.YES:
            return
        self.bridge_busy = True
        self.update_sensitive()

        def done(_r, err):
            self.bridge_busy = False
            self.passwd.set_text("")            # never kept
            self.update_sensitive()
            if err:
                self.win.message(Gtk.MessageType.ERROR, "The bridge did not take them.", err)
                return
            self.win.log(f"NanoLink: the bridge at {addr} is restarting with its new settings")
            self.bridge_state.set_markup("<small>restarting with the new settings…</small>")
            GLib.timeout_add_seconds(8, lambda: (self.read_bridge(quiet=True), False)[1])
        self.thread(lambda: nanolink.bridge_save(addr, ssid, pw, host, port, int(usb)), done)

    def closing(self):
        if self.server is not None:
            self.server.stop()
            self.server = None
