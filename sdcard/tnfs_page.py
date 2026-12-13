"""tnfs_page.py -- the window's TNFS tab: the disks in the profile's DISKS
folder beside a TNFS server's folders, to choose what the FujiNet sees.

    left:   every file in DISKS (and its folders, DISKS/TNFS among them)
    right:  the server, one folder at a time; that folder is where a send goes
    below:  the one-way syncs, from the server into DISKS/TNFS and back

Every server call runs in a thread on a session of its own (mount, the
work, umount), so a server that goes away costs one failed call, not a
stuck window.  Before anything is copied the files at the other end are
looked at: the same bytes are skipped, and the ones that differ are asked
about (a file here that is replaced is kept as NAME~).  Deletes on the
server are files and empty folders only, after asking.

Uses the main window (nano_sdcard.Window): conf, log(), message(),
set_busy(), busy, cancel_flag, set_progress(), reveal_log(), save_conf(),
rescan().  Only imported by the window, after GTK is loaded.
"""

import os
import threading
import time

import gi
gi.require_version("Gtk", "3.0")
from gi.repository import Gtk, GLib, Pango  # noqa: E402

import sdcore  # noqa: E402
import tnfs  # noqa: E402

GREY = "#77767b"


def _heading(text):
    lab = Gtk.Label(xalign=0)
    lab.set_markup(f"<b>{GLib.markup_escape_text(text)}</b>")
    return lab


def _note(markup):
    lab = Gtk.Label(xalign=0, wrap=True)
    lab.set_markup(f"<small>{markup}</small>")
    lab.set_max_width_chars(90)
    return lab


def _size(n):
    if n < 1024:
        return f"{n} B"
    if n < 1024 * 1024:
        return f"{n / 1024:.1f} KB"
    return f"{n / 1024 / 1024:.1f} MB"


def _when(t):
    return time.strftime("%Y-%m-%d %H:%M", time.localtime(t)) if t else ""


def _button(label, tip, cb):
    b = Gtk.Button(label=label)
    b.set_tooltip_text(tip)
    b.connect("clicked", lambda *_: cb())
    return b


class TNFSPage(Gtk.Box):
    def __init__(self, win):
        super().__init__(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        self.win = win
        self.working = False            # a quick server call (a listing) is out
        self.cwd = tnfs.settings(win.conf).get("browse") or "/"
        self.listed = False
        ts = tnfs.settings(win.conf)

        # --- the server ------------------------------------------------------
        self.pack_start(_heading("TNFS server"), False, False, 0)
        row = Gtk.Box(spacing=6)
        row.pack_start(Gtk.Label(label="Server"), False, False, 0)
        self.host = Gtk.Entry()
        self.host.set_text(ts["host"] or "")
        self.host.set_placeholder_text("tnfs.example.org, or the address of yours")
        self.host.set_tooltip_text("The TNFS server the FujiNet mounts disks from")
        self.host.set_hexpand(True)
        row.pack_start(self.host, True, True, 0)
        row.pack_start(Gtk.Label(label="Port"), False, False, 0)
        self.port = Gtk.Entry(width_chars=6)
        self.port.set_text(str(ts["port"] or tnfs.DEFAULT_PORT))
        self.port.set_tooltip_text(f"UDP port, {tnfs.DEFAULT_PORT} unless the server says")
        row.pack_start(self.port, False, False, 0)
        self.local_btn = _button(
            "This computer", "This computer's own TNFS server (the Servers tab starts "
            "and stops it): 127.0.0.1, port 16384", self.use_local)
        row.pack_start(self.local_btn, False, False, 0)
        self.connect_btn = _button("Connect", "List the server's folders", self.go_home)
        self.connect_btn.get_style_context().add_class("suggested-action")
        row.pack_start(self.connect_btn, False, False, 0)
        for e in (self.host, self.port):
            e.connect("changed", lambda *_: self.save())
        self.host.connect("activate", lambda *_: self.go_home())
        self.pack_start(row, False, False, 0)

        # --- the two lists, side by side ----------------------------------------
        paned = Gtk.Paned(orientation=Gtk.Orientation.HORIZONTAL)
        paned.set_wide_handle(True)
        paned.set_vexpand(True)
        self.pack_start(paned, True, True, 0)

        # left: the DISKS folder.  name, size, date, abs path, is folder, colour
        left = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6, margin_end=6)
        head = Gtk.Box(spacing=6)
        self.local_title = _heading("On this computer: DISKS")
        head.pack_start(self.local_title, False, False, 0)
        left.pack_start(head, False, False, 0)
        self.local_store = Gtk.TreeStore(str, str, str, str, bool, str)
        self.local_view = self._tree(self.local_store, ("Name", "Size", "Changed"))
        self.local_view.get_selection().connect("changed", lambda *_: self.update_labels())
        left.pack_start(self._scrolled(self.local_view), True, True, 0)
        row = Gtk.Box(spacing=6)
        self.send_btn = _button(
            "Send to server →",
            "Copy the chosen files (a folder: all of it, as a folder) into the server "
            "folder shown on the right. One already there with the same bytes is "
            "skipped; one that differs is asked about.", self.send)
        self.send_btn.get_style_context().add_class("suggested-action")
        row.pack_start(self.send_btn, False, False, 0)
        row.pack_start(_button("Refresh", "List the DISKS folder again",
                               self.load_local), False, False, 0)
        row.pack_start(_button("Open", "Open the DISKS folder in the file manager",
                               self.open_disks), False, False, 0)
        left.pack_start(row, False, False, 0)
        self.get_to = Gtk.Label(xalign=0, ellipsize=Pango.EllipsizeMode.MIDDLE)
        left.pack_start(self.get_to, False, False, 0)
        paned.pack1(left, True, False)

        # right: the server.  name, size, date, server path, is folder, colour
        right = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6, margin_start=6)
        head = Gtk.Box(spacing=6)
        head.pack_start(_heading("On the server"), False, False, 0)
        self.up_btn = _button("Up", "The folder above", self.go_up)
        head.pack_end(self.up_btn, False, False, 0)
        right.pack_start(head, False, False, 0)
        self.path_label = Gtk.Label(xalign=0, ellipsize=Pango.EllipsizeMode.START)
        self.path_label.set_selectable(True)
        right.pack_start(self.path_label, False, False, 0)
        self.remote_store = Gtk.ListStore(str, str, str, str, bool, str)
        self.remote_view = self._tree(self.remote_store, ("Name", "Size", "Changed"))
        self.remote_view.connect("row-activated", self.remote_activated)
        self.remote_view.get_selection().connect("changed", lambda *_: self.update_sensitive())
        right.pack_start(self._scrolled(self.remote_view), True, True, 0)
        row = Gtk.Box(spacing=6)
        self.get_btn = _button(
            "← Get",
            "Copy the chosen server files (a folder: all of it) into the DISKS folder "
            "named below the left-hand list. A file here that differs is asked about, "
            "and kept as NAME~ if replaced.", self.get)
        row.pack_start(self.get_btn, False, False, 0)
        self.mkdir_btn = _button("New folder…", "Make a folder in this server folder",
                                 self.new_folder)
        row.pack_start(self.mkdir_btn, False, False, 0)
        self.rename_btn = _button("Rename…", "Rename the chosen file or folder",
                                  self.rename)
        row.pack_start(self.rename_btn, False, False, 0)
        self.delete_btn = _button("Delete…", "Delete the chosen files, and folders "
                                  "that are empty, from the server (asks first)",
                                  self.delete)
        row.pack_start(self.delete_btn, False, False, 0)
        self.reload_btn = _button("Refresh", "List this server folder again",
                                  lambda: self.list_remote(self.cwd))
        row.pack_end(self.reload_btn, False, False, 0)
        right.pack_start(row, False, False, 0)
        self.remote_state = Gtk.Label(xalign=0, wrap=True)
        right.pack_start(self.remote_state, False, False, 0)
        paned.pack2(right, True, False)

        # --- the syncs ---------------------------------------------------------
        self.pack_start(_heading("Sync"), False, False, 0)
        grid = Gtk.Grid(column_spacing=8, row_spacing=4)
        self.path = Gtk.Entry(hexpand=True)
        self.path.set_text(ts["path"] or "/")
        self.path.set_tooltip_text("The server folder whose disks are synced, e.g. /coco "
                                   "(its folders too, four deep)")
        here = _button("This folder", "Sync the server folder shown above",
                       lambda: self.path.set_text(self.cwd))
        self.folder = Gtk.Entry(hexpand=True)
        self.folder.set_text(ts["folder"] or tnfs.DEFAULT_FOLDER)
        self.folder.set_tooltip_text("The folder in your DISKS folder they go into")
        grid.attach(Gtk.Label(label="Server folder", xalign=0), 0, 0, 1, 1)
        grid.attach(self.path, 1, 0, 1, 1)
        grid.attach(here, 2, 0, 1, 1)
        grid.attach(Gtk.Label(label="Into DISKS/", xalign=0), 0, 1, 1, 1)
        grid.attach(self.folder, 1, 1, 1, 1)
        for e in (self.path, self.folder):
            e.connect("changed", lambda *_: self.save())
        self.pack_start(grid, False, False, 0)
        row = Gtk.Box(spacing=8)
        self.pull_btn = _button(
            "Sync from TNFS",
            "Copy the server's .DSK disks that are new or changed there into "
            "DISKS/TNFS on this computer; the next transfer puts them on the card. "
            "Nothing is deleted, and a disk changed here (saved to on the CoCo) is "
            "never overwritten.", self.pull)
        row.pack_start(self.pull_btn, False, False, 0)
        self.push_btn = _button(
            "Sync to TNFS",
            "Send back to the server the disks in DISKS/TNFS that the CoCo saved to "
            "since they came from it, each to where it came from, so the FujiNet sees "
            "the saves. Only if the server's copy has not changed meanwhile; nothing "
            "on the server is deleted.", self.push)
        row.pack_start(self.push_btn, False, False, 0)
        self.pack_start(row, False, False, 0)
        self.pack_start(_note(
            "<b>Sync from</b> brings disks in (one way: new and changed on the server, "
            "no deletes, yours never overwritten). <b>Sync to</b> sends back the ones "
            "the CoCo saved to. To put other disks on the server, choose them on the "
            "left, open a folder on the right, and <b>Send</b>."), False, False, 0)

        self.connect("map", lambda *_: self.mapped())
        self.update_labels()

    # --- widgets -------------------------------------------------------------
    def _tree(self, store, titles):
        tv = Gtk.TreeView(model=store)
        tv.get_selection().set_mode(Gtk.SelectionMode.MULTIPLE)
        tv.set_rubber_banding(True)
        for i, t in enumerate(titles):
            cell = Gtk.CellRendererText()
            if i == 0:
                cell.set_property("ellipsize", Pango.EllipsizeMode.MIDDLE)
            c = Gtk.TreeViewColumn(t, cell, text=i, foreground=5)
            c.set_resizable(True)
            c.set_expand(i == 0)
            if i == 0:
                c.set_min_width(140)
            tv.append_column(c)
        tv.set_search_column(0)
        return tv

    def _scrolled(self, w):
        sw = Gtk.ScrolledWindow()
        sw.set_min_content_height(160)
        sw.add(w)
        return sw

    # --- settings ---------------------------------------------------------------
    def settings(self):
        ts = tnfs.settings(self.win.conf)
        ts["host"] = self.host.get_text().strip()
        try:
            ts["port"] = int(self.port.get_text().strip() or tnfs.DEFAULT_PORT)
        except ValueError:
            pass
        ts["path"] = self.path.get_text().strip() or "/"
        ts["folder"] = self.folder.get_text().strip() or tnfs.DEFAULT_FOLDER
        ts["browse"] = self.cwd
        return ts

    def save(self):
        if getattr(self.win, "loading", False):
            return
        self.win.conf["tnfs"] = self.settings()
        try:
            sdcore.save_config(self.win.conf)
        except OSError:
            pass

    def disks_dir(self):
        """The profile's DISKS folder (the CoCos share the CoCo 2's)."""
        self.win.save_conf()
        return sdcore.profile_sources(self.win.conf["profiles"]["coco2"], "coco2",
                                      need=("disk",))["disk"]

    def client(self, ts=None):
        ts = ts or self.settings()
        return tnfs.Client(ts["host"], ts["port"], ts.get("mount") or "/",
                           ts.get("user") or "", ts.get("password") or "")

    # --- state --------------------------------------------------------------
    def set_busy(self, busy):
        self.update_sensitive()

    def use_local(self):
        """This computer's TNFS server, listed.  tnfsd listens on IPv4 alone,
        so 127.0.0.1 rather than localhost."""
        self.host.set_text("127.0.0.1")
        self.port.set_text(str(tnfs.DEFAULT_PORT))
        self.go_home()

    def update_sensitive(self):
        free = not self.win.busy and not self.working
        online = free and self.listed
        chosen = self.remote_chosen()
        for w in (self.host, self.port, self.connect_btn, self.local_btn, self.path, self.folder,
                  self.pull_btn, self.push_btn):
            w.set_sensitive(free)
        self.send_btn.set_sensitive(online and bool(self.local_chosen_rows()))
        self.get_btn.set_sensitive(online and bool(chosen))
        self.delete_btn.set_sensitive(online and bool(chosen))
        self.rename_btn.set_sensitive(online and len(chosen) == 1)
        self.mkdir_btn.set_sensitive(online)
        self.reload_btn.set_sensitive(free and bool(self.host.get_text().strip()))
        self.up_btn.set_sensitive(online and self.cwd != "/")

    def update_labels(self):
        self.path_label.set_markup(
            f"<small>Sends go to</small> <b>{GLib.markup_escape_text(self.cwd)}</b>")
        target = self.get_target()
        if target is not None:
            try:
                rel = os.path.relpath(target, self.disks_dir_quiet() or target)
            except ValueError:
                rel = target
            shown = "DISKS" if rel in (".", "") else "DISKS/" + rel.replace(os.sep, "/")
            self.get_to.set_markup(f"<small>Gets go to</small> <b>{GLib.markup_escape_text(shown)}</b>"
                                   "<small>: choose a folder here to change it</small>")
        self.update_sensitive()

    def disks_dir_quiet(self):
        return getattr(self, "_disks", None)

    def mapped(self):
        self.load_local()
        if not self.listed and self.host.get_text().strip() and not self.win.busy:
            self.list_remote(self.cwd, quiet=True)

    # --- the DISKS folder -----------------------------------------------------
    def load_local(self):
        try:
            top = self.disks_dir()
        except OSError as e:
            self.win.log(f"TNFS: no DISKS folder: {e}")
            return
        self._disks = top
        self.local_title.set_markup(
            f"<b>On this computer:</b> {GLib.markup_escape_text(top)}")
        self.local_title.set_ellipsize(Pango.EllipsizeMode.START)
        # what was open and chosen stays so: this runs each time the tab shows
        expanded = set()
        self.local_view.map_expanded_rows(
            lambda tv, path: expanded.add(self.local_store[path][3]))
        chosen = {p for p, _ in self.local_chosen_rows()}
        self.local_store.clear()
        parents = {"": None}
        for rel in tnfs.local_files(top):
            parts = rel.split("/")
            for n in range(1, len(parts)):
                d = "/".join(parts[:n])
                if d not in parents:
                    parents[d] = self.local_store.append(
                        parents["/".join(parts[:n - 1])],
                        [parts[n - 1], "", "", os.path.join(top, *parts[:n]), True, GREY])
            full = os.path.join(top, *parts)
            try:
                st = os.stat(full)
            except OSError:
                continue
            self.local_store.append(parents["/".join(parts[:-1])],
                                    [parts[-1], _size(st.st_size), _when(st.st_mtime),
                                     full, False, None])
        # folders with nothing in them are folders to get into, too
        for d, dirs, _ in os.walk(top):
            dirs[:] = sorted(x for x in dirs if not x.startswith("."))
            for x in dirs:
                rel = os.path.relpath(os.path.join(d, x), top).replace(os.sep, "/")
                if rel not in parents:
                    parent = rel.rpartition("/")[0]
                    if parent in parents:
                        parents[rel] = self.local_store.append(
                            parents[parent], [x, "", "", os.path.join(d, x), True, GREY])

        def reopen(model, path, it):
            if model[it][3] in expanded:
                self.local_view.expand_row(path, False)
        self.local_store.foreach(reopen)
        sel = self.local_view.get_selection()
        self.local_store.foreach(
            lambda model, path, it: sel.select_path(path) if model[it][3] in chosen else None)
        self.update_labels()

    def local_chosen_rows(self):
        model, paths = self.local_view.get_selection().get_selected_rows()
        return [(model[p][3], model[p][4]) for p in paths]

    def get_target(self):
        """The DISKS folder a get goes into: the chosen folder here, the
        folder of the chosen file, or DISKS itself."""
        top = self.disks_dir_quiet()
        if top is None:
            return None
        for path, is_dir in self.local_chosen_rows():
            return path if is_dir else os.path.dirname(path)
        return top

    def open_disks(self):
        import ui_pages
        top = self.disks_dir_quiet()
        if top:
            ui_pages.open_path(self.win, top)

    # --- the server -----------------------------------------------------------
    def remote_chosen(self):
        model, paths = self.remote_view.get_selection().get_selected_rows()
        return [(model[p][0], model[p][3], model[p][4]) for p in paths]

    def call(self, work, done, long=False, what=""):
        """Run work(client) in a thread on a session of its own, then
        done(result, error) here.  A long one (copies, syncs) holds the whole
        window, and the window's Cancel stops it."""
        ts = self.settings()
        if not ts["host"]:
            self.win.message(Gtk.MessageType.INFO, "No TNFS server set.",
                             "Type the server's name or address first.")
            return
        if self.win.busy or self.working:
            return
        self.save()
        if long:
            self.win.reveal_log()
            self.win.cancel_flag = False
            self.win.set_busy(True)
            if what:
                self.win.set_progress(0.0, what)
        else:
            self.working = True
            self.update_sensitive()

        def run():
            try:
                with self.client(ts) as c:
                    r = work(c)
                GLib.idle_add(finish, r, None)
            except Exception as e:     # noqa: BLE001
                GLib.idle_add(finish, None, str(e))

        def finish(r, err):
            if long:
                self.win.set_busy(False)
            else:
                self.working = False
            self.update_sensitive()
            done(r, err)
        threading.Thread(target=run, daemon=True).start()

    def cancelled(self):
        return self.win.cancel_flag

    def failed(self, what, err):
        self.win.log(f"TNFS: {what}: {err}")
        if err != "cancelled":
            self.win.message(Gtk.MessageType.ERROR, f"TNFS: {what}", err)

    def go_home(self):
        self.list_remote(self.cwd if self.listed else (self.cwd or "/"))

    def go_up(self):
        self.list_remote(self.cwd.rstrip("/").rpartition("/")[0] or "/")

    def remote_activated(self, view, path, col):
        row = self.remote_store[path]
        if row[4]:
            self.list_remote(row[3])

    def list_remote(self, path, quiet=False, select=None):
        path = path or "/"
        self.remote_state.set_markup(f"<small>listing {GLib.markup_escape_text(path)}…</small>")

        def done(entries, err):
            if err:
                self.remote_state.set_markup(
                    f"<small><span foreground='#c01c28'>{GLib.markup_escape_text(err)}"
                    "</span></small>")
                if path != "/" and not self.listed:
                    # the folder remembered from last time may be gone
                    self.cwd = "/"
                    self.list_remote("/", quiet)
                elif not quiet:
                    self.failed(f"listing {path}", err)
                return
            self.cwd = path
            self.listed = True
            self.save()
            self.remote_store.clear()
            for name, st in entries:
                full = tnfs._join(path, name)
                if st.is_dir:
                    self.remote_store.append([name + "/", "", _when(st.mtime), full, True, None])
                else:
                    it = self.remote_store.append([name, _size(st.size), _when(st.mtime),
                                                   full, False, None])
                    if select and name in select:
                        self.remote_view.get_selection().select_iter(it)
            n_dirs = sum(1 for _, st in entries if st.is_dir)
            self.remote_state.set_markup(
                f"<small>{n_dirs} folders, {len(entries) - n_dirs} files. "
                "Double-click a folder to open it.</small>")
            self.update_labels()
        self.call(lambda c: c.entries(path), done)

    # --- copying --------------------------------------------------------------
    def send(self):
        rows = self.local_chosen_rows()
        pairs = []
        for path, is_dir in rows:
            if is_dir:
                base = os.path.dirname(path)
                for rel in tnfs.local_files(path):
                    full = os.path.join(path, *rel.split("/"))
                    pairs.append((full, tnfs._join(
                        self.cwd, os.path.relpath(full, base).replace(os.sep, "/"))))
            else:
                pairs.append((path, tnfs._join(self.cwd, os.path.basename(path))))
        seen, uniq = set(), []
        for p in pairs:                 # a folder and a file in it both chosen
            if p[1] not in seen:
                seen.add(p[1])
                uniq.append(p)
        if not uniq:
            return
        self.copy("send", uniq)

    def get(self):
        target = self.get_target()
        if target is None:
            return
        chosen = self.remote_chosen()

        def expand(c):
            pairs = []

            def walk(rpath, local):
                for name, st in c.entries(rpath):
                    if self.cancelled():
                        raise tnfs.TNFSError("cancelled")
                    safe = tnfs._safe_name(name)
                    if safe is None:
                        continue
                    if st.is_dir:
                        walk(tnfs._join(rpath, name), os.path.join(local, safe))
                    else:
                        pairs.append((tnfs._join(rpath, name), os.path.join(local, safe)))
            for name, rpath, is_dir in chosen:
                safe = tnfs._safe_name(name.rstrip("/"))
                if safe is None:
                    continue
                if is_dir:
                    walk(rpath, os.path.join(target, safe))
                else:
                    pairs.append((rpath, os.path.join(target, safe)))
            return pairs
        self.copy("get", expand)

    def copy(self, way, pairs):
        """Look at both ends, ask about files that differ, then copy."""
        sending = way == "send"
        plan_fn = tnfs.plan_send if sending else tnfs.plan_get

        def look(c):
            p = pairs(c) if callable(pairs) else pairs
            return plan_fn(c, p, cancel=self.cancelled)

        def looked(plan, err):
            if err:
                self.failed("looking at the files", err)
                return
            if not plan:
                self.win.set_progress(0.0, "nothing to copy")
                return
            differs = [i for i in plan if i.state == tnfs.DIFFERS]
            replace = set()
            if differs:
                replace = self.ask_replace(differs, sending)
                if replace is None:
                    self.win.log("TNFS: cancelled")
                    return
            for it in plan:
                if it.state == tnfs.BLOCKED:
                    self.win.log(f"TNFS: skipped {it.src}: {it.why}")
            if not any(i.state == tnfs.NEW or i.dst in replace for i in plan):
                self.win.set_progress(1.0, f"TNFS: nothing to copy, "
                                           f"{sum(i.state == tnfs.SAME for i in plan)} "
                                           "already the same")
                return
            self.run_copy(sending, plan, replace)
        self.call(look, looked, long=True,
                  what="looking at the server" if sending else "looking at the files")

    def run_copy(self, sending, plan, replace):
        fn = tnfs.send if sending else tnfs.get
        log = lambda t: GLib.idle_add(self.win.log, t)  # noqa: E731

        def work(c):
            return fn(c, plan, replace=replace, log=log,
                      progress=lambda f, t="": GLib.idle_add(self.win.set_progress, f, t),
                      cancel=self.cancelled)

        def done(res, err):
            if err:
                self.failed("sending" if sending else "getting", err)
            else:
                self.win.log(f"TNFS: {res.summary()}")
                self.win.set_progress(1.0, f"TNFS: {res.summary()}")
                if res.problems:
                    self.win.message(Gtk.MessageType.WARNING,
                                     f"{len(res.problems)} files were not copied.",
                                     "\n".join(f"{os.path.basename(i.src)}: {e}"
                                               for i, e in res.problems[:20]))
            if sending:
                names = {os.path.basename(i.dst) for i in plan}
                self.list_remote(self.cwd, select=names)
            else:
                self.load_local()
                self.win.rescan()
        self.call(work, done, long=True, what="sending" if sending else "getting")

    def ask_replace(self, differs, sending):
        """The files that differ, each with a tick; returns the destination
        paths to replace, or None for Cancel."""
        where = "on the server" if sending else "here"
        d = Gtk.Dialog(title="Replace files?", transient_for=self.win, modal=True)
        d.add_buttons("Cancel", Gtk.ResponseType.CANCEL,
                      "Skip all of these", Gtk.ResponseType.NO,
                      "Replace the ticked ones", Gtk.ResponseType.OK)
        d.set_default_response(Gtk.ResponseType.NO)
        box = d.get_content_area()
        box.set_spacing(8)
        box.set_margin_start(12)
        box.set_margin_end(12)
        lab = Gtk.Label(xalign=0, wrap=True)
        lab.set_max_width_chars(70)
        lab.set_text(f"{len(differs)} of these are already {where}, and not the same. "
                     "Ticked ones are replaced"
                     + ("." if sending else "; yours are kept as NAME~."))
        box.pack_start(lab, False, False, 0)
        store = Gtk.ListStore(bool, str, str)
        for it in differs:
            store.append([True, it.dst, it.dst])
        tv = Gtk.TreeView(model=store)
        tog = Gtk.CellRendererToggle()
        tog.connect("toggled", lambda _c, p: store.set_value(
            store.get_iter(p), 0, not store[p][0]))
        tv.append_column(Gtk.TreeViewColumn("Replace", tog, active=0))
        cell = Gtk.CellRendererText(ellipsize=Pango.EllipsizeMode.START)
        col = Gtk.TreeViewColumn("File", cell, text=1)
        col.set_expand(True)
        tv.append_column(col)
        sw = Gtk.ScrolledWindow()
        sw.set_min_content_height(min(300, 28 * len(differs) + 30))
        sw.set_min_content_width(520)
        sw.add(tv)
        box.pack_start(sw, True, True, 0)
        d.show_all()
        r = d.run()
        chosen = {row[2] for row in store if row[0]}
        d.destroy()
        if r == Gtk.ResponseType.OK:
            return chosen
        if r == Gtk.ResponseType.NO:
            return set()
        return None

    # --- folders on the server --------------------------------------------------
    def ask_name(self, title, text, initial=""):
        d = Gtk.Dialog(title=title, transient_for=self.win, modal=True)
        d.add_buttons("Cancel", Gtk.ResponseType.CANCEL, "OK", Gtk.ResponseType.OK)
        d.set_default_response(Gtk.ResponseType.OK)
        box = d.get_content_area()
        box.set_spacing(6)
        box.set_margin_start(12)
        box.set_margin_end(12)
        box.pack_start(Gtk.Label(label=text, xalign=0), False, False, 0)
        e = Gtk.Entry(activates_default=True)
        e.set_text(initial)
        box.pack_start(e, False, False, 0)
        d.show_all()
        r = d.run()
        name = e.get_text().strip()
        d.destroy()
        if r != Gtk.ResponseType.OK or not name:
            return None
        if "/" in name or "\\" in name or name in (".", ".."):
            self.win.message(Gtk.MessageType.ERROR, f"“{name}” cannot be a name.",
                             "A name has no / or \\ in it.")
            return None
        return name

    def new_folder(self):
        name = self.ask_name("New folder", f"A new folder in {self.cwd}:")
        if not name:
            return
        path = tnfs._join(self.cwd, name)

        def done(_r, err):
            if err:
                self.failed(f"making {path}", err)
            else:
                self.win.log(f"TNFS: made the folder {path}")
            self.list_remote(self.cwd, select={name + "/"})
        self.call(lambda c: c.mkdir(path), done)

    def rename(self):
        chosen = self.remote_chosen()
        if len(chosen) != 1:
            return
        old, path, _ = chosen[0]
        old = old.rstrip("/")
        name = self.ask_name("Rename", f"A new name for {old}:", old)
        if not name or name == old:
            return
        dst = tnfs._join(self.cwd, name)

        def work(c):
            if c.exists(dst) is not None:
                raise tnfs.TNFSError(f"{dst}", 0x0B)
            c.rename(path, dst)

        def done(_r, err):
            if err:
                self.failed(f"renaming {path}", err)
            else:
                self.win.log(f"TNFS: renamed {path} to {dst}")
            self.list_remote(self.cwd)
        self.call(work, done)

    def delete(self):
        chosen = self.remote_chosen()
        if not chosen:
            return
        names = "\n".join(n for n, _, _ in chosen[:15])
        if len(chosen) > 15:
            names += f"\n… and {len(chosen) - 15} more"
        d = Gtk.MessageDialog(transient_for=self.win, modal=True,
                              message_type=Gtk.MessageType.WARNING,
                              buttons=Gtk.ButtonsType.NONE,
                              text=f"Delete {len(chosen)} from the server?")
        d.format_secondary_text(
            f"In {self.cwd}:\n{names}\n\nThis cannot be undone, and every FujiNet using "
            "this server loses them. Folders are deleted only if they are empty.")
        d.add_buttons("Cancel", Gtk.ResponseType.CANCEL, "Delete", Gtk.ResponseType.OK)
        d.set_default_response(Gtk.ResponseType.CANCEL)
        r = d.run()
        d.destroy()
        if r != Gtk.ResponseType.OK:
            return

        def work(c):
            failed = []
            for name, path, is_dir in chosen:
                try:
                    (c.rmdir if is_dir else c.unlink)(path)
                    GLib.idle_add(self.win.log, f"TNFS: deleted {path}")
                except tnfs.TNFSError as e:
                    why = ("the folder is not empty" if is_dir and e.code == 0x17
                           else str(e))
                    failed.append(f"{name}: {why}")
            return failed

        def done(failed, err):
            if err:
                self.failed("deleting", err)
            elif failed:
                for f in failed:
                    self.win.log(f"TNFS: not deleted: {f}")
                self.win.message(Gtk.MessageType.WARNING,
                                 f"{len(failed)} were not deleted.", "\n".join(failed))
            self.list_remote(self.cwd)
        self.call(work, done)

    # --- the syncs -----------------------------------------------------------
    def pull(self):
        self._sync(tnfs.sync_tnfs, "Sync from TNFS")

    def push(self):
        self._sync(tnfs.push_tnfs, "Sync to TNFS")

    def _sync(self, fn, what):
        if self.win.busy or self.working:
            return
        ts = self.settings()
        if not ts["host"]:
            self.win.message(Gtk.MessageType.INFO, "No TNFS server set.",
                             "Type the server's name or address first.")
            return
        self.save()
        try:
            disks = self.disks_dir()
        except OSError as e:
            self.win.message(Gtk.MessageType.ERROR, "No DISKS folder", str(e))
            return
        self.win.reveal_log()
        self.win.cancel_flag = False
        self.win.set_busy(True)

        def work():
            try:
                res = fn(ts, disks, log=lambda t: GLib.idle_add(self.win.log, t),
                         progress=lambda f, t="": GLib.idle_add(self.win.set_progress, f, t),
                         cancel=self.cancelled)
                GLib.idle_add(done, res, None)
            except Exception as e:     # noqa: BLE001
                GLib.idle_add(done, None, str(e))

        def done(res, err):
            self.win.set_busy(False)
            if err:
                self.win.progress.set_text(f"{what} failed")
                self.failed(f"{what} did not finish", err)
                return
            self.win.progress.set_text(f"TNFS: {res.summary()}")
            if fn is tnfs.sync_tnfs:
                self.win.loading = True
                self.win.load_profile_widgets()
                self.win.loading = False
                self.win.rescan()
                self.load_local()
            elif self.listed:
                self.list_remote(self.cwd)
        threading.Thread(target=work, daemon=True).start()

    def closing(self):
        pass
