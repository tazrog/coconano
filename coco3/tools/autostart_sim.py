#!/usr/bin/env python3
"""The auto start's typing, from the real autostart.v into the real ROMs.

    python3 tools/autostart_sim.py

sim/rtl/tb_autostart.v runs autostart.v at its own timing (27 MHz, each key
held 2^20 clocks) and prints the key it holds and when.  Each case here
checks what it typed, and the two disk cases replay those keys into Color,
Extended and Disk BASIC on sim/coco_tb.py's 6809 with a disk holding the
program: it must be typed at OK, found on the disk and run.

  RUN"APEX2"          a BASIC program on a disk (with a digit in its name)
  LOADM"APEXGAME":EXEC   machine code on a disk
  CLOAD ... RUN       a BASIC tape: RUN only once the motor has stopped for
                      good, not in the pause after the name block
  CLOADM:EXEC         a machine-code tape
  a cartridge         asked for, nothing typed
  SHIFT held          nothing asked for, nothing typed
  the menu opened     the typing stops

Needs iverilog, and your own ROMs in ../coco2nano/roms (bas13.rom,
extbas11.rom and DECB11.ROM or disk11.rom).
"""
import os
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
RTL = os.path.join(ROOT, "sim", "rtl")
ROMS = os.path.join(os.path.dirname(ROOT), "coco2nano", "roms")
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(ROOT, "sim"))
import dsk  # noqa: E402

FAILS = []


def check(cond, what):
    print(("  ok   " if cond else "  FAIL ") + what)
    if not cond:
        FAILS.append(what)


def char(pos, sh):
    if pos == 48:
        return "\r"
    if pos == 34 and sh:
        return '"'
    if pos <= 26:
        return chr(0x40 + pos)
    if 32 <= pos <= 47:
        return "0123456789:;,-./"[pos - 32]
    return "?"


def run_tb(vvp, **args):
    plus = [f"+{k}={v}" for k, v in args.items()]
    out = subprocess.run(["vvp", "-n", vvp] + plus, capture_output=True, text=True,
                         timeout=1200).stdout
    keys, motor, go, done = [], [], None, None
    for line in out.splitlines():
        f = line.split()
        if f[:1] == ["K"]:
            keys.append((int(f[1]), int(f[2]), int(f[3]), int(f[4])))
        elif f[:1] == ["M"]:
            motor.append((int(f[1]), int(f[2])))
        elif f[:1] == ["GO"]:
            go = int(f[1])
        elif f[:1] == ["DONE"]:
            done = (int(f[1]), int(f[2]))
    typed = "".join(char(p, s) for _, on, p, s in keys if on)
    return keys, motor, go, done, typed


def timeline(keys):
    """K lines -> [(ms from the first key, matrix positions held)]."""
    t0 = keys[0][0]
    out = []
    for t, on, p, s in keys:
        out.append(((t - t0) / 1e6, ({p} | ({55} if s else set())) if on else set()))
    return out


def basic_disk(path):
    d = dsk.blank()
    # an ASCII program, which RUN loads as Disk BASIC does any program
    dsk.put(d, "APEX2", "BAS", b"10 POKE 12544,77\r", 0, True)
    # LDA #$5A / STA $3100 / RTS at $3000, in Disk BASIC's LOADM format
    code = bytes([0x86, 0x5A, 0xB7, 0x31, 0x00, 0x39])
    binf = (bytes([0, 0, len(code), 0x30, 0x00]) + code
            + bytes([0xFF, 0, 0, 0x30, 0x00]))
    dsk.put(d, "APEXGAME", "BIN", binf, 2, False)
    with open(path, "wb") as f:
        f.write(d)


def roms_dir(work):
    """coco_tb wants bas13.rom, extbas11.rom and disk11.rom side by side."""
    have = {n.lower(): n for n in os.listdir(ROMS)}
    out = os.path.join(work, "roms")
    os.makedirs(out)
    for want, alts in (("bas13.rom", ("bas13.rom",)),
                       ("extbas11.rom", ("extbas11.rom",)),
                       ("disk11.rom", ("disk11.rom", "decb11.rom"))):
        got = next((have[a] for a in alts if a in have), None)
        if got is None:
            raise SystemExit(f"no {want} in {ROMS} -- this test needs your own ROMs")
        os.symlink(os.path.join(ROMS, got), os.path.join(out, want))
    return out


def in_basic(work, keys):
    """Boot Disk BASIC with the test disk, replay the keys, let it run."""
    import coco_tb
    import basic_listings_check as blc
    coco_tb.ROMS = roms_dir(work) if not os.path.isdir(os.path.join(work, "roms")) \
        else os.path.join(work, "roms")
    path = os.path.join(work, "auto.dsk")
    basic_disk(path)
    s = blc.Session(path)
    s.m.ram[0x3100] = 0
    t0 = s.cpu.cycles
    for t, pos in timeline(keys):
        target = t0 + int(t * 894_886 / 1000)
        while s.cpu.cycles < target:
            s.step(50)
        s.m.keys = {(p >> 3, p & 7) for p in pos}
    s.m.keys = set()
    s.step(3_000_000)
    return s


def main():
    if not os.path.isdir(ROMS):
        raise SystemExit(f"no ROM folder {ROMS} -- this test needs your own ROMs")
    work = tempfile.mkdtemp(prefix="autostart_sim_")
    vvp = os.path.join(work, "ta.vvp")
    subprocess.run(["iverilog", "-g2012", "-o", vvp, "-s", "tb_autostart",
                    os.path.join(RTL, "tb_autostart.v"),
                    os.path.join(ROOT, "src", "io", "autostart.v")], check=True)

    print('a BASIC program on a disk: RUN"APEX2"')
    keys, _, go, done, typed = run_tb(vvp, kind=1, ml=0, name="APEX2   ")
    check(go is not None, "the disk is asked for when the guard ends")
    check(typed == 'RUN"APEX2"\r', f"it types RUN\"APEX2\" and ENTER ({typed!r})")
    held = [(b[0] - a[0]) / 1e6 for a, b in zip(keys, keys[1:]) if a[1]]
    check(min(held) > 30, f"each key is held {min(held):.1f} ms (BASIC needs ~10)")
    s = in_basic(work, keys)
    scr = [l.rstrip() for l in s.screen() if l.strip()]
    check(any(l.startswith('RUN"APEX2"') for l in scr),
          f"Disk BASIC shows the line typed ({scr[-3:]})")
    check(s.m.ram[0x3100] == 77, f"and runs the program: POKE 12544,77 "
                                 f"(${0x3100:04X} = {s.m.ram[0x3100]})")

    print('\nmachine code on a disk: LOADM"APEXGAME":EXEC')
    keys, _, go, done, typed = run_tb(vvp, kind=1, ml=1, name="APEXGAME")
    check(typed == 'LOADM"APEXGAME":EXEC\r', f"it types it ({typed!r})")
    s = in_basic(work, keys)
    check(s.m.ram[0x3100] == 0x5A, f"Disk BASIC loads and runs it "
                                   f"(${0x3100:04X} = ${s.m.ram[0x3100]:02X})")

    print("\na BASIC tape: CLOAD, then RUN once it has loaded")
    keys, motor, go, done, typed = run_tb(vvp, kind=2, ml=0, name="ANY     ", motor=1)
    check(typed == "CLOAD\rRUN\r", f"it types CLOAD, then RUN ({typed!r})")
    r_at = next((t for t, on, p, s in keys if on and p == 18), None)
    last_stop = motor[-1][0] if motor else None
    check(r_at is not None and last_stop is not None and r_at > last_stop,
          "RUN only after the motor stopped for good, not in the FOUND pause "
          f"(R at {r_at and r_at / 1e6:.0f} ms, stopped at {last_stop and last_stop / 1e6:.0f} ms)")

    print("\na machine-code tape: CLOADM:EXEC")
    keys, motor, go, done, typed = run_tb(vvp, kind=2, ml=1, name="ANY     ")
    check(typed == "CLOADM:EXEC\r", f"it types it ({typed!r})")

    print("\na cartridge")
    keys, _, go, done, typed = run_tb(vvp, kind=0, ml=0, name="DAGGOR  ")
    check(go is not None and not keys, "it is asked for, and nothing is typed")

    print("\nSHIFT held at power-up")
    keys, _, go, done, typed = run_tb(vvp, kind=1, ml=0, name="APEX2   ", shift=1)
    check(go is None and not keys and done and done[1] == 6,
          "nothing is asked for and nothing typed")

    print("\nthe menu opened while it types")
    keys, _, go, done, typed = run_tb(vvp, kind=1, ml=1, name="APEXGAME", menu=200)
    check(go is not None and 0 < len(typed) < 8 and done and done[1] == 6
          and keys and keys[-1][1] == 0,
          f"the typing stops, no key left down ({typed!r})")

    print("\n" + ("ALL PASSED" if not FAILS else f"{len(FAILS)} FAILED"))
    return 1 if FAILS else 0


if __name__ == "__main__":
    sys.exit(main())
