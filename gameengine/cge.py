#!/usr/bin/env python3
"""cge -- the CoCo2 Game Engine.

    cge.py                        the editor (GTK)
    cge.py build PROJECT|SCRIPT   build it: .asm .bin .dsk .cas in build/
        --memory 32K|64K|NANO     the memory model (default: the project's, or 32K)
        --out DIR                 somewhere else for the files
    cge.py run PROJECT|SCRIPT     build it and run it in XRoar
    cge.py sim PROJECT|SCRIPT     build it and run it on the CoCo2 Nano simulator
                                  (sound, the Nano's colours, its extra memory)
    cge.py modes                  the screen modes and their colours
"""
import argparse, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from cge import build, modes, compiler


def main():
    if len(sys.argv) == 1:
        from cge import gui
        return gui.main()
    ap = argparse.ArgumentParser(prog='cge')
    sub = ap.add_subparsers(dest='cmd')
    for c in ('build', 'run', 'sim'):
        s = sub.add_parser(c)
        s.add_argument('path')
        s.add_argument('--memory', choices=['32K', '64K', 'NANO', '32k', '64k', 'nano'])
        s.add_argument('--out')
    sub.add_parser('modes')
    sub.add_parser('gui')
    a = ap.parse_args()
    if a.cmd == 'modes':
        for m in modes.MODES.values():
            print('%-5s %-6s %3d x %-3d %5d bytes  %s' % (m.name, m.kind, m.w, m.h, m.page_bytes, m.note))
        return 0
    if a.cmd == 'gui':
        from cge import gui
        return gui.main()
    p = build.load_project(a.path)
    if a.memory:
        p['memory'] = a.memory.upper()
    try:
        files = build.build(p, a.out)
    except (compiler.CompileError, build.BuildError) as e:
        print('error:', e, file=sys.stderr)
        return 1
    for k in ('dsk', 'cas', 'bin'):
        print('  ' + files[k])
    if a.cmd == 'sim':
        from cge import nanosim
        try:
            nanosim.main(files['dsk'], files['info']['name'])
        except nanosim.SimError as e:
            print('error:', e, file=sys.stderr)
            return 1
        return 0
    if a.cmd == 'run':
        proc, logpath = build.run_xroar(files, p)
        rc = proc.wait()
        if rc:
            print(build.xroar_failed(proc, logpath), file=sys.stderr)
            return rc
    return 0


if __name__ == '__main__':
    sys.exit(main())
