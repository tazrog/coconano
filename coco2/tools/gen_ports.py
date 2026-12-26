#!/usr/bin/env python3
"""The labelled pictures of the case's connectors for the manuals:

    docs/img/ports_back.png   the back panel   (from renders/closed_rear.png)
    docs/img/ports_side.png   the right side   (from renders/closed_right.png)

The renders are hardware/coconano_pcb/render.py's; the numbers are the ones in
the tables beside the pictures.  Run by hand when the case or its renders
change:  python3 tools/gen_ports.py   (needs chromium)
"""
import os
import shutil
import subprocess
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
TOP = os.path.join(HERE, "..", "..")
REN = os.path.join(TOP, "hardware", "coconano_pcb", "renders")
IMG = os.path.join(TOP, "docs", "img")

# name: (render, x, y, w, h of the part shown,
#        [(number, label, the port x, y, the label's x, y)])
PICS = {
    "ports_back": ("closed_rear.png", 0, 560, 1992, 928, [
        (1, "JOY RIGHT", 267, 905, 205, 640),
        (2, "JOY LEFT", 579, 985, 560, 640),
        (3, "HDMI", 920, 1030, 890, 640),
        (4, "DISPLAY", 917, 1165, 640, 1420),
        (5, "KEYBOARD", 1305, 1155, 1240, 640),
        (6, "POWER", 1603, 1376, 1680, 640)]),
    "ports_side": ("closed_right.png", 0, 640, 1992, 720, [
        (7, "microSD", 440, 1020, 560, 1270),
        (8, "PHONES", 1206, 1125, 1420, 710)]),
}


def svg(render, x, y, w, h, ports):
    out = ['<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" '
           'viewBox="%d %d %d %d">' % (w, h, x, y, w, h),
           '<image href="%s" x="0" y="0" width="1992" height="1488"/>' % render]
    for n, label, px, py, lx, ly in ports:
        out.append('<line x1="%d" y1="%d" x2="%d" y2="%d" stroke="#fff" stroke-width="13"/>'
                   '<line x1="%d" y1="%d" x2="%d" y2="%d" stroke="#d8262e" stroke-width="6"/>'
                   '<circle cx="%d" cy="%d" r="13" fill="#d8262e" stroke="#fff" stroke-width="5"/>'
                   % ((px, py, lx, ly) * 2 + (px, py)))
    for n, label, px, py, lx, ly in ports:
        wide = 106 + 29 * len(label)
        out.append('<rect x="%d" y="%d" width="%d" height="76" rx="38" fill="#fff" '
                   'stroke="#1c1a17" stroke-width="5"/>' % (lx - wide / 2, ly - 38, wide))
        out.append('<circle cx="%d" cy="%d" r="31" fill="#d8262e"/>' % (lx - wide / 2 + 40, ly))
        font = 'font-family="Fira Sans, sans-serif" font-weight="800"'
        out.append('<text x="%d" y="%d" %s font-size="42" fill="#fff" text-anchor="middle">%d</text>'
                   % (lx - wide / 2 + 40, ly + 15, font, n))
        out.append('<text x="%d" y="%d" %s font-size="40" fill="#1c1a17">%s</text>'
                   % (lx - wide / 2 + 82, ly + 14, font, label))
    return "\n".join(out + ["</svg>"])


def main():
    for name, (render, x, y, w, h, ports) in PICS.items():
        with tempfile.TemporaryDirectory(dir=IMG) as d:
            shutil.copy(os.path.join(REN, render), d)
            page = os.path.join(d, "p.html")
            with open(page, "w") as f:
                f.write('<body style="margin:0">' + svg(render, x, y, w, h, ports))
            out = os.path.join(IMG, name + ".png")
            subprocess.run(["chromium", "--headless", "--no-sandbox", "--disable-gpu",
                            "--hide-scrollbars", "--window-size=%d,%d" % (w, h),
                            "--screenshot=" + out, "file://" + page],
                           check=True, stderr=subprocess.DEVNULL)
            print("wrote docs/img/%s.png (%d bytes)" % (name, os.path.getsize(out)))


if __name__ == "__main__":
    main()
