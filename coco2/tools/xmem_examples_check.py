#!/usr/bin/env python3
"""Run the manual's extended-memory examples in cocomini.

    python3 tools/xmem_examples_check.py

The manual's "Extended memory" section prints 6809 routines out of
docs/examples/xmem_lib.asm and xmem_demo.asm (tools/build_manual.py takes the
";; LISTING" blocks), so what is printed is what runs here.  cocomini runs
Disk Extended Color BASIC with the Nano's port (-X) and without it (a real
CoCo), LOADMs each program off a disk and checks what it did:

  XMTEST    finds the port with -X, and not without it;
  XMSET     the address reads back from $FF50-$FF52;
  XMPUTF -> XMGET and XMPUT -> XMGETF   4 KB round trips across a 64K
            boundary of the extended memory, checked against the bytes
            cocomini says are out there (-Y);
  wrapping  the address steps from $7FFFFF, the last, round to $000000;
  FIRST     one byte out to $00000 and back;
  the demo  covers the screen, and puts it back as it was; without the
            port it says NO EXTENDED MEMORY.

cocomini has no SDRAM timing (the port answers at once); the timing is the
RTL's, proven by sim/rtl/tb_xmem.v.  The ROMs are yours: tools/cocomini/roms/
ref16k.rom (Color + Extended BASIC) and disk11.rom (Disk BASIC 1.1).
Every run is bounded.
"""
import os
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
EX = os.path.join(ROOT, "..", "docs", "examples")
B = os.path.join(ROOT, "tools", "cocomini")
sys.path.insert(0, os.path.join(ROOT, "tools"))
import dsk as disk  # noqa: E402

TEST = r"""
; the routines' own test: results at $3000
R       equ     $3000
        org     $7000
START   jsr     XMTEST          ; R+0: 0 there, 1 not
        lda     #0
        rola
        sta     R
        lbne    done            ; nothing more to test without it
        lda     #$0F            ; R+1..3: XMSET's address read back
        ldx     #$1234
        jsr     XMSET
        lda     XMHI
        sta     R+1
        lda     XMMID
        sta     R+2
        lda     XMLO
        sta     R+3
        ldx     #$4000          ; 4 KB of pattern at $4000
        clrb
pat     stb     ,x+
        addb    #7
        cmpx    #$5000
        bne     pat
        lda     #$05            ; out at $5FF80, across $60000
        ldx     #$FF80
        jsr     XMSET
        ldx     #$4000
        ldy     #$1000
        jsr     XMPUTF
        lda     #$05            ; back with the plain loop, to $5000
        ldx     #$FF80
        jsr     XMSET
        ldx     #$5000
        ldy     #$1000
        jsr     XMGET
        lda     #$06            ; out again with the plain loop, $5000 -> $6FF80
        ldx     #$FF80
        jsr     XMSET
        ldx     #$5000
        ldy     #$1000
        jsr     XMPUT
        lda     #$06            ; and back fast, to $6000
        ldx     #$FF80
        jsr     XMSET
        ldx     #$6000
        ldy     #$1000
        jsr     XMGETF
        lda     #$7F            ; 16 bytes from $7FFFF8: 8 at the top, 8 at 0
        ldx     #$FFF8
        jsr     XMSET
        ldx     #$4000
        ldy     #16
        jsr     XMPUT
        lda     XMHI            ; R+4..6: where the port is now
        sta     R+4
        lda     XMMID
        sta     R+5
        lda     XMLO
        sta     R+6
done    lda     #$AA
        sta     R+7
        rts
        include "xmem_lib.asm"
        end     START
"""

FAILS = []


def check(ok, what):
    print(("  ok   " if ok else "  FAIL ") + what)
    if not ok:
        FAILS.append(what)


def lwasm(src, out):
    r = subprocess.run(["lwasm", "--format=decb", "-I", EX, "-o", out, src],
                       capture_output=True, text=True, timeout=60)
    if r.returncode:
        sys.exit("lwasm %s:\n%s" % (src, r.stderr or r.stdout))
    return open(out, "rb").read()


def run(dsk, prog, xmem, secs, dumps, work, after=""):
    args = [os.path.join(B, "cocomini"), "-t", str(secs), "-S",
            "-c", os.path.join(B, "roms", "disk11.rom"), "-D", dsk,
            "-k", 'LOADM"%s":EXEC%s\\r' % (prog, after)]
    yfile = None
    if xmem:
        yfile = os.path.join(work, "xmem.out")
        args += ["-X", "-Y", yfile]
    for d in dumps:
        args += ["-d", d]
    args.append(os.path.join(B, "roms", "ref16k.rom"))
    r = subprocess.run(args, capture_output=True, text=True, timeout=300)
    mem = {}
    for line in r.stdout.splitlines():
        if ":" in line and len(line.split(":")[0]) == 4:
            a, rest = line.split(":", 1)
            mem[int(a, 16)] = bytes(int(v, 16) for v in rest.split())
    xm = open(yfile, "rb").read() if yfile and os.path.exists(yfile) else b""
    return mem, xm


def screen_text(b):
    """The text screen's bytes as characters: $40-$5F are @A-Z[\\]^_ and
    $60-$7F the space, digits and punctuation, in normal video."""
    return "".join(chr(c) if 0x40 <= c < 0x60 else chr(c - 0x40) if 0x60 <= c < 0x80 else "."
                   for c in b)


def main():
    for need in ("ref16k.rom", "disk11.rom"):
        if not os.path.exists(os.path.join(B, "roms", need)):
            sys.exit("needs your ROMs in tools/cocomini/roms: " + need)
    work = tempfile.mkdtemp(prefix="xmem_ex_")
    src = os.path.join(work, "xmtest.asm")
    open(src, "w").write(TEST)
    test = lwasm(src, os.path.join(work, "XMTEST.BIN"))
    demo = lwasm(os.path.join(EX, "xmem_demo.asm"), os.path.join(work, "XMDEMO.BIN"))
    first = lwasm(os.path.join(EX, "xmem_first.asm"), os.path.join(work, "FIRST.BIN"))
    d = disk.blank()
    disk.put(d, "XMTEST", "BIN", test, 2, False)
    disk.put(d, "XMDEMO", "BIN", demo, 2, False)
    disk.put(d, "FIRST", "BIN", first, 2, False)
    dsk = os.path.join(work, "xmem.dsk")
    open(dsk, "wb").write(d)

    pat = bytes((7 * i) & 0xFF for i in range(0x1000))

    print("the first program")
    mem, xm = run(dsk, "FIRST", True, 8, ["7100:1"], work, ":PRINT PEEK(&H7100)")
    check(mem.get(0x7100) == b"\x2a" and xm[0] == 42, "FIRST: 42 out to $00000 and back")

    print("the routines, with the port")
    mem, xm = run(dsk, "XMTEST", True, 8, ["3000:8"], work)
    r = mem.get(0x3000, b"")
    check(len(r) == 8 and r[7] == 0xAA, "the test ran to its end (%s)" % r.hex())
    if len(r) == 8:
        check(r[0] == 0, "XMTEST finds the port")
        check(r[1:4] == b"\x0f\x12\x34", "XMSET: the address reads back as $0F1234 (%s)" % r[1:4].hex())
        check(xm[0x5FF80:0x60F80] == pat, "XMPUTF wrote 4 KB at $5FF80, across $60000")
        check(xm[0x6FF80:0x70F80] == pat, "XMGET read them back, and XMPUT wrote them out again")
        check(len(xm) == 0x800000 and xm[-8:] == pat[:8] and xm[0:8] == pat[8:16],
              "the address steps from $7FFFFF, the last of the 8 MB, round to $000000")
        check(r[4:7] == b"\x00\x00\x08", "and goes on from there ($%s)" % r[4:7].hex())
    mem, _ = run(dsk, "XMTEST", True, 8, ["6000:1000"], work)
    check(mem.get(0x6000) == pat, "XMGETF brought the second copy back byte for byte")

    print("the routines, without it (a real CoCo)")
    mem, _ = run(dsk, "XMTEST", False, 8, ["3000:8"], work)
    r = mem.get(0x3000, b"")
    check(len(r) == 8 and r[0] == 1 and r[7] == 0xAA, "XMTEST says it is not there (%s)" % r.hex())

    print("the demo")
    # cocomini is deterministic: the demo starts about 4.7 s in, and the
    # screen is covered for the next second
    mem, xm = run(dsk, "XMDEMO", True, 5.2, ["0400:200"], work)
    s = mem.get(0x400, b"")
    check(s == b"\x8f" * 512, "part way through, the screen is green blocks")
    saved = xm[0xF0000:0xF0200]
    check('LOADM"XMDEMO":EXEC' in screen_text(saved), "and the screen as it was is at $F0000")
    mem, _ = run(dsk, "XMDEMO", True, 8, ["0400:200"], work)
    s = mem.get(0x400, b"")
    t = screen_text(s)
    check(s[:0xC0] == saved[:0xC0] and t[0xC0:0xC2] == "OK",
          "at the end the screen is back, and BASIC goes on under it")
    mem, _ = run(dsk, "XMDEMO", False, 6, ["0400:200"], work)
    check("NO EXTENDED MEMORY" in screen_text(mem.get(0x400, b"")),
          "without the port it says NO EXTENDED MEMORY")

    print("\n" + ("ALL PASSED" if not FAILS else "%d FAILED" % len(FAILS)))
    return 1 if FAILS else 0


if __name__ == "__main__":
    sys.exit(main())
