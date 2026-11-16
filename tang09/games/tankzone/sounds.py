"""sounds.py -- TANK ZONE's sounds, made here as samples for the extended memory.

The game plays them at 7867 Hz (each sample twice, one a scan line) on two
channels mixed with the engine, which the game makes itself as it plays:

  channel A, the bangs:  the cannon (loud, the player's; soft, the enemy's)
                         and the explosions (loud and soft)
  channel B, the tones:  the radar's ping, the new enemy's three boops, the
                         bonus tank's four beeps, the bump and "merp" of
                         running into something, the saucer's warble (a
                         loop, while one is about) and its end, the missile's
                         buzz (a loop), and the high-score fanfare

They are sound-alikes, made from noise and squares the way the arcade's
discrete circuits and POKEY made theirs; none of them is a recording.  The
fanfare is an original tune.

Levels: channel A 0-31, channel B 0-15 (the engine is 0-15), so the three
together never pass the DAC's 63.  Each sample is stored as level * 4 (the
DAC's bits 7-2); channel A's has bit 1 set too, which keeps the RS-232 line
idle (bit 1 of $FF20) for the Nano's virtual printer.
"""
import math

RATE = 15734.26 / 2


class Noise:
    def __init__(self, seed=0xACE1):
        self.s = seed

    def __call__(self):
        s = self.s
        b = ((s >> 0) ^ (s >> 2) ^ (s >> 3) ^ (s >> 5)) & 1
        self.s = (s >> 1) | (b << 15)
        return (self.s & 0xFF) / 255.0


def boom(secs, amp, cut0, cut1, decay, seed, thump=0.0, tf=55):
    """Low-passed noise falling away, its cut-off falling too, and a thump."""
    nz = Noise(seed)
    n = int(secs * RATE)
    out = []
    lp = 0.5
    for i in range(n):
        t = i / RATE
        env = math.exp(-t / decay)
        if t < 0.004:
            env *= t / 0.004
        cut = cut1 + (cut0 - cut1) * math.exp(-t / (decay * 0.6))
        a = 1 - math.exp(-2 * math.pi * cut / RATE)
        lp += a * (nz() - lp)
        v = (lp - 0.5) * 2.2 + 0.5
        v = min(1.0, max(0.0, v))
        th = thump * math.exp(-t / 0.08) * (0.5 + 0.5 * math.sin(2 * math.pi * tf * t))
        out.append(amp * env * (0.75 * v + 0.25) + amp * th)
    return out


def square(freqs, secs, amp, env=None, duty=0.5):
    """A square whose frequency is freqs(t) (or a number), height amp*env(t)."""
    n = int(secs * RATE)
    out = []
    ph = 0.0
    for i in range(n):
        t = i / RATE
        f = freqs(t) if callable(freqs) else freqs
        ph = (ph + f / RATE) % 1.0
        e = env(t) if env else 1.0
        out.append(amp * e if ph < duty else 0.0)
    return out


def silence(secs):
    return [0.0] * int(secs * RATE)


def decay(tau, attack=0.003):
    return lambda t: min(1.0, t / attack) * math.exp(-t / tau)


def tones(notes, amp, duty=0.5):
    """(frequency or 0 for a rest, seconds) one after another, each note's
    end softened."""
    out = []
    for f, d in notes:
        if f == 0:
            out += silence(d)
        else:
            out += square(f, d, amp, lambda t, d=d: min(1.0, (d - t) / 0.012, t / 0.004), duty)
    return out


def loop_ok(samples):
    return samples


def make():
    """{name: (levels, loops)}"""
    S = {}
    S['cannon'] = (boom(0.55, 31, 2600, 300, 0.16, 0x1234, thump=0.5), False)
    S['cannon_soft'] = (boom(0.40, 16, 2000, 250, 0.12, 0x4321, thump=0.4), False)
    S['expl'] = (boom(1.50, 31, 1500, 120, 0.45, 0x7777, thump=0.7, tf=40), False)
    S['expl_soft'] = (boom(0.80, 18, 1200, 150, 0.25, 0x5A5A, thump=0.5, tf=45), False)
    # channel B
    S['ping'] = (square(lambda t: 1250 - 600 * t, 0.16, 15, decay(0.045)), False)
    S['boops'] = (tones([(330, 0.09), (0, 0.06), (330, 0.09), (0, 0.06), (330, 0.09)], 13), False)
    S['beeps'] = (tones([(880, 0.10), (0, 0.07)] * 3 + [(880, 0.10)], 13), False)
    S['bump'] = (square(70, 0.12, 15, decay(0.05), 0.5) +
                 square(lambda t: 520 * math.exp(-t / 0.18) + 110, 0.32, 12,
                        lambda t: min(1.0, (0.32 - t) / 0.05), 0.4), False)
    # the saucer: a warble, eight wobbles a second, looped on a whole wobble
    n = int(round(RATE / 8))
    sw = []
    ph = 0.0
    for i in range(n):
        t = i / RATE
        f = 700 + 220 * math.sin(2 * math.pi * 8 * t)
        ph = (ph + f / RATE) % 1.0
        sw.append(9 if ph < 0.5 else 0)
    S['saucer'] = (sw, True)
    S['saucer_die'] = (square(lambda t: (900 + 300 * math.sin(2 * math.pi * 12 * t)) * math.exp(-t / 0.6),
                              1.10, 14, lambda t: min(1.0, (1.1 - t) / 0.3)), False)
    # the missile: a buzz, a sawtooth at 120 Hz beating at 30, a tenth of a
    # second looped (12 and 3 whole cycles of them)
    n = int(round(RATE / 10))
    mb = []
    for i in range(n):
        t = i / RATE
        saw = (120 * t) % 1.0
        am = 0.6 + 0.4 * math.sin(2 * math.pi * 30 * t)
        mb.append(12 * saw * am)
    S['missile'] = (mb, True)
    # the fanfare: an original, for a new high score and 100,000
    q = 0.13
    tune = [(523, q), (659, q), (784, q), (1047, 2 * q), (0, q / 2), (784, q), (1047, 3 * q), (0, q),
            (880, q), (784, q), (698, q), (659, q), (587, q), (659, q), (784, 4 * q)]
    S['fanfare'] = (tones(tune, 14, 0.5), False)
    return S


# the order the game numbers them in (tz.asm's SN_ equates), with the channel
ORDER = [('cannon', 0), ('cannon_soft', 0), ('expl', 0), ('expl_soft', 0),
         ('ping', 1), ('boops', 1), ('beeps', 1), ('bump', 1), ('saucer', 1), ('saucer_die', 1),
         ('missile', 1), ('fanfare', 1)]


def encoded():
    """[(name, channel, bytes, loops)]: each level as the byte the ring holds."""
    S = make()
    out = []
    for name, ch in ORDER:
        lv, loops = S[name]
        top = 31 if ch == 0 else 15
        b = bytes(((min(top, max(0, int(round(v)))) << 2) | (2 if ch == 0 else 0)) for v in lv)
        out.append((name, ch, b, loops))
    return out


def engine_wave(beats, peak, tau, seed):
    """The engine's note: 128 pairs (one time round the ring), `beats` pulses
    in it, each rising to `peak` and dying away, a little rough.  As the
    ring's bytes: level x 4 + 2."""
    nz = Noise(seed)
    out = []
    per = 128 // beats
    for i in range(128):
        t = i % per
        env = (t / 3.0) if t < 3 else math.exp(-(t - 3) / tau)
        v = peak * env + (nz() - 0.5) * 1.6 * (0.4 + env)
        out.append((min(7, max(0, int(round(v)))) << 2) | 2)
    return bytes(out)


ENGW0 = (1, 5.5, 22.0, 0x3A5C)       # idle: 61 a second
ENGW1 = (2, 7.0, 13.0, 0x5C3A)       # moving: 123 a second


def wav(path, name):
    """One sound as a .wav, to listen to."""
    import struct
    for n, ch, b, loops in encoded():
        if n == name:
            data = bytes(v for v in b for _ in range(2))
            data = bytes((x >> 2) * 4 for x in data)
            with open(path, 'wb') as f:
                f.write(b'RIFF' + struct.pack('<I', 36 + len(data)) + b'WAVEfmt ' +
                        struct.pack('<IHHIIHH', 16, 1, 1, 15734, 15734, 1, 8) + b'data' +
                        struct.pack('<I', len(data)) + data)
