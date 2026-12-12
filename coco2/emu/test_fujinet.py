#!/usr/bin/env python3
"""test_fujinet.py -- the emulator's FujiNet: DriveWire on the bit-banger.

The emulator's FujiNet (src/fujinet.c) is the CoCo's serial port, PIA1 PA1
out and PB0 in, timed in the CoCo's own cycles, with the bytes passed to a
DriveWire server over TCP.  This runs FujiDOS's serial ROM in it against:

  1. a small DriveWire server in this file, serving a disk made here: DIR
     and RUN through the bit-banger, both ways, on the CoCo 2 at 57,600
     and the CoCo 3 at 115,200, and a SAVE written back (OP_WRITE);
  2. FujiNet-PC, FujiNet's own firmware built for a PC, if $FUJINET_PC
     names its dist folder (the one with the `fujinet` program; by default
     build/fujinet/fujinet-firmware/build/dist): FujiDOS boots its CONFIG,
     CONFIG mounts a disk from FujiNet-PC's SD folder -- and from the TNFS
     server $TNFS_HOST, if set (the first disk on it) -- and DIR reads it.

None of the ROMs is in this repository:

  $COCO_ROMS       bas13.rom and extbas11.rom (as test_emu.py)
  $COCO3_ROM       the CoCo 3's 32 KB ROM (the CoCo 3 test, if set)
  $FUJIDOS_ROMS    fujidos-bitbanger-coco2-*.rom and -coco3-*.rom, from
                   https://github.com/RichStephens/fujidos-coco/releases

    python3 test_fujinet.py        (build.sh first)
"""
import glob
import os
import shutil
import socket
import struct
import subprocess
import sys
import tempfile
import threading
import time

HERE = os.path.dirname(os.path.abspath(__file__))
EMU = os.path.join(HERE, 'build', 'coconano-emu')
FAILS = []


def check(ok, what):
    print(('  ok   ' if ok else '  FAIL ') + what)
    if not ok:
        FAILS.append(what)


def find(env, pats, dirs=()):
    for d in [os.environ.get(env, '')] + list(dirs):
        for p in pats:
            hits = sorted(glob.glob(os.path.join(d, p))) if d else []
            if hits:
                return hits[-1]
    return None


# ---- a disk: Disk BASIC's layout, one ASCII program on it --------------------
def make_disk(prog):
    d = bytearray(35 * 18 * 256)
    lsn = lambda t, s: (t * 18 + s - 1) * 256
    fat = lsn(17, 2)
    d[fat:fat + 68] = b'\xff' * 68
    d[fat] = 0xC1                                  # granule 0: the last, one sector
    dr = lsn(17, 3)
    d[dr:dr + 9 * 256] = b'\xff' * (9 * 256)
    ent = b'HELLO   BAS' + bytes([0, 0xFF, 0]) + struct.pack('>H', len(prog)) + bytes(16)
    d[dr:dr + 32] = ent
    d[0:len(prog)] = prog
    return d


# ---- a DriveWire server, as much of one as FujiDOS needs to read and write ---
class DWServer:
    def __init__(self, disk):
        self.disk = disk
        self.ops = []
        self.ls = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        self.ls.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        self.ls.bind(('127.0.0.1', 0))
        self.ls.listen(1)
        self.port = self.ls.getsockname()[1]
        threading.Thread(target=self.serve, daemon=True).start()

    def serve(self):
        while True:
            try:
                c, _ = self.ls.accept()
            except OSError:
                return
            c.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
            try:
                self.session(c)
            except (OSError, EOFError):
                pass
            c.close()

    def session(self, c):
        def rd(n):
            b = b''
            while len(b) < n:
                x = c.recv(n - len(b))
                if not x:
                    raise EOFError
                b += x
            return b
        while True:
            op = rd(1)[0]
            self.ops.append(op)
            if op in (0xD2, 0x52):                 # OP_READEX (OP_READ)
                drv, l = rd(1)[0], int.from_bytes(rd(3), 'big')
                sec = bytes(self.disk[l * 256:(l + 1) * 256]) if drv == 0 and l < 630 else bytes(256)
                c.sendall(sec)
                ck = int.from_bytes(rd(2), 'big')
                c.sendall(bytes([0 if ck == sum(sec) & 0xffff else 0xF3]))
            elif op in (0x57, 0x77):               # OP_WRITE (OP_REWRITE)
                drv, l = rd(1)[0], int.from_bytes(rd(3), 'big')
                data, ck = rd(256), int.from_bytes(rd(2), 'big')
                ok = ck == sum(data) & 0xffff
                if ok and drv == 0:
                    self.disk[l * 256:(l + 1) * 256] = data
                c.sendall(bytes([0 if ok else 0xF3]))
            elif op == 0x5A:                       # OP_DWINIT
                rd(1); c.sendall(b'\x00')
            elif op == 0x23:                       # OP_TIME
                t = time.localtime()
                c.sendall(bytes([t.tm_year - 1900, t.tm_mon, t.tm_mday, t.tm_hour, t.tm_min, t.tm_sec]))
            elif op in (0x49, 0x54, 0x00, 0xFE, 0xFF, 0xF8):   # INIT, TERM, NOP, RESETs
                pass
            elif op in (0x47, 0x53):               # GETSTAT, SETSTAT
                rd(2)
            # anything else (FujiNet's own ops) is not this server's


def run(card, lines, cfg, extra=(), timeout=180):
    script = os.path.join(cfg, 'script.txt')
    with open(script, 'w') as f:
        f.write('\n'.join(lines) + '\n')
    env = dict(os.environ, SDL_VIDEODRIVER='dummy', SDL_AUDIODRIVER='dummy', XDG_CONFIG_HOME=cfg)
    r = subprocess.run([EMU, card, '--script', script] + list(extra), env=env,
                       capture_output=True, text=True, timeout=timeout)
    return r.stdout


def make_card(root, roms, sub, fujidos):
    os.makedirs(os.path.join(root, 'ROMS', sub), exist_ok=True)
    for d in ('CARTS', 'DISKS', 'TAPES', 'PRINTS'):
        os.makedirs(os.path.join(root, d), exist_ok=True)
    for src, name in roms:
        shutil.copy(src, os.path.join(root, 'ROMS', sub, name))
    # FujiDOS is 16 KB: a cartridge, picked from CARTS, as on the Nano
    shutil.copy(fujidos, os.path.join(root, 'CARTS', 'FUJIDOS.CCC'))


# CARTS > FUJIDOS.CCC, then the reset button held: Disk BASIC starts FujiDOS
BOOT = ['60 key F1', '70 key Return', '80 coldreset']


PROG = b'10 PRINT "HI FROM DRIVEWIRE"\r'


def machine_test(tmp, name, roms, sub, flag, fujidos):
    print(name)
    card, cfg = os.path.join(tmp, name, 'card'), os.path.join(tmp, name, 'cfg')
    os.makedirs(cfg)
    make_card(card, roms, sub, fujidos)
    srv = DWServer(make_disk(PROG))
    hp = ['--fujinet=127.0.0.1:%d' % srv.port, flag]
    t0 = time.time()
    out = run(card, BOOT + ['300 text "DIR\\r"', '900 screen', '901 quit'], cfg, hp)
    check('FUJI-DOS' in out, '%s: FujiDOS from CARTS signs on' % name)
    check('HELLO' in out and 'BAS  1' in out, '%s: DIR over DriveWire lists the disk (%.1f s)' % (name, time.time() - t0))
    check(0xD2 in srv.ops or 0x52 in srv.ops, '%s: FujiDOS read sectors through the bit-banger' % name)
    out = run(card, BOOT + ['300 text "RUN\\"HELLO\\r"', '900 screen', '901 quit'], cfg, hp)
    check('HI FROM DRIVEWIRE' in out, '%s: RUN"HELLO loads it and runs it' % name)
    out = run(card, BOOT + ['300 text "10 PRINT \\"SAVED BACK\\"\\r"', '400 text "SAVE\\"NEWPROG\\"\\r"',
                     '1200 text "DIR\\r"', '1700 screen', '1701 quit'], cfg, hp)
    check('NEWPROG' in out.split('SAVE')[-1] and b'NEWPROG ' in bytes(srv.disk),
          '%s: SAVE writes the disk back over DriveWire (OP_WRITE)' % name)
    out = run(card, ['300 text "PRINT 6*7\\r"', '500 screen', '501 quit'], cfg, ['--no-fujinet', flag])
    check('| 42' in out, '%s: --no-fujinet: the standard edition, BASIC still runs' % name)
    st = open(os.path.join(cfg, 'coconano-emu', 'state')).read()
    check('fujinet=0' in st and 'fujihost=127.0.0.1:%d' % srv.port in st, '%s: the choice and the host are remembered' % name)


def config_mount(down):
    """Keys for FujiNet's CONFIG: host slot (Down x n), browse, the first
    file, read only in drive slot 0, back out, and quit to BASIC."""
    k = ['%d key Down' % (1500 + 10 * i) for i in range(down)]
    return k + ['1600 key Return', '2600 key Return', '3200 key Return',
                '3800 key Escape', '4400 key Escape', '5600 text "DIR\\r"', '6600 screen', '6601 quit']


def fujinet_pc_test(tmp, roms, fpc, fd2):
    """FujiNet-PC: FujiDOS boots its CONFIG, a disk is mounted in it, and
    Disk BASIC reads it -- from FujiNet-PC's own SD folder, and from the
    TNFS server $TNFS_HOST names, if it does."""
    print('FujiNet-PC')
    import re
    run_dir = os.path.join(tmp, 'fnpc')
    shutil.copytree(fpc, run_dir, symlinks=True)
    port = 65504 + 17
    ini = os.path.join(run_dir, 'fnconfig.ini')
    txt = open(ini).read()
    txt = re.sub(r'\[BOIP\][^\[]*', '[BOIP]\nenabled=1\nhost=127.0.0.1\nport=%d\n\n' % port, txt)
    # host slot 1 is FujiNet-PC's own SD folder, whatever CONFIG last saved there
    txt = re.sub(r'\[Host1\][^\[]*', '[Host1]\ntype=SD\nname=SD\n\n', txt)
    tnfs = os.environ.get('TNFS_HOST', '')
    if tnfs:
        txt = re.sub(r'\[Host2\][^\[]*', '[Host2]\ntype=TNFS\nname=%s\n\n' % tnfs, txt)
    open(ini, 'w').write(txt)
    sd = os.path.join(run_dir, 'SD')
    os.makedirs(sd, exist_ok=True)
    for f in os.listdir(sd):
        if os.path.isfile(os.path.join(sd, f)):
            os.remove(os.path.join(sd, f))
    with open(os.path.join(sd, 'AHELLO.DSK'), 'wb') as f:
        f.write(make_disk(PROG))
    logf = os.path.join(tmp, 'fnpc.log')
    log = open(logf, 'w')
    p = subprocess.Popen(['./fujinet', '-c', ini, '-s', sd + '/', '-u', 'http://127.0.0.1:%d' % (8000 + 17)],
                         cwd=run_dir, stdout=log, stderr=subprocess.STDOUT)
    outs = []
    try:
        for _ in range(100):
            if 'accepting connections' in open(logf, errors='replace').read():
                break
            time.sleep(0.1)
        else:
            check(False, 'FujiNet-PC listens on its Becker port %d' % port)
            return
        card, cfg = os.path.join(tmp, 'fn', 'card'), os.path.join(tmp, 'fn', 'cfg')
        os.makedirs(cfg)
        make_card(card, roms, 'COCO2', fd2)
        hp = ['--fujinet=127.0.0.1:%d' % port, '--coco2']
        shot = os.path.join(tmp, 'config.ppm')
        run(card, BOOT + ['1500 shot ' + shot, '1501 quit'], cfg, hp, timeout=300)
        check(os.path.exists(shot), 'FujiDOS boots into FujiNet\'s CONFIG (screenshot taken)')
        out = run(card, BOOT + config_mount(0), cfg, hp, timeout=300)
        outs.append(out)
        check('HELLO' in out.split('DIR')[-1], 'CONFIG mounts AHELLO.DSK from FujiNet-PC\'s SD; DIR reads it')
        if tnfs:
            out = run(card, BOOT + config_mount(1), cfg, hp, timeout=300)
            outs.append(out)
            listing = out.split('DIR')[-1]
            check('FREE=' in listing and '?' not in listing.split('FREE=')[0],
                  'CONFIG mounts the first disk on TNFS host %s; DIR reads it' % tnfs)
    finally:
        p.terminate()
        p.wait(10)
        log.close()
    lg = open(logf, errors='replace').read()
    check('OP_READ' in lg and 'READ HOST SLOTS' in lg, 'FujiNet-PC\'s log: DriveWire reads and FujiNet commands from the emulator')
    shutil.copy(logf, os.path.join(HERE, 'build', 'fujinet-pc-test.log'))
    for o in outs:
        print('    ' + '\n    '.join(l for l in o.splitlines() if l.strip('| ')))
    print('    (FujiNet-PC\'s log: build/fujinet-pc-test.log)')


def main():
    if not os.path.exists(EMU):
        sys.exit('build it first: ./build.sh')
    rdirs = [os.path.join(HERE, '..', '..', 'coco2nano', 'roms'), os.path.expanduser('~/CoCo Nano profiles/ROMS/COCO2')]
    bas = find('COCO_ROMS', ['bas13.rom', 'BAS13.ROM'], rdirs)
    ext = find('COCO_ROMS', ['extbas11.rom', 'EXTBAS11.ROM'], rdirs)
    fd2 = find('FUJIDOS_ROMS', ['fujidos-bitbanger-coco2*.rom'])
    fd3 = find('FUJIDOS_ROMS', ['fujidos-bitbanger-coco3*.rom'])
    c3 = os.environ.get('COCO3_ROM')            # Tandy's: FujiDOS needs its Disk BASIC hook
    if not (bas and ext and fd2):
        sys.exit('needs $COCO_ROMS (bas13.rom, extbas11.rom) and $FUJIDOS_ROMS (fujidos-bitbanger-coco2-*.rom)')
    tmp = tempfile.mkdtemp(prefix='coconano-fuji-test-')
    try:
        roms2 = [(bas, 'BAS13.ROM'), (ext, 'EXTBAS11.ROM')]
        machine_test(tmp, 'CoCo 2', roms2, 'COCO2', '--coco2', fd2)
        if c3 and fd3 and os.path.exists(c3):
            machine_test(tmp, 'CoCo 3', [(c3, 'COCO3.ROM')], 'COCO3', '--coco3', fd3)
        else:
            print('CoCo 3: skipped (set $COCO3_ROM to Tandy\'s 32 KB CoCo 3 ROM, and $FUJIDOS_ROMS with the coco3 ROM)')
        fpc = os.environ.get('FUJINET_PC') or os.path.join(HERE, 'build', 'fujinet', 'fujinet-firmware', 'build', 'dist')
        if os.path.exists(os.path.join(fpc, 'fujinet')):
            fujinet_pc_test(tmp, roms2, fpc, fd2)
        else:
            print('FujiNet-PC: skipped (set $FUJINET_PC to its dist folder, the one with `fujinet`)')
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
    print('FAILS', len(FAILS))
    return 1 if FAILS else 0


if __name__ == '__main__':
    sys.exit(main())
