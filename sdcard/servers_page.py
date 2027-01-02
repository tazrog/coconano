"""servers_page.py -- the window's Servers tab: the TNFS server that FujiNet
reads disks from, and the CoCoAI server (AICHAT's bridge and Ollama), each on a card of its
own with what it is doing and a Start and a Stop button (servers.py), and
Install… (Update… once it is there), which builds and installs it: tnfsd from
FujiNet's sources, and the CoCoAI server from the cocoai repository, with
Ollama and the model, the whole local AI.

Their status is read in a thread every few seconds while the window is open;
starting and stopping run in a thread too, so a slow systemd or a password
prompt never holds up the window.  Closing the window leaves them as they
are.

Uses the main window (nano_sdcard.Window): conf, log(), message(),
save_conf().  Only imported by the window, after GTK is loaded.
"""

import os
import re
import subprocess
import threading

import gi
gi.require_version("Gtk", "3.0")
from gi.repository import Gtk, GLib  # noqa: E402

import servers  # noqa: E402

POLL_MS = 3000
ICONS = {"TNFS server": "folder-remote-symbolic",
         "CoCoAI server": "user-available-symbolic"}


def _esc(t):
    return GLib.markup_escape_text(str(t))


class ServerCard(Gtk.Frame):
    """One server: its name and a coloured state, what it serves, buttons."""

    def __init__(self, page, server):
        super().__init__()
        self.page, self.server = page, server
        self.get_style_context().add_class("nano-card")
        self.working = False
        self.status = None

        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8, margin=14)
        self.add(box)

        top = Gtk.Box(spacing=10)
        icon = Gtk.Image.new_from_icon_name(ICONS.get(server.title, "network-server-symbolic"),
                                            Gtk.IconSize.LARGE_TOOLBAR)
        top.pack_start(icon, False, False, 0)
        name = Gtk.Label(xalign=0)
        name.set_markup(f"<span size='large' weight='bold'>{_esc(server.title)}</span>")
        top.pack_start(name, False, False, 0)
        self.pill = Gtk.Label(label="…")
        self.pill.get_style_context().add_class("nano-pill")
        self.pill.set_valign(Gtk.Align.CENTER)
        top.pack_end(self.pill, False, False, 0)
        box.pack_start(top, False, False, 0)

        blurb = Gtk.Label(xalign=0, wrap=True, label=server.blurb)
        blurb.get_style_context().add_class("dim-label")
        box.pack_start(blurb, False, False, 0)

        self.grid = Gtk.Grid(column_spacing=14, row_spacing=4)
        box.pack_start(self.grid, False, False, 0)

        row = Gtk.Box(spacing=6)
        self.start_btn = Gtk.Button(label="Start")
        self.start_btn.get_style_context().add_class("suggested-action")
        self.start_btn.connect("clicked", lambda *_: self.act("start"))
        row.pack_start(self.start_btn, False, False, 0)
        self.stop_btn = Gtk.Button(label="Stop")
        self.stop_btn.get_style_context().add_class("destructive-action")
        self.stop_btn.connect("clicked", lambda *_: self.act("stop"))
        row.pack_start(self.stop_btn, False, False, 0)
        self.install_btn = Gtk.Button(label="Install…")
        self.install_btn.connect("clicked", lambda *_: self.install())
        row.pack_start(self.install_btn, False, False, 0)
        self.open_btn = Gtk.Button()
        self.open_btn.connect("clicked", lambda *_: self.open_thing())
        row.pack_start(self.open_btn, False, False, 0)
        # the CoCoAI server's model: the ones Ollama has, and one to download
        self.model = None
        self.model_list = []
        if isinstance(server, servers.CoCoAIServer):
            row.pack_start(Gtk.Label(label="Model"), False, False, 6)
            self.model = Gtk.ComboBoxText()
            self.model.set_tooltip_text(
                "The model the bridge asks, from those Ollama has. Chosen while it "
                "runs, the bridge restarts on it at once. Small models answer "
                "sooner, big ones know more. The last entry downloads another.")
            self.model_handler = self.model.connect("changed", lambda *_: self.model_changed())
            self.fill_models(server.models())
            row.pack_start(self.model, False, False, 0)
        self.boot = Gtk.CheckButton(label="Start when I log in")
        self.boot.set_tooltip_text("Its systemd unit starts with your desktop session "
                                   "(systemctl enable), or not (disable)")
        self.boot_handler = self.boot.connect("toggled", lambda *_: self.act(
            "enable" if self.boot.get_active() else "disable"))
        row.pack_end(self.boot, False, False, 0)
        box.pack_start(row, False, False, 0)

        self.spinner = Gtk.Spinner()
        row.pack_start(self.spinner, False, False, 0)
        self.disk_widgets = []
        if isinstance(server, servers.CoCoAIServer):
            self.disk_section(box)

    # --- the CoCoAI card's AICHAT disk -----------------------------------------
    def disk_section(self, box):
        """Build the CoCo's AICHAT disk with the bridge's address in it."""
        sep = Gtk.Separator()
        sep.set_margin_top(4)
        box.pack_start(sep, False, False, 0)
        head = Gtk.Label(xalign=0)
        head.set_markup("<b>The AICHAT disk</b>")
        box.pack_start(head, False, False, 0)
        note = Gtk.Label(xalign=0, wrap=True)
        note.set_markup(
            "<small>AICHAT.DSK, the CoCo's side: built from the cocoai project "
            "with the address it calls in it, then put where the CoCo finds it. "
            "On the CoCo, <tt>RUN\"AUTOEXEC\"</tt> starts it; "
            "<tt>/HOST ip:port</tt> changes the address until it quits.</small>")
        note.get_style_context().add_class("dim-label")
        box.pack_start(note, False, False, 0)
        ds = servers.settings(self.page.win.conf)

        grid = Gtk.Grid(column_spacing=10, row_spacing=6)
        grid.attach(Gtk.Label(label="Bridge address", xalign=0), 0, 0, 1, 1)
        self.addr = Gtk.ComboBoxText.new_with_entry()
        self.addr.set_hexpand(True)
        self.addr.set_tooltip_text(
            "The bridge AICHAT calls, host:port: this computer on port 8642 when "
            "the CoCoAI server above runs here, or another computer's. Clear it "
            "for none: AICHAT then uses Pollinations over the internet, slow "
            "and rate-limited, with no PC.")
        for a in self.server.bridge_addresses():
            self.addr.append(a, a)
        self.addr.append("", "none: Pollinations, no PC")
        saved = ds.get("aichat_bridge")
        if saved is None:
            self.addr.set_active(0)
        elif not self.addr.set_active_id(saved):
            self.addr.get_child().set_text(saved)
        grid.attach(self.addr, 1, 0, 1, 1)
        self.to_disks = Gtk.CheckButton(label="Put it in my DISKS folder (onto the SD card at the next transfer)")
        self.to_disks.set_active(ds.get("aichat_to_disks", True))
        grid.attach(self.to_disks, 0, 1, 2, 1)
        self.to_tnfs = Gtk.CheckButton(label="Put it in the TNFS server's folder (for FujiNet's CONFIG)")
        self.to_tnfs.set_active(ds.get("aichat_to_tnfs", True))
        grid.attach(self.to_tnfs, 0, 2, 2, 1)
        box.pack_start(grid, False, False, 0)

        row = Gtk.Box(spacing=8)
        self.build_btn = Gtk.Button(label="Build AICHAT.DSK")
        self.build_btn.get_style_context().add_class("suggested-action")
        self.build_btn.set_tooltip_text("make BRIDGE=address in the cocoai project, "
                                        "then copy the disk; one that differs is kept as AICHAT.DSK~")
        self.build_btn.connect("clicked", lambda *_: self.build_disk())
        row.pack_start(self.build_btn, False, False, 0)
        self.built = Gtk.Label(xalign=0, wrap=True)
        self.built.get_style_context().add_class("dim-label")
        row.pack_start(self.built, True, True, 0)
        box.pack_start(row, False, False, 0)
        self.disk_widgets = [self.addr, self.to_disks, self.to_tnfs, self.build_btn]

    def disk_address(self):
        a = self.addr.get_active_id()
        if a is None:
            a = self.addr.get_child().get_text().strip()
        return a

    def build_disk(self):
        addr = self.disk_address()
        why = self.server.check_bridge(addr)
        if why:
            self.page.win.message(Gtk.MessageType.WARNING, "That bridge address will not do", why)
            return
        dests = []
        if self.to_disks.get_active():
            try:
                import sdcore
                dests.append(sdcore.profile_sources(self.page.win.conf["profiles"]["coco2"],
                                                    "coco2", need=("disk",))["disk"])
            except (OSError, KeyError, ValueError) as e:
                self.page.win.log(f"Servers: no DISKS folder for AICHAT.DSK: {e}")
        if self.to_tnfs.get_active():
            tn = self.page.cards[0].status
            folder = tn.detail if tn and tn.detail else servers.settings(self.page.win.conf)["tnfs_folder"]
            dests.append(folder)
        conf = self.page.win.conf.setdefault("servers", {})
        conf.update({"aichat_bridge": addr, "aichat_to_disks": self.to_disks.get_active(),
                     "aichat_to_tnfs": self.to_tnfs.get_active()})
        self.page.win.save_conf()
        log = self.page.win.log
        self.built.set_text("Building…")

        def work():
            rc, out, written = self.server.build_disk(
                addr, dests, lambda l: GLib.idle_add(log, "Servers: make: " + l))
            GLib.idle_add(self.built.set_text, out if rc == 0 else "Not built: " + out)
            return rc, out
        self.run_job("disk", work, "Building AICHAT.DSK for " + (addr or "Pollinations"))

    def show_status(self, st):
        self.status = st
        ctx = self.pill.get_style_context()
        for c in ("ok", "off", "warn", "missing"):
            ctx.remove_class("nano-pill-" + c)
        ctx.add_class("nano-pill-" + {"running": "ok", "stopped": "off", "starting": "warn"}
                      .get(st.state, "missing"))
        self.pill.set_text(st.text)

        for ch in self.grid.get_children():
            self.grid.remove(ch)
        for r, (k, v) in enumerate(st.extra):
            kl = Gtk.Label(xalign=0, label=k)
            kl.get_style_context().add_class("dim-label")
            vl = Gtk.Label(xalign=0, label=v, selectable=True, wrap=True)
            vl.set_hexpand(True)
            self.grid.attach(kl, 0, r, 1, 1)
            self.grid.attach(vl, 1, r, 1, 1)
        if st.how == "unit":
            how = Gtk.Label(xalign=0)
            how.set_markup(f"<small>Run by systemd as {_esc(self.unit_name())}</small>")
            how.get_style_context().add_class("dim-label")
            self.grid.attach(how, 0, len(st.extra), 2, 1)
        self.grid.show_all()

        if isinstance(self.server, servers.TNFSServer):
            self.open_btn.set_label("Open the folder")
            self.open_btn.set_visible(bool(st.detail))
        else:
            self.open_btn.set_label("Open the CoCoAI folder")
            self.open_btn.set_visible(st.state != "missing")

        self.install_btn.set_label("Install…" if self.needs_install(st) else "Update…")
        self.install_btn.set_tooltip_text(
            ("Get tnfsd's sources from FujiNet (github.com/FujiNetWIFI/spectranet), "
             "build it, put it in ~/.local/bin with a systemd user unit for the "
             "folder it serves, and start it. Update… rebuilds it from the latest.")
            if isinstance(self.server, servers.TNFSServer) else
            ("Install the whole local AI: the cocoai project (AICHAT's "
             "bridge) into ~/cocoai, Ollama from ollama.com into ~/.local/ollama, "
             "and a model, then start it. Nothing needs sudo."))
        if self.model is not None and st.models is not None and not self.working:
            self.fill_models(st.models)
        self.boot.set_visible(st.how == "unit")
        self.boot.handler_block(self.boot_handler)
        self.boot.set_active(bool(st.enabled))
        self.boot.handler_unblock(self.boot_handler)
        self.update_buttons()

    # --- Install… -------------------------------------------------------------
    def needs_install(self, st):
        if st.state == "missing":
            return True
        return (isinstance(self.server, servers.CoCoAIServer)
                and not self.server.ollama() and not self.server.unit())

    def _dialog(self, title, text, ok):
        d = Gtk.Dialog(title=title, transient_for=self.page.win, modal=True)
        d.add_buttons("Cancel", Gtk.ResponseType.CANCEL, ok, Gtk.ResponseType.OK)
        d.set_default_response(Gtk.ResponseType.OK)
        box = d.get_content_area()
        box.set_spacing(8)
        box.set_property("margin", 12)
        lab = Gtk.Label(xalign=0, wrap=True, max_width_chars=64)
        lab.set_markup(text)
        box.pack_start(lab, False, False, 0)
        return d, box

    @staticmethod
    def _folder_button(title, folder):
        b = Gtk.FileChooserButton(title=title, action=Gtk.FileChooserAction.SELECT_FOLDER)
        if folder and os.path.isdir(folder):
            b.set_filename(folder)
        return b

    def install(self):
        if self.working:
            return
        if isinstance(self.server, servers.TNFSServer):
            self.install_tnfs()
        else:
            self.install_cocoai()

    def install_tnfs(self):
        s = self.server.s
        d, box = self._dialog(
            "Install the TNFS server",
            "This gets tnfsd's sources from FujiNet "
            "(<b>github.com/FujiNetWIFI/spectranet</b>), builds them with "
            "<tt>make</tt>, puts <tt>tnfsd</tt> in <tt>~/.local/bin</tt>, writes the "
            "systemd user unit <tt>tnfsd.service</tt> for the folder below (unless "
            "you have one), and starts it. It needs <tt>git</tt>, <tt>make</tt> and "
            "<tt>gcc</tt>; nothing needs sudo.", "Install")
        row = Gtk.Box(spacing=8)
        row.pack_start(Gtk.Label(label="Folder it serves"), False, False, 0)
        # an entry, not a folder button: the folder may not be there yet (it is made)
        entry = Gtk.Entry(text=os.path.expanduser(s["tnfs_folder"]), hexpand=True)
        entry.set_activates_default(True)
        row.pack_start(entry, True, True, 0)
        choose = Gtk.Button(label="Choose…")

        def choose_folder(*_):
            fc = Gtk.FileChooserDialog(title="The folder the TNFS server serves",
                                       transient_for=d, action=Gtk.FileChooserAction.SELECT_FOLDER)
            fc.add_buttons("Cancel", Gtk.ResponseType.CANCEL, "Choose", Gtk.ResponseType.OK)
            cur = entry.get_text().strip()
            if os.path.isdir(cur):
                fc.set_filename(cur)
            elif os.path.isdir(os.path.dirname(cur)):
                fc.set_current_folder(os.path.dirname(cur))
            if fc.run() == Gtk.ResponseType.OK and fc.get_filename():
                entry.set_text(fc.get_filename())
            fc.destroy()
        choose.connect("clicked", choose_folder)
        row.pack_start(choose, False, False, 0)
        box.pack_start(row, False, False, 0)
        d.show_all()
        r = d.run()
        chosen = os.path.abspath(os.path.expanduser(entry.get_text().strip() or s["tnfs_folder"]))
        d.destroy()
        if r != Gtk.ResponseType.OK:
            return
        if os.path.realpath(chosen) in (os.path.realpath(os.path.expanduser("~")), "/"):
            self.page.win.message(Gtk.MessageType.WARNING, "Not that folder",
                                  "Serving your whole home folder (or /) to the network "
                                  "is not what you want: choose a folder for the disks.")
            return
        self.page.win.conf.setdefault("servers", {})["tnfs_folder"] = chosen
        self.page.win.save_conf()
        log = self.page.win.log
        self.run_job("install", lambda: self.server.install(
            chosen, lambda l: GLib.idle_add(log, "Servers: tnfsd: " + l)),
            f"Installing the TNFS server, serving {chosen}")

    def install_cocoai(self):
        sv = self.server
        s = sv.s
        have = bool(sv.bridge())
        d, box = self._dialog(
            "Install the CoCoAI server",
            "The whole local AI, on this computer: the <b>cocoai</b> project (AICHAT's "
            "bridge and the CoCo's program) downloaded from GitHub, or copied from the folder below, into "
            f"<tt>{_esc(s['cocoai_dir'])}</tt>, <b>Ollama</b> downloaded from "
            "ollama.com into <tt>~/.local/ollama</tt> if there is none, and the "
            "<b>model</b> it runs, then the server started. Ollama and a model take "
            "a few GB and a while to download. Nothing needs sudo.", "Install")
        grid = Gtk.Grid(column_spacing=10, row_spacing=8)
        copy = Gtk.CheckButton(label="Copy cocoai from this folder")
        grid.attach(copy, 0, 0, 2, 1)
        grid.attach(Gtk.Label(label="cocoai folder", xalign=0), 0, 1, 1, 1)
        # the folder used last time, else CoCo Linux's own copy, if there is one
        last = self.page.win.conf.get("servers", {}).get("cocoai_src") or ""
        start = (last if last and sv.is_cocoai(last) else
                 sv.bundled() or os.path.expanduser("~"))
        copy.set_active(not have and sv.is_cocoai(start))
        copy.set_tooltip_text("Off: " + ("keep the cocoai already installed" if have else
                              "get it from " + servers.COCOAI_GIT) + ". On: copy this folder"
                              + ("; the one there is kept as cocoai.old-DATE" if have else ""))
        pick = self._folder_button("The cocoai project's folder", start)
        pick.set_hexpand(True)
        grid.attach(pick, 1, 1, 1, 1)
        copy.connect("toggled", lambda *_: pick.set_sensitive(copy.get_active()))
        pick.set_sensitive(copy.get_active())
        grid.attach(Gtk.Label(label="Model", xalign=0), 0, 2, 1, 1)
        combo = Gtk.ComboBoxText.new_with_entry()
        names = [m for m in (sv.models() if sv.ollama_up() else [])]
        cur = s["ai_model"]
        combo.append(cur, cur + ("" if cur in names else "    (downloads)"))
        for m in names:
            if m != cur:
                combo.append(m, m)
        for name, about in servers.SUGGESTED_MODELS:
            if name != cur and name not in names:
                combo.append(name, f"{name}    ({about})")
        combo.set_active(0)
        grid.attach(combo, 1, 2, 1, 1)
        box.pack_start(grid, False, False, 0)
        warn = Gtk.Label(xalign=0, wrap=True)
        warn.get_style_context().add_class("dim-label")
        box.pack_start(warn, False, False, 0)

        def check(*_):
            f = pick.get_filename()
            bad = copy.get_active() and not (f and sv.is_cocoai(f))
            warn.set_markup("<small>That folder has no bridge/aichat_bridge.py: "
                            "choose the cocoai project's own folder.</small>" if bad else "")
            d.set_response_sensitive(Gtk.ResponseType.OK, not bad)
        pick.connect("selection-changed", check)
        copy.connect("toggled", check)
        d.show_all()
        check()
        r = d.run()
        src = pick.get_filename() if copy.get_active() else None
        model = combo.get_active_id() or (combo.get_child().get_text().split() or [""])[0]
        d.destroy()
        if r != Gtk.ResponseType.OK or not model:
            return
        conf = self.page.win.conf.setdefault("servers", {})
        conf["ai_model"] = model
        if src:
            conf["cocoai_src"] = src
        self.page.win.save_conf()
        log = self.page.win.log
        self.run_job("install", lambda: sv.install(
            src, model, lambda l: GLib.idle_add(log, "Servers: CoCoAI: " + l)),
            "Installing the CoCoAI server (cocoai, Ollama and " + model + ")")

    def unit_name(self):
        s = servers.settings(self.page.win.conf)
        return s["tnfs_unit"]

    PULL = "__download__"

    def fill_models(self, models):
        """The dropdown: Ollama's models (the chosen one even if it has gone),
        then "Download another model…"."""
        have = list(models or [])
        cur = self.server.s["ai_model"]
        if cur not in have and cur + ":latest" not in have:
            have.insert(0, cur)
        if have == self.model_list:
            return
        self.model_list = have
        self.model.handler_block(self.model_handler)
        self.model.remove_all()
        for m in have:
            self.model.append(m, m)
        self.model.append(self.PULL, "Download another model…")
        self.model.set_active_id(cur if cur in have else cur + ":latest")
        self.model.handler_unblock(self.model_handler)

    def model_changed(self):
        m = self.model.get_active_id()
        if not m:
            return
        if m == self.PULL:
            self.model.handler_block(self.model_handler)
            self.model.set_active_id(self.server.s["ai_model"])
            self.model.handler_unblock(self.model_handler)
            self.download_model()
            return
        if m == self.server.s["ai_model"]:
            return
        self.page.win.conf.setdefault("servers", {})["ai_model"] = m
        self.page.win.save_conf()
        self.run_job("switch", lambda: self.server.switch_model(m),
                     f"Switching the CoCoAI server to {m}")

    def download_model(self):
        """Ask which model, then `ollama pull` it, its progress in the log."""
        d = Gtk.Dialog(title="Download a model", transient_for=self.page.win, modal=True)
        d.add_buttons("Cancel", Gtk.ResponseType.CANCEL, "Download", Gtk.ResponseType.OK)
        d.set_default_response(Gtk.ResponseType.OK)
        box = d.get_content_area()
        box.set_spacing(8)
        box.set_property("margin", 12)
        lab = Gtk.Label(xalign=0, wrap=True, max_width_chars=56)
        lab.set_markup("Choose a model, or type any name from "
                       "<b>ollama.com/library</b>. It downloads into Ollama once, "
                       "then shows in the dropdown. Smaller models answer sooner on "
                       "this computer; bigger ones know more.")
        box.pack_start(lab, False, False, 0)
        combo = Gtk.ComboBoxText.new_with_entry()
        have = set(self.model_list)
        for name, about in servers.SUGGESTED_MODELS:
            if name not in have:
                combo.append(name, f"{name}    ({about})")
        combo.set_active(0)
        combo.get_child().set_activates_default(True)
        box.pack_start(combo, False, False, 0)
        d.show_all()
        r = d.run()
        text = combo.get_active_id() or combo.get_child().get_text().split()[0:1]
        d.destroy()
        if r != Gtk.ResponseType.OK:
            return
        name = text if isinstance(text, str) else (text[0] if text else "")
        if not name:
            return
        log = self.page.win.log
        seen = {"pct": -10}

        def progress(line):
            # a line a percent, at most every 10 %, so the log stays readable
            mm = re.search(r"(\d+)%", line)
            if mm:
                pct = int(mm.group(1))
                if pct < seen["pct"] + 10 and pct != 100:
                    return
                seen["pct"] = pct
            GLib.idle_add(log, f"Servers: {name}: {line}")
        self.run_job("pull", lambda: self.server.pull(name, progress),
                     f"Downloading the model {name} (it can take a while)")

    def run_job(self, what, work, text):
        """work() in a thread, the card busy meanwhile; its (rc, text) logged."""
        if self.working:
            return
        self.working = True
        self.update_buttons()
        self.page.win.log(f"Servers: {text}…")

        def run():
            try:
                rc, out = work()
            except Exception as e:          # noqa: BLE001 -- logged: never a card stuck busy
                import traceback
                traceback.print_exc()
                rc, out = 1, f"it stopped with an error: {type(e).__name__}: {e}"
            GLib.idle_add(done, rc, out)

        def done(rc, out):
            self.working = False
            self.page.win.log(f"Servers: {self.server.title}: {out or ('done' if rc == 0 else 'it failed')}")
            if rc != 0:
                self.page.win.reveal_log()
            self.page.poll_now()
            return False
        threading.Thread(target=run, daemon=True).start()

    def update_buttons(self):
        st = self.status
        state = st.state if st else ""
        self.start_btn.set_sensitive(not self.working and state == "stopped")
        self.stop_btn.set_sensitive(not self.working and state in ("running", "starting"))
        self.boot.set_sensitive(not self.working)
        self.install_btn.set_sensitive(not self.working and st is not None)
        if self.model is not None:
            self.model.set_sensitive(not self.working)
        for w in self.disk_widgets:
            w.set_sensitive(not self.working)
        self.spinner.set_visible(self.working)
        (self.spinner.start if self.working else self.spinner.stop)()

    def act(self, what):
        if self.working:
            return
        title = self.server.title
        if what == "stop" and isinstance(self.server, servers.TNFSServer):
            if self.page.win.message(
                    Gtk.MessageType.QUESTION, "Stop the TNFS server?",
                    "A FujiNet that has a disk mounted from it loses that disk until "
                    "the server is started again.",
                    Gtk.ButtonsType.OK_CANCEL) != Gtk.ResponseType.OK:
                return
        self.working = True
        self.update_buttons()
        verb = {"start": "Starting", "stop": "Stopping", "enable": "Setting to start at login:",
                "disable": "No longer starting at login:"}[what]
        self.page.win.log(f"Servers: {verb} {title}…")

        def run():
            try:
                if what == "start":
                    rc, out = self.server.start()
                elif what == "stop":
                    rc, out = self.server.stop()
                else:
                    rc, out = self.server.enable(what == "enable")
            except OSError as e:
                rc, out = 1, str(e)
            GLib.idle_add(done, rc, out)

        def done(rc, out):
            self.working = False
            if rc == 0:
                self.page.win.log(f"Servers: {title}: done" + (f" ({out})" if out else ""))
            else:
                self.page.win.log(f"Servers: {title}: {out or 'it failed'}")
                self.page.win.reveal_log()
            self.page.poll_now()
            return False
        threading.Thread(target=run, daemon=True).start()

    def open_thing(self):
        st = self.status
        if not st:
            return
        tnfs = isinstance(self.server, servers.TNFSServer)
        target = st.detail if tnfs else os.path.expanduser(self.server.s["cocoai_dir"])
        if not os.path.isdir(target):
            self.page.win.message(Gtk.MessageType.INFO, f"{target} is not there")
            return
        try:
            subprocess.Popen(["xdg-open", target], stdout=subprocess.DEVNULL,
                             stderr=subprocess.DEVNULL, start_new_session=True)
        except OSError as e:
            self.page.win.log(f"Servers: could not open {target}: {e}")


class ServersPage(Gtk.Box):
    def __init__(self, win):
        super().__init__(orientation=Gtk.Orientation.VERTICAL, spacing=12)
        self.win = win
        intro = Gtk.Label(xalign=0, wrap=True)
        intro.set_markup(
            "Servers on <b>this computer</b>. They keep running when this program "
            "is closed, and start and stop only from here (or systemd).")
        intro.get_style_context().add_class("dim-label")
        self.pack_start(intro, False, False, 0)
        self.cards = [ServerCard(self, sv) for sv in servers.all_servers(win.conf)]
        for c in self.cards:
            self.pack_start(c, False, False, 0)
        hint = Gtk.Label(xalign=0, wrap=True)
        hint.set_markup(
            "<small>In FujiNet's CONFIG, add this computer's address as a host "
            "slot to reach the TNFS server's disks. The TNFS tab sends disks to "
            "it and fetches them back.</small>")
        hint.get_style_context().add_class("dim-label")
        self.pack_start(hint, False, False, 0)
        self.polling = False
        self.closed = False
        self.poll_now()
        self.timer = GLib.timeout_add(POLL_MS, self.tick)

    def tick(self):
        if self.closed:
            return False
        if self.get_mapped():
            self.poll_now()
        return True

    def poll_now(self):
        if self.polling:
            return
        self.polling = True

        def run():
            out = []
            for c in self.cards:
                try:
                    out.append(c.server.status())
                except Exception as e:      # noqa: BLE001 -- shown, not raised
                    out.append(servers.Status("missing", f"Unknown ({e})"))
            GLib.idle_add(done, out)

        def done(out):
            self.polling = False
            if not self.closed:
                for c, st in zip(self.cards, out):
                    c.show_status(st)
            return False
        threading.Thread(target=run, daemon=True).start()

    def set_busy(self, busy):
        pass

    def closing(self):
        self.closed = True
