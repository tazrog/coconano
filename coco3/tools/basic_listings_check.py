#!/usr/bin/env python3
"""Type every BASIC listing in the manual into the REAL ROMs and run it.

    python3 tools/basic_listings_check.py            # every program
    python3 tools/basic_listings_check.py guess      # one of them

The manual's programming part prints BASIC programs, and a listing in a manual
that gives ?SN ERROR is worse than no listing at all.  So each one is typed,
key by key -- SHIFT included -- into Color BASIC 1.3, Extended Color BASIC 1.1
and Disk Extended Color BASIC 1.1 running on sim/coco_tb.py's 6809, against a
blank disk, and the screen is read back.  A program passes if the text it is
supposed to print appears and no ERROR does.

The ROMs are yours, not the project's: this looks for them in ../../roms, the
same place sim/coco_tb.py does, and stops if they are not there.

The programs themselves live in LISTINGS below, and the manual's builder takes
them from here -- so what is printed is exactly what was run.
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "sim"))

# Each listing: name -> (program lines, [(what to type after RUN, ...)],
#                        text that must appear on screen)
# A reply of None means "press BREAK" -- for a program that runs for ever;
# ("key", "Q") presses one key with no ENTER after it, for INKEY$; and
# ("wait", n) just lets the program run n more instructions.
LISTINGS = {
    "hello": ([
        '10 CLS',
        '20 PRINT "HELLO, I AM A COCO2 NANO"',
        '30 GOTO 20',
    ], [None], ["HELLO, I AM A COCO2 NANO", "BREAK IN 20"]),

    "name": ([
        '10 CLS',
        '20 INPUT "WHAT IS YOUR NAME";N$',
        '30 PRINT "HELLO, ";N$',
        '40 INPUT "HOW OLD ARE YOU";A',
        '50 PRINT "IN TEN YEARS YOU WILL BE";A+10',
    ], ["SAM", "12"], ["HELLO, SAM", "IN TEN YEARS YOU WILL BE 22"]),

    "squares": ([
        '10 FOR I=1 TO 10',
        '20 PRINT I,I*I',
        '30 NEXT I',
    ], [], [" 10", "100"]),

    "guess": ([
        '10 CLS',
        '20 PRINT "PRESS ANY KEY TO START"',
        '30 N=RND(100):IF INKEY$="" THEN 30',
        '40 T=0',
        '50 INPUT "GUESS MY NUMBER, 1 TO 100";G',
        '60 T=T+1',
        '70 IF G<N THEN PRINT "TOO LOW":GOTO 50',
        '80 IF G>N THEN PRINT "TOO HIGH":GOTO 50',
        '90 PRINT "RIGHT IN";T;"TRIES!"',
        '100 SOUND 200,5',
    ], [("wait", 700_000), ("key", " "), "50", "25", "75"], ["PRESS ANY KEY", "TOO"]),

    "bands": ([
        '10 CLS 0',
        '20 FOR C=1 TO 8',
        '30 FOR Y=C*4-4 TO C*4-1',
        '40 FOR X=0 TO 63',
        '50 SET(X,Y,C)',
        '60 NEXT X,Y,C',
        '70 GOTO 70',
    ], [("wait", 14_000_000), None], ["BREAK IN 70"]),

    "scale": ([
        '10 FOR T=1 TO 241 STEP 20',
        '20 SOUND T,2',
        '30 NEXT T',
        '40 PRINT "DONE"',
    ], [], ["DONE"]),

    "keys": ([
        '10 CLS',
        '20 PRINT @0,"PRESS A KEY - BREAK TO STOP"',
        '30 K$=INKEY$',
        '40 IF K$="" THEN 30',
        '50 PRINT @64,"YOU PRESSED ";K$',
        '60 GOTO 30',
    ], [("key", "Q")], ["PRESS A KEY", "YOU PRESSED Q"]),

    "sketch": ([
        '10 CLS 0',
        '20 X=JOYSTK(0):Y=JOYSTK(1)',
        '30 SET(X,Y/2,3)',
        '40 IF (PEEK(65280) AND 1)=0 THEN CLS 0',
        '50 GOTO 20',
    ], [None], ["BREAK IN"]),

    "lines": ([
        '10 PMODE 4,1',
        '20 PCLS',
        '30 SCREEN 1,1',
        '40 LINE(0,0)-(255,191),PSET',
        '50 LINE(0,191)-(255,0),PSET',
        '60 CIRCLE(128,96),60',
        '70 CIRCLE(128,96),30',
        '80 GOTO 80',
    ], [None], ["BREAK IN 80"]),

    "box": ([
        '10 PMODE 3,1',
        '20 PCLS',
        '30 SCREEN 1,0',
        '40 DRAW "BM128,96;C3;U40;R40;D40;L40"',
        '50 PAINT(140,80),4,3',
        '60 GOTO 60',
    ], [None], ["BREAK IN 60"]),

    "tune": ([
        '10 PLAY "T4;O3;L4;CCGGAA;L2;G"',
        '20 PLAY "L4;FFEEDD;L2;C"',
        '30 PRINT "TWINKLE, TWINKLE"',
    ], [], ["TWINKLE, TWINKLE"]),

    "disk": ([
        '10 OPEN "O",#1,"NAMES/DAT"',
        '20 PRINT #1,"ALICE"',
        '30 PRINT #1,"BOB"',
        '40 CLOSE #1',
        '50 OPEN "I",#1,"NAMES/DAT"',
        '60 IF EOF(1) THEN 90',
        '70 INPUT #1,N$:PRINT N$',
        '80 GOTO 60',
        '90 CLOSE #1',
    ], [], ["ALICE", "BOB"]),
}

# Direct commands the disk section shows, run in order against the blank disk
# after the "disk" program has left NAMES/DAT on it.
DISK_COMMANDS = [
    ('PRINT 2+2', [" 4"]),
    ('PRINT "HELLO"', ["HELLO"]),
    ('CLS 3', []),
    ('NEW', []),
    ('10 PRINT "HELLO FROM DISK"', []),
    ('SAVE "HELLO"', []),
    ('DIR', ["HELLO", "BAS"]),
    ('NEW', []),
    ('RUN "HELLO"', ["HELLO FROM DISK"]),
    ('PRINT FREE(0)', []),
    ('RENAME "HELLO/BAS" TO "HI/BAS"', []),
    ('DIR', ["HI", "NAMES"]),
    ('KILL "HI/BAS"', []),
    ('DIR', ["NAMES"]),
]


class Session:
    """A booted machine with a keyboard: type, step, read the screen."""

    def __init__(self, dsk):
        import coco_tb as t
        t.CPU = t._load_cpu()
        self.t = t
        self.m = t.Machine(dsk)
        self.cpu = t.CPU(self.m, t.Cfg())
        self.m.cpu = self.cpu
        self.cpu.reset()
        self.m.ram[0x71] = 0x00
        # Writes on.  sim/coco_tb.py defaults them off, with a note that this
        # "matches the shipped FDC" -- it no longer does: fdc1793.v accepts
        # write-sector and hands the sector to sd_store (secw_req/secw_ack),
        # and nothing in it raises write-protect any more.
        self.m.fdc.allow_write = True
        self.step(6_000_000)

    def step(self, n, keys=None):
        t, m, cpu = self.t, self.m, self.cpu
        if keys is not None:
            m.keys = keys
        last = cpu.cycles
        for _ in range(n):
            if not m.fdc.halt_req():
                cpu.get_and_call_next_op()
            elapsed = cpu.cycles - last
            last = cpu.cycles
            for _ in range(max(1, elapsed)):
                m.tick_video()
                m.fdc.tick()
                now = m.fdc.nmi_req()
                if now and not m.nmi_prev:
                    m.nmis += 1
                    m.nmi_pending = True
                m.nmi_prev = now
            if m.nmi_pending:
                m.nmi_pending = False
                t.nmi(cpu, m)
            elif m.pia1.irq and not cpu.F:
                m.firqs += 1
                t.firq(cpu, m)
            elif m.pia0.irq and not cpu.I:
                m.irqs += 1
                t.irq(cpu, m)

    def key(self, keys):
        self.step(12000, keys)
        self.step(12000, set())

    def type(self, text):
        for ch in text:
            k = self.t.keys_for(ch)
            if k:
                self.key(k)
        self.key({self.t.KEYPOS["\r"]})

    def brk(self):
        self.key({(6, 2)})

    def screen(self):
        return self.t.screen_text(self.m)


def check_program(s, name):
    lines, replies, want = LISTINGS[name]
    s.type("NEW")
    for l in lines:
        s.type(l)
    s.type("RUN")
    s.step(1_500_000)
    for r in replies:
        if r is None:
            s.step(800_000)
            s.brk()
        elif isinstance(r, tuple) and r[0] == "key":
            s.key(s.t.keys_for(r[1]))
        elif isinstance(r, tuple) and r[0] == "wait":
            s.step(r[1])
        else:
            s.type(r)
        s.step(1_000_000)
    s.step(600_000)
    scr = s.screen()
    text = "\n".join(scr)
    ok = all(w in text for w in want) and "ERROR" not in text
    return ok, scr


def main():
    only = sys.argv[1:]
    roms = os.path.join(HERE, "..", "..", "roms")
    if not os.path.exists(os.path.join(roms, "bas13.rom")):
        raise SystemExit("no ROMs in %s -- this test needs your own" % roms)
    import shutil, tempfile
    dsk = os.path.join(tempfile.mkdtemp(), "t.dsk")
    shutil.copy(os.path.join(HERE, "..", "blank_disks", "BLANK0.DSK"), dsk)
    fails = 0
    for name in LISTINGS:
        if only and name not in only:
            continue
        s = Session(dsk)
        ok, scr = check_program(s, name)
        print("%-8s %s" % (name, "ok" if ok else "FAIL"))
        if not ok or only:
            for l in scr:
                print("    |" + l)
        fails += not ok
        if name == "disk" and ok and not only:
            for cmd, want in DISK_COMMANDS:
                s.type(cmd)
                s.step(3_000_000)
                text = "\n".join(s.screen())
                good = all(w in text for w in want) and "ERROR" not in text
                print("  disk: %-34s %s" % (cmd, "ok" if good else "FAIL"))
                if not good:
                    fails += 1
                    for l in s.screen():
                        print("    |" + l)
    print("FAILS", fails)
    return fails


if __name__ == "__main__":
    sys.exit(1 if main() else 0)
