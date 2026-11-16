"""gfx.py -- the picture: the maze, the sprites, the font, as RG6 bytes.

The screen is PMODE 4 (RG6, 256 x 192) seen in artifact colours: each pair of
dots is one colour pixel, 00 black, 01 blue, 10 orange, 11 white (phase A,
the Nano's default; phase B swaps blue and orange, and the game can too).

The arcade maze is 224 x 248 pixels in 8 x 8 tiles.  Here a tile is one byte
-- 8 dots, 4 colour pixels -- across and 6 lines down, so the maze is 224
dots wide, exactly the arcade's, and 186 lines tall: 3/4 of it.  It sits at
lines 6-191, under a line of text for the scores, with a 32-dot panel to its
right for the lives and the fruit."""
import maze as M

SW, SH = 256, 192                 # dots, lines
MAZE_Y = 6                        # the maze's first line
TILE_H = 6
K, B, O, Wt = 0, 1, 2, 3          # colour pixel values (phase A names)

class Screen:
    """256 x 192 dots, 0/1."""
    def __init__(self):
        self.d = [[0] * SW for _ in range(SH)]
    def cpx(self, x, y, c):
        """colour pixel x (0-127) on line y"""
        if 0 <= x < 128 and 0 <= y < SH:
            self.d[y][2 * x] = (c >> 1) & 1
            self.d[y][2 * x + 1] = c & 1
    def dot(self, x, y, v=1):
        if 0 <= x < SW and 0 <= y < SH:
            self.d[y][x] = v
    def bytes(self):
        out = bytearray()
        for row in self.d:
            for b in range(32):
                v = 0
                for i in range(8):
                    v = (v << 1) | row[8 * b + i]
                out.append(v)
        return bytes(out)

# --- the walls ------------------------------------------------------------------
def wall_pixels():
    """The maze's lines at colour-pixel resolution: {(cx, ry): colour}.

    A wall pixel is CORE when no path lies within 1 colour pixel across or 2
    lines up and down of it; the line is drawn on core pixels next to non-core
    ones, which puts it a quarter of a tile into the wall -- an outline round
    every block, as the arcade's -- and a block's convex corners are cut by
    a pixel, which at this size reads as rounded.  The outer border gets the
    arcade's second line too, along its outside edge."""
    CW, CH = 4 * M.W, TILE_H * M.H
    def tile(cx, cy):
        return M.at(cx // 4 if cx >= 0 else -1, cy // TILE_H if cy >= 0 else -1)
    def path(cx, cy):
        return not M.is_wall(tile(cx, cy)) or tile(cx, cy) == '-'
    def wall(cx, cy):
        return not path(cx, cy)
    core = {}
    for cy in range(-3, CH + 3):
        for cx in range(-3, CW + 3):
            if wall(cx, cy):
                core[(cx, cy)] = not any(path(cx + dx, cy + dy)
                                         for dx in (-1, 0, 1) for dy in (-2, -1, 0, 1, 2))
    out = {}
    for cy in range(CH):
        for cx in range(CW):
            t = tile(cx, cy)
            if t == '#' and core.get((cx, cy)):
                n = [not core.get((cx + dx, cy + dy), False) for dx, dy in ((-1, 0), (1, 0), (0, -1), (0, 1))]
                if any(n):
                    # a convex corner: open on one side across and one up/down
                    if (n[0] or n[1]) and (n[2] or n[3]):
                        continue
                    out[(cx, cy)] = B
            # the border's outer line: a wall pixel beside the outside
            if t == '#':
                if any(tile(cx + dx, cy + dy) == 'X' for dx, dy in ((-1, 0), (1, 0), (0, -1), (0, 1))):
                    if not any(path(cx + dx, cy + dy) for dx in (-1, 0, 1) for dy in (-1, 0, 1)):
                        out[(cx, cy)] = B
    # the door: a bar across the top of the house
    for tx, ty in M.DOOR:
        for sx in range(4):
            out[(4 * tx + sx, TILE_H * ty + 3)] = Wt
    return out

DOT_ROWS = (2, 3)                 # a dot: dots 3-4 of the tile's byte, these lines
DOT_BITS = 0x18
PILL = {1: 0x3C, 2: 0x7E, 3: 0x7E, 4: 0x3C}   # an energizer, line -> bits

def maze_screen(dots=True):
    s = Screen()
    for (cx, cy), c in wall_pixels().items():
        s.cpx(cx, MAZE_Y + cy, c)
    if dots:
        for ty in range(M.H):
            for tx in range(M.W):
                c = M.MAZE[ty][tx]
                y0 = MAZE_Y + TILE_H * ty
                if c == '.':
                    for r in DOT_ROWS:
                        for i in range(8):
                            if DOT_BITS & (0x80 >> i):
                                s.dot(8 * tx + i, y0 + r)
                elif c == 'o':
                    for r, bits in PILL.items():
                        for i in range(8):
                            if bits & (0x80 >> i):
                                s.dot(8 * tx + i, y0 + r)
    return s

# --- a picture of it, through the Nano's artifact filter -------------------------
def artifact_row(bits, phase=0):
    """One scan line of RG6 dots (0/1, 256 of them) as the Nano's artifact
    filter shows it, phase 0 = A, 1 = B: a list of RGB.

    luma: the dot and its two neighbours, 1-2-1.  chroma: five dots,
    1-2-2-2-1 with alternating signs, its sign keyed to the dot's own parity
    (the subcarrier is fixed by burst, not by the window)."""
    n = len(bits)
    at = lambda i: bits[i] if 0 <= i < n else 0
    ytab = [0, 64, 128, 191, 255]
    out = []
    for x in range(n):
        d2, d1, on, p1, p2 = at(x - 2), at(x - 1), at(x), at(x + 1), at(x + 2)
        y = ytab[d1 + 2 * on + p1]
        t = (d2 + 2 * on + p2) - (2 * d1 + 2 * p1)
        flip = (x & 1) ^ (1 if phase == 0 else 0)
        a = -t if flip else t
        clamp = lambda v: 0 if v < 0 else 255 if v > 255 else v
        out.append((clamp(y - 32 * a), y, clamp(y + 32 * a)))
    return out


def png(screen, path, scale=3, phase=0):
    import zlib, struct
    rows = []
    for line in screen.d:
        rgb = artifact_row(line, phase)
        r = bytearray()
        for (a, b, c) in rgb:
            r += bytes((a, b, c)) * scale
        for _ in range(scale):
            rows.append(bytes(r))
    w, h = SW * scale, SH * scale
    raw = b''.join(b'\0' + r for r in rows)
    def chunk(t, d):
        return struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d) & 0xffffffff)
    open(path, 'wb').write(b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 2, 0, 0, 0))
                           + chunk(b'IDAT', zlib.compress(raw, 6)) + chunk(b'IEND', b''))

if __name__ == "__main__":
    import sys
    png(maze_screen(), sys.argv[1] if len(sys.argv) > 1 else 'maze.png')
