#!/usr/bin/env python3
"""3D renders of the Full CoCo: the bare board, the board with its parts, and
the whole computer in its printed case.

    python3 render.py

KiCad's stock 3D library is not installed here, so this writes its own simple
VRML models (models3d/) for every footprint on the board -- switches with
black keycaps, diodes, the Tang Nano, the Pico, the SD module, the sockets --
and turns the case's STLs into one more model.  It then saves two render-only
boards beside fullcoco.kicad_pcb (fullcoco_3d.kicad_pcb, fullcoco_case_3d.kicad_pcb;
neither is for the fab) and ray-traces them with kicad-cli into renders/.
"""
import math, os, subprocess, sys
import pcbnew
HERE = os.path.dirname(os.path.abspath(__file__))
os.chdir(HERE); sys.path.insert(0, HERE)
import layout
MOD = os.path.join(HERE, 'models3d')
OUT = os.path.join(HERE, 'renders')
os.makedirs(MOD, exist_ok=True); os.makedirs(OUT, exist_ok=True)
U = layout.U

# --- a tiny VRML writer: meshes in footprint mm (y south), KiCad wants 0.1 in, y north
class Model:
    def __init__(self): self.shapes = []
    def mesh(self, pts, faces, col, spec=0.2):
        self.shapes.append((pts, faces, col, spec))
    def box(self, x0, x1, y0, y1, z0, z1, col, spec=0.2):
        p = [(x, y, z) for z in (z0, z1) for y in (y0, y1) for x in (x0, x1)]
        f = [(0, 2, 3, 1), (4, 5, 7, 6), (0, 1, 5, 4), (2, 6, 7, 3), (0, 4, 6, 2), (1, 3, 7, 5)]
        self.mesh(p, f, col, spec)
    def frustum(self, x0, x1, y0, y1, z0, z1, ix, iy_n, iy_s, col):
        """A keycap: the top inset by ix at the sides, iy_n at the back and iy_s at the front."""
        p = [(x0, y0, z0), (x1, y0, z0), (x0, y1, z0), (x1, y1, z0),
             (x0 + ix, y0 + iy_n, z1), (x1 - ix, y0 + iy_n, z1), (x0 + ix, y1 - iy_s, z1), (x1 - ix, y1 - iy_s, z1)]
        f = [(0, 2, 3, 1), (4, 5, 7, 6), (0, 1, 5, 4), (2, 6, 7, 3), (0, 4, 6, 2), (1, 3, 7, 5)]
        self.mesh(p, f, col, 0.35)
    def cyl(self, c, axis, r, a0, a1, col, n=20, spec=0.3):
        """Cylinder along axis 'x', 'y' or 'z' from a0 to a1, centre c (the other two coords)."""
        ring = [(r * math.cos(2 * math.pi * i / n), r * math.sin(2 * math.pi * i / n)) for i in range(n)]
        def P(u, v, a):
            if axis == 'z': return (c[0] + u, c[1] + v, a)
            if axis == 'x': return (a, c[0] + u, c[1] + v)
            return (c[0] + u, a, c[1] + v)
        p = [P(u, v, a0) for u, v in ring] + [P(u, v, a1) for u, v in ring]
        f = [(i, (i + 1) % n, n + (i + 1) % n, n + i) for i in range(n)]
        f.append(tuple(range(n - 1, -1, -1))); f.append(tuple(range(n, 2 * n)))
        self.mesh(p, f, col, spec)
    def write(self, name):
        L = ['#VRML V2.0 utf8']
        for pts, faces, col, spec in self.shapes:
            L.append('Shape { appearance Appearance { material Material { diffuseColor %.3f %.3f %.3f '
                     'specularColor %.2f %.2f %.2f shininess 0.3 } }' % (col + (spec, spec, spec)))
            L.append(' geometry IndexedFaceSet { solid FALSE coord Coordinate { point [')
            L.append(','.join('%.4f %.4f %.4f' % (x / 2.54, -y / 2.54, z / 2.54) for x, y, z in pts))
            L.append('] } coordIndex [' + ','.join(' '.join(map(str, fc)) + ' -1' for fc in faces) + '] } }')
        open(os.path.join(MOD, name + '.wrl'), 'w').write('\n'.join(L) + '\n')
        return os.path.join(MOD, name + '.wrl')

BLACK = (0.06, 0.06, 0.07); KEYCAP = (0.16, 0.16, 0.17); DGREY = (0.22, 0.22, 0.24)
SILVER = (0.75, 0.76, 0.78); GOLD = (0.85, 0.68, 0.25); GREEN = (0.05, 0.40, 0.18)
WHITE = (0.92, 0.92, 0.90); ORANGE = (0.85, 0.45, 0.12); BEIGE = (0.80, 0.70, 0.50)
BLUE = (0.10, 0.25, 0.65); NAVY = (0.08, 0.10, 0.35); CASE = (0.80, 0.80, 0.77)

def headers(m, xs, y0, y1):
    for x in xs: m.box(x - 1.27, x + 1.27, y0, y1, 0, 8.5, BLACK)

def models():
    out = {}
    for w in sorted({k[1] for _, r in layout.ROWS for k in r}):
        n = 'SW_MX_%su' % (('%.2f' % w).rstrip('0').rstrip('.'))
        m = Model()
        m.box(-7, 7, -7, 7, 0, 5.0, DGREY)                 # bottom housing
        m.box(-7, 7, -7, 7, 5.0, 6.0, DGREY)
        m.frustum(-7, 7, -7, 7, 6.0, 11.6, 1.2, 1.2, 1.2, (0.30, 0.30, 0.33))
        hw = w * U / 2 - 0.45
        m.frustum(-hw, hw, -U / 2 + 0.45, U / 2 - 0.45, 12.6, 20.5, 2.6, 3.2, 2.0, KEYCAP)
        out[n] = m.write(n)
    m = Model()                                            # 1N4148, lying flat
    m.cyl((0, 0.9), 'x', 0.9, 1.81, 5.81, ORANGE, 16, 0.6)
    m.cyl((0, 0.9), 'x', 0.93, 2.2, 2.7, BLACK, 16)
    m.box(-0.25, 1.81, -0.25, 0.25, 0.65, 1.15, SILVER); m.box(5.81, 7.87, -0.25, 0.25, 0.65, 1.15, SILVER)
    m.box(-0.25, 0.25, -0.25, 0.25, -1.5, 1.15, SILVER); m.box(7.37, 7.87, -0.25, 0.25, -1.5, 1.15, SILVER)
    out['D_DO35_P7.62mm'] = m.write('D_DO35_P7.62mm')
    m = Model()                                            # MCP3008 in its socket
    m.box(-1.27, 8.89, -1.33, 19.11, 0, 3.0, BLACK)
    m.box(0.5, 7.12, -0.9, 18.68, 3.0, 6.5, (0.12, 0.12, 0.13))
    out['DIP-16_W7.62mm_Socket'] = m.write('DIP-16_W7.62mm_Socket')
    m = Model(); m.cyl((2.5, 6.0), 'y', 2.5, -1.2, 1.2, ORANGE, 20)
    m.box(0, 0.5, -0.25, 0.25, 0, 4, SILVER); m.box(4.5, 5, -0.25, 0.25, 0, 4, SILVER)
    out['C_Disc_P5.00mm'] = m.write('C_Disc_P5.00mm')
    m = Model(); m.cyl((1.25, 0), 'z', 3.15, 0.5, 11.0, NAVY, 24); m.cyl((1.25, 0), 'z', 2.9, 11.0, 11.2, SILVER, 24)
    out['CP_Radial_D6.3mm_P2.50mm'] = m.write('CP_Radial_D6.3mm_P2.50mm')
    m = Model(); m.cyl((0, 1.25), 'x', 1.25, 1.93, 8.23, BEIGE, 16)
    m.box(0, 1.93, -0.25, 0.25, 1.0, 1.5, SILVER); m.box(8.23, 10.16, -0.25, 0.25, 1.0, 1.5, SILVER)
    out['R_Axial_P10.16mm'] = m.write('R_Axial_P10.16mm')
    m = Model()                                            # Pico on its headers
    headers(m, (-8.89, 8.89), -25.4, 25.4)
    m.box(-10.5, 10.5, -25.5, 25.5, 11.0, 12.0, GREEN)
    m.box(-3.5, 3.5, -3.5, 3.5, 12.0, 13.0, BLACK)
    m.box(-4.0, 4.0, -26.8, -21.6, 12.0, 14.8, SILVER)
    m.box(-9.5, -6.5, -12, -9, 12.0, 13.5, WHITE)
    out['RaspberryPi_Pico_THT'] = m.write('RaspberryPi_Pico_THT')
    m = Model()                                            # Tang Nano 20K
    headers(m, (-10.16, 10.16), -25.4, 25.4)
    m.box(-11.275, 11.275, -27.02, 27.02, 11.0, 12.6, (0.10, 0.10, 0.12))
    m.box(-6, 6, -4, 8, 12.6, 13.8, BLACK)
    m.box(-7.5, 7.5, -27.9, -15.4, 12.6, 18.6, SILVER)       # HDMI, north
    m.box(-4.5, 4.5, 20.0, 27.9, 12.6, 15.9, SILVER)         # USB-C, south
    out['Sipeed_TangNano20K'] = m.write('Sipeed_TangNano20K')
    m = Model()                                            # Lumberg 0105 06 DIN
    m.box(-10, 10, 0.3, 18.9, 0, 19.5, BLACK)
    m.cyl((0, 10.0), 'y', 7.2, -0.6, 0.31, SILVER, 28)
    m.cyl((0, 10.0), 'y', 5.6, -0.62, 0.3, (0.03, 0.03, 0.03), 28)
    out['DIN6_240_RightAngle_Lumberg_0105_06'] = m.write('DIN6_240_RightAngle_Lumberg_0105_06')
    m = Model()                                            # PJ-307, barrel toward -X
    m.box(0, 11, -6, 6, 0, 6, BLACK); m.cyl((0, 3), 'x', 3, -3.5, 0, BLACK, 20)
    m.cyl((0, 3), 'x', 1.8, -3.55, -3.4, (0.02, 0.02, 0.02), 20)
    out['PJ-307_Horizontal'] = m.write('PJ-307_Horizontal')
    m = Model(); m.box(0.25, 6.25, -0.75, 5.25, 0, 3.5, BLACK); m.cyl((3.25, 2.25), 'z', 1.75, 3.5, 5.0, DGREY)
    out['SW_PUSH_6mm'] = m.write('SW_PUSH_6mm')
    m = Model(); m.box(-1.27, 1.27, -1.27, 3.81, 0, 2.5, BLACK)
    for y in (0, 2.54): m.box(-0.32, 0.32, y - 0.32, y + 0.32, 2.5, 8.5, GOLD)
    out['PinHeader_1x02_P2.54mm'] = m.write('PinHeader_1x02_P2.54mm')
    m = Model()                                            # the SD module, card slot east
    L, Wd, hin, z = layout.SD_MOD_L, layout.SD_MOD_W, layout.SD_HDR_IN, layout.SD_MOD_Z
    yc = 2.5 * 2.54
    m.box(-1.27, 1.27, -1.27, 13.97, 0, 8.5, BLACK)
    m.box(-hin, L - hin, yc - Wd / 2, yc + Wd / 2, z, z + 1.6, BLUE)
    m.box(L - hin - 14, L - hin, yc - 7, yc + 7, z + 1.6, z + 3.4, SILVER)
    m.box(L - hin - 6, L - hin + 1.5, yc - 5.5, yc + 5.5, z + 2.1, z + 2.9, (0.15, 0.15, 0.6))   # a card in it
    m.box(8, 14, yc - 3, yc + 3, z + 1.6, z + 3.0, BLACK); m.box(4, 7, yc + 4, yc + 7, z + 1.6, z + 3.2, BLACK)
    out['SD_Module_SPI_6pin'] = m.write('SD_Module_SPI_6pin')
    return out

# --- keycap legends: the text rasterised and laid on the cap's top as white
#     strips, one model per key (a footprint can carry several models)
SHIFTED = {'1': '!', '2': '"', '3': '#', '4': '$', '5': '%', '6': '&', '7': "'",
           '8': '(', '9': ')', ':': '*', '-': '=', ';': '+', ',': '<', '.': '>', '/': '?'}
ARROW = {'UP': '\u2191', 'DOWN': '\u2193', 'LEFT': '\u2190', 'RIGHT': '\u2192'}
FONT = None
for f in ('/usr/share/fonts/TTF/DejaVuSans-Bold.ttf', '/usr/share/fonts/liberation/LiberationSans-Bold.ttf'):
    if os.path.exists(f): FONT = f; break

def legend_model(k, idx):
    from PIL import Image, ImageDraw, ImageFont
    PX = 0.18                                          # mm per pixel
    text = ARROW.get(k['legend'], k['legend'])
    lines = [SHIFTED[text], text] if text in SHIFTED else [text]
    big = len(text) == 1 and text not in SHIFTED
    size_mm = 4.2 if big else (3.0 if len(lines) == 2 else 2.4)
    font = ImageFont.truetype(FONT, int(size_mm / PX))
    img = Image.new('L', (400, 200), 0); d = ImageDraw.Draw(img)
    y = 4
    for ln in lines:
        d.text((4, y), ln, fill=255, font=font); y += int(size_mm / PX * 1.15)
    bb = img.getbbox()
    if not bb: return None
    img = img.crop(bb); w, h = img.size; px = img.load()
    m = Model(); z = 20.52
    cx = w * PX / 2; cy = h * PX / 2
    pts = []; faces = []
    for j in range(h):
        i = 0
        while i < w:
            if px[i, j] > 110:
                i0 = i
                while i < w and px[i, j] > 110: i += 1
                x0 = i0 * PX - cx; x1 = i * PX - cx; y0 = j * PX - cy; y1 = y0 + PX
                n = len(pts); pts += [(x0, y0, z), (x1, y0, z), (x1, y1, z), (x0, y1, z)]
                faces.append((n, n + 3, n + 2, n + 1))
            else: i += 1
    # nudged toward the cap's back edge, where a CoCo's legends sit
    pts = [(x, y - 0.6, zz) for x, y, zz in pts]
    m.mesh(pts, faces, (0.95, 0.95, 0.93), 0.1)
    return m.write('legend_%d' % idx)

def stl_tris(path, flip_zc=None):
    tris = []; cur = []
    for line in open(path):
        s = line.split()
        if s and s[0] == 'vertex':
            v = [float(t) for t in s[1:4]]
            if flip_zc is not None: v[2] = flip_zc - v[2]
            cur.append(v)
            if len(cur) == 3:
                tris.append(cur if flip_zc is None else cur[::-1]); cur = []
    return tris

def case_model():
    """The case's four STLs as one model on a footprint at the board's origin.
    Case coords: Y north from the board's FRONT edge, Z up from the case's
    bottom; the board's top is at ZB.  Footprint coords: y south from the REAR
    edge, z up from the board's top."""
    ZS = 3.0 + 4.5; ZB = ZS + 1.6; ZC = ZB + 24.0
    BH = layout.BOARD_H
    m = Model()
    for part, flip in (('base_left', None), ('base_right', None), ('top_left', ZC), ('top_right', ZC)):
        t = stl_tris(os.path.join(HERE, 'case', 'fullcoco_%s.stl' % part), flip)
        pts = []; faces = []
        for tri in t:
            i = len(pts)
            pts += [(x, BH - y, z - ZB) for x, y, z in tri]
            faces.append((i, i + 1, i + 2))
        m.mesh(pts, faces, CASE, 0.15)
    return m.write('fullcoco_case')

def attach(b, paths):
    for fp in b.GetFootprints():
        name = str(fp.GetFPID().GetLibItemName())
        if name in paths:
            m = pcbnew.FP_3DMODEL(); m.m_Filename = paths[name]
            fp.Models().push_back(m)

def render(board, name, rot, zoom=1.0, w=2400, h=1500, extra=()):
    out = os.path.join(OUT, name + '.png')
    cmd = ['kicad-cli', 'pcb', 'render', '-o', out, '-w', str(w), '-h', str(h),
           '--quality', 'high', '--perspective', '--background', 'opaque',
           '--rotate', rot, '--zoom', str(zoom)] + list(extra) + [board]
    r = subprocess.run(cmd, capture_output=True, text=True)
    ok = r.returncode == 0 and os.path.exists(out)
    print('  %-28s %s' % (name + '.png', 'ok' if ok else 'FAILED ' + r.stderr[-300:]))

def main():
    paths = models()
    b = pcbnew.LoadBoard('fullcoco.kicad_pcb')
    attach(b, paths)
    # legends: switches SW10.. are layout.keys() in order
    sws = sorted([f for f in b.GetFootprints() if f.GetReference().startswith('SW') and f.GetReference() != 'SW1'],
                 key=lambda f: int(f.GetReference()[2:]))
    for i, (f, k) in enumerate(zip(sws, layout.keys())):
        lp = legend_model(k, i)
        if lp:
            m = pcbnew.FP_3DMODEL(); m.m_Filename = lp; f.Models().push_back(m)
    pcbnew.SaveBoard('fullcoco_3d.kicad_pcb', b)
    case = case_model()
    fp = pcbnew.FOOTPRINT(b); fp.SetReference('CASE'); fp.Reference().SetVisible(False)
    fp.Value().SetVisible(False)
    fp.SetPosition(pcbnew.VECTOR2I(0, 0))
    m = pcbnew.FP_3DMODEL(); m.m_Filename = case; fp.Models().push_back(m)
    b.Add(fp)
    pcbnew.SaveBoard('fullcoco_case_3d.kicad_pcb', b)
    for f in ('fullcoco_3d.kicad_pro', 'fullcoco_case_3d.kicad_pro'):
        open(f, 'w').write(open('fullcoco.kicad_pro').read())
    print('rendering into', OUT)
    render('fullcoco.kicad_pcb', 'pcb_bare_top', '0,0,0', 1.0)
    render('fullcoco.kicad_pcb', 'pcb_bare_bottom', '0,0,0', 1.0, extra=('--side', 'bottom'))
    render('fullcoco_3d.kicad_pcb', 'pcb_populated_front', '-50,0,-20', 1.0)
    render('fullcoco_3d.kicad_pcb', 'pcb_populated_rear', '-55,0,160', 1.0)
    render('fullcoco_3d.kicad_pcb', 'pcb_populated_top', '0,0,0', 1.0)
    render('fullcoco_case_3d.kicad_pcb', 'computer_front', '-55,0,-25', 1.0)
    render('fullcoco_case_3d.kicad_pcb', 'computer_rear', '-60,0,155', 1.0)
    render('fullcoco_case_3d.kicad_pcb', 'computer_right_sd', '-70,0,-100', 1.0)
    render('fullcoco_case_3d.kicad_pcb', 'computer_top', '0,0,0', 1.0)

if __name__ == '__main__':
    main()
