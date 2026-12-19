#!/usr/bin/env python3
"""3D renders of the CoCo Nano board, REV 7: bare and populated.

    python3 render.py        (make_fab.sh does not run it; it is slow)

KiCad's stock 3D library is not installed here, so this writes simple VRML
models (models3d/) for every footprint on the board, saves a render-only copy of the board with them attached
(coconano_pcb_3d.kicad_pcb, not for the fab) and ray-traces it with kicad-cli
into renders/.  The 90 degree USB-C plug and its cable are drawn in too, so
the picture shows the space they need, and the cable's route into the
case's west bay, to the extension's female end in the back panel's tunnel.  If ../coconano_case/coconano_case_assembled.stl exists, the board is also
rendered in it (coconano_pcb_case_3d.kicad_pcb, case_*.png).

    python3 render.py manual

renders the manuals' pictures instead, on a transparent background and
cropped to what was drawn, into docs/img/: case_3d_cover.png (the board in
the case under a see-through lid, both covers), case_3d_closed.png and
case_3d_exploded.png (the case section) and board_3d_angle.png (the
populated board, "The board in pictures").

    python3 render.py icon

renders only the SD card program's icon: the closed case, square, on
nothing, 256 x 256, into docs/img/case_icon.png and sdcard/icon.png.
"""
import math, os, subprocess, sys
import pcbnew
HERE = os.path.dirname(os.path.abspath(__file__))
os.chdir(HERE)
MOD = os.path.join(HERE, 'models3d')
OUT = os.path.join(HERE, 'renders')
os.makedirs(MOD, exist_ok=True); os.makedirs(OUT, exist_ok=True)

# --- a tiny VRML writer: meshes in footprint mm (y south), KiCad wants 0.1 in, y north
class Model:
    def __init__(self): self.shapes = []
    def mesh(self, pts, faces, col, spec=0.2):
        self.shapes.append((pts, faces, col, spec))
    def box(self, x0, x1, y0, y1, z0, z1, col, spec=0.2):
        p = [(x, y, z) for z in (z0, z1) for y in (y0, y1) for x in (x0, x1)]
        f = [(0, 2, 3, 1), (4, 5, 7, 6), (0, 1, 5, 4), (2, 6, 7, 3), (0, 4, 6, 2), (1, 3, 7, 5)]
        # write() flips y for KiCad, which turns every face inside out:
        # reverse the winding so the faces point outward and catch the light
        self.mesh(p, [fc[::-1] for fc in f], col, spec)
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
        path = os.path.join(MOD, name + '.wrl')
        open(path, 'w').write('\n'.join(L) + '\n')
        return path

BLACK = (0.06, 0.06, 0.07); DGREY = (0.22, 0.22, 0.24); GREY = (0.45, 0.45, 0.47)
SILVER = (0.75, 0.76, 0.78); GOLD = (0.85, 0.68, 0.25); GREEN = (0.05, 0.40, 0.18)
WHITE = (0.92, 0.92, 0.90); ORANGE = (0.85, 0.45, 0.12); BEIGE = (0.80, 0.70, 0.50)
BLUE = (0.10, 0.25, 0.65); NAVY = (0.08, 0.10, 0.35); RED = (0.70, 0.10, 0.10)

def headers(m, xs, y0, y1):
    for x in xs: m.box(x - 1.27, x + 1.27, y0, y1, 0, 8.5, BLACK)

def models():
    out = {}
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
    m = Model()                                            # Tang Nano 20K, and the USB-C plug
    headers(m, (-10.16, 10.16), -25.4, 25.4)
    m.box(-11.275, 11.275, -27.02, 27.02, 11.0, 12.6, (0.10, 0.10, 0.12))
    m.box(-6, 6, -4, 8, 12.6, 13.8, BLACK)
    m.box(-7.5, 7.5, -27.9, -15.4, 12.6, 18.6, SILVER)       # HDMI, north (the rear)
    m.box(-4.5, 4.5, 20.0, 27.9, 12.6, 15.9, SILVER)         # USB-C, south
    # the extension's 90 degree plug in it, cable leaving sideways
    m.box(-5.5, 5.5, 27.9, 35.5, 11.4, 17.1, DGREY)
    # the cable (2026-12-11): west out of the plug, jogging south past the top
    # half's H1 post, into the case's west bay, down to its floor, north up
    # it under H1's brace, and into the female end, clamped at the bay's rear
    # with its port in the rear wall.  Footprint coords: the Nano's centre is
    # (0, 0), board x 36.0, y 27.55.
    CY, CZ = 31.7, 14.25
    CY2 = 38.5                                             # board y 66: between H1 and the DevKitC
    XB = -8.02 - 36.0                                      # the bay's centre line
    # (2026-12-18) the female end in the back panel's tunnel, its face on the
    # lip 0.8 mm in from the outside; its collar through the bottom's fork
    ZF, ZS = 2.0 - 7.6 + 2.0, 8.5 - 7.6                    # on the bay floor; the end's centre
    FY0, FB = -2.1 - 27.55, 13.9 - 27.55                   # the female end's face and back
    FC = FB + 6.6                                          # its collar's end
    m.cyl((CY, CZ), 'x', 2.0, -22.0, -5.5, BLACK, 16)
    m.cyl((-22.0, CZ), 'y', 2.0, CY, CY2, BLACK, 16)
    m.cyl((CY2, CZ), 'x', 2.0, XB, -22.0, BLACK, 16)
    m.cyl((XB, CY2), 'z', 2.0, ZF, CZ, BLACK, 16)
    m.cyl((XB, ZF), 'y', 2.0, FC + 2.0, CY2, BLACK, 16)
    m.cyl((XB, FC + 2.0), 'z', 2.0, ZF, ZS, BLACK, 16)
    m.cyl((XB, ZS), 'y', 2.0, FC, FC + 2.0, BLACK, 16)
    m.box(XB - 3.8, XB + 3.8, FB, FC, ZS - 1.9, ZS + 1.9, BLACK)       # its collar
    m.box(XB - 5.6, XB + 5.6, FY0, FB, ZS - 2.8, ZS + 2.8, DGREY)      # the female end
    m.box(XB - 4.2, XB + 4.2, FY0 - 0.01, FY0 + 6.0, ZS - 1.3, ZS + 1.3, BLACK)   # its socket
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
    m = Model()                                            # the owner's 6 x 6 right-angle tactile, plunger toward -Y
    m.box(-0.75, 5.25, -2.6, 1.4, 0, 6.6, BLACK)                     # 6 x 6 face, standing up
    m.box(-0.75, 5.25, -2.6, 1.4, 6.6, 7.0, SILVER)
    m.cyl((2.25, 3.5), 'y', 1.75, -6.2, -2.6, GREY, 20)              # round plunger, 3.5 mm up (render only: measure yours)
    out['SW_Tactile_SPST_Angled_PTS645Vx31-2LFS'] = m.write('SW_Tactile_SPST_Angled_PTS645Vx31-2LFS')
    m = Model()                                            # C&K OS102011MA1Q, lever toward +Y
    m.box(-2.3, 6.3, -2.2, 2.2, 0, 3.8, SILVER)
    m.box(-2.0, 6.0, -2.0, 2.2, 0.2, 3.6, BLACK)
    m.box(0.0, 2.0, 2.2, 6.2, 1.0, 2.8, BLACK)
    out['SW_Slide_SPDT_Angled_CK_OS102011MA1Q'] = m.write('SW_Slide_SPDT_Angled_CK_OS102011MA1Q')
    m = Model(); m.box(-1.27, 1.27, -1.27, 3.81, 0, 2.5, BLACK)
    for y in (0, 2.54): m.box(-0.32, 0.32, y - 0.32, y + 0.32, 2.5, 8.5, GOLD)
    out['PinHeader_1x02_P2.54mm'] = m.write('PinHeader_1x02_P2.54mm')
    m = Model()                                            # Adafruit 254, flat on the board, no header
    z = 0.15
    m.box(-1.27, 30.48, -3.683, 21.717, z, z + 1.6, BLUE)
    for i in range(8):                                     # the eight soldered joints
        m.cyl((0, i * 2.54), 'z', 0.75, z + 1.6, z + 2.1, SILVER, 12)
    m.box(14.77, 29.87, 1.877, 15.877, z + 1.6, z + 3.4, SILVER)               # the socket
    m.box(25.5, 31.5, 3.4, 14.4, z + 2.2, z + 2.9, (0.15, 0.15, 0.6))           # a card in it
    m.box(4.5, 9.5, 3.0, 13.0, z + 1.6, z + 3.2, BLACK)                         # the 74HC4050
    out['SD_Adafruit_254_MicroSD'] = m.write('SD_Adafruit_254_MicroSD')
    # the FujiNet ESP32-DevKitC-VE (REV 7) on two 1x19 female headers.  The
    # footprint's origin is J2-19 (5V), the J2 row runs east along y = 0 to
    # 3V3 at x = 45.72, J3 is the row at y = 25.4, and the micro-USB is at
    # the west end.  Sizes from Espressif's drawing: board 27.94 x 48.26, the
    # first pin 1.29 from the USB end, the WROVER-E antenna 6.04 past the far
    # end; the DevKitC's underside 11 mm up, as the Pico's
    m = Model()
    for y in (0.0, 25.4):
        m.box(-1.27, 46.99, y - 1.27, y + 1.27, 0, 8.5, BLACK)            # the female headers
        m.box(-1.27, 46.99, y - 1.27, y + 1.27, 8.5, 11.0, DGREY)         # its own pin plastic
    x0, x1, yc = -1.29, -1.29 + 48.26, 12.7
    m.box(x0, x1, yc - 13.97, yc + 13.97, 11.0, 12.6, BLACK)              # the board
    m.box(x1 - 31.4 + 6.04, x1 + 6.04, yc - 9.0, yc + 9.0, 12.6, 13.4, BLACK)   # WROVER-E module board
    m.box(x1 - 31.4 + 6.8, x1 - 1.0, yc - 8.4, yc + 8.4, 13.4, 16.0, SILVER)    # its shield
    m.box(x0 - 1.0, x0 + 4.7, yc - 3.75, yc + 3.75, 12.6, 15.4, SILVER)    # micro-USB, out of the west end
    for dy in (-8.0, 8.0):                                                 # EN and BOOT
        m.box(x0 + 0.8, x0 + 4.8, yc + dy - 1.8, yc + dy + 1.8, 12.6, 14.1, SILVER)
        m.box(x0 + 1.8, x0 + 3.8, yc + dy - 0.8, yc + dy + 0.8, 14.1, 14.8, BLACK)
    m.box(14.0, 19.0, yc - 2.5, yc + 2.5, 12.6, 13.6, BLACK)               # the CP2102N
    m.box(9.0, 13.0, yc + 2.5, yc + 6.0, 12.6, 14.2, DGREY)                # the regulator
    out['ESP32_DevKitC_V4_Socket'] = m.write('ESP32_DevKitC_V4_Socket')
    m = Model(); m.cyl((0, 1.35), 'x', 1.35, 2.2, 7.9, BLACK, 16)           # 1N5817, DO-41
    m.cyl((0, 1.35), 'x', 1.37, 2.4, 3.2, SILVER, 16)                      # the band, cathode end (pad 1)
    m.box(0, 2.2, -0.3, 0.3, 1.1, 1.6, SILVER); m.box(7.9, 10.16, -0.3, 0.3, 1.1, 1.6, SILVER)
    out['D_DO-41_P10.16mm'] = m.write('D_DO-41_P10.16mm')
    m = Model(); m.box(-1.27, 1.27, -1.27, 6.35, 0, 2.5, BLACK)            # 1x3 header and its jumper (COCO2)
    for y in (0, 2.54, 5.08): m.box(-0.32, 0.32, y - 0.32, y + 0.32, 2.5, 8.5, GOLD)
    m.box(-1.25, 1.25, -1.25, 3.79, 2.5, 8.6, (0.10, 0.10, 0.85))
    out['PinHeader_1x03_P2.54mm'] = m.write('PinHeader_1x03_P2.54mm')
    return out

def stl_tris(path):
    tris = []; cur = []
    for line in open(path):
        t = line.split()
        if t and t[0] == 'vertex':
            cur.append([float(v) for v in t[1:4]])
            if len(cur) == 3: tris.append(cur); cur = []
    return tris

def case_model(name='coconano_case_assembled', lift=0.0, col=(0.80, 0.80, 0.77)):
    """../coconano_case/<name>.stl as one model on a footprint at the board's
    origin, raised by lift mm.  Case coords: Y = board height - y, Z up from
    the case's underside; footprint coords: y south, z up from the board's
    top."""
    import json
    case = os.path.join(HERE, '..', 'coconano_case')
    stl = os.path.join(case, name + '.stl')
    if not os.path.exists(stl):
        return None
    zt = json.load(open(os.path.join(case, 'coconano_case.json')))['board_top']
    bh = 100.0
    m = Model(); pts = []; faces = []
    for tri in stl_tris(stl):
        i = len(pts)
        pts += [(x, bh - y, z - zt + lift) for x, y, z in tri]
        faces.append((i, i + 1, i + 2))
    m.mesh(pts, faces, col, 0.15)
    return m.write(name + ('_lift' if lift else ''))

def attach(b, paths):
    for fp in b.GetFootprints():
        name = str(fp.GetFPID().GetLibItemName())
        if name in paths:
            m = pcbnew.FP_3DMODEL(); m.m_Filename = paths[name]
            fp.Models().push_back(m)

def render(board, name, rot, zoom=1.0, w=2000, h=1500, extra=()):
    out = os.path.join(OUT, name + '.png')
    cmd = ['kicad-cli', 'pcb', 'render', '-o', out, '-w', str(w), '-h', str(h),
           '--quality', 'high', '--perspective', '--background', 'opaque',
           '--rotate', rot, '--zoom', str(zoom)] + list(extra) + [board]
    r = subprocess.run(cmd, capture_output=True, text=True)
    ok = r.returncode == 0 and os.path.exists(out)
    print('  %-28s %s' % (name + '.png', 'ok' if ok else 'FAILED ' + r.stderr[-300:]), flush=True)

def main():
    paths = models()
    b = pcbnew.LoadBoard('coconano_pcb.kicad_pcb')
    attach(b, paths)
    pcbnew.SaveBoard('coconano_pcb_3d.kicad_pcb', b)
    open('coconano_pcb_3d.kicad_pro', 'w').write(open('coconano_pcb.kicad_pro').read())
    case = case_model()
    if case:
        fp = pcbnew.FOOTPRINT(b); fp.SetReference('CASE'); fp.Reference().SetVisible(False)
        fp.Value().SetVisible(False); fp.SetPosition(pcbnew.VECTOR2I(0, 0))
        m = pcbnew.FP_3DMODEL(); m.m_Filename = case; fp.Models().push_back(m)
        b.Add(fp)
        pcbnew.SaveBoard('coconano_pcb_case_3d.kicad_pcb', b)
        open('coconano_pcb_case_3d.kicad_pro', 'w').write(open('coconano_pcb.kicad_pro').read())
    # the lid: on (closed), and lifted 35 mm off (exploded)
    lids = {}
    for tag, lift in (('closed', 0.0), ('exploded', 35.0)):
        lm = case and case_model('coconano_lid_assembled', lift, (0.72, 0.74, 0.80))
        if lm:
            fp = pcbnew.FOOTPRINT(b); fp.SetReference('LID'); fp.Reference().SetVisible(False)
            fp.Value().SetVisible(False); fp.SetPosition(pcbnew.VECTOR2I(0, 0))
            m = pcbnew.FP_3DMODEL(); m.m_Filename = lm; fp.Models().push_back(m)
            b.Add(fp)
            lids[tag] = 'coconano_pcb_case_%s_3d.kicad_pcb' % tag
            pcbnew.SaveBoard(lids[tag], b)
            open(lids[tag].replace('.kicad_pcb', '.kicad_pro'), 'w').write(open('coconano_pcb.kicad_pro').read())
            b.Remove(fp)
    print('rendering into', OUT)
    # --rotate is x,y,z in degrees: x tilts the board toward the viewer, z
    # turns it.  0 = looking down with the rear edge at the top.
    render('coconano_pcb.kicad_pcb', 'pcb_bare_top', '0,0,0', 0.75)
    render('coconano_pcb.kicad_pcb', 'pcb_bare_bottom', '0,0,0', 0.75, extra=('--side', 'bottom'))
    render('coconano_pcb_3d.kicad_pcb', 'populated_top', '0,0,0', 0.75)
    render('coconano_pcb_3d.kicad_pcb', 'populated_front', '-55,0,-20', 0.8)
    render('coconano_pcb_3d.kicad_pcb', 'populated_rear', '-55,0,160', 0.8)
    render('coconano_pcb_3d.kicad_pcb', 'populated_right', '-60,0,-100', 0.8)
    render('coconano_pcb_3d.kicad_pcb', 'populated_left', '-60,0,100', 0.8)
    if case:
        render('coconano_pcb_case_3d.kicad_pcb', 'case_front', '-55,0,-25', 0.75)
        render('coconano_pcb_case_3d.kicad_pcb', 'case_rear', '-55,0,160', 0.75)
        render('coconano_pcb_case_3d.kicad_pcb', 'case_right', '-60,0,-100', 0.75)
        render('coconano_pcb_case_3d.kicad_pcb', 'case_left', '-60,0,100', 0.75)
        render('coconano_pcb_case_3d.kicad_pcb', 'case_rear_left', '-65,0,200', 0.75)
        render('coconano_pcb_case_3d.kicad_pcb', 'case_top', '0,0,0', 0.7)
    if 'closed' in lids:
        render(lids['closed'], 'closed_front', '-55,0,-25', 0.75)
        render(lids['closed'], 'closed_rear', '-55,0,160', 0.75)
        render(lids['closed'], 'closed_right', '-60,0,-100', 0.75)
        render(lids['closed'], 'closed_left', '-60,0,100', 0.75)
        render(lids['exploded'], 'exploded_rear', '-50,0,150', 0.6)

def manual(icon=False):
    """The manuals' pictures: transparent, cropped, into docs/img/.  With
    icon, only the SD card program's icon."""
    from PIL import Image
    IMG = os.path.join(HERE, '..', '..', 'docs', 'img')
    paths = models()
    case = case_model()
    if not case:
        sys.exit('needs ../coconano_case/coconano_case_assembled.stl: run gen_coconano_case.py first')
    boards = {}
    looks = (('board', None), ('cover', (0.0, 0.22)), ('closed', (0.0, 1.0)),
             ('exploded', (38.0, 1.0)))
    for tag, lid in looks:
        if icon and tag != 'closed':
            continue
        b = pcbnew.LoadBoard('coconano_pcb.kicad_pcb')
        attach(b, paths)
        if tag != 'board':
            fp = pcbnew.FOOTPRINT(b); fp.SetReference('CASE'); fp.Reference().SetVisible(False)
            fp.Value().SetVisible(False); fp.SetPosition(pcbnew.VECTOR2I(0, 0))
            m = pcbnew.FP_3DMODEL(); m.m_Filename = case; fp.Models().push_back(m)
            b.Add(fp)
            lm = case_model('coconano_lid_assembled', lid[0], (0.72, 0.74, 0.80))
            fp = pcbnew.FOOTPRINT(b); fp.SetReference('LID'); fp.Reference().SetVisible(False)
            fp.Value().SetVisible(False); fp.SetPosition(pcbnew.VECTOR2I(0, 0))
            m = pcbnew.FP_3DMODEL(); m.m_Filename = lm; m.m_Opacity = lid[1]
            fp.Models().push_back(m)
            b.Add(fp)
        name = 'manual_%s_3d.kicad_pcb' % tag
        pcbnew.SaveBoard(name, b)
        open(name.replace('.kicad_pcb', '.kicad_pro'), 'w').write(open('coconano_pcb.kicad_pro').read())
        boards[tag] = name
    shots = (('board', 'board_3d_angle', '-50,0,-25', 0.62),
             ('cover', 'case_3d_cover', '-50,0,-25', 0.7),
             ('closed', 'case_3d_closed', '-55,0,160', 0.7),
             ('exploded', 'case_3d_exploded', '-50,0,150', 0.55))
    if icon:
        # from the front left, a little higher than the manual's views, so
        # the case reads as a box at 32 pixels too
        shots = (('closed', 'case_icon', '-50,0,-30', 0.7),)
    for tag, name, rot, zoom in shots:
        raw = os.path.join(OUT, 'raw_' + name + '.png')
        cmd = ['kicad-cli', 'pcb', 'render', '-o', raw, '-w', '2400', '-h', '1800',
               '--quality', 'high', '--perspective', '--background', 'transparent',
               '--rotate', rot, '--zoom', str(zoom), boards[tag]]
        r = subprocess.run(cmd, capture_output=True, text=True)
        if r.returncode or not os.path.exists(raw):
            sys.exit('render %s failed: %s' % (name, r.stderr[-300:]))
        im = Image.open(raw).convert('RGBA')
        # the renderer's soft floor shadow is near-black at low alpha: drop it
        px = im.load()
        w, h = im.size
        for y in range(h):
            for x in range(w):
                r_, g_, b_, a_ = px[x, y]
                if a_ < 150 and r_ < 14 and g_ < 14 and b_ < 14:
                    px[x, y] = (0, 0, 0, 0)
        box = im.getchannel('A').point(lambda a: 255 if a > 24 else 0).getbbox()
        m = 24
        box = (max(0, box[0] - m), max(0, box[1] - m), min(w, box[2] + m), min(h, box[3] + m))
        out = os.path.join(IMG, name + '.png')
        im = im.crop(box)
        if name == 'case_icon':
            # centred on a square, then down to icon size
            side = int(max(im.size) * 1.04)
            sq = Image.new('RGBA', (side, side), (0, 0, 0, 0))
            sq.paste(im, ((side - im.size[0]) // 2, (side - im.size[1]) // 2))
            im = sq.resize((256, 256), Image.LANCZOS)
            box = (0, 0, 256, 256)
            im.save(os.path.join(HERE, '..', '..', 'sdcard', 'icon.png'), optimize=True)
        im.save(out, optimize=True)
        os.remove(raw)
        print('  %-24s %d x %d' % (name + '.png', box[2] - box[0], box[3] - box[1]), flush=True)
    for name in boards.values():
        for ext in ('.kicad_pcb', '.kicad_pro', '.kicad_prl'):
            if os.path.exists(name.replace('.kicad_pcb', ext)):
                os.remove(name.replace('.kicad_pcb', ext))

if __name__ == '__main__':
    if sys.argv[1:] == ['manual']:
        manual()
    elif sys.argv[1:] == ['icon']:
        manual(icon=True)
    else:
        main()
