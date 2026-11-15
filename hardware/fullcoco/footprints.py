"""Write the footprints the Full CoCo board needs into footprints.pretty.

KiCad's stock footprint library is not installed on the build machine, so
every footprint is generated here from its data-sheet dimensions (or copied
from the CoCo Nano board, which already proved them: the DIN socket, the
PJ-307 jack and the Tang Nano).  All of them are through-hole.

    python3 footprints.py
"""
import os

HERE = os.path.dirname(os.path.abspath(__file__))
LIB = os.path.join(HERE, 'footprints.pretty')

def _num(v):
    return ('%.4f' % v).rstrip('0').rstrip('.')

class FP:
    def __init__(self, name, descr):
        self.name = name
        self.items = []
        self.descr = descr

    def pad(self, num, x, y, size, drill, shape='circle'):
        if isinstance(size, (int, float)): size = (size, size)
        self.items.append(
            '  (pad "%s" thru_hole %s (at %s %s) (size %s %s) (drill %s) (layers "*.Cu" "*.Mask"))'
            % (num, shape, _num(x), _num(y), _num(size[0]), _num(size[1]), _num(drill)))

    def npth(self, x, y, d):
        self.items.append(
            '  (pad "" np_thru_hole circle (at %s %s) (size %s %s) (drill %s) (layers "*.Cu" "*.Mask"))'
            % (_num(x), _num(y), _num(d), _num(d), _num(d)))

    def line(self, x0, y0, x1, y1, layer, w=0.12):
        self.items.append(
            '  (fp_line (start %s %s) (end %s %s) (stroke (width %s) (type solid)) (layer "%s"))'
            % (_num(x0), _num(y0), _num(x1), _num(y1), _num(w), layer))

    def rect(self, x0, y0, x1, y1, layer, w=0.12):
        self.line(x0, y0, x1, y0, layer, w); self.line(x1, y0, x1, y1, layer, w)
        self.line(x1, y1, x0, y1, layer, w); self.line(x0, y1, x0, y0, layer, w)

    def circle(self, x, y, r, layer, w=0.12):
        self.items.append(
            '  (fp_circle (center %s %s) (end %s %s) (stroke (width %s) (type solid)) (fill none) (layer "%s"))'
            % (_num(x), _num(y), _num(x + r), _num(y), _num(w), layer))

    def text(self, s, x, y, layer, size=0.8):
        self.items.append(
            '  (fp_text user "%s" (at %s %s 0) (layer "%s") (effects (font (size %s %s) (thickness %s))))'
            % (s, _num(x), _num(y), layer, _num(size), _num(size), _num(size * 0.15)))

    def write(self, ref_y=-3.0, val_y=3.0):
        s = ['(footprint "%s"' % self.name,
             '  (version 20240108) (generator "fullcoco") (layer "F.Cu")',
             '  (descr "%s")' % self.descr,
             '  (attr through_hole)',
             '  (property "Reference" "REF**" (at 0 %s 0) (layer "F.SilkS") (effects (font (size 1 1) (thickness 0.15))))' % _num(ref_y),
             '  (property "Value" "%s" (at 0 %s 0) (layer "F.Fab") (effects (font (size 1 1) (thickness 0.15))))' % (self.name, _num(val_y))]
        s += self.items
        s.append(')')
        open(os.path.join(LIB, self.name + '.kicad_mod'), 'w').write('\n'.join(s) + '\n')

# --- Cherry MX (and clones), PCB mount, 5-pin ------------------------------
# Cherry's drilling plan: 4.0 mm centre post, 1.7 mm locating pegs at +-5.08,
# contacts at (-3.81, -2.54) and (2.54, -5.08), 1.5 mm drill.  Stabiliser
# holes (Cherry PCB-mount): 3.05 mm at y -6.985 and 3.99 mm at y +8.255,
# +-11.938 mm for 2-2.75u, +-50 mm for 6.25u.  The courtyard is the switch
# body (14 mm) plus margin, so neighbouring keys do not report as overlapping.
def mx(w):
    from layout import stab_span, U
    name = 'SW_MX_%su' % (('%.2f' % w).rstrip('0').rstrip('.'))
    f = FP(name, 'Cherry MX compatible key switch, PCB mount (5-pin), %su keycap' % w)
    f.pad('1', -3.81, -2.54, 2.2, 1.5)
    f.pad('2', 2.54, -5.08, 2.2, 1.5)
    f.npth(0, 0, 4.0)
    f.npth(-5.08, 0, 1.7); f.npth(5.08, 0, 1.7)
    d = stab_span(w)
    if d:
        for sx in (-d, d):
            f.npth(sx, -6.985, 3.05)
            f.npth(sx, 8.255, 3.99)
    # switch body corners on the silkscreen, the keycap on Fab
    for sx in (-7, 7):
        for sy in (-7, 7):
            f.line(sx, sy, sx - 1.5 * (1 if sx > 0 else -1), sy, 'F.SilkS')
            f.line(sx, sy, sx, sy - 1.5 * (1 if sy > 0 else -1), 'F.SilkS')
    hw = w * U / 2
    f.rect(-hw, -U / 2, hw, U / 2, 'F.Fab', 0.1)
    f.rect(-7.25, -7.25, 7.25, 7.25, 'F.CrtYd', 0.05)
    f.write(ref_y=-6.0, val_y=6.0)
    return name

# --- 1N4148, DO-35, horizontal, 7.62 mm -------------------------------------
def diode():
    f = FP('D_DO35_P7.62mm', '1N4148 DO-35 axial diode, horizontal, 7.62 mm pitch; pad 1 (square) is the cathode')
    f.pad('1', 0, 0, 1.6, 0.8, 'rect')
    f.pad('2', 7.62, 0, 1.6, 0.8)
    f.rect(1.81, -0.95, 5.81, 0.95, 'F.SilkS')
    f.line(2.4, -0.95, 2.4, 0.95, 'F.SilkS', 0.3)       # cathode band
    f.rect(-1.05, -1.25, 8.67, 1.25, 'F.CrtYd', 0.05)
    f.write(ref_y=-2.0, val_y=2.0)

# --- DIP-16 in a socket, 7.62 mm rows ----------------------------------------
def dip16():
    f = FP('DIP-16_W7.62mm_Socket', 'DIP-16 in a turned-pin or stamped socket, 7.62 mm rows')
    for i in range(8):
        f.pad(str(i + 1), 0, i * 2.54, 1.6, 0.8, 'rect' if i == 0 else 'circle')
        f.pad(str(16 - i), 7.62, i * 2.54, 1.6, 0.8)
    f.rect(-1.27, -1.33, 8.89, 19.11, 'F.SilkS')
    f.line(2.81, -1.33, 4.81, -1.33, 'F.SilkS', 0.3)    # notch, pin-1 end
    f.rect(-1.6, -1.6, 9.22, 19.38, 'F.CrtYd', 0.05)
    f.write(ref_y=-2.5, val_y=20.5)

def cap_disc():
    f = FP('C_Disc_P5.00mm', 'ceramic disc / MLCC radial capacitor, 5.00 mm pitch')
    f.pad('1', 0, 0, 1.6, 0.8); f.pad('2', 5, 0, 1.6, 0.8)
    f.line(0.9, -1.25, 4.1, -1.25, 'F.SilkS'); f.line(0.9, 1.25, 4.1, 1.25, 'F.SilkS')
    f.rect(-1.05, -1.55, 6.05, 1.55, 'F.CrtYd', 0.05)
    f.write(ref_y=-2.4, val_y=2.4)

def cap_elec():
    f = FP('CP_Radial_D6.3mm_P2.50mm', 'electrolytic capacitor, 6.3 mm, 2.5 mm pitch; pad 1 (square) is +')
    f.pad('1', 0, 0, 1.6, 0.8, 'rect'); f.pad('2', 2.5, 0, 1.6, 0.8)
    f.circle(1.25, 0, 3.25, 'F.SilkS')
    f.text('+', -1.6, -2.2, 'F.SilkS')
    f.circle(1.25, 0, 3.45, 'F.CrtYd', 0.05)
    f.write(ref_y=-4.2, val_y=4.2)

def res():
    f = FP('R_Axial_P10.16mm', '1/4 W axial resistor, horizontal, 10.16 mm pitch')
    f.pad('1', 0, 0, 1.6, 0.8); f.pad('2', 10.16, 0, 1.6, 0.8)
    f.rect(1.93, -1.25, 8.23, 1.25, 'F.SilkS')
    f.line(1.0, 0, 1.93, 0, 'F.SilkS'); f.line(8.23, 0, 9.16, 0, 'F.SilkS')
    f.rect(-1.05, -1.5, 11.21, 1.5, 'F.CrtYd', 0.05)
    f.write(ref_y=-2.3, val_y=2.3)

def pico():
    # Raspberry Pi Pico on two 1x20 female headers.  Pin 1 top left, the
    # micro-USB at the top (-Y), overhanging the module by 1.3 mm; the
    # courtyard includes that overhang so "flush" puts the socket face at
    # the board edge.
    f = FP('RaspberryPi_Pico_THT', 'Raspberry Pi Pico on 1x20 female headers, micro-USB to -Y, pins 1-20 west, 21-40 east')
    for i in range(20):
        y = -24.13 + i * 2.54
        f.pad(str(i + 1), -8.89, y, 1.7, 1.0, 'rect' if i == 0 else 'circle')
        f.pad(str(40 - i), 8.89, y, 1.7, 1.0)
    f.rect(-10.5, -25.5, 10.5, 25.5, 'F.SilkS')
    f.text('micro-USB this end', 0, -23.0, 'F.SilkS')
    f.text('GP0', -6.0, -24.13, 'F.SilkS', 0.8)
    f.text('VBUS', 5.5, -24.13, 'F.SilkS', 0.8)
    f.rect(-10.75, -26.8, 10.75, 25.75, 'F.CrtYd', 0.05)
    f.write(ref_y=0, val_y=2)

def tact6():
    # 6 x 6 mm through-hole tactile switch.  The two pads in a row 6.5 mm
    # apart are joined inside the switch, so they share a number.
    f = FP('SW_PUSH_6mm', '6x6 mm THT tactile switch, 6.5 x 4.5 mm pins')
    f.pad('1', 0, 0, 2.0, 1.1); f.pad('1', 6.5, 0, 2.0, 1.1)
    f.pad('2', 0, 4.5, 2.0, 1.1); f.pad('2', 6.5, 4.5, 2.0, 1.1)
    f.line(1.3, -0.75, 5.2, -0.75, 'F.SilkS'); f.line(1.3, 5.25, 5.2, 5.25, 'F.SilkS')
    f.line(0.25, 1.3, 0.25, 3.2, 'F.SilkS'); f.line(6.25, 1.3, 6.25, 3.2, 'F.SilkS')
    f.circle(3.25, 2.25, 1.75, 'F.SilkS')
    f.rect(-1.25, -1.5, 7.75, 6.0, 'F.CrtYd', 0.05)
    f.write(ref_y=-2.5, val_y=7.0)

def header(n):
    f = FP('PinHeader_1x%02d_P2.54mm' % n, '1x%d 2.54 mm pin header' % n)
    for i in range(n):
        f.pad(str(i + 1), 0, i * 2.54, 1.7, 1.0, 'rect' if i == 0 else 'circle')
    f.rect(-1.33, -1.33, 1.33, (n - 1) * 2.54 + 1.33, 'F.SilkS')
    f.rect(-1.8, -1.8, 1.8, (n - 1) * 2.54 + 1.8, 'F.CrtYd', 0.05)
    f.write(ref_y=-2.6, val_y=(n - 1) * 2.54 + 2.6)

def sd_module():
    # A 6-pin SPI microSD module plugged in flat: the header at its west end,
    # the module over the board to the east, card slot at the east end.
    from layout import SD_MOD_L, SD_MOD_W, SD_HDR_IN
    f = FP('SD_Module_SPI_6pin', 'SPI microSD module (GND VCC MISO MOSI SCK CS) on a 1x6 female header, card slot to +X')
    for i, n in enumerate(['GND', 'VCC', 'MISO', 'MOSI', 'SCK', 'CS']):
        f.pad(str(i + 1), 0, i * 2.54, 1.7, 1.0, 'rect' if i == 0 else 'circle')
        f.text(n, 6.6, i * 2.54, 'F.SilkS')
    x0 = -SD_HDR_IN; x1 = x0 + SD_MOD_L; yc = 2.5 * 2.54
    y0 = yc - SD_MOD_W / 2; y1 = yc + SD_MOD_W / 2
    f.rect(x0 + 6.5, y0 + 0.5, x1 - 0.5, y1 - 0.5, 'F.SilkS')
    f.text('SD CARD MODULE', (x0 + x1) / 2 + 6, yc, 'F.SilkS', 1.2)
    f.text('card ->', x1 - 6, y1 - 2.0, 'F.SilkS', 1.0)
    f.rect(x0, y0, x1, y1, 'F.CrtYd', 0.05)
    f.write(ref_y=y0 - 1.5, val_y=y1 + 1.5)

def mhole():
    f = FP('MountingHole_3.2mm_M3_Pad', 'M3 mounting hole, plated, 6 mm pad on GND')
    f.pad('1', 0, 0, 6.0, 3.2)
    f.circle(0, 0, 3.2, 'F.CrtYd', 0.05)
    f.write(ref_y=-4.0, val_y=4.0)

def main():
    import sys
    sys.path.insert(0, HERE)
    from layout import ROWS
    widths = sorted({k[1] for _, r in ROWS for k in r})
    names = [mx(w) for w in widths]
    diode(); dip16(); cap_disc(); cap_elec(); res(); pico(); tact6()
    header(2); sd_module(); mhole()
    print('wrote', ', '.join(names), 'and 9 others into', LIB)

if __name__ == '__main__':
    main()
