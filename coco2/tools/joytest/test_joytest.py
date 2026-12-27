#!/usr/bin/env python3
"""test_joytest.py -- JOYTEST.DSK run in cocomini on Microsoft's Disk
Extended Color BASIC: the sticks moved and the buttons pressed from here, and
the CoCo's text screen read back.

    python3 tools/joytest/test_joytest.py

Needs nanobasic/tools/cocomini and your own ROMs in nanobasic/build (ref16k.rom,
disk11.rom), as the games' tests do.
"""
import os
import struct
import subprocess
import sys
import threading
import time
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
B = os.path.join(HERE, "..", "..", "nanobasic")
sys.path.insert(0, HERE)
import make_joytest  # noqa: E402

FRAME = 320 * 240 * 3
FIELD, DOT, HELD = make_joytest.FIELD, make_joytest.DOT, make_joytest.HELD
fails = []


def check(ok, what):
    print(("  ok   " if ok else "  FAIL ") + what)
    if not ok:
        fails.append(what)


class CoCo:
    def __init__(self, dsk, run="JOYTEST", extra=()):
        """extra: more cocomini options -- -X for the extended memory,
        -A "COMMAND" to pipe the sound out."""
        args = [os.path.join(B, "tools", "cocomini"), "-G",
                os.path.join(HERE, "..", "..", "src", "video", "charrom.hex"),
                "-u", "-c", os.path.join(B, "build", "disk11.rom"), "-D", dsk,
                "-k", 'RUN"%s"\\r' % run] + list(extra) + [os.path.join(B, "build", "ref16k.rom")]
        self.p = subprocess.Popen(args, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                  stderr=subprocess.PIPE, bufsize=0)
        self.dumps = []
        threading.Thread(target=self._err, daemon=True).start()

    def _err(self):
        for line in self.p.stderr:
            line = line.decode(errors="replace").strip()
            if line.startswith("d "):
                self.dumps.append(line)

    def send(self, line):
        self.p.stdin.write((line + "\n").encode())

    def step(self, n=1):
        for _ in range(n):
            buf = b""
            while len(buf) < FRAME:
                c = self.p.stdout.read(FRAME - len(buf))
                if not c:
                    raise EOFError("cocomini stopped")
                buf += c
            self.last = buf

    def picture(self, path):
        """The frame just shown, as a PNG at twice the size."""
        rows = b""
        for y in range(240):
            line = self.last[y * 960:(y + 1) * 960]
            rows += (b"\0" + b"".join(line[x:x + 3] * 2 for x in range(0, 960, 3))) * 2
        with open(path, "wb") as f:
            f.write(b"\x89PNG\r\n\x1a\n")
            for tag, data in ((b"IHDR", struct.pack(">IIBBBBB", 640, 480, 8, 2, 0, 0, 0)),
                              (b"IDAT", zlib.compress(rows, 9)), (b"IEND", b"")):
                f.write(struct.pack(">I", len(data)) + tag + data +
                        struct.pack(">I", zlib.crc32(tag + data)))

    def mem(self, addr, n):
        out = b""
        for k in range(0, n, 256):
            before = len(self.dumps)
            self.send("d %x %x" % (addr + k, min(256, n - k)))
            self.step(1)
            for _ in range(300):
                if len(self.dumps) > before:
                    break
                time.sleep(0.01)
            out += bytes(int(v, 16) for v in self.dumps[-1].split(":")[1].split())
        return out

    def screen(self):
        return self.mem(0x0400, 512)

    def close(self):
        self.p.kill()


def text(scr, row, col, n):
    """What a row of the text screen says, as ASCII.  BASIC stores @, A-Z
    and [\\]^_ as $40-$5F and space, digits and punctuation $20-$3F as
    $60-$7F (the VDG's normal, not inverse, video); anything else is '?'."""
    out = ""
    for c in scr[row * 32 + col: row * 32 + col + n]:
        out += chr(c) if 0x40 <= c < 0x60 else chr(c - 0x40) if 0x60 <= c < 0x80 else "?"
    return out


def dot(scr, port):
    """Where the port's dot is in its box: (row 0-7, col 0-13, colour block)."""
    base = 1 + 16 * port
    for r in range(8):
        for c in range(14):
            v = scr[(3 + r) * 32 + base + c]
            if v in (DOT, HELD):
                return r, c, v
    return None


def settle(cc, frames=60):
    cc.step(frames)
    return cc.screen()


def main():
    dsk, _ = make_joytest.build()
    cc = CoCo(dsk)
    try:
        for _ in range(60):
            cc.step(30)
            if text(cc.screen(), 0, 2, 24) == "COCO2 NANO JOYSTICK TEST":
                break
        scr = cc.screen()
        check(text(scr, 0, 2, 24) == "COCO2 NANO JOYSTICK TEST", "the program loads and runs off the disk")
        check(text(scr, 1, 1, 12) == "RIGHT  (JK1)" and text(scr, 1, 17, 12) == "LEFT   (JK2)",
              "a box for each port")
        scr = settle(cc)
        boxes = all(scr[(3 + r) * 32 + 1 + 16 * p + c] in (FIELD, DOT, HELD)
                    for p in (0, 1) for r in range(8) for c in range(14))
        check(boxes, "both boxes drawn, 14 x 8")

        print("sticks centred (cocomini starts them at 32)")
        scr = settle(cc)
        check(text(scr, 12, 1, 10) == "X 32  Y 32" and text(scr, 12, 17, 10) == "X 32  Y 32",
              "both read X 32 Y 32 (%r %r)" % (text(scr, 12, 1, 10), text(scr, 12, 17, 10)))
        check(dot(scr, 0) == (4, 7, DOT) and dot(scr, 1) == (4, 7, DOT),
              "both dots in the middle of their boxes (%s %s)" % (dot(scr, 0), dot(scr, 1)))

        print("the right stick to the top left, the left stick to the bottom right")
        for a, v in ((0, 0), (1, 0), (2, 63), (3, 63)):
            cc.send("j %d %d" % (a, v))
        t0 = time.time()
        n = 0
        while n < 300:
            cc.step(5); n += 5
            s2 = cc.screen()
            if text(s2, 12, 1, 10) == "X  0  Y  0" and text(s2, 12, 17, 10) == "X 63  Y 63":
                break
        check(n < 120, "both ports shown moved within %d frames (%.1f s of the CoCo's time)" % (n, n / 60))
        scr = settle(cc)
        check(text(scr, 12, 1, 10) == "X  0  Y  0", "right: X 0 Y 0 (%r)" % text(scr, 12, 1, 10))
        check(text(scr, 12, 17, 10) == "X 63  Y 63", "left: X 63 Y 63 (%r)" % text(scr, 12, 17, 10))
        check(dot(scr, 0) == (0, 0, DOT) and dot(scr, 1) == (7, 13, DOT),
              "the dots in those corners (%s %s)" % (dot(scr, 0), dot(scr, 1)))
        check(text(scr, 13, 1, 11) == "X0-32 Y0-32",
              "right: lowest and highest so far, 0 and the centre it started at (%r)" % text(scr, 13, 1, 11))
        check(text(scr, 13, 17, 13) == "X32-63 Y32-63",
              "left: lowest and highest so far, the centre and 63 (%r)" % text(scr, 13, 17, 13))

        print("the fire buttons")
        check(text(scr, 14, 1, 13) == "FIRE UP     0" and text(scr, 14, 17, 13) == "FIRE UP     0",
              "both UP, no presses (%r %r)" % (text(scr, 14, 1, 13), text(scr, 14, 17, 13)))
        cc.send("b 0 1")                                    # the right port's held
        scr = settle(cc)
        check(text(scr, 14, 1, 13) == "FIRE DOWN   1", "right held: DOWN, one press (%r)" % text(scr, 14, 1, 13))
        check(dot(scr, 0) == (0, 0, HELD), "and its dot white (%s)" % (dot(scr, 0),))
        cc.picture(os.path.join(HERE, "joytest_screen.png"))
        check(scr[448] == 0x80 and scr[480] == 0x80, "nothing runs off the end of a row (%02X %02X)"
              % (scr[448], scr[480]))
        check(text(scr, 14, 17, 13) == "FIRE UP     0", "the left one still UP")
        cc.send("b 0 0")
        for _ in range(2):                                  # two presses of the left
            cc.send("b 1 1"); cc.step(40); cc.send("b 1 0"); cc.step(40)
        scr = settle(cc)
        check(text(scr, 14, 1, 13) == "FIRE UP     1", "right let go: UP, still one (%r)" % text(scr, 14, 1, 13))
        check(text(scr, 14, 17, 13) == "FIRE UP     2", "left pressed twice: two (%r)" % text(scr, 14, 17, 13))
        check(dot(scr, 0) == (0, 0, DOT), "the right dot red again")

        print("CLEAR starts the lowest/highest and the counts again")
        cc.send("k 1 6 1"); cc.step(50); cc.send("k 1 6 0")  # CLEAR: column 1, row 6
        scr = settle(cc)
        check(text(scr, 14, 17, 13) == "FIRE UP     0" and text(scr, 13, 1, 11) == "X0-0 Y0-0  ",
              "counts 0, the range only where the stick is (%r %r)" % (text(scr, 14, 17, 13), text(scr, 13, 1, 11)))
    finally:
        cc.close()
    print("\n" + ("ALL PASSED" if not fails else "%d FAILED" % len(fails)))
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())
