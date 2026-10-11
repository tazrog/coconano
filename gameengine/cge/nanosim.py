"""nanosim.py -- the CoCo2 Nano simulator: a window to play a game in.

It runs coco2/basic/tools/cocomini live (-G): a 6809 with Disk BASIC and the
game's disk in drive 0, the CoCo2 Nano's 1 MB of extra memory (-X), and the
picture drawn as the Nano draws it -- its palette, its character ROM
(coco2/src/video/charrom.hex), its artifact filter -- 60 fields a second,
with the sound through PipeWire / PulseAudio / ALSA.  Your keyboard is the
CoCo's, the mouse over the picture the right joystick (the left button its
fire button).

    python3 cge.py sim PROJECT       or the editor's "Run on the Nano simulator"

The BASIC can be your own Microsoft ROMs -- Color BASIC, Extended BASIC and
Disk BASIC 1.1, as XRoar keeps them (~/.xroar/roms) -- or COCO2 NANO BASIC
with NANO DOS, built in coco2/basic.  Not cycle-exact video: a picture is
the screen as it stands at the end of each field."""
import os, shutil, subprocess, sys, tempfile, threading
import gi
gi.require_version('Gtk', '3.0')
gi.require_version('Gdk', '3.0')
gi.require_version('GdkPixbuf', '2.0')
from gi.repository import Gtk, Gdk, GdkPixbuf, GLib

HERE = os.path.dirname(os.path.abspath(__file__))
COCO2 = os.path.abspath(os.path.join(HERE, '..', '..'))
COCOMINI = os.path.join(COCO2, 'basic', 'tools', 'cocomini')
CHARROM = os.path.join(COCO2, 'src', 'video', 'charrom.hex')
FW, FH = 320, 240
FRAME = FW * FH * 3


class SimError(Exception):
    pass


# --- what to run it with ------------------------------------------------------------------
def rom_choices():
    """The BASICs on this machine: [(label, 16K ROM, disk ROM)]."""
    out = []
    for d in (os.path.expanduser('~/.xroar/roms'), os.path.join(COCO2, 'basic', 'build'),
              os.path.join(COCO2, '..', 'roms')):
        if not os.path.isdir(d):
            continue
        files = {f.lower(): os.path.join(d, f) for f in os.listdir(d)}
        cb = files.get('bas13.rom') or files.get('bas12.rom')
        ecb = files.get('extbas11.rom') or files.get('extbas10.rom')
        dk = files.get('disk11.rom') or files.get('disk10.rom')
        both = files.get('ref16k.rom')
        if dk and (both or (cb and ecb)):
            out.append(('Disk Extended Color BASIC (%s)' % d.replace(os.path.expanduser('~'), '~'),
                        both or (ecb, cb), dk))
    nb = os.path.join(COCO2, 'basic', 'build', 'nanobasic.rom')
    nd = os.path.join(COCO2, 'basic', 'build', 'disknano.rom')
    if os.path.exists(nb) and os.path.exists(nd):
        out.append(('COCO2 NANO BASIC + NANO DOS', nb, nd))
    return out


def rom16(rom, work):
    """A 16K image: Extended BASIC at $8000 and Color BASIC at $A000, if they
    come as two halves."""
    if isinstance(rom, str):
        return rom
    ecb, cb = rom
    p = os.path.join(work, 'basic16k.rom')
    open(p, 'wb').write(open(ecb, 'rb').read()[:8192].ljust(8192, b'\xff') +
                        open(cb, 'rb').read()[:8192].ljust(8192, b'\xff'))
    return p


def audio_command():
    """A player for 16-bit 22050 Hz mono on stdin, or None."""
    if shutil.which('paplay'):
        return 'paplay --raw --format=s16le --rate=22050 --channels=1 --latency-msec=60'
    if shutil.which('pw-play'):
        return 'pw-play --format=s16 --rate=22050 --channels=1 --latency=60ms -'
    if shutil.which('aplay'):
        return 'aplay -q -f S16_LE -r 22050 -c 1 --buffer-time=80000 -'
    return None


# --- the keyboard: a PC key to the CoCo's matrix (column, row) ----------------------------------
def coco_keys():
    m = {}
    for r, row in enumerate(['@abcdefg', 'hijklmno', 'pqrstuvw', 'xyz', '01234567', '89:;,-./']):
        for c, ch in enumerate(row):
            m[ch] = (c, r)
    names = {'Up': (3, 3), 'Down': (4, 3), 'Left': (5, 3), 'Right': (6, 3), 'space': (7, 3),
             'Return': (0, 6), 'KP_Enter': (0, 6), 'Home': (1, 6), 'Escape': (2, 6), 'Pause': (2, 6),
             'Break': (2, 6), 'BackSpace': (5, 3), 'Shift_L': (7, 6), 'Shift_R': (7, 6)}
    # what a PC's shift gives, as the CoCo key under it (its SHIFT goes too)
    shifted = {'exclam': '1', 'quotedbl': '2', 'numbersign': '3', 'dollar': '4', 'percent': '5',
               'ampersand': '6', 'apostrophe': '7', 'parenleft': '8', 'parenright': '9', 'asterisk': ':',
               'plus': ';', 'less': ',', 'equal': '-', 'greater': '.', 'question': '/', 'at': '@',
               'colon': ':', 'semicolon': ';', 'comma': ',', 'minus': '-', 'period': '.', 'slash': '/'}
    for k, ch in shifted.items():
        names[k] = m[ch]
    return m, names


class NanoSim(Gtk.Window):
    def __init__(self, dsk, name, rom=None, scale=2, on_close=None):
        super().__init__(title='CoCo2 Nano simulator — %s' % name)
        self.dsk, self.name, self.scale = dsk, name, scale
        self.on_close = on_close
        self.proc = None
        self.work = tempfile.mkdtemp(prefix='nanosim_')
        self.keys, self.names = coco_keys()
        self.down = {}                      # PC keycode -> CoCo key, while held
        self.frames = 0
        self.latest = None
        self.lock = threading.Lock()
        self.roms = rom_choices()
        if not self.roms:
            raise SimError('No BASIC ROMs found: put bas13.rom, extbas11.rom and disk11.rom in ~/.xroar/roms '
                           '(or build COCO2 NANO BASIC in coco2/basic)')
        if not os.path.exists(COCOMINI):
            raise SimError('cocomini is not built: see coco2/basic/README.md')
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        bar = Gtk.Box(spacing=6)
        for m in ('start', 'end', 'top', 'bottom'):
            getattr(bar, 'set_margin_' + m)(4)
        b = Gtk.Button(label='Reset')
        b.set_tooltip_text('The reset button: back to BASIC (then LOADM"%s":EXEC again)' % name)
        b.connect('clicked', lambda *a: self.send('r'))
        bar.pack_start(b, False, False, 0)
        b = Gtk.Button(label='Start again')
        b.set_tooltip_text('Power off and on, and load the game again')
        b.connect('clicked', lambda *a: self.start())
        bar.pack_start(b, False, False, 0)
        self.c_rom = Gtk.ComboBoxText()
        for i, (label, _, _) in enumerate(self.roms):
            self.c_rom.append(str(i), label)
        self.c_rom.set_active(rom if rom is not None else 0)
        self.c_rom.set_tooltip_text('Which BASIC the machine runs (Start again to change)')
        bar.pack_start(self.c_rom, False, False, 0)
        self.c_art = Gtk.ComboBoxText()
        for k, label in (('1', 'artifacts: phase A'), ('2', 'artifacts: phase B'), ('0', 'artifacts: off')):
            self.c_art.append(k, label)
        self.c_art.set_active_id('1')
        self.c_art.set_tooltip_text('PMODE 4\'s artifact colours, as the Nano\'s setting has them')
        self.c_art.connect('changed', lambda w: self.send('a %s' % w.get_active_id()))
        bar.pack_start(self.c_art, False, False, 0)
        self.c_size = Gtk.ComboBoxText()
        for k in ('1', '2', '3'):
            self.c_size.append(k, '%s×' % k)
        self.c_size.set_active_id(str(scale))
        self.c_size.connect('changed', self.on_size)
        bar.pack_start(self.c_size, False, False, 0)
        self.mute = Gtk.CheckButton(label='Mute')
        self.mute.connect('toggled', lambda w: self.send('m %d' % w.get_active()))
        bar.pack_start(self.mute, False, False, 0)
        self.status = Gtk.Label(xalign=1)
        bar.pack_end(self.status, False, False, 6)
        box.pack_start(bar, False, False, 0)
        self.image = Gtk.Image()
        self.eb = Gtk.EventBox()
        self.eb.add(self.image)
        self.eb.add_events(Gdk.EventMask.POINTER_MOTION_MASK | Gdk.EventMask.BUTTON_PRESS_MASK |
                           Gdk.EventMask.BUTTON_RELEASE_MASK)
        self.eb.connect('motion-notify-event', self.on_mouse)
        self.eb.connect('button-press-event', lambda w, e: self.on_button(e, 1))
        self.eb.connect('button-release-event', lambda w, e: self.on_button(e, 0))
        box.pack_start(self.eb, True, True, 0)
        tip = Gtk.Label(xalign=0)
        tip.set_markup('<small>  Your keyboard is the CoCo\'s (Esc is BREAK, Home is CLEAR, Backspace the left '
                       'arrow).  The mouse over the picture is the right joystick; its left button fires.  '
                       'The Nano\'s extra memory is on.</small>')
        box.pack_start(tip, False, False, 2)
        self.add(box)
        self.connect('key-press-event', lambda w, e: self.on_key(e, 1))
        self.connect('key-release-event', lambda w, e: self.on_key(e, 0))
        self.connect('destroy', self.on_destroy)
        GLib.timeout_add(16, self.show_frame)
        GLib.timeout_add(1000, self.count)
        self.on_size()
        self.start()

    # --- the machine
    def start(self):
        self.stop()
        label, rom, dk = self.roms[int(self.c_rom.get_active_id() or 0)]
        args = [COCOMINI, '-G', CHARROM, '-X', '-c', dk, '-D', self.dsk,
                '-k', 'LOADM"%s":EXEC\\r' % self.name, rom16(rom, self.work)]
        a = audio_command()
        if a:
            args[1:1] = ['-A', a]
        self.proc = subprocess.Popen(args, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                     stderr=subprocess.DEVNULL, bufsize=0)
        self.send('a %s' % self.c_art.get_active_id())
        self.send('m %d' % self.mute.get_active())
        threading.Thread(target=self.reader, args=(self.proc,), daemon=True).start()

    def stop(self):
        p, self.proc = self.proc, None
        if p:
            try:
                p.stdin.write(b'q\n')
                p.stdin.close()
            except (BrokenPipeError, OSError):
                pass
            try:
                p.wait(timeout=2)
            except subprocess.TimeoutExpired:
                p.kill()

    def reader(self, proc):
        """The frames, as fast as they come (a thread of its own)."""
        out = proc.stdout
        while True:
            buf = b''
            while len(buf) < FRAME:
                chunk = out.read(FRAME - len(buf))
                if not chunk:
                    return
                buf += chunk
            with self.lock:
                self.latest = buf
                self.frames += 1

    def send(self, line):
        if self.proc and self.proc.poll() is None:
            try:
                self.proc.stdin.write((line + '\n').encode())
            except (BrokenPipeError, OSError):
                pass

    # --- the picture
    def on_size(self, *_):
        self.scale = int(self.c_size.get_active_id() or 2)
        self.image.set_size_request(FW * self.scale, FH * self.scale)
        self.resize(1, 1)

    def show_frame(self):
        with self.lock:
            f, self.latest = self.latest, None
        if f:
            pb = GdkPixbuf.Pixbuf.new_from_bytes(GLib.Bytes.new(f), GdkPixbuf.Colorspace.RGB, False, 8,
                                                 FW, FH, FW * 3)
            if self.scale != 1:
                pb = pb.scale_simple(FW * self.scale, FH * self.scale, GdkPixbuf.InterpType.NEAREST)
            self.image.set_from_pixbuf(pb)
        return True

    def count(self):
        with self.lock:
            n, self.frames = self.frames, 0
        running = self.proc and self.proc.poll() is None
        self.status.set_text('%d frames a second' % n if running else 'stopped')
        return True

    # --- the keyboard, the joystick
    def on_key(self, ev, down):
        name = Gdk.keyval_name(ev.keyval) or ''
        if down:
            k = self.names.get(name) or self.keys.get(name.lower() if len(name) == 1 else '')
            if k is None:
                return False
            self.down[ev.hardware_keycode] = k
        else:
            k = self.down.pop(ev.hardware_keycode, None)
            if k is None:
                return False
        self.send('k %d %d %d' % (k[0], k[1], down))
        return True

    def on_mouse(self, w, ev):
        a = self.image.get_allocation()
        ox = (a.width - FW * self.scale) / 2
        oy = (a.height - FH * self.scale) / 2
        x = (ev.x - ox - 32 * self.scale) / (256 * self.scale)
        y = (ev.y - oy - 24 * self.scale) / (192 * self.scale)
        self.send('j 0 %d' % round(max(0, min(1, x)) * 63))
        self.send('j 1 %d' % round(max(0, min(1, y)) * 63))

    def on_button(self, ev, down):
        if ev.button == 1:
            self.send('b 0 %d' % down)

    def on_destroy(self, *_):
        self.stop()
        shutil.rmtree(self.work, ignore_errors=True)
        if self.on_close:
            self.on_close()


def main(dsk, name):
    w = NanoSim(dsk, name, on_close=Gtk.main_quit)
    w.show_all()
    Gtk.main()
