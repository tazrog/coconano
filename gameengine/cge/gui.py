"""gui.py -- the CoCo2 Game Engine's editor (GTK 3, drawn without cairo).

    +--------------+-------------------------------+------------------+
    | sections     |                               | what helps with  |
    | project      |  the script, the sprite       | this section:    |
    | toolbox  ->  |  canvas, the build, or the    | help and colours,|
    | sprites  ->  |  reference                    | sprite settings, |
    |              +-------------------------------+ the memory map   |
    |              |  messages                     | and the files    |
    +--------------+-------------------------------+------------------+

Drag and drop: a toolbox statement, a sprite or a colour into the script; a
picture onto the canvas or the sprite list; sprites and frames into a new
order; a project folder or script onto the window; the built disk or tape
out to a file manager (the SD card)."""
import copy, json, os, re, subprocess, sys
import gi
gi.require_version('Gtk', '3.0')
gi.require_version('Gdk', '3.0')
gi.require_version('GdkPixbuf', '2.0')
from gi.repository import Gtk, Gdk, GdkPixbuf, GLib, Pango
from . import modes, sprites as spr, compiler, build, reference, help as hlp

EXAMPLES = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'examples'))
ORDER = ['blank', 'starter', 'breakout', 'spaceraid', 'snake', 'artifact', 'cityflight', 'mapper']
GAMES = os.path.expanduser('~/CoCo2Games')


def templates():
    """Every example that can start a new game: (folder, title, about, memory, sprites)."""
    out = []
    for d in sorted(os.listdir(EXAMPLES), key=lambda d: (ORDER.index(d) if d in ORDER else 99, d)):
        pj = os.path.join(EXAMPLES, d, 'project.json')
        if os.path.exists(pj):
            p = json.load(open(pj))
            t = p.get('template')
            if t:
                sj = os.path.join(EXAMPLES, d, 'sprites.json')
                out.append((os.path.join(EXAMPLES, d), t['title'], t['about'], p.get('memory', '32K'),
                            spr.load(sj) if os.path.exists(sj) else []))
    return out
TEXT_TARGETS = [Gtk.TargetEntry.new('UTF8_STRING', 0, 1), Gtk.TargetEntry.new('text/plain', 0, 1)]
URI_TARGETS = [Gtk.TargetEntry.new('text/uri-list', 0, 2)]
ROW_TARGET = Gtk.TargetEntry.new('GTK_TREE_MODEL_ROW', Gtk.TargetFlags.SAME_WIDGET, 0)
PICTURE = re.compile(r'\.(png|jpe?g|gif|bmp|tiff?|webp|xpm|ico)$', re.I)


# --- pictures without cairo ----------------------------------------------------------------
def shade(c, a):
    return tuple(int(v * (1 - a)) for v in c)


def pixbuf(data, w, h):
    return GdkPixbuf.Pixbuf.new_from_bytes(GLib.Bytes.new(bytes(data)), GdkPixbuf.Colorspace.RGB,
                                           False, 8, w, h, w * 3)


def swatch_pixbuf(c, w=30, h=22):
    pb = GdkPixbuf.Pixbuf.new(GdkPixbuf.Colorspace.RGB, False, 8, w, h)
    pb.fill((c[0] << 24) | (c[1] << 16) | (c[2] << 8) | 0xFF)
    return pb


def see_pixbuf(w=22, h=18):
    """See-through's swatch: grey checks."""
    out = bytearray()
    for y in range(h):
        for x in range(w):
            out += bytes((190, 190, 190) if ((x // 5) + (y // 5)) % 2 else (130, 130, 130))
    return pixbuf(out, w, h)


def seen(sp, c):
    """Is pixel c see-through?  (-1; or an older file's "transparent" colour)"""
    t = sp.get('transparent')
    return c < 0 or (t is not None and c == t)


def sprite_picture(sp, frame=0, maxw=48, maxh=36, bg=None):
    """A sprite at its on-screen shape, as large as fits maxw x maxh."""
    m = modes.get(sp['mode'])
    pal = m.colours(int(sp.get('css', 0)))
    W, H = sp['w'], sp['h']
    k = max(1, min(8, maxw // max(1, W * m.dots[0]), maxh // max(1, H * m.dots[1])))
    cw, ch = k * m.dots[0], k * m.dots[1]
    if bg is None:
        bg = pal[0] if m.kind == 'bitmap' else (0, 0, 0)
    t = sp.get('transparent')
    f = sp['frames'][min(frame, len(sp['frames']) - 1)]
    out = bytearray()
    if m.name == 'RG6A':
        # as the Nano shows it: the dots through its artifact filter, with
        # two dark dots each side so the edges fringe as on the screen
        k = max(1, cw // 2)
        for y in range(H):
            bits = [0, 0]
            for c in f[y]:
                c = 0 if seen(sp, c) else c
                bits += [(c >> 1) & 1, c & 1]
            line = b''.join(bytes(rgbv) * k for rgbv in modes.artifact_row(bits + [0, 0], int(sp.get('css', 0))))
            out += line * ch
        pb = pixbuf(out, (2 * W + 4) * k, H * ch)
        W, cw = W + 2, 2 * k
    else:
        for y in range(H):
            out += b''.join(bytes(bg if seen(sp, c) else pal[min(c, len(pal) - 1)]) * cw
                            for c in f[y]) * ch
        pb = pixbuf(out, W * cw, H * ch)
    if W * cw > maxw or H * ch > maxh:
        s = min(maxw / (W * cw), maxh / (H * ch))
        pb = pb.scale_simple(max(1, int(W * cw * s)), max(1, int(H * ch * s)), GdkPixbuf.InterpType.NEAREST)
    return pb


def card(title, child, expanded=True):
    """A panel section: a title over its contents, folding away."""
    e = Gtk.Expander(expanded=expanded)
    lab = Gtk.Label(xalign=0)
    lab.set_markup('<b>%s</b>' % GLib.markup_escape_text(title))
    e.set_label_widget(lab)
    child.set_margin_start(6)
    child.set_margin_top(4)
    child.set_margin_bottom(6)
    e.add(child)
    return e


def file_uri_paths(data):
    out = []
    for u in data.get_uris() or []:
        try:
            out.append(GLib.filename_from_uri(u)[0])
        except GLib.Error:
            pass
    return out


# --- the project -----------------------------------------------------------------------------
class Project:
    def __init__(self):
        self.dir = None
        self.name = 'GAME'
        self.memory = '32K'
        self.script = ''
        self.sprites = []
        self.dirty = False

    def load(self, d):
        self.dir = os.path.abspath(d)
        pj = os.path.join(d, 'project.json')
        p = json.load(open(pj)) if os.path.exists(pj) else {}
        self.name = p.get('name', build.safe_name(os.path.basename(self.dir)))
        self.memory = p.get('memory', '32K')
        sc = os.path.join(d, p.get('script', 'game.cgs'))
        self.script = open(sc).read() if os.path.exists(sc) else ''
        sj = os.path.join(d, p.get('sprites', 'sprites.json'))
        self.sprites[:] = spr.load(sj) if os.path.exists(sj) else []      # (migrated)
        self.dirty = False

    def save(self):
        os.makedirs(self.dir, exist_ok=True)
        json.dump({'name': self.name, 'memory': self.memory, 'script': 'game.cgs', 'sprites': 'sprites.json'},
                  open(os.path.join(self.dir, 'project.json'), 'w'), indent=1)
        open(os.path.join(self.dir, 'game.cgs'), 'w').write(self.script)
        spr.save(os.path.join(self.dir, 'sprites.json'), self.sprites)
        self.dirty = False

    def as_build(self):
        return {'name': self.name, 'memory': self.memory, 'script': 'game.cgs', 'sprites': 'sprites.json',
                'dir': self.dir}


# --- the script editor --------------------------------------------------------------------
class ScriptView(Gtk.Box):
    KW = re.compile(r'\b(%s)\b' % '|'.join(sorted(compiler.KEYWORDS | set(compiler.FUNCS) |
                                                 set(modes.MODES) | set(modes.ALIASES), key=len, reverse=True)), re.I)

    def __init__(self, changed, cursor_moved):
        super().__init__(orientation=Gtk.Orientation.VERTICAL)
        self.changed, self.cursor_moved = changed, cursor_moved
        self.buf = Gtk.TextBuffer()
        self.view = Gtk.TextView(buffer=self.buf, monospace=True)
        self.view.set_left_margin(6)
        self.view.set_hexpand(True)
        self.nums = Gtk.TextView(editable=False, cursor_visible=False, monospace=True)
        self.nums.set_right_margin(6)
        self.nums.set_left_margin(4)
        self.nums.set_justification(Gtk.Justification.RIGHT)
        self.nums.get_style_context().add_class('dim-label')
        self.nums.set_can_focus(False)
        self.nlines = 0
        tt = self.buf.get_tag_table()
        for name, props in [('kw', {'foreground': '#3B7FE0', 'weight': Pango.Weight.BOLD}),
                            ('num', {'foreground': '#D07A10'}), ('str', {'foreground': '#3A9A3A'}),
                            ('rem', {'foreground': '#8A8A8A', 'style': Pango.Style.ITALIC}),
                            ('error', {'background': '#7A2020'})]:
            t = Gtk.TextTag(name=name)
            for k, v in props.items():
                t.set_property(k, v)
            tt.add(t)
        self.buf.connect('changed', self.on_changed)
        self.buf.connect('notify::cursor-position', self.on_cursor)
        sw = Gtk.ScrolledWindow()
        row = Gtk.Box()
        row.pack_start(self.nums, False, False, 0)
        row.pack_start(self.view, True, True, 0)
        sw.add(row)
        sw.set_vexpand(True)
        self.pack_start(sw, True, True, 0)
        self.status = Gtk.Label(xalign=0)
        self.status.set_margin_start(6)
        self.pack_start(self.status, False, False, 2)
        self._hl = None

    def set_text(self, t):
        self.buf.set_text(t)
        self.number()
        self.highlight()

    def get_text(self):
        return self.buf.get_text(self.buf.get_start_iter(), self.buf.get_end_iter(), False)

    def insert(self, text):
        """At the cursor; a whole statement on a line of its own."""
        it = self.buf.get_iter_at_mark(self.buf.get_insert())
        if '\n' in text or (re.match(r'[A-Z]+\b', text) and len(text.split()) > 1):
            if it.get_line_offset():
                it.forward_to_line_end()
                text = '\n' + text
            elif not it.ends_line():
                text += '\n'
        self.buf.insert(it, text)
        self.view.grab_focus()

    def number(self):
        n = self.buf.get_line_count()
        if n != self.nlines:
            self.nlines = n
            self.nums.get_buffer().set_text('\n'.join(str(i) for i in range(1, n + 1)))

    def on_changed(self, *_):
        self.number()
        self.buf.remove_tag_by_name('error', self.buf.get_start_iter(), self.buf.get_end_iter())
        self.changed()
        if self._hl:
            GLib.source_remove(self._hl)
        self._hl = GLib.timeout_add(250, self.highlight)

    def on_cursor(self, *_):
        it = self.buf.get_iter_at_mark(self.buf.get_insert())
        self.status.set_text('line %d, column %d' % (it.get_line() + 1, it.get_line_offset() + 1))
        self.cursor_moved()

    def cursor_word(self):
        """The word the cursor is in, and the text up to the end of its line
        (to find the MODE in force)."""
        it = self.buf.get_iter_at_mark(self.buf.get_insert())
        ls = it.copy()
        ls.set_line_offset(0)
        le = it.copy()
        if not le.ends_line():
            le.forward_to_line_end()
        line = self.buf.get_text(ls, le, False)
        col = it.get_line_offset()
        word = ''
        for m in re.finditer(r'[A-Za-z_][A-Za-z0-9_]*', line):
            if m.start() <= col <= m.end():
                word = m.group().upper()
        return word, self.buf.get_text(self.buf.get_start_iter(), le, False)

    def highlight(self):
        self._hl = None
        b = self.buf
        s, e = b.get_start_iter(), b.get_end_iter()
        for t in ('kw', 'num', 'str', 'rem'):
            b.remove_tag_by_name(t, s, e)
        in_asm = False
        pos = 0
        for line in self.get_text().split('\n'):
            u = line.strip().upper()
            if u == 'ASM':
                in_asm = True
            elif u == 'END ASM':
                in_asm = False
            elif not in_asm:
                cut = len(line)
                for m in re.finditer(r'"[^"]*"|\'|\bREM\b', line, re.I):
                    if m.group().startswith('"'):
                        self.tag('str', pos + m.start(), pos + m.end())
                    else:
                        cut = m.start()
                        self.tag('rem', pos + cut, pos + len(line))
                        break
                code = line[:cut]
                for m in self.KW.finditer(code):
                    if code[:m.start()].count('"') % 2 == 0:
                        self.tag('kw', pos + m.start(), pos + m.end())
                for m in re.finditer(r'\b\d+\b|&H[0-9A-F]+|\$[0-9A-F]+', code, re.I):
                    if code[:m.start()].count('"') % 2 == 0:
                        self.tag('num', pos + m.start(), pos + m.end())
            pos += len(line) + 1
        return False

    def tag(self, name, a, b):
        self.buf.apply_tag_by_name(name, self.buf.get_iter_at_offset(a), self.buf.get_iter_at_offset(b))

    def mark_error(self, line, jump=True):
        if line < 1 or line > self.buf.get_line_count():
            return
        s = self.buf.get_iter_at_line(line - 1)
        e = s.copy()
        e.forward_to_line_end()
        self.buf.apply_tag_by_name('error', s, e)
        if jump:
            self.buf.place_cursor(s)
            self.view.scroll_to_iter(s, 0.2, False, 0, 0)
            self.view.grab_focus()


# --- the sprite editor ------------------------------------------------------------------------
class SpriteEditor(Gtk.Box):
    """The canvas and its tools (the centre); .side its settings (the right
    panel); .list the project's sprites (the left panel)."""
    TOOLS = [('Pencil', '✎'), ('Line', '╱'), ('Box', '▭'), ('Fill', '▧'), ('Picker', '⌖')]

    def __init__(self, project, changed, say):
        super().__init__(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        self.p, self.changed, self.say = project, changed, say
        self.cur = None
        self.frame = 0
        self.colour = 1
        self.tool = 'Pencil'
        self.zoom = 12
        self.drag = None
        self.hover = None
        self.undo = []
        self.anim = 0
        self.loading = False
        self.swatches = []
        self._picking = False
        for m in ('start', 'end', 'top'):
            getattr(self, 'set_margin_' + m)(6)
        tb = Gtk.Box(spacing=2)
        first = None
        for t, sym in self.TOOLS:
            b = Gtk.RadioButton.new_with_label_from_widget(first, '%s %s' % (sym, t))
            b.set_mode(False)
            first = first or b
            b.connect('toggled', lambda w, t=t: w.get_active() and setattr(self, 'tool', t))
            tb.pack_start(b, False, False, 0)
        tb.pack_start(Gtk.Separator(orientation=Gtk.Orientation.VERTICAL), False, False, 4)
        for label, tip, fn in [('↶', 'Undo', self.on_undo),
                               ('⇆', 'Flip across', lambda *a: self.edit(self.flip_h)),
                               ('⇅', 'Flip up and down', lambda *a: self.edit(self.flip_v)),
                               ('←', 'Move left', lambda *a: self.edit(lambda f: self.shift(f, -1, 0))),
                               ('→', 'Move right', lambda *a: self.edit(lambda f: self.shift(f, 1, 0))),
                               ('↑', 'Move up', lambda *a: self.edit(lambda f: self.shift(f, 0, -1))),
                               ('↓', 'Move down', lambda *a: self.edit(lambda f: self.shift(f, 0, 1))),
                               ('Clear', 'Clear the frame', lambda *a: self.edit(self.clear)),
                               ('Picture…', 'Bring in a picture (or drop one on the canvas)', self.on_import),
                               ('−', 'Zoom out', lambda *a: self.zoom_by(-2)),
                               ('+', 'Zoom in', lambda *a: self.zoom_by(2))]:
            b = Gtk.Button(label=label)
            b.set_tooltip_text(tip)
            b.connect('clicked', fn)
            tb.pack_start(b, False, False, 0)
        self.pack_start(tb, False, False, 0)
        self.palbox = Gtk.Box(spacing=2)
        self.pack_start(self.palbox, False, False, 0)
        self.image = Gtk.Image(halign=Gtk.Align.START, valign=Gtk.Align.START)
        self.canvas = Gtk.EventBox()
        self.canvas.add(self.image)
        self.canvas.add_events(Gdk.EventMask.BUTTON_PRESS_MASK | Gdk.EventMask.BUTTON_RELEASE_MASK |
                               Gdk.EventMask.POINTER_MOTION_MASK | Gdk.EventMask.SCROLL_MASK |
                               Gdk.EventMask.LEAVE_NOTIFY_MASK)
        self.canvas.connect('button-press-event', self.on_press)
        self.canvas.connect('button-release-event', self.on_release)
        self.canvas.connect('motion-notify-event', self.on_motion)
        self.canvas.connect('scroll-event', self.on_scroll)
        self.canvas.connect('leave-notify-event', lambda *a: self.set_hover(None))
        self.canvas.drag_dest_set(Gtk.DestDefaults.ALL, URI_TARGETS, Gdk.DragAction.COPY)
        self.canvas.connect('drag-data-received', self.on_canvas_drop)
        csw = Gtk.ScrolledWindow()
        csw.add(self.canvas)
        csw.set_vexpand(True)
        self.pack_start(csw, True, True, 0)
        self.where = Gtk.Label(xalign=0)
        self.pack_start(self.where, False, False, 0)
        self.hint = Gtk.Label(xalign=0, wrap=True)
        self.hint.get_style_context().add_class('dim-label')
        self.pack_start(self.hint, False, False, 2)
        self.list = self.make_list()
        self.side = self.make_side()
        GLib.timeout_add(170, self.tick)

    # --- the sprite list: thumbnails; drag into the script, drag to reorder,
    # drop pictures on it to make sprites
    def make_list(self):
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        self.store = Gtk.ListStore(GdkPixbuf.Pixbuf, str, str, int)    # picture, label, mode, index
        tv = Gtk.TreeView(model=self.store, headers_visible=False)
        tv.append_column(Gtk.TreeViewColumn('', Gtk.CellRendererPixbuf(), pixbuf=0))
        tv.append_column(Gtk.TreeViewColumn('', Gtk.CellRendererText(), markup=1))
        tv.get_selection().connect('changed', self.on_pick)
        tv.enable_model_drag_source(Gdk.ModifierType.BUTTON1_MASK, [ROW_TARGET] + TEXT_TARGETS,
                                    Gdk.DragAction.MOVE | Gdk.DragAction.COPY)
        tv.enable_model_drag_dest([ROW_TARGET] + URI_TARGETS, Gdk.DragAction.MOVE | Gdk.DragAction.COPY)
        tv.connect('drag-data-get', self.on_list_drag_get)
        tv.connect('drag-data-received', self.on_list_drop)
        self.store.connect('row-deleted', self.on_reordered)
        tv.set_tooltip_text('Drag a sprite into the script to draw it there, or up and down to reorder.  '
                            'Drop pictures here to make new sprites.')
        self.tv = tv
        sw = Gtk.ScrolledWindow()
        sw.set_min_content_height(140)
        sw.add(tv)
        box.pack_start(sw, True, True, 0)
        bb = Gtk.Box(spacing=2)
        for label, fn in [('New', self.on_new), ('Copy', self.on_dup), ('Delete', self.on_del)]:
            b = Gtk.Button(label=label)
            b.connect('clicked', fn)
            bb.pack_start(b, True, True, 0)
        box.pack_start(bb, False, False, 0)
        return box

    def row_markup(self, s):
        return '<b>%s</b>\n<small>%s  %d × %d%s</small>' % (
            GLib.markup_escape_text(s['name']), s['mode'], s['w'], s['h'],
            ('  %d frames' % len(s['frames'])) if len(s['frames']) > 1 else '')

    def refresh_list(self, select=None):
        self.loading = True
        self.store.clear()
        for i, s in enumerate(self.p.sprites):
            self.store.append([sprite_picture(s), self.row_markup(s), s['mode'], i])
        self.loading = False
        if self.p.sprites:
            i = select if select is not None else 0
            self.tv.get_selection().select_path(Gtk.TreePath(min(i, len(self.p.sprites) - 1)))
        else:
            self.cur = None
            self.load_props()

    def refresh_row(self):
        if self.cur not in self.p.sprites:
            return
        i = self.p.sprites.index(self.cur)
        if i < len(self.store):
            it = self.store.get_iter(Gtk.TreePath(i))
            self.store.set(it, 0, sprite_picture(self.cur), 1, self.row_markup(self.cur), 2, self.cur['mode'])

    def on_list_drag_get(self, tv, ctx, data, info, time):
        if info == 1:                                   # text: the SPRITE statement
            model, it = tv.get_selection().get_selected()
            if it is not None:
                s = self.p.sprites[model.get_path(it).get_indices()[0]]
                data.set_text('SPRITE %s, 0, 0\n' % s['name'], -1)

    def on_list_drop(self, tv, ctx, x, y, data, info, time):
        if info == 2:                                   # pictures: new sprites
            tv.stop_emission_by_name('drag-data-received')
            made = 0
            for path in file_uri_paths(data):
                if PICTURE.search(path):
                    self.new_from_picture(path)
                    made += 1
            Gtk.drag_finish(ctx, made > 0, False, time)

    def on_reordered(self, model, path):
        """After a drag to a new place: the project's order follows the list's."""
        if self.loading:
            return
        idx = [row[3] for row in self.store]
        if sorted(idx) == list(range(len(self.p.sprites))) and idx != list(range(len(idx))):
            cur = self.cur
            self.p.sprites[:] = [self.p.sprites[i] for i in idx]
            self.changed()
            GLib.idle_add(lambda: self.refresh_list(self.p.sprites.index(cur) if cur in self.p.sprites else 0))

    def on_pick(self, sel):
        if self.loading:
            return
        m, it = sel.get_selected()
        if it is None:
            return
        i = m.get_path(it).get_indices()[0]
        if i >= len(self.p.sprites):
            return
        self.cur = self.p.sprites[i]
        self.frame = 0
        self.undo = []
        self.fit()
        self.load_props()
        self.on_selected(self.cur)

    def on_selected(self, s):
        pass                                            # (the window sets this)

    def unique(self, base):
        names = {s['name'] for s in self.p.sprites}
        base = re.sub(r'[^A-Z0-9_]', '', base.upper()) or 'SPRITE'
        if not base[0].isalpha():
            base = 'S' + base
        base = base[:8]
        if base not in names:
            return base
        n = 2
        while (base[:8 - len(str(n))] + str(n)) in names:
            n += 1
        return base[:8 - len(str(n))] + str(n)

    def on_new(self, *_):
        mode = self.cur['mode'] if self.cur else 'CG6'
        m = modes.get(mode)
        w, h = (8, 8) if m.kind == 'bitmap' else (spr.CELL[m.name][0] * 4, spr.CELL[m.name][1] * 2)
        s = spr.blank(self.unique('SPRITE1'), mode, w, h)
        s['css'] = self.cur.get('css', 0) if self.cur else 0
        self.p.sprites.append(s)
        self.changed()
        self.refresh_list(len(self.p.sprites) - 1)

    def new_from_picture(self, path):
        """A sprite made from a picture, in the current sprite's mode: the
        picture's size, up to a whole screen."""
        mode = self.cur['mode'] if self.cur else 'CG6'
        css = self.cur.get('css', 0) if self.cur else 0
        m = modes.get(mode)
        info = GdkPixbuf.Pixbuf.get_file_info(path)
        iw, ih = (info[1], info[2]) if info and info[0] else (32, 32)
        w = max(1, min(m.w, round(iw / m.dots[0])))
        h = max(1, min(m.h, round(ih / m.dots[1])))
        if m.kind != 'bitmap':
            cw, ch = spr.CELL[m.name]
            w, h = max(cw, w // cw * cw), max(ch, h // ch * ch)
        name = self.unique(os.path.splitext(os.path.basename(path))[0])
        s = spr.blank(name, mode, w, h)
        s['css'] = css
        s['align'] = 'byte' if w >= m.w // 2 else 'pixel'
        self.p.sprites.append(s)
        self.refresh_list(len(self.p.sprites) - 1)
        self.import_file(path)
        self.say('made sprite %s (%d × %d, %s) from %s' % (name, w, h, mode, os.path.basename(path)))

    def on_dup(self, *_):
        if self.cur:
            c = copy.deepcopy(self.cur)
            c['name'] = self.unique(c['name'])
            self.p.sprites.append(c)
            self.changed()
            self.refresh_list(len(self.p.sprites) - 1)

    def on_del(self, *_):
        if self.cur:
            i = self.p.sprites.index(self.cur)
            del self.p.sprites[i]
            self.changed()
            self.refresh_list(max(0, i - 1))

    # --- the settings panel
    def make_side(self):
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        g = Gtk.Grid(column_spacing=6, row_spacing=4)
        r = 0

        def row(label, w, tip=None):
            nonlocal r
            l = Gtk.Label(label=label, xalign=1)
            g.attach(l, 0, r, 1, 1)
            g.attach(w, 1, r, 1, 1)
            w.set_hexpand(True)
            if tip:
                l.set_tooltip_text(tip)
                w.set_tooltip_text(tip)
            r += 1
        self.e_name = Gtk.Entry(max_length=8)
        self.e_name.connect('changed', self.on_props)
        row('Name', self.e_name, 'Its name in the script: SPRITE NAME, x, y')
        self.c_mode = Gtk.ComboBoxText()
        for m in modes.MODES:
            self.c_mode.append(m, modes.label(m))
        self.c_mode.connect('changed', self.on_mode)
        row('Mode', self.c_mode, 'The screen it is drawn for: its colours, and the shape of its pixels')
        self.c_css = Gtk.ComboBoxText()
        self.c_css.append('0', 'colour set 0')
        self.c_css.append('1', 'colour set 1')
        self.c_css.connect('changed', self.on_props)
        row('Colours', self.c_css, 'The colour set to show it in (the game picks one with MODE m, css).  '
            'RG6A: the machine\'s artifact phase')
        self.s_w = Gtk.SpinButton.new_with_range(1, 256, 1)
        self.s_h = Gtk.SpinButton.new_with_range(1, 192, 1)
        self.s_w.connect('value-changed', self.on_size)
        self.s_h.connect('value-changed', self.on_size)
        row('Width', self.s_w)
        row('Height', self.s_h)
        self.c_al = Gtk.ComboBoxText()
        self.c_al.append('pixel', 'any pixel')
        self.c_al.append('byte', 'whole bytes')
        self.c_al.connect('changed', self.on_props)
        row('Moves by', self.c_al, 'Any pixel: smooth, stored once for each pixel offset (more memory).  '
            'Whole bytes: snaps, stored once (best for big pictures).')
        box.pack_start(card('Sprite', g), False, False, 0)
        fb = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        self.fstore = Gtk.ListStore(GdkPixbuf.Pixbuf, str, int)
        iv = Gtk.IconView(model=self.fstore, pixbuf_column=0, text_column=1)
        iv.set_item_width(56)
        iv.set_columns(4)
        iv.set_margin(2)
        iv.set_reorderable(True)
        iv.set_selection_mode(Gtk.SelectionMode.SINGLE)
        iv.connect('selection-changed', self.on_frame_pick)
        self.fstore.connect('row-deleted', self.on_frames_reordered)
        iv.set_tooltip_text('Click a frame to draw it; drag frames to change their order.')
        self.iv = iv
        fb.pack_start(iv, False, False, 0)
        bb = Gtk.Box(spacing=2)
        for label, fn in [('+ New', self.on_add_frame), ('Copy', self.on_copy_frame), ('Delete', self.on_del_frame)]:
            b = Gtk.Button(label=label)
            b.connect('clicked', fn)
            bb.pack_start(b, True, True, 0)
        fb.pack_start(bb, False, False, 0)
        box.pack_start(card('Frames', fb), False, False, 0)
        self.preview = Gtk.Image()
        self.preview.set_size_request(240, 130)
        box.pack_start(card('Preview (on the screen)', self.preview), False, False, 0)
        self.l_mem = Gtk.Label(xalign=0, wrap=True)
        self.l_mem.set_max_width_chars(34)
        box.pack_start(card('Memory and mode', self.l_mem), False, False, 0)
        return box

    def mode(self):
        return modes.get(self.cur['mode'])

    def palette(self):
        return self.mode().colours(int(self.cur.get('css', 0)))

    def fit(self):
        if self.cur:
            m = self.mode()
            self.zoom = max(2, min(40, int(min(720 / (self.cur['w'] * m.dots[0]),
                                                 440 / (self.cur['h'] * m.dots[1])))))

    def load_props(self):
        self.loading = True
        on = self.cur is not None
        for w in (self.e_name, self.c_mode, self.c_css, self.s_w, self.s_h, self.c_al):
            w.set_sensitive(on)
        if on:
            s = self.cur
            m = self.mode()
            self.e_name.set_text(s['name'])
            self.c_mode.set_active_id(s['mode'])
            self.c_css.remove_all()
            for k, n in enumerate(modes.set_names(m.name)):
                self.c_css.append(str(k), n)
            self.c_css.set_active_id(str(s.get('css', 0)))
            if m.kind == 'bitmap':
                self.s_w.set_range(1, m.w)
                self.s_h.set_range(1, m.h)
                self.s_w.set_increments(1, 4)
                self.s_h.set_increments(1, 4)
            else:
                cw, ch = spr.CELL[m.name]
                self.s_w.set_range(cw, m.w)
                self.s_h.set_range(ch, m.h)
                self.s_w.set_increments(cw, cw)
                self.s_h.set_increments(ch, ch)
            self.s_w.set_value(s['w'])
            self.s_h.set_value(s['h'])
            self.c_al.set_active_id(s.get('align', 'pixel'))
            self.c_al.set_sensitive(m.kind == 'bitmap')
            self.colour = min(self.colour, len(self.palette()) - 1)   # (see-through, -1, stays)
        self.loading = False
        self.build_palette()
        self.update_info()
        self.refresh_frames()
        self.redraw()
        self.redraw_preview()

    def update_info(self):
        if not self.cur:
            self.hint.set_text('No sprites yet: press New in the sprite list, or drop a picture on it.')
            self.l_mem.set_text('')
            return
        m = self.mode()
        try:
            _, n = spr.asm(self.cur, 'X')
            mem = '%d bytes in the game.' % n
        except spr.SpriteError as e:
            mem = str(e)
        self.l_mem.set_markup('<b>%s</b>  %s\n<small>%s</small>' % (
            m.name, GLib.markup_escape_text(mem), GLib.markup_escape_text(m.note)))
        tip = 'Left button draws in the chosen colour; right button draws see-through (the screen shows ' \
              'there).  Scroll, or − and +, to zoom.  Drop a picture here to bring it in.'
        if m.kind == 'sg':
            tip += '  The thick squares are bytes: their blocks share one colour, as on the real screen.'
        self.hint.set_text(tip)

    def build_palette(self):
        for c in self.palbox.get_children():
            self.palbox.remove(c)
        self.swatches = []
        if not self.cur:
            return
        self.palbox.pack_start(Gtk.Label(label='Colour'), False, False, 4)
        inks = [(spr.SEE, see_pixbuf(), 'see-through', 'See-through: the screen shows here (also the right '
                 'button).  Not one of the colours, so all of them are free.')]
        inks += [(i, swatch_pixbuf(c, 22, 18), str(i), '%d: %s' % (i, modes.COLOUR_NAMES.get(c, '')))
                 for i, c in enumerate(self.palette())]
        for i, pb, label, tip in inks:
            b = Gtk.ToggleButton()
            bx = Gtk.Box(spacing=3)
            bx.pack_start(Gtk.Image.new_from_pixbuf(pb), False, False, 0)
            bx.pack_start(Gtk.Label(label=label), False, False, 0)
            b.add(bx)
            b.set_tooltip_text(tip)
            b.set_active(i == self.colour)
            b.connect('toggled', self.on_swatch, i)
            b.ink = i
            self.palbox.pack_start(b, False, False, 0)
            if i == spr.SEE:
                self.palbox.pack_start(Gtk.Separator(orientation=Gtk.Orientation.VERTICAL), False, False, 4)
            self.swatches.append(b)
        self.palbox.show_all()

    def on_swatch(self, b, i):
        # set_active() below makes GTK toggle (and "click") the other
        # swatches; those are the program's own changes, not the user's
        if not self._picking:
            self.pick_colour(i)

    def pick_colour(self, i):
        self.colour = i
        self._picking = True
        try:
            for b in self.swatches:
                if b.get_active() != (b.ink == i):
                    b.set_active(b.ink == i)
        finally:
            self._picking = False

    def on_props(self, *_):
        if self.loading or not self.cur:
            return
        name = re.sub(r'[^A-Z0-9_]', '', self.e_name.get_text().upper())[:8]
        if name and name[0].isalpha():
            self.cur['name'] = name
        self.cur['css'] = int(self.c_css.get_active_id() or 0)
        self.cur['align'] = self.c_al.get_active_id() or 'pixel'
        self.changed()
        self.refresh_row()
        self.build_palette()
        self.update_info()
        self.refresh_frames()
        self.redraw()
        self.redraw_preview()

    def on_mode(self, *_):
        if self.loading or not self.cur:
            return
        new = self.c_mode.get_active_id()
        m = modes.get(new)
        s = self.cur
        n = len(m.colours(0))
        w, h = s['w'], s['h']
        if m.kind != 'bitmap':
            cw, ch = spr.CELL[m.name]
            w, h = max(cw, w // cw * cw), max(ch, h // ch * ch)
        s['mode'] = new
        self.resize(min(w, m.w), min(h, m.h))
        for f in s['frames']:
            for row in f:
                for x in range(len(row)):
                    if row[x] >= 0:                    # (see-through stays)
                        row[x] = min(row[x], n - 1)
        self.changed()
        self.fit()
        self.load_props()
        self.refresh_row()

    def on_size(self, *_):
        if self.loading or not self.cur:
            return
        m = self.mode()
        w, h = int(self.s_w.get_value()), int(self.s_h.get_value())
        if m.kind != 'bitmap':
            cw, ch = spr.CELL[m.name]
            w, h = max(cw, round(w / cw) * cw), max(ch, round(h / ch) * ch)
        self.resize(w, h)
        self.changed()
        self.fit()
        self.load_props()
        self.refresh_row()

    def resize(self, w, h):
        s = self.cur
        for k, f in enumerate(s['frames']):
            s['frames'][k] = [[(f[y][x] if y < len(f) and x < len(f[0]) else 0) for x in range(w)] for y in range(h)]
        s['w'], s['h'] = w, h

    # --- frames
    def refresh_frames(self):
        self.loading = True
        self.fstore.clear()
        if self.cur:
            for i in range(len(self.cur['frames'])):
                self.fstore.append([sprite_picture(self.cur, i, 50, 40), str(i), i])
        self.loading = False
        if self.cur:
            self.iv.select_path(Gtk.TreePath(self.frame))
        return False

    def on_frame_pick(self, iv):
        if self.loading or not self.cur:
            return
        sel = iv.get_selected_items()
        if sel:
            self.frame = min(sel[0].get_indices()[0], len(self.cur['frames']) - 1)
            self.redraw()

    def on_frames_reordered(self, model, path):
        if self.loading or not self.cur:
            return
        idx = [row[2] for row in self.fstore]
        if sorted(idx) == list(range(len(self.cur['frames']))) and idx != list(range(len(idx))):
            cur = self.cur['frames'][self.frame]
            self.cur['frames'][:] = [self.cur['frames'][i] for i in idx]
            self.frame = next(i for i, f in enumerate(self.cur['frames']) if f is cur)
            self.changed()
            GLib.idle_add(self.refresh_frames)

    def on_add_frame(self, *_):
        if self.cur:
            self.cur['frames'].insert(self.frame + 1, [[spr.SEE] * self.cur['w'] for _ in range(self.cur['h'])])
            self.frame += 1
            self.changed()
            self.load_props()
            self.refresh_row()

    def on_copy_frame(self, *_):
        if self.cur:
            self.cur['frames'].insert(self.frame + 1, copy.deepcopy(self.cur['frames'][self.frame]))
            self.frame += 1
            self.changed()
            self.load_props()
            self.refresh_row()

    def on_del_frame(self, *_):
        if self.cur and len(self.cur['frames']) > 1:
            del self.cur['frames'][self.frame]
            self.frame = max(0, self.frame - 1)
            self.changed()
            self.load_props()
            self.refresh_row()

    # --- editing
    def fr(self):
        return self.cur['frames'][self.frame]

    def save_undo(self):
        self.undo.append((self.cur, self.frame, copy.deepcopy(self.fr())))
        del self.undo[:-50]

    def touched(self):
        self.changed()
        self.redraw()
        self.redraw_preview()

    def refresh_thumbs(self):
        self.refresh_row()
        if self.cur and self.frame < len(self.fstore):
            self.fstore[self.frame][0] = sprite_picture(self.cur, self.frame, 50, 40)

    def on_undo(self, *_):
        if self.undo:
            sp, f, data = self.undo.pop()
            if sp is self.cur and f < len(sp['frames']):
                sp['frames'][f] = data
                self.touched()
                self.refresh_thumbs()

    def edit(self, fn):
        if not self.cur:
            return
        self.save_undo()
        fn(self.fr())
        self.normalise()
        self.touched()
        self.refresh_thumbs()

    def flip_h(self, f):
        for row in f:
            row.reverse()

    def flip_v(self, f):
        f.reverse()

    def shift(self, f, dx, dy):
        h, w = len(f), len(f[0])
        f[:] = [[f[(y - dy) % h][(x - dx) % w] for x in range(w)] for y in range(h)]

    def clear(self, f):
        for row in f:
            row[:] = [spr.SEE] * len(row)

    def put(self, x, y, c):
        s = self.cur
        if 0 <= x < s['w'] and 0 <= y < s['h']:
            self.fr()[y][x] = c
            if self.mode().kind == 'sg' and c > 0:
                self.share_colour(x, y, c)

    def sg_mode(self):
        m = self.mode()
        return modes.get('SG4' if m.name == 'TEXT' else m.name)

    def share_colour(self, x, y, c):
        """The hardware's rule: every lit block of one byte has its colour."""
        mm = self.sg_mode()
        off, _ = modes.sg_cell(mm, x, y)
        f = self.fr()
        for yy in range(len(f)):
            for xx in range(len(f[0])):
                if f[yy][xx] > 0 and modes.sg_cell(mm, xx, yy)[0] == off:
                    f[yy][xx] = c

    def normalise(self):
        if self.mode().kind != 'sg':
            return
        mm = self.sg_mode()
        f = self.fr()
        groups = {}
        for y in range(len(f)):
            for x in range(len(f[0])):
                if f[y][x] > 0:
                    groups.setdefault(modes.sg_cell(mm, x, y)[0], []).append((x, y))
        for pts in groups.values():
            cols = [f[y][x] for x, y in pts]
            c = max(set(cols), key=cols.count)
            for x, y in pts:
                f[y][x] = c

    def flood(self, x, y, c):
        f = self.fr()
        old = f[y][x]
        if old == c:
            return
        stack = [(x, y)]
        while stack:
            x, y = stack.pop()
            if 0 <= x < len(f[0]) and 0 <= y < len(f) and f[y][x] == old:
                f[y][x] = c
                stack += [(x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)]
        self.normalise()

    @staticmethod
    def line_pts(x0, y0, x1, y1):
        pts = []
        dx, dy = abs(x1 - x0), -abs(y1 - y0)
        sx, sy = (1 if x1 > x0 else -1), (1 if y1 > y0 else -1)
        err = dx + dy
        while True:
            pts.append((x0, y0))
            if x0 == x1 and y0 == y1:
                return pts
            e2 = 2 * err
            if e2 >= dy:
                err += dy
                x0 += sx
            if e2 <= dx:
                err += dx
                y0 += sy

    @staticmethod
    def box_pts(x0, y0, x1, y1):
        xa, xb, ya, yb = min(x0, x1), max(x0, x1), min(y0, y1), max(y0, y1)
        return [(x, y) for y in range(ya, yb + 1) for x in range(xa, xb + 1) if x in (xa, xb) or y in (ya, yb)]

    # --- the canvas
    def cell(self):
        m = self.mode()
        return max(2, int(self.zoom * m.dots[0])), max(2, int(self.zoom * m.dots[1]))

    def at(self, ex, ey):
        cw, ch = self.cell()
        return int(ex // cw), int(ey // ch)

    def zoom_by(self, d):
        if self.cur:
            self.zoom = max(2, min(40, self.zoom + d))
            self.redraw()

    def on_scroll(self, w, ev):
        up = ev.direction == Gdk.ScrollDirection.UP or (ev.direction == Gdk.ScrollDirection.SMOOTH and ev.delta_y < 0)
        self.zoom_by(2 if up else -2)
        return True

    def paint_colour(self, button):
        return spr.SEE if button == 3 else self.colour

    def on_press(self, w, ev):
        if not self.cur:
            return
        x, y = self.at(ev.x, ev.y)
        c = self.paint_colour(ev.button)
        if self.tool == 'Picker':
            if 0 <= x < self.cur['w'] and 0 <= y < self.cur['h']:
                self.pick_colour(self.fr()[y][x])
            return
        self.save_undo()
        if self.tool == 'Pencil':
            self.put(x, y, c)
        elif self.tool == 'Fill':
            if 0 <= x < self.cur['w'] and 0 <= y < self.cur['h']:
                self.flood(x, y, c)
        else:
            self.drag = (x, y, c)
        self.touched()

    def on_motion(self, w, ev):
        if not self.cur:
            return
        x, y = self.at(ev.x, ev.y)
        self.set_hover((x, y))
        held = ev.state & (Gdk.ModifierType.BUTTON1_MASK | Gdk.ModifierType.BUTTON3_MASK)
        if self.tool == 'Pencil' and held:
            self.put(x, y, self.paint_colour(3 if ev.state & Gdk.ModifierType.BUTTON3_MASK else 1))
            self.touched()
        elif self.drag:
            self.redraw()

    def set_hover(self, p):
        self.hover = p
        if p and self.cur and 0 <= p[0] < self.cur['w'] and 0 <= p[1] < self.cur['h']:
            c = self.fr()[p[1]][p[0]]
            pal = self.palette()
            what = 'see-through' if c < 0 else 'colour %d %s' % (c, modes.COLOUR_NAMES.get(pal[min(c, len(pal) - 1)], ''))
            self.where.set_text('x %d, y %d — %s' % (p[0], p[1], what))
        else:
            self.where.set_text('')

    def on_release(self, w, ev):
        if not self.cur:
            return
        if self.drag:
            x0, y0, c = self.drag
            x, y = self.at(ev.x, ev.y)
            for px, py in (self.line_pts if self.tool == 'Line' else self.box_pts)(x0, y0, x, y):
                self.put(px, py, c)
            self.drag = None
            self.touched()
        self.refresh_thumbs()

    def redraw(self):
        """The canvas: each pixel a block, a thin line round each and a thick
        one at each byte (or semigraphics cell); the see-through colour as a
        check."""
        if not self.cur:
            self.image.clear()
            return
        m = self.mode()
        cw, ch = self.cell()
        W, H = self.cur['w'], self.cur['h']
        f = [row[:] for row in self.fr()]
        if self.drag and self.hover:
            x0, y0, c = self.drag
            for x, y in (self.line_pts if self.tool == 'Line' else self.box_pts)(x0, y0, *self.hover):
                if 0 <= x < W and 0 <= y < H:
                    f[y][x] = c
        pal = self.palette()
        if m.kind == 'bitmap':
            gx, gy = m.ppb, 0
        else:
            gx, gy = spr.CELL[m.name][0], {'SG4': 2, 'SG6': 3, 'TEXT': 2}.get(m.name, 1)
        thin = 0.18 if cw >= 6 and ch >= 4 else 0.0
        cache = {}

        def chunk(rgbv, edge):
            k = (rgbv, edge)
            if k not in cache:
                cache[k] = bytes(shade(rgbv, edge)) + bytes(rgbv) * (cw - 1)
            return cache[k]

        def colour(x, y, c):
            if seen(self.cur, c):
                return (190, 190, 190) if (x + y) % 2 else (150, 150, 150)
            return pal[min(c, len(pal) - 1)]
        out = bytearray()
        for y in range(H):
            row = [colour(x, y, f[y][x]) for x in range(W)]
            edges = [0.55 if x % gx == 0 else thin for x in range(W)]
            body = b''.join(chunk(row[x], edges[x]) for x in range(W))
            ey = 0.55 if gy and y % gy == 0 else thin
            top = b''.join(chunk(shade(row[x], ey), edges[x]) for x in range(W))
            out += top + body * (ch - 1)
        self.image.set_from_pixbuf(pixbuf(out, W * cw, H * ch))

    def redraw_preview(self):
        if not self.cur:
            self.preview.clear()
            return
        self.preview.set_from_pixbuf(sprite_picture(self.cur, self.anim % len(self.cur['frames']), 230, 120))

    def tick(self):
        self.anim += 1
        if self.cur and len(self.cur['frames']) > 1:
            self.redraw_preview()
        return True

    # --- pictures
    def on_canvas_drop(self, w, ctx, x, y, data, info, time):
        paths = [p for p in file_uri_paths(data) if PICTURE.search(p)]
        if paths and self.cur:
            self.import_file(paths[0])
            self.say('brought %s into %s, frame %d' % (os.path.basename(paths[0]), self.cur['name'], self.frame))
        elif paths:
            self.new_from_picture(paths[0])

    def on_import(self, *_):
        if not self.cur:
            return
        d = Gtk.FileChooserDialog(title='A picture to bring in', action=Gtk.FileChooserAction.OPEN,
                                  transient_for=self.get_toplevel())
        d.add_buttons('Cancel', Gtk.ResponseType.CANCEL, 'Open', Gtk.ResponseType.OK)
        flt = Gtk.FileFilter()
        flt.set_name('Pictures')
        flt.add_pixbuf_formats()
        d.add_filter(flt)
        if d.run() == Gtk.ResponseType.OK:
            self.import_file(d.get_filename())
        d.destroy()

    def import_file(self, path):
        """A picture, scaled to the sprite, each pixel the nearest of the
        mode's colours."""
        s = self.cur
        m = self.mode()
        W, H = s['w'] * m.dots[0], s['h'] * m.dots[1]
        pb = GdkPixbuf.Pixbuf.new_from_file_at_scale(path, W, H, False)
        n, rs, px = pb.get_n_channels(), pb.get_rowstride(), pb.get_pixels()
        pal = self.palette()
        self.save_undo()
        f = self.fr()
        for y in range(s['h']):
            for x in range(s['w']):
                o = (y * m.dots[1] + m.dots[1] // 2) * rs + (x * m.dots[0] + m.dots[0] // 2) * n
                c = px[o:o + 3]
                if n == 4 and px[o + 3] < 128:
                    f[y][x] = spr.SEE                  # a transparent part of the picture
                    continue
                f[y][x] = min(range(len(pal)), key=lambda i: sum((pal[i][k] - c[k]) ** 2 for k in range(3)))
        self.normalise()
        self.touched()
        self.refresh_thumbs()


# --- the build section -----------------------------------------------------------------------
class BuildPanel(Gtk.Box):
    MODELS = [('32K', 'Any CoCo: everything in the 32K below BASIC\'s strings.'),
              ('64K', 'A 64K CoCo: the ROMs switched out while the game runs; screen slots and big arrays above $8000.'),
              ('NANO', 'The CoCo2 Nano: screen slots and every big array (512 bytes or more) go into its '
                       '1 MB of extra memory by themselves; VIEW worlds up to 128 screens; XPOKE / XPEEK.')]

    def __init__(self, win):
        super().__init__(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        self.win = win
        for m in ('start', 'end', 'top', 'bottom'):
            getattr(self, 'set_margin_' + m)(12)
        g = Gtk.Grid(column_spacing=10, row_spacing=8)
        g.attach(Gtk.Label(label='Game name', xalign=1), 0, 0, 1, 1)
        self.e_name = Gtk.Entry(max_length=8)
        self.e_name.set_tooltip_text('Up to 8 letters and digits: the disk\'s NAME.BIN, and LOADM"NAME"')
        self.e_name.connect('changed', self.on_name)
        g.attach(self.e_name, 1, 0, 1, 1)
        g.attach(Gtk.Label(label='Memory', xalign=1, valign=Gtk.Align.START), 0, 1, 1, 1)
        mb = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        self.radios = {}
        first = None
        for k, desc in self.MODELS:
            r = Gtk.RadioButton.new_from_widget(first)
            lab = Gtk.Label(xalign=0, wrap=True)
            lab.set_markup('<b>%s</b>  %s' % (k, GLib.markup_escape_text(desc)))
            r.add(lab)
            first = first or r
            r.connect('toggled', self.on_model, k)
            self.radios[k] = r
            mb.pack_start(r, False, False, 2)
        g.attach(mb, 1, 1, 1, 1)
        self.pack_start(g, False, False, 0)
        bb = Gtk.Box(spacing=6)
        for label, fn in [('Build', self.on_build), ('▶ Run on the Nano simulator', self.on_sim),
                          ('▶ Run in XRoar', self.on_run),
                          ('Open the assembly', self.on_asm), ('Open the build folder', self.on_folder)]:
            b = Gtk.Button(label=label)
            b.connect('clicked', fn)
            bb.pack_start(b, False, False, 0)
        self.pack_start(bb, False, False, 0)
        self.summary = Gtk.Label(xalign=0, wrap=True, selectable=True)
        self.pack_start(self.summary, False, False, 0)
        how = Gtk.Label(xalign=0, wrap=True)
        how.set_markup('<small>On a CoCo with Disk BASIC: <tt>LOADM"NAME":EXEC</tt>.  From the tape, on '
                       'Extended BASIC: <tt>CLOADM:EXEC</tt>.  For the CoCo2 Nano, drag the disk from the '
                       'panel on the right into the SD card\'s DISKS folder.</small>')
        self.pack_start(how, False, False, 0)
        self.files = None
        self.side = BuildSide()

    def load(self, p):
        self.e_name.set_text(p.name)
        self.radios.get(p.memory, self.radios['32K']).set_active(True)

    def on_name(self, *_):
        n = build.safe_name(self.e_name.get_text())
        if n != self.win.project.name:
            self.win.project.name = n
            self.win.mark_dirty()
            self.win.left_summary()

    def on_model(self, r, k):
        if r.get_active() and self.win.project.memory != k:
            self.win.project.memory = k
            self.win.mark_dirty()
            self.win.left_summary()

    def on_build(self, *_):
        return self.do_build()

    def do_build(self):
        w = self.win
        if not w.save_if_needed():
            return False
        w.messages.clear()
        try:
            self.files = build.build(w.project.as_build(), log=lambda m: w.messages.add(m))
        except compiler.CompileError as e:
            w.messages.add(e.msg, e.line, 'error')
            w.goto_error(e.line)
            return False
        except Exception as e:
            w.messages.add(str(e), kind='error')
            return False
        i = self.files['info']
        self.summary.set_markup(
            '<b>%s</b> built for %s.  Code and data $%04X-$%04X; <b>%d bytes</b> left below $7C00.' % (
                i['name'], w.project.memory, i['org'], i['code_end'], i['free']))
        self.side.show_build(self.files, w.project.memory)
        w.messages.add('built %s: the disk, the tape and the LOADM file (drag them from the right)' % i['name'],
                       kind='ok')
        return True

    def on_run(self, *_):
        if not self.do_build():
            return
        if self.win.project.memory == 'NANO':
            self.win.messages.add('XRoar has no CoCo2 Nano extra memory, so screen slots and XPEEK/XPOKE do '
                                  'nothing there: run it on the Nano, or build it for 32K or 64K to try it here.',
                                  kind='warning')
        try:
            proc, logpath = build.run_xroar(self.files, self.win.project.as_build())
            self.win.messages.add('XRoar started (its SDL window): it loads the disk and types LOADM"%s":EXEC'
                                  % self.files['info']['name'])
            GLib.timeout_add(2000, self.check_xroar, proc, logpath)
        except Exception as e:
            self.win.messages.add(str(e), kind='error')

    def check_xroar(self, proc, logpath):
        """Two seconds on: if XRoar has already stopped with an error, say why."""
        why = build.xroar_failed(proc, logpath)
        if why:
            self.win.messages.add(why, kind='error')
        return False

    def on_sim(self, *_):
        """The CoCo2 Nano simulator, in a window of its own."""
        if not self.do_build():
            return
        from . import nanosim
        rom = None
        old = getattr(self, 'sim', None)
        if old is not None:                     # one machine: the new build replaces it, same BASIC
            rom = int(old.c_rom.get_active_id() or 0)
            old.destroy()
            self.sim = None
        try:
            self.sim = nanosim.NanoSim(self.files['dsk'], self.files['info']['name'], rom=rom)
            self.sim.connect('destroy', lambda w: setattr(self, 'sim', None) if self.sim is w else None)
            self.sim.set_transient_for(self.win)
            self.sim.set_destroy_with_parent(True)
            self.sim.show_all()
            self.win.messages.add('the Nano simulator: BASIC starts, then it types LOADM"%s":EXEC'
                                  % self.files['info']['name'])
        except nanosim.SimError as e:
            self.win.messages.add(str(e), kind='error')

    def on_asm(self, *_):
        if self.files or self.do_build():
            subprocess.Popen(['xdg-open', self.files['asm']])

    def on_folder(self, *_):
        p = self.win.project
        if p.dir:
            d = os.path.join(p.dir, 'build')
            os.makedirs(d, exist_ok=True)
            subprocess.Popen(['xdg-open', d])


class BuildSide(Gtk.Box):
    """The right panel for Build: the memory map, and the files to drag away."""
    REGIONS = [('BASIC and DOS', (110, 110, 120)), ('screen pages', (59, 8, 255)), ('direct page', (190, 60, 220)),
               ('code and data', (7, 200, 0)), ('variables and slots', (255, 200, 0)), ('stack', (255, 129, 0)),
               ('free', (45, 45, 45)), ('BASIC\'s strings', (110, 110, 120)), ('above $8000 (64K)', (0, 160, 200))]

    def __init__(self):
        super().__init__(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        self.map = Gtk.Image()
        self.legend = Gtk.Label(xalign=0, wrap=True)
        mb = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        mb.pack_start(self.map, False, False, 0)
        mb.pack_start(self.legend, False, False, 0)
        self.pack_start(card('Memory map', mb), False, False, 0)
        self.flist = Gtk.ListBox(selection_mode=Gtk.SelectionMode.NONE)
        fl = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        tip = Gtk.Label(xalign=0, wrap=True)
        tip.set_markup('<small>Drag a file to a file manager or the SD card; double-click to open its folder.</small>')
        fl.pack_start(self.flist, False, False, 0)
        fl.pack_start(tip, False, False, 0)
        self.pack_start(card('The game\'s files', fl), False, False, 0)
        self.legend.set_markup('<small>Build the game to see where everything goes.</small>')

    def show_build(self, files, memory):
        i = files['info']
        top = 0x10000 if memory == '64K' else 0x8000
        bssend = i['stacktop'] - 256
        spans = [(0, i['vidbase'], 0), (i['vidbase'], i['dpage'], 1), (i['dpage'], i['org'], 2),
                 (i['org'], i['code_end'], 3), (i['code_end'], bssend, 4), (bssend, i['stacktop'], 5),
                 (i['stacktop'], 0x7C00, 6), (0x7C00, 0x8000, 7)]
        if memory == '64K':
            spans += [(0x8000, 0x8000 + i['hi_bytes'], 8), (0x8000 + i['hi_bytes'], 0xFF00, 6)]
        W, H = 260, 26
        row = bytearray()
        for x in range(W):
            a = x * top // W
            c = (20, 20, 20)
            for s, e, k in spans:
                if s <= a < e:
                    c = self.REGIONS[k][1]
            row += bytes(c)
        self.map.set_from_pixbuf(pixbuf(bytes(row) * H, W, H))
        lines = []
        for s, e, k in spans:
            if e > s:
                name, c = self.REGIONS[k]
                lines.append('<span foreground="#%02X%02X%02X">■</span> $%04X-$%04X  %s' % (c + (s, e - 1, name)))
        if memory == 'NANO' and (i['slots'] or i.get('xmem_bytes')):
            lines.append('<span foreground="#00A0C8">■</span> in the Nano\'s extra memory: %d screen slot%s%s' % (
                i['slots'], '' if i['slots'] == 1 else 's',
                ', arrays %s (%d bytes)' % (' '.join(i['xarrays']), i['xmem_bytes']) if i.get('xarrays') else ''))
        self.legend.set_markup('<small><tt>%s</tt></small>' % '\n'.join(lines))
        for c in self.flist.get_children():
            self.flist.remove(c)
        for key, what, icon in (('dsk', 'disk: Disk BASIC, the Nano', 'media-floppy'),
                                ('cas', 'tape: CLOADM', 'media-tape'),
                                ('bin', 'the LOADM file', 'application-x-executable'),
                                ('asm', 'the 6809 source', 'text-x-generic')):
            path = files[key]
            eb = Gtk.EventBox()
            hb = Gtk.Box(spacing=6)
            hb.pack_start(Gtk.Image.new_from_icon_name(icon, Gtk.IconSize.LARGE_TOOLBAR), False, False, 0)
            lab = Gtk.Label(xalign=0)
            lab.set_markup('<b>%s</b>\n<small>%s, %d bytes</small>' % (
                os.path.basename(path), what, os.path.getsize(path)))
            hb.pack_start(lab, False, False, 0)
            eb.add(hb)
            eb.drag_source_set(Gdk.ModifierType.BUTTON1_MASK, URI_TARGETS, Gdk.DragAction.COPY)
            eb.drag_source_set_icon_name(icon)
            eb.connect('drag-data-get', lambda w, ctx, data, info, t, p=path: data.set_uris([GLib.filename_to_uri(p)]))
            eb.connect('button-press-event', self.on_click, path)
            eb.set_tooltip_text(path)
            self.flist.add(eb)
        self.flist.show_all()

    @staticmethod
    def on_click(w, ev, path):
        if ev.type == Gdk.EventType._2BUTTON_PRESS:
            subprocess.Popen(['xdg-open', os.path.dirname(path)])


# --- the script's right panel ------------------------------------------------------------------
class ScriptSide(Gtk.Box):
    """Help for the statement at the cursor, and the colours of the MODE in
    force there (drag one into the script, or click it, for its number)."""

    def __init__(self, win):
        super().__init__(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        self.win = win
        hb = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        self.h_syntax = Gtk.Label(xalign=0, wrap=True, selectable=True)
        self.h_text = Gtk.Label(xalign=0, wrap=True)
        self.h_text.set_max_width_chars(34)
        self.h_insert = Gtk.Button(label='Put an example in the script')
        self.h_insert.connect('clicked', self.on_insert)
        hb.pack_start(self.h_syntax, False, False, 0)
        hb.pack_start(self.h_text, False, False, 0)
        hb.pack_start(self.h_insert, False, False, 0)
        self.pack_start(card('Help', hb), False, False, 0)
        cb = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        self.ctitle = Gtk.Label(xalign=0, wrap=True)
        self.cflow = Gtk.FlowBox(selection_mode=Gtk.SelectionMode.NONE, max_children_per_line=2)
        cb.pack_start(self.ctitle, False, False, 0)
        cb.pack_start(self.cflow, False, False, 0)
        self.pack_start(card('Colours here', cb), False, False, 0)
        self.entry = None
        self.mode_shown = None

    def update(self, word, before):
        e = hlp.BY_KEYWORD.get(word)
        sp = next((s for s in self.win.project.sprites if s['name'] == word), None)
        if e:
            self.entry = e
            self.h_syntax.set_markup('<tt><b>%s</b></tt>' % GLib.markup_escape_text(e[2]))
            self.h_text.set_text(e[4])
            self.h_insert.show()
        elif sp:
            self.entry = ('', sp['name'], '', 'SPRITE %s, 0, 0' % sp['name'], '')
            self.h_syntax.set_markup('<b>sprite %s</b>' % sp['name'])
            self.h_text.set_text('%s, %d × %d, %d frame%s.  Draw it with SPRITE %s, x, y.' % (
                sp['mode'], sp['w'], sp['h'], len(sp['frames']), '' if len(sp['frames']) == 1 else 's', sp['name']))
            self.h_insert.show()
        elif word in modes.MODES or word in modes.ALIASES:
            self.entry = None
            m = modes.get(word)
            self.h_syntax.set_markup('<b>mode %s</b>' % m.name)
            self.h_text.set_text(m.note)
            self.h_insert.hide()
        else:
            self.entry = None
            self.h_syntax.set_markup('<b>Put the cursor on a statement</b>')
            self.h_text.set_text('...and what it does shows here.  Or drag one in from the toolbox on the left.')
            self.h_insert.hide()
        mm = re.findall(r'^\s*MODE\s+([A-Z0-9]+)\s*(?:,\s*(\d))?', before, re.I | re.M)
        mode, css = (mm[-1][0].upper(), int(mm[-1][1] or 0)) if mm else ('TEXT', 0)
        try:
            m = modes.get(mode)
        except KeyError:
            return
        if (m.name, css) == self.mode_shown:
            return
        self.mode_shown = (m.name, css)
        if m.name == 'RG6A':
            css = 0
            self.ctitle.set_markup('<small>RG6A: PMODE 4 in artifact colours, as phase A shows them (a phase B '
                                   'machine swaps 1 and 2: <tt>ARTIFACT 1</tt> swaps them back).  Click a colour, '
                                   'or drag it into the script, for its number.</small>')
        else:
            self.ctitle.set_markup('<small>%s, colour set %d.  Click a colour, or drag it into the script, for '
                                   'its number.</small>' % (modes.label(m.name).split(' —')[0], css))
        for c in self.cflow.get_children():
            self.cflow.remove(c)
        for i, c in enumerate(m.colours(css)):
            b = Gtk.Button()
            bx = Gtk.Box(spacing=4)
            bx.pack_start(Gtk.Image.new_from_pixbuf(swatch_pixbuf(c, 20, 16)), False, False, 0)
            bx.pack_start(Gtk.Label(label='%d %s' % (i, modes.COLOUR_NAMES.get(c, '').replace('artifact ', ''))),
                          False, False, 0)
            b.add(bx)
            b.connect('clicked', lambda w, i=i: self.win.script.insert(str(i)))
            b.drag_source_set(Gdk.ModifierType.BUTTON1_MASK, TEXT_TARGETS, Gdk.DragAction.COPY)
            b.connect('drag-data-get', lambda w, ctx, data, info, t, i=i: data.set_text(str(i), -1))
            self.cflow.add(b)
        self.cflow.show_all()

    def on_insert(self, *_):
        if self.entry:
            self.win.script.insert(self.entry[3])


class ModesSide(Gtk.Box):
    """The right panel for Reference: every mode and its colours."""

    def __init__(self):
        super().__init__(orientation=Gtk.Orientation.VERTICAL, spacing=6)
        lab = Gtk.Label(xalign=0)
        lab.set_markup('<b>The screen modes</b>')
        self.pack_start(lab, False, False, 0)
        for m in modes.MODES.values():
            b = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
            l = Gtk.Label(xalign=0, wrap=True)
            l.set_markup('<b>%s</b>  <small>%d bytes</small>' % (GLib.markup_escape_text(modes.label(m.name)),
                                                             m.page_bytes))
            l.set_tooltip_text(m.note)
            b.pack_start(l, False, False, 0)
            for css in (0, 1):
                if css and m.palettes[1] == m.palettes[0]:
                    continue
                row = Gtk.Box(spacing=1)
                for c in m.colours(css):
                    im = Gtk.Image.new_from_pixbuf(swatch_pixbuf(c, 18, 12))
                    im.set_tooltip_text(modes.COLOUR_NAMES.get(c, ''))
                    row.pack_start(im, False, False, 0)
                b.pack_start(row, False, False, 0)
            self.pack_start(b, False, False, 0)


# --- the left panel's toolbox -------------------------------------------------------------------
class Toolbox(Gtk.Box):
    """Every statement, in groups: drag one into the script, or double-click
    it to put it at the cursor."""

    def __init__(self, win):
        super().__init__(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        self.win = win
        self.search = Gtk.SearchEntry(placeholder_text='Find a statement')
        self.search.connect('search-changed', self.on_search)
        self.pack_start(self.search, False, False, 0)
        self.store = Gtk.TreeStore(str, str, str)               # label, snippet, tooltip
        for g in hlp.GROUPS:
            gi_ = self.store.append(None, ['<b>%s</b>' % GLib.markup_escape_text(g), '', g])
            for e in hlp.ENTRIES:
                if e[0] == g:
                    self.store.append(gi_, ['<tt>%s</tt>' % GLib.markup_escape_text(e[2].split('  ')[0]),
                                            e[3], GLib.markup_escape_text(e[4])])
        self.filter = self.store.filter_new()
        self.filter.set_visible_func(self.visible)
        tv = Gtk.TreeView(model=self.filter, headers_visible=False)
        tv.append_column(Gtk.TreeViewColumn('', Gtk.CellRendererText(), markup=0))
        tv.set_tooltip_column(2)
        tv.connect('row-activated', self.on_activate)
        tv.enable_model_drag_source(Gdk.ModifierType.BUTTON1_MASK, TEXT_TARGETS, Gdk.DragAction.COPY)
        tv.connect('drag-data-get', self.on_drag_get)
        self.tv = tv
        sw = Gtk.ScrolledWindow()
        sw.set_min_content_height(300)
        sw.add(tv)
        self.pack_start(sw, True, True, 0)

    def on_search(self, *_):
        self.filter.refilter()
        if self.search.get_text():
            self.tv.expand_all()

    def visible(self, model, it, data):
        q = self.search.get_text().strip().upper()
        if not q:
            return True
        if model.iter_has_child(it):
            c = model.iter_children(it)
            while c:
                if q in model[c][0].upper() or q in model[c][2].upper():
                    return True
                c = model.iter_next(c)
            return False
        return q in model[it][0].upper() or q in model[it][2].upper()

    def on_drag_get(self, tv, ctx, data, info, time):
        m, it = tv.get_selection().get_selected()
        s = m[it][1] if it is not None else ''
        if s:
            data.set_text(s + ('\n' if ('\n' in s or ' ' in s) else ''), -1)

    def on_activate(self, tv, path, col):
        s = self.filter[path][1]
        if s:
            self.win.show_section('script')
            self.win.script.insert(s)
        elif tv.row_expanded(path):
            tv.collapse_row(path)
        else:
            tv.expand_row(path, False)


# --- the messages panel ------------------------------------------------------------------------
class Messages(Gtk.Box):
    ICON = {'error': 'dialog-error', 'warning': 'dialog-warning', 'ok': 'emblem-ok-symbolic',
            'info': 'dialog-information'}

    def __init__(self, win):
        super().__init__(orientation=Gtk.Orientation.VERTICAL)
        self.win = win
        head = Gtk.Box(spacing=6)
        lab = Gtk.Label(xalign=0)
        lab.set_markup('<b>Messages</b>')
        head.pack_start(lab, False, False, 6)
        self.count = Gtk.Label(xalign=0)
        head.pack_start(self.count, False, False, 0)
        cl = Gtk.Button(label='Clear', relief=Gtk.ReliefStyle.NONE)
        cl.connect('clicked', lambda *a: self.clear())
        head.pack_end(cl, False, False, 0)
        self.pack_start(head, False, False, 0)
        self.lb = Gtk.ListBox()
        self.lb.connect('row-activated', self.on_row)
        sw = Gtk.ScrolledWindow()
        sw.add(self.lb)
        sw.set_min_content_height(90)
        self.pack_start(sw, True, True, 0)
        self.lines = []

    def clear(self):
        for c in self.lb.get_children():
            self.lb.remove(c)
        self.lines = []
        self.count.set_text('')

    def add(self, text, line=0, kind=None):
        if kind is None:
            kind = 'warning' if text.startswith('warning') else 'info'
            m = re.match(r'(?:warning: )?line (\d+): ', text)
            if m:
                line = int(m[1])
        row = Gtk.ListBoxRow()
        hb = Gtk.Box(spacing=6)
        hb.pack_start(Gtk.Image.new_from_icon_name(self.ICON.get(kind, 'dialog-information'), Gtk.IconSize.MENU),
                      False, False, 4)
        lab = Gtk.Label(xalign=0, wrap=True)
        lab.set_text(('line %d: ' % line if line and not text.startswith(('line', 'warning')) else '') + text)
        hb.pack_start(lab, True, True, 0)
        row.add(hb)
        row.line = line
        if line:
            row.set_tooltip_text('Click to go to line %d' % line)
        self.lb.add(row)
        self.lb.show_all()
        self.lines.append((kind, line, text))
        n = sum(1 for k, _, _ in self.lines if k == 'error')
        self.count.set_markup('<span foreground="#E05050">%d error%s</span>' % (n, '' if n == 1 else 's') if n else '')

    def on_row(self, lb, row):
        if getattr(row, 'line', 0):
            self.win.goto_error(row.line)


# --- the window --------------------------------------------------------------------------------
class Window(Gtk.ApplicationWindow):
    SECTIONS = [('script', 'Script', 'accessories-text-editor'), ('sprites', 'Sprites', 'applications-graphics'),
                ('build', 'Build', 'system-run'), ('reference', 'Reference', 'help-browser')]

    def __init__(self, app, path=None):
        super().__init__(application=app)
        self.set_default_size(1440, 880)
        self.project = Project()
        self._check = None
        self.hb = Gtk.HeaderBar(show_close_button=True)
        self.set_titlebar(self.hb)
        for label, tip, fn in [('New', 'A new game, in a folder of its own', self.on_new),
                               ('Open', 'A game\'s folder (or drop one on the window)', self.on_open),
                               ('Save', 'Save the script and the sprites', self.on_save)]:
            b = Gtk.Button(label=label)
            b.set_tooltip_text(tip)
            b.connect('clicked', fn)
            self.hb.pack_start(b)
        for label, tip, fn in [('▶ XRoar', 'Build it and start XRoar on it', lambda *a: self.buildp.on_run()),
                               ('▶ Nano', 'Build it and play it on the CoCo2 Nano simulator: the Nano\'s colours, '
                                'its extra memory, and sound', lambda *a: self.buildp.on_sim()),
                               ('Build', 'Make the disk, the tape and the LOADM file', lambda *a: self.do_build()),
                               ('Check', 'Look for mistakes in the script', lambda *a: self.check(True))]:
            b = Gtk.Button(label=label)
            b.set_tooltip_text(tip)
            b.connect('clicked', fn)
            self.hb.pack_end(b)

        self.messages = Messages(self)
        self.script = ScriptView(self.mark_dirty, self.on_cursor)
        self.sprites = SpriteEditor(self.project, self.mark_dirty, lambda m: self.messages.add(m))
        self.sprites.on_selected = lambda s: self.show_section('sprites')
        self.buildp = BuildPanel(self)
        ref = Gtk.TextView(editable=False, monospace=True, cursor_visible=False)
        ref.get_buffer().set_text(reference.TEXT)
        ref.set_left_margin(12)
        rsw = Gtk.ScrolledWindow()
        rsw.add(ref)

        self.stack = Gtk.Stack(transition_type=Gtk.StackTransitionType.CROSSFADE, transition_duration=120)
        self.stack.add_named(self.script, 'script')
        self.stack.add_named(self.sprites, 'sprites')
        self.stack.add_named(self.buildp, 'build')
        self.stack.add_named(rsw, 'reference')
        centre = Gtk.Paned(orientation=Gtk.Orientation.VERTICAL)
        centre.pack1(self.stack, True, False)
        centre.pack2(self.messages, False, True)
        centre.set_position(650)

        self.side = Gtk.Stack(transition_type=Gtk.StackTransitionType.CROSSFADE, transition_duration=120)
        self.scriptside = ScriptSide(self)
        self.side.add_named(self.scriptside, 'script')
        self.side.add_named(self.sprites.side, 'sprites')
        self.side.add_named(self.buildp.side, 'build')
        self.side.add_named(ModesSide(), 'reference')
        for m in ('start', 'end', 'top'):
            getattr(self.side, 'set_margin_' + m)(8)
        rsw2 = Gtk.ScrolledWindow(hscrollbar_policy=Gtk.PolicyType.NEVER)
        rsw2.add(self.side)
        rsw2.set_size_request(310, -1)

        left = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
        for m in ('start', 'end', 'top'):
            getattr(left, 'set_margin_' + m)(6)
        self.nav = Gtk.ListBox()
        for key, label, icon in self.SECTIONS:
            row = Gtk.ListBoxRow()
            hb = Gtk.Box(spacing=8)
            hb.pack_start(Gtk.Image.new_from_icon_name(icon, Gtk.IconSize.LARGE_TOOLBAR), False, False, 4)
            hb.pack_start(Gtk.Label(label=label, xalign=0), True, True, 0)
            hb.set_margin_top(3)
            hb.set_margin_bottom(3)
            row.add(hb)
            row.key = key
            self.nav.add(row)
        self.nav.connect('row-selected', lambda lb, row: row and self.show_section(row.key, from_nav=True))
        left.pack_start(self.nav, False, False, 0)
        self.projlabel = Gtk.Label(xalign=0, wrap=True)
        left.pack_start(card('Project', self.projlabel), False, False, 0)
        self.toolbox = Toolbox(self)
        left.pack_start(card('Toolbox — drag into the script', self.toolbox), True, True, 0)
        left.pack_start(card('Sprites — drag into the script', self.sprites.list), True, True, 0)
        lsw = Gtk.ScrolledWindow(hscrollbar_policy=Gtk.PolicyType.NEVER)
        lsw.add(left)
        lsw.set_size_request(285, -1)

        outer = Gtk.Paned()
        inner = Gtk.Paned()
        outer.pack1(lsw, False, False)
        outer.pack2(inner, True, False)
        inner.pack1(centre, True, False)
        inner.pack2(rsw2, False, False)
        inner.set_position(830)
        self.add(outer)

        # a project folder, a script or a picture dropped on the window
        self.drag_dest_set(Gtk.DestDefaults.ALL, URI_TARGETS, Gdk.DragAction.COPY)
        self.connect('drag-data-received', self.on_window_drop)
        self.connect('delete-event', self.on_close)
        self.show_section('script')
        if path:
            self.open_project(path)
        else:
            self.title()
            self.left_summary()

    # --- sections
    def show_section(self, key, from_nav=False):
        self.stack.set_visible_child_name(key)
        self.side.set_visible_child_name(key)
        if not from_nav:
            for row in self.nav.get_children():
                if row.key == key and self.nav.get_selected_row() is not row:
                    self.nav.select_row(row)

    def left_summary(self):
        p = self.project
        self.projlabel.set_markup('<b>%s</b>  <small>%s memory, %d sprite%s</small>\n<small>%s</small>' % (
            GLib.markup_escape_text(p.name), p.memory, len(p.sprites), '' if len(p.sprites) == 1 else 's',
            GLib.markup_escape_text(p.dir) if p.dir else 'not saved yet'))

    def title(self):
        p = self.project
        self.hb.set_title('CoCo2 Game Engine')
        self.hb.set_subtitle(('%s%s' % (p.name, ' — changed' if p.dirty else '')) if p.dir else 'no project')

    def mark_dirty(self):
        if not self.project.dirty:
            self.project.dirty = True
            self.title()
        if self._check:
            GLib.source_remove(self._check)
        self._check = GLib.timeout_add(1200, self.check)

    def on_cursor(self):
        word, before = self.script.cursor_word()
        self.scriptside.update(word, before)

    # --- the live check: compiled (not assembled) a moment after typing stops
    def check(self, loud=False):
        self._check = None
        self.sync()
        try:
            _, info = compiler.compile_source(self.project.script, self.project.sprites,
                                              {'memory': self.project.memory})
            if loud or any(k == 'error' for k, _, _ in self.messages.lines):
                self.messages.clear()
                for w in info['warnings']:
                    self.messages.add('warning: ' + w)
                self.messages.add('the script looks right', kind='ok')
        except compiler.CompileError as e:
            self.messages.clear()
            self.messages.add(e.msg, e.line, 'error')
            self.script.mark_error(e.line, jump=loud)
        except Exception as e:
            self.messages.clear()
            self.messages.add(str(e), kind='error')
        return False

    def do_build(self):
        self.show_section('build')
        self.buildp.do_build()

    def sync(self):
        self.project.script = self.script.get_text()

    def open_project(self, d):
        self.project.load(d)
        self.script.set_text(self.project.script)
        self.sprites.refresh_list()
        self.buildp.load(self.project)
        self.project.dirty = False
        self.title()
        self.left_summary()
        self.messages.clear()
        self.messages.add('opened %s' % d)
        self.show_section('script')

    def save_if_needed(self):
        self.sync()
        if not self.project.dir:
            return self.on_save() is not False
        self.project.save()
        self.title()
        return True

    def on_window_drop(self, w, ctx, x, y, data, info, time):
        for path in file_uri_paths(data):
            if os.path.isdir(path) or path.endswith(('.cgs', 'project.json')):
                self.open_project(path if os.path.isdir(path) else os.path.dirname(path))
                return
            if PICTURE.search(path):
                self.show_section('sprites')
                self.sprites.new_from_picture(path)
                self.left_summary()
                return
        self.messages.add('drop a game\'s folder, its script, or a picture', kind='warning')

    def on_new(self, *_):
        d = NewDialog(self)
        while d.run() == Gtk.ResponseType.OK:
            tmpl, name, path = d.choice()
            if os.path.exists(os.path.join(path, 'project.json')):
                self.messages.add('there is a game in %s already: choose another name' % path, kind='warning')
                continue
            d.destroy()
            new_project(path, tmpl)
            self.open_project(path)
            return
        d.destroy()

    def on_open(self, *_):
        d = Gtk.FileChooserDialog(title='A game\'s folder', action=Gtk.FileChooserAction.SELECT_FOLDER,
                                  transient_for=self)
        d.add_buttons('Cancel', Gtk.ResponseType.CANCEL, 'Open', Gtk.ResponseType.OK)
        if d.run() == Gtk.ResponseType.OK:
            self.open_project(d.get_filename())
        d.destroy()

    def on_save(self, *_):
        self.sync()
        if not self.project.dir:
            d = Gtk.FileChooserDialog(title='Save the game in a folder', action=Gtk.FileChooserAction.CREATE_FOLDER,
                                      transient_for=self)
            d.add_buttons('Cancel', Gtk.ResponseType.CANCEL, 'Save', Gtk.ResponseType.OK)
            ok = d.run() == Gtk.ResponseType.OK
            if ok:
                self.project.dir = d.get_filename()
            d.destroy()
            if not ok:
                return False
        self.project.save()
        self.title()
        self.left_summary()
        self.messages.add('saved', kind='ok')
        return True

    def goto_error(self, line):
        self.show_section('script')
        self.script.mark_error(line)

    def on_close(self, *_):
        self.sync()
        if not self.project.dirty or not self.project.dir:
            return False
        d = Gtk.MessageDialog(transient_for=self, message_type=Gtk.MessageType.QUESTION,
                              text='Save %s before closing?' % self.project.name)
        d.add_buttons('Close without saving', Gtk.ResponseType.NO, 'Cancel', Gtk.ResponseType.CANCEL,
                      'Save', Gtk.ResponseType.YES)
        r = d.run()
        d.destroy()
        if r == Gtk.ResponseType.YES:
            self.project.save()
            return False
        return r != Gtk.ResponseType.NO


def new_project(path, template=None, memory=None):
    """A new game's folder, from a template (an example's folder)."""
    import shutil
    template = template or os.path.join(EXAMPLES, 'blank')
    os.makedirs(path, exist_ok=True)
    for f in ('game.cgs', 'sprites.json'):
        src = os.path.join(template, f)
        if os.path.exists(src) and not os.path.exists(os.path.join(path, f)):
            shutil.copy(src, os.path.join(path, f))
    if memory is None:
        pj = os.path.join(template, 'project.json')
        memory = json.load(open(pj)).get('memory', '32K') if os.path.exists(pj) else '32K'
    json.dump({'name': build.safe_name(os.path.basename(os.path.abspath(path))), 'memory': memory,
               'script': 'game.cgs', 'sprites': 'sprites.json'},
              open(os.path.join(path, 'project.json'), 'w'), indent=1)


class NewDialog(Gtk.Dialog):
    """A new game: which template to start from, its name, and where."""
    MEM = {'32K': 'any CoCo', '64K': 'a 64K CoCo', 'NANO': 'the CoCo2 Nano'}

    def __init__(self, parent):
        super().__init__(title='A new game', transient_for=parent, modal=True)
        self.set_default_size(720, 620)
        self.add_buttons('Cancel', Gtk.ResponseType.CANCEL, 'Make it', Gtk.ResponseType.OK)
        self.set_default_response(Gtk.ResponseType.OK)
        box = self.get_content_area()
        box.set_spacing(8)
        for m in ('start', 'end', 'top', 'bottom'):
            getattr(box, 'set_margin_' + m)(12)
        lab = Gtk.Label(xalign=0)
        lab.set_markup('<b>Start from</b>  <small>(each is a whole game to change)</small>')
        box.pack_start(lab, False, False, 0)
        self.lb = Gtk.ListBox()
        self.lb.set_selection_mode(Gtk.SelectionMode.BROWSE)
        self.items = templates()
        for d, title, about, mem, sps in self.items:
            row = Gtk.ListBoxRow()
            hb = Gtk.Box(spacing=10)
            for m in ('start', 'end', 'top', 'bottom'):
                getattr(hb, 'set_margin_' + m)(4)
            pic = Gtk.Image()
            if sps:
                pic.set_from_pixbuf(sprite_picture(sps[0], 0, 64, 40))
            else:
                pic.set_from_icon_name('applications-games', Gtk.IconSize.DIALOG)
            pic.set_size_request(70, -1)
            hb.pack_start(pic, False, False, 0)
            txt = Gtk.Label(xalign=0, wrap=True)
            txt.set_max_width_chars(70)
            txt.set_markup('<b>%s</b>   <small>memory %s: %s</small>\n<small>%s</small>' % (
                GLib.markup_escape_text(title), mem, self.MEM.get(mem, ''), GLib.markup_escape_text(about)))
            hb.pack_start(txt, True, True, 0)
            row.add(hb)
            self.lb.add(row)
        sw = Gtk.ScrolledWindow()
        sw.add(self.lb)
        sw.set_vexpand(True)
        box.pack_start(sw, True, True, 0)
        g = Gtk.Grid(column_spacing=8, row_spacing=6)
        g.attach(Gtk.Label(label='Name', xalign=1), 0, 0, 1, 1)
        self.e_name = Gtk.Entry(text='MYGAME', max_length=8)
        self.e_name.set_activates_default(True)
        g.attach(self.e_name, 1, 0, 1, 1)
        g.attach(Gtk.Label(label='Put it in', xalign=1), 0, 1, 1, 1)
        # ~/CoCo2Games if it is there; it is made when the first game is
        self.where = Gtk.FileChooserButton(title='Where the game\'s folder goes', action=Gtk.FileChooserAction.SELECT_FOLDER)
        self.default_place = os.path.isdir(GAMES)
        self.where.set_filename(GAMES if self.default_place else os.path.expanduser('~'))
        g.attach(Gtk.Label(label='<small>(a folder of its own is made in there)</small>', use_markup=True, xalign=0), 1, 2, 1, 1)
        g.attach(self.where, 1, 1, 1, 1)
        box.pack_start(g, False, False, 0)
        self.lb.select_row(self.lb.get_row_at_index(0))
        self.show_all()

    def choice(self):
        row = self.lb.get_selected_row()
        d = self.items[row.get_index()][0] if row else None
        name = build.safe_name(self.e_name.get_text())
        base = self.where.get_filename()
        if not base or (not self.default_place and os.path.abspath(base) == os.path.expanduser('~')):
            base = GAMES                            # (made now, by new_project)
        return d, name, os.path.join(base, name.lower())


class App(Gtk.Application):
    def __init__(self, path=None):
        super().__init__(application_id='org.coco2nano.gameengine')
        self.path = path

    def do_activate(self):
        Window(self, self.path).show_all()


def snapshot(path, out, section='script', sprite=None, w=1440, h=880, setup=None):
    """Draw the window off the screen into a PNG (for checking the layout)."""
    global _SNAP_APP
    if '_SNAP_APP' not in globals():
        _SNAP_APP = Gtk.Application(application_id='org.coco2nano.snap')
        _SNAP_APP.register(None)
    real = Window(_SNAP_APP, path)
    child = real.get_child()
    real.remove(child)
    win = Gtk.OffscreenWindow()
    win.add(child)
    child.set_size_request(w, h)
    real.stack.set_transition_type(Gtk.StackTransitionType.NONE)
    real.side.set_transition_type(Gtk.StackTransitionType.NONE)
    win.show_all()
    if sprite is not None:
        real.sprites.tv.get_selection().select_path(Gtk.TreePath(sprite))
    real.show_section(section)
    if setup:
        setup(real)
    for _ in range(100):
        while Gtk.events_pending():
            Gtk.main_iteration()
    win.get_pixbuf().savev(out, 'png', [], [])
    return real


def main(argv=None):
    argv = sys.argv[1:] if argv is None else argv
    path = None
    if argv:
        path = argv[1] if argv[0] == 'gui' and len(argv) > 1 else (argv[0] if argv[0] != 'gui' else None)
    return App(path).run([sys.argv[0]])
