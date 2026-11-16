"""music.py -- NANO BROS.'s tunes and sound effects.

The tunes are this game's own.  Three square-wave voices, as the arcade's
sound chip has: a lead at 50% duty, a harmony at 25%, and a bass.  They are
kept on the disk as notes, and the game makes them into samples, band-
limited (see synth), at the rate it plays its music (7.86 kHz, half the
scan-line rate: each is played twice), into the extended memory while the
WORLD screen is up.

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

# --- level 1-4's tune: the castle, in D minor, close and creeping
S4 = 5
L4A = ("D5/1 C#5/1 D5/1 -/1 F5/1 E5/1 F5/1 -/1 Ab5/1 G5/1 Ab5/1 -/1 F5/2 D5/2 "
       "C#5/1 D5/1 E5/1 F5/1 E5/1 D5/1 C#5/1 -/1 A4/4 -/4")
H4A = "A4/4 -/4 Bb4/4 -/4 A4/4 -/4 G#4/4 -/4"
B4A = ("D2/2 D3/2 D2/2 D3/2 Bb1/2 Bb2/2 Bb1/2 Bb2/2 "
       "A1/2 A2/2 A1/2 A2/2 A1/2 A2/2 C#2/2 E2/2")
L4B = ("G5/1 F#5/1 G5/1 -/1 Bb5/1 A5/1 Bb5/1 -/1 Db6/1 C6/1 Db6/1 -/1 Bb5/2 G5/2 "
       "F5/1 E5/1 D5/1 C#5/1 D5/1 E5/1 F5/1 -/1 D5/4 -/4")
H4B = "D5/4 -/4 Eb5/4 -/4 D5/4 -/4 A4/4 -/4"
B4B = ("G1/2 G2/2 G1/2 G2/2 Eb2/2 Eb3/2 Eb2/2 Eb3/2 "
       "A1/2 A2/2 A1/2 A2/2 D2/2 A2/2 D2/2 A1/2")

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


THEME = {1: 0, 2: 1, 3: 0, 4: 2}      # overworld, underground, castle
XJING = 0xB0000                       # the jingles: the same for every level, made once
BAR = 24                              # the WORLD screen's bar, cells
XTHEME = (0x20000, 0x50000, 0x80000)  # their places in the extended memory


def patterns(lev):
    if lev in (1, 3):                   # the open air: 1-1 and 1-3 share it
        pats = [(L1A, H1A, B1A, S1), (L1B, H1B, B1B, S1)]
        tune = [0, 0, 1, 0]
    elif lev == 2:
        pats = [(L2A, H2A, B2A, S2), (L2B, H2B, B2B, S2)]
        tune = [0, 0, 1, 1]
    else:
        pats = [(L4A, H4A, B4A, S4), (L4B, H4B, B4B, S4)]
        tune = [0, 1, 0, 1]
    pats += [DEATH + (5,), CLEAR + (2,)]
    return pats, tune


def level_music(lev):
    """the level's music, as notes: the pattern count; its theme (which of
    the tunes it is: each has its own place in the extended memory, and is
    made only once); the WORLD screen bar's notes a cell (3 x 2 bytes);
    the three tracks
    (pattern numbers, $FF loops to the start, $FE stops), 8 bytes each; then
    each pattern: its samples (2 bytes), and its three voices, each a note
    count then its notes, 12 bytes each (period 2, high time 2, length 3,
    sounding time 3: 256ths of a sample; then its rises, 2)"""
    pats, tune = patterns(lev)
    out = bytearray([len(pats), THEME[lev]])
    np = len(pats)
    # the WORLD screen's bar: notes a cell, for the tune and the jingles
    # made, the tune alone, or the jingles alone (whichever are not made yet)
    cnt = [sum(len(v.split()) for v in p[:3]) for p in pats]
    nt, nj = sum(cnt[:-2]), sum(cnt[-2:])
    out += struct.pack('>HHH', max(1, (nt + nj) // BAR), max(1, nt // BAR), max(1, nj // BAR))
    tracks = [bytes(tune) + b'\xff', bytes([np - 2]) + b'\xfe', bytes([np - 1]) + b'\xfe']
    for t in tracks:
        out += t + bytes(8 - len(t))
    for l, h, b, step in pats:
        nv = notes([voice(l, step), voice(h, step), voice(b, step)], step)
        n = sum(L for P, H, L, G in nv[0]) // SUB
        assert all(sum(L for P, H, L, G in v) == n * SUB for v in nv)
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
