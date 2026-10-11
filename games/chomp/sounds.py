"""sounds.py -- every sound, rendered as sample streams for the extended memory.

The CoCo has a 6-bit DAC and no sound chip.  The game plays one sample a
scan line from a ring in RAM (the HS interrupt), and fills the ring by mixing
two streams it reads out of the CoCo2 Nano's extended memory:

  the SIREN channel   always playing, always looping: the siren, the
                      frightened warble, the eyes going home -- or silence
  the EFFECT channel  one sound at a time, played once: munching, eating a
                      ghost or a fruit, the extra life, dying, the music

Both are 7867 samples a second (the line rate halved; the game writes each
sample twice), 5 bits each, so the two add up to the DAC's 6:

  siren byte   130 + 4 s      s -16..15   (130 is silence; bit 1 stays set,
                                           which is the RS-232 line held idle)
  effect byte  4 s            s -16..15, two's complement (0 is silence)

The arcade machine's own sound is a 3-voice wavetable synthesizer whose
program sets each voice's frequency and volume once a frame.  These are made
the same way -- 32-sample waveforms, a frequency and volume per frame -- but
the waveforms, the sweeps and the tune are this game's own."""
import math

RATE = 15734.26 / 2                # samples a second
FPS = 59.94
SPF = RATE / FPS                   # samples a frame: 131.25

def wave(fn):
    """A 32-sample waveform from fn(phase 0..1) -> -1..1."""
    return [fn(i / 32) for i in range(32)]

SINE = wave(lambda p: math.sin(2 * math.pi * p))
TRI = wave(lambda p: 4 * p - 1 if p < 0.5 else 3 - 4 * p)
SQUARE = wave(lambda p: 0.85 if p < 0.5 else -0.85)
WARBLE = wave(lambda p: 0.7 * math.sin(2 * math.pi * p) + 0.3 * math.sin(6 * math.pi * p))
BUZZ = wave(lambda p: 0.6 * math.sin(2 * math.pi * p) + 0.4 * (1 if p < 0.25 else -1))
SAW = wave(lambda p: 1 - 2 * p)

class Voice:
    def __init__(self):
        self.ph = 0.0

def render(frames, voices=1):
    """frames: a list, one per frame, of [(wave, Hz, volume 0..1), ...] for
    the voices (None or a 0 volume is a rest).  Returns samples -1..1."""
    vs = [Voice() for _ in range(voices)]
    out = []
    acc = 0.0
    for fr in frames:
        acc += SPF
        n = int(acc)
        acc -= n
        for _ in range(n):
            s = 0.0
            for v, spec in zip(vs, fr):
                if not spec:
                    continue
                w, hz, vol = spec
                s += vol * w[int(v.ph * 32) & 31]
                v.ph = (v.ph + hz / RATE) % 1.0
            out.append(max(-1.0, min(1.0, s)))
    return out

def quant(samples, gain=1.0):
    return [max(-16, min(15, int(round(x * gain * 15.5)))) for x in samples]

def siren_bytes(samples):
    return bytes(130 + 4 * s for s in quant(samples))

def effect_bytes(samples):
    return bytes((4 * s) & 0xFF for s in quant(samples))

def loop_frames(per_cycle_hz, wavef, vol=0.9):
    """A loop whose frequency follows per_cycle_hz (a list a frame), rounded so
    the waveform comes back to its start exactly where the loop does."""
    total = sum(per_cycle_hz) * SPF / RATE          # cycles over the loop
    k = round(total) / total if total else 1.0
    return [[(wavef, hz * k, vol)] for hz in per_cycle_hz]

# --- the siren channel --------------------------------------------------------------
def siren(level):
    """The siren: a tone sweeping up and down, higher and quicker as the maze
    empties.  level 0-4."""
    lo = [340, 380, 420, 460, 500][level]
    hi = [700, 760, 820, 880, 940][level]
    n = [24, 22, 20, 18, 16][level]                 # frames a sweep up (and down)
    hz = [lo + (hi - lo) * (i / n) for i in range(n)] + [hi - (hi - lo) * (i / n) for i in range(n)]
    return siren_bytes(render(loop_frames(hz, SINE, 0.75)))

def fright():
    """Frightened ghosts: a low, quick warble."""
    hz = [180 + 300 * (i / 8) for i in range(8)]
    return siren_bytes(render(loop_frames(hz, WARBLE, 0.8)))

def eyes():
    """Eyes going home: a high chirp, falling, over and over."""
    hz = [1400 - 900 * (i / 6) for i in range(6)]
    return siren_bytes(render(loop_frames(hz, TRI, 0.7)))

def silence():
    return bytes([130]) * 512

# --- the effect channel -------------------------------------------------------------
def munch(half):
    """Eating a dot: half 0 a quick fall, half 1 a quick rise -- alternated
    as dots are eaten, it is the 'wa-ka'."""
    n = 7
    if half == 0:
        hz = [520 - 330 * (i / (n - 1)) for i in range(n)]
    else:
        hz = [190 + 330 * (i / (n - 1)) for i in range(n)]
    return effect_bytes(render([[(TRI, h, 1.0)] for h in hz]))

def eat_ghost():
    """A ghost eaten: a long climb."""
    n = 30
    return effect_bytes(render([[(SQUARE, 200 * 2 ** (3.5 * i / n), 0.8)] for i in range(n)]))

def eat_fruit():
    """A fruit eaten: two quick swoops."""
    fr = []
    for k in range(2):
        fr += [[(TRI, 300 + 1100 * (i / 10), 1.0)] for i in range(10)]
        fr += [[(TRI, 1400 - 900 * (i / 6), 1.0)] for i in range(6)]
    return effect_bytes(render(fr))

def extra_life():
    """The extra life: a bell, rung six times."""
    fr = []
    for k in range(6):
        fr += [[(SINE, 1760, 1.0 - i / 14)] for i in range(14)]
    return effect_bytes(render(fr))

def death():
    """Dying: a warbling fall in steps, then two pops."""
    fr = []
    for step in range(11):
        top = 900 - 60 * step
        for i in range(8):
            fr.append([(WARBLE, top - 400 * (i / 8) + 40 * math.sin(i), 0.9)])
    fr += [[None]] * 10
    for k in range(2):
        fr += [[(SQUARE, 120 + 900 * (i / 6), 0.9)] for i in range(6)]
        fr += [[None]] * 4
    return effect_bytes(render(fr))

# The intro: an original two-voice tune (melody and bass), 4.2 seconds -- the
# time the arcade game holds "READY!".  Notes are (semitones from A4, frames).
def note(n):
    return 440.0 * 2 ** (n / 12)

MELODY = [(3, 8), (10, 8), (7, 8), (3, 8), (10, 4), (7, 12), (6, 16),
          (4, 8), (11, 8), (8, 8), (4, 8), (11, 4), (8, 12), (7, 16),
          (3, 8), (10, 8), (7, 8), (3, 8), (10, 4), (7, 12), (6, 16),
          (6, 6), (7, 6), (8, 6), (8, 6), (9, 6), (10, 6), (10, 6), (11, 6), (12, 12), (None, 6)]
BASS = [(-21, 16), (-9, 16), (-21, 16), (-9, 16),
        (-20, 16), (-8, 16), (-20, 16), (-8, 16),
        (-21, 16), (-9, 16), (-21, 16), (-9, 16),
        (-17, 12), (-15, 12), (-14, 12), (-12, 18)]

def tune():
    def track(notes, w, vol, legato):
        out = []
        for n, f in notes:
            for i in range(f):
                if n is None or i >= f - (0 if legato else 2):
                    out.append(None)
                else:
                    out.append((w, note(n), vol * (1.0 - 0.25 * i / f)))
        return out
    m = track(MELODY, SINE, 0.55, False)
    b = track(BASS, TRI, 0.45, True)
    n = max(len(m), len(b))
    m += [None] * (n - len(m))
    b += [None] * (n - len(b))
    return effect_bytes(render([[x, y] for x, y in zip(m, b)], voices=2))

# --- every stream ------------------------------------------------------------------
def streams():
    """[(name, bytes, loops)] -- the order is the game's sound numbers."""
    out = [('SILENCE', silence(), True)]
    for k in range(5):
        out.append(('SIREN%d' % (k + 1), siren(k), True))
    out += [('FRIGHT', fright(), True), ('EYES', eyes(), True),
            ('MUNCH1', munch(0), False), ('MUNCH2', munch(1), False),
            ('EATGHOST', eat_ghost(), False), ('EATFRUIT', eat_fruit(), False),
            ('EXTRA', extra_life(), False), ('DEATH', death(), False),
            ('INTRO', tune(), False)]
    return out

def wav(path, data, siren=True):
    """For listening: a stream as a 16-bit WAV at the sample rate."""
    import struct
    if siren:
        vals = [(b - 130) // 4 for b in data]
    else:
        vals = [(b - 256 if b > 127 else b) // 4 for b in data]
    pcm = b''.join(struct.pack('<h', v * 2000) for v in vals)
    hdr = struct.pack('<4sI4s4sIHHIIHH4sI', b'RIFF', 36 + len(pcm), b'WAVE', b'fmt ', 16, 1, 1,
                      int(RATE), int(RATE) * 2, 2, 16, b'data', len(pcm))
    open(path, 'wb').write(hdr + pcm)

if __name__ == "__main__":
    import os, sys
    d = sys.argv[1] if len(sys.argv) > 1 else 'build/sounds'
    os.makedirs(d, exist_ok=True)
    tot = 0
    for name, data, loops in streams():
        wav(os.path.join(d, name.lower() + '.wav'), data, siren=loops)
        print('%-9s %6d bytes  %5.2f s' % (name, len(data), len(data) / RATE))
        tot += len(data)
    print('total', tot)
