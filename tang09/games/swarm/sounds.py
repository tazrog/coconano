"""sounds.py -- SWARM's sounds, made here as samples.

One stream, a sample every scan line (15.7 kHz) off the HS interrupt: the
most important sound playing wins, and under them all the swarm's hum
loops whenever nothing else plays, faster once the convoy is thin.  On the disk each sound
is half that rate (7867 Hz), packed 4 bits a sample; the loader doubles it
back up, each new sample going in with the mean of it and the one before.

They are sound-alikes of the kinds of sound the arcade game made with its
discrete circuits -- a throbbing hum, a falling shot, a diving whistle,
bursts of noise -- made here from swept squares and filtered noise; none is
a recording, and the tunes are this game's own.

Levels run 0-60 round a middle of 30, so a sound starts and stops at the
level the ring rests at, without a click.
"""
import math

import numpy as np

RATE = 15734.26 / 2
MID = 30
TOP = 60


def t_of(secs):
    return np.arange(int(secs * RATE)) / RATE


def noise(n, seed):
    rng = np.random.default_rng(seed)
    return rng.uniform(-1, 1, n)


def lowpass(x, cut):
    """One pole, its cut-off (Hz) per sample if an array."""
    cut = np.broadcast_to(np.asarray(cut, float), x.shape)
    a = 1 - np.exp(-2 * np.pi * cut / RATE)
    y = np.empty_like(x)
    s = 0.0
    for i in range(len(x)):
        s += a[i] * (x[i] - s)
        y[i] = s
    return y


def square(freq, duty=0.5):
    """A square of frequency freq (Hz, per sample), band-limited with a
    polyBLEP at each edge so it does not alias at this low rate."""
    freq = np.asarray(freq, float)
    dt = freq / RATE
    ph = np.cumsum(dt) % 1.0
    y = np.where(ph < duty, 1.0, -1.0)

    def blep(t, d):
        out = np.zeros_like(t)
        m = t < d
        x = t[m] / d[m]
        out[m] = x + x - x * x - 1
        m2 = t > 1 - d
        x = (t[m2] - 1) / d[m2]
        out[m2] = x * x + x + x + 1
        return out
    y += blep(ph, dt)
    y -= blep((ph - duty) % 1.0, dt)
    return y


def env_decay(t, tau, attack=0.003):
    return np.minimum(1.0, t / attack) * np.exp(-t / tau)


def fade(x, secs=0.02):
    n = min(len(x), int(secs * RATE))
    x = x.copy()
    x[-n:] *= np.linspace(1, 0, n)
    x[:4] *= np.linspace(0, 1, 4)
    return x


def tones(notes, amp, duty=0.5):
    out = []
    for f, d in notes:
        t = t_of(d)
        if f == 0:
            out.append(np.zeros(len(t)))
        else:
            e = np.minimum(1.0, np.minimum(t / 0.004, (d - t) / 0.015))
            out.append(amp * e * square(np.full(len(t), f), duty))
    return np.concatenate(out)


def make():
    """{name: (samples -1..1, loops)}"""
    S = {}
    # the ship's missile: a quick falling zap
    t = t_of(0.28)
    f = 2400 * np.exp(-t / 0.07) + 350
    S['shot'] = (0.75 * env_decay(t, 0.12) * square(f, 0.35), False)
    # an alien diving: a long falling whistle with a waver in it
    t = t_of(1.25)
    f = 1500 * np.exp(-t / 0.75) + 260 + 35 * np.sin(2 * np.pi * 7 * t)
    e = np.minimum(1, np.minimum(t / 0.03, (1.25 - t) / 0.25))
    S['dive'] = (0.42 * e * square(f, 0.5), False)
    # an alien hit: a burst of noise with a falling tone in it
    t = t_of(0.34)
    n = lowpass(noise(len(t), 7), 3200 * np.exp(-t / 0.08) + 400)
    S['hit'] = (1.8 * n * env_decay(t, 0.09) + 0.35 * square(900 * np.exp(-t / 0.1) + 120) * env_decay(t, 0.07), False)
    # a flagship hit: longer, deeper, ringing
    t = t_of(0.75)
    n = lowpass(noise(len(t), 8), 2200 * np.exp(-t / 0.2) + 200)
    r = square(np.full(len(t), 660.0)) * env_decay(t, 0.25) + square(np.full(len(t), 990.0)) * env_decay(t, 0.2)
    S['flag'] = (2.0 * n * env_decay(t, 0.22) + 0.25 * r, False)
    # the ship blown up: a long roar and a falling warble
    t = t_of(1.9)
    n = lowpass(noise(len(t), 12), 1600 * np.exp(-t / 0.6) + 110)
    w = square(600 * np.exp(-t / 0.7) + 50 + 35 * np.sin(2 * np.pi * 8 * t))
    S['die'] = (2.4 * n * env_decay(t, 0.8) + 0.3 * w * env_decay(t, 0.6), False)
    # an extra ship: a bell
    t = t_of(0.9)
    b = sum(a * square(np.full(len(t), fr)) * env_decay(t - d, 0.25) * (t >= d)
            for fr, a, d in ((1319, .45, 0), (1760, .4, 0.12), (2093, .4, 0.24)))
    S['extra'] = (b, False)
    # the start: a fanfare (this game's own)
    q = 0.13
    mel = [(392, q), (523, q), (659, q), (784, 2 * q), (659, q), (784, 3 * q), (0, q / 2),
           (698, q), (659, q), (587, q), (523, 2 * q), (587, q), (659, q), (523, 4 * q)]
    S['start'] = (tones(mel, 0.42, 0.5) + 0.0, False)
    # a convoy cleared: a short rising run (this game's own)
    S['clear'] = (tones([(523, .08), (659, .08), (784, .08), (1047, .08), (1319, .25)], 0.5), False)
    return S


# the order the game numbers them in (its SN_ equates), with each one's
# priority: a sound starts only over one that matters no more than it does
ORDER = [('shot', 5), ('dive', 3), ('hit', 6), ('flag', 7),
         ('die', 10), ('extra', 9), ('start', 9), ('clear', 9)]

# the hum: 256-sample pages the interrupt goes round by itself (each a
# whole number of the buzz's periods, so it loops without a seam), four
# loudnesses of each of two buzzes; the throb is made by changing pages a
# field at a time (THROB1, THROB2: pages by field, 0-3 the loudness)
HUM_PERIODS = (2, 3)            # 123 Hz and 184 Hz (15734 / 256 = 61.5 Hz a period)
HUM_AMPS = (0.18, 0.32, 0.48, 0.62)
THROB1 = [0, 1, 2, 3, 3, 2, 1, 0, 0, 0]          # 6 Hz at 60 fields a second
THROB2 = [0, 2, 3, 3, 1, 0, 0, 0]                # 7.5 Hz


def hum_pages():
    """8 pages of ring bytes: the slow buzz at four loudnesses, the quick."""
    out = bytearray()
    n = 256
    for per in HUM_PERIODS:
        ph = (np.arange(n) * per / n) % 1.0
        x = np.where(ph < 0.3, 1.0, -1.0) + 0.5 * np.where(((ph * 2) % 1.0) < 0.5, 0.4, -0.4)
        # smoothed round the loop (three times round, the middle kept)
        x3 = np.concatenate([x, x, x])
        y = np.empty_like(x3)
        acc = 0.0
        for i, v in enumerate(x3):
            acc += 0.25 * (v - acc)
            y[i] = acc
        x = y[n:2 * n] / np.max(np.abs(y[n:2 * n]))
        for amp in HUM_AMPS:
            lv = np.clip(np.round(MID + MID * amp * x), 0, TOP).astype(int)
            out += bytes(int(v) * 4 + 2 for v in lv)
    return bytes(out)


# the packed steps: a nibble's step in levels (0-7 up, 8-15 down)
STEPS = [0, 1, 2, 4, 7, 11, 16, 24, -1, -2, -4, -7, -11, -16, -24, -32]


def levels(x):
    v = np.clip(np.round(MID + MID * np.clip(x, -1, 1)), 0, TOP).astype(int)
    return [int(a) for a in v]


def pack(lv):
    """Levels as 4-bit steps (STEPS), the first level whole: each step the
    nearest to where the sound is going that stays in range, followed from
    the level it actually makes, so that the packing never drifts.  Returns
    (the bytes, the levels they make)."""
    acc = lv[0]
    out = bytearray([acc])
    made = [acc]
    k = 1
    while k < len(lv):
        pair = []
        for j in range(2):
            want = lv[k + j] if k + j < len(lv) else MID
            best = min((n for n in range(16) if 0 <= acc + STEPS[n] <= TOP),
                       key=lambda n: abs(acc + STEPS[n] - want))
            acc += STEPS[best]
            made.append(acc)
            pair.append(best)
        out.append((pair[0] << 4) | pair[1])
        k += 2
    return bytes(out), made


def doubled(made):
    """What the loader puts in the extended memory from those levels: each
    after the mean of it and the one before, as ring bytes (level x 4 + 2)."""
    out = bytearray()
    prev = made[0] * 4 + 2
    for i, v in enumerate(made):
        b = v * 4 + 2
        if i:
            out.append((((prev + b) >> 1) | 2) & 255)
        else:
            out.append(b)
        out.append(b)
        prev = b
    return bytes(out)


def encoded():
    """[(name, priority, packed bytes, what the loader makes of them, loops)]"""
    S = make()
    out = []
    for name, pri in ORDER:
        x, loops = S[name]
        if not loops:
            x = fade(x)
        lv = levels(x)
        if loops:
            lv[0] = lv[-1] = MID
        packed, made = pack(lv)
        out.append((name, pri, packed, doubled(made), loops))
    return out


def wav(path):
    """Every sound one after another, as the game plays them, for listening."""
    import struct
    data = bytearray()
    for name, pri, packed, ring, loops in encoded():
        data += bytes((b >> 2) * 4 for b in ring) + bytes([MID * 4]) * 4000
    with open(path, 'wb') as f:
        f.write(b'RIFF' + struct.pack('<I', 36 + len(data)) + b'WAVEfmt ' +
                struct.pack('<IHHIIHH', 16, 1, 1, 15734, 15734, 1, 8) + b'data' +
                struct.pack('<I', len(data)) + data)


if __name__ == '__main__':
    tot = 0
    for name, pri, packed, ring, loops in encoded():
        tot += len(packed)
        print('%-8s %5d packed  %6d in the ring' % (name, len(packed), len(ring)))
    print('total packed', tot)
