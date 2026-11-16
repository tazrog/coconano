"""music.py -- THE SUNCROWN's tunes and sound effects.

The tunes are this game's own.  Three square-wave voices, as the arcade's
sound chip has: a lead at 50% duty, a harmony at 25%, and a bass.  They are
kept on the disk as notes, and the game makes them into samples, band-
limited (see synth), at the rate it plays its music (7.86 kHz, half the
scan-line rate: each is played twice), into the extended memory while the
loading screen is up.

A tune is patterns played in an order; only the distinct patterns are kept.
The tracks: the land's march, the dungeons' creeping tune, the title's,
and the jingles (a thing found, a shard won, a secret, the game lost).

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
            out.append(4 * max(0, min(63, v)))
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


# --- the land: a march in D, 150 beats a minute (a step is a 16th: 6 frames)
SO = 6
LOA = ("D5/4 A4/2 D5/2 F#5/2 E5/2 D5/2 E5/2 F#5/6 G5/2 A5/4 F#5/4 "
       "G5/4 F#5/2 E5/2 D5/2 E5/2 F#5/2 G5/2 A5/6 F#5/2 E5/8")
HOA = ("F#4/4 A4/4 F#4/4 A4/4 A4/4 D5/4 B4/4 D5/4 "
       "B4/4 D5/4 C#5/4 E5/4 C#5/4 E5/4 C#5/4 A4/4")
BOA = ("D3/2 A3/2 D3/2 A3/2 D3/2 A3/2 D3/2 A3/2 D3/2 A3/2 D3/2 A3/2 G2/2 D3/2 G2/2 D3/2 "
       "G2/2 D3/2 G2/2 D3/2 A2/2 E3/2 A2/2 E3/2 A2/2 E3/2 A2/2 E3/2 A2/2 C#3/2 E3/2 A2/2")
LOB = ("B5/4 A5/2 F#5/2 D5/4 F#5/4 G5/6 F#5/2 E5/4 D5/4 "
       "E5/4 F#5/2 G5/2 A5/4 B5/2 C#6/2 D6/8 -/4 A4/4")
HOB = ("D5/4 F#5/4 D5/4 B4/4 B4/4 D5/4 G4/4 B4/4 "
       "C#5/4 E5/4 C#5/4 E5/4 F#5/8 -/4 E4/4")
BOB = ("B2/2 F#3/2 B2/2 F#3/2 B2/2 F#3/2 B2/2 F#3/2 G2/2 D3/2 G2/2 D3/2 G2/2 D3/2 G2/2 D3/2 "
       "A2/2 E3/2 A2/2 E3/2 A2/2 E3/2 A2/2 E3/2 D3/2 A3/2 D3/2 A3/2 D3/4 A2/4")

# --- the dungeons: creeping, in E minor
SD = 7
LDA = ("E5/2 -/2 G5/2 -/2 F#5/2 -/2 D#5/2 -/2 E5/2 -/2 B4/2 -/2 C5/2 -/2 B4/4 "
       "A4/2 -/2 C5/2 -/2 B4/2 -/2 G#4/2 -/2 A4/8 -/8")
HDA = "E4/8 -/8 E4/8 -/8 C4/8 -/8 B3/8 -/8"
BDA = ("E2/2 -/2 E2/2 -/2 E2/2 -/2 E2/2 -/2 E2/2 -/2 E2/2 -/2 E2/2 -/2 E2/2 -/2 "
       "A2/2 -/2 A2/2 -/2 A2/2 -/2 A2/2 -/2 B2/2 -/2 B2/2 -/2 E2/8")
LDB = ("C5/2 -/2 E5/2 -/2 D#5/2 -/2 B4/2 -/2 C5/2 -/2 A4/2 -/2 G#4/2 -/2 A4/4 "
       "F#4/2 -/2 A4/2 -/2 G#4/2 -/2 E4/2 -/2 E4/8 -/8")
HDB = "A3/8 -/8 A3/8 -/8 D#4/8 -/8 B3/8 -/8"
BDB = ("A2/2 -/2 A2/2 -/2 A2/2 -/2 A2/2 -/2 A2/2 -/2 A2/2 -/2 A2/2 -/2 A2/2 -/2 "
       "B2/2 -/2 B2/2 -/2 B2/2 -/2 B2/2 -/2 E2/2 -/2 E2/2 -/2 E2/8")

# --- the title: slow and stately
ST = 7
LTA = "D5/8 A4/8 D5/4 E5/4 F#5/8 G5/8 F#5/4 E5/4 D5/16"
HTA = "F#4/16 A4/16 B4/16 A4/16"
BTA = "D3/16 D3/16 G2/16 D3/16"
LTB = "B4/8 C#5/8 D5/4 E5/4 F#5/8 E5/8 C#5/8 A4/16"
HTB = "G4/16 A4/16 G4/16 E4/16"
BTB = "G2/16 A2/16 G2/16 A2/16"

# --- the jingles
SJ = 5
JITEM = ("A4/2 C#5/2 E5/2 A5/6 -/2 A5/2 B5/2 C#6/8",
         "E4/2 A4/2 C#5/2 E5/6 -/2 E5/2 G#5/2 A5/8",
         "A2/2 A2/2 A2/2 A2/6 -/2 E3/2 E3/2 A2/8")
JSHARD = ("D5/2 F#5/2 A5/2 D6/4 -/2 C#6/2 D6/2 E6/2 F#6/12 -/2 D6/2 E6/2 F#6/2 A6/16",
          "A4/2 D5/2 F#5/2 A5/4 -/2 A5/2 A5/2 C#6/2 D6/12 -/2 B5/2 C#6/2 D6/2 F#6/16",
          "D3/2 D3/2 D3/2 D3/4 -/2 A2/2 A2/2 A2/2 D3/12 -/2 G2/2 A2/2 B2/2 D3/16")
JSECRET = ("G4/2 A4/2 B4/2 D5/2 G5/2 B5/2 D6/6",
           "-/2 D4/2 G4/2 B4/2 D5/2 G5/2 B5/6",
           "G2/4 -/2 D3/4 -/2 G3/6")
JOVER = ("A4/4 G4/4 F4/4 E4/4 D4/12 -/4",
         "F4/4 E4/4 D4/4 C#4/4 A3/12 -/4",
         "D3/4 C3/4 Bb2/4 A2/4 D2/12 -/4")

# the patterns, in their numbers; and the tracks (pattern numbers, $FF:
# round again, $FE: stop)
PATTERNS = [(LOA, HOA, BOA, SO), (LOB, HOB, BOB, SO), (LDA, HDA, BDA, SD), (LDB, HDB, BDB, SD),
            (LTA, HTA, BTA, ST), (LTB, HTB, BTB, ST),
            JITEM + (SJ,), JSHARD + (SJ,), JSECRET + (SJ,), JOVER + (SJ,)]
TRACKS = [('land', [0, 0, 1, 0, 0xFF]), ('dungeon', [2, 2, 3, 3, 0xFF]), ('title', [4, 5, 0xFF]),
          ('item', [6, 0xFE]), ('shard', [7, 0xFE]), ('secret', [8, 0xFE]), ('over', [9, 0xFE])]
NTRACK = 8


def music_data():
    """the music, as notes: the pattern count; each track (8 bytes); then
    each pattern: its samples (2 bytes), and its three voices, each a note
    count then its notes, 12 bytes each (period 2, high time 2, length 3,
    sounding time 3: 256ths of a sample; then its rises, 2)"""
    out = bytearray([len(PATTERNS)])
    for name, t in TRACKS:
        out += bytes(t) + bytes(8 - len(t))
    out += bytes(8 * (NTRACK - len(TRACKS)))
    for l, h, b, step in PATTERNS:
        nv = notes([voice(l, step), voice(h, step), voice(b, step)], step)
        n = sum(L for P, H, L, G in nv[0]) // SUB
        assert all(sum(L for P, H, L, G in v) == n * SUB for v in nv), (l[:20],
               [sum(L for P, H, L, G in v) // SUB for v in nv])
        assert n * SUB < 1 << 24 and all(P < 65536 for v in nv for P, H, L, G in v)
        out += struct.pack('>H', n)
        for v in nv:
            assert len(v) < 256
            out.append(len(v))
            for P, H, L, G in v:
                nr = (G + P - 1) // P if P else 0
                out += (struct.pack('>HH', P, H) + L.to_bytes(3, 'big') + G.to_bytes(3, 'big')
                        + struct.pack('>H', nr))
    return bytes(out)


def pattern_samples():
    return [sum(L for P, H, L, G in notes([voice(l, s), voice(h, s), voice(b, s)], s)[0]) // SUB
            for l, h, b, s in PATTERNS]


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
    'SWORD': sweep(3000, 800, 6, 12, 2, 2),
    'BEAM': sweep(1800, 500, 12, 11, 1, 0.5),
    'HIT': sweep(900, 300, 5, 13, 0, 2),
    'KILL': sweep(2400, 200, 12, 14, 2, 1),
    'HURT': sweep(500, 120, 10, 14, 0, 1),
    'RUPEE': tones([('E6', 3), ('B6', 8)], 11, 0, 0.5),
    'HEART': tones([('C6', 3), ('G6', 5)], 11),
    'BOMBSET': sweep(400, 300, 3, 10, 1, 2),
    'BOMB': sweep(1600, 60, 30, 15, 2, 0.4),
    'ARROW': sweep(2600, 1200, 8, 10, 1, 1),
    'RANG': [x for k in range(6) for x in sweep(700, 1300, 4, 9, 1)],
    'DOOR': sweep(160, 90, 8, 14, 0, 1),
    'KEY': tones([('A6', 3), ('E7', 6)], 11),
    'STAIRS': [x for n in ('G5', 'E5', 'C5', 'G4', 'E4', 'C4') for x in tones([(n, 4)], 11)],
    'LOWHP': tones([('A6', 6)], 9, 1) + [(0, 0, 0)] * 6 + tones([('A6', 6)], 9, 1),
    'SHIELD': tones([('C7', 3)], 12, 1),
    'TEXT': tones([('C6', 1)], 8, 1),
    'FAIRY': [x for n in ('C6', 'E6', 'G6', 'C7', 'E7', 'G7', 'C7', 'E7') for x in tones([(n, 3)], 10)],
}
FX_ORDER = list(EFFECTS)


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
