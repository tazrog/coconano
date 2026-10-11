#!/usr/bin/env python3
"""CoCo 2 SD Card -- put cartridges, disks, tapes and ROMs on a card for the
Tang Nano 20K CoCo 2, in the layout and names the FPGA reads.

    ./coco2_sdcard.py                  the window
    ./coco2_sdcard.py --cli CARD [..]  the same thing from a terminal (--help)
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

APP_TITLE = "CoCo 2 SD Card"


# ==========================================================================
# Command line
# ==========================================================================
def cli(argv):
    ap = argparse.ArgumentParser(prog="coco2_sdcard.py --cli",
                                 description="Lay out a CoCo 2 FPGA SD card.")
    ap.add_argument("card", nargs="?", help="the card's mount point")
    for kind, label in sdcore.KIND_LABEL.items():
        ap.add_argument(f"--{kind}s", dest=kind, metavar="DIR",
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
    ap.add_argument("--cfg", action="store_true", help="write COCO2.CFG")
    ap.add_argument("--settings", type=lambda s: int(s, 0), default=None,
                    help="settings word for COCO2.CFG (default: saved settings)")
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument("--backup", metavar="DIR",
                    help="copy every file on the card into a dated .zip in DIR, "
                         "check it, and do nothing else")
    ap.add_argument("--prints", metavar="DIR",
                    help="save the CoCo's printouts from the card's /PRINTS into "
                         "DIR, each as .TXT and as a PDF, and do nothing else")
    ap.add_argument("--flash", nargs="?", const="", metavar="ZIP",
                    help="program a firmware zip onto the board's SPI flash and "
                         "do nothing else (no card needed); without ZIP, the "
                         "newest one in the FPGA project's release/ folder")
    ap.add_argument("--flash-sram", nargs="?", const="", metavar="ZIP",
                    help="same, but into the FPGA's SRAM: gone at power off")
    a = ap.parse_args(argv)

    if a.flash is not None or a.flash_sram is not None:
        zp = a.flash if a.flash is not None else a.flash_sram
        if not zp:
            found = sdcore.find_firmware(sdcore.firmware_folder() or "")
            if not found:
                print("no firmware zip given, and none in the FPGA project's "
                      "release/ folder (run 'make firmware' there)", file=sys.stderr)
                return 2
            zp = found[0]
        try:
            fw = sdcore.read_firmware(zp)
        except ValueError as e:
            print(f"{zp}: {e}", file=sys.stderr)
            return 2
        print(f"firmware {fw.version} ({fw.size} bytes) from {fw.path}")
        return sdcore.flash_firmware(zp, "sram" if a.flash is None else "flash")

    if not a.card:
        ap.error("a card mount point is required (or use --flash on its own)")

    if a.prints:
        done = sdcore.save_prints(a.card, a.prints)
        print(f"{len(done)} new printout(s) saved to {a.prints}")
        return 0

    if a.backup:
        path, n, size = sdcore.backup_card(a.card, a.backup,
                                           label=os.path.basename(a.card.rstrip("/")),
                                           log=lambda t: None)
        print(f"backed up {n} files ({size} bytes) to {path}")
        return 0

    conf = sdcore.load_config()
    sources = dict(conf["sources"])
    for kind in sdcore.FOLDERS:
        if getattr(a, kind) is not None:
            sources[kind] = getattr(a, kind)
    enabled = {k: bool(sources.get(k)) for k in sdcore.FOLDERS}
    settings = sdcore.Settings.from_dict(conf["settings"])
    if a.settings is not None:
        settings = sdcore.Settings.from_word(a.settings)
    items = sdcore.scan_sources(sources, blank_tapes=not a.no_blank_tapes,
                                folders=not a.no_folders)
    plan = sdcore.make_plan(a.card, items, tidy=a.tidy, prune=a.prune,
                            replace=not a.no_replace, write_cfg=a.cfg,
                            settings=settings, enabled=enabled)
    for it in items:
        print(f"{it.status:<8} {it.where + '/':<16} {it.card_name:<13} "
              f"{it.size:>8}  {os.path.basename(it.src.split('|')[0])}  {it.note}")
    print(f"\nmenu entries: {len(plan.catalogue)} / {sdcore.MAX_ENTRIES}")
    for place, n in sorted(plan.views.items()):
        print(f"  opening /{place}: {n} / {sdcore.MAX_ENTRIES}")
    for w in plan.warnings:
        print("warning:", w)
    if a.dry_run:
        return 0

    problems = sdcore.execute(a.card, plan)
    for p in problems:
        print("problem:", p)
    return 1 if problems else 0


# ==========================================================================
# Window
# ==========================================================================
def gui():
    import gi
    gi.require_version("Gtk", "3.0")
    from gi.repository import Gtk, GLib, Pango, Gdk, Gio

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
            ("speed", "Speed poke", ["Off", "POKE 65495,0 (ROM at 2x)",
                                     "POKE 65497,0 (all at 2x)"]),
        ]

        def __init__(self, parent, settings):
            super().__init__(title="COCO2.CFG settings", transient_for=parent,
                             modal=True)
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
                "<small>There is no boot ROM to set: the CoCo builds its machine "
                "from what is in /ROMS at every power-up -- Color BASIC, the "
                "Extended half if the card has it, and a disk ROM named DECB11 "
                "or DISK11 on top. ROM SETS / CUSTOM ROMS on the CoCo loads "
                "anything else, for that session, or switches to a ROM set (a "
                "folder in /CUSTOM) and remembers it.</small>")
            grid.attach(note, 0, r, 2, 1)
            self.load(settings)
            self.show_all()

        def load(self, s):
            for field, _, _ in self.ROWS:
                self.combos[field].set_active(int(getattr(s, field)))

        def result(self):
            s = sdcore.Settings()
            for field, _, _ in self.ROWS:
                v = self.combos[field].get_active()
                cur = getattr(s, field)
                setattr(s, field, bool(v) if isinstance(cur, bool) else v)
            return s

    class Window(Gtk.ApplicationWindow):
        def __init__(self, app):
            super().__init__(application=app, title=APP_TITLE)
            self.set_default_size(1000, 900)
            self.conf = sdcore.load_config()
            self.settings = sdcore.Settings.from_dict(self.conf["settings"])
            self.cards = []
            self.items = []
            self.plan = None
            self.busy = False
            self.cancel_flag = False
            # Card files the user unticked (delete them) or ticked back after
            # prune offered to delete them (keep them), by path on the card.
            self.drop, self.keep = set(), set()

            hb = Gtk.HeaderBar(show_close_button=True, title=APP_TITLE,
                               subtitle="Tang Nano 20K CoCo 2")
            self.set_titlebar(hb)

            outer = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10,
                            margin=12)
            self.add(outer)

            # --- card ------------------------------------------------------
            outer.pack_start(self.heading("SD card"), False, False, 0)
            row = Gtk.Box(spacing=6)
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
            self.backup_btn = Gtk.Button(label="Back up…")
            self.backup_btn.set_tooltip_text(
                "Save every file on the card into one .zip on this computer. "
                "The card is only read, never changed.")
            self.backup_btn.connect("clicked", lambda *_: self.backup())
            row.pack_start(self.backup_btn, False, False, 0)
            self.format_btn = Gtk.Button(label="Format FAT32…")
            self.format_btn.connect("clicked", lambda *_: self.format_card())
            row.pack_start(self.format_btn, False, False, 0)
            self.eject_btn = Gtk.Button(label="Eject")
            self.eject_btn.connect("clicked", lambda *_: self.eject_card())
            row.pack_start(self.eject_btn, False, False, 0)
            self.flash_btn = Gtk.Button(label="Flash FPGA…")
            self.flash_btn.set_tooltip_text(
                "Program a CoCo 2 Nano firmware zip onto the Tang Nano 20K "
                "over USB")
            self.flash_btn.connect("clicked", lambda *_: self.flash_fpga())
            row.pack_start(self.flash_btn, False, False, 0)
            outer.pack_start(row, False, False, 0)
            self.card_status = Gtk.Label(xalign=0)
            self.card_status.set_line_wrap(True)
            outer.pack_start(self.card_status, False, False, 0)

            # --- sources ---------------------------------------------------
            outer.pack_start(self.heading("Copy from"), False, False, 0)
            grid = Gtk.Grid(column_spacing=10, row_spacing=4)
            self.src_check, self.src_btn = {}, {}
            for r, kind in enumerate(sdcore.ORDER):
                chk = Gtk.CheckButton(label=f"{sdcore.KIND_LABEL[kind]}  →  /{sdcore.FOLDERS[kind][0]}")
                chk.set_active(self.conf["enabled"].get(kind, True))
                chk.connect("toggled", lambda *_: self.rescan())
                fc = Gtk.FileChooserButton(title=f"{sdcore.KIND_LABEL[kind]} folder",
                                           action=Gtk.FileChooserAction.SELECT_FOLDER)
                fc.set_hexpand(True)
                if self.conf["sources"].get(kind):
                    fc.set_filename(self.conf["sources"][kind])
                fc.connect("file-set", lambda *_: self.rescan())
                grid.attach(chk, 0, r, 1, 1)
                grid.attach(fc, 1, r, 1, 1)
                self.src_check[kind], self.src_btn[kind] = chk, fc
            outer.pack_start(grid, False, False, 0)

            # --- options ---------------------------------------------------
            outer.pack_start(self.heading("Options"), False, False, 0)
            opts = Gtk.FlowBox(selection_mode=Gtk.SelectionMode.NONE,
                               max_children_per_line=2, column_spacing=20)
            self.opt_blank = Gtk.CheckButton(
                label="Add blank tapes BLANK0–BLANK9 in /TAPES/BLANK")
            self.opt_blank.set_tooltip_text(
                "Ten empty tapes in a folder of their own, so they cost the menu one "
                "entry instead of ten. Mount one and CSAVE records into it. A blank "
                "tape already on the card is never overwritten. (For a blank disk, "
                "use NEW BLANK DISK in the CoCo's DISKS menu.)")
            self.opt_blank.set_active(self.conf["blank_tapes"])
            self.opt_folders = Gtk.CheckButton(
                label="Keep my subfolders as folders on the card")
            self.opt_folders.set_tooltip_text(
                "disks/Games/zork.dsk goes to /DISKS/GAMES/ZORK.DSK, and the CoCo "
                "menu opens the folder. Two levels deep, and not for ROMs, which is "
                "all the FPGA lists. Off: every file goes straight into /CARTS, "
                "/DISKS, /TAPES and /ROMS, which is what builds before 260919.01a need.")
            self.opt_folders.set_active(self.conf["folders"])
            self.opt_replace = Gtk.CheckButton(label="Replace card files that differ")
            self.opt_replace.set_active(self.conf["replace"])
            self.opt_tidy = Gtk.CheckButton(
                label="Tidy every folder: 8.3 names, merge CART (keeps every file)")
            self.opt_tidy.set_tooltip_text(
                "The menus always come out A–Z, folders first then files: every "
                "transfer rewrites in order any category it changes or finds out of "
                "order. Tidy does that to every category whether or not it changes, "
                "renames long file names to what the CoCo menu can show, and merges "
                "CART into CARTS. Only exact duplicates are dropped.")
            self.opt_tidy.set_active(self.conf["tidy"])
            self.opt_prune = Gtk.CheckButton(
                label="Remove card files that are not in my folders")
            self.opt_prune.set_tooltip_text(
                "Deletes cartridges, disks, tapes and ROMs on the card that are not in "
                "the folders above. Disks the CoCo made (NEWnn.DSK) and tapes it "
                "records into (CSAVE, BLANK0-9) are always kept.")
            self.opt_prune.set_active(self.conf["prune"])
            for w in (self.opt_folders, self.opt_blank,
                      self.opt_replace, self.opt_tidy, self.opt_prune):
                w.connect("toggled", lambda *_: self.rescan())
                opts.add(w)
            cfgbox = Gtk.Box(spacing=6)
            self.opt_cfg = Gtk.CheckButton(label="Write COCO2.CFG")
            self.opt_cfg.set_active(self.conf["write_cfg"])
            self.opt_cfg.connect("toggled", lambda *_: self.rescan())
            cfgbox.pack_start(self.opt_cfg, False, False, 0)
            b = Gtk.Button(label="Settings…")
            b.connect("clicked", lambda *_: self.edit_settings())
            cfgbox.pack_start(b, False, False, 0)
            self.read_cfg_btn = Gtk.Button(label="Read from card")
            self.read_cfg_btn.set_tooltip_text("Load the settings already in the card's COCO2.CFG")
            self.read_cfg_btn.connect("clicked", lambda *_: self.read_card_cfg())
            cfgbox.pack_start(self.read_cfg_btn, False, False, 0)
            self.cfg_label = Gtk.Label(xalign=0)
            cfgbox.pack_start(self.cfg_label, False, False, 6)
            opts.add(cfgbox)
            outer.pack_start(opts, False, False, 0)

            # What the CoCo printed: /PRINTS on the card, to a folder here
            prow = Gtk.Box(spacing=6)
            self.opt_prints = Gtk.CheckButton(
                label="Save the CoCo's printouts, as text and PDF, to")
            self.opt_prints.set_tooltip_text(
                "Everything the CoCo prints (LLIST, PRINT #-2) is filed on the card "
                "in /PRINTS, one PRINTnn.TXT a print job. Each transfer copies the "
                "new ones here, with a PDF of each on green-bar paper. The card's "
                "copies are left where they are.")
            self.opt_prints.set_active(self.conf.get("save_prints", True))
            prow.pack_start(self.opt_prints, False, False, 0)
            self.prints_btn = Gtk.FileChooserButton(
                title="Folder for the CoCo's printouts",
                action=Gtk.FileChooserAction.SELECT_FOLDER)
            self.prints_btn.set_hexpand(True)
            pdir = self.conf.get("prints_dir") or os.path.expanduser("~")
            try:
                os.makedirs(pdir, exist_ok=True)
            except OSError:
                pdir = os.path.expanduser("~")
            self.prints_btn.set_filename(pdir)
            prow.pack_start(self.prints_btn, True, True, 0)
            self.prints_now_btn = Gtk.Button(label="Save now")
            self.prints_now_btn.set_tooltip_text(
                "Copy the card's new printouts here now, without a transfer")
            self.prints_now_btn.connect("clicked", lambda *_: self.save_prints_now())
            prow.pack_start(self.prints_now_btn, False, False, 0)
            outer.pack_start(prow, False, False, 0)

            # --- preview ---------------------------------------------------
            head = Gtk.Box(spacing=6)
            head.pack_start(self.heading("What goes on the card"), False, False, 0)
            self.count_label = Gtk.Label(xalign=1)
            head.pack_end(self.count_label, False, False, 0)
            outer.pack_start(head, False, False, 0)
            # include, folder, card name, size, source, status, note, fg colour, index, can-toggle
            self.store = Gtk.ListStore(bool, str, str, str, str, str, str, str, int, bool)
            tv = Gtk.TreeView(model=self.store)
            tv.set_search_column(2)
            tog = Gtk.CellRendererToggle()
            tog.connect("toggled", self.on_toggle)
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
            sw.add(tv)
            outer.pack_start(sw, True, True, 0)
            self.warn_label = Gtk.Label(xalign=0)
            self.warn_label.set_line_wrap(True)
            outer.pack_start(self.warn_label, False, False, 0)

            # --- log and go ------------------------------------------------
            exp = Gtk.Expander(label="Log")
            self.log_view = Gtk.TextView(editable=False, monospace=True,
                                         wrap_mode=Gtk.WrapMode.WORD_CHAR)
            lsw = Gtk.ScrolledWindow()
            lsw.set_min_content_height(120)
            lsw.add(self.log_view)
            exp.add(lsw)
            self.log_expander = exp
            outer.pack_start(exp, False, False, 0)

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
            self.refresh_cards()
            self.update_cfg_label()
            self.show_all()

        # --- helpers -------------------------------------------------------
        def heading(self, text):
            lab = Gtk.Label(xalign=0)
            lab.set_markup(f"<b>{GLib.markup_escape_text(text)}</b>")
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

        def sources(self):
            return {k: (self.src_btn[k].get_filename() or "") for k in sdcore.ORDER}

        def enabled(self):
            return {k: self.src_check[k].get_active() for k in sdcore.ORDER}

        def save_conf(self):
            self.conf.update({
                "sources": self.sources(), "enabled": self.enabled(),
                "blank_tapes": self.opt_blank.get_active(),
                "folders": self.opt_folders.get_active(),
                "replace": self.opt_replace.get_active(),
                "tidy": self.opt_tidy.get_active(),
                "prune": self.opt_prune.get_active(),
                "write_cfg": self.opt_cfg.get_active(),
                "save_prints": self.opt_prints.get_active(),
                "prints_dir": self.prints_btn.get_filename() or self.conf.get("prints_dir", ""),
                "settings": dataclasses.asdict(self.settings)})
            try:
                sdcore.save_config(self.conf)
            except OSError:
                pass

        def set_busy(self, busy):
            self.busy = busy
            for w in (self.card_combo, self.format_btn, self.eject_btn, self.backup_btn,
                      self.flash_btn,
                      self.opt_blank, self.opt_folders,
                      self.opt_replace, self.opt_tidy, self.opt_prune,
                      self.opt_cfg, self.read_cfg_btn, *self.src_check.values(),
                      self.opt_prints, self.prints_btn, self.prints_now_btn,
                      *self.src_btn.values()):
                w.set_sensitive(not busy)
            self.go_btn.set_label("Cancel" if busy else "Transfer to card")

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
                elif not c.mountpoint:
                    text = "FAT32, not mounted — it will be mounted when you transfer."
                    ok = True
                else:
                    text = f"FAT32, mounted at {GLib.markup_escape_text(c.mountpoint)}."
                    ok = True
                self.format_btn.set_sensitive(c.removable and not self.busy)
                self.eject_btn.set_sensitive(bool(c.mountpoint) and not self.busy)
            else:
                text = ("A folder, not a detected card. Files are laid out the same way; "
                        "copy them onto a FAT32 card yourself.")
                ok = True
                self.format_btn.set_sensitive(False)
                self.eject_btn.set_sensitive(False)
            path = self.card_path()
            if ok and path and os.path.isdir(path):
                n = len(sdcore.card_prints(path))
                if n:
                    text += f"  {n} printout{'s' if n != 1 else ''} on it in /PRINTS."
            self.card_status.set_markup(text)
            self.card_ok = ok
            self.rescan()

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
                "recorded and disks you made on the CoCo. You will be asked for your "
                "password.", Gtk.ButtonsType.OK_CANCEL)
            if r != Gtk.ResponseType.OK:
                return
            self.set_busy(True)
            self.progress.set_text("formatting…")

            def work():
                try:
                    mp = sdcore.format_fat32(c)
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

        # --- backup --------------------------------------------------------
        def backup(self):
            if self.busy:
                return
            c = self.current_card()
            if c is None:
                self.message(Gtk.MessageType.ERROR, "No card to back up.")
                return
            if isinstance(c, sdcore.Card) and not c.fat32:
                self.message(Gtk.MessageType.ERROR, "This card is not FAT32.",
                             "There is no CoCo card on it to back up.")
                return
            d = Gtk.FileChooserDialog(title="Save the backup in", transient_for=self,
                                      action=Gtk.FileChooserAction.SELECT_FOLDER)
            d.add_buttons("Cancel", Gtk.ResponseType.CANCEL,
                          "Back up here", Gtk.ResponseType.OK)
            dest = self.conf.get("backup_dir") or os.path.expanduser("~")
            os.makedirs(dest, exist_ok=True)
            d.set_current_folder(dest)
            r = d.run()
            dest = d.get_filename()
            d.destroy()
            if r != Gtk.ResponseType.OK or not dest:
                return
            try:
                card = self.ensure_mounted()
            except Exception as e:         # noqa: BLE001
                self.message(Gtk.MessageType.ERROR, "Could not mount the card", str(e))
                return
            label = (c.label or c.model) if isinstance(c, sdcore.Card) \
                else os.path.basename(str(c).rstrip("/"))
            self.conf["backup_dir"] = dest
            self.save_conf()
            self.log_expander.set_expanded(True)
            self.log(f"--- backup of {card} to {dest}")
            self.cancel_flag = False
            self.set_busy(True)

            def work():
                try:
                    res = sdcore.backup_card(
                        card, dest, label=label,
                        log=lambda t: GLib.idle_add(self.log, t),
                        progress=lambda f, t: GLib.idle_add(self.set_progress, f, t),
                        cancel=lambda: self.cancel_flag)
                    GLib.idle_add(self.after_backup, res, None)
                except sdcore.Cancelled:
                    GLib.idle_add(self.after_backup, None, "cancelled")
                except Exception as e:     # noqa: BLE001
                    GLib.idle_add(self.after_backup, None, str(e))
            threading.Thread(target=work, daemon=True).start()

        def after_backup(self, res, error):
            self.set_busy(False)
            self.card_changed()
            if error == "cancelled":
                self.progress.set_text("backup cancelled")
                self.log("backup cancelled — nothing was saved")
                return
            if error:
                self.progress.set_text("backup failed")
                self.log(f"BACKUP FAILED: {error}")
                self.message(Gtk.MessageType.ERROR, "Backup failed", error)
                return
            path, n, size = res
            self.progress.set_text("backup done")
            self.message(Gtk.MessageType.INFO, "Backup saved and checked.",
                         f"{n} files, {size / 1024:.0f} KB, in\n{path}\n\n"
                         "To restore, unzip it onto a FAT32 card.")

        # --- the board -----------------------------------------------------
        def flash_fpga(self):
            """Put a firmware zip on the board.

            The card and the board are two halves of setting the machine up,
            so this saves a trip to a terminal.  The zip is the build's one
            portable form (the project's `make` writes it into release/), and
            its own flash.sh does the programming."""
            if self.busy:
                return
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
            for folder in (self.conf.get("firmware_dir"), sdcore.firmware_folder(),
                           os.path.expanduser("~/Downloads")):
                if folder and os.path.isdir(folder):
                    newest = sdcore.find_firmware(folder)
                    if newest:
                        d.set_filename(newest[0])
                    else:
                        d.set_current_folder(folder)
                    break
            r = d.run()
            path = d.get_filename()
            d.destroy()
            if r != Gtk.ResponseType.OK or not path:
                return
            self.conf["firmware_dir"] = os.path.dirname(path)
            self.save_conf()
            try:
                fw = sdcore.read_firmware(path)
            except ValueError as e:
                self.message(Gtk.MessageType.ERROR, "That zip cannot be flashed.",
                             str(e))
                return
            try:
                when = datetime.datetime.fromisoformat(fw.built).strftime("%-d %b %Y %H:%M")
            except ValueError:
                when = "?"
            detail = (f"Firmware {fw.version}, built {when}, "
                      f"{fw.size / 1024 / 1024:.1f} MB, from\n"
                      f"{os.path.basename(fw.path)}.\n\n"
                      "It goes to the board's SPI flash, so it survives a power "
                      "cycle and replaces what is on there now. The board must "
                      "be plugged in over USB.")
            d = Gtk.MessageDialog(transient_for=self, modal=True,
                                  message_type=Gtk.MessageType.QUESTION,
                                  buttons=Gtk.ButtonsType.OK_CANCEL,
                                  text=f"Program firmware {fw.version} onto the board?")
            d.format_secondary_text(detail)
            r = d.run()
            d.destroy()
            if r != Gtk.ResponseType.OK:
                return
            self.log_expander.set_expanded(True)
            self.log(f"--- flashing {fw.path}")
            self.cancel_flag = False
            self.set_busy(True)
            self.set_progress(0.0, "programming the board")

            def work():
                try:
                    rc = sdcore.flash_firmware(
                        path, "flash",
                        log=lambda t: GLib.idle_add(self.log, t))
                    GLib.idle_add(self.after_flash, rc, None)
                except Exception as e:         # noqa: BLE001
                    GLib.idle_add(self.after_flash, 1, str(e))
            threading.Thread(target=work, daemon=True).start()

        def after_flash(self, rc, error):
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
                         "Power-cycle it to start on the new build.")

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
        def update_cfg_label(self):
            s = self.settings
            parts = [["ART OFF", "ART A", "ART B"][s.artifact],
                     "PAL" if s.pal else "NTSC", "MONITOR" if s.dvi else "TV"]
            self.cfg_label.set_markup(
                f"<small>${s.word():04X}: {GLib.markup_escape_text(', '.join(parts))}</small>")

        def edit_settings(self):
            d = SettingsDialog(self, self.settings)
            while True:
                r = d.run()
                if r == 1:
                    d.load(sdcore.Settings())
                    continue
                if r == Gtk.ResponseType.OK:
                    self.settings = d.result()
                    self.opt_cfg.set_active(True)
                break
            d.destroy()
            self.update_cfg_label()
            self.rescan()

        def read_card_cfg(self):
            card = self.card_path()
            p = None
            if card and os.path.isdir(card):
                for n in os.listdir(card):
                    if n.upper() == "COCO2.CFG":
                        p = os.path.join(card, n)
            if not p:
                self.message(Gtk.MessageType.INFO, "This card has no COCO2.CFG yet.")
                return
            got = sdcore.parse_cfg(sdcore.read(p))
            if not got:
                self.message(Gtk.MessageType.WARNING, "COCO2.CFG on the card is not valid.")
                return
            s, boot = got
            self.settings = s
            self.update_cfg_label()
            self.log(f"read COCO2.CFG: settings ${s.word():04X}"
                     + (f"; the retired boot-ROM field holds {boot}, which the "
                        "CoCo ignores" if boot else ""))
            if boot:
                self.message(Gtk.MessageType.INFO, "Settings loaded from the card.",
                             "This card still has a boot ROM saved in it from an "
                             "older build. The CoCo ignores it, and writing "
                             "COCO2.CFG clears it.")

        # --- preview -------------------------------------------------------
        def rescan(self):
            if self.busy:
                return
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
                enabled=self.enabled(), drop=self.drop, keep=self.keep)
            cut = {n for k, n in self.plan.hidden if k != "root"}

            def past_end(it):
                """Past the 128th entry: a file at the top of a card folder, or
                anything in a folder whose own entry did not fit."""
                if it.sub:
                    return it.sub.split("/")[0].upper() + "/" in cut
                return it.card_name in cut

            self.store.clear()
            shown = sorted(range(len(self.items)), key=lambda i: (
                sdcore.ORDER.index(self.items[i].kind), self.items[i].sub,
                self.items[i].gen.startswith("blank"), self.items[i].card_name))
            for idx in shown:
                it = self.items[idx]
                colour = ""
                if it.status == "skip":
                    colour = "#c01c28"
                elif it.status in ("off", "same", "keep"):
                    colour = "#77767b"
                note = it.note
                if past_end(it) and it.status not in ("skip", "off"):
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
                    ticked, it.where, it.card_name,
                    f"{it.size / 1024:.1f} K", origin,
                    STATUS_TEXT.get(it.status, it.status), note, colour or None, idx,
                    can])
            n = len(self.plan.catalogue)
            colour = "#c01c28" if n > sdcore.MAX_ENTRIES else "#26a269"
            self.count_label.set_markup(
                f"menu entries <span foreground='{colour}'><b>{n}</b></span> / {sdcore.MAX_ENTRIES}")
            warn = list(self.plan.warnings)
            self.warn_label.set_markup("\n".join(
                f"<span foreground='#c64600'>⚠ {GLib.markup_escape_text(w)}</span>" for w in warn))
            self.go_btn.set_sensitive(self.busy or (getattr(self, "card_ok", False)
                                                    and bool(self.card_path() or
                                                             isinstance(self.current_card(), sdcore.Card))))

        def on_toggle(self, cell, path):
            idx = self.store[path][8]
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
            self.replan()
            plan = self.plan
            if plan.hidden:
                r = self.message(Gtk.MessageType.WARNING,
                                 f"{len(plan.hidden)} entries will not show in the menu",
                                 plan.warnings[0] + "\n\nTransfer anyway?",
                                 Gtk.ButtonsType.OK_CANCEL)
                if r != Gtk.ResponseType.OK:
                    return
            gone = [it for it in plan.items if it.status == "remove"]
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
            self.save_conf()
            self.log_expander.set_expanded(True)
            self.log(f"--- transfer to {card}")
            self.cancel_flag = False
            self.set_busy(True)

            def log(t):
                GLib.idle_add(self.log, t)

            def progress(frac, text):
                GLib.idle_add(self.set_progress, frac, text)

            prints_to = (self.prints_btn.get_filename()
                         if self.opt_prints.get_active() else None)

            def work():
                try:
                    if prints_to:
                        n = sdcore.save_prints(card, prints_to, log=log)
                        if n:
                            log(f"{len(n)} printout(s) saved to {prints_to}")
                    problems = sdcore.execute(
                        card, plan, log=log, progress=progress,
                        cancel=lambda: self.cancel_flag)
                    GLib.idle_add(self.after_transfer, problems, None)
                except sdcore.Cancelled:
                    GLib.idle_add(self.after_transfer, [], "cancelled")
                except Exception as e:     # noqa: BLE001
                    GLib.idle_add(self.after_transfer, [], str(e))
            threading.Thread(target=work, daemon=True).start()

        def save_prints_now(self):
            if self.busy:
                return
            try:
                card = self.ensure_mounted()
            except Exception as e:         # noqa: BLE001
                self.message(Gtk.MessageType.ERROR, "Could not mount the card", str(e))
                return
            dest = self.prints_btn.get_filename()
            if not card or not os.path.isdir(card) or not dest:
                return
            self.save_conf()
            self.log_expander.set_expanded(True)
            try:
                done = sdcore.save_prints(card, dest, log=self.log)
            except Exception as e:         # noqa: BLE001
                self.message(Gtk.MessageType.ERROR, "Could not save the printouts", str(e))
                return
            if done:
                self.message(Gtk.MessageType.INFO,
                             f"{len(done)} printout{'s' if len(done) != 1 else ''} saved",
                             f"In {dest}, each as .TXT and .pdf.")
            else:
                n = len(sdcore.card_prints(card))
                self.message(Gtk.MessageType.INFO, "No new printouts",
                             "Every printout on the card is already saved." if n else
                             "There are none on the card. The CoCo files each print job "
                             "in /PRINTS, which a transfer makes.")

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
            self.message(Gtk.MessageType.INFO if not problems else Gtk.MessageType.WARNING,
                         msg, detail)

        def on_close(self, *_):
            if self.busy:
                self.message(Gtk.MessageType.WARNING, "A transfer is still running.",
                             "Wait for it to finish or cancel it first.")
                return True
            self.save_conf()
            return False

    class App(Gtk.Application):
        def __init__(self):
            # A snapshot run (COCO2SD_SNAPSHOT, below) must not hand itself to
            # a copy the user already has open -- that only raises their
            # window -- so it runs as an instance of its own.
            flags = (Gio.ApplicationFlags.NON_UNIQUE
                     if os.environ.get("COCO2SD_SNAPSHOT") else Gio.ApplicationFlags.FLAGS_NONE)
            super().__init__(application_id="org.coco2fpga.SdCard", flags=flags)

        def do_activate(self):
            win = self.get_active_window() or Window(self)
            win.present()
            shot = os.environ.get("COCO2SD_SNAPSHOT")
            if shot:            # for testing: render the window to a PNG and quit
                off = Gtk.OffscreenWindow()

                def move():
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

    Gdk.set_program_class("coco2-sdcard")
    GLib.set_prgname("coco2-sdcard")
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
