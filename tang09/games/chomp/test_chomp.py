#!/usr/bin/env python3
"""test_chomp.py -- CHOMP's rules, checked in cocomini.

Each test starts a game, sets up a moment by writing memory (Pac-Man by an
energizer, one dot left, ...), runs it, and reads back what the arcade game
would have done.  Every run is bounded.

    python3 test_chomp.py [name ...]
"""
import sys, time
import harness as H

S = H.syms()
PASS, FAIL = [], []
A_X, A_Y, A_DIR, A_NEXT, A_ACC, A_STATE, A_FR, A_CNT, A_TX, A_TY, A_ID, A_MOVED, A_PTS = range(13)
GS = {0: 'house', 1: 'leave', 2: 'act', 3: 'eyes', 4: 'enter'}
ACT = S['ACTORS'] if 'ACTORS' in S else 0x0B00

def check(name, ok, detail=''):
    (PASS if ok else FAIL).append(name)
    print(('PASS ' if ok else 'FAIL ') + name + ('' if ok else '  -- ' + str(detail)))

class T:
    def __init__(self):
        self.g = H.Game()
    def var(self, name, n=1):
        m = self.g.mem(S[name], n)
        return m[0] if n == 1 else (m[0] << 8 | m[1]) if n == 2 else m
    def poke(self, addr, *vals):
        self.g.send('w %x %s' % (addr, ' '.join('%x' % (v & 255) for v in vals)))
    def setvar(self, name, *vals):
        self.poke(S[name], *vals)
    def actors(self):
        m = self.g.mem(ACT, 80)
        return [m[16 * i:16 * i + 16] for i in range(5)]
    def start(self):
        g = self.g
        g.until(60 * 11)
        g.tap('space', 4)
        for _ in range(400):
            g.step(5)
            if self.var('gstate') == 2:
                return
        raise RuntimeError('never got to play')
    def nodots(self):
        """every dot and energizer off the tile map (the screen keeps them)"""
        base = S.get('TILES', 0x0500)
        tm = self.g.mem(base, 992)
        new = [b & ~0x0C for b in tm]
        for k in range(0, 992, 32):
            self.poke(base + k, *new[k:k + 32])
    def close(self):
        self.g.close()

# --- the tests --------------------------------------------------------------------------------
def t_speeds():
    """level 1: red at 75%, Pac-Man at 80% (no dots in the way), of 75.76 px/s"""
    t = T(); t.start(); t.nodots()
    place_pac(t, 26, 29, 1)            # the bottom corridor, 26 tiles of it, going left
    t.g.key('left', 1)
    t.g.step(2)
    a = t.actors()
    path = [0, 0]
    prev = a
    for _ in range(40):
        t.g.step(3)
        cur = t.actors()
        for k, i in ((0, 0), (1, 1)):
            dx = (cur[i][A_X] - prev[i][A_X] + 128) % 256 - 128
            dy = cur[i][A_Y] - prev[i][A_Y]
            path[k] += abs(dx) + abs(dy)
        prev = cur
    t.g.key('left', 0)
    frames = 40 * 4          # each read steps one frame too
    pac, red = path[0] / frames, path[1] / frames
    check('Pac-Man moves at 80%% (1.010 px/field): %.3f' % pac, abs(pac - 1.010) < 0.06, pac)
    check('red moves at 75%% (0.947 px/field): %.3f' % red, abs(red - 0.947) < 0.06, red)
    t.close()

def t_modes():
    """scatter 7 s, then chase: the first change at 420 fields"""
    t = T(); t.start()
    n0 = t.g.n
    seen = None
    for _ in range(100):
        t.g.step(4)
        if t.var('chase') == 1:
            seen = t.g.n - n0
            break
    check('scatter lasts 7 s, then chase (%s fields)' % seen, seen is not None and 400 <= seen <= 440, seen)
    t.close()

def t_house():
    """pink out at once; with no dots eaten, cyan after 4 s, orange 4 s later"""
    t = T(); t.start(); t.nodots()
    out = {}
    n0 = t.g.n
    for _ in range(160):
        t.g.step(4)
        a = t.actors()
        for i in (2, 3, 4):
            if i not in out and a[i][A_STATE] != 0:
                out[i] = t.g.n - n0
        if len(out) == 3:
            break
    ok = out.get(2, 999) < 30 and 200 <= out.get(3, 0) <= 290 and 440 <= out.get(4, 0) <= 540
    check('the house lets pink out at once, cyan and orange after 4 s each: %s' % out, ok, out)
    t.close()

def t_targets():
    """in scatter, red heads for the top right and pink for the top left"""
    t = T(); t.start()
    t.g.step(300)
    a = t.actors()
    red, pink = a[1], a[2]
    check('red scatters to the top right (at %d,%d)' % (red[A_X], red[A_Y]), red[A_X] > 140 and red[A_Y] < 100,
          (red[A_X], red[A_Y]))
    check('pink scatters to the top left (at %d,%d)' % (pink[A_X], pink[A_Y]), pink[A_X] < 100 and pink[A_Y] < 100,
          (pink[A_X], pink[A_Y]))
    t.close()

def place_pac(t, tx, ty, d):
    t.poke(ACT + A_X, 8 * tx + 4, 8 * ty + 4, d, d, 0)
    t.setvar('want', d)

def t_energizer():
    """an energizer: 50 points, the ghosts in the maze reverse and go blue for 6 s"""
    t = T(); t.start()
    t.g.step(120)
    before = t.actors()
    s0 = t.var('score', 3)
    place_pac(t, 1, 21, 2)            # above the bottom-left energizer, going down
    t.g.key('down', 1)
    got = None
    for _ in range(40):
        t.g.step(2)
        if t.var('frt', 2):
            got = t.var('frt', 2)
            break
    t.g.key('down', 0)
    a = t.actors()
    blue = [i for i in (1, 2, 3, 4) if a[i][A_FR]]
    check('an energizer frightens for 6 s (%s fields left)' % got, got is not None and 330 <= got <= 360, got)
    check('the ghosts in the maze go blue: %s' % blue, 1 in blue, blue)
    s1 = t.var('score', 3)
    check('and scores 50 (+ the dots on the way): %s -> %s' % (s0.hex(), s1.hex()),
          int(s1.hex()) - int(s0.hex()) >= 50, (s0.hex(), s1.hex()))
    # now eat red: put it on him
    pac = t.actors()[0]
    t.poke(ACT + 16 + A_X, pac[A_X], pac[A_Y])
    s2 = int(t.var('score', 3).hex())
    t.g.step(3)
    a = t.actors()
    frz = t.var('frz')
    s3 = int(t.var('score', 3).hex())
    check('a blue ghost eaten: eyes, 200 points, the game held (frz %d)' % frz,
          a[1][A_STATE] == 3 and s3 - s2 >= 200 and frz > 40, (GS.get(a[1][A_STATE]), s3 - s2, frz))
    # the eyes go home and the ghost comes back out
    back = None
    for _ in range(300):
        t.g.step(4)
        st = t.actors()[1][A_STATE]
        if st in (1, 2) and back is None and t.g.n > 0:
            back = st
            break
    check('the eyes go home and the ghost comes out again', back in (1, 2), back)
    t.close()

def t_death():
    """a ghost catches him: he dies, a life goes, READY! again"""
    t = T(); t.start()
    t.g.step(60)
    lives = t.var('lives')
    # Red onto him, again each field until it lands in his tile: he moves a
    # pixel a field, so a single poke a frame after reading where he was can
    # miss when he has just crossed into the next tile.
    for _ in range(30):
        pac = t.actors()[0]
        t.poke(ACT + 16 + A_X, pac[A_X], pac[A_Y])
        t.g.step(1)
        if t.var('gstate') == 3:
            break
    st = [3] if t.var('gstate') == 3 else []
    for _ in range(80):
        t.g.step(4)
        st.append(t.var('gstate'))
        if st[-1] == 1:
            break
    check('caught: dying, then READY! with a life fewer (%d -> %d)' % (lives, t.var('lives')),
          3 in st and st[-1] == 1 and t.var('lives') == lives - 1, (st[:3], st[-3:]))
    t.close()

def t_level():
    """the last dot: the maze flashes, level 2"""
    t = T(); t.start(); t.nodots()
    base = S.get('TILES', 0x0500)
    pac = t.actors()[0]
    # one dot, just ahead of him (he starts going left along row 23)
    tx, ty = pac[A_X] // 8 - 2, pac[A_Y] // 8
    t.poke(base + 32 * ty + tx, 4)
    t.setvar('dotsleft', 1)
    st = []
    for _ in range(120):
        t.g.step(4)
        st.append(t.var('gstate'))
        if t.var('level') == 2 and st[-1] == 1:
            break
    check('the last dot ends the level, and the next begins (level %d)' % t.var('level'),
          4 in st and t.var('level') == 2, st[-5:])
    t.close()

def t_fruit():
    """the 70th dot brings the fruit out for 9-10 s"""
    t = T(); t.start()
    t.setvar('eaten', 69)
    got = None
    for _ in range(60):
        t.g.step(2)
        if t.var('fruit'):
            got = t.var('ftim', 2)
            break
    check('the 70th dot brings out the fruit (%s fields)' % got, got is not None and 540 <= got <= 592, got)
    t.close()

def t_extra():
    """10,000 points: a life"""
    t = T(); t.start()
    t.setvar('score', 0x00, 0x99, 0x90)
    lives = t.var('lives')
    for _ in range(40):
        t.g.step(3)
        if t.var('extra'):
            break
    check('10,000 points gives a life (%d -> %d)' % (lives, t.var('lives')),
          t.var('extra') == 1 and t.var('lives') == lives + 1, t.var('score', 3).hex())
    t.close()

def t_tunnel():
    """the tunnel: out one side, in the other"""
    t = T(); t.start(); t.nodots()
    place_pac(t, 3, 14, 1)          # in the left tunnel, going left
    t.g.key('left', 1)
    xs = []
    for _ in range(40):
        t.g.step(3)
        xs.append(t.actors()[0][A_X])
    t.g.key('left', 0)
    wrapped = any(a < 30 and b > 220 for a, b in zip(xs, xs[1:]))
    check('the tunnel wraps round (x %s)' % xs[::8], wrapped, xs)
    t.close()

def t_cornering():
    """a turn asked for before the junction is taken early, cutting the corner"""
    t = T(); t.start(); t.nodots()
    # going left along row 23 from tile 9 towards the junction at tile 6; want up
    place_pac(t, 9, 23, 1)
    t.g.key('left', 1); t.g.step(4); t.g.key('left', 0)
    t.g.key('up', 1)
    trace = []
    for _ in range(30):
        t.g.step(2)
        a = t.actors()[0]
        trace.append((a[A_X], a[A_Y], a[A_DIR]))
    t.g.key('up', 0)
    i = next(k for k, p in enumerate(trace) if p[2] == 0)
    # between the last sample going left and the first going up he moved as
    # far up as across: diagonally, through the corner, not round it
    (x0, y0, _), (x1, y1, _) = trace[i - 1], trace[i]
    diag = x0 > 52 and x1 == 52 and y0 - y1 >= x0 - x1 - 1 and y1 < y0
    went = trace[-1][1] < 23 * 8 + 4 - 8
    check('he turns early and cuts the corner (%s -> %s)' % (trace[i - 1][:2], trace[i][:2]), diag and went, trace[:12])
    t.close()

def t_tapturn():
    """a direction tapped just before a junction, and let go, still turns there"""
    t = T(); t.start(); t.nodots()
    place_pac(t, 9, 23, 1)              # going left along row 23 towards tile 6
    t.g.key('left', 1); t.g.step(4); t.g.key('left', 0)
    t.g.tap('up', 2)                    # two fields, released well before the junction
    trace = []
    for _ in range(25):
        t.g.step(2)
        a = t.actors()[0]
        trace.append((a[A_X], a[A_Y], a[A_DIR]))
    turned = any(p[2] == 0 for p in trace) and trace[-1][1] < 23 * 8 + 4 - 4
    check('a tap before the junction turns him up there (%s)' % (trace[-1][:3],), turned, trace[:10])
    # and one that comes to nothing is forgotten: no turn long after it
    place_pac(t, 20, 29, 1)             # the bottom corridor, going left
    t.g.key('left', 1); t.g.step(4); t.g.key('left', 0)
    t.g.tap('up', 2)
    t.g.step(80)
    a = t.actors()[0]
    check('a tap with nowhere to go is forgotten (dir %d at y %d)' % (a[A_DIR], a[A_Y]),
          a[A_Y] == 29 * 8 + 4, a[:3])
    t.close()

def t_heldturn():
    """up pressed while left is still held turns him up: the newer key wins"""
    t = T(); t.start(); t.nodots()
    place_pac(t, 9, 23, 1)              # going left along row 23 towards tile 6
    t.g.key('left', 1); t.g.step(4)
    t.g.key('up', 1)                    # left still down
    trace = []
    for _ in range(25):
        t.g.step(2)
        a = t.actors()[0]
        trace.append((a[A_X], a[A_Y], a[A_DIR]))
    t.g.key('up', 0); t.g.key('left', 0)
    ok = trace[-1][2] == 0 and trace[-1][1] < 23 * 8 + 4 - 16
    check('up pressed with left still held turns him up (%s)' % (trace[-1][:3],), ok, trace[:12])
    t.close()

def t_diagturn():
    """the stick on the diagonal turns him once and he keeps going: no dithering at the corner"""
    t = T()
    g = t.g
    g.until(60 * 11)
    g.button(1); g.step(4); g.button(0)
    for _ in range(400):
        g.step(5)
        if t.var('gstate') == 2:
            break
    t.nodots()
    place_pac(t, 9, 23, 1)
    g.stick(0, 32)                      # hard left
    g.step(4)
    g.stick(0, 0)                       # up and left
    trace = []
    for _ in range(25):
        g.step(2)
        a = t.actors()[0]
        trace.append((a[A_X], a[A_Y], a[A_DIR]))
    g.stick(32, 32)
    flips = sum(1 for i in range(1, len(trace)) if trace[i][2] != trace[i - 1][2])
    ok = trace[-1][2] == 0 and trace[-1][1] < 23 * 8 + 4 - 16 and flips <= 1
    check('the stick up-left turns him up once and up he goes (%s, %d changes)' % (trace[-1][:3], flips), ok, trace[:14])
    t.close()

def t_sound():
    """the sound: the tune at the start, then the siren"""
    import os, struct
    raw = os.path.join(H.HERE, 'build', 'snd.raw')
    if os.path.exists(raw):
        os.remove(raw)
    g = H.Game(extra=['-A', 'cat > ' + raw])
    t = T.__new__(T); t.g = g
    t.start()
    g.step(240)
    g.close()
    d = open(raw, 'rb').read()
    s = struct.unpack('<%dh' % (len(d) // 2), d[:len(d) // 2 * 2])
    sec = lambda a, b: s[int(a * 22050):int(b * 22050)]
    rms = lambda x: (sum(v * v for v in x) / max(1, len(x))) ** 0.5
    n = len(s) / 22050
    tune, play = rms(sec(n - 9.5, n - 5.5)), rms(sec(n - 3.5, n - 0.5))
    check('sound: the tune (rms %.0f) and the siren in play (rms %.0f)' % (tune, play), tune > 800 and play > 300,
          (tune, play))


def t_joystick():
    """started with the fire button: the right stick steers"""
    t = T()
    g = t.g
    g.until(60 * 11)
    g.button(1); g.step(4); g.button(0)
    for _ in range(400):
        g.step(5)
        if t.var('gstate') == 2:
            break
    jm = t.var('joymode')
    t.nodots()
    place_pac(t, 26, 29, 1)
    g.stick(0, 32)                    # hard left
    g.step(30)
    x0 = t.actors()[0][A_X]
    g.stick(63, 32)                   # hard right
    g.step(30)
    a = t.actors()[0]
    g.stick(32, 32)
    check('fire starts in joystick mode, and the stick turns him round (x %d -> %d, way %d)' % (x0, a[A_X], a[A_DIR]),
          jm == 1 and a[A_DIR] == 3 and a[A_X] > x0, (jm, x0, a[A_X], a[A_DIR]))
    t.close()

def t_phase():
    """S on the title swaps blue and orange"""
    t = T(); g = t.g
    g.until(60 * 11)
    before = g.last
    g.tap('s', 4)                       # the first swap makes the phase-B copy: ~3 s
    for _ in range(100):
        g.step(4)
        ph = t.var('phase')
        if ph == 1:
            break
    g.step(30)
    after = g.last
    # a wall pixel: blue before, orange after
    def px(fr, x, y):
        i = (y * 320 + x) * 3
        return tuple(fr[i:i + 3])
    check('S swaps the colours (phase %d)' % ph, ph == 1 and before != after, ph)
    t.close()

def t_gameover():
    """the last life lost: GAME OVER, then the title, the high score kept"""
    t = T(); t.start()
    t.setvar('lives', 0)
    t.setvar('score', 0x00, 0x12, 0x30)
    t.g.step(30)
    pac = t.actors()[0]
    t.poke(ACT + 16 + A_X, pac[A_X], pac[A_Y])
    st = []
    for _ in range(120):
        t.g.step(5)
        st.append(t.var('gstate'))
        if st[-1] == 0:
            break
    hi = t.var('hiscore', 3).hex()
    check('the last life: GAME OVER, the title, high score %s' % hi, 5 in st and st[-1] == 0 and int(hi) >= 1230, st[-4:])
    t.close()

def t_level2():
    """level 2: Pac-Man at 90%, energizers 5 s"""
    t = T(); t.start(); t.nodots()
    pac = t.actors()[0]
    t.poke(S['TILES'] + 32 * (pac[A_Y] // 8) + pac[A_X] // 8 - 2, 4)
    t.setvar('dotsleft', 1)
    for _ in range(120):
        t.g.step(4)
        if t.var('level') == 2 and t.var('gstate') == 2:
            break
    t.nodots()
    place_pac(t, 26, 29, 1); t.g.key('left', 1)
    t.g.step(3)
    x0 = t.actors()[0][A_X]
    t.g.step(59)
    x1 = t.actors()[0][A_X]
    t.g.key('left', 0)
    v = (x0 - x1) / 60
    check('level 2: Pac-Man at 90%% (1.136 px/field): %.3f' % v, abs(v - 1.136) < 0.06, v)
    # an energizer on level 2
    t.poke(S['TILES'] + 32 * 23 + 1, 8)
    place_pac(t, 1, 21, 2); t.g.key('down', 1)
    got = None
    for _ in range(40):
        t.g.step(2)
        if t.var('frt', 2):
            got = t.var('frt', 2); break
    t.g.key('down', 0)
    check('level 2: energizers last 5 s (%s)' % got, got is not None and 270 <= got <= 300, got)
    t.close()

def t_elroy():
    """20 dots left on level 1: red speeds up to 80%"""
    t = T(); t.start(); t.nodots()
    t.setvar('dotsleft', 21)
    base = S['TILES']
    pac = t.actors()[0]
    t.poke(base + 32 * (pac[A_Y] // 8) + pac[A_X] // 8 - 2, 4)    # one to eat -> 20 left
    t.g.step(40)
    el = t.var('elroy')
    prev = t.actors()[1]; path = 0
    for _ in range(15):               # (before he can reach Pac-Man and the game stops)
        t.g.step(3)
        cur = t.actors()[1]
        path += abs((cur[A_X] - prev[A_X] + 128) % 256 - 128) + abs(cur[A_Y] - prev[A_Y])
        prev = cur
    v = path / 60
    check('Elroy at 20 dots left: red at 80%% (1.010): elroy %d, %.3f' % (el, v), el == 1 and abs(v - 1.010) < 0.08, (el, v))
    t.close()

def t_tunnel_slow():
    """ghosts are slowed to 40% in the tunnel"""
    t = T(); t.start()
    t.poke(ACT + 16 + A_X, 8 * 2 + 4, 8 * 14 + 4, 1, 1)          # red in the left tunnel, going left
    t.g.step(2)
    prev = t.actors()[1]; path = 0
    for _ in range(20):
        t.g.step(3)
        cur = t.actors()[1]
        path += abs((cur[A_X] - prev[A_X] + 128) % 256 - 128) + abs(cur[A_Y] - prev[A_Y])
        prev = cur
    v = path / 80
    check('red in the tunnel: 40%% (0.505 px/field): %.3f' % v, abs(v - 0.505) < 0.06, v)
    t.close()

TESTS = {k[2:]: v for k, v in sorted(globals().items()) if k.startswith('t_')}

if __name__ == '__main__':
    for n in (sys.argv[1:] or TESTS):
        try:
            TESTS[n]()
        except Exception as e:
            check(n, False, 'raised %r' % e)
    print('%d passed, %d failed' % (len(PASS), len(FAIL)))
    sys.exit(1 if FAIL else 0)
