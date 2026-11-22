#!/usr/bin/env python3
"""update_disk.py -- put the NANO LEDGER just built onto disk images that
hold an older one, keeping every other file on them (your ledger: FINCAT,
FINPAY, FINyyyy) and every other disk image beside them.

    python3 build.py
    python3 update_disk.py [--dry-run] [--no-bak] PATH [PATH ...]

PATH is a .DSK image, or a folder (the SD card, or a folder on it): every
.DSK under it is looked at, and only those that already hold the program
(LEDGER.BIN) are updated.  Nothing is ever deleted:

  - a backup disk (one with FINBAK.DAT, made by B) is never written, even
    if it holds the program too;
  - a disk without the program (a new blank disk, another program's disk)
    is never written;
  - in an updated image only the program's files change -- LEDGER.BAS,
    LEDGER.BIN and LEDGERH.BIN, and the CoCo 3 edition's LEDGER3.BAS,
    LEDGER3.BIN and LEDG3A.BIN.. (put on older disks that lack them);
    every other file in it is checked byte for byte before it is written;
  - each updated image is first copied to NAME.DSK.YYYYMMDD-HHMMSS.bak, a
    new name each time, so no earlier .bak is overwritten;
  - every file under each folder given is fingerprinted before and after:
    any file gone, or changed other than the images updated and their new
    .bak copies, is reported and the run fails.

--dry-run says what would be done and writes nothing.
"""
import hashlib
import os
import shutil
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', '..', 'coco2', 'tools'))
import dsk

# the program's files: every file on build/ledger.dsk (set by main), and
# any LEDG3x.BIN an older build had that this one does not
PROGRAM = []
PROG = set()


def is_prog(n, e):
    return (n, e) in PROG or (e == 'BIN' and n.startswith('LEDG3'))


def program_of(new):
    global PROGRAM, PROG
    PROGRAM = [(n, e, t, e == 'BAS') for n, e, t, sz in dsk.files(new)]
    PROG = {(n, e) for n, e, t, a in PROGRAM}


def fingerprint(root):
    """{path: (size, sha256)} of every file under root"""
    out = {}
    for dp, dn, fn in os.walk(root):
        for f in fn:
            p = os.path.join(dp, f)
            h = hashlib.sha256()
            with open(p, 'rb') as fh:
                for chunk in iter(lambda: fh.read(1 << 20), b''):
                    h.update(chunk)
            out[p] = (os.path.getsize(p), h.hexdigest())
    return out


def classify(path):
    """'update', or why the image is left alone"""
    try:
        d = open(path, 'rb').read()
        names = {(n, e) for n, e, t, sz in dsk.files(d)}
    except Exception as e:                      # not an RS-DOS image we can read
        return 'skip: not readable as an RS-DOS disk (%s)' % e
    if ('FINBAK', 'DAT') in names:
        return 'skip: a ledger backup disk'
    if ('LEDGER', 'BIN') not in names:
        return 'skip: no NANO LEDGER on it'
    return 'update'


def update(path, new, bak=True, dry=False):
    d = bytearray(open(path, 'rb').read())
    before = {(n, e): dsk.read(d, n, e) for n, e, t, sz in dsk.files(d)}
    for n, e in before:
        if is_prog(n, e):
            dsk.delete(d, n, e)
    try:
        for n, e, t, a in PROGRAM:
            dsk.put(d, n, e, dsk.read(new, n, e), t, a)
    except OSError as err:                      # (nothing has been written)
        print('%s: %s -- no room for the new program (both editions, about '
              '70K); left as it is: copy your FIN*.DAT files to a new disk '
              'made from LEDGER.DSK' % (path, err))
        return None
    after = {(n, e): dsk.read(d, n, e) for n, e, t, sz in dsk.files(d)}
    for k, v in before.items():
        if not is_prog(*k):
            assert after.get(k) == v, '%s: %s.%s would change: not written' % ((path,) + k)
    for n, e, t, a in PROGRAM:
        assert after[(n, e)] == dsk.read(new, n, e)
    kept = sorted('%s.%s' % k for k in before if not is_prog(*k))
    what = ', '.join(kept) if kept else 'nothing else (no ledger saved on it)'
    if dry:
        print('%s: would update the program; keeps %s' % (path, what))
        return None
    b = None
    if bak:
        stamp = time.strftime('%Y%m%d-%H%M%S')
        b = '%s.%s.bak' % (path, stamp)
        i = 1
        while os.path.exists(b):                # never over an earlier one
            b = '%s.%s-%d.bak' % (path, stamp, i)
            i += 1
        shutil.copy2(path, b)
    tmp = path + '.new'
    with open(tmp, 'wb') as f:
        f.write(d)
        f.flush()
        os.fsync(f.fileno())
    os.replace(tmp, path)
    print('%s: the program updated; kept %s%s' % (path, what, ' (copy in %s)' % os.path.basename(b) if b else ''))
    return b


def main():
    dry = '--dry-run' in sys.argv
    bak = '--no-bak' not in sys.argv
    args = [a for a in sys.argv[1:] if not a.startswith('--')]
    if not args:
        print(__doc__)
        sys.exit(1)
    new = open(os.path.join(HERE, 'build', 'ledger.dsk'), 'rb').read()
    program_of(new)
    bad = False
    for p in args:
        if os.path.isdir(p):
            snap = fingerprint(p)
            images = sorted(f for f in snap if f.upper().endswith('.DSK'))
            changed = set()
            for f in images:
                why = classify(f)
                if why != 'update':
                    print('%s: %s, left as it is' % (f, why))
                    continue
                update(f, new, bak, dry)
                changed.add(f)
            if dry:
                continue
            now = fingerprint(p)
            gone = sorted(set(snap) - set(now))
            altered = sorted(f for f in snap if f in now and now[f] != snap[f] and f not in changed)
            added = sorted(f for f in set(now) - set(snap) if not f.endswith('.bak'))
            for f in gone:
                print('ERROR: %s is gone' % f)
            for f in altered:
                print('ERROR: %s changed' % f)
            for f in added:
                print('ERROR: %s appeared' % f)
            bad |= bool(gone or altered or added)
            if not (gone or altered or added):
                print('%s: %d file(s) checked: none gone, only the %d image(s) updated changed'
                      % (p, len(snap), len(changed)))
        else:
            why = classify(p)
            if why != 'update':
                print('%s: %s, left as it is' % (p, why))
                continue
            update(p, new, bak, dry)
    sys.exit(1 if bad else 0)


if __name__ == '__main__':
    main()
