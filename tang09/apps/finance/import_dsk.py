#!/usr/bin/env python3
"""import_dsk.py -- a NANO LEDGER brought over from the CoCo Nano.

    python3 import_dsk.py LEDGER.DSK [MORE.DSK ...] CARD/LEDGER

The CoCo Nano kept the ledger on RS-DOS disks (one or more drives): FINCAT.DAT,
FINPAY.DAT and a FINyyyy.DAT for each year.  The Tang09 version reads the very
same files from a folder on its SD card, so this copies them out of the disk
images into that folder (/LEDGER on the card, or the one you give LEDGER).
A disk that holds a backup (FINBAK.DAT) is left out, as the CoCo program
itself did.  Files already in the folder are not overwritten unless --force
is given.
"""
import os
import sys

TRACKS, SECTORS, SECLEN = 35, 18, 256


def sector(img, track, sec):
    off = (track * SECTORS + sec - 1) * SECLEN
    return img[off:off + SECLEN]


def files(img):
    """{NAME.EXT: bytes} of an RS-DOS disk image"""
    fat = sector(img, 17, 2)
    out = {}
    for s in range(3, 12):
        d = sector(img, 17, s)
        for k in range(0, SECLEN, 32):
            e = d[k:k + 32]
            if e[0] == 0xFF:
                return out
            if e[0] == 0:
                continue
            name = e[:8].decode('latin-1').rstrip() + '.' + e[8:11].decode('latin-1').rstrip()
            g, last = e[13], int.from_bytes(e[14:16], 'big')
            data = bytearray()
            for _ in range(68):
                nxt = fat[g]
                track = g // 2 + (1 if g >= 34 else 0)
                first = (g % 2) * 9 + 1
                n = (nxt & 0x3F) if nxt >= 0xC0 else 9
                for i in range(n):
                    sec = sector(img, track, first + i)
                    if nxt >= 0xC0 and i == n - 1:
                        sec = sec[:last]
                    data += sec
                if nxt >= 0xC0:
                    break
                g = nxt
            out[name] = bytes(data)
    return out


def main():
    args = [a for a in sys.argv[1:] if not a.startswith('--')]
    force = '--force' in sys.argv
    if len(args) < 2:
        print(__doc__)
        sys.exit(2)
    *dsks, dest = args
    os.makedirs(dest, exist_ok=True)
    got = 0
    for p in dsks:
        img = open(p, 'rb').read()
        if len(img) < TRACKS * SECTORS * SECLEN:
            print('%s: not a 35-track disk image' % p)
            continue
        fs = files(img)
        if 'FINBAK.DAT' in fs:
            print('%s: a backup disk, left out' % p)
            continue
        for name, data in sorted(fs.items()):
            if not (name.startswith('FIN') and name.endswith('.DAT')):
                continue
            to = os.path.join(dest, name)
            if os.path.exists(to) and not force:
                print('%s: already there (--force to replace it)' % to)
                continue
            open(to, 'wb').write(data)
            got += 1
            print('%s -> %s (%d bytes)' % (name, to, len(data)))
    print('%d file(s) copied' % got)


if __name__ == '__main__':
    main()
