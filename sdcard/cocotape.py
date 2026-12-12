#!/usr/bin/env python3
"""
cocotape.py - TRS-80 Color Computer cassette audio <-> files.

  decode  <audio> [-o outdir] [--cart]   WAV/FLAC/MP3 recording -> .cas + files (+ .ccc cart image)

From Python, decode(audio) -> Decoded, whose files are TapeFile records (the
CoCo Nano program's Capture tab uses it).  Written in ~/coco-rec; this is the
CoCo Nano copy.
  cas2wav <in.cas> <out.wav>             clean, re-generated WAV from a .cas
  bin2cas <in.bin> <out.cas> --load ADDR [--exec ADDR] [--name NAME]
                                         raw binary -> CSAVEM-style .cas

CoCo cassette format (Color BASIC):
  bit  = one full sine cycle, 1 = 2400 Hz, 0 = 1200 Hz, LSB first
  file = leader (128 x $55), namefile block, ~0.5 s gap, leader, data blocks, EOF block
  block = $55 $3C type len data[len] checksum $55
          type 0 = namefile, 1 = data, $FF = EOF; checksum = (type+len+sum(data)) & $FF
  namefile data (15 bytes): name[8], filetype (0 BASIC, 1 data, 2 ML),
          ascii flag ($00 binary / $FF ascii), gap flag, exec addr (BE16), load addr (BE16)
"""
import argparse
import dataclasses
import os
import shutil
import struct
import subprocess
import sys
import tempfile
import wave

try:
    import numpy as np
except ImportError:
    # numpy is only needed to decode audio.  Without it the module still
    # loads -- the CoCo Nano window imports it, and must start anyway -- and
    # the first use of numpy says what is missing, as a TapeError.
    class _NoNumpy:
        def __getattr__(self, name):
            raise TapeError("decoding tape audio needs python3-numpy "
                            "(sudo apt install python3-numpy)")
    np = _NoNumpy()

SR_OUT = 44100
FILETYPES = {0: "BASIC", 1: "DATA", 2: "ML"}


# ----------------------------------------------------------------------------- audio I/O

def load_audio(path):
    """Return (samples float64 mono, sample_rate). Non-WAV input is converted with ffmpeg."""
    tmp = None
    try:
        try:
            w = wave.open(path, "rb")
        except (wave.Error, EOFError):
            if not shutil.which("ffmpeg"):
                raise ValueError("not a PCM WAV, and ffmpeg is not installed to convert it")
            tmp = tempfile.NamedTemporaryFile(suffix=".wav", delete=False).name
            subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-i", path,
                            "-acodec", "pcm_s16le", tmp], check=True)
            w = wave.open(tmp, "rb")
        with w:
            sr, nch, sw, n = w.getframerate(), w.getnchannels(), w.getsampwidth(), w.getnframes()
            raw = w.readframes(n)
    finally:
        if tmp:
            os.unlink(tmp)

    if sw == 1:
        a = np.frombuffer(raw, np.uint8).astype(np.float64) - 128
    elif sw == 2:
        a = np.frombuffer(raw, "<i2").astype(np.float64)
    elif sw == 3:
        b = np.frombuffer(raw, np.uint8).reshape(-1, 3)
        a = (b[:, 0].astype(np.int32) | (b[:, 1].astype(np.int32) << 8) |
             (b[:, 2].astype(np.int32) << 16))
        a = np.where(a & 0x800000, a - 0x1000000, a).astype(np.float64)
    elif sw == 4:
        a = np.frombuffer(raw, "<i4").astype(np.float64)
    else:
        raise ValueError(f"unsupported sample width {sw}")
    a = a.reshape(-1, nch)
    # Use the channel carrying the most signal (mic-in on some adapters is L only).
    ch = int(np.argmax(a.std(axis=0)))
    return a[:, ch], sr


def write_wav(path, samples, sr=SR_OUT):
    s = np.clip(np.round(samples * 32767), -32768, 32767).astype("<i2")
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(sr)
        w.writeframes(s.tobytes())


# ----------------------------------------------------------------------------- demodulation

def moving_avg(x, n):
    n = max(1, int(n))
    c = np.cumsum(np.concatenate(([0.0], x)))
    out = (c[n:] - c[:-n]) / n
    pad = n // 2
    return np.concatenate((np.full(pad, out[0]), out, np.full(len(x) - len(out) - pad, out[-1])))


def schmitt_edges(x, h):
    """Schmitt-trigger the signal; return (rising_edge_idx, falling_edge_idx)."""
    st = np.full(len(x), -1, np.int8)
    st[x > h] = 1
    st[x < -h] = 0
    valid = st >= 0
    idx = np.where(valid, np.arange(len(x)), 0)
    np.maximum.accumulate(idx, out=idx)
    st = st[idx]
    st[~valid & (idx == 0)] = 0
    d = np.diff(st.astype(np.int8))
    return np.nonzero(d == 1)[0] + 1, np.nonzero(d == -1)[0] + 1


def auto_threshold(periods, sr):
    """2-means clustering of cycle lengths around the nominal 2400/1200 Hz periods."""
    p = periods[(periods > sr / 4800) & (periods < sr / 600)]
    c1, c0 = sr / 2400, sr / 1200
    if len(p) < 100:
        return (c1 + c0) / 2
    for _ in range(20):
        t = (c1 + c0) / 2
        a, b = p[p < t], p[p >= t]
        if len(a) == 0 or len(b) == 0:
            break
        c1, c0 = a.mean(), b.mean()
    return (c1 + c0) / 2


def bits_from_edges(edges, sr):
    """One full cycle per bit. Returns (bits int8 [0/1, 2=invalid], start sample of each bit)."""
    per = np.diff(edges).astype(np.float64)
    thr = auto_threshold(per, sr)
    bits = np.where(per < thr, 1, 0).astype(np.int8)
    bits[(per < sr / 6000) | (per > sr / 500)] = 2       # glitch or gap/silence
    return bits, edges[:-1], thr


def byte_values(bits):
    """bv[i] = byte formed by bits[i..i+7] LSB-first, or -1 if any bit is invalid."""
    n = len(bits) - 7
    if n <= 0:
        return np.zeros(0, np.int32)
    bv = np.zeros(n, np.int32)
    bad = np.zeros(n, bool)
    for k in range(8):
        b = bits[k:k + n]
        bv |= (b.astype(np.int32) & 1) << k
        bad |= b == 2
    bv[bad] = -1
    return bv


def find_blocks(bits, pos):
    """Scan the bit stream for $55 $3C sync and parse blocks. Returns (good, bad) lists."""
    bv = byte_values(bits)
    n = len(bv)
    if n < 40:
        return [], []
    cand = np.nonzero((bv[:n - 8] == 0x55) & (bv[8:] == 0x3C))[0]
    good, bad = [], []
    next_ok = 0
    for c in cand:
        if c < next_ok:
            continue
        p = c + 16
        if p + 16 >= n:
            break
        typ, ln = bv[p], bv[p + 8]
        if typ < 0 or ln < 0:
            continue
        if typ not in (0x00, 0x01, 0xFF):
            continue
        end = p + 16 + ln * 8
        if end >= n:
            break
        data = bv[p + 16:end:8]
        ck = bv[end]
        start_sample = int(pos[c])
        if ck >= 0 and (data >= 0).all() and ((typ + ln + int(data.sum())) & 0xFF) == ck:
            good.append((start_sample, int(typ), bytes(data.astype(np.uint8))))
            next_ok = end + 8
        else:
            # keep the bytes anyway (-1 = unreadable): not trusted as data, but they
            # tell whether the block was e.g. empty address space
            bad.append((start_sample, int(typ), int(ln), [int(v) for v in data]))
    return good, bad


def demodulate(x, sr, verbose=True, log=print):
    x = x - moving_avg(x, sr / 300)                      # remove DC / slow wander
    # Gentle low-pass (two ~7 kHz boxcars): tape playback adds HF ringing that creates
    # false zero crossings; without this only the highest-hysteresis pass survived.
    x = moving_avg(moving_avg(x, sr / 7350), sr / 7350)
    amp = np.percentile(np.abs(x), 99.5) or 1.0
    passes = []
    for hyst in (0.04, 0.12, 0.25):
        rise, fall = schmitt_edges(x, hyst * amp)
        for name, edges in (("rising", rise), ("falling", fall)):
            bits, pos, thr = bits_from_edges(edges, sr)
            g, b = find_blocks(bits, pos)
            passes.append((len(g), name, hyst, thr, g, b))
            if verbose:
                log(f"  pass edge={name:7s} hyst={hyst:.2f} thr={1e6 * thr / sr:6.1f}us "
                      f"-> {len(g)} good, {len(b)} bad blocks")

    # Merge good blocks from every pass (same block seen by several passes -> keep one).
    tol = int(sr * 0.02)
    allg = sorted((blk for p in passes for blk in p[4]), key=lambda t: t[0])
    merged = []
    for blk in allg:
        if merged and abs(blk[0] - merged[-1][0]) < tol:
            continue
        merged.append(blk)
    # Bad blocks that no pass managed to read.
    unresolved = []
    for p in passes:
        for bb in p[5]:
            if not any(abs(bb[0] - g[0]) < tol for g in merged) and \
               not any(abs(bb[0] - u[0]) < tol for u in unresolved):
                unresolved.append(bb)
    return merged, sorted(unresolved)


# ----------------------------------------------------------------------------- files / formats

def group_files(blocks):
    files, cur = [], None
    for t, typ, data in blocks:
        if typ == 0x00 and len(data) >= 15:
            name = data[:8].decode("latin-1").rstrip()
            exec_a, load_a = struct.unpack(">HH", data[11:15])
            cur = dict(name=name, ftype=data[8], ascii=data[9], gap=data[10],
                       exec=exec_a, load=load_a, header=data, blocks=[], eof=False, t=t)
            files.append(cur)
        elif typ == 0x01:
            if cur is None:
                cur = dict(name="NONAME", ftype=2, ascii=0, gap=0, exec=0, load=0,
                           header=None, blocks=[], eof=False, t=t)
                files.append(cur)
            cur["blocks"].append((t, data))
        elif typ == 0xFF and cur is not None:
            cur["eof"] = True
            cur["eof_t"] = t
            cur = None
    return files


def block_bytes(typ, data):
    return bytes([0x55, 0x3C, typ, len(data)]) + data + \
        bytes([(typ + len(data) + sum(data)) & 0xFF, 0x55])


def build_cas_file(header, payload):
    out = bytearray()
    out += b"\x55" * 128 + block_bytes(0x00, header)
    out += b"\x55" * 128
    for i in range(0, len(payload), 255):
        out += block_bytes(0x01, payload[i:i + 255])
    out += block_bytes(0xFF, b"")
    return bytes(out)


def make_header(name, ftype, load, exec_a, ascii_flag=0, gap=0):
    nm = name.upper().encode("latin-1")[:8].ljust(8, b" ")
    return nm + bytes([ftype, ascii_flag, gap]) + struct.pack(">HH", exec_a, load)


def decb_bin(data, load, exec_a):
    """Disk Extended Color BASIC LOADM format."""
    out = bytearray()
    for i in range(0, len(data), 0xFF00):
        chunk = data[i:i + 0xFF00]
        out += bytes([0x00]) + struct.pack(">HH", len(chunk), load + i) + chunk
    out += bytes([0xFF, 0, 0]) + struct.pack(">H", exec_a)
    return bytes(out)


def block_bits(data):
    """(zeros, ones) on tape for a data block: $55 $3C type len data checksum, bit-counted."""
    typ, ln = 0x01, len(data)
    body = bytes([0x55, 0x3C, typ, ln]) + data + bytes([(typ + ln + sum(data)) & 0xFF])
    ones = sum(bin(b).count("1") for b in body)
    return 8 * len(body) - ones, ones


def assemble(f, lost, sr):
    """Lay data blocks out in tape order, leaving holes for lost blocks.

    Blocks that failed their checksum still have a detected sync, so they keep their
    own place in the sequence. A block that wasn't detected at all shows up as extra
    time between two blocks: a block's length on tape depends on its bits (a 1 is a
    2400 Hz cycle, a 0 a 1200 Hz cycle), so each good block's expected length is
    predicted from its content using bit times fitted to this recording.
    Returns (payload, known mask, guessed mask, holes as (offset, length, kind)).
    Bytes in holes are $FF, or the unverified bytes read from a bad-checksum block
    (marked in the guessed mask) - used only to judge empty address space.
    """
    seq = [(t, d, len(d), None) for t, d in f["blocks"]] + \
          [(u[0], None, u[2], u[3]) for u in lost if u[1] == 0x01]
    seq.sort(key=lambda e: e[0])
    if not seq:
        return b"", np.zeros(0, bool), np.zeros(0, bool), []

    # Fit time-per-0-bit, time-per-1-bit and a fixed per-block overhead from
    # consecutive good blocks, then drop pairs that don't fit (undetected block between).
    rows, ys = [], []
    for (t0, d0, _, _), (t1, *_) in zip(seq, seq[1:]):
        if d0 is not None:
            z, o = block_bits(d0)
            rows.append((z, o, 1.0))
            ys.append((t1 - t0) / sr)
    predict, typical = None, None
    if len(rows) >= 4:
        A, y = np.array(rows, float), np.array(ys)
        keep = np.ones(len(y), bool)
        for _ in range(3):
            coef, *_ = np.linalg.lstsq(A[keep], y[keep], rcond=None)
            res = y - A @ coef
            keep = np.abs(res) < 0.15
            if keep.sum() < 3:
                break
        predict = lambda d: float(np.dot((*block_bits(d), 1.0), coef))
        typical = float(np.median([predict(d) for _, d, _, _ in seq if d is not None]))
    elif rows:
        typical = float(np.median(ys))

    def undetected_between(t0, d0, t1):
        if typical is None:
            return 0
        expect = predict(d0) if (predict and d0 is not None) else typical
        extra = (t1 - t0) / sr - expect
        return max(0, round(extra / typical)) if extra > 0.5 * typical else 0

    out, known, guessed, holes = bytearray(), [], [], []

    def hole(n, kind, guess=None):
        holes.append((len(out), n, kind))
        g = [v for v in (guess or [])[:n]]
        g += [-1] * (n - len(g))
        out.extend(v if v >= 0 else 0xFF for v in g)     # best guess, $FF if unreadable
        known.extend([False] * n)
        guessed.extend(v >= 0 for v in g)

    for i, (t, d, ln, guess) in enumerate(seq):
        if d is None:
            # only the last block of a file can be short; a bad block's own length
            # byte may itself be corrupt, so trust it only there
            last = i == len(seq) - 1
            hole(ln if last and 0 < ln <= 255 else 255, "bad checksum", guess)
        else:
            out.extend(d)
            known.extend([True] * len(d))
            guessed.extend([False] * len(d))
        t_next = seq[i + 1][0] if i + 1 < len(seq) else f.get("eof_t")
        if t_next is not None:
            for _ in range(undetected_between(t, d, t_next)):
                hole(255, "not detected")
    return bytes(out), np.array(known, bool), np.array(guessed, bool), holes


def cart_image(data, known=None, guessed=None):
    """Cartridge image from a $C000.. dump.

    2K/4K/8K carts repeat (mirror) through $C000-$FEFF: detect that, and use the
    mirror copies to fill bytes lost to bad blocks. Carts whose ROM ends early
    (e.g. 10K EDTASM) are followed by empty address space that reads as ~all $FF:
    the image is cut at the end of the real ROM, and lost blocks in the empty part
    don't matter. Full-size images are padded to 16K with $FF ($FF00-$FFFF is I/O).
    Returns (image, notes, complete, kind) with kind "mirror", "trimmed" or "full".
    """
    if known is None:
        known = np.ones(len(data), bool)
    if guessed is None:
        guessed = np.zeros(len(data), bool)
    arr = np.frombuffer(data, np.uint8)
    clean = bytes(np.where(known, arr, 0xFF).astype(np.uint8))   # guesses never kept
    notes = []
    for size in (2048, 4096, 8192):
        if len(data) <= size:
            continue
        img = np.zeros(size, np.uint8)
        have = np.zeros(size, bool)
        ok, compared = True, 0
        for i in range(0, len(data), size):
            seg, kn = arr[i:i + size], known[i:i + size]
            both = kn & have[:len(seg)]
            compared += int(both.sum())
            if (seg[both] != img[:len(seg)][both]).any():
                ok = False
                break
            new = kn & ~have[:len(seg)]
            img[:len(seg)][new] = seg[new]
            have[:len(seg)] |= kn
        if ok and compared >= min(size, len(data) - size) // 2:
            notes.append(f"image repeats every {size // 1024}K -> {size // 1024}K cartridge")
            if not known.all():
                if have.all():
                    notes.append(f"REPAIRED: {int((~known).sum())} bytes from lost blocks "
                                 "recovered from the mirror copy")
                else:
                    notes.append(f"{int((~have).sum())} bytes missing from every mirror copy")
            return img.tobytes(), notes, bool(have.all()), "mirror"
    end = rom_end(arr, known, guessed)
    if end is not None:
        tail_known = known[end:]
        odd = int((arr[end:][tail_known] != 0xFF).sum())
        notes.append(f"ROM ends at ${0xC000 + end - 1:04X} ({end // 1024}K); "
                     f"${0xC000 + end:04X}-${0xC000 + len(data) - 1:04X} is empty address space "
                     f"({int(tail_known.sum()) - odd} of {int(tail_known.sum())} readable bytes are $FF) "
                     "-> trimmed")
        lost_tail = int((~tail_known).sum())
        if lost_tail:
            notes.append(f"{lost_tail} bytes in bad-checksum blocks in the empty area - not needed "
                         "(open-bus reads there can change between reads)")
        return clean[:end], notes, bool(known[:end].all()), "trimmed"
    data = clean
    img = bytearray(data)
    complete = bool(known.all())
    if len(img) > 8192 and len(img) < 16384:
        notes.append(f"padded {16384 - len(img)} bytes at end with $FF "
                     "($FF00-$FFFF is I/O space and can't be read from the cart)")
        img += b"\xff" * (16384 - len(img))
    return bytes(img), notes, complete, "full"


def rom_end(arr, known, guessed, step=2048, min_ff=0.90):
    """Smallest 2K boundary after which the dump is empty address space, or None.

    Empty address space mostly reads as $FF, with stray "open bus" values that can
    change between reads - so blocks there often fail their checksum on the CoCo
    side. Rules, for everything after the boundary:
      * the verified bytes (>= 1K of them) are >= 90% $FF, and so is every 1K chunk
        that has >= 64 verified bytes;
      * chunks with fewer verified bytes must be fully covered by blocks that were
        detected (bad checksum is fine); a block never detected gives no evidence,
        so no trim then;
      * the 1K just before the boundary is not empty (it's the end of the ROM).
    """
    n = len(arr)
    if n <= step:
        return None
    is_ff = arr == 0xFF

    def chunk_ok(lo, hi):
        kn = known[lo:hi]
        if kn.sum() >= 64:
            return is_ff[lo:hi][kn].mean() >= min_ff
        return bool((kn | guessed[lo:hi]).all())

    oks = [chunk_ok(lo, min(lo + 1024, n)) for lo in range(0, n, 1024)]
    for end in range(step, n, step):
        tail = known[end:]
        if tail.sum() < 1024 or not all(oks[end // 1024:]):
            continue
        if is_ff[end:][tail].mean() < min_ff:
            continue
        before = known[end - 1024:end]
        if before.sum() >= 64 and is_ff[end - 1024:end][before].mean() >= min_ff:
            continue                       # ROM really ended earlier - smaller end wins
        return end
    return None


def stuck_bits(img):
    """Data lines that read the same in every non-$FF byte (dead cartridge contact)."""
    b = np.frombuffer(img, np.uint8)
    b = b[b != 0xFF]                                     # $FF filler says nothing
    if len(b) < 512:
        return []
    out = []
    for i in range(8):
        ones = int(((b >> i) & 1).sum())
        if ones == len(b):
            out.append(f"D{i} (always 1)")
        elif ones == 0:
            out.append(f"D{i} (always 0)")
    return out


def holes_text(holes, base):
    return ", ".join(f"${base + o:04X}-${base + o + n - 1:04X} ({k})" for o, n, k in holes)


def safe(name):
    s = "".join(ch if ch.isalnum() or ch in "-_" else "_" for ch in name.strip())
    return s or "NONAME"


# ----------------------------------------------------------------------------- commands

class TapeError(Exception):
    """A recording that cannot be read at all."""


@dataclasses.dataclass
class TapeFile:
    """One file found on a recording."""
    name: str
    ftype: int                  # 0 BASIC, 1 data, 2 machine code
    ascii: int                  # $FF: an ASCII file
    load: int
    exec: int
    header: bytes               # the 15-byte namefile block (made up if it was lost)
    payload: bytes              # the bytes, repaired / trimmed for a cartridge
    holes: list                 # (offset, length, why) of what was lost
    eof: bool                   # its EOF block was read
    cart: bytes = None          # the cartridge image, if it is one
    cart_state: str = ""        # "ok", "incomplete" or "bad"
    notes: list = dataclasses.field(default_factory=list)
    problems: list = dataclasses.field(default_factory=list)

    @property
    def kind(self):
        return FILETYPES.get(self.ftype, f"type{self.ftype}")

    @property
    def ok(self):
        return not self.problems

    def cas(self):
        """This file alone as a tape image."""
        return build_cas_file(self.header, self.payload)


@dataclasses.dataclass
class Decoded:
    files: list
    unreadable: int             # blocks no pass could read
    repaired: int               # ... of which a mirror copy or empty space covered
    seconds: float
    rate: int

    @property
    def ok(self):
        return all(f.ok for f in self.files) and self.unreadable <= self.repaired

    def cas(self):
        return b"".join(f.cas() for f in self.files)


def decode(audio, cart=False, log=print):
    """Decode a recording: the files on it, with cartridge images for
    machine code loaded at $C000 (or every machine-code file, with cart).
    Raises TapeError when it holds no CoCo blocks at all."""
    if isinstance(audio, tuple):
        x, sr = audio
    else:
        x, sr = load_audio(audio)
        log(f"{audio}: {len(x) / sr:.1f}s @ {sr} Hz")
    if sr < 22050:
        log("  warning: sample rate below 22050 Hz, decoding may be unreliable")
    blocks, unresolved = demodulate(x, sr, verbose=True, log=log)
    groups = group_files(blocks)
    if not groups:
        raise TapeError("no CoCo blocks found: check the level and the cable")
    out, repaired_lost = [], 0
    for f in groups:
        t_end = f.get("eof_t") or (f["blocks"][-1][0] if f["blocks"] else f["t"])
        lost = [u for u in unresolved if f["t"] <= u[0] <= t_end + sr]
        with_guesses, known, guessed, holes = assemble(f, lost, sr)
        payload = bytes(np.where(known, np.frombuffer(with_guesses, np.uint8), 0xFF).astype(np.uint8))
        tf = TapeFile(name=f["name"], ftype=f["ftype"], ascii=f["ascii"], load=f["load"],
                      exec=f["exec"], header=f["header"] or make_header(f["name"], 2, f["load"], f["exec"]),
                      payload=payload, holes=holes, eof=f["eof"])
        if holes:
            tf.notes.append(f"lost: {holes_text(holes, f['load'])}")
        if not f["eof"]:
            tf.problems.append("no EOF block: the recording stops early, or its last blocks "
                               "could not be read")
        repaired = False
        if f["ftype"] == 2 and (cart or f["load"] == 0xC000):
            img, notes, complete, kind = cart_image(with_guesses, known, guessed)
            tf.notes += [f"cart: {n}" for n in notes]
            stuck = stuck_bits(img)
            if stuck:
                tf.problems.append(
                    f"data line(s) {', '.join(stuck)} never change across the whole ROM: a bad "
                    "cartridge contact (D0-D7 are edge pins 10-17; check the tape on pin 8 and "
                    "clean the contacts). The dump is corrupt.")
            if holes and complete:
                repaired = True
            if kind == "mirror" and holes and complete:
                reps = -(-len(payload) // len(img))
                tf.payload = (img * reps)[:len(payload)]    # every output uses the repaired data
            elif kind == "trimmed":
                tf.payload = img                             # just the real ROM
            tf.cart = img
            tf.cart_state = "bad" if stuck else "ok" if complete else "incomplete"
        if (holes or lost) and not repaired:
            tf.problems.append("data missing: the lost blocks read as $FF")
        if repaired:
            repaired_lost += len(lost)
        out.append(tf)
    return Decoded(out, len(unresolved), repaired_lost, len(x) / sr, sr)


def decb_file(tf):
    """(NAME, EXT, type, ascii flag, bytes) of a tape file as Disk BASIC keeps
    it on a disk: machine code in LOADM's format, a BASIC program behind its
    $FF and length, data and ASCII files as they are."""
    if tf.ftype == 2:
        return "BIN", 2, 0, decb_bin(tf.payload, tf.load, tf.exec)
    if tf.ftype == 0 and not tf.ascii:
        return "BAS", 0, 0, bytes([0xFF]) + struct.pack(">H", len(tf.payload)) + tf.payload
    if tf.ftype == 0:
        return "BAS", 0, 0xFF, tf.payload
    return "DAT", 1, 0xFF, tf.payload


def cmd_decode(a):
    try:
        res = decode(a.audio, cart=a.cart, log=(lambda t: None) if a.quiet else print)
    except (TapeError, ValueError) as e:
        sys.exit(f"{a.audio}: {e}")
    os.makedirs(a.outdir, exist_ok=True)
    base = os.path.splitext(os.path.basename(a.audio))[0]
    for f in res.files:
        print(f"\nFILE '{f.name}'  {f.kind}  load=${f.load:04X}  exec=${f.exec:04X}  "
              f"{len(f.payload)} bytes, {len(f.holes)} lost blocks")
        for n in f.notes:
            print(f"  {n}")
        for p in f.problems:
            print(f"  ERROR: {p}")
        stem = os.path.join(a.outdir, safe(f.name) if f.name else base)
        if f.cart is not None:
            ext = {"bad": ".BAD.ccc", "incomplete": ".INCOMPLETE.ccc"}.get(f.cart_state, ".ccc")
            open(stem + ext, "wb").write(f.cart)
            print(f"  -> {stem}{ext}" + ("" if f.cart_state == "ok" else "  (DO NOT TRUST)"))
        if f.ftype == 2:
            open(stem + ".raw", "wb").write(f.payload)
            open(stem + ".bin", "wb").write(decb_bin(f.payload, f.load, f.exec))
            print(f"  -> {stem}.raw (raw bytes)  {stem}.bin (DECB LOADM format)")
        else:
            ext = ".bas" if f.ftype == 0 else ".dat"
            open(stem + ext, "wb").write(f.payload)
            print(f"  -> {stem}{ext}")
    cas_path = os.path.join(a.outdir, base + ".cas")
    open(cas_path, "wb").write(res.cas())
    print(f"\n-> {cas_path} (tape image for XRoar/MAME/VCC)")
    if a.clean_wav:
        wav_path = os.path.join(a.outdir, base + "_clean.wav")
        write_wav(wav_path, cas_to_audio(res.cas()))
        print(f"-> {wav_path} (re-generated clean audio)")
    if not res.ok:
        bad = sum(len(f.problems) for f in res.files)
        print(f"\n*** {bad} problem(s), {res.unreadable} unreadable block(s). "
              "Fix the errors above and re-record before trusting this dump. ***")
        sys.exit(2)
    print("\nAll cartridge ROM data recovered (lost blocks were covered by a mirror copy "
          "or were in empty address space)." if res.repaired else "\nAll blocks checksummed OK.")


def cas_to_audio(cas, sr=SR_OUT, invert=False):
    def cyc(freq):
        n = sr / freq
        return np.sin(2 * np.pi * np.arange(int(round(n))) / n) * 0.7
    one, zero = cyc(2400), cyc(1200)
    if invert:
        one, zero = -one, -zero
    silence = np.zeros(int(sr * 0.5))
    out = [silence]
    i = 0
    bits = []

    def flush():
        if bits:
            out.append(np.concatenate([one if b else zero for b in bits]))
            bits.clear()

    while i < len(cas):
        # After a namefile block insert the half-second gap the real CoCo writes.
        if cas[i:i + 3] == b"\x55\x3c\x00" and i + 3 < len(cas):
            ln = cas[i + 3]
            blk = cas[i:i + 6 + ln]
            for byte in blk:
                bits.extend((byte >> k) & 1 for k in range(8))
            flush()
            out.append(silence)
            i += len(blk)
            continue
        byte = cas[i]
        bits.extend((byte >> k) & 1 for k in range(8))
        i += 1
    flush()
    out.append(silence)
    return np.concatenate(out)


def cmd_cas2wav(a):
    cas = open(a.cas, "rb").read()
    audio = cas_to_audio(cas, a.rate, a.invert)
    write_wav(a.wav, audio, a.rate)
    print(f"-> {a.wav} ({len(audio) / a.rate:.1f}s)")


def cmd_bin2cas(a):
    data = open(a.bin, "rb").read()
    load = int(a.load, 0)
    exec_a = int(a.exec, 0) if a.exec else load
    name = a.name or os.path.splitext(os.path.basename(a.bin))[0]
    open(a.cas, "wb").write(build_cas_file(make_header(name, 2, load, exec_a), data))
    print(f"-> {a.cas}  ({len(data)} bytes, load ${load:04X}, exec ${exec_a:04X})")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sp = ap.add_subparsers(dest="cmd", required=True)

    d = sp.add_parser("decode", help="decode a recording")
    d.add_argument("audio")
    d.add_argument("-o", "--outdir", default="out")
    d.add_argument("--cart", action="store_true", help="always write a .ccc cart image")
    d.add_argument("--clean-wav", action="store_true", help="also write a re-generated clean WAV")
    d.add_argument("-q", "--quiet", action="store_true")
    d.set_defaults(fn=cmd_decode)

    c = sp.add_parser("cas2wav", help="generate audio from a .cas")
    c.add_argument("cas")
    c.add_argument("wav")
    c.add_argument("--rate", type=int, default=SR_OUT)
    c.add_argument("--invert", action="store_true")
    c.set_defaults(fn=cmd_cas2wav)

    b = sp.add_parser("bin2cas", help="wrap a raw binary as a CSAVEM .cas")
    b.add_argument("bin")
    b.add_argument("cas")
    b.add_argument("--load", required=True)
    b.add_argument("--exec")
    b.add_argument("--name")
    b.set_defaults(fn=cmd_bin2cas)

    a = ap.parse_args()
    a.fn(a)


if __name__ == "__main__":
    main()
