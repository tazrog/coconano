#!/usr/bin/env python3
"""Run the Operator's Manual's extended-memory BASIC lessons in cocomini.

    python3 tools/xmem_basic_check.py            # every lesson
    python3 tools/xmem_basic_check.py notes      # one of them

The beginner's guide to the extended memory prints BASIC programs that PEEK
and POKE the port at $FF50-$FF53 (65360-65363).  Each one lives in LISTINGS
below, and tools/build_manual.py prints it from here (<!--XBAS:name-->), so
what the manual shows is what ran.

Each program is put on a blank disk as a text file and RUN from Disk
Extended Color BASIC 1.1 in basic/tools/cocomini with the Nano's port (-X);
the screen, main memory and the whole megabyte are read back and checked.
The NANO BASIC lesson runs on COCO2 NANO BASIC with NANO DOS instead, and
the same program on Microsoft's BASIC must run out of memory.

The ROMs are yours: basic/build/ref16k.rom (Color + Extended BASIC) and
disk11.rom (Disk BASIC 1.1); nanobasic.rom and disknano.rom are the
project's own (make -C basic).  cocomini has no SDRAM timing (the port
answers at once); the hardware's timing is sim/rtl/tb_xmem.v's.
"""
import os
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
B = os.path.join(ROOT, "basic")
EX = os.path.join(ROOT, "..", "docs", "examples")
sys.path.insert(0, HERE)
import dsk as disk  # noqa: E402

# The address subroutine every lesson from "Any address" on shares.
SETADDR = [
    '1000 REM POINT THE PORT AT ADDRESS A',
    '1010 H=INT(A/65536)',
    '1020 M=INT((A-H*65536)/256)',
    '1030 L=A-H*65536-M*256',
    '1040 POKE 65360,H:POKE 65361,M:POKE 65362,L',
    '1050 RETURN',
]

# name -> (program lines, keys typed after RUN, seconds to run, basic)
# A key typed while the program is busy is lost, so a reply that has to
# wait for one is led by left-arrows: at an empty INPUT they do nothing.
#   basic: "ms" Disk Extended Color BASIC, "nano" COCO2 NANO BASIC + NANO DOS
LISTINGS = {
    "find": ([
        '10 REM IS THE EXTENDED MEMORY THERE?',
        '20 POKE 65361,32:POKE 65362,32',
        '30 X=PEEK(65363)',
        '40 IF PEEK(65362)<>33 THEN 80',
        '50 X=PEEK(65363)',
        '60 IF PEEK(65362)<>34 THEN 80',
        '70 PRINT "EXTENDED MEMORY FOUND":END',
        '80 PRINT "NO EXTENDED MEMORY"',
    ], "", 14, "ms"),

    "onebyte": ([
        '10 POKE 65360,0:POKE 65361,0:POKE 65362,0',
        '20 POKE 65363,42',
        '30 POKE 65360,0:POKE 65361,0:POKE 65362,0',
        '40 PRINT PEEK(65363)',
    ], "", 14, "ms"),

    "row": ([
        '10 POKE 65360,0:POKE 65361,0:POKE 65362,0',
        '20 FOR I=1 TO 10:POKE 65363,I*I:NEXT I',
        '30 POKE 65360,0:POKE 65361,0:POKE 65362,0',
        '40 FOR I=1 TO 10:PRINT PEEK(65363);:NEXT I',
    ], "", 14, "ms"),

    "anyaddr": ([
        '10 A=123456:GOSUB 1000',
        '20 POKE 65363,7',
        '30 A=123456:GOSUB 1000',
        '40 PRINT "AT";A;"IS";PEEK(65363)',
        '50 END',
    ] + SETADDR, "", 8, "ms"),

    "notes": ([
        '10 CLS:PRINT "A NOTEBOOK IN EXTENDED MEMORY"',
        '20 INPUT "SLOT (0-4095)";N',
        '30 INPUT "MESSAGE (ENTER TO READ)";M$',
        '40 A=N*256:GOSUB 1000',
        '50 IF M$="" THEN 100',
        '60 POKE 65363,LEN(M$)',
        '70 FOR I=1 TO LEN(M$)',
        '80 POKE 65363,ASC(MID$(M$,I,1)):NEXT I',
        '90 PRINT "SAVED":GOTO 20',
        '100 L=PEEK(65363):R$=""',
        '110 FOR I=1 TO L',
        '120 R$=R$+CHR$(PEEK(65363)):NEXT I',
        '130 PRINT "SLOT";N;"SAYS: ";R$',
        '140 GOTO 20',
        '150 END',
    ] + SETADDR,
        "7\rHELLO THERE\r9\rCOCO NANO\r7\r\r", 30, "ms"),

    "screen": ([
        '10 CLS:PRINT "THIS IS THE SCREEN I SAVED."',
        '20 PRINT "IT WAS KEPT IN THE EXTRA MEMORY"',
        '30 PRINT "WHILE THE SCREEN WAS RED."',
        '40 A=0:GOSUB 1000',
        '50 FOR I=1024 TO 1535:POKE 65363,PEEK(I):NEXT I',
        '60 CLS 4:PRINT "SAVED. PRESS A KEY TO GET IT BACK";',
        '70 IF INKEY$="" THEN 70',
        '80 A=0:GOSUB 1000',
        '90 FOR I=1024 TO 1535:POKE I,PEEK(65363):NEXT I',
        '100 GOTO 100',
    ] + SETADDR, " ", 30, "ms"),

    "table": ([
        '10 REM 500 NUMBERS, TWO BYTES EACH',
        '20 A=0:GOSUB 1000',
        '30 FOR I=0 TO 499',
        '40 V=I*25',
        '50 B=INT(V/256)',
        '60 POKE 65363,B:POKE 65363,V-B*256',
        '70 NEXT I',
        '80 INPUT "WHICH NUMBER (0-499)";I',
        '90 GOSUB 2000',
        '100 PRINT "NUMBER";I;"IS";V',
        '110 GOTO 80',
    ] + SETADDR + [
        '2000 REM FETCH NUMBER I INTO V',
        '2010 A=I*2:GOSUB 1000',
        '2020 V=PEEK(65363)*256',
        '2030 V=V+PEEK(65363)',
        '2040 RETURN',
    ], "\b" * 400 + "123\r499\r", 70, "ms"),

    "picture": ([
        '10 CLEAR 200,&H7EFF',
        '20 FOR I=&H7F00 TO &H7F25',
        '30 READ H$:POKE I,VAL("&H"+H$)',
        '40 NEXT I',
        '50 PMODE 4,1:PCLS:SCREEN 1,1',
        '60 FOR R=10 TO 90 STEP 10',
        '70 CIRCLE(128,96),R:NEXT R',
        '80 POKE &H7F00,PEEK(186)',
        '90 POKE &H7F01,PEEK(187)',
        '100 POKE 65360,0:POKE 65361,0:POKE 65362,0',
        '110 EXEC &H7F04',
        '120 PCLS',
        '130 FOR I=1 TO 1000:NEXT I',
        '140 POKE 65360,0:POKE 65361,0:POKE 65362,0',
        '150 EXEC &H7F15',
        '160 GOTO 160',
        '1000 DATA 0E,00,18,00,BE,7F,00,10',
        '1010 DATA BE,7F,02,A6,80,B7,FF,53',
        '1020 DATA 31,3F,26,F7,39,BE,7F,00',
        '1030 DATA 10,BE,7F,02,B6,FF,53,A7',
        '1040 DATA 80,31,3F,26,F7,39',
    ], "", 40, "ms"),

    "nanoarray": ([
        '10 DIM SQUARE(5999)',
        '20 FOR I=0 TO 5999',
        '30 SQUARE(I)=I*I',
        '40 NEXT I',
        '50 PRINT "THE LAST ONE IS";SQUARE(5999)',
        '60 PRINT "FREE MEMORY:";MEM',
    ], "", 90, "nano"),
}

FAILS = []


def check(ok, what):
    print(("  ok   " if ok else "  FAIL ") + what)
    if not ok:
        FAILS.append(what)


def run(name, xmem=True, basic=None, secs=None, keys=None, dumps=()):
    """RUN the listing off a disk; returns (screen lines, {addr: bytes}, xmem)."""
    lines, k, t, b = LISTINGS[name]
    basic = basic or b
    work = tempfile.mkdtemp(prefix="xmbas_")
    d = disk.blank()
    text = "\r".join(lines) + "\r"
    disk.put(d, "PROG", "BAS", text.encode("ascii"), 0, True)
    dsk = os.path.join(work, "x.dsk")
    open(dsk, "wb").write(d)
    if basic == "nano":
        rom, cart = "nanobasic.rom", "disknano.rom"
    else:
        rom, cart = "ref16k.rom", "disk11.rom"
    args = [os.path.join(B, "tools", "cocomini"), "-t", str(secs or t),
            "-c", os.path.join(B, "build", cart), "-D", dsk,
            "-k", 'LOAD "PROG"\\r']
    # Keys typed while the disk is busy are lost, so CLEAR, which does
    # nothing harmful at OK, is pressed while the program loads, then RUN.
    keys = k if keys is None else keys
    args += ["-k", "\\c" * 60 + "RUN\\r" + keys.replace("\r", "\\r").replace("\b", "\\b")]
    yfile = os.path.join(work, "xmem.out")
    if xmem:
        args += ["-X", "-Y", yfile]
    for dd in dumps:
        args += ["-d", dd]
    args.append(os.path.join(B, "build", rom))
    r = subprocess.run(args, capture_output=True, text=True, timeout=600)
    screen, mem = [], {}
    for line in r.stdout.splitlines():
        if line.startswith("|") and line.endswith("|"):
            screen.append(line[1:-1])
        elif ":" in line and len(line.split(":")[0]) == 4:
            a, rest = line.split(":", 1)
            mem[int(a, 16)] = bytes(int(v, 16) for v in rest.split())
    xm = open(yfile, "rb").read() if xmem and os.path.exists(yfile) else b""
    return screen, mem, xm


def shows(screen, text):
    return any(text in s for s in screen)


def no_error(screen):
    return not any(" ERROR" in s for s in screen)


def textscreen(b):
    """The text screen's bytes as characters, normal video."""
    return "".join(chr(c) if 0x40 <= c < 0x60 else chr(c - 0x40) if 0x60 <= c < 0x80 else "."
                   for c in b)


def t_find():
    s, _, _ = run("find")
    check(shows(s, "EXTENDED MEMORY FOUND") and no_error(s), "find: the port is found")
    s, _, _ = run("find", xmem=False)
    check(shows(s, "NO EXTENDED MEMORY") and no_error(s), "find: and not on a real CoCo")


def t_onebyte():
    s, _, xm = run("onebyte")
    check(shows(s, " 42") and no_error(s) and xm[0] == 42, "onebyte: 42 goes out and comes back")


def t_row():
    s, _, xm = run("row")
    check(shows(s, " 1  4  9  16  25") and shows(s, " 100") and no_error(s), "row: ten squares back in order")
    check(list(xm[:10]) == [i * i for i in range(1, 11)], "row: and they are at $00000-$00009")


def t_anyaddr():
    s, _, xm = run("anyaddr")
    check(shows(s, "AT 123456 IS 7") and no_error(s), "anyaddr: 7 back from 123456")
    check(xm[123456] == 7, "anyaddr: and it is at $1E240 (%d)" % xm[123456])


def t_notes():
    s, _, xm = run("notes")
    check(shows(s, "SLOT 7 SAYS: HELLO THERE") and no_error(s), "notes: slot 7 read back")
    check(xm[7 * 256:7 * 256 + 12] == b"\x0bHELLO THERE", "notes: slot 7 is at $00700")
    check(xm[9 * 256:9 * 256 + 10] == b"\x09COCO NANO", "notes: slot 9 is at $00900")


def t_screen():
    lines = LISTINGS["screen"][0]
    s, mem, xm = run("screen", secs=24, keys="", dumps=["0400:200"])
    check(shows(s, "SAVED. PRESS A KEY"),
          "screen: the red screen waits for a key")
    check("THIS IS THE SCREEN I SAVED." in textscreen(xm[:512]), "screen: the saved screen is at $00000")
    s, mem, _ = run("screen", dumps=["0400:200"])
    check(shows(s, "THIS IS THE SCREEN I SAVED.") and shows(s, "WHILE THE SCREEN WAS RED.")
          and not shows(s, "PRESS A KEY") and no_error(s), "screen: a key brings it back")
    del lines


def t_table():
    s, _, xm = run("table")
    check(shows(s, "NUMBER 123 IS 3075") and shows(s, "NUMBER 499 IS 12475") and no_error(s),
          "table: numbers 123 and 499 read back")
    want = b"".join((i * 25).to_bytes(2, "big") for i in range(500))
    check(xm[:1000] == want, "table: all 500 are at $00000-$003E7, high byte first")


def asm_bytes():
    """The picture helper, assembled from docs/examples/xmem_pic.asm."""
    work = tempfile.mkdtemp(prefix="xmpic_")
    out = os.path.join(work, "pic.raw")
    r = subprocess.run(["lwasm", "--format=raw", "-o", out, os.path.join(EX, "xmem_pic.asm")],
                       capture_output=True, text=True, timeout=60)
    if r.returncode:
        sys.exit("lwasm xmem_pic.asm:\n" + (r.stderr or r.stdout))
    return open(out, "rb").read()


def t_picture():
    data = []
    for line in LISTINGS["picture"][0]:
        if " DATA " in line:
            data += [int(h, 16) for h in line.split(" DATA ")[1].split(",")]
    code = asm_bytes()
    check(bytes(data) == code, "picture: the DATA lines are xmem_pic.asm, byte for byte")
    # part way: the picture saved, the screen wiped
    s, mem, xm = run("picture", secs=24, dumps=["00BA:2", "0600:1800", "0E00:1800"])
    start = int.from_bytes(mem.get(0xBA, b"\0\0"), "big")
    check(start == 0x0E00, "picture: Disk BASIC's page 1 is at $%04X" % start)
    saved = xm[:0x1800]
    check(sum(1 for b in saved if b) > 300, "picture: the circles are in the extended memory")
    s2, mem2, _ = run("picture", dumps=["0E00:1800"])
    check(mem2.get(0x0E00) == saved and no_error(s2), "picture: and they come back onto the screen")


def t_nanoarray():
    s, _, xm = run("nanoarray")
    check(shows(s, "THE LAST ONE IS 35988001") and no_error(s), "nanoarray: NANO BASIC keeps 6,000 numbers")
    free = [x for x in s if "FREE MEMORY:" in x]
    check(bool(free) and int(free[0].split(":")[1]) > 20000,
          "nanoarray: and main memory is still free (%s)" % (free[0].strip() if free else "-"))
    s, _, _ = run("nanoarray", basic="ms", secs=12)
    check(shows(s, "?OM ERROR"), "nanoarray: Microsoft's BASIC runs out of memory")


TESTS = {"find": t_find, "onebyte": t_onebyte, "row": t_row, "anyaddr": t_anyaddr,
         "notes": t_notes, "screen": t_screen, "table": t_table, "picture": t_picture,
         "nanoarray": t_nanoarray}


def main():
    for need in ("ref16k.rom", "disk11.rom", "nanobasic.rom", "disknano.rom"):
        if not os.path.exists(os.path.join(B, "build", need)):
            sys.exit("needs basic/build/" + need)
    which = sys.argv[1:] or list(TESTS)
    for name in which:
        print(name)
        TESTS[name]()
    print("\n" + ("ALL PASSED" if not FAILS else "%d FAILED" % len(FAILS)))
    return 1 if FAILS else 0


if __name__ == "__main__":
    sys.exit(main())
