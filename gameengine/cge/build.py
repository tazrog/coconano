"""build.py -- a game from its script and sprites to a disk, a tape and a
LOADM file.

    script (.cgs) + sprites (.json)
        -> compiler.py -> 6809 assembly (.asm)
        -> lwasm      -> a LOADM file (.bin), its listing (.lst)
        -> disk.py    -> a disk (.dsk) with NAME.BIN and a NAME.BAS loader,
                         and a tape (.cas) for CLOADM

The game is loaded at $0E00 and up (the screen pages, then the code), clear
of Disk BASIC's buffers below and BASIC's strings and stack at the top of
32K, so  LOADM"NAME":EXEC  works from Extended or Disk BASIC (and from COCO2
NANO BASIC with NANO DOS)."""
import json, os, re, shutil, subprocess
from . import compiler, disk, sprites as spr

TOP32 = 0x7C00


class BuildError(Exception):
    pass


def lwasm():
    for p in ('lwasm', '/usr/local/bin/lwasm', '/usr/bin/lwasm'):
        if shutil.which(p):
            return shutil.which(p)
    raise BuildError('lwasm (from lwtools) is not installed: it assembles the 6809 code')


def symbols(path):
    """name -> value from lwasm's --symbol-dump."""
    out = {}
    for l in open(path):
        m = re.match(r'(\S+)\s+(?:EQU|equ)\s+\$?([0-9A-Fa-f]+)', l)
        if m:
            out[m[1]] = int(m[2], 16)
    return out


def load_project(path):
    """A project folder (project.json), or a lone script."""
    if os.path.isdir(path):
        pj = os.path.join(path, 'project.json')
        p = json.load(open(pj)) if os.path.exists(pj) else {}
        p.setdefault('name', os.path.basename(os.path.abspath(path)).upper()[:8] or 'GAME')
        p.setdefault('script', 'game.cgs')
        p.setdefault('sprites', 'sprites.json')
        p['dir'] = os.path.abspath(path)
    else:
        p = {'name': os.path.splitext(os.path.basename(path))[0].upper()[:8], 'script': os.path.basename(path),
             'dir': os.path.dirname(os.path.abspath(path))}
        sj = os.path.splitext(path)[0] + '.json'
        p['sprites'] = os.path.basename(sj) if os.path.exists(sj) else None
    p.setdefault('memory', '32K')
    return p


def safe_name(name):
    n = re.sub(r'[^A-Z0-9]', '', name.upper())[:8]
    return n or 'GAME'


def build(project, outdir=None, log=print):
    """Build a project dict (load_project's).  Returns the files written."""
    name = safe_name(project['name'])
    d = project['dir']
    outdir = outdir or os.path.join(d, 'build')
    os.makedirs(outdir, exist_ok=True)
    src = open(os.path.join(d, project['script'])).read()
    sps = spr.load(os.path.join(d, project['sprites'])) if project.get('sprites') and \
        os.path.exists(os.path.join(d, project['sprites'])) else []
    asm, info = compiler.compile_source(src, sps, {'memory': project.get('memory', '32K'), 'name': name})
    for w in info['warnings']:
        log('warning: ' + w)
    base = os.path.join(outdir, name.lower())
    open(base + '.asm', 'w').write(asm)
    r = subprocess.run([lwasm(), '--format=decb', '-o', base + '.bin', '--list=' + base + '.lst',
                        '--symbol-dump=' + base + '.sym', base + '.asm'], capture_output=True, text=True)
    if r.returncode:
        raise BuildError('the assembler stopped:\n' + (r.stderr or r.stdout)[-3000:])
    sym = symbols(base + '.sym')
    top, end = sym['STACKTOP'], sym['loadend']
    mm = info['memmodel']
    if top > TOP32:
        raise BuildError('the game needs memory up to $%04X, past $%04X where BASIC keeps its strings and stack.  '
                         'Fewer or smaller sprites, arrays or screen slots%s.' %
                         (top, TOP32, '' if mm else ', or the 64K or NANO memory model'))
    binfile = open(base + '.bin', 'rb').read()
    info.update(name=name, load=info['vidbase'], start=sym['start'], code_end=end, stacktop=top,
                code_bytes=end - info['org'], free=TOP32 - top)
    # the disk: NAME.BIN and a loader.  The loader moves BASIC's program out
    # of the game's way first (PCLEAR 8 puts it at $4E01), so it only goes on
    # when the game ends below that.
    dsk = disk.blank()
    disk.put(dsk, name, 'BIN', binfile, 2, False)
    if end < 0x4E00:
        disk.put(dsk, name, 'BAS', ('10 PCLEAR 8:LOADM"%s":EXEC\r' % name).encode(), 0, True)
        info['loader'] = True
    open(base + '.dsk', 'wb').write(dsk)
    open(base + '.cas', 'wb').write(disk.cas(name, binfile))
    json.dump(info, open(base + '.json', 'w'), indent=1)
    log('%s: code $%04X-$%04X, screen $%04X-$%04X, %d bytes free below $%04X' %
        (name, info['org'], end, info['vidbase'], info['dpage'], info['free'], TOP32))
    return {'asm': base + '.asm', 'bin': base + '.bin', 'dsk': base + '.dsk', 'cas': base + '.cas',
            'lst': base + '.lst', 'info': info}


def xroar():
    return shutil.which('xroar')


def run_xroar(files, project, rompath=None, extra=()):
    """Start XRoar on the disk: a CoCo 2 with Disk Extended Color BASIC,
    with its SDL window (-ui sdl), typing the LOADM.  Its output goes to
    build/xroar.log.  Returns (the process, the log's path).  (XRoar needs
    the ROMs where it looks for them: ~/.xroar/roms.)"""
    x = xroar()
    if not x:
        raise BuildError('XRoar is not installed')
    name = files['info']['name']
    args = [x, '-ui', 'sdl', '-machine', 'coco2bus', '-load', files['dsk'],
            '-type', 'LOADM"%s":EXEC\\r' % name]
    if rompath:
        args[1:1] = ['-rompath', rompath]
    args += list(extra)                         # (the tests: a trap, a timeout)
    logpath = os.path.join(os.path.dirname(files['dsk']), 'xroar.log')
    log = open(logpath, 'w')
    proc = subprocess.Popen(args, stdout=log, stderr=subprocess.STDOUT, start_new_session=True)
    return proc, logpath


def xroar_failed(proc, logpath):
    """None while XRoar runs (or after it ended well); else what it said."""
    rc = proc.poll()
    if rc is None or rc == 0:
        return None
    try:
        tail = open(logpath).read().strip().split('\n')[-8:]
    except OSError:
        tail = []
    return 'XRoar stopped (exit %d):\n%s' % (rc, '\n'.join(tail))
