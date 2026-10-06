#!/usr/bin/env python3
"""gen_characters.py -- the book's three helpers, as SVG, in every pose.

  NANO   a cheerful little computer in the CoCo2 Nano's colours, whose
         green screen is its face.  It explains things.
  BUG    a round beetle with worried eyes.  It turns up with mistakes and
         error messages, and helps fix them.
  PIXIE  a person made of big square pixels, for the graphics chapters.

Every picture is drawn from the same few shapes, so they all match.
Writes img/<name>-<pose>.svg."""
import os, math
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'img')
INK = '#1c1a17'; CREAM = '#f3e7c4'; SHADE = '#d9c99c'; GREEN = '#43d94c'; DGREEN = '#07330b'
RED = '#d8262e'; BLUE = '#1f5fd0'; YELLOW = '#f2c21b'; ORANGE = '#f07a18'; WHITE = '#ffffff'

def svg(w, h, body):
    return ('<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 %d %d">'
            '<g stroke="%s" stroke-width="4" stroke-linecap="round" stroke-linejoin="round">%s</g></svg>'
            % (w, h, w, h, INK, body))

def arm(x, y, ang, length=34, hand=True):
    a = math.radians(ang)
    ex, ey = x + length * math.cos(a), y + length * math.sin(a)
    s = '<path d="M%.1f %.1f L%.1f %.1f" fill="none" stroke-width="6"/>' % (x, y, ex, ey)
    if hand:
        s += '<circle cx="%.1f" cy="%.1f" r="7" fill="%s"/>' % (ex, ey, WHITE)
    return s, (ex, ey)

def face(cx, cy, mood, scale=1.0):
    """Eyes and mouth for a mood, centred at cx, cy."""
    s = ''
    ex = 14 * scale
    if mood == 'happy' or mood == 'wave' or mood == 'cheer':
        for d in (-ex, ex):
            s += '<path d="M%.1f %.1f q6 -8 12 0" fill="none" stroke="%s" stroke-width="4"/>' % (cx + d - 6, cy - 4, DGREEN)
        s += '<path d="M%.1f %.1f q14 14 28 0" fill="none" stroke="%s" stroke-width="4"/>' % (cx - 14, cy + 8, DGREEN)
    elif mood == 'think':
        for d in (-ex, ex):
            s += '<circle cx="%.1f" cy="%.1f" r="4" fill="%s" stroke="none"/>' % (cx + d, cy - 4, DGREEN)
        s += '<path d="M%.1f %.1f l16 -3" fill="none" stroke="%s" stroke-width="4"/>' % (cx - 6, cy + 13, DGREEN)
    elif mood == 'oops':
        for d in (-ex, ex):
            s += '<circle cx="%.1f" cy="%.1f" r="5.5" fill="none" stroke="%s" stroke-width="3.5"/>' % (cx + d, cy - 4, DGREEN)
        s += '<ellipse cx="%.1f" cy="%.1f" rx="6" ry="7" fill="%s" stroke="none"/>' % (cx, cy + 14, DGREEN)
    else:  # point / plain
        for d in (-ex, ex):
            s += '<circle cx="%.1f" cy="%.1f" r="4.5" fill="%s" stroke="none"/>' % (cx + d, cy - 4, DGREEN)
        s += '<path d="M%.1f %.1f q10 8 20 0" fill="none" stroke="%s" stroke-width="4"/>' % (cx - 10, cy + 10, DGREEN)
    return s

def prop(kind, x, y):
    """A little thing beside the head: a light bulb, a question mark..."""
    if kind == 'bulb':
        return ('<circle cx="%d" cy="%d" r="13" fill="%s"/>' % (x, y, YELLOW) +
                '<rect x="%d" y="%d" width="12" height="9" rx="2" fill="%s"/>' % (x - 6, y + 12, SHADE) +
                ''.join('<path d="M%.1f %.1f l%.1f %.1f" stroke="%s" stroke-width="3"/>'
                        % (x + 19 * math.cos(math.radians(a)), y + 19 * math.sin(math.radians(a)),
                           7 * math.cos(math.radians(a)), 7 * math.sin(math.radians(a)), ORANGE)
                        for a in (-150, -90, -30, 0, 180)))
    if kind == 'question':
        return '<text x="%d" y="%d" font-family="Fira Sans" font-weight="900" font-size="40" fill="%s" stroke="none">?</text>' % (x - 10, y + 14, BLUE)
    if kind == 'bang':
        return '<text x="%d" y="%d" font-family="Fira Sans" font-weight="900" font-size="42" fill="%s" stroke="none">!</text>' % (x - 6, y + 14, RED)
    if kind == 'star':
        pts = ' '.join('%.1f,%.1f' % (x + (15 if i % 2 == 0 else 6.5) * math.cos(math.radians(-90 + 36 * i)),
                                      y + (15 if i % 2 == 0 else 6.5) * math.sin(math.radians(-90 + 36 * i))) for i in range(10))
        return '<polygon points="%s" fill="%s" stroke-width="3"/>' % (pts, YELLOW)
    if kind == 'note':
        return ('<ellipse cx="%d" cy="%d" rx="8" ry="6" fill="%s" transform="rotate(-20 %d %d)"/>' % (x - 6, y + 14, INK, x - 6, y + 14) +
                '<path d="M%d %d L%d %d l12 6" fill="none" stroke-width="4"/>' % (x + 1, y + 12, x + 1, y - 14))
    if kind == 'brush':
        return ('<path d="M%d %d l22 -22" stroke-width="7" stroke="%s"/>' % (x - 10, y + 12, ORANGE) +
                '<path d="M%d %d l-8 8" stroke-width="9" stroke="%s"/>' % (x - 10, y + 12, BLUE))
    if kind == 'wrench':
        return ('<path d="M%d %d l22 -22" stroke-width="7"/>' % (x - 10, y + 12) +
                '<circle cx="%d" cy="%d" r="8" fill="%s"/>' % (x + 14, y - 12, SHADE))
    if kind == 'tape':
        return ('<rect x="%d" y="%d" width="36" height="24" rx="3" fill="%s"/>' % (x - 18, y - 12, INK) +
                '<circle cx="%d" cy="%d" r="5" fill="%s"/><circle cx="%d" cy="%d" r="5" fill="%s"/>' % (x - 8, y, CREAM, x + 8, y, CREAM))
    return ''

# --- NANO: a little computer ----------------------------------------------------
NANO_POSES = {          # left arm angle, right arm angle (screen degrees), mood, prop
    'wave':    (150, -60, 'wave', None),
    'point':   (150, -10, 'point', None),
    'tip':     (150, -40, 'happy', 'bulb'),
    'think':   (150, -115, 'think', 'question'),
    'oops':    (215, -35, 'oops', 'bang'),
    'cheer':   (225, -45, 'cheer', 'star'),
    'music':   (150, -40, 'happy', 'note'),
    'paint':   (150, -40, 'happy', 'brush'),
    'tape':    (150, -40, 'happy', 'tape'),
}
def nano(pose):
    la, ra, mood, pr = NANO_POSES[pose]
    b = ''
    # legs and feet
    b += '<path d="M62 150 v20 M98 150 v20" stroke-width="6"/>'
    b += '<ellipse cx="56" cy="172" rx="12" ry="6" fill="%s"/><ellipse cx="104" cy="172" rx="12" ry="6" fill="%s"/>' % (RED, RED)
    # arms behind the body
    s1, _ = arm(30, 100, la, 38)
    s2, _ = arm(130, 100, ra, 38)
    b += s1 + s2
    # the case: a cream box with a keyboard base
    b += '<rect x="28" y="42" width="104" height="92" rx="10" fill="%s"/>' % CREAM
    b += '<rect x="20" y="124" width="120" height="28" rx="6" fill="%s"/>' % SHADE
    for i in range(7):
        b += '<rect x="%d" y="131" width="11" height="7" rx="1.5" fill="%s" stroke-width="2"/>' % (31 + i * 14.5, CREAM)
    b += '<rect x="44" y="141" width="72" height="6" rx="1.5" fill="%s" stroke-width="2"/>' % CREAM
    # the screen face
    b += '<rect x="40" y="52" width="80" height="62" rx="7" fill="%s"/>' % GREEN
    b += face(80, 82, mood)
    # the red / green / blue badge
    b += ''.join('<rect x="%d" y="117" width="10" height="4" rx="1" fill="%s" stroke="none"/>' % (98 + i * 11, c)
                 for i, c in enumerate((RED, GREEN, BLUE)))
    # an aerial
    b += '<path d="M80 42 v-14" stroke-width="4"/><circle cx="80" cy="24" r="6" fill="%s"/>' % RED
    if pr:
        b += prop(pr, 148, 40)
    return svg(210, 184, '<g transform="translate(18,0)">' + b + '</g>')

# --- BUG: a worried beetle --------------------------------------------------------
BUG_POSES = {'oops': 'oops', 'think': 'think', 'happy': 'happy', 'fix': 'happy'}
def bug(pose):
    mood = BUG_POSES[pose]
    b = ''
    for i, y in enumerate((96, 116, 136)):     # six legs
        b += '<path d="M48 %d l-22 %d M112 %d l22 %d" fill="none" stroke-width="5"/>' % (y, -8 + i * 8, y, -8 + i * 8)
    b += '<ellipse cx="80" cy="118" rx="38" ry="42" fill="%s"/>' % RED          # shell
    b += '<path d="M80 80 v78" stroke-width="3.5"/>'
    for (x, y) in ((64, 104), (96, 104), (60, 132), (100, 132), (80, 146)):
        b += '<circle cx="%d" cy="%d" r="6" fill="%s" stroke="none"/>' % (x, y, INK)
    b += '<circle cx="80" cy="70" r="26" fill="%s"/>' % INK                     # head
    b += '<path d="M66 50 q-10 -22 -22 -24 M94 50 q10 -22 22 -24" fill="none" stroke-width="4"/>'
    b += '<circle cx="44" cy="26" r="5" fill="%s"/><circle cx="116" cy="26" r="5" fill="%s"/>' % (YELLOW, YELLOW)
    # eyes: white, with pupils that show the mood
    for d in (-10, 10):
        b += '<circle cx="%d" cy="66" r="8" fill="%s" stroke-width="2.5"/>' % (80 + d, WHITE)
    if mood == 'oops':
        b += '<circle cx="70" cy="66" r="3" fill="%s" stroke="none"/><circle cx="90" cy="66" r="3" fill="%s" stroke="none"/>' % (INK, INK)
        b += '<ellipse cx="80" cy="84" rx="5" ry="4" fill="%s" stroke="none"/>' % WHITE
        b += prop('bang', 128, 52)
    elif mood == 'think':
        b += '<circle cx="73" cy="63" r="3" fill="%s" stroke="none"/><circle cx="93" cy="63" r="3" fill="%s" stroke="none"/>' % (INK, INK)
        b += '<path d="M74 84 h12" stroke="%s" stroke-width="3"/>' % WHITE
        b += prop('question', 130, 50)
    else:
        b += '<circle cx="70" cy="67" r="3" fill="%s" stroke="none"/><circle cx="90" cy="67" r="3" fill="%s" stroke="none"/>' % (INK, INK)
        b += '<path d="M70 80 q10 9 20 0" fill="none" stroke="%s" stroke-width="3"/>' % WHITE
        if pose == 'fix':
            b += prop('wrench', 130, 54)
    return svg(160, 170, b)

# --- PIXIE: made of pixels ------------------------------------------------------
PIXIE = {
 'stand': ["...YY...", "..YYYY..", "..FKFK..", "..FFFF..", "BBBBBBBB", "B.BBBB.B", "F.BBBB.F", "..BBBB..", "..R..R..", "..R..R..", ".KK..KK."],
 'jump':  ["F.YY..F.", "B.YYYYB.", "B.FKFKB.", ".BFFFFB.", "..BBBB..", "..BBBB..", "..BBBB..", ".R....R.", "R......R", "K......K", "........"],
 'wave':  ["...YY..F", "..YYYYB.", "..FKFKB.", "..FFFFB.", "BBBBBB..", "B.BBBB..", "F.BBBB..", "..BBBB..", "..R..R..", "..R..R..", ".KK..KK."],
}
PCOL = {'Y': YELLOW, 'F': '#f5c9a0', 'K': INK, 'B': BLUE, 'R': RED}
def pixie(pose):
    rows = PIXIE[pose]
    px = 14
    b = '<g stroke="%s" stroke-width="1.5">' % INK
    for y, row in enumerate(rows):
        for x, c in enumerate(row):
            if c != '.':
                b += '<rect x="%d" y="%d" width="%d" height="%d" fill="%s"/>' % (8 + x * px, 6 + y * px, px, px, PCOL[c])
    b += '</g>'
    return svg(8 * px + 16, len(rows) * px + 12, b)

def main():
    os.makedirs(OUT, exist_ok=True)
    n = 0
    for p in NANO_POSES:
        open(os.path.join(OUT, 'nano-%s.svg' % p), 'w').write(nano(p)); n += 1
    for p in BUG_POSES:
        open(os.path.join(OUT, 'bug-%s.svg' % p), 'w').write(bug(p)); n += 1
    for p in PIXIE:
        open(os.path.join(OUT, 'pixie-%s.svg' % p), 'w').write(pixie(p)); n += 1
    print('wrote', n, 'pictures to', OUT)

if __name__ == '__main__':
    main()
