#!/usr/bin/env python3
"""Decode hdmi_tx's TMDS output the way an HDMI sink does, and check the audio.

    python3 tools/hdmi_audio_check.py            # builds and runs the sim first
    python3 tools/hdmi_audio_check.py --no-sim   # re-check the last capture

sim/rtl/tb_hdmi_audio.v writes every pixel's three 10-bit characters and the
samples it fed in.  This finds each data island by its leading guard band,
TERC4-decodes it, splits it into 32-pixel packets, checks the BCH ECC of the
header and all four subpackets, and for every Audio Sample packet unpacks the
subpackets by the HDMI 1.4 layout (Table 5-13):

    SB0-SB2  left sample, 24 bits        SB3-SB5  right sample, 24 bits
    SB6      PR CR UR VR PL CL UL VL     (bit 7 .. bit 0)

then checks each subframe's IEC 60958 parity (even over sample, V, U, C) and
that the samples arrive, in order, as the ones that went in.  Everything here
comes from the spec, not from hdmi_tx.v: the TERC4 table, the guard codes,
the BCH polynomial and the layout.
"""
import os, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, "..")
OUT = os.path.join(ROOT, "build", "hdmiaudio")

TERC4 = ["1010011100", "1001100011", "1011100100", "1011100010",
         "0101110001", "0100011110", "0110001110", "0100111100",
         "1011001100", "0100111001", "0110011100", "1011000110",
         "1010001110", "1001110001", "0101100011", "1011000011"]
DEC = {int(c, 2): i for i, c in enumerate(TERC4)}
GUARD12 = int("0100110011", 2)            # data-island guard, channels 1 and 2


def bch(bits):
    """HDMI's BCH(64,56)/(32,24) parity: G(x) = 1 + x^6 + x^7 + x^8."""
    ecc = 0
    for b in bits:
        fb = (ecc & 1) ^ b
        ecc >>= 1
        if fb:
            ecc ^= 0x83
    return ecc


def run_sim(ms):
    os.makedirs(OUT, exist_ok=True)
    vvp = os.path.join(OUT, "tb.vvp")
    subprocess.check_call(["iverilog", "-g2012", "-s", "tb_hdmi_audio", "-o", vvp,
                           "sim/rtl/tb_hdmi_audio.v", "src/video/video_timing.v",
                           "src/video/hdmi_tx.v"], cwd=ROOT)
    subprocess.check_call(["vvp", "-n", vvp, "+ms=%d" % ms], cwd=OUT,
                          stdout=subprocess.DEVNULL)


def main():
    if "--no-sim" not in sys.argv:
        run_sim(20)       # 20 ms: 959 samples, five 192-frame blocks
    px = [tuple(int(v, 16) for v in l.split()[:3]) for l in open(os.path.join(OUT, "hdmi_audio_tmds.txt"))
          if "x" not in l and "z" not in l]
    fed = [int(l) for l in open(os.path.join(OUT, "hdmi_audio_in.txt"))]

    packets, bad_terc, i = [], 0, 0
    while i < len(px) - 2:
        # leading guard band: two pixels of GUARD on channels 1 and 2
        if px[i][1] == GUARD12 and px[i][2] == GUARD12 and \
           px[i + 1][1] == GUARD12 and px[i + 1][2] == GUARD12 and \
           i + 2 < len(px) and px[i + 2][1] != GUARD12:
            j = i + 2
            island = []
            while j < len(px) and not (px[j][1] == GUARD12 and px[j][2] == GUARD12):
                d = [DEC.get(px[j][c]) for c in range(3)]
                if None in d:
                    bad_terc += 1
                    break
                island.append(d)
                j += 1
            for p in range(len(island) // 32):
                packets.append(island[p * 32:(p + 1) * 32])
            i = j + 2
        else:
            i += 1

    hdr_err = sub_err = par_err = 0
    kinds = {}
    got = []
    frames = []                  # (B, CL, CR) for every frame, in order
    first_px_err = 0
    for pk in packets:
        # header: channel 0 bit 2, 32 bits (24 + 8 ECC); bit 3 is 0 only on pixel 0
        if (pk[0][0] >> 3) & 1 or any(((pk[k][0] >> 3) & 1) == 0 for k in range(1, 32)):
            first_px_err += 1
        hb = [(pk[k][0] >> 2) & 1 for k in range(32)]
        if bch(hb[:24]) != sum(b << k for k, b in enumerate(hb[24:32])):
            hdr_err += 1
            continue
        header = sum(b << k for k, b in enumerate(hb[:24]))
        subs = []
        for s in range(4):
            bits = []
            for k in range(32):
                bits.append((pk[k][1] >> s) & 1)       # channel 1: even bits
                bits.append((pk[k][2] >> s) & 1)       # channel 2: odd bits
            if bch(bits[:56]) != sum(b << k for k, b in enumerate(bits[56:64])):
                sub_err += 1
            subs.append(sum(b << k for k, b in enumerate(bits[:56])))
        ptype = header & 0xFF
        kinds[ptype] = kinds.get(ptype, 0) + 1
        if ptype != 0x02:
            continue
        present = (header >> 8) & 0x0F
        for s in range(4):
            if not (present >> s) & 1:
                continue
            v = subs[s]
            L, R, flags = v & 0xFFFFFF, (v >> 24) & 0xFFFFFF, (v >> 48) & 0xFF
            if "--verbose" in sys.argv and len(got) < 12:
                print("  sample %3d: raw %014X  L %06X R %06X flags %02X" % (len(got), v, L, R, flags))
            VL, UL, CL, PL = flags & 1, (flags >> 1) & 1, (flags >> 2) & 1, (flags >> 3) & 1
            VR, UR, CR, PR = (flags >> 4) & 1, (flags >> 5) & 1, (flags >> 6) & 1, (flags >> 7) & 1
            if (bin(L).count("1") + VL + UL + CL) % 2 != PL:
                par_err += 1
            if (bin(R).count("1") + VR + UR + CR) % 2 != PR:
                par_err += 1
            got.append((L, R))
            frames.append(((header >> (20 + s)) & 1, CL, CR))   # HB2 bits 4-7: B.0-B.3

    def s16(x):          # the 16-bit sample left-justified in 24 bits
        x >>= 8
        return x - 0x10000 if x & 0x8000 else x
    # line the received sequence up with what was fed: find the first one
    left = [s16(L) for L, R in got]
    right = [s16(R) for L, R in got]
    start = None
    for k in range(len(fed)):
        if left[:8] == fed[k:k + 8]:
            start = k
            break
    n = len(left)
    l_ok = start is not None and left == fed[start:start + n]
    r_ok = start is not None and right == fed[start:start + n]
    low_ok = all((L & 0xFF) == 0 and (R & 0xFF) == 0 for L, R in got)

    # IEC 60958 channel status: 192 C bits a block, starting at the frame the
    # B flag marks.  Expected: bit 2 copyright not asserted, bits 20/21 the
    # channel number (1 left, 2 right), bits 24-27 48 kHz (0100, LSB first).
    bs = [k for k, f in enumerate(frames) if f[0]]
    cs_ok = False
    if len(bs) >= 2 and bs[1] - bs[0] == 192:
        blkL = [frames[bs[0] + k][1] for k in range(192)]
        blkR = [frames[bs[0] + k][2] for k in range(192)]
        want = lambda right: [1 if k == 2 or k == 25 or k == (21 if right else 20) else 0 for k in range(192)]
        cs_ok = blkL == want(False) and blkR == want(True)
    print("channel status: B every 192 frames %s, block as expected %s"
          % (len(bs) >= 2 and all(b2 - b1 == 192 for b1, b2 in zip(bs, bs[1:])), cs_ok))
    print("packets %d  (types: %s)" % (len(packets), ", ".join("%02X:%d" % kv for kv in sorted(kinds.items()))))
    print("TERC4 decode errors %d, first-pixel marker errors %d" % (bad_terc, first_px_err))
    print("header ECC errors %d, subpacket ECC errors %d" % (hdr_err, sub_err))
    print("audio samples received %d, fed %d" % (n, len(fed)))
    print("IEC parity errors %d of %d subframes" % (par_err, 2 * n))
    print("left channel matches what was fed, in order: %s" % l_ok)
    print("right channel matches what was fed, in order: %s" % r_ok)
    if not r_ok and start is not None:
        bad = [k for k in range(n) if right[k] != fed[start + k]]
        print("  right wrong in %d of %d; first: got %d want %d" % (len(bad), n, right[bad[0]], fed[start + bad[0]]))
    ok = (bad_terc == 0 and first_px_err == 0 and hdr_err == 0 and sub_err == 0 and par_err == 0
          and l_ok and r_ok and low_ok and n > 100 and cs_ok)
    print("PASS" if ok else "FAIL")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
