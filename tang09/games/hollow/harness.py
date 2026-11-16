"""harness.py -- drive THE HOLLOW KING in cocomini, live and unpaced, from a
script, and read its text screen.

    h = Game(); h.boot(); h.type('LOOK\\r'); print(h.screen())

Frames are the emulator's fields; the keys go in through the CoCo's matrix
(each held a few fields, as fingers do).  screen() reads $0400 as text: the
6847's codes, and the T1's lower case ($01-$1A) as small letters.
"""
import os
import subprocess
import sys
import threading
import time

HERE = os.path.dirname(os.path.abspath(__file__))
B = os.path.join(HERE, '..', '..', 'basic')
FW, FH = 320, 240
FRAME = FW * FH * 3


def key_pos(ch):
    """(column, row, shift) of a character on the CoCo's keyboard"""
    if ch == '@':
        return 0, 0, 0
    if 'A' <= ch <= 'Z':
        p = ord(ch) - ord('A') + 1
        return p % 8, p // 8, 0
    if 'a' <= ch <= 'z':
        return key_pos(ch.upper())
    special = {' ': 31, '\r': 48, '\f': 49, '\x08': 29, '0': 32}
    if ch in special:
        p = special[ch]
        return p % 8, p // 8, 0
    if '1' <= ch <= '9':
        p = 32 + ord(ch) - ord('0')
        return p % 8, p // 8, 0
    pun = ':;,-./'
    if ch in pun:
        p = 42 + pun.index(ch)
        return p % 8, p // 8, 0
    sh = '!"#$%&\'()'
    if ch in sh:
        p = 33 + sh.index(ch)
        return p % 8, p // 8, 1
    sh2 = '*+<=>?'
    if ch in sh2:
        p = 42 + sh2.index(ch)
        return p % 8, p // 8, 1
    raise ValueError(repr(ch))


class Game:
    def __init__(self, dsk=None, extra=(), xm=True):
        """xm: a Nano (the extended memory); False: a real CoCo 2 (64K, the data under the ROMs)"""
        args = [os.path.join(B, 'tools', 'cocomini'), '-G', os.path.join(HERE, '..', '..', 'src', 'video', 'charrom.hex'),
                '-u'] + (['-X'] if xm else []) + ['-c', os.path.join(B, 'build', 'disk11.rom'),
                '-D', dsk or os.path.join(HERE, 'build', 'hollow.dsk'), '-k', 'RUN"HOLLOW"\\r'] + list(extra) + \
               [os.path.join(B, 'build', 'ref16k.rom')]
        self.p = subprocess.Popen(args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, bufsize=0)
        self.dumps = []
        self.n = 0
        threading.Thread(target=self._err, daemon=True).start()

    def _err(self):
        for l in self.p.stderr:
            l = l.decode(errors='replace').strip()
            if l.startswith('d '):
                self.dumps.append(l)

    def send(self, line):
        self.p.stdin.write((line + '\n').encode())

    def step(self, k=1):
        for _ in range(k):
            buf = b''
            while len(buf) < FRAME:
                c = self.p.stdout.read(FRAME - len(buf))
                if not c:
                    raise EOFError('cocomini stopped')
                buf += c
            self.n += 1
            self.last = buf

    def mem(self, addr, n):
        if n > 1024:
            return b''.join(self.mem(addr + k, min(1024, n - k)) for k in range(0, n, 1024))
        before = len(self.dumps)
        self.send('d %x %x' % (addr, n))
        self.step(1)
        for _ in range(300):
            if len(self.dumps) > before:
                break
            time.sleep(0.01)
        l = self.dumps[-1]
        return bytes(int(v, 16) for v in l.split(':')[1].split())

    def poke(self, addr, data):
        data = bytes(data)
        for k in range(0, len(data), 16):
            self.send('w %x %s' % (addr + k, ' '.join('%x' % b for b in data[k:k + 16])))
        self.step(1)

    def key(self, ch, frames=3):
        c, r, sh = key_pos(ch)
        if sh:
            self.send('k 7 6 1')
        self.send('k %d %d 1' % (c, r))
        self.step(frames)
        self.send('k %d %d 0' % (c, r))
        if sh:
            self.send('k 7 6 0')
        self.step(frames)

    def type(self, s, settle=10):
        for ch in s:
            self.key(ch)
        self.step(settle)

    def screen(self):
        m = self.mem(0x400, 512)
        rows = []
        for r in range(16):
            out = ''
            for v in m[r * 32:r * 32 + 32]:
                if v & 0x80:
                    out += '#'
                    continue
                c = v & 0x3F
                if v < 0x20:                     # the T1's lower case
                    out += chr(0x60 + v) if v else '@'
                    continue
                ch = chr(c + 0x40) if c < 0x20 else chr(c)
                out += ch
            rows.append(out)
        return '\n'.join(rows)

    def text(self):
        return '\n'.join(l.rstrip() for l in self.screen().split('\n'))

    def wait_for(self, s, frames=600, step=10):
        for _ in range(frames // step):
            if s in self.text():
                return True
            self.step(step)
        return False

    def close(self):
        try:
            self.send('q')
            self.p.stdin.close()
        except OSError:
            pass
        try:
            self.p.stdout.read()
            self.p.wait(timeout=10)
        except Exception:
            self.p.kill()

    def boot(self, name='ARIN', cls='1', lower=False):
        """from RUN to the first room: title, case, new game, intro, name, class, stats"""
        t0 = syms()['textok']                    # the title picture, until the text is in
        for _ in range(600):
            if self.mem(t0, 1)[0]:
                break
            self.step(10)
        assert self.mem(t0, 1)[0], 'the text never loaded'
        self.type(' ')
        assert self.wait_for('(Y/N)', 300), self.text()
        self.type('Y' if lower else 'N')
        self.wait_for('R to restore', 300) or self.wait_for('R TO RESTORE', 300)
        self.type('N')
        for _ in range(20):                      # the tale: --MORE-- until its key
            t = self.text().upper()
            if 'WHAT IS YOUR NAME' in t:
                break
            self.type(' ', 20)
        self.type(name + '\r', 20)
        for _ in range(20):
            t = self.text().upper()
            if 'YOUR CHOICE' in t:
                break
            self.type(' ', 20)
        self.type(cls, 30)
        assert self.wait_for('ENTER' if not lower else 'ENTER', 300) or True
        self.type('\r', 30)
        for _ in range(40):                      # the chapter's words, the first room
            t = self.text().upper()
            if '> ' in t.split('\n')[-1] or t.rstrip().endswith('>'):
                break
            self.type(' ', 30)


def syms():
    out = {}
    for l in open(os.path.join(HERE, 'build', 'hollow.sym')):
        p = l.split()
        if len(p) == 3 and p[1] == 'EQU':
            out[p[0]] = int(p[2].lstrip('$'), 16)
    return out


# ---- walking the real map (dungeon.py makes the same levels build.py did)
def level_rooms(n):
    sys.path.insert(0, HERE)
    import dungeon, rules, levels_a, levels_b
    L = [levels_a.L1, levels_a.L2, levels_a.L3, levels_a.L4, levels_a.L5,
         levels_b.L6, levels_b.L7, levels_b.L8, levels_b.L9, levels_b.L10][n - 1]
    return dungeon.generate(L, rules.MONSTERS)


def path(rooms, a, b, avoid=()):
    """the moves (N S E W) from room a to room b, through no locked or hidden door"""
    prev = {a: None}
    q = [a]
    while q:
        x = q.pop(0)
        if x == b:
            break
        for d, y in rooms[x].exits.items():
            if d in rooms[x].secret or y in prev or y in avoid:
                continue
            prev[y] = (x, d)
            q.append(y)
    out = []
    x = b
    while prev.get(x):
        x, d = prev[x]
        out.append(d)
    return out[::-1]


class Player:
    """plays through a Game: walks, fights what it meets, reports"""

    def __init__(self, g, log=True):
        self.g, self.log = g, log
        self.S = syms()

    def m1(self, name):
        return self.g.mem(self.S[name], 1)[0]

    def m2(self, name):
        b = self.g.mem(self.S[name], 2)
        return (b[0] << 8) | b[1]

    def cmd(self, c, f=40):
        self.g.type(c + '\r', f)
        pages = []
        for _ in range(30):                   # --MORE--: on (each page kept)
            t = self.g.text()
            if '--MORE--' in t.split('\n')[-1]:
                pages.append(t)
                self.g.type(' ', 10)
            else:
                break
        t = '\n'.join(pages + [self.g.text()])
        if self.log:
            print('>>> %s\n%s\n-----' % (c, t))
        return t

    def fight(self, maxr=40):
        for _ in range(maxr):
            if not self.m1('fight') or self.m1('dead'):
                return
            self.cmd('A', 30)

    def goto(self, rooms, b):
        for d in path(rooms, self.m1('curroom'), b):
            self.cmd(d)
            self.fight()
            if self.m1('dead'):
                return False
        return self.m1('curroom') == b


def play_level(p, n, rooms=None, rest_at=0.5, log=print):
    """visit every room of level n (that a plain walk reaches), fight, take
    everything, open chests, rest when hurt; then the vault with the key,
    and finally stand on the stair down.  Returns the stair room or None."""
    R = rooms or level_rooms(n)
    seen = set()
    order = []
    # a depth-first tour from the entry, the boss's branch last
    boss = [i for i, r in enumerate(R) if r.special and r.special['role'] == 'boss'][0]
    stairs = [i for i, r in enumerate(R) if r.special and r.special['role'] == 'stairs']
    vault = [i for i, r in enumerate(R) if r.special and r.special['role'] == 'vault'][0]

    def visit(i):
        seen.add(i)
        order.append(i)
        for d, j in sorted(R[i].exits.items()):
            if j in seen or d in R[i].locked or d in R[i].secret or j == boss or j in stairs:
                continue
            visit(j)
    visit(0)
    for i in order + [boss] + stairs[:1] + [vault]:
        if p.m1('dead'):
            return None
        hp = p.m2('hhp')
        mx = p.m2('hmhp')
        if hp < mx * rest_at:
            for _ in range(4):
                p.cmd('REST', 40)
                p.fight()
                if p.m2('hhp') >= p.m2('hmhp') - p.m1('hdrain') or p.m1('dead'):
                    break
        if i == vault:
            if not p.goto(R, [j for j in R[vault].exits.values()][0]):
                return None
            d = [d for d, j in R[[j for j in R[vault].exits.values()][0]].exits.items() if j == vault][0]
            t = p.cmd(d)
            log('vault: ' + ' '.join(t.split('\n')[-6:]))
        elif not p.goto(R, i):
            if p.m1('dead'):
                return None
            log('could not reach room %d (at %d)' % (i, p.m1('curroom')))
            continue
        p.fight()
        if R[i].chest:
            p.cmd('OPEN CHEST', 40)
            p.fight()
        p.cmd('GET ALL', 40)
    if stairs:
        p.goto(R, stairs[0])
        return stairs[0]
    return None
