"""music.py -- TOWER SPY's tunes (written for this game) and its sound
effects, as the sound engine (snd.asm) takes them.

The engine: three voices mixed into the 6-bit DAC by the GIME timer's FIRQ
at SR samples a second: voice 1 the tune, voice 2 the bass (or an effect's
tone, which has it while it lasts), voice 3 noise.  Each voice's pitch is a
16-bit step added to a phase each sample (step = Hz * 65536 / SR).

A tune is two lists of notes, stepped 60 times a second by the field IRQ:
    note (a MIDI number, 0 a rest), length in fields
and $FF at the end to go round again, or $FE to stop.
"""

TIMER = 1020                       # GIME timer reload: 3.579545 MHz / (TIMER + 2)
SR = 3579545.0 / (TIMER + 2)

NAMES = {'C': 0, 'D': 2, 'E': 4, 'F': 5, 'G': 7, 'A': 9, 'B': 11}


def midi(n):
    """'A4', 'C#5', 'Bb3' -> a MIDI note number; 'R' a rest (0)"""
    if n == 'R':
        return 0
    v = NAMES[n[0]]
    i = 1
    if n[i] == '#':
        v += 1
        i += 1
    elif n[i] == 'b':
        v -= 1
        i += 1
    return 12 * (int(n[i:]) + 1) + v


def step(hz):
    return max(1, min(65535, int(round(hz * 65536 / SR))))


def note_table():
    """the step for each MIDI note 0-127 (0 for 0)"""
    return [0] + [step(440.0 * 2 ** ((m - 69) / 12.0)) for m in range(1, 128)]


def track(text, unit):
    """'A4/2 C5 E5 R/4' -> bytes: each note a unit long, /n n units"""
    out = []
    for tok in text.split():
        if '/' in tok:
            n, k = tok.split('/')
            k = float(k)
        else:
            n, k = tok, 1
        ln = int(round(unit * k))
        while ln > 250:
            out += [midi(n), 250]
            ln -= 250
        out += [midi(n), ln]
    return out


# --- the tunes ---------------------------------------------------------------
# The title: a spy theme in A minor, round and round.
TITLE_MEL = """
A4/2 C5 E5 D5/2 C5 B4   B4/2 D5 G5 F5/2 E5 D5
C5/2 F5 A5 G5 F5 E5 D5  E5/4 G#4/2 B4/2
A4/2 C5 E5 A5/2 G5 E5   F5/2 E5 D5 G5/2 F5 D5
E5 F5 E5 D5 C5 B4 C5 D5 A4/4 R/4
E5/2 R E5 F5/2 E5 D5    C5/2 R C5 D5/2 C5 B4
A4/2 C5 E5 G5/2 F5 E5   D5/6 R/2
"""
TITLE_BASS = """
A2 E3 A2 E3 A2 E3 A2 E3  G2 D3 G2 D3 G2 D3 G2 D3
F2 C3 F2 C3 F2 C3 F2 C3  E2 B2 E2 B2 E2 G#2 E2 B2
A2 E3 A2 E3 A2 E3 A2 E3  D2 A2 D2 A2 G2 D3 G2 D3
C3 G3 C3 G3 E2 B2 E2 B2  A2 E3 A2 E3 A2 E3 A2 E3
A2 E3 A2 E3 A2 E3 A2 E3  F2 C3 F2 C3 F2 C3 F2 C3
D2 A2 D2 A2 G2 D3 G2 D3  E2 B2 E2 B2 E2 G#2 E2 B2
"""

# In the building: a quiet walking bass and a few stabs over it.
GAME_MEL = """
R/8 E5/1 R/1 E5/1 R/5   R/8 D5/1 R/1 D5/1 R/5
R/8 C5/1 R/1 C5/1 R/1 D5/1 R/1 E5/2   R/8 B4/1 R/1 B4/1 R/1 G#4/4
R/8 A5/1 R/1 A5/1 R/1 G5/1 R/3   R/8 F5/1 R/1 F5/1 R/1 E5/1 R/3
R/8 D5/1 R/1 E5/1 R/1 F5/1 R/1 E5/2
"""
GAME_BASS = """
A2 R A2 A3 R A2 G2 R    A2 R A2 A3 R A2 C3 B2
G2 R G2 G3 R G2 F2 R    G2 R G2 G3 R G2 B2 D3
F2 R F2 F3 R F2 E2 R    F2 R F2 F3 R F2 A2 C3
E2 R E2 E3 R E2 D2 R    E2 R E2 G#2 R B2 D3 E3
A2 R A2 A3 R A2 G2 R    A2 R A2 A3 R A2 C3 E3
D2 R D2 D3 R D2 C3 R    D2 R D2 D3 R F2 A2 D3
F2 R F2 F3 R F2 G2 R    E2 R E2 E3 R G#2 B2 E3
"""

START_MEL = "E5 A5 C6 E6/2 R C6 E6/4 R/2"
START_BASS = "A2 E3 A3 C4/2 R A3 A2/4 R/2"

CLEAR_MEL = "C5 E5 G5 C6/2 G5 C6/2 R D6 E6 D6 C6/4 R/2"
CLEAR_BASS = "C3 G3 C4 E3/2 G3 C3/2 R G2 G3 B2 C3/4 R/2"

OVER_MEL = "E5/2 D5/2 C5/2 B4/2 A4/2 G#4/2 A4/6 R/2"
OVER_BASS = "A3/2 G3/2 F3/2 E3/2 D3/2 E3/2 A2/6 R/2"

TUNES = [
    # name, melody, bass, unit (fields an eighth lasts), loops
    ('t_title', TITLE_MEL, TITLE_BASS, 11, True),
    ('t_game', GAME_MEL, GAME_BASS, 9, True),
    ('t_start', START_MEL, START_BASS, 6, False),
    ('t_clear', CLEAR_MEL, CLEAR_BASS, 6, False),
    ('t_over', OVER_MEL, OVER_BASS, 10, False),
]


def check_lengths():
    for name, mel, bass, unit, loop in TUNES:
        a = sum(track(mel, unit)[1::2])
        b = sum(track(bass, unit)[1::2])
        assert a == b, '%s: the tune is %d fields and the bass %d' % (name, a, b)


# --- the effects -------------------------------------------------------------
# A tone: start Hz, Hz added each field, volume (0-84), volume taken off
# each field, fields, then the next tone (an arpeggio) or None.
# A noise: how often the noise changes (Hz), Hz added each field, volume,
# volume off each field, fields.
TONES = {
    'x_shot':   (1400, -150, 44, 6, 7, None),
    'x_jump':   (260, 28, 36, 2, 12, None),
    'x_kill':   (900, -40, 64, 3, 20, None),
    'x_die':    (700, -10, 72, 1, 60, None),
    'x_doc1':   (1047, 0, 60, 6, 4, 'x_doc2'),
    'x_doc2':   (1319, 0, 60, 6, 4, 'x_doc3'),
    'x_doc3':   (1568, 0, 60, 6, 4, 'x_doc4'),
    'x_doc4':   (2093, 0, 64, 3, 12, None),
    'x_hum':    (62, 0, 28, 0, 3, None),
    'x_door':   (180, -6, 30, 2, 8, None),
    'x_engine': (70, 1, 56, 0, 90, None),
    'x_fall':   (1800, -45, 30, 0, 30, None),
    'x_life':   (784, 0, 56, 4, 5, 'x_life2'),
    'x_life2':  (1175, 0, 56, 4, 5, 'x_life3'),
    'x_life3':  (1568, 0, 56, 3, 10, None),
    'x_locked': (220, 0, 48, 2, 10, 'x_locked2'),
    'x_locked2': (165, 0, 48, 2, 14, None),
}
NOISES = {
    'n_shot':  (3400, -200, 84, 12, 7),
    'n_eshot': (1800, -100, 72, 10, 7),
    'n_step':  (2600, 0, 16, 8, 2),
    'n_glass': (3500, -60, 84, 3, 26),
    'n_crash': (900, -20, 84, 3, 28),
    'n_die':   (1200, -15, 60, 2, 30),
    'n_kick':  (1500, -100, 72, 10, 6),
}


def tone_bytes(name, d):
    hz, dhz, vol, dv, n, nxt = d
    return step(hz), int(round(dhz * 65536 / SR)), vol, dv, n, nxt


def asm():
    """music.asm: the note table, the tunes, the effects"""
    check_lengths()
    out = ['; music.asm -- made by build.py from music.py', '',
           'SNDTMR  equ     %d' % TIMER, '', 'notetab']
    t = note_table()
    for i in range(0, 128, 8):
        out.append('        fdb     ' + ','.join('$%04X' % v for v in t[i:i + 8]))
    for name, mel, bass, unit, loop in TUNES:
        out.append('%s       fdb     %s_m,%s_b' % (name, name, name))
        for suf, txt in (('_m', mel), ('_b', bass)):
            b = track(txt, unit) + [0xFF if loop else 0xFE]
            out.append(name + suf)
            for i in range(0, len(b), 16):
                out.append('        fcb     ' + ','.join(str(v) for v in b[i:i + 16]))
    out.append('')
    out.append('; tones: step, step added a field (signed), volume, volume off, fields, next')
    for name, d in TONES.items():
        s, ds, vol, dv, n, nxt = tone_bytes(name, d)
        out.append('%-9s fdb     %d,%d' % (name, s, ds))
        out.append('          fcb     %d,%d,%d' % (vol, dv, n))
        out.append('          fdb     %s' % (nxt or 0))
    out.append('; noises: step, step added a field, volume, volume off, fields')
    for name, (hz, dhz, vol, dv, n) in NOISES.items():
        out.append('%-9s fdb     %d,%d' % (name, step(hz), int(round(dhz * 65536 / SR))))
        out.append('          fcb     %d,%d,%d' % (vol, dv, n))
    return '\n'.join(out) + '\n'
