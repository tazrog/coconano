#!/usr/bin/env python3
"""test_ledger.py -- NANO LEDGER for the Tang09, run in the emulator and checked.

    python3 test_ledger.py

Each test types at the program in emu/build/tang09emu with a fresh copy of
the demo card (build.py --demo), then checks what it shows against the same
sums done here, and what it wrote to the card: the files byte by byte where
they should not have changed, their headers, order and checksums where they
should, and fsck.fat on the card image after every run.
"""
import csv
import os
import shutil
import struct
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
TOP = os.path.normpath(os.path.join(HERE, '..', '..'))
EMU = os.path.join(TOP, 'emu', 'build', 'tang09emu')
sys.path.insert(0, HERE)
import build  # noqa: E402

fails = 0


def check(cond, what):
    global fails
    print('  %-4s %s' % ('ok' if cond else 'FAIL', what))
    if not cond:
        fails += 1


def money(c):
    s = '{:,.2f}'.format(abs(c) / 100)
    return ('-' if c < 0 else '') + s


class Card:
    def __init__(self, demo=True):
        self.dir = tempfile.mkdtemp(prefix='ledger')
        src = os.path.join(HERE, 'build', 'card')
        shutil.copytree(src, os.path.join(self.dir, 'c'))
        if not demo:
            shutil.rmtree(os.path.join(self.dir, 'c', 'LEDGER'))
        self.c = os.path.join(self.dir, 'c')

    rom = os.path.join(TOP, 'build', 'rom.bin')

    def run(self, keys, frames=1500, date='\\n'):
        """LEDGER started, the date taken, then keys; the screen as text"""
        img = os.path.join(self.dir, 'img')
        r = subprocess.run([EMU, '--rom', self.rom,
                            '--font', os.path.join(TOP, 'rtl', 'font.hex'),
                            '--card', self.c, '--dump', img, '--frames', str(frames), '--text',
                            '--type', 'LEDGER\\n{WAIT 60}' + date + '{WAIT 30}' + keys],
                           capture_output=True, text=True)
        f = subprocess.run(['fsck.fat', '-n', img], capture_output=True, text=True).stdout
        bad = [l for l in f.splitlines() if l and not l.startswith(('fsck.fat', 'Free cluster summary'))
               and 'files,' not in l and 'FAT32 according' not in l and 'less than the' not in l
               and 'problems on some' not in l]
        check(not bad, 'the card is clean (fsck.fat)')
        return r.stdout

    def file(self, name):
        return open(os.path.join(self.c, 'LEDGER', name), 'rb').read()

    def done(self):
        shutil.rmtree(self.dir)


def year_ok(d):
    n = struct.unpack('>H', d[4:6])[0]
    recs = [d[16 + 8 * i:24 + 8 * i] for i in range(n)]
    dates = [struct.unpack('>H', r[:2])[0] for r in recs]
    return (d[:2] == b'FY' and len(d) == 16 + 8 * n and sum(d[16:]) & 0xFFFF == struct.unpack('>H', d[6:8])[0]
            and dates == sorted(dates)), n, recs


def main():
    subprocess.run([sys.executable, os.path.join(HERE, 'build.py'), '--demo'], check=True,
                   capture_output=True)
    cats, pays, years, wd = build.demo_ledger()
    allrecs = [r for y in sorted(years) for r in years[y]]

    def signed(r):
        d, c, a, p = r
        inc = cats[c & 63][1] == 1
        v = a if inc else -a
        return -v if c & 0x80 else v

    print('the summary')
    card = Card()
    s = card.run('', 700)
    nov = [r for r in allrecs if r[0] >> 5 == build.pack_date(2026, 11, 1) >> 5]
    inc = sum(signed(r) for r in nov if cats[r[1] & 63][1] == 1)
    out = -sum(signed(r) for r in nov if cats[r[1] & 63][1] == 0)
    line = lambda w: next((l for l in s.splitlines() if l.strip().startswith(w)), '')
    check(money(inc) in line('Income'), 'this month\'s income %s' % money(inc))
    check(money(out) in line('Spending'), 'this month\'s spending %s' % money(out))
    ytd = [r for r in allrecs if r[0] >> 9 == 26]
    net = sum(signed(r) for r in ytd)
    check(('+' + money(net)) in line('Net'), 'the year\'s net +%s' % money(net))
    card.done()

    print('the register, and adding (saved on the way back)')
    card = Card()
    before = {n: card.file(n) for n in os.listdir(os.path.join(card.c, 'LEDGER'))}
    s = card.run('A{WAIT 30}lui\\n{WAIT 10}12.34\\n{WAIT 30}{ESC}{WAIT 300}L{WAIT 90}', 1800)
    check('%d listed' % (len(allrecs) + 1) in s, '%d listed' % (len(allrecs) + 1))
    ok, n, recs = year_ok(card.file('FIN2026.DAT'))
    check(ok, 'FIN2026.DAT: header, length, checksum, date order')
    check(n == len(years[2026]) + 1, 'FIN2026.DAT has the new entry')
    new = [r for r in recs if r[3:6] == (1234).to_bytes(3, 'big')]
    check(len(new) == 1 and struct.unpack('>H', new[0][:2])[0] == wd, 'it is 12.34 on the work date')
    check(card.file('FIN2025.DAT') == before['FIN2025.DAT'], 'FIN2025.DAT untouched')
    check(not [f for f in os.listdir(os.path.join(card.c, 'LEDGER')) if f.endswith('.NEW')],
          'no .NEW file left behind')
    s = card.run('L{WAIT 90}', 900)
    check('%d listed' % (len(allrecs) + 1) in s, 'read back after a restart')

    print('deleting')
    s = card.run('L{WAIT 60}D{WAIT 10}y{WAIT 60}{ESC}{WAIT 300}L{WAIT 90}', 1500)
    check('%d listed' % len(allrecs) in s, '%d listed again' % len(allrecs))
    check(year_ok(card.file('FIN2026.DAT'))[1] == len(years[2026]), 'FIN2026.DAT one shorter')
    card.done()

    print('backup and restore')
    card = Card()
    card.run('B{WAIT 60}By{WAIT 400} {WAIT 30}{ESC}{WAIT 60}', 1200)
    for n in ('FINCAT.DAT', 'FINPAY.DAT', 'FIN2024.DAT', 'FIN2025.DAT', 'FIN2026.DAT'):
        check(open(os.path.join(card.c, 'LEDGER', 'BACKUP', n), 'rb').read() == card.file(n),
              'the backup\'s %s' % n)
    check(card.file('BACKUP/FINBAK.DAT')[:2] == b'FB', 'FINBAK.DAT written')
    orig = card.file('FIN2026.DAT')
    card.run('A{WAIT 30}lui\\n{WAIT 10}5\\n{WAIT 30}{ESC}{WAIT 300}', 1000)
    check(card.file('FIN2026.DAT') != orig, 'an entry added since')
    s = card.run('B{WAIT 60}Ry{WAIT 400} {WAIT 30}{ESC}{WAIT 60}S{WAIT 400} {WAIT 30}L{WAIT 90}', 2000)
    check(card.file('FIN2026.DAT') == orig, 'restored and saved: as the backup')
    check('%d listed' % len(allrecs) in s, '%d listed' % len(allrecs))
    card.done()

    print('export')
    card = Card()
    s = card.run('X{WAIT 400}', 1200)
    rows = list(csv.DictReader(open(os.path.join(card.c, 'LEDGER', 'LEDGER.CSV'))))
    check(len(rows) == len(allrecs), 'LEDGER.CSV: %d rows' % len(allrecs))
    total = round(sum(float(r['Amount']) for r in rows) * 100)
    check(total == sum(signed(r) for r in allrecs), 'its amounts add up to the ledger\'s net')
    names = {p[0] for p in pays}
    check(all(r['Payee'] in names for r in rows), 'every payee by name')
    card.done()

    print('report 6: the pie')
    card = Card()
    s = card.run('R{WAIT 30}6{WAIT 200}', 1000)
    spend = {}
    for r in nov:
        if cats[r[1] & 63][1] == 0:
            spend[r[1] & 63] = spend.get(r[1] & 63, 0) - signed(r)
    ranked = sorted((v, c) for c, v in spend.items() if v > 0)[::-1]
    total = sum(spend.values())
    rows = [l.split() for l in s.splitlines() if l.strip().endswith('%') and len(l) > 40]
    want = [(cats[c][0], v) for v, c in ranked[:9]] + [('Other', total - sum(v for v, c in ranked[:9]))]
    check(len(rows) == len(want), '%d slices in the key' % len(want))
    for (name, v), row in zip(want, rows):
        pct = '%d.%d%%' % divmod(v * 1000 // total, 10)   # (the program cuts, as report 2 does)
        check(' '.join(row[:-2]) == name and row[-1] == pct and row[-2] == '{:,}'.format(round(v / 100)),
              '%s %s %s' % (name, '{:,}'.format(round(v / 100)), pct))
    card.done()

    print('weekly and two-weekly payees: the day they are next due')
    import datetime

    def unpack(d):
        return datetime.date(2000 + (d >> 9), (d >> 5) & 15, d & 31)

    def nextday(name, step, recs):
        pi = [p[0] for p in pays].index(name)
        last = max(r[0] for r in recs if r[3] == pi and not r[1] & 0x80)
        return (unpack(last) + datetime.timedelta(step)).day
    card = Card()
    s = card.run('P{WAIT 90}', 900)
    for name, tag, step in (('Farm Box', 'Wk.', 7), ('Happy Paws Walker', '2wk', 14)):
        day = nextday(name, step, allrecs)
        row = next((l for l in s.splitlines() if name in l), '')
        check(row.rstrip().endswith('%s %d' % (tag, day)), '%s: %s %d' % (name, tag, day))
    # a month on: M enters what came due, and the next ones are in December
    s = card.run('M{WAIT 60}y{WAIT 60} {WAIT 300}P{WAIT 90}', 1500, date='{HOME}12/2\\n')
    later = list(allrecs)
    for name, tag, step in (('Farm Box', 'Wk.', 7), ('Happy Paws Walker', '2wk', 14)):
        d = unpack(max(r[0] for r in allrecs if r[3] == [p[0] for p in pays].index(name)))
        while d + datetime.timedelta(step) <= datetime.date(2026, 12, 2):
            d += datetime.timedelta(step)
        day = (d + datetime.timedelta(step)).day
        row = next((l for l in s.splitlines() if name in l), '')
        check(row.rstrip().endswith('%s %d' % (tag, day)), 'after M on 12/2, %s: %s %d' % (name, tag, day))
    card.done()

    print('the date: the arrows move it a day, across months and years')
    card = Card()
    for typed, keys, want in (('', '{UP}' * 22, '12/01/2026'), ('', '{DOWN}' * 9, '10/31/2026'),
                              ('', '{RIGHT}{RIGHT}{LEFT}', '11/10/2026'), ('12/31/26', '{UP}', '01/01/2027'),
                              ('1/1/27', '{DOWN}', '12/31/2026'), ('2/28/28', '{UP}', '02/29/2028'),
                              ('2/29/28', '{RIGHT}', '03/01/2028'), ('3/1/27', '{LEFT}', '02/28/2027')):
        s = card.run('', 400, date=typed + keys.replace('}', '}{WAIT 2}'))
        row = next((l for l in s.splitlines() if "Today's date" in l), '')
        check(row.split()[-1] == want, '%s %s: %s' % (typed or '11/09/2026', keys[:7] + ('..' if len(keys) > 7 else ''), want))
    card.done()

    print('a TangOS from before OS_RENAME: saved in place, no message')
    src = open(os.path.join(TOP, 'os', 'tangos.asm')).read()
    old = os.path.join(tempfile.gettempdir(), 'tangos_norename.asm')
    open(old, 'w').write(src.replace('                JMP     a_rename        ; $C054\n', ''))
    oldrom = old + '.bin'
    subprocess.run([sys.executable, os.path.join(TOP, 'tools', 'as09.py'), old, '-f', 'raw', '--base', '0xC000',
                    '--size', '0x3000', '-o', oldrom, '-I', os.path.join(TOP, 'os')], check=True, capture_output=True)
    card = Card()
    card.rom = oldrom
    open(os.path.join(card.c, 'LEDGER', 'FINPAY.NEW'), 'wb').write(card.file('FINPAY.DAT'))  # (an old save's)
    s = card.run('A{WAIT 30}lui\\n{WAIT 30}7\\n{WAIT 60}{ESC}{WAIT 120}', 900)
    names = sorted(os.listdir(os.path.join(card.c, 'LEDGER')))
    check(names == ['FIN2024.DAT', 'FIN2025.DAT', 'FIN2026.DAT', 'FINCAT.DAT', 'FINPAY.DAT'],
          'the files written as .DAT, the old .NEW gone: %s' % ' '.join(names))
    check(year_ok(card.file('FIN2026.DAT'))[1] == len(years[2026]) + 1, 'the entry is in FIN2026.DAT')
    check('NEW' not in s and 'key' not in s, 'nothing said, no key waited for')
    card.done()

    print('a new ledger, in a folder of its own')
    card = Card(demo=False)
    card.run('', 400, date='11/14/26\\n')
    s = subprocess.run([EMU, '--card', card.c, '--frames', '1500', '--text', '--rom',
                        os.path.join(TOP, 'build', 'rom.bin'), '--font', os.path.join(TOP, 'rtl', 'font.hex'),
                        '--type', 'LEDGER /HOME/MONEY\\n{WAIT 60}11/14/26\\n{WAIT 30}A{WAIT 30}Corner Cafe'
                        '\\n{WAIT 10}din\\n{WAIT 10}4.50\\n{WAIT 30}{ESC}{WAIT 300}Qy{WAIT 60}'],
                       capture_output=True, text=True).stdout
    folder = os.path.join(card.c, 'HOME', 'MONEY')
    check(sorted(os.listdir(folder)) == ['FIN2026.DAT', 'FINCAT.DAT', 'FINPAY.DAT'],
          '/HOME/MONEY made, with its three files')
    ok, n, recs = year_ok(open(os.path.join(folder, 'FIN2026.DAT'), 'rb').read())
    check(ok and n == 1 and recs[0][3:6] == (450).to_bytes(3, 'big'), 'the one entry, 4.50')
    check(b'Corner Cafe' in open(os.path.join(folder, 'FINPAY.DAT'), 'rb').read(), 'its payee')
    check(s.rstrip().endswith('/>'), 'Q: back to the TangOS prompt')
    card.done()

    print('all passed' if not fails else '%d FAILED' % fails)
    sys.exit(1 if fails else 0)


if __name__ == '__main__':
    main()
