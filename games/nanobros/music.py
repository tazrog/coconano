"""music.py -- NANO BROS.'s tunes and sound effects.

The tunes are this game's own.  Three square-wave voices, as the arcade's
sound chip has: a lead at 50% duty, a harmony at 25%, and a bass.  They are
made into samples here, at the rate the game plays its music (7.86 kHz, half
the scan-line rate: each is played twice), and kept as runs -- a square wave
is long runs of one level -- and the game unpacks them into the extended
memory while the WORLD screen is up.

A tune is patterns played in an order; only the distinct patterns are kept.
Each level has three tracks: its tune (looping), losing a life, and the
course-clear fanfare.

The sound effects are made by the game itself as it plays, on a fourth voice
(square or noise), from the steps in EFFECTS: one step a frame.
"""
import math
import struct

RATE = 15720.0 / 2               # samples a second (each played twice)
FRAME = RATE / 60                # samples a frame
NOTES = {'C': 0, 'D': 2, 'E': 4, 'F': 5, 'G': 7, 'A': 9, 'B': 11}
AMP = (14, 8, 12)               # the voices' heights, in DAC steps (of 64)


def freq(name):
    """'C5', 'F#4', 'Bb3' -> Hz (A4 = 440)"""
    n = NOTES[name[0]]
    i = 1
    while name[i] in '#b':
        n += 1 if name[i] == '#' else -1
        i += 1
    octave = int(name[i:])
    return 440.0 * 2 ** ((n + 12 * (octave + 1) - 69) / 12)


def voice(spec, step):
    """'C5/2 E5/2 -/4 ...': (Hz or 0, frames) pairs; a length is in steps"""
    out = []
    for tok in spec.split():
        n, l = tok.split('/')
        out.append((0 if n == '-' else freq(n), int(l) * step))
    return out


def render(voices, duty=(0.5, 0.25, 0.5), staccato=(0.85, 0.6, 0.9)):
    """three voices -> DAC values (multiples of 4) at RATE"""
    total = [sum(l for f, l in v) for v in voices]
    assert len(set(total)) == 1, total
    n = int(round(total[0] * FRAME))
    out = [0] * n
    for k, v in enumerate(voices):
        t = 0.0
        for f, l in v:
            s0, s1 = int(round(t * FRAME)), int(round((t + l) * FRAME))
            if f:
                on = s0 + int((s1 - s0) * staccato[k])
                ph = 0.0
                d = f / RATE
                for s in range(s0, on):
                    if ph < duty[k]:
                        out[s] += AMP[k]
                    ph += d
                    if ph >= 1:
                        ph -= 1
            t += l
    return [4 * min(v, 63) for v in out]


def runs(samples):
    """samples -> runs: a byte b < $C0 is level (b & $3F)*4 for (b >> 6) + 1
    samples (1-3); $C0 | level then a count byte is 1-256 of them"""
    out = bytearray()
    i = 0
    while i < len(samples):
        v = samples[i] >> 2
        j = i
        while j < len(samples) and samples[j] >> 2 == v and j - i < 256:
            j += 1
        r = j - i
        if r <= 3:
            out.append(((r - 1) << 6) | v)
        else:
            out += bytes([0xC0 | v, r - 1])
        i = j
    return bytes(out)


# --- level 1's tune: bright, in C, 150 beats a minute (a step is a 16th: 6 frames)
S1 = 6
L1A = ("C5/2 -/1 E5/1 G5/2 E5/2 A5/3 G5/1 E5/2 C5/2 "
       "D5/2 -/1 F5/1 A5/2 F5/2 G5/6 -/2 "
       "E5/2 -/1 G5/1 C6/2 G5/2 A5/3 G5/1 F5/2 E5/2 "
       "D5/2 E5/2 F5/2 D5/2 C5/6 -/2")
H1A = ("-/2 G4/2 -/2 G4/2 -/2 A4/2 -/2 A4/2 "
       "-/2 A4/2 -/2 A4/2 -/2 B4/2 -/2 B4/2 "
       "-/2 G4/2 -/2 G4/2 -/2 A4/2 -/2 A4/2 "
       "-/2 B4/2 -/2 B4/2 -/2 G4/2 -/2 E4/2")
B1A = ("C3/2 G3/2 C3/2 G3/2 A2/2 E3/2 A2/2 E3/2 "
       "D3/2 A3/2 D3/2 A3/2 G2/2 D3/2 G2/2 D3/2 "
       "C3/2 G3/2 C3/2 G3/2 F2/2 C3/2 F2/2 C3/2 "
       "G2/2 D3/2 G2/2 B2/2 C3/2 G3/2 C3/2 E3/2")
L1B = ("A5/2 G5/1 A5/1 -/2 F5/2 E5/2 F5/1 E5/1 -/2 C5/2 "
       "D5/2 E5/2 F5/2 G5/2 A5/3 G5/1 -/4 "
       "A5/2 G5/1 A5/1 -/2 C6/2 B5/2 A5/2 G5/2 E5/2 "
       "F5/2 E5/2 D5/2 B4/2 C5/4 -/4")
H1B = ("-/2 C5/2 -/2 C5/2 -/2 A4/2 -/2 A4/2 "
       "-/2 Bb4/2 -/2 Bb4/2 -/2 C5/2 -/2 C5/2 "
       "-/2 C5/2 -/2 C5/2 -/2 E5/2 -/2 E5/2 "
       "-/2 A4/2 -/2 F4/2 -/2 G4/2 -/2 G4/2")
B1B = ("F2/2 C3/2 F2/2 C3/2 F2/2 C3/2 F2/2 A2/2 "
       "Bb2/2 F3/2 Bb2/2 F3/2 C3/2 G3/2 C3/2 E3/2 "
       "F2/2 C3/2 F2/2 C3/2 A2/2 E3/2 A2/2 E3/2 "
       "D3/2 A3/2 G2/2 D3/2 C3/2 G3/2 C3/4")

# --- level 2's tune: under the ground, sparse and low, in A minor
S2 = 7
L2A = ("A4/1 -/1 C5/1 -/1 E5/1 -/1 A5/1 -/9 G4/1 -/1 B4/1 -/1 D5/1 -/1 G5/1 -/9 "
       "F4/1 -/1 A4/1 -/1 C5/1 -/1 F5/1 -/9 E4/1 -/1 G#4/1 -/1 B4/1 -/1 E5/1 -/9")
H2A = "-/64"
B2A = ("A2/1 -/7 A2/1 -/3 E2/1 -/3 G2/1 -/7 G2/1 -/3 D2/1 -/3 "
       "F2/1 -/7 F2/1 -/3 C3/1 -/3 E2/1 -/7 E2/1 -/3 B2/1 -/3")
L2B = ("C5/1 -/1 B4/1 -/1 A4/1 -/1 E4/1 -/1 A4/2 -/6 C5/1 -/1 D5/1 -/1 E5/1 -/1 D5/1 -/1 C5/2 -/6 "
       "B4/1 -/1 A4/1 -/1 G#4/1 -/1 E4/1 -/1 G#4/2 -/6 A4/1 -/1 B4/1 -/1 C5/1 -/1 B4/1 -/1 A4/2 -/6")
H2B = "-/64"
B2B = ("A2/1 -/3 A2/1 -/3 A2/1 -/3 A2/1 -/3 F2/1 -/3 F2/1 -/3 F2/1 -/3 F2/1 -/3 "
       "E2/1 -/3 E2/1 -/3 E2/1 -/3 E2/1 -/3 A2/1 -/3 A2/1 -/3 E2/1 -/3 A2/1 -/3")

# --- the jingles (both levels): losing a life, and the course cleared
SJ = 6
DEATH = (("C5/1 C#5/1 D5/2 -/6 B4/2 F5/2 -/2 F5/2 F5/3 E5/3 D5/3 C5/2 E4/2 -/2 E4/2 C4/4 -/4",
          "-/10 G4/2 D5/2 -/2 D5/2 D5/3 C5/3 B4/3 G4/2 C4/2 -/2 C4/2 -/8",
          "-/10 G2/4 -/2 G2/2 G2/3 A2/3 B2/3 C3/2 -/4 C3/2 C2/4 -/4"))
CLEAR = (("G4/3 C5/3 E5/3 G5/3 C6/3 E6/3 G6/9 E6/9 Ab4/3 C5/3 Eb5/3 Ab5/3 C6/3 Eb6/3 Ab6/9 Eb6/9 "
          "Bb4/3 D5/3 F5/3 Bb5/3 D6/3 F6/3 Bb6/9 Bb6/2 Bb6/2 Bb6/2 C7/18",
          "E4/3 G4/3 C5/3 E5/3 G5/3 C6/3 E6/9 C6/9 C5/3 Eb5/3 Ab5/3 C6/3 Eb6/3 Ab6/3 C6/9 Ab5/9 "
          "D5/3 F5/3 Bb5/3 D6/3 F6/3 Bb6/3 D6/9 D6/2 D6/2 D6/2 E6/18",
          "C3/3 E3/3 G3/3 C4/3 E4/3 G4/3 C4/9 G3/9 Ab2/3 C3/3 Eb3/3 Ab3/3 C4/3 Eb4/3 Ab3/9 Eb3/9 "
          "Bb2/3 D3/3 F3/3 Bb3/3 D4/3 F4/3 Bb3/9 Bb3/2 Bb3/2 Bb3/2 C4/18"))


def patterns(lev):
    if lev == 1:
        pats = [(L1A, H1A, B1A, S1), (L1B, H1B, B1B, S1)]
        tune = [0, 0, 1, 0]
    else:
        pats = [(L2A, H2A, B2A, S2), (L2B, H2B, B2B, S2)]
        tune = [0, 0, 1, 1]
    pats += [DEATH + (5,), CLEAR + (2,)]
    return pats, tune


def level_music(lev):
    """the level's music, packed: (pattern count, then each pattern's sample
    count and packed size, 2 bytes each), the three tracks (pattern numbers,
    $FF loops to the start, $FE stops), then the packed patterns"""
    pats, tune = patterns(lev)
    packed, counts = [], []
    for l, h, b, step in pats:
        s = render([voice(l, step), voice(h, step), voice(b, step)])
        counts.append(len(s))
        packed.append(runs(s))
    out = bytearray([len(pats)])
    for n, p in zip(counts, packed):
        out += struct.pack('>HH', n, len(p))
    np = len(pats)
    tracks = [bytes(tune) + b'\xff', bytes([np - 2]) + b'\xfe', bytes([np - 1]) + b'\xfe']
    for t in tracks:
        out += t + bytes(8 - len(t))
    for p in packed:
        out += p
    return bytes(out)


# --- the sound effects: steps of (Hz or 0, volume 0-15, kind), a frame each.
# kind: 0 square 50%, 1 square 25%, 2 noise
def sweep(f0, f1, n, vol, kind=0, decay=0):
    return [(f0 * (f1 / f0) ** (k / max(1, n - 1)), max(0, vol - decay * k), kind) for k in range(n)]


def tones(seq, vol, kind=0, decay=0):
    out = []
    for f, n in seq:
        out += [(freq(f), max(0, vol - decay * k), kind) for k in range(n)]
    return out


EFFECTS = {
    'JUMP': sweep(260, 620, 9, 11, 0, 1),
    'COIN': tones([('B5', 4)], 12) + tones([('E6', 22)], 12, 0, 0.5),
    'STOMP': sweep(700, 200, 6, 13, 0, 2),
    'KICK': sweep(1500, 600, 3, 13, 1, 3),
    'BUMP': sweep(220, 120, 5, 13, 0, 2),
    'BREAK': sweep(2000, 400, 12, 14, 2, 1),
    'GROW': [x for n in ('C5', 'G4', 'C5', 'E5', 'G5', 'C6', 'G5', 'C6') for x in tones([(n, 3)], 12)],
    'SHRINK': [x for n in ('C6', 'G5', 'E5', 'C5', 'G4', 'E4', 'C4', 'G3') for x in tones([(n, 3)], 12)],
    'SPROUT': sweep(200, 900, 20, 10, 1),
    '1UP': [x for n in ('E6', 'G6', 'E7', 'C7', 'D7', 'G7') for x in tones([(n, 5)], 11)],
    'TICK': tones([('C7', 2)], 9, 1),
}
FX_ORDER = ['STOMP', 'KICK', 'BUMP', 'BREAK', 'COIN', '1UP', 'GROW', 'SHRINK', 'SPROUT', 'TICK', 'JUMP']


def fx_step(f, vol, kind):
    """an effect's step as the mixer takes it: how long the voice is on and
    off (in pairs of samples, 8.8 fixed: at least one), its height x4, and
    its kind (0 square, 1 noise)"""
    if kind == 2:
        on = off = 1.0
    else:
        per = RATE / f if f else 32.0
        on = per * (0.5 if kind == 0 else 0.25)
        off = per - on
    fix = lambda v: max(0x100, min(0x7FFF, int(round(v * 256))))
    return fix(on), fix(off), int(round(vol)) * 4, 1 if kind == 2 else 0


def effects_asm():
    """sound.asm's effect table: each step (on, off, height, kind), a height
    of $FF ends it"""
    lines = ['; the sound effects, made by music.py: a step a frame -- how long the',
             '; voice is on, then off, in pairs of samples (8.8), its height x4, its',
             '; kind (0 square, 1 noise); a height of $FF ends it']
    for k, name in enumerate(FX_ORDER):
        lines.append('FX_%-8s equ     %d' % (name, k + 1))
    lines.append('FXTAB')
    for name in FX_ORDER:
        lines.append('        fdb     FXD_%s' % name)
    for name in FX_ORDER:
        lines.append('FXD_%s' % name)
        for f, vol, kind in EFFECTS[name]:
            on, off, h, k = fx_step(f, vol, kind)
            lines.append('        fdb     $%04X,$%04X' % (on, off))
            lines.append('        fcb     $%02X,%d' % (h, k))
        lines.append('        fdb     0,0')
        lines.append('        fcb     $FF,0')
    return '\n'.join(lines) + '\n'


if __name__ == '__main__':
    for lev in (1, 2):
        m = level_music(lev)
        pats, tune = patterns(lev)
        print('level %d: %d patterns, %d bytes packed' % (lev, len(pats), len(m)))
