"""test_nanolink.py -- the emulator's NanoLink: a Becker port to pyDriveWire.

The NanoLink edition (docs/nanolink.md) gives the CoCo 2 a Becker port at
$FF41-$FF42 on a 1,000,000-baud UART, which the REV 7 board's ESP32 carries
to a DriveWire server.  The emulator's --nanolink (src/nanolink.c) puts the
same port straight onto TCP, with the board's 256-byte receive FIFO and the
line's pace.  This runs an HDB-DOS Becker ROM in it against pyDriveWire:

  1. the ROM from CARTS signs on, and DIR lists a disk pyDriveWire serves;
  2. LOADM and EXEC (RUN"CHOMP"): CHOMP's loader reads its 386 sectors;
  3. DSKI$ of all 630 sectors, at normal speed and at double speed (POKE
     65495,0), and a BASIC loop timed after each: still at double speed
     after the sweep, so the DOS has not set the CoCo back to normal;
  4. DSKO$ to a second disk, and DSKI$ back: what was written comes back;
  5. and no byte lost to the FIFO in any of it.

Then, with FujiNet-PC (FujiNet's firmware built for a PC, as test_fujinet.py
uses it) and a TNFS server, FujiNet over NanoLink against FujiNet over the
bit-banger, the same FujiNet-PC both times: FujiDOS's Becker build for the
CoCo 2 over --nanolink, and its serial build over --fujinet at 57,600.  Each
boots CONFIG; CONFIG's saved drive slot 0 is a disk on the TNFS server;
then DIR, RUN"CHOMP" (if the disk is CHOMP's) and the two sweeps, each timed
in the CoCo's own seconds from its first DriveWire byte to its last.

Nothing here is in the repository:

  $COCO_ROMS       bas13.rom and extbas11.rom (as test_emu.py)
  $NANOLINK_ROM    a CoCo 1/2 Becker DriveWire ROM: HDB-DOS's (hdbdw3bck)
                   or FujiDOS's built -DDW -DLevel=1 -DBECKER
  $CHOMP_DSK       chomp.dsk (the CHOMP test; skipped without it)
  $PYDRIVEWIRE     pyDriveWire's folder (default build/pydrivewire), run
                   with $PYDW_PYTHON (default build/pydw-venv/bin/python):
                   see build_pydrivewire.sh
  $FUJINET_PC      FujiNet-PC's dist folder (default as test_fujinet.py's)
  $TNFS_HOST       the TNFS server, and $TNFS_DISK the disk's path on it
                   (default /Games/C/chomp.dsk): the FujiNet part needs both
                   FujiNet-PC and a TNFS server
  $FUJIDOS_BECKER2, $FUJIDOS_SERIAL2
                   FujiDOS for the CoCo 2, Becker and serial (default
                   ../../apps/fujidos/build/FUJIDOSB2.CCC and FUJIDOS2.CCC,
                   which apps/fujidos/build.sh makes)

    python3 test_nanolink.py        (build.sh first)
"""
import os
import shutil
import socket
import subprocess
import sys
import tempfile
import time

import test_fujinet as T

HERE = os.path.dirname(os.path.abspath(__file__))
FAILS = T.FAILS
check = T.check


def free_port():
    s = socket.socket(); s.bind(('127.0.0.1', 0)); p = s.getsockname()[1]; s.close()
    return p


def start_pydw(port, disks, log):
    pd = os.environ.get('PYDRIVEWIRE', os.path.join(HERE, 'build', 'pydrivewire'))
    py = os.environ.get('PYDW_PYTHON', os.path.join(HERE, 'build', 'pydw-venv', 'bin', 'python'))
    if not os.path.isfile(os.path.join(pd, 'pyDriveWire.py')) or not os.path.isfile(py):
        return None
    p = subprocess.Popen([py, os.path.join(pd, 'pyDriveWire.py'), '--accept', '--port', str(port),
                          '--hdbdos'] + disks, cwd=pd, stdin=subprocess.PIPE,
                         stdout=open(log, 'w'), stderr=subprocess.STDOUT)
    for _ in range(100):
        try:
            socket.create_connection(('127.0.0.1', port), 0.2).close()
            return p
        except OSError:
            time.sleep(0.1)
    p.kill()
    return None


def emu(card, cfg, lines, args, timeout=900):
    """Run a script; the screen, and the link's trace: (what, byte, seconds)."""
    env = dict(os.environ, COCONANO_NANOLINK_TRACE='1', COCONANO_FUJI_TRACE='1',
               SDL_VIDEODRIVER='dummy', SDL_AUDIODRIVER='dummy', XDG_CONFIG_HOME=cfg)
    script = os.path.join(cfg, 'script.txt')
    with open(script, 'w') as f:
        f.write('\n'.join(lines) + '\n')
    r = subprocess.run([T.EMU, card, '--script', script, '--coco2'] + args, env=env,
                       capture_output=True, text=True, timeout=timeout)
    tr = []
    for l in r.stderr.splitlines():
        w = l.split()
        if len(w) >= 4 and w[0] in ('nanolink', 'fujinet') and w[-1] == 's' and w[-2].startswith('@'):
            tr.append((w[1], int(w[2], 16), float(w[-2][1:])))
    return r.stdout, tr


def run(card, cfg, lines, port, timeout=900):
    out, tr = emu(card, cfg, lines, ['--no-fujinet', '--nanolink=127.0.0.1:%d' % port], timeout)
    lost = sum(1 for w, _, _ in tr if w == 'LOST')
    reads = sum(1 for w, b, _ in tr if w == 'CoCo>' and b == 0xd2)
    return out, reads, lost


def span(tr, after):
    """Seconds from the first byte on the link after `after` to the last."""
    t = [x for _, _, x in tr if x >= after]
    return t[-1] - t[0] if t else 0.0


def ticks(out, tag):
    """The number after TAG on the screen (a loop timed with TIMER)."""
    for l in out.splitlines():
        l = l.strip('|').strip()
        if l.startswith(tag):
            try:
                return int(l[len(tag):].split()[0])
            except ValueError:
                return None
    return None


# DSKI$ of every sector of drive 0, then a loop timed with TIMER while the
# speed is still as the sweep left it: at double speed it takes half as long
SWEEP = ('CLEAR 1000:%sFOR T=0 TO 34:FOR S=1 TO 18:DSKI$ 0,T,S,A$,B$:NEXT S,T:'
         'Q=TIMER:FOR I=1 TO 1500:NEXT:Q=TIMER-Q:%sPRINT"ALL"+" READ":PRINT"TK";Q')
SPEEDS = (('normal speed', '', ''), ('double speed', 'POKE 65495,0:', 'POKE 65494,0:'))


def sweep_line(pre, post):
    return '"%s\\r"' % (SWEEP % (pre, post)).replace('"', '\\"')


def blank_disk(path):
    d = bytearray(b'\xff' * (35 * 18 * 256))
    d[17 * 18 * 256 + 256:17 * 18 * 256 + 256 + 68] = b'\xff' * 68     # FAT: all free
    d[17 * 18 * 256 + 512:17 * 18 * 256 + 512 + 9 * 256] = b'\xff' * (9 * 256)
    open(path, 'wb').write(bytes(d))


def fujinet_test(tmp, roms):
    """FujiNet over NanoLink against FujiNet over the bit-banger."""
    import re
    fpc = os.environ.get('FUJINET_PC') or os.path.join(HERE, 'build', 'fujinet', 'fujinet-firmware', 'build', 'dist')
    tnfs = os.environ.get('TNFS_HOST', '')
    disk = os.environ.get('TNFS_DISK', '/Games/C/chomp.dsk')
    fb = os.path.join(HERE, '..', '..', 'apps', 'fujidos', 'build')
    becker = os.environ.get('FUJIDOS_BECKER2') or os.path.join(fb, 'FUJIDOSB2.CCC')
    serial = os.environ.get('FUJIDOS_SERIAL2') or os.path.join(fb, 'FUJIDOS2.CCC')
    if not (os.path.exists(os.path.join(fpc, 'fujinet')) and tnfs and os.path.isfile(becker)):
        print('FujiNet over NanoLink: skipped (needs FujiNet-PC, $TNFS_HOST and FujiDOS\'s Becker build)')
        return
    print('FujiNet over NanoLink: FujiNet-PC, disk %s on TNFS %s' % (disk, tnfs))
    run_dir = os.path.join(tmp, 'fnpc')
    shutil.copytree(fpc, run_dir, symlinks=True)
    port = free_port()
    ini = os.path.join(run_dir, 'fnconfig.ini')
    t = open(ini).read()
    t = re.sub(r'\[BOIP\][^\[]*', '[BOIP]\nenabled=1\nhost=127.0.0.1\nport=%d\n\n' % port, t)
    t = re.sub(r'\[Host1\][^\[]*', '[Host1]\ntype=SD\nname=SD\n\n', t)
    t = re.sub(r'\[Host2\][^\[]*', '[Host2]\ntype=TNFS\nname=%s\n\n' % tnfs, t)
    t = re.sub(r'\[Mount\d+\][^\[]*', '', t)
    # drive slot 0: the disk, read only, from host slot 2 (the TNFS server)
    t = t.replace('[Modem]', '[Mount1]\nhostslot=2\npath=%s\nmode=r\n\n[Modem]' % disk)
    open(ini, 'w').write(t)
    sd = os.path.join(run_dir, 'SD')
    os.makedirs(sd, exist_ok=True)
    logf = os.path.join(tmp, 'fnpc.log')
    p = subprocess.Popen(['./fujinet', '-c', ini, '-s', sd + '/', '-u', 'http://127.0.0.1:%d' % free_port()],
                         cwd=run_dir, stdout=open(logf, 'w'), stderr=subprocess.STDOUT)
    paths = [('NanoLink, Becker 1,000,000', becker, ['--no-fujinet', '--nanolink=127.0.0.1:%d' % port])]
    if os.path.isfile(serial):
        paths.append(('bit-banger 57,600', serial, ['--fujinet=127.0.0.1:%d' % port]))
    # CONFIG loads by frame 2000 at 57,600 too; BREAK quits it with slot 0
    # mounted; the command goes in at 2400, and is timed from there
    pre = T.BOOT + ['2000 key Escape']
    at = 2400 / 60.0 - 0.05
    times = {}
    try:
        for _ in range(100):
            if 'accepting connections' in open(logf, errors='replace').read():
                break
            time.sleep(0.1)
        else:
            check(False, 'FujiNet-PC listens on port %d' % port)
            return
        for name, rom, args in paths:
            card, cfg = os.path.join(tmp, 'fn-' + rom[-8:], 'card'), os.path.join(tmp, 'fn-' + rom[-8:], 'cfg')
            os.makedirs(cfg)
            T.make_card(card, roms, 'COCO2', rom)
            tm = times[name] = {}
            shot = os.path.join(tmp, 'config.ppm')
            out, tr = emu(card, cfg, T.BOOT + ['1900 shot ' + shot, '1901 quit'], args)
            check(os.path.exists(shot) and len(tr) > 1000, '%s: FujiDOS boots FujiNet\'s CONFIG' % name)
            os.remove(shot) if os.path.exists(shot) else None
            out, tr = emu(card, cfg, pre + ['2400 text "DIR\\r"', '3600 screen', '3601 quit'], args)
            tm['DIR'] = span(tr, at)
            listing = out.split('DIR')[-1]
            check('FREE=' in listing and '?' not in listing.split('FREE=')[0],
                  '%s: CONFIG\'s drive 0 from TNFS; DIR reads it (%.2f s)' % (name, tm['DIR']))
            if 'chomp' in disk.lower():
                n0 = open(logf, errors='replace').read().count('OP_READ')
                out, tr = emu(card, cfg, pre + ['2400 text "RUN\\"CHOMP\\"\\r"', '6000 screen', '6001 quit'], args)
                tm['CHOMP'] = span(tr, at)
                n = open(logf, errors='replace').read().count('OP_READ') - n0
                check('ERROR' not in out and n >= 400,
                      '%s: RUN"CHOMP" loads, %d sectors (%.2f s)' % (name, n, tm['CHOMP']))
            tk = {}
            for sp, a, b in SPEEDS:
                out, tr = emu(card, cfg, pre + ['2400 text ' + sweep_line(a, b), '9000 screen', '9001 quit'], args)
                tm['sweep, ' + sp] = span(tr, at)
                tk[sp] = ticks(out, 'TK')
                check('ALL READ' in out and '?' not in out.split('DSKI$')[-1].split('ALL READ')[0],
                      '%s: DSKI$ of all 630 sectors at %s (%.2f s)' % (name, sp, tm['sweep, ' + sp]))
            n, d = tk.get('normal speed'), tk.get('double speed')
            check(n and d and d < 0.7 * n, '%s: still at double speed after it (%s ticks against %s)' % (name, d, n))
    finally:
        p.terminate()
        p.wait(10)
    if len(times) == 2:
        (a, ta), (b, tb) = times.items()
        print('  timings, in the CoCo\'s seconds:  %s  /  %s' % (a, b))
        for k in ta:
            if k in tb and ta[k]:
                print('    %-22s %7.2f  %7.2f   %.1fx' % (k, ta[k], tb[k], tb[k] / ta[k]))


def main():
    rd = os.environ.get('COCO_ROMS', '')
    roms = [(os.path.join(rd, f), f.upper()) for f in (os.listdir(rd) if os.path.isdir(rd) else [])
            if f.lower() in ('bas13.rom', 'extbas11.rom')]
    rom = os.environ.get('NANOLINK_ROM', '')
    if len(roms) < 2 or not os.path.isfile(rom):
        sys.exit('needs $COCO_ROMS (bas13.rom, extbas11.rom) and $NANOLINK_ROM (a Becker DriveWire ROM)')
    tmp = tempfile.mkdtemp(prefix='nanolink-')
    try:
        chomp = os.environ.get('CHOMP_DSK', '')
        d0 = os.path.join(tmp, 'disk0.dsk')
        if os.path.isfile(chomp):
            shutil.copy(chomp, d0)
        else:
            open(d0, 'wb').write(T.make_disk(T.PROG))
        d1 = os.path.join(tmp, 'disk1.dsk')
        blank_disk(d1)
        port = free_port()
        log = os.path.join(tmp, 'pydw.log')
        # HDB-DOS (and FujiDOS's Becker build) ask for drive N as drive 0,
        # LSN N*630 on: pyDriveWire's --hdbdos maps that back to disk N
        srv = start_pydw(port, [d0, d1], log)
        if not srv:
            sys.exit('pyDriveWire did not start: run build_pydrivewire.sh, or set $PYDRIVEWIRE')
        card, cfg = os.path.join(tmp, 'card'), os.path.join(tmp, 'cfg')
        os.makedirs(cfg)
        T.make_card(card, roms, 'COCO2', rom)
        print('NanoLink to pyDriveWire on port %d' % port)

        t0 = time.time()
        out, reads, lost = run(card, cfg, T.BOOT + ['300 text "DIR\\r"', '1200 screen', '1201 quit'], port)
        check('BECKER' in out or 'HDB-DOS' in out, 'the Becker ROM from CARTS signs on')
        check(('CHOMP' in out or 'HELLO' in out) and reads > 0,
              'DIR over the Becker port lists the disk (%d reads, %.1f s)' % (reads, time.time() - t0))

        if os.path.isfile(chomp):
            out, reads, lost1 = run(card, cfg, T.BOOT + ['300 text "RUN\\"CHOMP\\"\\r"', '9000 screen', '9001 quit'], port)
            check('DISK ERROR' not in out and reads >= 440,
                  'RUN"CHOMP": LOADM and its loader read %d sectors, no disk error' % reads)
            lost += lost1

        tk = {}
        for name, pre, post in SPEEDS:
            t0 = time.time()
            out, reads, l = run(card, cfg, T.BOOT + ['300 text ' + sweep_line(pre, post),
                                                     '15000 screen', '15001 quit'], port)
            tk[name] = ticks(out, 'TK')
            check('ALL READ' in out and '?IO' not in out and reads >= 630,
                  'DSKI$ of all 630 sectors at %s (%d reads, %.1f s; the loop after: %s ticks)'
                  % (name, reads, time.time() - t0, tk[name]))
            lost += l
        n, d = tk.get('normal speed'), tk.get('double speed')
        kept = bool(n and d and d < 0.7 * n)
        if b'HDB-DOS' in open(rom, 'rb').read() and not kept:
            # HDB-DOS writes $FFD6 before every command on a CoCo 1 or 2: a
            # program's double speed is gone after its first disk access.
            # Its own behaviour, not the port's; FujiDOS's builds here keep it.
            print('  note HDB-DOS sets normal speed on disk access (%s ticks against %s): its SEND writes $FFD6' % (d, n))
        else:
            check(kept, 'still at double speed after the sweep (%s ticks against %s)' % (d, n))

        wr = ('A$=STRING$(128,"N"):B$=STRING$(128,"L"):DSKO$ 1,3,5,A$,B$:C$="":D$="":'
              'DSKI$ 1,3,5,C$,D$:IF C$=A$ AND D$=B$ THEN PRINT"WRITE"+" OK" ELSE PRINT"WRITE"+" BAD"')
        out, reads, l = run(card, cfg, T.BOOT + ['300 text "CLEAR 1000:%s\\r"' % wr.replace('"', '\\"'),
                                                 '1500 screen', '1501 quit'], port)
        lost += l
        back = open(d1, 'rb').read()[(3 * 18 + 4) * 256:(3 * 18 + 5) * 256]
        check('WRITE OK' in out and back == b'N' * 128 + b'L' * 128,
              'DSKO$ to drive 1 reaches the disk file, and DSKI$ reads it back')
        if 'WRITE OK' not in out or back != b'N' * 128 + b'L' * 128:
            print(out[-1200:])
            print(open(log).read()[-1500:])
            for f in (d0, d1):
                b = open(f, 'rb').read()
                print(f, 'NNNN at', b.find(b'N' * 128), 'size', len(b))
        check(lost == 0, 'no byte lost to the 256-byte receive FIFO (%d)' % lost)
        srv.kill()
        fujinet_test(tmp, roms)
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
    print('\nFAILS %d' % len(FAILS))
    sys.exit(1 if FAILS else 0)


if __name__ == '__main__':
    main()
