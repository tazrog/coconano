"""test_fujifast.py -- FujiNet Fast in the emulator, against FujiNet over the
bit-banger.

The FujiNet Fast edition gives the CoCo 2 a Becker port at $FF41-$FF42 on a
1,000,000-baud UART to the REV 7 board's ESP32 running FujiNet
(esp32/fujinet-fast).  The emulator's --nanolink (src/nanolink.c) puts the
same port straight onto TCP, with the board's 256-byte receive FIFO and the
line's pace.  With FujiNet-PC (FujiNet's firmware built for a PC, as
test_fujinet.py uses it) and a TNFS server, this runs FujiDOS's Becker build
for the CoCo 2 over --nanolink, and its serial build over --fujinet at
57,600, against the same FujiNet-PC.  Each boots CONFIG; CONFIG's saved
drive slot 0 is a disk on the TNFS server; then DIR, RUN"CHOMP" (if the disk
is CHOMP's) and DSKI$ of all 630 sectors at normal and double speed, each
timed in the CoCo's own seconds from its first DriveWire byte to its last
(the table in docs/fujinet.md, "FujiNet Fast").

Split out of test_nanolink.py, whose pyDriveWire half is in
archive/nanolink/emu.  Nothing here is in the repository:

  $COCO_ROMS       bas13.rom and extbas11.rom (as test_emu.py)
  $FUJINET_PC      FujiNet-PC's dist folder (default as test_fujinet.py's)
  $TNFS_HOST       the TNFS server, and $TNFS_DISK the disk's path on it
                   (default /Games/C/chomp.dsk)
  $FUJIDOS_BECKER2, $FUJIDOS_SERIAL2
                   FujiDOS for the CoCo 2, Becker and serial (default
                   ../../apps/fujidos/build/FUJIDOSB2.CCC and FUJIDOS2.CCC,
                   which apps/fujidos/build.sh makes)

    python3 test_fujifast.py        (build.sh first)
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


def fujinet_test(tmp, roms):
    """FujiNet Fast against FujiNet over the bit-banger."""
    import re
    fpc = os.environ.get('FUJINET_PC') or os.path.join(HERE, 'build', 'fujinet', 'fujinet-firmware', 'build', 'dist')
    tnfs = os.environ.get('TNFS_HOST', '')
    disk = os.environ.get('TNFS_DISK', '/Games/C/chomp.dsk')
    fb = os.path.join(HERE, '..', '..', 'apps', 'fujidos', 'build')
    becker = os.environ.get('FUJIDOS_BECKER2') or os.path.join(fb, 'FUJIDOSB2.CCC')
    serial = os.environ.get('FUJIDOS_SERIAL2') or os.path.join(fb, 'FUJIDOS2.CCC')
    if not (os.path.exists(os.path.join(fpc, 'fujinet')) and tnfs and os.path.isfile(becker)):
        print('FujiNet Fast: skipped (needs FujiNet-PC, $TNFS_HOST and FujiDOS\'s Becker build)')
        return
    print('FujiNet Fast: FujiNet-PC, disk %s on TNFS %s' % (disk, tnfs))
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
    paths = [('FujiNet Fast, Becker 1,000,000', becker, ['--no-fujinet', '--nanolink=127.0.0.1:%d' % port])]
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
    if len(roms) < 2:
        sys.exit('needs $COCO_ROMS (bas13.rom, extbas11.rom)')
    tmp = tempfile.mkdtemp(prefix='fujifast-')
    try:
        fujinet_test(tmp, roms)
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
    print('\nFAILS %d' % len(FAILS))
    sys.exit(1 if FAILS else 0)


if __name__ == '__main__':
    main()
