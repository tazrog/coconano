"""music.py -- HOPPER's tunes and sound effects.

The tunes are this game's own, written in the manner of the arcade game's
(bright marches and children's-song tunes on a three-voice sound chip); none
is the arcade's.  Three square-wave voices: a lead at 50% duty, a harmony at
25%, and a bass.  They go on the disk as notes, and the game makes them into
samples as it loads (sound.asm's musprep), band-limited, at the rate it
plays its music (7.86 kHz, half the scan-line rate: each is played twice),
into the extended memory.  synth() here is the same arithmetic, step for
step (NANO BROS.'s, whose engine this is).

As the arcade game's music does, the tune in play changes each time a frog
gets home: four of them, round in turn.

The sound effects are made by the game as it plays, on a fourth voice
(square or noise), from the steps in EFFECTS: one step a frame.
"""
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


# The game makes the samples itself, from the notes, while the WORLD screen is
# up (sound.asm's musprep), so a level's music on the disk is only its notes.
# synth() here is the same arithmetic, step for step, and the test checks the
# two agree byte for byte.
#
# The squares are band-limited, or near it: each edge is put where it really
# falls, to a 16th of a sample, and the two samples either side of it take
# part of the step (a two-point polyBLEP).  Plain squares at this rate have
# their edges snapped to whole samples, and the harmonics above half the rate
# fold back down as notes that are not in the tune: under 4 kHz that junk was
# only 9 to 17 dB under the music, a light static.  This way it is 10 to 16 dB
# further down.  (Owner, 2026-10-12.)
#
# Times are in 256ths of a sample (24 bits: a pattern is at most 65535
# samples), so the notes are in tune; an edge's place between two samples
# is taken to a 16th.  A frame is 131 samples exactly.
SUB = 256
FRAME_SUB = 131 * SUB
EK = 16
ET1 = [round(256 * (k / EK) ** 2 / 2) for k in range(EK)]       # the sample before an edge: x^2/2
ET2 = [round(256 * (1 - k / EK) ** 2 / 2) for k in range(EK)]   # the sample after: (1-x)^2/2
DUTY = (128, 64, 128)           # the voices' duty, /256: lead 50%, harmony 25%, bass 50%
GATE = (218, 154, 230)          # and how much of each note sounds, /256


def corr(h, t):
    q = (abs(h) * t + 128) >> 8
    return q if h >= 0 else -q


def notes(voices, step):
    """a pattern's three voices -> each a list of notes: (period, high time,
    length, sounding time), in 256ths of a sample; a rest has period 0.  (Its
    rises are ceil(sounding time / period); only the last one's fall can be
    cut short, at the end of the sounding.)"""
    out = []
    for vi, v in enumerate(voices):
        vn = []
        for f, frames in v:
            L = frames * FRAME_SUB
            if f:
                P = int(round(SUB * RATE / f))
                vn.append((P, (P * DUTY[vi]) >> 8, L, (L * GATE[vi]) >> 8))
            else:
                vn.append((0, 0, L, 0))
        out.append(vn)
    return out


def edges(vn, amp):
    t0 = 0
    for P, H, L, G in vn:
        if P:
            end, c = t0 + G, t0
            while c < end:
                yield c, amp
                f = c + H
                if f >= end:
                    yield end, -amp
                    break
                yield f, -amp
                c += P
        t0 += L


def synth(nv):
    """the notes of a pattern's three voices -> its samples (DAC values, x 4)"""
    n = sum(L for P, H, L, G in nv[0]) // SUB
    ev = sorted(e for vi in range(3) for e in edges(nv[vi], AMP[vi]))
    out = []
    lev, w, pv = 0, -1, [0, 0]          # samples w and w+1 are still to be written
    def put(v):
        if len(out) < n:
            out.append(4 * max(0, min(63, v)) + 2)
    for T, h in ev:
        a = (T + SUB - 1) // SUB
        k = (a * SUB - T) >> 4
        d = (a - 1) - w                 # the window on to samples a-1 and a
        if d == 1:
            if w >= 0:
                put(pv[0])
            pv = [pv[1], lev]
        elif d >= 2:
            if w >= 0:
                put(pv[0])
            put(pv[1])
            for _ in range(d - 2):
                put(lev)
            pv = [lev, lev]
        w = a - 1
        lev += h
        pv[1] += h
        pv[0] += corr(h, ET1[k])
        pv[1] -= corr(h, ET2[k])
    if w >= 0:
        put(pv[0])
    put(pv[1])
    while len(out) < n:
        put(lev)
    return out


def render(voices, step):
    return synth(notes(voices, step))


# ---------------------------------------------------------------------------
# The tunes.  A tune is its lead, written out, and its chords, a bar at a
# time; the bass and the harmony are made from the chords: the bass the root
# and the fifth in eighths, the harmony the chord's third and fifth on the
# off-beats.  A bar is 16 steps (16ths).
CHORDS = {'': (0, 4, 7), 'm': (0, 3, 7), '7': (0, 4, 10), 'm7': (0, 3, 10), 'dim': (0, 3, 6)}
NAMES = ['C', 'C#', 'D', 'Eb', 'E', 'F', 'F#', 'G', 'Ab', 'A', 'Bb', 'B']


def chord(name):
    """'F', 'Gm', 'C7', 'Bb' -> (root pitch class, intervals)"""
    root = name[:2] if len(name) > 1 and name[1] in '#b' else name[:1]
    kind = name[len(root):]
    pc = {'C': 0, 'D': 2, 'E': 4, 'F': 5, 'G': 7, 'A': 9, 'B': 11}[root[0]]
    if len(root) > 1:
        pc += 1 if root[1] == '#' else -1
    return pc % 12, CHORDS[kind]


def pname(pc, octave):
    return NAMES[pc % 12] + str(octave + (pc // 12))


def bass(chords, style='march'):
    """chords: [(name, steps)] -> the bass line"""
    out = []
    for name, steps in chords:
        pc, iv = chord(name)
        k = 0
        while k < steps:
            n = pname(pc, 2) if (k // 4) % 2 == 0 else pname(pc + 7, 2)
            out.append('%s/2 -/2' % n if style == 'march' else '%s/4' % n)
            k += 4
    return ' '.join(out)


def harmony(chords):
    """the chord's third, then its fifth, on the off-beats of beats 2 and 4"""
    out = []
    t = 0
    for name, steps in chords:
        pc, iv = chord(name)
        k = 0
        while k < steps:
            if (t // 4) % 2:
                n = pname(pc + iv[1 + (t // 8) % 2], 4)
                out.append('-/2 %s/2' % n)
            else:
                out.append('-/4')
            k += 4
            t += 4
    return ' '.join(out)


def steps_of(spec):
    return sum(int(t.split('/')[1]) for t in spec.split())


def down(spec):
    """a line an octave lower (the game makes its music as it loads, and
    the time that takes goes with the number of edges: half as many)"""
    out = []
    for tok in spec.split():
        n, l = tok.split('/')
        if n != '-':
            n = n[:-1] + str(int(n[-1]) - 1)
        out.append(n + '/' + l)
    return ' '.join(out)


def tune(lead, chords, step, style='march', halves=(0, 1)):
    """A tune of 8 bars as two patterns of 4 (a pattern is at most 65535
    samples): [(lead, harmony, bass, step), ...] -- or only the halves
    asked for; lengths checked"""
    n = steps_of(lead)
    assert n == sum(s for _, s in chords), (n, sum(s for _, s in chords))
    lead = down(lead)
    toks, out, k, cur = lead.split(), [], 0, []
    halv = []
    for t in toks:
        cur.append(t)
        k += int(t.split('/')[1])
        if k == 64:
            halv.append(' '.join(cur))
            cur, k = [], 0
    assert not cur and len(halv) == 2, 'a tune is 8 bars, split at bar 4'
    ch = [[], []]
    k = 0
    for c, st in chords:
        ch[0 if k < 64 else 1].append((c, st))
        k += st
    return [(halv[i], harmony(ch[i]), bass(ch[i], style), step) for i in halves]


def bars(*cs):
    """'F' 'Gm C' ... -> [(chord, steps)]: a bar each, split evenly"""
    out = []
    for c in cs:
        parts = c.split()
        for p in parts:
            out.append((p, 16 // len(parts)))
    return out


# --- in play: four tunes, a new one each time a frog gets home ---------------
PLAY_A = tune(
    "F5/2 F5/2 A5/2 C6/2 A5/4 F5/4 "
    "G5/2 G5/2 Bb5/2 D6/2 C6/8 "
    "A5/2 A5/2 C6/2 A5/2 G5/4 F5/4 "
    "E5/2 G5/2 C6/2 E5/2 F5/8 "
    "D6/2 C6/2 Bb5/2 A5/2 G5/4 C6/4 "
    "C6/2 Bb5/2 A5/2 G5/2 F5/4 A5/4 "
    "G5/2 A5/2 Bb5/2 G5/2 E5/2 F5/2 G5/2 E5/2 "
    "F5/4 C5/4 F5/6 -/2",
    bars('F', 'Gm C', 'F', 'C F', 'Bb C', 'F Dm', 'Gm C', 'F'), 7, halves=(0,))

PLAY_B = tune(
    "G5/3 E5/1 G5/2 C6/2 B5/2 A5/2 G5/4 "
    "F5/3 D5/1 F5/2 A5/2 G5/2 F5/2 E5/4 "
    "E5/2 G5/2 C6/2 E6/2 D6/2 C6/2 A5/4 "
    "G5/2 A5/2 G5/2 F5/2 E5/2 D5/2 G5/4 "
    "G5/3 E5/1 G5/2 C6/2 B5/2 A5/2 G5/4 "
    "A5/3 F5/1 A5/2 D6/2 C6/2 B5/2 A5/4 "
    "G5/2 E6/2 D6/2 C6/2 B5/2 D6/2 G5/4 "
    "C6/4 G5/2 E5/2 C5/6 -/2",
    bars('C', 'Dm G', 'C Am', 'G', 'C', 'F D7', 'C G', 'C'), 6, halves=(0,))

PLAY_C = tune(
    "D5/2 G5/2 G5/2 G5/2 B5/2 A5/2 G5/4 "
    "E5/2 A5/2 A5/2 A5/2 C6/2 B5/2 A5/4 "
    "B5/2 D6/2 D6/2 B5/2 C6/2 A5/2 F#5/4 "
    "G5/2 B5/2 A5/2 F#5/2 G5/8 "
    "E6/2 D6/2 C6/2 B5/2 A5/2 B5/2 C6/4 "
    "D6/2 C6/2 B5/2 A5/2 G5/2 A5/2 B5/4 "
    "C6/2 B5/2 A5/2 G5/2 F#5/2 G5/2 A5/2 F#5/2 "
    "G5/4 D5/4 G5/6 -/2",
    bars('G', 'Am', 'G D', 'D G', 'C Am', 'G', 'Am D', 'G'), 7, halves=(1,))

PLAY_D = tune(
    "D5/2 F5/2 A5/2 D6/2 C6/2 A5/2 F5/4 "
    "C5/2 E5/2 G5/2 C6/2 Bb5/2 G5/2 E5/4 "
    "F5/2 A5/2 C6/2 F6/2 E6/2 C6/2 A5/4 "
    "E5/2 G5/2 Bb5/2 A5/2 G5/2 F5/2 E5/4 "
    "D5/2 F5/2 A5/2 D6/2 C6/2 A5/2 F5/4 "
    "Bb4/2 D5/2 F5/2 Bb5/2 A5/2 F5/2 D5/4 "
    "G5/2 Bb5/2 A5/2 G5/2 F5/2 E5/2 C#5/4 "
    "D5/4 A4/4 D5/6 -/2",
    bars('Dm', 'C', 'F', 'C7', 'Dm', 'Bb', 'Gm A7', 'Dm'), 6, halves=(1,))

# --- the title's tune ----------------------------------------------------------
TITLE = tune(
    "Bb4/2 D5/2 F5/2 Bb5/2 A5/2 F5/2 D5/2 F5/2 "
    "G5/2 Eb5/2 G5/2 C6/2 Bb5/4 G5/4 "
    "F5/2 A5/2 C6/2 F6/2 Eb6/2 C6/2 A5/2 C6/2 "
    "Bb5/4 F5/4 Bb5/6 -/2 "
    "D6/2 C6/2 Bb5/2 A5/2 G5/2 A5/2 Bb5/4 "
    "C6/2 Bb5/2 A5/2 G5/2 F5/4 D5/4 "
    "Eb5/2 G5/2 Bb5/2 Eb6/2 D6/2 C6/2 A5/4 "
    "Bb5/4 D5/4 Bb4/6 -/2",
    bars('Bb', 'Eb Cm', 'F7', 'Bb', 'Bb Gm', 'Cm F', 'Eb F7', 'Bb'), 7, halves=(0,))

# --- the jingles ----------------------------------------------------------------
# the start of a game, and of each round
START = ("C5/1 E5/1 G5/1 C6/1 -/1 G5/1 C6/3 -/1 D6/1 C6/1 B5/1 C6/1 D6/1 E6/1 C6/4 -/4 "
         "G5/1 A5/1 B5/1 G5/1 D6/2 B5/2 G6/4 F6/2 D6/2 E6/2 C6/2 G5/4 C6/8 -/8",
         "E4/1 G4/1 C5/1 E5/1 -/1 E5/1 E5/3 -/1 G5/1 E5/1 D5/1 E5/1 G5/1 G5/1 E5/4 -/4 "
         "D5/1 F5/1 G5/1 D5/1 B5/2 G5/2 D6/4 D6/2 B5/2 C6/2 G5/2 E5/4 E5/8 -/8",
         "C3/4 -/2 C3/2 G2/4 -/2 G2/2 C3/2 G2/2 C3/2 -/2 "
         "G2/4 -/2 G2/2 G2/2 D3/2 G2/2 -/2 C3/2 G2/2 E3/2 C3/2 C2/8 -/8")
# a frog home
HOME = ("G5/1 A5/1 B5/1 D6/1 G6/3 -/1 E6/1 F#6/1 G6/4 -/4",
        "D5/1 F#5/1 G5/1 B5/1 D6/3 -/1 C6/1 C6/1 B5/4 -/4",
        "G2/2 -/2 D3/2 -/2 G2/2 D3/2 G2/4 -/2")
# all five home: the round cleared
LEVEL = ("C5/2 C5/1 C5/1 E5/2 G5/2 C6/2 -/2 G5/2 C6/2 "
         "D6/2 D6/1 D6/1 F6/2 D6/2 B5/2 G5/2 B5/2 D6/2 "
         "E6/2 D6/1 C6/1 B5/2 C6/2 D6/2 B5/2 G5/2 B5/2 "
         "C6/4 G5/4 C6/8",
         "E4/2 E4/1 E4/1 G4/2 C5/2 E5/2 -/2 C5/2 E5/2 "
         "F5/2 F5/1 F5/1 A5/2 F5/2 D5/2 B4/2 D5/2 F5/2 "
         "G5/2 F5/1 E5/1 D5/2 E5/2 F5/2 D5/2 B4/2 D5/2 "
         "E5/4 B4/4 E5/8",
         "C3/4 G2/4 C3/4 G2/4 G2/4 D3/4 G2/4 D3/4 "
         "C3/4 G2/4 G2/4 D3/4 C3/4 G2/4 C2/8")
# a frog lost
DEATH = ("E5/2 D#5/2 D5/2 C#5/2 C5/4 -/2 G4/2 C5/6 -/2",
         "C5/2 B4/2 Bb4/2 A4/2 Ab4/4 -/2 E4/2 E4/6 -/2",
         "C3/4 B2/4 Bb2/4 A2/2 -/2 G2/2 C2/4 -/2")
# the game over
OVER = ("G5/3 -/1 E5/3 -/1 C5/3 -/1 D5/2 E5/2 C5/2 A4/2 G4/2 E4/2 C4/8 -/8",
        "E5/3 -/1 C5/3 -/1 G4/3 -/1 F4/2 G4/2 E4/2 C4/2 B3/2 C4/2 E3/8 -/8",
        "C3/4 G2/4 E2/4 F2/4 G2/4 C2/4 C2/8 -/8")
SJ = 5

# the tracks: (patterns, loops)
PATTERNS = (PLAY_A + PLAY_B + PLAY_C + PLAY_D + TITLE +
            [START + (SJ,), HOME + (SJ,), LEVEL + (6,), DEATH + (6,), OVER + (7,)])
TRACKS = [('PLAYA', [0], True), ('PLAYB', [1], True), ('PLAYC', [2], True),
          ('PLAYD', [3], True), ('TITLE', [4], True), ('START', [5], False),
          ('HOME', [6], False), ('LEVEL', [7], False), ('DEATH', [8], False), ('OVER', [9], False)]
XNOTES = 0xE0000                 # the notes, as read off the disk
XMUS = 0x10000                   # the samples, as made from them


def pattern_record(p):
    l, h, b, step = p
    nv = notes([voice(l, step), voice(h, step), voice(b, step)], step)
    n = sum(Lx for P, H, Lx, G in nv[0]) // SUB
    for v in nv:
        assert sum(Lx for P, H, Lx, G in v) == n * SUB, 'the voices are not the same length'
    assert n * SUB < 1 << 24 and all(P < 65536 for v in nv for P, H, Lx, G in v)
    out = bytearray(struct.pack('>H', n))
    for v in nv:
        assert len(v) < 256
        out.append(len(v))
        for P, H, Lx, G in v:
            nr = (G + P - 1) // P if P else 0
            out += (struct.pack('>HH', P, H) + Lx.to_bytes(3, 'big') + G.to_bytes(3, 'big')
                    + struct.pack('>H', nr))
    return bytes(out), n


def notes_blob():
    """the music's notes, as the game reads them: the pattern count, the
    track count; the tracks (8 bytes each: pattern numbers, $FF loops, $FE
    stops); each pattern's record's place and length (4 bytes each); the
    records (NANO BROS.'s: samples (2), and each voice's note count and
    notes, 12 bytes each)"""
    recs = [pattern_record(p) for p in PATTERNS]
    head = bytearray([len(PATTERNS), len(TRACKS)])
    for name, pats, loops in TRACKS:
        t = bytes(pats) + (b'\xff' if loops else b'\xfe')
        head += t + bytes(8 - len(t))
    off = len(head) + 4 * len(recs)
    for r, n in recs:
        head += struct.pack('>HH', off, len(r))
        off += len(r)
    blob = bytes(head) + b''.join(r for r, n in recs)
    total = sum(n for r, n in recs)
    assert XMUS + total < 0xE0000, 'the music would run into its notes'
    return blob


def samples_total():
    return sum(pattern_record(p)[1] for p in PATTERNS)


# ---------------------------------------------------------------------------
# the sound effects: steps of (Hz or 0, volume 0-15, kind), a frame each.
# kind: 0 square 50%, 1 square 25%, 2 noise
def sweep(f0, f1, n, vol, kind=0, decay=0):
    return [(f0 * (f1 / f0) ** (k / max(1, n - 1)), max(0, vol - decay * k), kind) for k in range(n)]


def tones(seq, vol, kind=0, decay=0):
    out = []
    for f, n in seq:
        out += [(freq(f), max(0, vol - decay * k), kind) for k in range(n)]
    return out


EFFECTS = {
    # a hop: the arcade's springy blip
    'HOP': sweep(300, 900, 4, 10, 1) + sweep(900, 600, 2, 7, 1),
    # run over: a crunch
    'SQUASH': sweep(1800, 300, 6, 15, 2, 1) + sweep(200, 90, 8, 12, 0, 1),
    # in the water: a plop and a gurgle
    'PLUNK': sweep(1100, 220, 6, 13, 0, 1) + sweep(1400, 400, 10, 9, 2, 1),
    # time running out: a tick each half second
    'TICK': tones([('A6', 3)], 9, 1),
    # a bonus (the fly, the lady frog)
    'BONUS': [x for n in ('C6', 'E6', 'G6', 'C7', 'G6', 'C7') for x in tones([(n, 3)], 11)],
    # an extra frog
    'EXTRA': [x for n in ('G5', 'C6', 'E6', 'G6', 'E6', 'G6', 'C7') for x in tones([(n, 4)], 11)],
    # a coin's worth: the game starting from the title
    'COIN': tones([('B5', 3)], 12) + tones([('E6', 14)], 12, 0, 0.7),
    # a frog that has hopped onto the lady
    'LADY': sweep(600, 1500, 8, 10, 0) + sweep(1500, 600, 8, 10, 0),
}
FX_ORDER = ['HOP', 'SQUASH', 'PLUNK', 'TICK', 'BONUS', 'EXTRA', 'COIN', 'LADY']


def fx_step(f, vol, kind):
    if kind == 2:
        on = off = 1.0
    else:
        per = RATE / f if f else 32.0
        on = per * (0.5 if kind == 0 else 0.25)
        off = per - on
    fix = lambda v: max(0x100, min(0x7FFF, int(round(v * 256))))
    return fix(on), fix(off), int(round(vol)) * 4, 1 if kind == 2 else 0


def effects_asm():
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


def wav(path):
    """every tune and jingle, made here, for listening"""
    import wave
    out = bytearray()
    for p in PATTERNS:
        l, h, b, step = p
        for s in render([voice(l, step), voice(h, step), voice(b, step)], step):
            out += bytes([s, s])
        out += bytes([2]) * 4000
    with wave.open(path, 'wb') as w:
        w.setnchannels(1)
        w.setsampwidth(1)
        w.setframerate(15720)
        w.writeframes(bytes(out))


if __name__ == '__main__':
    b = notes_blob()
    print('%d patterns, notes %d bytes, %d samples (%.1f s, %d KB in the extended memory)' % (
        len(PATTERNS), len(b), samples_total(), samples_total() / RATE, samples_total() // 1024))
