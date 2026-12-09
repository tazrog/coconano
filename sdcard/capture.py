"""capture.py -- cartridges and tapes from a real CoCo, through a USB sound
adapter's microphone jack: record, decode (cocotape.py), and save what was on
the tape where the SD card wants it.

    devices()                        the sound cards that can record
    Recorder(...).start()            record until the tones stop (autostop.py's rules)
    cocotape.decode(wav)             the files on the recording
    save_ccc / save_cas / add_to_disk     a cartridge, a tape, a file on a disk

The recorder and the decoder were written as ~/coco-rec (record.sh,
autostop.py, cocotape.py); this is the same work, driven from the window.

On the CoCo, a cartridge is dumped to tape with the cartridge's CART line
(edge pin 8) taped over so it does not start, then

    CSAVEM "CART",&HC000,&HFEFF,&HC000

and a program on a real tape is just played into the adapter.  The Help tab
says it step by step.
"""

import math
import os
import re
import shutil
import subprocess
import threading
import wave

import rsdos

RATE = 48000
DEFAULT_GAIN = 12               # Mic Capture Volume 12 = 0 dB on the usual C-Media adapter

# What to type on the CoCo for each kind of capture (also in the Help tab)
CART_COMMAND = 'CSAVEM "CART",&HC000,&HFEFF,&HC000'


# ---------------------------------------------------------------------------
# Names
# ---------------------------------------------------------------------------
def card_name(name, fallback="CAPTURE"):
    """An 8-character name the CoCo's menu (and Disk BASIC) can show."""
    s = re.sub(r"[^A-Z0-9_-]", "", (name or "").upper())[:8]
    return s or fallback


def free_path(folder, name, ext):
    """folder/NAME.EXT, or NAME1.EXT ... if that is taken (8 characters kept)."""
    base = card_name(name)
    p = os.path.join(folder, f"{base}.{ext}")
    n = 1
    while os.path.exists(p):
        tail = str(n)
        p = os.path.join(folder, f"{base[:8 - len(tail)]}{tail}.{ext}")
        n += 1
    return p


# ---------------------------------------------------------------------------
# Saving
# ---------------------------------------------------------------------------
def _write(path, data):
    os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
    tmp = path + ".part"
    with open(tmp, "wb") as f:
        f.write(data)
    os.replace(tmp, path)
    return path


def save_ccc(tf, path):
    """A cartridge image, from a $C000 dump."""
    if tf.cart is None:
        raise ValueError(f"{tf.name} is not a cartridge dump (machine code loaded at $C000)")
    return _write(path, tf.cart)


def save_cas(files, path):
    """A tape image of one file, or of several (a whole tape)."""
    if not isinstance(files, (list, tuple)):
        files = [files]
    return _write(path, b"".join(f.cas() for f in files))


def blank_disk():
    """A freshly DSKINIed 35-track Disk BASIC disk."""
    img = bytearray(b"\xff" * (rsdos.TRACKS * rsdos.SECS * rsdos.SEC))
    img[rsdos.FAT:rsdos.FAT + rsdos.SEC] = b"\xff" * rsdos.GRANS + b"\0" * (rsdos.SEC - rsdos.GRANS)
    return bytes(img)


def disk_files(path):
    """The NAME.EXT of every file on a disk image, or None if it is not a
    Disk BASIC disk this can add to."""
    try:
        _, img = _split_jvc(open(path, "rb").read())
        return sorted(rsdos.read(img))
    except (OSError, rsdos.NotRSDOS):
        return None


def _split_jvc(data):
    """(header, image): a JVC header is what is over a whole number of sectors."""
    n = len(data) % rsdos.SEC
    return data[:n], data[n:]


def add_to_disk(tf, disk, name, replace=False):
    """Put a tape file on a disk image as Disk BASIC keeps it (cocotape.decb_file):
    machine code as NAME.BIN, a program as NAME.BAS, data as NAME.DAT.  The
    disk is made if it is not there.  Returns the name it has on the disk."""
    import cocotape
    ext, ftype, ascii_flag, data = cocotape.decb_file(tf)
    base = card_name(name)
    if os.path.exists(disk):
        head, img = _split_jvc(open(disk, "rb").read())
    else:
        head, img = b"", blank_disk()
    try:
        im = rsdos.Image(img)
    except rsdos.NotRSDOS as e:
        raise ValueError(f"{os.path.basename(disk)} is not a Disk BASIC disk ({e})") from None
    key = f"{base}.{ext}"
    reuse = ()
    if key in im.files:
        if not replace:
            raise FileExistsError(f"{key} is already on {os.path.basename(disk)}")
        reuse = im.delete(key).chain
    entry = bytearray(32)
    entry[0:8] = base.ljust(8).encode("latin-1")
    entry[8:11] = ext.encode("latin-1")
    entry[11] = ftype
    entry[12] = ascii_flag
    try:
        im.put(entry, data, reuse=reuse)
    except IOError as e:
        raise ValueError(f"{os.path.basename(disk)}: {e}") from None
    rsdos.read(bytes(im.img))                   # what was written must read back
    _write(disk, head + bytes(im.img))
    return key


# ---------------------------------------------------------------------------
# Recording
# ---------------------------------------------------------------------------
def devices():
    """[(card number, its name)] of the sound cards that can record, USB
    adapters first."""
    if not shutil.which("arecord"):
        return []
    try:
        out = subprocess.run(["arecord", "-l"], capture_output=True, text=True,
                             timeout=5).stdout
    except (OSError, subprocess.SubprocessError):
        return []
    found = []
    for m in re.finditer(r"^card (\d+): ([^,\n]*?)(?: \[(.*?)\])?, device (\d+)", out, re.M):
        card, short, long_, dev = m.groups()
        if any(c == int(card) for c, _ in found):
            continue
        found.append((int(card), long_ or short))
    found.sort(key=lambda d: "usb" not in d[1].lower())
    return found


def set_mixer(card, gain=None):
    """Automatic gain off, the mic on, and its volume (0-35, 12 = 0 dB), as
    record.sh does.  Controls the adapter does not have are skipped."""
    def cset(name, value):
        subprocess.run(["amixer", f"-c{card}", "-q", "cset", f"name={name}", str(value)],
                       capture_output=True, timeout=5)
    if not shutil.which("amixer"):
        return
    try:
        cset("Auto Gain Control", "off")
        cset("Mic Capture Switch", "on")
        if gain is not None:
            cset("Mic Capture Volume", int(gain))
    except (OSError, subprocess.SubprocessError):
        pass


class Recorder:
    """Record from a sound card into a WAV until the CoCo's tones stop.

    It waits for the tones (1200/2400 Hz) to start, then stops after
    `silence` seconds without them; a short tail of the quiet is kept, the
    rest dropped.  `on_level(state, seconds, dbfs)` is called about 20 times
    a second from the recording thread (state: "waiting", "recording",
    "gap"), and `on_done(path, reason, seconds)` once at the end; `error`
    holds why arecord failed, if it did."""

    def __init__(self, card, path, gain=DEFAULT_GAIN, silence=1.0, tail=0.5,
                 min_db=-70.0, on_level=None, on_done=None):
        self.card, self.path, self.gain = card, path, gain
        self.silence, self.tail, self.min_db = silence, tail, min_db
        self.on_level = on_level or (lambda *a: None)
        self.on_done = on_done or (lambda *a: None)
        self._stop = threading.Event()
        self.proc = None
        self.error = ""
        self.started = False

    def start(self):
        set_mixer(self.card, self.gain)
        self.proc = subprocess.Popen(
            ["arecord", "-q", "-D", f"hw:{self.card}", "-f", "S16_LE", "-r", str(RATE),
             "-c1", "-t", "raw"], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        threading.Thread(target=self._run, daemon=True).start()

    def stop(self):
        self._stop.set()

    def _run(self):
        import numpy as np
        blk = RATE // 20                                    # 50 ms
        need_quiet = max(1, round(self.silence * 20))
        keep_tail = round(self.tail * 20)
        min_lvl = 32768 * 10 ** (self.min_db / 20)
        freqs = np.fft.rfftfreq(blk, 1 / RATE)
        band = (freqs > 900) & (freqs < 3000)
        win = np.hanning(blk)

        def is_tone(x, rms):
            if len(x) < blk or rms < min_lvl:
                return False
            p = np.abs(np.fft.rfft((x - x.mean()) * win)) ** 2
            return p[band].sum() > 0.5 * p.sum()

        def db(v):
            return 20 * math.log10(max(v, 1e-9) / 32768)

        w = wave.open(self.path, "wb")
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        started, quiet, run, n, written = False, 0, 0, 0, 0
        levels, pending = [], []
        reason = "stopped"
        try:
            while not self._stop.is_set():
                raw = self.proc.stdout.read(blk * 2)
                if not raw:
                    self.error = self.proc.stderr.read().decode(errors="replace").strip()
                    reason = "the recording stopped" + (f": {self.error}" if self.error else "")
                    break
                n += len(raw) // 2
                x = np.frombuffer(raw[: len(raw) // 2 * 2], "<i2").astype(np.float64)
                rms = math.sqrt(float(np.mean(x * x))) if len(x) else 0.0
                tone = is_tone(x, rms)
                if started and levels:
                    tone = tone and rms > float(np.median(levels)) * 0.1   # within 20 dB
                if tone:
                    levels = (levels + [rms])[-200:]
                if not started:
                    w.writeframes(raw)
                    written += len(raw) // 2
                    run = run + 1 if tone else 0
                    if run >= 3:                            # 150 ms of steady tone
                        started = self.started = True
                    self.on_level("waiting" if not started else "recording", n / RATE, db(rms))
                    continue
                if tone:
                    for p in pending:                       # a gap inside the data: kept
                        w.writeframes(p)
                        written += len(p) // 2
                    pending = []
                    w.writeframes(raw)
                    written += len(raw) // 2
                    quiet = 0
                else:
                    pending.append(raw)
                    quiet += 1
                self.on_level("gap" if quiet else "recording", n / RATE, db(rms))
                if quiet >= need_quiet:
                    reason = f"{self.silence:g} s without tones"
                    break
        finally:
            for p in pending[:keep_tail]:
                w.writeframes(p)
                written += len(p) // 2
            w.close()
            try:
                self.proc.terminate()
                self.proc.wait(timeout=2)
            except (OSError, subprocess.SubprocessError):
                pass
            self.on_done(self.path, reason, written / RATE)


def level_report(path):
    """(peak dBFS, % clipped, advice or "") of a recording."""
    import numpy as np
    with wave.open(path) as w:
        a = np.frombuffer(w.readframes(w.getnframes()), "<i2").astype(float)
    if not len(a):
        return -120.0, 0.0, "nothing was recorded"
    pk = np.abs(a).max() / 32768
    clip = float((np.abs(a) >= 32700).mean() * 100)
    peak = 20 * math.log10(pk + 1e-9)
    advice = ""
    if pk < 0.05:
        advice = "very quiet: raise the gain"
    elif clip > 0.1:
        advice = "clipping: lower the gain"
    return peak, clip, advice
