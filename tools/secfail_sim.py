#!/usr/bin/env python3
"""Does a stalled card read kill the drive?

Builds a FAT32 card with one .DSK on it, mounts it through the real
sd_store.v, and has sim/rtl/sd_card_model.v answer one read's command and then
withhold its data token.  The token wait expires, and what must happen is that
the failure is ANSWERED and the drive still works afterwards.

Before 260921.06a it was swallowed: fdc1793 clears BUSY only on sec_ack, DECB
polls BUSY with no timeout of its own, and sd_store is not reset by the CoCo's
reset -- so one slow read froze the machine until the power was cut.
"""
import os
import subprocess
import sys
import tempfile
import shutil

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RTL = os.path.join(ROOT, "sim", "rtl")
sys.path.insert(0, os.path.join(ROOT, "tools"))
import basic_rom_sim as B                                     # noqa: E402

FAILS = []


def check(cond, what):
    print(("  ok   " if cond else "  FAIL ") + what)
    if not cond:
        FAILS.append(what)


def run(vvp, work, img, stall=False, stallmount=False):
    shutil.copy(img, os.path.join(work, "card.img"))
    cmd = ["vvp", "-n", vvp] + (["+stall=1"] if stall else []) \
                             + (["+stallmount=1"] if stallmount else [])
    out = subprocess.run(cmd, cwd=work, capture_output=True, text=True,
                         timeout=1800).stdout
    if "TB DONE" not in out:
        print(out[-2000:])
        FAILS.append("the simulation did not finish")
        return {}
    got = {}
    for line in out.splitlines():
        p = line.split()
        if p and (p[0].startswith("T_") or p[0] == "MOUNT"):
            print("   " + line.strip())
        if p and p[0] in ("MOUNT", "SEC1", "IDLE1", "SEC2", "BYTES",
                          "SAME", "SAMEBYTES", "OTHER", "MSTATE", "REMOUNT"):
            got[p[0]] = p[1:]
    for l in out.splitlines():
        if "CARD STALLS" in l or l.startswith("  ("):
            print("   " + l.strip())
    return got


def main():
    work = tempfile.mkdtemp(prefix="secfail_")
    vvp = os.path.join(work, "tb.vvp")
    subprocess.run(["iverilog", "-g2012", "-o", vvp, "-s", "tb_secfail",
                    os.path.join(RTL, "tb_secfail.v"),
                    os.path.join(RTL, "sd_card_model.v"),
                    os.path.join(ROOT, "src", "sd", "sd_store.v"),
                    os.path.join(ROOT, "src", "sd", "sd_spi.v")], check=True)

    img = os.path.join(work, "master.img")
    # 161280 bytes of a recognisable pattern: 35 tracks x 18 sectors x 256
    B.make_card(img, {"DISKS/ONE.DSK": bytes((i * 7 + 1) & 0xFF
                                             for i in range(161280))})

    print("a card that answers every read")
    g = run(vvp, work, img)
    check(g.get("MOUNT", ["0"])[0] == "1", "the disk mounts")
    check(g.get("SEC1") == ["1", "0"], f"a sector read is answered ({g.get('SEC1')})")
    check(g.get("SEC2") == ["1", "0"], "and so is the next one")
    check(int(g.get("BYTES", ["0"])[0]) > 200,
          f"with the sector's own bytes in the buffer ({g.get('BYTES')})")

    print("\n   asking for the same sector again")
    # This is the retry DECB makes after it has given up on a slow read.  It
    # has to be answered from dbuf: going back to the card makes it exactly as
    # slow as the read it is retrying, which is the first-DIR freeze.
    check(g.get("SAME", ["0", "0", "9"])[:2] == ["1", "0"],
          f"it is answered, with no error ({g.get('SAME')})")
    check(g.get("SAME", ["0", "0", "9"])[2] == "0",
          f"and the card was NOT read again ({g.get('SAME')})")
    check(int(g.get("SAMEBYTES", ["0"])[0]) > 200,
          f"the sector is still in the buffer ({g.get('SAMEBYTES')})")
    check(g.get("OTHER", ["0", "0", "0"])[2] != "0",
          f"but a different sector does go to the card ({g.get('OTHER')})")

    print("\nand a card that stalls one read, sending no data token")
    # Late enough to be past the catalogue scan and the mount, so the stall
    # lands on the sector read itself.
    g = run(vvp, work, img, stall=True)
    check(g.get("MOUNT", ["0"])[0] == "1", "the disk still mounts")
    check(g.get("SEC1") == ["1", "1"],
          f"the stalled read comes back as an ERROR, not silence ({g.get('SEC1')})")
    check(g.get("IDLE1") == ["27"],
          f"and sd_store is back at H_IDLE, not parked ({g.get('IDLE1')})")
    check(g.get("SEC2") == ["1", "0"],
          f"so the read straight after it works ({g.get('SEC2')})")
    check(int(g.get("BYTES", ["0"])[0]) > 200,
          f"and delivers the sector ({g.get('BYTES')})")

    print("\nand a card that stalls a read inside the MOUNT itself")
    # Not a sector read: the mount's own cluster-chain walk.  That failure
    # used to park sd_store in S_ERROR with no way back -- and sd_store is not
    # reset by the CoCo's reset, so the card stayed dead until the power went
    # off.  A directory scan, a ROM load or a tape fetch could all do it.
    g = run(vvp, work, img, stallmount=True)
    check(g.get("MSTATE", ["0"])[0] == "1",
          f"sd_store reaches H_IDLE again, instead of parking in S_ERROR "
          f"({g.get('MSTATE')})")
    check(g.get("REMOUNT", ["0"])[0] == "1",
          f"so asking again mounts the disk ({g.get('REMOUNT')})")

    shutil.rmtree(work, ignore_errors=True)
    print("\n" + ("ALL PASSED" if not FAILS else f"{len(FAILS)} FAILED"))
    return 1 if FAILS else 0


if __name__ == "__main__":
    sys.exit(main())
