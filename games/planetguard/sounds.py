"""sounds.py -- PLANET GUARD's sounds, made here as samples.

The arcade game's sound came from a CPU of its own that played one sound at a
time, the most important one winning, and so does this game's: one stream,
a sample every scan line (15.7 kHz) off the HS interrupt, with the ship's
thrust underneath it whenever nothing else plays.  On the disk each sound
is half that rate (7867 Hz), packed 4 bits a sample; the loader doubles it
back up, each new sample going in with the mean of it and the one before.

They are sound-alikes, made from swept squares and filtered noise the way
the arcade's sound CPU made its sounds out of loops of arithmetic; none is a
recording, and the tunes (the start and the wave's end) are this game's own.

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
    # the laser: a falling zap
    t = t_of(0.24)
    f = 2600 * np.exp(-t / 0.06) + 300
    S['laser'] = (0.8 * env_decay(t, 0.10) * square(f, 0.4) + 0.15 * noise(len(t), 3) * env_decay(t, 0.03), False)
    # an enemy blown up: noise falling away, its edge dulling
    t = t_of(0.60)
    n = lowpass(noise(len(t), 11), 2800 * np.exp(-t / 0.15) + 250)
    S['expl'] = (2.6 * n * env_decay(t, 0.18), False)
    # the ship blown up: a long roar and a falling warble
    t = t_of(2.2)
    n = lowpass(noise(len(t), 12), 1800 * np.exp(-t / 0.7) + 120)
    w = square(700 * np.exp(-t / 0.8) + 60 + 40 * np.sin(2 * np.pi * 9 * t))
    S['die'] = (2.4 * n * env_decay(t, 0.9) + 0.35 * w * env_decay(t, 0.7), False)
    # a lander materializing: a warbling rise
    t = t_of(0.55)
    f = 220 * np.exp(t / 0.22) + 90 * np.sin(2 * np.pi * 28 * t)
    S['mater'] = (0.55 * square(f) * np.minimum(1, t / 0.08) * np.minimum(1, (0.55 - t) / 0.08), False)
    # a humanoid taken, anywhere on the planet: the alarm -- two tones
    # trading places fast, gliding up, with a buzz in them (this game's own)
    t = t_of(0.90)
    hi = (np.floor(t / 0.075) % 2) == 0
    f = np.where(hi, 1180.0, 830.0) * (1 + 0.25 * t) + 40 * np.sin(2 * np.pi * 31 * t)
    e = np.minimum(1, np.minimum(t / 0.01, (0.9 - t) / 0.12))
    S['grab'] = (0.7 * e * square(f, 0.4) + 0.15 * e * square(f * 0.5, 0.5), False)
    # a humanoid caught, and put back down
    S['catch'] = (tones([(523, .07), (659, .07), (784, .07), (1047, .14)], 0.6), False)
    S['save'] = (tones([(784, .07), (1047, .07), (1319, .07), (1568, .18)], 0.6), False)
    # a humanoid lost (and a mutant born): a falling wail
    t = t_of(0.65)
    f = 1100 * np.exp(-t / 0.28) + 140 + 60 * np.sin(2 * np.pi * 11 * t)
    S['hdie'] = (0.65 * square(f) * np.minimum(1, (0.65 - t) / 0.15), False)
    # the smart bomb: a deep boom
    t = t_of(1.10)
    n = lowpass(noise(len(t), 21), 900 * np.exp(-t / 0.3) + 90)
    th = np.sin(2 * np.pi * (45 * t)) * np.exp(-t / 0.25)
    S['sbomb'] = (3.0 * n * env_decay(t, 0.4) + 0.5 * th, False)
    # hyperspace: a rising sweep, three times over
    t = t_of(0.60)
    f = 300 + 2400 * ((t * 5) % 1.0) ** 2
    S['hyper'] = (0.55 * square(f) * np.minimum(1, (0.6 - t) / 0.1), False)
    # an extra ship: a bell
    t = t_of(0.85)
    b = sum(a * square(np.full(len(t), fr)) * env_decay(t - d, 0.25) * (t >= d)
            for fr, a, d in ((1568, .45, 0), (1976, .4, 0.12), (2349, .4, 0.24)))
    S['extra'] = (b, False)
    # a pod bursting into swarmers: chirps
    t = t_of(0.42)
    f = 900 + 1500 * ((t * 14) % 1.0)
    S['swarm'] = (0.5 * square(f, 0.3) * np.minimum(1, (0.42 - t) / 0.1), False)
    # a baiter: a high warbling whine
    t = t_of(0.50)
    f = 1700 + 450 * np.sin(2 * np.pi * 17 * t)
    S['baiter'] = (0.45 * square(f) * np.minimum(1, np.minimum(t / 0.05, (0.5 - t) / 0.1)), False)
    # an enemy's shot: a blip
    t = t_of(0.09)
    S['eshot'] = (0.4 * square(1300 * np.exp(-t / 0.08)) * env_decay(t, 0.05), False)
    # the planet blown up: the biggest roar
    t = t_of(2.30)
    n = lowpass(noise(len(t), 31), 1200 * np.exp(-t / 0.9) + 70)
    w = square(400 * np.exp(-t / 1.0) + 40)
    S['planet'] = (3.0 * n * env_decay(t, 1.0) + 0.3 * w * env_decay(t, 0.9), False)
    # the thrust: a low hiss, looped on itself (filtered round the loop's end)
    n = int(0.25 * RATE)
    x = noise(3 * n, 41)
    y = lowpass(x, 700)[n:2 * n]
    S['thrust'] = (1.3 * y, True)
    # a wave starting: a rising chord (this game's own)
    t = t_of(1.30)
    base = 130 * np.exp(np.minimum(t, 0.9) / 0.65)
    e = np.minimum(1, np.minimum(t / 0.05, (1.3 - t) / 0.3))
    S['start'] = (e * (0.3 * square(base) + 0.25 * square(base * 1.26) + 0.25 * square(base * 1.5)), False)
    # a wave done: a little tune (this game's own)
    q = 0.11
    S['wave'] = (tones([(523, q), (659, q), (784, q), (659, q), (784, q), (1047, 3 * q), (0, q / 2),
                        (988, q), (1047, 4 * q)], 0.55), False)
    return S


# the order the game numbers them in (its SN_ equates), with each one's
# priority: a sound starts only over one that matters no more than it does
ORDER = [('laser', 3), ('expl', 4), ('die', 10), ('mater', 2), ('grab', 8), ('catch', 7),
         ('save', 7), ('hdie', 6), ('sbomb', 8), ('hyper', 8), ('extra', 9), ('swarm', 5),
         ('baiter', 5), ('eshot', 1), ('planet', 10), ('thrust', 0), ('start', 9), ('wave', 9)]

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
